"""AEC lab analysis: reference vs captured (post on-device processing) audio.

  python analyze.py captures/<run> [captures/<raw run>]  → metrics.json + table

Definitions (20 ms frames, dBFS = 10*log10(mean square), full scale = 1):
* delay: lag (0..4 s after the far end was fed) maximising the correlation
  of 20 ms log-energy envelopes of the capture and the reference (waveform
  correlation is too weak after Opus + loudspeaker + room). Taken from the
  segment itself when the envelope correlation is >= 0.4, else from the
  `off` segment of the same kind, else the median of trusted delays in the
  run, else AEC_LAB_FALLBACK_LAG (the raw-microphone control run's delay).
* far-active frames: reference frame level > -45 dBFS (speech, after the
  -20 dBFS normalisation), shifted by the delay. Edge frames (first/last
  0.5 s) are dropped.
* residual_dbfs: capture power over far-active frames (echo left after the
  phone's processing + room floor).
* residual_p50/p90/p99_dbfs: 50th/90th/99th percentile of per-frame capture level over
  far-active frames (echo peaks: what a server VAD reacts to).
* floor_dbfs: capture power over the 3 s pre-roll (far end silent).
* echo_return_db: residual_dbfs - reference speech power (-20 dBFS).
* attenuation_vs_off_db: residual(off) - residual(config), same segment
  kind, volume and reference. The `off` mode has no AEC/NS (platform
  effects off too), so this is the echo removed by the config (ERLE of the
  whole chain, including NS).
* vad_risk_pct: % of far-active frames whose capture level is above
  -50 dBFS (a proxy for "loud enough to look like speech"; not a VAD).
* playback_complete: phone inbound-rtp received audio duration (samples /
  SR) and concealed samples over the segment, against the fed duration.
* Near-end preservation (double-talk): the near-end reference is aligned
  to the capture by cross-correlation (in the NE-only segment, and in the
  DT segment); per frame where the near end is active:
  - ne_level_dbfs: capture power over near-active frames;
  - ne_corr: Pearson correlation of the capture's and the near-end
    reference's per-frame log-energy envelopes (1 = shape preserved);
  - dt_preservation_db: DT near-active power minus NE-only near-active
    power over the frames where the FAR end is also active (true
    double-talk). Strongly negative = the processing suppressed the user;
    positive = residual echo added on top.
* clip_pct: % of capture samples with |x| >= 0.98.
"""
import json
import os
import sys
import wave

import numpy as np

SR = 48000
F = 960  # 20 ms
CLEAR = 0.4  # envelope correlation needed to trust a segment's own delay
# Fallback: median delay of the raw-microphone control run (env var).
FALLBACK_LAG = float(os.environ.get("AEC_LAB_FALLBACK_LAG", "1.37"))
HERE = os.path.dirname(os.path.abspath(__file__))


def wav(p):
    with wave.open(p) as w:
        return np.frombuffer(w.readframes(w.getnframes()), dtype="<i2").astype(
            np.float64) / 32768.0


def frames_db(x):
    n = len(x) // F
    if n == 0:
        return np.zeros(0)
    p = (x[: n * F].reshape(n, F) ** 2).mean(axis=1)
    return 10 * np.log10(np.maximum(p, 1e-12))


def power_db(x):
    return float(10 * np.log10(max((x ** 2).mean(), 1e-12))) if len(x) else None


def xcorr_lag(cap, ref, max_lag_s=3.0):
    """Lag (s) of ref inside cap, and normalised peak."""
    d = 6  # 48k -> 8k
    c = cap[::d].copy()
    r = ref[::d].copy()
    if len(c) < len(r) // 4 or not len(r):
        return None, 0.0
    n = 1
    while n < len(c) + len(r):
        n *= 2
    cc = np.fft.irfft(np.fft.rfft(c, n) * np.conj(np.fft.rfft(r, n)), n)
    maxl = int(max_lag_s * SR / d)
    seg = cc[: maxl + 1]
    k = int(np.argmax(np.abs(seg)))
    norm = np.sqrt((c ** 2).sum() * (r ** 2).sum()) or 1.0
    return k * d / SR, float(abs(seg[k]) / norm)


