"""Near-end references for the microphone-distortion lab (2026-11-26).

* cons_30.wav: consonant-dense Arabic (macOS `say -v Majed`; Modern
  Standard Arabic TTS, NOT Iraqi speech and not a human voice), 30 s,
  speech RMS -20 dBFS, like near_30.wav.
* words_30.wav: isolated Arabic words (word-initial stops, emphatics,
  fricatives; WORDS), 0.45 s apart, same TTS and normalisation.
* near_30_q.wav, cons_30_q.wav, words_30_q.wav: the same clips 15 dB quieter (-35 dBFS
  speech RMS): a quiet / distant talker, where a gain controller adds
  the most gain.
48 kHz mono 16-bit. Hashes go to refs/mic_refs.sha256 (committed); the
WAVs stay local. The text is kept here (CONS) for an STT comparison.

Usage: python make_mic_refs.py   (after make_refs.py)
"""
import os
import sys
import wave

import numpy as np

from make_refs import OUT, build, write

CONS = [
    "قال الشيخ صالح: خذ الكتاب من الصف الثالث.",
    "ثلاثة قطط صغيرة قفزت فوق السقف.",
    "شكرا جزيلا، سأتصل بك بعد ساعتين تقريبا.",
    "ضع الصحن فوق الطاولة قرب الشباك.",
    "حجزت تذكرتين للقطار السريع غدا صباحا.",
    "خفف السرعة قبل التقاطع الثاني.",
]


# Isolated words (0.45 s gaps) so every word starts after silence: word-
# initial stops / emphatics give measurable onsets (bursts), and the
# fricative-initial words give frication frames. Grouped by class.
WORDS = [
    # stops (plain)
    "باب", "تين", "دار", "كتاب", "قلم", "بقرة", "تمر", "دقيق",
    # emphatics (stops and fricatives)
    "طبق", "ضوء", "صبر", "ظهر", "طريق", "ضرب", "صوت", "ظل",
    # fricatives
    "سمك", "شمس", "زيت", "ثوب", "ذهب", "فجر", "خبز", "حليب", "هواء", "غيم",
]


def load(name):
    with wave.open(os.path.join(OUT, name)) as w:
        return np.frombuffer(w.readframes(w.getnframes()), "<i2") / 32767.0


def main():
    lines = [f"{write('cons_30.wav', build(CONS, 30, 170, 1.0))}  cons_30.wav",
             f"{write('words_30.wav', build(WORDS, 30, 150, 0.45))}  words_30.wav"]
    q = 10 ** (-15 / 20)
    for name in ("near_30.wav", "cons_30.wav", "words_30.wav"):
        out = name.replace(".wav", "_q.wav")
        lines.append(f"{write(out, load(name) * q)}  {out}")
    open(os.path.join(OUT, "mic_refs.sha256"), "w").write("\n".join(lines) + "\n")
    print("\n".join(lines))


if __name__ == "__main__":
    sys.exit(main())
