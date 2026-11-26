# iPhone 15 (iOS 27.0.1): audio test evidence (2026-11-27)

**Status:** measurements and real calls BLOCKED. Details and chronology are in
`docs/voice/AUDIO_IOS_CROSSPLATFORM_2026-11-27.md` §3. No audio, tokens or transcripts are stored here.

**Runtime facts collected** (syslog / tool output, summarised):
- `devicectl list devices`: LMS-QS, iPhone 15 (`iPhone15,4`), iOS 27.0.1, wired, paired.
- Signing: `flutter build ios --debug` and `--profile` succeeded with team BT38KR7Z5C.
- tccd: `AUTHREQ_RESULT … service=kTCCServiceMicrophone … authValue=2` for `com.nexa.nexaExample`, so microphone
  access is allowed.
- WebRTC log at app start: `AudioEngineDevice::voice_processing_bypassed 0`, so voice processing is not bypassed.
- **First lab attempt:** the lab screen showed "AEC lab: failed TransportException" (seen by the parent). The iPhone was
  not on the Mac's 192.168.1.0/24: an ARP scan found no iPhone. It was reachable on the USB link as 169.254.44.200
  (`lms-qs.local`).
- **After 01:10 local:** `devicectl device install app` / `process launch` and `flutter run --profile` hung with no
  output (killed after 150–480 s). `devicectl list devices` and `device info apps` kept answering.
- **Lab servers used** (local, dev key only): `tools/aec_lab/server-lan.yaml` (Mac en0) and
  `tools/aec_lab/server-usb.yaml` (iPhone USB link). Both are stopped.

**Left on the iPhone:** the lab profile build (`com.nexa.nexaExample`), not the normal debug build. Replacing it is
BLOCKED by the same install hang. The lab build holds only the local dev-server key (`devkey`), no production keys or
tokens.
