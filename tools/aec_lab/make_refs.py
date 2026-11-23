"""Deterministic reference speech for the AEC lab (macOS `say`, Majed).

Far-end (what the "agent" plays): far_30.wav, far_60.wav, far_120.wav.
Near-end (what the "user" says, played from the Mac speaker): near_30.wav.
48 kHz, mono, 16-bit, exact length, RMS normalised over speech to -20 dBFS.
Hashes go to refs/refs.sha256 (committed); the WAVs stay local.

Usage: python make_refs.py
"""
import hashlib
import os
import subprocess
import sys
import tempfile
import wave

import numpy as np

SR = 48000
HERE = os.path.dirname(os.path.abspath(__file__))
OUT = os.path.join(HERE, "refs")

FAR = [
    "مرحبا بك. أنا المساعد، وهذا تسجيل ثابت لاختبار إلغاء الصدى.",
    "الجو اليوم معتدل، والرياح خفيفة، ودرجة الحرارة حول خمس وعشرين درجة.",
    "يمكنني مساعدتك في البحث عن المطاعم القريبة وحجز موعد ومعرفة الطريق.",
    "تذكر أن تشرب الماء بانتظام، وأن تأخذ استراحة قصيرة كل ساعة.",
    "الرقم واحد، الرقم اثنان، الرقم ثلاثة، الرقم أربعة، الرقم خمسة.",
    "هذه الجملة طويلة نسبيا وتحتوي على كلمات كثيرة لتغطية ترددات الكلام المختلفة.",
]
NEAR = [
    "لا، وقف لحظة من فضلك.",
    "مو هذا قصدي، أبغى شي ثاني.",
    "تمام، كمل.",
    "طيب، وش الوقت الحين؟",
]


def say(text, rate):
    with tempfile.TemporaryDirectory() as d:
        p = os.path.join(d, "s.wav")
        subprocess.run(
            ["say", "-v", "Majed", "-r", str(rate), "-o", p,
             "--file-format=WAVE", f"--data-format=LEI16@{SR}", text],
            check=True,
        )
        with wave.open(p) as w:
            assert w.getframerate() == SR and w.getnchannels() == 1
            x = np.frombuffer(w.readframes(w.getnframes()), dtype="<i2")
    return x.astype(np.float64) / 32768.0


def build(sentences, seconds, rate, gap_s):
    parts = [say(t, rate) for t in sentences]
    gap = np.zeros(int(gap_s * SR))
    out = []
    n = 0
    target = seconds * SR
    i = 0
    while n < target:
        seg = parts[i % len(parts)]
        out += [seg, gap]
        n += len(seg) + len(gap)
        i += 1
    x = np.concatenate(out)[:target]
    fade = int(0.02 * SR)
    x[-fade:] *= np.linspace(1, 0, fade)
    # Normalise speech RMS (20 ms frames above -50 dBFS) to -20 dBFS.
    f = x[: len(x) // 960 * 960].reshape(-1, 960)
    p = (f ** 2).mean(axis=1)
    active = p > 10 ** (-50 / 10)
    rms = np.sqrt(p[active].mean())
    x *= 10 ** (-20 / 20) / rms
    return np.clip(x, -1, 1)


def write(name, x):
    p = os.path.join(OUT, name)
    with wave.open(p, "wb") as w:
        w.setnchannels(1)
        w.setsampwidth(2)
        w.setframerate(SR)
        w.writeframes((x * 32767).astype("<i2").tobytes())
    return hashlib.sha256(open(p, "rb").read()).hexdigest()


def main():
    os.makedirs(OUT, exist_ok=True)
    lines = []
    for s in (30, 60, 120):
        lines.append(f"{write(f'far_{s}.wav', build(FAR, s, 175, 0.35))}  far_{s}.wav")
    lines.append(f"{write('near_30.wav', build(NEAR, 30, 190, 1.5))}  near_30.wav")
    open(os.path.join(OUT, "refs.sha256"), "w").write("\n".join(lines) + "\n")
    print("\n".join(lines))


if __name__ == "__main__":
    sys.exit(main())
