"""OS read-back of the capture route from the lab's dumpsys snapshots.

  python route_readback.py captures/<run>   -> route_readback.json + stdout

For every <label>.media.audio_flinger.txt: the RECORD threads with an
active track (input device, audio source, input flags, channels, rate)
and their effect chains (effect name, implementor, UUID, enabled state,
flags). For every <label>.audio.txt: the RecordActivityMonitor lines of
this app (source, client / device effects, silenced). Numbers and names
only; no audio.
"""
import json
import os
import re
import sys

PKG = "com.nexa.nexa_example"


def flinger(txt):
    threads = []
    for block in re.split(r"\n(?=-?\s*Input thread )", txt)[1:]:
        if not re.search(r"\n\s+yes\s+\d+", block):
            continue  # no active track
        t = {}
        for key, pat in (("input_device", r"Input device: (.*)"),
                         ("audio_source", r"Audio source: (.*)"),
                         ("stream_flags", r"AudioStreamIn: \S+ flags (.*)"),
                         ("sample_rate", r"Sample rate: (.*)"),
                         ("channel_mask", r"Channel mask: (.*)")):
            m = re.search(pat, block)
            t[key] = m.group(1).strip() if m else None
        effects = []
        for e in re.split(r"Effect ID \d+:", block)[1:]:
            st = re.search(r"\n\s*\d+\s+\d+\s+([yn])\s+([yn])\s+([yn])", e)
            d = {
                "uuid": (re.search(r"UUID: (\S+)", e) or [None, None])[1],
                "type": (re.search(r"TYPE: (\S+)", e) or [None, None])[1],
                "name": (re.search(r"- name: (.*)", e) or [None, None])[1],
                "implementor": (re.search(r"- implementor: (.*)", e) or [None, None])[1],
                "flags": (re.search(r"- flags: (.*)", e) or [None, None])[1],
                "registered_enabled_suspended": "".join(st.groups()) if st else None,
            }
            effects.append({k: (v.strip() if isinstance(v, str) else v) for k, v in d.items()})
        t["effects"] = effects
        threads.append(t)
    return threads


def audio(txt):
    lines = [l.strip() for l in txt.splitlines()
             if "session:" in l and PKG in l and "source client=" in l]
    return lines


def main():
    run = sys.argv[1]
    out = {}
    for name in sorted(os.listdir(run)):
        if name.endswith(".media.audio_flinger.txt"):
            label = name[: -len(".media.audio_flinger.txt")]
            out.setdefault(label, {})["record_threads"] = flinger(open(os.path.join(run, name)).read())
        elif name.endswith(".audio.txt"):
            label = name[: -len(".audio.txt")]
            out.setdefault(label, {})["record_activity"] = audio(open(os.path.join(run, name)).read())
    json.dump(out, open(os.path.join(run, "route_readback.json"), "w"), indent=1, ensure_ascii=False)
    print(json.dumps(out, indent=1, ensure_ascii=False))


if __name__ == "__main__":
    sys.exit(main())
