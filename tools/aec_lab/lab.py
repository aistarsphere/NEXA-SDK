"""AEC lab runner (LOCAL ONLY, development).

Joins the local LiveKit dev server (server.yaml) as the agent
(`nexa-agent-aeclab`), publishes deterministic reference speech
(refs/far_*.wav) as the agent's audio track, records the phone's outgoing
microphone track (post on-device processing: exactly what the real server
would receive), plays near-end speech (refs/near_30.wav) from this Mac's
speaker for double-talk, and drives the phone's lab session over RPC
(processing mode, state). Phone volume via adb. CPU / memory via adb.

Raw captures stay in captures/ (git-ignored, local only). Only metrics
(analyze.py) are committed.

  python lab.py token                 print the phone's lab token (24 h)
  python lab.py run --serial S [--configs automatic,software,off] [--quick]
"""
import argparse
import asyncio
import datetime as dt
import json
import os
import subprocess
import sys
import threading
import time
import wave

import numpy as np
from livekit import api, rtc

HERE = os.path.dirname(os.path.abspath(__file__))
URL = "ws://127.0.0.1:7880"
ROOM = "aec-lab"
AGENT = "nexa-agent-aeclab"
PHONE = "phone"
SR = 48000
FRAME = 480  # 10 ms
PKG = "com.nexa.nexa_example"


def token(identity, ttl_h=24):
    return (
        api.AccessToken("devkey", "secret")
        .with_identity(identity)
        .with_grants(api.VideoGrants(room_join=True, room=ROOM))
        .with_ttl(dt.timedelta(hours=ttl_h))
        .to_jwt()
    )


def load(name):
    with wave.open(os.path.join(HERE, "refs", name)) as w:
        x = np.frombuffer(w.readframes(w.getnframes()), dtype="<i2")
    return x.copy()


def now_utc():
    return dt.datetime.now(dt.timezone.utc).isoformat(timespec="milliseconds")


class Adb:
    def __init__(self, serial):
        self.serial = serial

    def sh(self, *args, timeout=15):
        r = subprocess.run(
            ["adb", "-s", self.serial, "shell", *args],
            capture_output=True, text=True, timeout=timeout,
        )
        return r.stdout.replace("\r", "")

    def set_volume(self, n):
        self.sh("cmd", "media_session", "volume", "--stream", "0", "--set", str(n))

    def call_state_ok(self):
        """Phone has no telephony call (the lab itself owns the audio mode)."""
        out = self.sh("dumpsys", "telephony.registry")
        states = {l.strip() for l in out.splitlines() if "mCallState=" in l}
        return bool(states) and all(s == "mCallState=0" for s in states)

    def perf(self):
        pid = self.sh("pidof", PKG).strip()
        cpu = pss = None
        if pid:
            for line in self.sh("top", "-b", "-n", "1", "-p", pid).splitlines():
                f = line.split()
                if f and f[0] == pid and len(f) > 8:
                    try:
                        cpu = float(f[8])
                    except ValueError:
                        pass
            for line in self.sh("dumpsys", "meminfo", PKG, timeout=30).splitlines():
                if "TOTAL PSS:" in line:
                    pss = int(line.split("TOTAL PSS:")[1].split()[0])
                    break
        b = self.sh("dumpsys", "battery")
        temp = next((int(l.split(":")[1]) for l in b.splitlines()
                     if l.strip().startswith("temperature:")), None)
        th = next((l.split(":")[1].strip() for l in
                   self.sh("dumpsys", "thermalservice").splitlines()
                   if "Thermal Status" in l), None)
        return {"cpu_pct": cpu, "pss_kb": pss, "battery_temp_dc": temp,
                "thermal_status": th}


class PerfSampler(threading.Thread):
    def __init__(self, adb, every=5.0):
        super().__init__(daemon=True)
        self.adb, self.every = adb, every
        self.samples = []
        self.stop_ev = threading.Event()

    def run(self):
        while not self.stop_ev.is_set():
            try:
                s = self.adb.perf()
                s["t"] = time.monotonic()
                self.samples.append(s)
            except Exception:  # noqa: BLE001 - sampling is best effort
                pass
            self.stop_ev.wait(self.every)


