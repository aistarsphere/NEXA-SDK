"""Per-word onset analysis for words_30 (stops / emphatics / fricatives).

  python word_onsets.py captures/<run> [...]  -> word_onsets.json in the first
  run folder + table

For each NW30 / NWQ30 segment and each word of make_mic_refs.WORDS (start
times from the TTS durations, as stt_clips.script), frames are taken on the
post-APM timeline (stimulus aligned as in analyze_mic):
* onset = first 60 ms of the word, body = 100-400 ms into the word;
* webrtc_onset_vs_body_db = (post - pre)_onset - (post - pre)_body: < 0
  when WebRTC's processing lowers word onsets relative to the word body;
* pre_onset_vs_body_db / post_onset_vs_body_db: onset level minus body
  level against the same quantity in the stimulus (HAL + room, and the
  whole chain), i.e. how much of the onset survives relative to the vowel.
Words: indices 0-7 stops, 8-15 emphatics, 16-25 fricatives (the 26th word
does not fit in 30 s).
"""
import json
import os
import sys

import numpy as np

import analyze_mic as am
from stt_clips import script

GROUPS = [("stop", range(0, 8)), ("emphatic", range(8, 16)), ("fricative", range(16, 26))]


def seg(run, label):
    m = json.load(open(os.path.join(run, label + ".json")))
    x = next(r for r in json.load(open(os.path.join(run, "mic_metrics.json")))
             if r["label"] == label)
    post = am.wav(os.path.join(run, label + ".wav"))
    pre = am.shift(am.wav(os.path.join(run, label + ".pre.wav")), x["lag_pre_post_s"], len(post))
    stim = am.wav(os.path.join(am.HERE, "refs", m["near"]))
    stim_a = am.shift(np.concatenate([np.zeros(int(x["lag_stim_post_s"] * am.SR)), stim]), 0, len(post))
    return m, x, am.fdb(pre), am.fdb(post), am.fdb(stim_a), x["lag_stim_post_s"]


def main():
    words = script("words_30.wav")
    rows = []
    for run in sys.argv[1:]:
        for name in sorted(os.listdir(run)):
            if not (name.endswith(".json") and ("__NW30" in name or "__NWQ30" in name)) or name.startswith("NOISY"):
                continue
            label = name[:-5]
            m, x, e, o, s, lag = seg(run, label)
            res = {"run": os.path.basename(run), "label": label, "config": m["config"]}
            for g, idx in GROUPS:
                w, pe, po = [], [], []
                for i in idx:
                    if i >= len(words):
                        continue
                    k = int(round((lag + words[i]["start_s"]) / 0.02))
                    # refine onset: first frame within 120 ms above stim peak - 25 dB
                    win = s[k:k + 6]
                    if len(win) == 0:
                        continue
                    k += int(np.argmax(win > win.max() - 25))
                    on, body = slice(k, k + 3), slice(k + 5, k + 20)
                    if body.stop > len(o):
                        continue
                    lin = lambda v: 10 * np.log10(np.mean(10 ** (v / 10)))
                    so, sb = lin(s[on]), lin(s[body])
                    eo, eb, oo, ob = lin(e[on]), lin(e[body]), lin(o[on]), lin(o[body])
                    w.append((oo - eo) - (ob - eb))
                    pe.append((eo - eb) - (so - sb))
                    po.append((oo - ob) - (so - sb))
                if w:
                    res[g] = {"n": len(w), "webrtc_onset_vs_body_db": round(float(np.median(w)), 2),
                              "pre_onset_vs_body_db": round(float(np.median(pe)), 2),
                              "post_onset_vs_body_db": round(float(np.median(po)), 2)}
            rows.append(res)
            print(res["run"][-6:], label, {g: res.get(g) for g, _ in GROUPS})
    json.dump(rows, open(os.path.join(sys.argv[1], "word_onsets.json"), "w"), indent=1)


if __name__ == "__main__":
    sys.exit(main())
