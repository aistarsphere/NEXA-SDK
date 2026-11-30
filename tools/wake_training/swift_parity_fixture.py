"""Reference numbers for the macOS helper's Swift wake engine.

Writes apps/ameer-assistance-app/macos/AmeerHelper/Tests/WakeEngineTests/Fixtures/parity.json:
  * head scores of the shipped amir.bin on fixed inputs (numpy float64 forward
    pass, independent of the Swift/Kotlin code), and
  * per-window scores of the full streaming pipeline (the Android detector's
    chunking: 1280-sample chunks, 480 samples of int16-scale left context,
    first chunk skipped, 76 mel frames, 16 embeddings) on the fixture WAV,
    computed with onnxruntime (Python) on the same feature models.

    .venv/bin/python swift_parity_fixture.py [clip.wav]

The WAV is a synthetic macOS voice (no person's audio).
"""
import json
import struct
import sys
import wave
from pathlib import Path

import numpy as np

import wakefeat

ROOT = Path(__file__).resolve().parents[2]
ASSETS = ROOT / "packages/star_sphere_assistant/android/src/main/assets/nexa_assistant/wake"
FIX = ROOT / "apps/ameer-assistance-app/macos/AmeerHelper/Tests/WakeEngineTests/Fixtures"


def load_head(path):
    b = path.read_bytes()
    assert b[:5] == b"AMRW\x01"
    n_in, n_h = struct.unpack_from("<ii", b, 5)
    f = np.frombuffer(b, "<f4", offset=13)
    o = 0

    def take(n):
        nonlocal o
        v = f[o : o + n]
        o += n
        return v.astype(np.float64)

    mu, sd = take(n_in), take(n_in)
    w1 = take(n_in * n_h).reshape(n_in, n_h)
    b1, w2, b2 = take(n_h), take(n_h), take(1)[0]

    def score(x):
        h = np.maximum(((np.asarray(x, np.float64) - mu) / sd) @ w1 + b1, 0)
        return float(1 / (1 + np.exp(-(h @ w2 + b2))))

    return n_in, n_h, score, f[: 2 * n_in]


def head_input(k, n_in, musd):
    # mu + sd * t with t in [-0.5, 0.5]; float32 steps reproduced in Swift.
    i = np.arange(n_in, dtype=np.int64)
    t = ((i * 7919 + k * 104729) % 2001 - 1000).astype(np.float32) / np.float32(2000)
    mu, sd = musd[:n_in].astype(np.float32), musd[n_in:].astype(np.float32)
    return mu + sd * (t * np.float32(k + 1))


def stream_scores(audio, score):
    chunk, ctx = 1280, 480
    context = np.zeros(ctx, np.float32)
    have = False
    mel, emb, out = [], [], []
    for start in range(0, len(audio) - chunk + 1, chunk):
        c = audio[start : start + chunk]
        x = np.concatenate([context, c * np.float32(32767)]).astype(np.float32)
        context = (c[chunk - ctx :] * np.float32(32767)).astype(np.float32)
        if not have:
            have = True
            continue
        mel.extend(wakefeat.mel_frames(x))
        mel = mel[-76:]
        if len(mel) < 76:
            continue
        e = wakefeat._emb.run(None, {wakefeat._emb.get_inputs()[0].name: np.array(mel, np.float32)[None, :, :, None]})[0]
        emb.append(e.reshape(96))
        emb = emb[-16:]
        if len(emb) < 16:
            continue
        out.append(score(np.concatenate(emb)))
    return out


def main():
    wav_path = Path(sys.argv[1]) if len(sys.argv) > 1 else FIX / "amir_majed.wav"
    n_in, n_h, score, musd = load_head(ASSETS / "amir.bin")
    with wave.open(str(wav_path)) as w:
        assert w.getframerate() == 16000 and w.getnchannels() == 1 and w.getsampwidth() == 2
        pcm = np.frombuffer(w.readframes(w.getnframes()), "<i2")
    audio = (pcm.astype(np.float32) / np.float32(32768))
    fixture = {
        "head": "amir.bin",
        "n_in": n_in,
        "n_hidden": n_h,
        "head_scores": [score(head_input(k, n_in, musd)) for k in range(4)],
        "wav": wav_path.name,
        "stream_scores": stream_scores(audio, score),
    }
    FIX.mkdir(parents=True, exist_ok=True)
    (FIX / "parity.json").write_text(json.dumps(fixture, indent=1) + "\n")
    print(f"windows={len(fixture['stream_scores'])} max={max(fixture['stream_scores']):.4f}")


if __name__ == "__main__":
    main()
