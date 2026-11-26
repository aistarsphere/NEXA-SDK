"""Aligned STT clips for the backend (mic-distortion lab, 2026-11-26).

  python stt_clips.py OUT_DIR captures/<run> [captures/<run> ...]

For every near-end-only segment (NE*, NC*) with analyze_mic.py metrics:
writes OUT_DIR/<run>__<label>.post.wav (post-APM: what the server's STT
receives before Hush) and .pre.wav (pre-APM tap), both trimmed to the
stimulus span (stimulus start - 0.2 s, 30.4 s long), 48 kHz mono int16, and
OUT_DIR/manifest.json: label, config, engine read-back, stimulus file,
offset of the stimulus in the full capture, and the reference text (the
sentences in the order the 30 s clip plays them; the last may be cut).
Audio stays LOCAL (OUT_DIR must be under captures/, git-ignored); only
the manifest may be shared.
"""
import json
import os
import sys
import wave

import numpy as np

from make_mic_refs import CONS, WORDS
from make_refs import NEAR, SR, say

HERE = os.path.dirname(os.path.abspath(__file__))
# (sentences, `say` rate, gap s) as built by make_refs.py / make_mic_refs.py
CLIPS = {"near_30.wav": (NEAR, 190, 1.5), "near_30_q.wav": (NEAR, 190, 1.5),
         "cons_30.wav": (CONS, 170, 1.0), "cons_30_q.wav": (CONS, 170, 1.0),
         "words_30.wav": (WORDS, 150, 0.45), "words_30_q.wav": (WORDS, 150, 0.45)}
# Segments whose 3 s pre-roll (before the stimulus) is louder than this are
# skipped: room noise / people in the room (env NEXA_LAB_MAX_FLOOR, dBFS).
MAX_FLOOR = float(os.environ.get("NEXA_LAB_MAX_FLOOR", "0"))


def script(name, seconds=30.0):
    sentences, rate, gap = CLIPS[name]
    dur = [len(say(t, rate)) / SR for t in sentences]
    out, t, i = [], 0.0, 0
    while t < seconds:
        k = i % len(sentences)
        out.append({"start_s": round(t, 2), "text": sentences[k],
                    "cut": t + dur[k] > seconds})
        t += dur[k] + gap
        i += 1
    return out


def read(p):
    with wave.open(p) as w:
        return np.frombuffer(w.readframes(w.getnframes()), "<i2")


def write(p, x):
    with wave.open(p, "wb") as w:
        w.setnchannels(1)
        w.setsampwidth(2)
        w.setframerate(SR)
        w.writeframes(x.astype("<i2").tobytes())


def main():
    out_dir, runs = sys.argv[1], sys.argv[2:]
    os.makedirs(out_dir, exist_ok=True)
    scripts, manifest = {}, []
    for run in runs:
        tag = os.path.basename(run.rstrip("/"))
        floors = {b["label"]: b.get("floor_dbfs") for b in
                  json.load(open(os.path.join(run, "metrics.json")))}
        for x in json.load(open(os.path.join(run, "mic_metrics.json"))):
            if not x["kind"].startswith(("NE", "NC", "NW")) or x.get("lag_stim_post_s") is None:
                continue
            if (floors.get(x["label"]) or -120) > MAX_FLOOR:
                continue
            m = json.load(open(os.path.join(run, x["label"] + ".json")))
            near = m["near"]
            if near not in scripts:
                scripts[near] = script(near)
            a = int((x["lag_stim_post_s"] - 0.2) * SR)
            n = int(30.4 * SR)
            post = read(os.path.join(run, x["label"] + ".wav"))
            pre = read(os.path.join(run, x["label"] + ".pre.wav"))
            s = int(round(x["lag_pre_post_s"] * SR))  # post[t] ~ pre[t + s]
            base = f"{tag}__{x['label']}"
            write(os.path.join(out_dir, base + ".post.wav"), post[max(a, 0):a + n])
            write(os.path.join(out_dir, base + ".pre.wav"), pre[max(a + s, 0):a + s + n])
            manifest.append({
                "clip": base, "run": tag, "label": x["label"], "config": x["config"],
                "readback": {k[3:]: x.get(k) for k in x if k.startswith("rb_")},
                "stimulus": near, "stimulus_offset_in_capture_s": x["lag_stim_post_s"],
                "clip_starts_0_2_s_before_stimulus": True,
                "segment_utc_end": m["utc_end"],
                "post_rms_dbfs": x.get("post_rms_dbfs"), "pre_rms_dbfs": x.get("pre_rms_dbfs"),
                "preroll_floor_dbfs": floors.get(x["label"]),
            })
    json.dump({"note": "Audio stays local (captures/, git-ignored). Reference text: "
                       "macOS `say -v Majed` (Modern Standard Arabic TTS), not Iraqi, not human.",
               "scripts": scripts, "clips": manifest},
              open(os.path.join(out_dir, "manifest.json"), "w"), indent=1, ensure_ascii=False)
    print(f"{len(manifest)} clips -> {out_dir}")


if __name__ == "__main__":
    sys.exit(main())
