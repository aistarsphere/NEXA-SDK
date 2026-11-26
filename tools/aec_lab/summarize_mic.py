"""Summary of mic-distortion lab runs (after analyze.py and analyze_mic.py).

  python summarize_mic.py OUT_DIR captures/<run1> captures/<run2> ...

Writes OUT_DIR/summary.csv (one row per run x config block x segment
kind) and prints Markdown tables.
Configs are labelled by run and position (r1, "5:A" = the 6th config
block of run 1): repeats are listed separately, never averaged, since the
platform path state differed between blocks (see the report).
"""
import csv
import json
import os
import sys

import numpy as np

NEAR = ["pre_rms_dbfs", "post_rms_dbfs", "gain_median_db", "gain_std_db",
        "pump_db", "gain_range_db", "slope_post_vs_pre", "pre_crest_db",
        "post_crest_db", "post_peak_dbfs", "pre_clip_pct", "post_clip_pct",
        "post_clip98_pct", "pre_gap_dbfs", "pre_snr_db", "pre_hb_db", "post_hb_db",
        "hb_post_minus_pre_db", "hb_pre_minus_stim_db", "pre_env_corr",
        "post_env_corr", "pre_dr_db", "post_dr_db", "slope_pre_vs_stim",
        "pre_lo_mean_dbfs", "pre_mid_mean_dbfs", "pre_hb_mean_dbfs",
        "pre_mid_median_dbfs", "pre_hb_median_dbfs", "post_mid_mean_dbfs",
        "post_hb_mean_dbfs", "post_mid_median_dbfs", "post_hb_median_dbfs"]
FAR = ["pre_residual_p90_dbfs", "post_residual_p50_dbfs", "post_residual_p90_dbfs",
       "post_residual_p99_dbfs", "post_vad_risk_pct", "residual_gain_db"]
DT = ["dt_ne_corr", "ne_only_corr_same_frames", "dt_preservation_db"]
READ = ["rb_aec", "rb_ns", "rb_agc", "rb_hpf", "rb_agc_sw", "rb_client_fx",
        "rb_device_fx", "rb_route", "rb_audio_mode"]


def main():
    out_dir, runs = sys.argv[1], sys.argv[2:]
    os.makedirs(out_dir, exist_ok=True)
    groups = {}
    for ri, run in enumerate(runs, 1):
        mic = json.load(open(os.path.join(run, "mic_metrics.json")))
        base = {x["label"]: x for x in json.load(open(os.path.join(run, "metrics.json")))}
        for x in mic:
            b = base.get(x["label"], {})
            key = (f"r{ri}", f"{x['order']}:{x['config']}", x["kind"])
            g = groups.setdefault(key, {"rows": [], "read": set()})
            g["rows"].append({**x, **{k: b.get(k) for k in DT}})
            g["read"].add(tuple(str(x.get(k)) for k in READ))
    rows = []
    for (run, cfg, kind), g in sorted(groups.items()):
        r = {"run": run, "config": cfg, "kind": kind, "n": len(g["rows"]),
             "readback": " | ".join(sorted("/".join(t) for t in g["read"]))}
        for k in NEAR + FAR + DT:
            v = [x.get(k) for x in g["rows"] if isinstance(x.get(k), (int, float))]
            if v:
                r[k] = round(float(np.mean(v)), 2)
                if len(v) > 1:
                    r[k + "_spread"] = round(float(np.max(v) - np.min(v)), 2)
        rows.append(r)
    keys = []
    for r in rows:
        for k in r:
            if k not in keys:
                keys.append(k)
    with open(os.path.join(out_dir, "summary.csv"), "w", newline="") as f:
        w = csv.DictWriter(f, fieldnames=keys)
        w.writeheader()
        w.writerows(rows)
    for kinds, cols in ((("NE30_v3", "NEQ30_v3", "NC30_v3", "NCQ30_v3"), NEAR[:12]),
                        (("NE30_v3", "NEQ30_v3", "NC30_v3", "NCQ30_v3"), NEAR[12:24]),
                        (("NE30_v3", "NEQ30_v3", "NC30_v3", "NCQ30_v3"), NEAR[24:]),
                        (("S30_v3",), FAR), (("DT60_v3",), DT)):
        print("\n| run | cfg | kind | n | " + " | ".join(cols) + " |")
        print("|" + "---|" * (4 + len(cols)))
        for r in rows:
            if r["kind"] in kinds:
                print(f"| {r['run']} | {r['config']} | {r['kind']} | {r['n']} | "
                      + " | ".join(str(r.get(c, "")) for c in cols) + " |")


if __name__ == "__main__":
    sys.exit(main())
