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
  python lab.py mic --serial S [--configs A,B,C,D,E,A,B,C,A-notap] [--stop]

`mic` (microphone-distortion lab, 2026-11-26): keeps the processing mode
`automatic` and switches the capture processing switches of the running
track (lab.set_capture, CAPTURE below); records the phone's outgoing track
(post-APM, post-Opus) AND, through a pre-APM tap (lab.tap; app built with
NEXA_AEC_LAB_TAP_PORT, `adb reverse tcp:7890 tcp:7890`), the AudioRecord
PCM before WebRTC's APM (after the Android HAL / platform effects). Both
stay in captures/ (git-ignored).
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
# LAB_URL / LAB_TAP_BIND: the iPhone lab runs the server on the Mac's LAN
# address (server-lan.yaml), there is no adb reverse on iOS.
URL = os.environ.get("LAB_URL", "ws://127.0.0.1:7880")
TAP_BIND = os.environ.get("LAB_TAP_BIND", "127.0.0.1")
ROOM = "aec-lab"
AGENT = "nexa-agent-aeclab"
PHONE = "phone"
SR = 48000
FRAME = 480  # 10 ms
PKG = "com.nexa.nexa_example"
TAP_PORT = 7890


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


class NoAdb:
    """iPhone lab: no adb. Volume is set by hand on the phone (recorded in
    the read-back); no telephony / perf sampling."""

    serial = "ios"

    def sh(self, *args, timeout=15):
        return ""

    def set_volume(self, n):
        pass

    def call_state_ok(self):
        return True

    def perf(self):
        return {"cpu_pct": None, "pss_kb": None, "battery_temp_dc": None,
                "thermal_status": None}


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
        self.rec_task = None
        self.tap_done = asyncio.Event()
        self.mode = "automatic"

    async def start_tap_server(self):
        """Receives the pre-APM tap: one JSON header line, then raw int16
        mono PCM until the phone closes the socket. Saved as
        <label>.pre.wav next to the post-APM capture."""
        async def handle(reader, writer):
            try:
                head = json.loads((await reader.readline()).decode())
                data = await reader.read()
                path = os.path.join(self.out_dir, f"{head['label']}.pre.wav")
                with wave.open(path, "wb") as w:
                    w.setnchannels(1)
                    w.setsampwidth(2)
                    w.setframerate(SR)
                    w.writeframes(data[: len(data) // 2 * 2])
            finally:
                writer.close()
                self.tap_done.set()

        self.tap_server = await asyncio.start_server(handle, TAP_BIND, TAP_PORT)

    async def start(self):
        @self.room.on("track_subscribed")
        def _on(track, pub, participant):
            if participant.identity == PHONE and track.kind == rtc.TrackKind.KIND_AUDIO:
                # A republished microphone (lab.set_capture restart) is a new
                # track: record only the newest one.
                if self.rec_task is not None:
                    self.rec_task.cancel()
                self.rec_task = asyncio.ensure_future(self._record(track))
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
                      volume=3, pre=3.0, post=3.0, meta=None, tap=False,
                      snapshot=False):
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
        tap_stats = None
        if tap:
            self.tap_done = asyncio.Event()
            await self.rpc("lab.tap", {"on": True, "label": label})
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
        if snapshot and rest > 10:
            # OS read-back of the capture route mid-segment (LOCAL ONLY).
            await asyncio.sleep(5)
            rest -= 5
            for svc in ("media.audio_flinger", "audio"):
                txt = await asyncio.to_thread(self.adb.sh, "dumpsys", svc, timeout=30)
                open(os.path.join(self.out_dir, f"{label}.{svc}.txt"), "w").write(txt)
        await asyncio.sleep(max(rest, 0) + post)
        if player:
            player.wait(timeout=60)
        rec, self.rec = self.rec, None
        if tap:
            tap_stats = await self.rpc("lab.tap", {"on": False})
            await asyncio.wait_for(self.tap_done.wait(), timeout=20)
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
            "perf": perf.samples, "tap": tap_stats, **(meta or {}),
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
    adb = NoAdb() if args.serial == "ios" else Adb(args.serial)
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


def preroll_stats(out, label, pre_s=2.5):
    """(median, p90) of 20 ms frame levels over the silent pre-roll, the
    louder of the post-APM capture and the pre-APM tap, in dBFS."""
    best = (-120.0, -120.0)
    for ext in (".wav", ".pre.wav"):
        p = os.path.join(out, label + ext)
        if not os.path.exists(p):
            continue
        with wave.open(p) as w:
            x = np.frombuffer(w.readframes(w.getnframes()), dtype="<i2")
        x = x[int(0.3 * SR): int(pre_s * SR)].astype(np.float64) / 32768.0
        n = len(x) // 960
        if n:
            f = 10 * np.log10(np.maximum((x[: n * 960].reshape(n, 960) ** 2).mean(axis=1), 1e-12))
            best = max(best, (float(np.median(f)), float(np.percentile(f, 90))))
    return best


def preroll_floor(out, label, pre_s=2.5):
    """Loudest of the post-APM capture and the pre-APM tap over the silent
    pre-roll (before any stimulus), in dBFS: room noise / speech check."""
    levels = []
    for ext in (".wav", ".pre.wav"):
        p = os.path.join(out, label + ext)
        if not os.path.exists(p):
            continue
        with wave.open(p) as w:
            x = np.frombuffer(w.readframes(w.getnframes()), dtype="<i2")
        x = x[int(0.3 * SR): int(pre_s * SR)].astype(np.float64) / 32768.0
        if len(x):
            levels.append(10 * np.log10(max(float((x ** 2).mean()), 1e-12)))
    return max(levels) if levels else -120.0


# Microphone-distortion lab: capture switches of the running track (the
# processing mode stays `automatic`: platform AEC/NS when available).
CAPTURE = {
    "A": {"aec": True, "ns": True, "agc": True, "hpf": True},    # production
    "B": {"aec": True, "ns": True, "agc": False, "hpf": True},   # AGC off
    "C": {"aec": True, "ns": False, "agc": False, "hpf": True},  # AGC+NS off
    "D": {"aec": True, "ns": False, "agc": False, "hpf": False},  # + HPF off
    # Same-route control: VOICE_COMMUNICATION source, no WebRTC/platform
    # AEC/NS/AGC/HPF (the HAL's own processing remains).
    "E": {"aec": False, "ns": False, "agc": False, "hpf": False},
    # Same route, no AEC/NS, WebRTC AGC + HPF on: what the WebRTC AGC does
    # to the un-boosted signal.
    "F": {"aec": False, "ns": False, "agc": True, "hpf": True},
    # The policy's `software` mode (AEC3 + NS + AGC + HPF in WebRTC, no
    # platform effects), set through lab.set_processing.
    "G": {"aec": True, "ns": True, "agc": True, "hpf": True},
}
PROCESSING = {"G": "software"}
MIC_MATRIX = [
    ("NE30_v3", None, "near_30.wav", 0, 3),
    ("NEQ30_v3", None, "near_30_q.wav", 0, 3),
    ("NC30_v3", None, "cons_30.wav", 0, 3),
    ("NCQ30_v3", None, "cons_30_q.wav", 0, 3),
    ("S30_v3", "far_30.wav", None, 0, 3),
    ("DT60_v3", "far_60.wav", "near_30.wav", 15, 3),
]
MIC_QUICK = [m for m in MIC_MATRIX if m[0] in ("NE30_v3", "NEQ30_v3", "NCQ30_v3")]
# A/B fix check (2026-11-26, phase 2): isolated words (stops, emphatics,
# fricatives) and consonant-dense sentences, loud and quiet, plus echo and
# double-talk, in every block.
MIC_AB = [
    ("NW30_v3", None, "words_30.wav", 0, 3),
    ("NWQ30_v3", None, "words_30_q.wav", 0, 3),
    ("NC30_v3", None, "cons_30.wav", 0, 3),
    ("NCQ30_v3", None, "cons_30_q.wav", 0, 3),
    ("S30_v3", "far_30.wav", None, 0, 3),
    ("DT60_v3", "far_60.wav", "near_30.wav", 15, 3),
]


async def mic(args):
    adb = NoAdb() if args.serial == "ios" else Adb(args.serial)
    stamp = dt.datetime.now(dt.timezone.utc).strftime("%Y%m%d-%H%M%S")
    out = os.path.join(HERE, "captures", stamp + "-mic" + (f"-{args.tag}" if args.tag else ""))
    os.makedirs(out, exist_ok=True)
    lab = Lab(adb, out)
    await lab.start_tap_server()
    await lab.start()
    print(f"[{now_utc()}] waiting for the phone's microphone track", flush=True)
    await asyncio.wait_for(lab.phone_track.wait(), timeout=120)
    await asyncio.sleep(5)
    mac_vol = subprocess.run(
        ["osascript", "-e", "output volume of (get volume settings)"],
        capture_output=True, text=True).stdout.strip()
    run_meta = {"run": stamp, "utc_start": now_utc(), "mac_output_volume": mac_vol,
                "configs": args.configs, "capture": CAPTURE,
                "matrix": [m[0] for m in MIC_MATRIX]}
    json.dump(run_meta, open(os.path.join(out, "run.json"), "w"), indent=1)
    seen = set()
    lab.baseline = None
    if args.baseline_s:
        # Silent baseline: nothing played, phone in the first config's
        # state is not needed (the capture path is the same route).
        label = "BASELINE"
        await lab.segment(label, None, None, 0, args.volume or 3, pre=args.baseline_s,
                          post=0.0, meta={"config": "baseline", "order": -1}, tap=True)
        lab.baseline = preroll_stats(out, label, pre_s=args.baseline_s)
        run_meta["silent_baseline_median_p90_dbfs"] = [round(v, 1) for v in lab.baseline]
        json.dump(run_meta, open(os.path.join(out, "run.json"), "w"), indent=1)
        print(f"[{now_utc()}] silent baseline median/p90 {lab.baseline[0]:.1f} / "
              f"{lab.baseline[1]:.1f} dBFS", flush=True)
    for ci, name in enumerate(args.configs.split(",")):
        # "X!" = restart the microphone (new capture, as at call start)
        # with config X; "X-notap" = NE30 only, without the pre-APM tap.
        cfg, _, flag = name.partition("-")
        restart = cfg.endswith("!")
        cfg = cfg.rstrip("!")
        tap = flag != "notap"
        m = MIC_QUICK if (name in seen or args.quick) else MIC_MATRIX
        if args.matrix == "ab":
            m = MIC_AB
        elif args.matrix == "echo":
            m = [x for x in MIC_AB if x[0] in ("S30_v3", "DT60_v3")]
        if flag == "notap":
            m = [x for x in MIC_MATRIX if x[0] == "NE30_v3"]
        seen.add(name)
        if cfg in PROCESSING:
            st = await lab.rpc("lab.set_processing", {"mode": PROCESSING[cfg]}, timeout=30)
            st["set_capture_result"] = "mode_" + PROCESSING[cfg]
        else:
            if lab.mode != "automatic":
                await lab.rpc("lab.set_processing", {"mode": "automatic"}, timeout=30)
            st = await lab.rpc("lab.set_capture", {**CAPTURE[cfg], "restart": restart},
                               timeout=30)
        lab.mode = PROCESSING.get(cfg, "automatic")
        p = st.get("processing", {})
        print(f"[{now_utc()}] config {name}: result={st.get('set_capture_result')} "
              f"aec={p.get('aec')} ns={p.get('ns')} agc={p.get('agc')} "
              f"agc_sw={p.get('agc_sw')} hpf={p.get('hpf')} fx={st['capture'].get('client_fx')}",
              flush=True)
        await asyncio.sleep(3)
        for label, far, near, near_at, vol in m:
            seg_label = f"{ci}_{name}__{label}"
            vol = args.volume or vol
            for attempt in range(args.retries + 1):
                await lab.segment(seg_label, far, near, near_at, vol,
                                  meta={"config": name, "order": ci,
                                        "capture_request": CAPTURE[cfg],
                                        "set_capture_state": st, "attempt": attempt},
                                  tap=tap, snapshot=label == m[0][0] and attempt == 0)
                floor = preroll_floor(out, seg_label)
                med, p90 = preroll_stats(out, seg_label)
                if lab.baseline is not None:
                    # Relative guard (phones whose path never gates silence):
                    # contaminated when the pre-roll rises above the run's
                    # own silent baseline (room speech / events).
                    noisy = p90 > lab.baseline[1] + args.rel_floor_db
                    floor = p90
                else:
                    noisy = args.max_floor is not None and floor > args.max_floor
                if not noisy:
                    break
                if attempt == args.retries:
                    # Keep the last attempt, flagged (analysis can exclude it).
                    mp = os.path.join(out, seg_label + ".json")
                    mj = json.load(open(mp))
                    mj["contaminated_preroll_dbfs"] = round(floor, 1)
                    json.dump(mj, open(mp, "w"), indent=1, default=str)
                    print(f"[{now_utc()}] {seg_label}: kept, flagged contaminated", flush=True)
                    break
                # Room noise / speech in the silent pre-roll: keep the files
                # aside (never analysed) and record the segment again.
                print(f"[{now_utc()}] {seg_label}: pre-roll floor {floor:.1f} dBFS "
                      f"> {args.max_floor}: contaminated, retry", flush=True)
                for ext in (".json", ".wav", ".pre.wav"):
                    src = os.path.join(out, seg_label + ext)
                    if os.path.exists(src):
                        os.replace(src, os.path.join(out, f"NOISY{attempt}-{seg_label}{ext}"))
                await asyncio.sleep(10)
    # Leave the phone in the production configuration.
    if lab.mode != "automatic":
        await lab.rpc("lab.set_processing", {"mode": "automatic"}, timeout=30)
    await lab.rpc("lab.set_capture", CAPTURE["A"], timeout=30)
    run_meta["utc_end"] = now_utc()
    json.dump(run_meta, open(os.path.join(out, "run.json"), "w"), indent=1)
    if args.stop:
        await lab.rpc("lab.stop")
        await asyncio.sleep(3)
    await lab.room.disconnect()
    lab.tap_server.close()
    print(out)


def main():
    p = argparse.ArgumentParser()
    p.add_argument("cmd", choices=["token", "run", "mic"])
    p.add_argument("--serial")
    p.add_argument("--configs", default="automatic,software,off,automatic")
    p.add_argument("--quick", action="store_true")
    p.add_argument("--tag", default="", help="run folder suffix, e.g. raw")
    p.add_argument("--matrix", default="", help="mic: 'ab' = MIC_AB in every block, 'echo' = its S30 + DT60 only")
    p.add_argument("--volume", type=int, default=0,
                   help="mic: voice-call volume index for every segment (0 = matrix's)")
    p.add_argument("--max-floor", type=float, default=None,
                   help="mic: re-record a segment whose silent pre-roll is louder (dBFS)")
    p.add_argument("--baseline-s", type=float, default=0.0,
                   help="mic: record this many seconds of silence first; the pre-roll guard "
                        "then flags pre-rolls whose p90 exceeds the baseline p90 + --rel-floor-db")
    p.add_argument("--rel-floor-db", type=float, default=6.0)
    p.add_argument("--retries", type=int, default=2,
                   help="mic: re-recordings per contaminated segment")
    p.add_argument("--stop", action="store_true",
                   help="mic: end the phone's lab session at the end (lab.stop)")
    a = p.parse_args()
    if a.cmd == "token":
        print(token(PHONE))
        return
    if a.cmd == "mic":
        if a.configs == p.get_default("configs"):
            a.configs = "A,B,C,D,E,A,B,C,A-notap"
        asyncio.run(mic(a))
        return
    asyncio.run(run(a))


if __name__ == "__main__":
    sys.exit(main())
