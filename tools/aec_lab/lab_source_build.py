"""Builds the LAB-ONLY alternative-capture-source APK (mic distortion, phase 3).

  python lab_source_build.py SOURCE DEFINES_JSON OUT_APK
      SOURCE: voiceRecognition | unprocessed | mic

What it does (nothing here reaches a production build):
1. Copies flutter_webrtc 1.6.2+hotfix.4 from the pub cache to
   ~/.cache/nexa_aec_lab/flutter_webrtc_lab (outside the repo) and patches
   MethodCallHandlerImpl.java: an `androidAudioSource` key in
   `WebRTC.initialize` options calls
   `JavaAudioDeviceModule.Builder.setAudioSource(...)`; without the key
   the plugin behaves exactly as released.
2. Writes a temporary workspace-root pubspec_overrides.yaml pointing
   flutter_webrtc at that copy, builds the debug APK with
   NEXA_AEC_LAB_SOURCE=SOURCE (lib/dev/aec_lab.dart passes the key and
   turns the platform AEC/NS effects off), copies it to OUT_APK.
3. Always removes the override file and restores pubspec.lock, then runs
   `flutter pub get` again, so the checkout builds the released plugin.
"""
import json
import os
import shutil
import subprocess
import sys
import tempfile

HERE = os.path.dirname(os.path.abspath(__file__))
ROOT = os.path.abspath(os.path.join(HERE, "..", ".."))
APP = os.path.join(ROOT, "apps", "ameer-assistance-app")
SRC = os.path.expanduser("~/.pub-cache/hosted/pub.dev/flutter_webrtc-1.6.2+hotfix.4")
# Outside the repository (tool/check.sh formats and analyzes tools/), and
# removed after the build.
COPY = os.path.expanduser("~/.cache/nexa_aec_lab/flutter_webrtc_lab")
JAVA = "android/src/main/java/com/cloudwebrtc/webrtc/MethodCallHandlerImpl.java"
SOURCES = {"voiceRecognition": "MediaRecorder.AudioSource.VOICE_RECOGNITION",
           "unprocessed": "MediaRecorder.AudioSource.UNPROCESSED",
           "mic": "MediaRecorder.AudioSource.MIC"}


def patch():
    shutil.rmtree(COPY, ignore_errors=True)
    shutil.copytree(SRC, COPY)
    p = os.path.join(COPY, JAVA)
    s = open(p).read()
    edits = [
        ("  private void initialize(boolean bypassVoiceProcessing,",
         "  // NEXA AEC LAB PATCH: capture source override (lab builds only).\n"
         "  private static Integer labAudioSource = null;\n\n"
         "  private void initialize(boolean bypassVoiceProcessing,"),
        ("        boolean androidUseHardwareAudioProcessing = true;\n",
         "        boolean androidUseHardwareAudioProcessing = true;\n"
         "        // NEXA AEC LAB PATCH\n"
         "        Object labSource = options.get(\"androidAudioSource\");\n"
         "        if (\"voiceRecognition\".equals(labSource)) labAudioSource = "
         + SOURCES["voiceRecognition"] + ";\n"
         "        else if (\"unprocessed\".equals(labSource)) labAudioSource = "
         + SOURCES["unprocessed"] + ";\n"
         "        else if (\"mic\".equals(labSource)) labAudioSource = "
         + SOURCES["mic"] + ";\n"),
        ("                        .setUseHardwareNoiseSuppressor(useHardwareAudioProcessing);\n",
         "                        .setUseHardwareNoiseSuppressor(useHardwareAudioProcessing);\n"
         "      if (labAudioSource != null) {  // NEXA AEC LAB PATCH\n"
         "        Log.i(TAG, \"NEXA LAB: audio source \" + labAudioSource);\n"
         "        audioDeviceModuleBuilder.setAudioSource(labAudioSource);\n"
         "      }\n"),
    ]
    for a, b in edits:
        assert s.count(a) == 1, a
        s = s.replace(a, b)
    open(p, "w").write(s)


def main():
    source, defines, out_apk = sys.argv[1], sys.argv[2], sys.argv[3]
    assert source in SOURCES
    patch()
    lock = os.path.join(ROOT, "pubspec.lock")
    ovr = os.path.join(ROOT, "pubspec_overrides.yaml")
    assert not os.path.exists(ovr), "pubspec_overrides.yaml already exists"
    backup = tempfile.mktemp(suffix=".lock")
    shutil.copy(lock, backup)
    try:
        open(ovr, "w").write(
            "# TEMPORARY (tools/aec_lab/lab_source_build.py); never commit.\n"
            f"dependency_overrides:\n  flutter_webrtc:\n    path: {COPY}\n")
        with tempfile.NamedTemporaryFile("w", suffix=".json", delete=False) as f:
            json.dump({"NEXA_AEC_LAB_SOURCE": source}, f)
            src_defines = f.name
        subprocess.run(["flutter", "pub", "get"], cwd=ROOT, check=True,
                       stdout=subprocess.DEVNULL)
        subprocess.run(
            ["flutter", "build", "apk", "--debug",
             f"--dart-define-from-file={os.path.expanduser('~/.nexa/nexa_dev.json')}",
             f"--dart-define-from-file={defines}",
             f"--dart-define-from-file={src_defines}"],
            cwd=APP, check=True, stdout=subprocess.DEVNULL)
        shutil.copy(os.path.join(APP, "build/app/outputs/flutter-apk/app-debug.apk"), out_apk)
        os.unlink(src_defines)
    finally:
        if os.path.exists(ovr):
            os.unlink(ovr)
        shutil.copy(backup, lock)
        os.unlink(backup)
        subprocess.run(["flutter", "pub", "get"], cwd=ROOT, check=False,
                       stdout=subprocess.DEVNULL)
        shutil.rmtree(COPY, ignore_errors=True)
    print(out_apk)


if __name__ == "__main__":
    sys.exit(main())