def env_lag(cap, ref, max_lag_s=4.0):
    """Lag (s) of ref inside cap from 20 ms log-energy envelopes (robust to
    codec / acoustic distortion where waveform correlation is weak), and
    the envelope correlation at that lag."""
    c = np.maximum(frames_db(cap), -80.0)
    r = np.maximum(frames_db(ref), -80.0)
    if len(c) < 50 or len(r) < 50:
        return None, 0.0
    best = (0.0, None)
    for lag in range(0, int(max_lag_s / 0.02) + 1):
        n = min(len(r), len(c) - lag)
        if n < 50:
            break
        a, b = c[lag:lag + n], r[:n]
        if a.std() == 0 or b.std() == 0:
            continue
        k = float(np.corrcoef(a, b)[0, 1])
        if k > best[0]:
            best = (k, lag * 0.02)
    return best[1], best[0]


def r1(v):
    return None if v is None else round(float(v), 1)


def env_corr(a_db, b_db, mask):
    if mask.sum() < 10:
        return None
    a, b = a_db[mask], b_db[mask]
    if a.std() == 0 or b.std() == 0:
        return None
    return float(np.corrcoef(a, b)[0, 1])


def analyse(run):
    segs = {}
    for name in sorted(os.listdir(run)):
        if name.endswith(".json") and "__" in name and not name.startswith("NOISY"):
            m = json.load(open(os.path.join(run, name)))
            m["cap"] = wav(os.path.join(run, name[:-5] + ".wav"))
            segs[m["label"]] = m
    refs = {}

    def ref(name):
        if name not in refs:
            refs[name] = wav(os.path.join(HERE, "refs", name))
        return refs[name]

    # 1) delays
    for m in segs.values():
        cap = m["cap"]
        m["far_lag"] = m["far_peak"] = None
        if m["far"]:
            start = int(m["far_start_rel_s"] * SR)
            lag, peak = env_lag(cap[max(start, 0):], ref(m["far"]))
            m["far_lag"], m["far_peak"] = lag, peak
    clear = [m["far_lag"] for m in segs.values()
             if m["far"] and m["far_peak"] and m["far_peak"] >= CLEAR]
    median_lag = float(np.median(clear)) if clear else FALLBACK_LAG

    def kind(label):
        return label.split("__", 1)[1]

    def off_for(m):
        for o in segs.values():
            if o.get("config") == "off" and kind(o["label"]) == kind(m["label"]):
                return o
        return None

    rows = []
    for m in segs.values():
        cap = m["cap"]
        cdb = frames_db(cap)
        pre = cap[: int(m["pre_s"] * SR)]
        row = {
            "label": m["label"], "config": m.get("config"), "order": m.get("order"),
            "kind": kind(m["label"]), "volume": m["volume"],
            "vol_read": m["state_after"]["capture"].get("vol"),
            "route": m["state_after"]["route"],
            "audio_mode": m["state_after"]["audio_mode"],
            "aec": m["state_after"]["processing"].get("aec"),
            "ns": m["state_after"]["processing"].get("ns"),
            "agc": m["state_after"]["processing"].get("agc"),
            "client_fx": m["state_after"]["capture"].get("client_fx"),
            "device_fx": m["state_after"]["capture"].get("device_fx"),
            "problems": m["state_after"]["problems"],
            "floor_dbfs": r1(power_db(pre)),
            "clip_pct": round(100 * float((np.abs(cap) >= 0.98).mean()), 3)
            if len(cap) else None,
        }
        # playback completeness (phone side)
        b, a = m["state_before"]["stats"], m["state_after"]["stats"]
        try:
            row["phone_received_s"] = r1(a["in_samples_s"] - b["in_samples_s"])
            row["phone_concealed_s"] = round(
                (a["in_concealed"] - b["in_concealed"]) / SR, 2)
            row["phone_lost_packets"] = a["in_lost"] - b["in_lost"]
        except (KeyError, TypeError):
            row["phone_received_s"] = None
        row["far_fed_s"] = r1(m["far_fed_s"])
        row["far_duration_s"] = m["far_duration_s"]
        row["capture_s"] = r1(m["capture_s"])
        perf = [p for p in m["perf"] if p.get("cpu_pct") is not None]
        row["cpu_pct_mean"] = r1(np.mean([p["cpu_pct"] for p in perf])) if perf else None
        row["cpu_pct_max"] = r1(max(p["cpu_pct"] for p in perf)) if perf else None
        pss = [p["pss_kb"] for p in m["perf"] if p.get("pss_kb")]
        row["pss_mb_max"] = r1(max(pss) / 1024) if pss else None
        temps = [p["battery_temp_dc"] for p in m["perf"] if p.get("battery_temp_dc")]
        row["battery_temp_c_max"] = r1(max(temps) / 10) if temps else None
        row["thermal_status"] = sorted({str(p.get("thermal_status")) for p in m["perf"]})

        if m["far"]:
            lag = m["far_lag"] if (m["far_peak"] or 0) >= CLEAR else None
            src = "own"
            if lag is None:
                o = off_for(m)
                if o and (o["far_peak"] or 0) >= CLEAR:
                    lag, src = o["far_lag"], "off_segment"
                else:
                    lag, src = median_lag, "run_median"
            row["delay_s"] = round(lag, 3)
            row["delay_source"] = src
            row["xcorr_peak"] = round(m["far_peak"] or 0, 3)
            r = ref(m["far"])
            start = int((m["far_start_rel_s"] + lag) * SR) // F
            rdb = frames_db(r)
            act = rdb > -45
            # Erode by 2 frames: tolerate +-40 ms of alignment error.
            act = act & np.roll(act, 1) & np.roll(act, -1) & np.roll(act, 2) & np.roll(act, -2)
            edge = int(0.5 * SR / F)
            act[:edge] = False
            act[-edge:] = False
            idx = np.nonzero(act)[0] + start
            idx = idx[(idx >= 0) & (idx < len(cdb))]
            fa = np.zeros(len(cdb), bool)
            fa[idx] = True
            m["far_active"] = fa
            if m["near"] is None:
                vals = cdb[fa]
                lin = 10 ** (vals / 10)
                row["residual_dbfs"] = r1(10 * np.log10(lin.mean())) if len(vals) else None
                row["residual_p50_dbfs"] = r1(np.percentile(vals, 50)) if len(vals) else None
                row["residual_p90_dbfs"] = r1(np.percentile(vals, 90)) if len(vals) else None
                row["residual_p99_dbfs"] = r1(np.percentile(vals, 99)) if len(vals) else None
                row["echo_return_db"] = r1(row["residual_dbfs"] - power_db(
                    r[np.repeat(act, F)[: len(r)]])) if len(vals) else None
                row["vad_risk_pct"] = r1(100 * (vals > -50).mean()) if len(vals) else None
                row["residual_over_floor_db"] = r1(
                    row["residual_dbfs"] - row["floor_dbfs"]) if len(vals) else None
        if m["near"]:
            n = ref(m["near"])
            ns = int((m["near_start_rel_s"] or 0) * SR)
            lag, peak = env_lag(cap[max(ns, 0):], n)
            row["near_delay_s"] = r1(lag) if lag is not None else None
            row["near_xcorr_peak"] = round(peak, 3)
            ndb = frames_db(n)
            nact = ndb > -45
            s0 = int(((m["near_start_rel_s"] or 0) + (lag or 0.3)) * SR) // F
            near_cap = np.full(len(nact), -120.0)
            take = min(len(nact), max(len(cdb) - s0, 0))
            near_cap[:take] = cdb[s0:s0 + take]
            row["ne_level_dbfs"] = r1(10 * np.log10(
                (10 ** (near_cap[nact] / 10)).mean())) if nact.any() else None
            row["ne_corr"] = round(env_corr(near_cap, ndb, nact) or 0, 3)
            m["near_cap"], m["near_act"] = near_cap, nact
            if m["far"]:
                fa = m["far_active"][s0:s0 + len(nact)]
                fa = np.pad(fa, (0, len(nact) - len(fa)))
                m["dt_mask"] = nact & fa
                row["dt_frames"] = int(m["dt_mask"].sum())
        rows.append(row)

    by_label = {r["label"]: r for r in rows}
    for r in rows:
        m = segs[r["label"]]
        o = off_for(m)
        if o and "residual_dbfs" in r and r["residual_dbfs"] is not None:
            ro = by_label[o["label"]].get("residual_dbfs")
            r["attenuation_vs_off_db"] = r1(ro - r["residual_dbfs"]) if ro is not None else None
        if m.get("far") and m.get("near"):
            ne = next((s for s in segs.values() if s.get("config") == m.get("config")
                       and s.get("order") == m.get("order")
                       and kind(s["label"]).startswith("NE")), None)
            mask = m.get("dt_mask")
            if mask is not None and mask.sum() > 10:
                # Near-end shape during double-talk, also without an NE-only
                # segment in the block (mic-distortion A/B matrix).
                r["dt_ne_corr"] = round(env_corr(m["near_cap"], frames_db(ref(m["near"])), mask) or 0, 3)
            if ne is not None and "near_cap" in ne:
                mask = m["dt_mask"]
                if mask.sum() > 10:
                    dt_p = 10 * np.log10((10 ** (m["near_cap"][mask] / 10)).mean())
                    ne_p = 10 * np.log10((10 ** (ne["near_cap"][mask] / 10)).mean())
                    r["dt_preservation_db"] = r1(dt_p - ne_p)
                    r["dt_ne_corr"] = round(env_corr(m["near_cap"], frames_db(ref(m["near"])), mask) or 0, 3)
                    r["ne_only_corr_same_frames"] = round(env_corr(ne["near_cap"], frames_db(ref(m["near"])), mask) or 0, 3)
    rows.sort(key=lambda r: (r["order"], r["kind"]))
    json.dump(rows, open(os.path.join(run, "metrics.json"), "w"), indent=1)
    return rows