class Lab:
    def __init__(self, adb, out_dir):
        self.adb = adb
        self.out_dir = out_dir
        self.room = rtc.Room()
        self.source = rtc.AudioSource(SR, 1)
        self.queue = []  # pending int16 chunks for the feeder
        self.lock = asyncio.Lock()
        self.rec = None  # list of (t_arrival, int16 array) while recording
        self.fed = []  # (t_pushed, n_samples, is_signal)
        self.phone_track = asyncio.Event()

    async def start(self):
        @self.room.on("track_subscribed")
        def _on(track, pub, participant):
            if participant.identity == PHONE and track.kind == rtc.TrackKind.KIND_AUDIO:
                asyncio.ensure_future(self._record(track))
                self.phone_track.set()

        await self.room.connect(URL, token(AGENT))
        tr = rtc.LocalAudioTrack.create_audio_track("agent-voice", self.source)
        opts = rtc.TrackPublishOptions()
        opts.source = rtc.TrackSource.SOURCE_MICROPHONE
        await self.room.local_participant.publish_track(tr, opts)
        asyncio.ensure_future(self._feeder())

    async def _record(self, track):
        stream = rtc.AudioStream(track, sample_rate=SR, num_channels=1)
        async for ev in stream:
            if self.rec is not None:
                a = np.frombuffer(bytes(ev.frame.data), dtype="<i2").copy()
                self.rec.append((time.monotonic(), a))

    async def _feeder(self):
        """Continuous 10 ms frames: reference speech when queued, else
        digital silence (as an agent between turns)."""
        silence = np.zeros(FRAME, dtype="<i2")
        while True:
            chunk = self.queue.pop(0) if self.queue else None
            data = chunk if chunk is not None else silence
            f = rtc.AudioFrame(data.tobytes(), SR, 1, FRAME)
            await self.source.capture_frame(f)
            self.fed.append((time.monotonic(), chunk is not None))

    def enqueue(self, x):
        n = len(x) // FRAME * FRAME
        self.queue.extend(x[:n].reshape(-1, FRAME))

    async def rpc(self, method, payload=None, timeout=20):
        r = await self.room.local_participant.perform_rpc(
            destination_identity=PHONE, method=method,
            payload=json.dumps(payload or {}), response_timeout=timeout,
        )
        return json.loads(r)

    async def segment(self, label, far=None, near=None, near_at=0.0,
                      volume=3, pre=3.0, post=3.0, meta=None):
        """One measured segment. far: reference name or None (silence);
        near: near-end reference played from the Mac speaker at near_at
        seconds after the far-end starts (or after pre-roll)."""
        if not self.adb.call_state_ok():
            raise SystemExit("STOP: telephony call state is not idle")
        self.adb.set_volume(volume)
        # Some phones play a volume tone; keep it out of the pre-roll floor.
        await asyncio.sleep(3.0)
        before = await self.rpc("lab.state")
        perf = PerfSampler(self.adb)
        perf.start()
        self.rec = []
        self.fed = []
        t_rec = time.monotonic()
        await asyncio.sleep(pre)
        x = load(far) if far else None
        dur = len(x) / SR if x is not None else 30.0
        t_far = time.monotonic()
        if x is not None:
            self.enqueue(x)
        t_near = None
        player = None
        if near:
            await asyncio.sleep(near_at)
            t_near = time.monotonic()
            player = subprocess.Popen(
                ["afplay", os.path.join(HERE, "refs", near)])
            rest = dur - near_at
        else:
            rest = dur
        await asyncio.sleep(max(rest, 0) + post)
        if player:
            player.wait(timeout=60)
        rec, self.rec = self.rec, None
        perf.stop_ev.set()
        after = await self.rpc("lab.state")
        # Save capture (LOCAL ONLY) and metadata.
        cap = np.concatenate([a for _, a in rec]) if rec else np.zeros(0, "<i2")
        first_t = rec[0][0] - len(rec[0][1]) / SR if rec else t_rec
        path = os.path.join(self.out_dir, f"{label}.wav")
        with wave.open(path, "wb") as w:
            w.setnchannels(1)
            w.setsampwidth(2)
            w.setframerate(SR)
            w.writeframes(cap.tobytes())
        fed_signal = sum(1 for _, s in self.fed if s) * FRAME / SR
        first_signal = next((t for t, s in self.fed if s), None)
        m = {
            "label": label, "utc_end": now_utc(), "far": far, "near": near,
            "volume": volume, "pre_s": pre, "post_s": post,
            "far_start_rel_s": (first_signal - FRAME / SR - first_t)
            if first_signal else (t_far - first_t),
            "far_enqueue_rel_s": t_far - first_t,
            "near_start_rel_s": (t_near - first_t) if t_near else None,
            "far_duration_s": dur if x is not None else 0.0,
            "far_fed_s": fed_signal,
            "capture_s": len(cap) / SR,
            "state_before": before, "state_after": after,
            "perf": perf.samples, **(meta or {}),
        }
        json.dump(m, open(os.path.join(self.out_dir, f"{label}.json"), "w"),
                  indent=1, default=str)
        print(f"[{now_utc()}] {label}: capture {m['capture_s']:.1f}s "
              f"fed {fed_signal:.1f}/{m['far_duration_s']:.1f}s "
              f"aec={after['processing'].get('aec')} vol={after['capture'].get('vol')}"
              f" route={after['route']} problems={after['problems']}", flush=True)
        return m


