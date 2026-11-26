"""Microphone-distortion lab analysis (2026-11-26): pre-APM vs post-APM.

  python analyze_mic.py captures/<run>-mic  -> mic_metrics.json, mic_metrics.csv,
                                             table on stdout, plots/ (PNG)

Signals per segment (all 48 kHz mono int16):
* stim: the reference played from the Mac speaker (near-end) or fed as the
  agent's track (far-end); digital, before the speaker and the room.
* pre:  <label>.pre.wav, the phone's AudioRecord PCM (VOICE_COMMUNICATION,
  after the Android HAL and platform AEC/NS effects, BEFORE WebRTC's APM).
* post: <label>.wav, the phone's outgoing track as the LiveKit server
  receives it (after WebRTC's APM and Opus, decoded by the Mac agent).

Alignment: post is located in pre by waveform cross-correlation (same
acoustic signal, only the APM and Opus in between); stim is located in pre
by 20 ms log-energy envelope correlation.

Metrics (20 ms frames, dBFS = 10*log10(mean square), full scale = 1):
* active frames: stim frame level > -45 dBFS relative to the clip's speech
  RMS (i.e. speech frames), eroded by 2 frames, mapped through the lags.
* gap frames: stim frame level < -70 dBFS and >= 100 ms from any active
  frame (between phrases): room noise + whatever the processing adds.
* rms_dbfs: power over active frames; peak_dbfs: max |x| over the speech
  span; clip_pct: % of samples in the speech span with |x| >= 0.999
  (-0.01 dBFS; nothing reaches it here) and clip98_pct: |x| >= 0.98.
* crest_db: peak_dbfs - rms_dbfs (a compressor/limiter lowers it).
* dr_db: p95 - p5 of the active frame levels (dynamic range).
* gap_dbfs: power over gap frames; snr_db = rms_dbfs - gap_dbfs.
* gain_*: post - pre per active frame (dB): median, std, p10, p90.
* gain_gap_db: post - pre power over gap frames (gain applied to the
  noise / residual between words).
* slope_post_vs_pre: least-squares slope of post frame dB on pre frame dB
  over active frames (1 = linear; < 1 = compression). Same for
  slope_pre_vs_stim (the HAL + room, from the digital stimulus).
* pump_db: std over time of the 500 ms-smoothed post - pre gain on active
  frames (gain wander / pumping); gain_range_db: max - min of it.
* hb_db: 10*log10(E[2-8 kHz] / E[0.3-2 kHz]) over active samples (Welch);
  hb_post_minus_pre_db, hb_pre_minus_stim_db: consonant-band tilt change.
* <pre|post>_<lo|mid|hb>_<mean|median>_dbfs: band level (50-300 Hz,
  0.3-2 kHz, 2-8 kHz) over active frames, mean power and median frame.
* wg_<fric|burst|vowel>_<full|hb>_db: WebRTC gain (post - pre) per
  stimulus frame class, median over frames paired by stimulus index:
  fric = 2-8 kHz >= 0.3-2 kHz - 3 dB (fricatives / frication), burst =
  onset >= 12 dB above the level 40-80 ms earlier (stop releases, onsets),
  vowel = 2-8 kHz <= 0.3-2 kHz - 20 dB. wg_cvr_change_db = fric - vowel
  (negative: the APM lowers consonants relative to vowels; independent of
  overall loudness).
* env_corr_*: correlation of the 20 ms log-energy envelope with the stim
  over active frames (1 = speech shape preserved).
Far-end-only segments (S30): residual p50/p90 of pre and post over the
far-active frames (delay from analyze.py's method), and the gain the
APM applies to that residual echo (residual_gain_db = post - pre, mean).
"""
import csv
import json
import os
import sys
import wave

import numpy as np

SR = 48000
F = 960
HERE = os.path.dirname(os.path.abspath(__file__))


def wav(p):
    with wave.open(p) as w:
        assert w.getframerate() == SR and w.getnchannels() == 1
        return np.frombuffer(w.readframes(w.getnframes()), "<i2").astype(np.float64) / 32768.0