COLS = ["label", "aec", "ns", "vol_read", "route", "floor_dbfs", "residual_dbfs",
        "residual_p50_dbfs", "residual_p90_dbfs", "residual_p99_dbfs", "echo_return_db", "attenuation_vs_off_db", "attenuation_vs_raw_db",
        "attenuation_vs_raw_p90_db",
        "vad_risk_pct", "ne_level_dbfs", "ne_corr", "dt_preservation_db",
        "dt_ne_corr", "ne_only_corr_same_frames", "delay_s", "delay_source",
        "phone_received_s", "far_fed_s", "phone_concealed_s", "cpu_pct_mean",
        "pss_mb_max", "battery_temp_c_max", "clip_pct", "problems"]


def add_raw(rows, raw_rows):
    """attenuation_vs_raw_db: residual of the raw-microphone control run
    (bypassVoiceProcessing, MIC source, no AEC/NS: the unprocessed echo at
    the same volume with the same reference) minus the config's residual.
    Power mean and p90 both, since the mean is dominated by a few peaks."""
    raw = {r["kind"]: r for r in raw_rows}
    for r in rows:
        x = raw.get(r["kind"])
        if not x or r.get("residual_dbfs") is None or x.get("residual_dbfs") is None:
            continue
        r["raw_residual_dbfs"] = x["residual_dbfs"]
        r["attenuation_vs_raw_db"] = r1(x["residual_dbfs"] - r["residual_dbfs"])
        r["attenuation_vs_raw_p90_db"] = r1(x["residual_p90_dbfs"] - r["residual_p90_dbfs"])
    return rows


def main():
    run = sys.argv[1]
    rows = analyse(run)
    if len(sys.argv) > 2:
        rows = add_raw(rows, analyse(sys.argv[2]))
        json.dump(rows, open(os.path.join(run, "metrics.json"), "w"), indent=1)
    print("\t".join(COLS))
    for r in rows:
        print("\t".join(str(r.get(c, "")) for c in COLS))


if __name__ == "__main__":
    sys.exit(main())
