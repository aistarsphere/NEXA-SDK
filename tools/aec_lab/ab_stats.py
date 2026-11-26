"""A/B statistics over repeated config blocks (mic-distortion phase 2/3).

  python ab_stats.py captures/<run> [...]   -> prints a per config x segment-kind
  table (mean, min..max over the blocks) and writes ab_stats.json in the
  first run folder.

Metrics: WebRTC gain (post - pre median), gain std, gain on the between-
word gaps (post_gap - pre_gap), fricative-vs-vowel and burst-vs-vowel gain
change (level-independent clarity proxies), 2-8 kHz tilt change, envelope
correlation post; S30: residual-echo gain post - pre (room-noise
independent: both sides carry the same room), post p90 and VAD-risk with
the pre-roll floor; DT60: near-end correlation in double-talk with the
pre-roll floor. Segments with a pre-roll floor above -55 dBFS (room noise)
are flagged ("noisy") and listed separately for echo / double-talk.
"""
import json
import os
import sys

import numpy as np

NEAR = ["gain_median_db", "gain_std_db", "gap_gain_db", "wg_cvr_change_db",
        "wg_burst_vs_vowel_db", "hb_post_minus_pre_db", "post_env_corr",
        "pre_env_corr", "pre_rms_dbfs", "post_rms_dbfs", "post_peak_dbfs",
        "post_clip98_pct", "pump_db"]
FAR = ["residual_gain_db", "post_residual_p90_dbfs", "post_vad_risk_pct",
       "pre_residual_p90_dbfs"]


def agg(vals):
    v = [x for x in vals if isinstance(x, (int, float))]
    if not v:
        return None
    return {"mean": round(float(np.mean(v)), 2), "min": round(min(v), 2),
            "max": round(max(v), 2), "n": len(v)}


def main():
    groups = {}
    for run in sys.argv[1:]:
        tag = os.path.basename(run.rstrip("/"))
        base = {x["label"]: x for x in json.load(open(os.path.join(run, "metrics.json")))}
        for x in json.load(open(os.path.join(run, "mic_metrics.json"))):
            b = base.get(x["label"], {})
            x = dict(x)
            x["floor"] = b.get("floor_dbfs")
            x["dt_ne_corr"] = b.get("dt_ne_corr")
            if x.get("pre_gap_dbfs") is not None and x.get("post_gap_dbfs") is not None:
                x["gap_gain_db"] = x["post_gap_dbfs"] - x["pre_gap_dbfs"]
            noisy = (x["floor"] or -120) > -55
            kind = x["kind"]
            if kind.startswith(("S30", "DT60")):
                kind += "_noisy" if noisy else "_clean"
            groups.setdefault((tag, x["config"], kind), []).append(x)
        for l, b in base.items():  # DT rows have no mic_metrics near-end entry
            if "DT60" in l and not any(l == r["label"] for g in groups.values() for r in g):
                pass
    out = {}
    for (tag, cfg, kind), xs in sorted(groups.items()):
        keys = NEAR if kind[:2] in ("NW", "NC", "NE") else FAR + ["dt_ne_corr", "floor"]
        out[f"{tag}|{cfg}|{kind}"] = {k: agg([x.get(k) for x in xs]) for k in keys}
        s = " ".join(f"{k}={v['mean']}[{v['min']}..{v['max']}]" for k, v in out[f"{tag}|{cfg}|{kind}"].items() if v)
        print(f"{tag} {cfg:6s} {kind:14s} n={len(xs)} {s}")
    json.dump(out, open(os.path.join(sys.argv[1], "ab_stats.json"), "w"), indent=1)


if __name__ == "__main__":
    sys.exit(main())