def fdb(x):
    n = len(x) // F
    p = (x[: n * F].reshape(n, F) ** 2).mean(axis=1)
    return 10 * np.log10(np.maximum(p, 1e-12))


def pdb(x):
    return float(10 * np.log10(max(float((x ** 2).mean()), 1e-12))) if len(x) else None


def xcorr_lag(a, b, lo_s, hi_s):
    """Lag L (s) such that b[t] ~ a[t + L]; searched in [lo_s, hi_s]."""
    d = 4  # 12 kHz is enough for the waveform peak
    aa, bb = a[::d], b[::d]
    n = 1
    while n < 2 * (len(aa) + len(bb)):
        n *= 2
    cc = np.fft.irfft(np.fft.rfft(aa, n) * np.conj(np.fft.rfft(bb, n)), n)
    lags = np.arange(n)
    lags[lags > n // 2] -= n
    sel = (lags >= lo_s * SR / d) & (lags <= hi_s * SR / d)
    k = np.argmax(np.abs(cc[sel]))
    lag = lags[sel][k]
    norm = np.sqrt((aa ** 2).sum() * (bb ** 2).sum()) or 1.0
    # refine at full rate around the coarse peak
    L = lag * d
    best, bestv = L, -1.0
    for c in range(L - d, L + d + 1):
        if c >= 0:
            x, y = a[c:], b
        else:
            x, y = a, b[-c:]
        m = min(len(x), len(y), 20 * SR)
        v = abs(float(np.dot(x[:m], y[:m])))
        if v > bestv:
            best, bestv = c, v
    return best / SR, float(abs(cc[sel][k]) / norm)


def env_lag(cap, ref, max_lag_s):
    c = np.maximum(fdb(cap), -80.0)
    r = np.maximum(fdb(ref), -80.0)
    best = (0.0, 0.0)
    for lag in range(0, int(max_lag_s / 0.02) + 1):
        n = min(len(r), len(c) - lag)
        if n < 100:
            break
        a, b = c[lag:lag + n], r[:n]
        if a.std() == 0 or b.std() == 0:
            continue
        k = float(np.corrcoef(a, b)[0, 1])
        if k > best[0]:
            best = (k, lag * 0.02)
    return best[1], best[0]


def shift(x, lag_s, n):
    """x advanced by lag_s (x[t + lag]) as n samples, zero padded."""
    s = int(round(lag_s * SR))
    out = np.zeros(n)
    if s >= 0:
        seg = x[s:s + n]
    else:
        seg = np.concatenate([np.zeros(-s), x[: n + s]])
    out[: len(seg)] = seg
    return out


def band_ratio(x):
    if len(x) < 4096:
        return None
    nper = 2048
    k = len(x) // nper
    seg = x[: k * nper].reshape(k, nper) * np.hanning(nper)
    psd = (np.abs(np.fft.rfft(seg, axis=1)) ** 2).mean(axis=0)
    f = np.fft.rfftfreq(nper, 1 / SR)
    hi = psd[(f >= 2000) & (f < 8000)].sum()
    lo = psd[(f >= 300) & (f < 2000)].sum()
    return float(10 * np.log10(hi / lo)) if lo > 0 and hi > 0 else None


def spectrum(x):
    nper = 2048
    k = len(x) // nper
    seg = x[: k * nper].reshape(k, nper) * np.hanning(nper)
    psd = (np.abs(np.fft.rfft(seg, axis=1)) ** 2).mean(axis=0)
    return np.fft.rfftfreq(nper, 1 / SR), 10 * np.log10(np.maximum(psd, 1e-20))


def bandpass(x, lo=2000.0, hi=8000.0):
    X = np.fft.rfft(x)
    f = np.fft.rfftfreq(len(x), 1 / SR)
    X[(f < lo) | (f >= hi)] = 0
    return np.fft.irfft(X, len(x))


def static_curves(frames_by_label, rows):
    """Per stimulus frame, pre-APM level of config X minus config E (same
    clip, same room, different platform processing), binned by E's
    pre-APM level: the static gain curve of the platform path. Full band,
    50-300 Hz (lo), 0.3-2 kHz (mid) and 2-8 kHz (hb); each binned by E's
    level in the same band. One curve per config block (order:config); E = the run's
    E block. Bins with < 30 frames dropped."""
    by = {}
    for x in rows:
        if x["label"] in frames_by_label:
            by.setdefault((f"{x['order']}:{x['config']}", x["kind"]), []).append(x["label"])
    out = {}
    ref = {kind: labels for (c, kind), labels in by.items()
           if c.split(":")[1].rstrip("!") == "E"}
    for (cfg, kind), labels in by.items():
        if cfg.split(":")[1].rstrip("!") == "E" or kind not in ref:
            continue
        for band, key in (("full", "edb"), ("lo", "edb_lo"), ("mid", "edb_mid"),
                          ("hb", "edb_hb")):
            xs, ys = [], []
            for la in labels:
                for le in ref[kind]:
                    fa, fe = frames_by_label[la], frames_by_label[le]
                    # stimulus frame j sits at post-frame j + k0
                    n = min(len(fa["act"]) - fa["k0"], len(fe["act"]) - fe["k0"])
                    j = np.arange(max(0, -fa["k0"], -fe["k0"]), n)
                    a_idx, e_idx = j + fa["k0"], j + fe["k0"]
                    act = fa["act"][a_idx] & fe["act"][e_idx]
                    xs.append(fe[key][e_idx][act])
                    ys.append(fa[key][a_idx][act] - fe[key][e_idx][act])
            if not xs:
                continue
            xv, yv = np.concatenate(xs), np.concatenate(ys)
            bins = []
            for lo in range(-80, 0, 5):
                m = (xv >= lo) & (xv < lo + 5)
                if m.sum() >= 30:
                    bins.append({"e_pre_dbfs": lo + 2.5, "n": int(m.sum()),
                                 "median_db": r(np.median(yv[m])),
                                 "p25_db": r(np.percentile(yv[m], 25)),
                                 "p75_db": r(np.percentile(yv[m], 75))})
            out[f"{cfg}_vs_E__{kind}__{band}"] = bins
    return out


def class_gains(frames_by_label, rows):
    """Paired by stimulus frame: per config block, the pre-APM gain against
    the run's first ECNS-off block (pre-APM level below -24 dBFS for the
    loud clips, -30 dBFS for the quiet ones), separately for frames whose STIMULUS is
    consonant-like (2-8 kHz level >= 0.3-2 kHz level - 3 dB: fricatives,
    bursts) and vowel-like (2-8 kHz <= 0.3-2 kHz - 20 dB). Median of
    the per-frame full-band and 2-8 kHz differences, and frame counts."""
    by = {}
    for x in rows:
        if x["label"] in frames_by_label:
            by.setdefault((f"{x['order']}:{x['config']}", x["kind"]), []).append(x)
    ref = {}
    for (c, kind), xs in by.items():
        lvl = xs[0].get("pre_rms_dbfs")
        limit = -30.0 if kind.startswith(("NEQ", "NCQ")) else -24.0
        # ECNS-off blocks are identified by their pre-APM level (see report).
        if lvl is not None and lvl < limit:
            ref.setdefault(kind, xs[0]["label"])
    out = {}
    for (c, kind), xs in by.items():
        if kind not in ref or xs[0]["label"] == ref[kind]:
            continue
        fa, fe = frames_by_label[xs[0]["label"]], frames_by_label[ref[kind]]
        n = min(len(fa["act"]) - fa["k0"], len(fe["act"]) - fe["k0"])
        j = np.arange(max(0, -fa["k0"], -fe["k0"]), n)
        ia, ie = j + fa["k0"], j + fe["k0"]
        act = fa["act"][ia] & fe["act"][ie]
        tilt = fa["sdb_hb"][ia] - fa["sdb_mid"][ia]
        res = {"ref": ref[kind]}
        for cls, m in (("consonant_like", act & (tilt >= -3)),
                       ("vowel_like", act & (tilt <= -20))):
            if m.sum() < 10:
                continue
            res[cls] = {"frames": int(m.sum()),
                        "full_gain_db": r(np.median(fa["edb"][ia][m] - fe["edb"][ie][m])),
                        "hb_gain_db": r(np.median(fa["edb_hb"][ia][m] - fe["edb_hb"][ie][m]))}
        out[f"{c}__{kind}"] = res
    return out


def slope(x, y):
    if len(x) < 20 or np.std(x) == 0:
        return None
    return float(np.polyfit(x, y, 1)[0])


def r(v, n=1):
    return None if v is None else round(float(v), n)


def frames_mask_to_samples(mask, n):
    return np.repeat(mask, F)[:n]


def analyse_segment(run, m):
    label = m["label"]
    post = wav(os.path.join(run, label + ".wav"))
    pre_p = os.path.join(run, label + ".pre.wav")
    if not os.path.exists(pre_p):
        return None
    pre = wav(pre_p)
    row = {"label": label, "config": m["config"], "order": m["order"],
           "kind": label.split("__", 1)[1],
           "request": m.get("capture_request"),
           "tap": m.get("tap")}
    st = m["state_after"]["processing"]
    for k in ("aec", "ns", "agc", "hpf", "agc_sw", "agc_pf", "ns_pf", "aec_pf"):
        row["rb_" + k] = st.get(k)
    row["rb_client_fx"] = m["state_after"]["capture"].get("client_fx")
    row["rb_device_fx"] = m["state_after"]["capture"].get("device_fx")
    row["rb_route"] = m["state_after"]["route"]
    row["rb_audio_mode"] = m["state_after"]["audio_mode"]
    row["problems"] = m["state_after"]["problems"]
    tap = m.get("tap") or {}
    if tap.get("sample_rate"):
        row["tap_sr"] = tap["sample_rate"]
        row["tap_audio_s"] = r(tap["bytes"] / 2 / tap["sample_rate"], 2)
        row["tap_elapsed_s"] = r(tap["elapsed_ms"] / 1000, 2)
        row["tap_max_gap_ms"] = tap["max_gap_ms"]
    # post inside pre
    lag_pp, peak_pp = xcorr_lag(pre, post, -1.0, 4.0)
    row["lag_pre_post_s"] = r(lag_pp, 4)
    row["xcorr_pre_post"] = r(peak_pp, 3)
    # Tap slip check: the same lag measured on the first and last 10 s.
    for tag, t0 in (("first", 2.0), ("last", len(post) / SR - 12.0)):
        a = int(t0 * SR)
        seg = post[a:a + 10 * SR]
        L, k = xcorr_lag(pre, seg, t0 + lag_pp - 0.5, t0 + lag_pp + 0.5)
        row[f"lag_{tag}10_s"] = r(L - t0, 4)
        row[f"xcorr_{tag}10"] = r(k, 3)
    row["tap_slip_ms"] = r(1000 * (row["lag_last10_s"] - row["lag_first10_s"]), 1)
    n = len(post)
    pre_a = shift(pre, lag_pp, n)  # pre aligned to post's timeline
    near = m["near"]
    far = m["far"]
    out = {"row": row}
    if near and not far:
        stim = wav(os.path.join(HERE, "refs", near))
        lag_s, kenv = env_lag(post, stim, max_lag_s=12.0)
        row["lag_stim_post_s"] = r(lag_s, 2)
        row["env_peak"] = r(kenv, 3)
        stim_a = shift(np.concatenate([np.zeros(int(lag_s * SR)), stim]), 0, n)
        sdb, edb, odb = fdb(stim_a), fdb(pre_a), fdb(post)
        L = min(len(sdb), len(edb), len(odb))
        sdb, edb, odb = sdb[:L], edb[:L], odb[:L]
        speech = 10 * np.log10(np.mean(10 ** (fdb(stim)[fdb(stim) > -60] / 10)))
        act = sdb > speech - 25
        act_raw = act.copy()  # not eroded: keeps word onsets (bursts)
        act = act & np.roll(act, 1) & np.roll(act, -1) & np.roll(act, 2) & np.roll(act, -2)
        quiet = sdb < speech - 50
        near_act = np.convolve(act.astype(float), np.ones(11), "same") > 0
        gap = quiet & ~near_act
        span = np.nonzero(act)[0]
        s0, s1 = span[0] * F, (span[-1] + 1) * F
        for name, x, xdb in (("stim", stim_a, sdb), ("pre", pre_a, edb), ("post", post, odb)):
            sp = x[s0:s1]
            row[f"{name}_rms_dbfs"] = r(10 * np.log10(np.mean(10 ** (xdb[act] / 10))))
            row[f"{name}_peak_dbfs"] = r(20 * np.log10(max(np.abs(sp).max(), 1e-9)))
            row[f"{name}_crest_db"] = r(row[f"{name}_peak_dbfs"] - row[f"{name}_rms_dbfs"])
            row[f"{name}_dr_db"] = r(np.percentile(xdb[act], 95) - np.percentile(xdb[act], 5))
            if name != "stim":
                row[f"{name}_clip_pct"] = r(100 * (np.abs(sp) >= 0.999).mean(), 3)
                row[f"{name}_clip98_pct"] = r(100 * (np.abs(sp) >= 0.98).mean(), 3)
                row[f"{name}_gap_dbfs"] = r(10 * np.log10(np.mean(10 ** (xdb[gap] / 10)))) if gap.any() else None
                row[f"{name}_snr_db"] = r(row[f"{name}_rms_dbfs"] - row[f"{name}_gap_dbfs"]) if gap.any() else None
                row[f"{name}_env_corr"] = r(np.corrcoef(xdb[act], sdb[act])[0, 1], 3)
            amask = frames_mask_to_samples(act, len(x))
            row[f"{name}_hb_db"] = r(band_ratio(x[: len(amask)][amask]))
        g = odb[act] - edb[act]
        row["gain_median_db"] = r(np.median(g))
        row["gain_std_db"] = r(np.std(g))
        row["gain_p10_db"] = r(np.percentile(g, 10))
        row["gain_p90_db"] = r(np.percentile(g, 90))
        if gap.any():
            row["gain_gap_db"] = r(row["post_gap_dbfs"] - row["pre_gap_dbfs"])
        row["slope_post_vs_pre"] = r(slope(edb[act], odb[act]), 3)
        row["slope_pre_vs_stim"] = r(slope(sdb[act], edb[act]), 3)
        # 500 ms smoothed gain over time on active frames
        gt = np.full(L, np.nan)
        gt[act] = odb[act] - edb[act]
        sm = []
        for i in range(0, L - 25, 5):
            w = gt[i:i + 25]
            w = w[~np.isnan(w)]
            if len(w) >= 8:
                sm.append((i * 0.02, float(np.median(w))))
        if sm:
            v = np.array([s[1] for s in sm])
            row["pump_db"] = r(np.std(v))
            row["gain_range_db"] = r(v.max() - v.min())
        out["gain_track"] = sm
        if row.get("pre_hb_db") is not None and row.get("post_hb_db") is not None:
            row["hb_post_minus_pre_db"] = r(row["post_hb_db"] - row["pre_hb_db"])
            row["hb_pre_minus_stim_db"] = r(row["pre_hb_db"] - row["stim_hb_db"])
        # Band levels over the active frames: mean power and median frame.
        for name, x in (("pre", pre_a), ("post", post)):
            for band, lo, hi in (("lo", 50.0, 300.0), ("mid", 300.0, 2000.0),
                                 ("hb", 2000.0, 8000.0)):
                v = fdb(bandpass(x, lo, hi))[:L][act]
                row[f"{name}_{band}_mean_dbfs"] = r(10 * np.log10(np.mean(10 ** (v / 10))))
                row[f"{name}_{band}_median_dbfs"] = r(np.median(v))
        k0 = int(round(lag_s / 0.02))
        out["frames"] = {"k0": k0, "act": act, "sdb": sdb, "edb": edb, "odb": odb,
                         "edb_hb": fdb(bandpass(pre_a))[:L], "odb_hb": fdb(bandpass(post))[:L],
                         "sdb_hb": fdb(bandpass(stim_a))[:L],
                         "edb_mid": fdb(bandpass(pre_a, 300.0, 2000.0))[:L],
                         "edb_lo": fdb(bandpass(pre_a, 50.0, 300.0))[:L],
                         "sdb_mid": fdb(bandpass(stim_a, 300.0, 2000.0))[:L]}
        # WebRTC (post - pre) gain per stimulus class, paired frame by frame:
        # level-independent (each class against the same capture).
        f = out["frames"]
        tilt = f["sdb_hb"] - f["sdb_mid"]
        prev = np.maximum.reduce([np.roll(sdb, k) for k in (2, 3, 4)])
        classes = {"fric": act & (tilt >= -3),
                   "burst": act_raw & (sdb - prev >= 12) & (tilt >= -15),
                   "vowel": act & (tilt <= -20)}
        for cls, m in classes.items():
            row[f"wg_{cls}_n"] = int(m.sum())
            if m.sum() >= 10:
                row[f"wg_{cls}_full_db"] = r(np.median(odb[m] - edb[m]), 2)
                row[f"wg_{cls}_hb_db"] = r(np.median(f["odb_hb"][m] - f["edb_hb"][m]), 2)
                # stimulus-relative level of the class in the post / pre signal
                row[f"post_{cls}_minus_stim_db"] = r(np.median(odb[m] - sdb[m]), 2)
                row[f"pre_{cls}_minus_stim_db"] = r(np.median(edb[m] - sdb[m]), 2)
        if row.get("wg_fric_full_db") is not None and row.get("wg_vowel_full_db") is not None:
            row["wg_cvr_change_db"] = r(row["wg_fric_full_db"] - row["wg_vowel_full_db"], 2)
        if row.get("wg_burst_full_db") is not None and row.get("wg_vowel_full_db") is not None:
            row["wg_burst_vs_vowel_db"] = r(row["wg_burst_full_db"] - row["wg_vowel_full_db"], 2)
        amask = frames_mask_to_samples(act, n)
        out["spectra"] = {k: spectrum(x[: len(amask)][amask]) for k, x in
                          (("stim", stim_a), ("pre", pre_a), ("post", post))}
    elif far and not near:
        # Far-end only: residual echo before and after the APM.
        ref = wav(os.path.join(HERE, "refs", far))
        delay = m.get("_delay_s") or 1.37
        start = int((m["far_start_rel_s"] + delay) * SR) // F
        rdb = fdb(ref)
        act = rdb > -45
        act = act & np.roll(act, 1) & np.roll(act, -1) & np.roll(act, 2) & np.roll(act, -2)
        act[:25] = False
        act[-25:] = False
        idx = np.nonzero(act)[0] + start
        edb, odb = fdb(pre_a), fdb(post)
        idx = idx[(idx >= 0) & (idx < min(len(edb), len(odb)))]
        for name, xdb in (("pre", edb), ("post", odb)):
            v = xdb[idx]
            row[f"{name}_residual_dbfs"] = r(10 * np.log10(np.mean(10 ** (v / 10))))
            row[f"{name}_residual_p50_dbfs"] = r(np.percentile(v, 50))
            row[f"{name}_residual_p90_dbfs"] = r(np.percentile(v, 90))
            row[f"{name}_residual_p99_dbfs"] = r(np.percentile(v, 99))
            row[f"{name}_vad_risk_pct"] = r(100 * (v > -50).mean())
        row["residual_gain_db"] = r(row["post_residual_dbfs"] - row["pre_residual_dbfs"])
        row["delay_s"] = delay
    return out


def main():
    run = sys.argv[1]
    # Delays for far-end segments from analyze.py's metrics (run it first).
    delays = {}
    mp = os.path.join(run, "metrics.json")
    if os.path.exists(mp):
        for x in json.load(open(mp)):
            if x.get("delay_s"):
                delays[x["label"]] = x["delay_s"]
    rows, tracks, spectra, frames = [], {}, {}, {}
    for name in sorted(os.listdir(run)):
        if not (name.endswith(".json") and "__" in name) or name.startswith(("NOISY", "BASELINE")):
            continue
        m = json.load(open(os.path.join(run, name)))
        m["_delay_s"] = delays.get(m["label"])
        res = analyse_segment(run, m)
        if res is None:
            continue
        rows.append(res["row"])
        if "gain_track" in res:
            tracks[m["label"]] = res["gain_track"]
            spectra[m["label"]] = res["spectra"]
            frames[m["label"]] = res["frames"]
    rows.sort(key=lambda x: (x["order"], x["kind"]))
    json.dump(rows, open(os.path.join(run, "mic_metrics.json"), "w"), indent=1)
    json.dump(class_gains(frames, rows), open(os.path.join(run, "mic_class_gains.json"), "w"),
              indent=1)
    curves = static_curves(frames, rows)
    json.dump(curves, open(os.path.join(run, "mic_static_curves.json"), "w"), indent=1)
    keys = sorted({k for x in rows for k in x})
    with open(os.path.join(run, "mic_metrics.csv"), "w", newline="") as f:
        w = csv.DictWriter(f, fieldnames=keys)
        w.writeheader()
        for x in rows:
            w.writerow({k: (json.dumps(v) if isinstance(v, (dict, list)) else v)
                        for k, v in x.items()})
    cols = ["label", "rb_agc", "rb_ns", "rb_hpf", "rb_aec", "xcorr_pre_post",
            "pre_rms_dbfs", "post_rms_dbfs", "gain_median_db", "gain_std_db",
            "gain_gap_db", "slope_post_vs_pre", "pump_db", "pre_crest_db",
            "post_crest_db", "post_peak_dbfs", "post_clip98_pct", "pre_snr_db",
            "post_snr_db", "hb_post_minus_pre_db", "pre_env_corr", "post_env_corr",
            "pre_residual_p90_dbfs", "post_residual_p90_dbfs", "residual_gain_db",
            "tap_audio_s", "tap_elapsed_s", "tap_max_gap_ms", "tap_slip_ms"]
    print("\t".join(cols))
    for x in rows:
        print("\t".join(str(x.get(c, "")) for c in cols))
    plot(run, rows, tracks, spectra)


def plot(run, rows, tracks, spectra):
    try:
        import matplotlib
        matplotlib.use("Agg")
        import matplotlib.pyplot as plt
    except ImportError:
        return
    d = os.path.join(run, "plots")
    os.makedirs(d, exist_ok=True)
    first, cfgs = {}, []
    for x in rows:
        first.setdefault((x["config"], x["kind"]), x["label"])
        if x["config"] not in cfgs:
            cfgs.append(x["config"])
    for kind in ("NEQ30_v3", "NE30_v3", "NCQ30_v3", "NC30_v3"):
        fig, ax = plt.subplots(figsize=(8, 3.2))
        for cfg in cfgs:
            lab = first.get((cfg, kind))
            if lab and lab in tracks:
                t = tracks[lab]
                ax.plot([a for a, _ in t], [b for _, b in t], label=cfg, lw=1.2)
        ax.set_xlabel("time in segment (s)")
        ax.set_ylabel("post-APM minus pre-APM (dB)")
        ax.set_title(f"Gain applied by WebRTC APM + Opus, {kind} (500 ms median)")
        ax.grid(alpha=0.3)
        ax.legend(ncol=5, fontsize=8)
        fig.tight_layout()
        fig.savefig(os.path.join(d, f"gain_{kind}.png"), dpi=110)
        plt.close(fig)
        fig, ax = plt.subplots(figsize=(8, 3.2))
        for cfg in [c for c in cfgs if c.rstrip("!") in ("A", "B", "E")][:3]:
            lab = first.get((cfg, kind))
            if lab and lab in spectra:
                for which, ls in (("pre", ":"), ("post", "-")):
                    f, s = spectra[lab][which]
                    ax.semilogx(f[1:], s[1:], ls, lw=1, label=f"{cfg} {which}")
        ax.set_xlim(100, 20000)
        ax.set_xlabel("Hz")
        ax.set_ylabel("dB")
        ax.set_title(f"Long-term spectrum over speech frames, {kind}")
        ax.grid(alpha=0.3)
        ax.legend(ncol=3, fontsize=8)
        fig.tight_layout()
        fig.savefig(os.path.join(d, f"spectrum_{kind}.png"), dpi=110)
        plt.close(fig)


if __name__ == "__main__":
    sys.exit(main())