MATRIX = [
    # (label, far, near, near_at, volume)
    ("S30_v3", "far_30.wav", None, 0, 3),
    ("S60_v3", "far_60.wav", None, 0, 3),
    ("S120_v3", "far_120.wav", None, 0, 3),
    ("S30_v1", "far_30.wav", None, 0, 1),
    ("S30_v5", "far_30.wav", None, 0, 5),
    ("NE30_v3", None, "near_30.wav", 0, 3),
    ("DT60_v1", "far_60.wav", "near_30.wav", 15, 1),
    ("DT60_v3", "far_60.wav", "near_30.wav", 15, 3),
    ("DT60_v5", "far_60.wav", "near_30.wav", 15, 5),
]
QUICK = [m for m in MATRIX if m[0] in ("S30_v3", "NE30_v3", "DT60_v3")]


async def run(args):
    adb = Adb(args.serial)
    stamp = dt.datetime.now(dt.timezone.utc).strftime("%Y%m%d-%H%M%S")
    out = os.path.join(HERE, "captures", stamp + (f"-{args.tag}" if args.tag else ""))
    os.makedirs(out, exist_ok=True)
    lab = Lab(adb, out)
    await lab.start()
    print(f"[{now_utc()}] waiting for the phone's microphone track", flush=True)
    await asyncio.wait_for(lab.phone_track.wait(), timeout=120)
    await asyncio.sleep(5)
    mac_vol = subprocess.run(
        ["osascript", "-e", "output volume of (get volume settings)"],
        capture_output=True, text=True).stdout.strip()
    run_meta = {"run": stamp, "utc_start": now_utc(), "mac_output_volume": mac_vol,
                "configs": args.configs, "matrix": [m[0] for m in MATRIX]}
    json.dump(run_meta, open(os.path.join(out, "run.json"), "w"), indent=1)
    seen = set()
    for ci, cfg in enumerate(args.configs.split(",")):
        # A repeated config is a drift check: the quick matrix only.
        m = QUICK if (args.quick or cfg in seen) else MATRIX
        seen.add(cfg)
        st = await lab.rpc("lab.set_processing", {"mode": cfg}, timeout=30)
        print(f"[{now_utc()}] config {cfg}: aec={st['processing'].get('aec')} "
              f"ns={st['processing'].get('ns')} agc={st['processing'].get('agc')}",
              flush=True)
        await asyncio.sleep(3)
        for label, far, near, near_at, vol in m:
            await lab.segment(f"{ci}_{cfg}__{label}", far, near, near_at, vol,
                              meta={"config": cfg, "order": ci})
    run_meta["utc_end"] = now_utc()
    json.dump(run_meta, open(os.path.join(out, "run.json"), "w"), indent=1)
    await lab.room.disconnect()
    print(out)


def main():
    p = argparse.ArgumentParser()
    p.add_argument("cmd", choices=["token", "run"])
    p.add_argument("--serial")
    p.add_argument("--configs", default="automatic,software,off,automatic")
    p.add_argument("--quick", action="store_true")
    p.add_argument("--tag", default="", help="run folder suffix, e.g. raw")
    a = p.parse_args()
    if a.cmd == "token":
        print(token(PHONE))
        return
    asyncio.run(run(a))


if __name__ == "__main__":
    sys.exit(main())
