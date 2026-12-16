import AVFoundation
import CallKit
import Flutter
import UIKit

/// Read-only facts about the audio session during a voice call: the mode
/// actually set, the output in use, and whether a phone call (or another
/// app's CallKit call; never this app's own) holds the audio. LiveKit owns the session; nothing here
/// changes it. No audio and no permissions.
public class NexaRealtimePlugin: NSObject, FlutterPlugin {
  // Phone calls come only from CallKit's observer: it clears itself when a
  // call ends. (An audio-session interruption flag was not used: iOS does
  // not guarantee the matching "ended" notification, so it could stick and
  // keep the microphone off for the rest of the call.)
  private let callObserver = CXCallObserver()

  /// The app's own CallKit calls (an answered incoming AI call), announced
  /// by star_sphere_assistant: they are this voice call, not a phone call.
  private var ownCalls = Set<UUID>()
  private var ownCallsObserver: NSObjectProtocol?

  override init() {
    super.init()
    ownCallsObserver = NotificationCenter.default.addObserver(
      forName: Notification.Name("StarSphereOwnCallKitCalls"),
      object: nil,
      queue: .main
    ) { [weak self] note in
      self?.ownCalls = Set((note.userInfo?["uuids"] as? [UUID]) ?? [])
    }
  }

  deinit {
    if let o = ownCallsObserver { NotificationCenter.default.removeObserver(o) }
  }

  public static func register(with registrar: FlutterPluginRegistrar) {
    let channel = FlutterMethodChannel(
      name: "nexa_realtime/call_audio",
      binaryMessenger: registrar.messenger()
    )
    let instance = NexaRealtimePlugin()
    registrar.addMethodCallDelegate(instance, channel: channel)
  }

  public func handle(_ call: FlutterMethodCall, result: @escaping FlutterResult) {
    switch call.method {
    case "state":
      result(state())
    case "reassertCommunicationMode":
      // LiveKit re-activates the session after an interruption on iOS.
      result(modeName(AVAudioSession.sharedInstance().mode))
    default:
      result(FlutterMethodNotImplemented)
    }
  }

  private func state() -> [String: Any?] {
    let session = AVAudioSession.sharedInstance()
    let outputs = session.currentRoute.outputs
    let inputs = session.availableInputs ?? []
    // Another call only: the app's own CallKit call is this voice call.
    let otherCall = callObserver.calls.contains {
      !$0.hasEnded && !ownCalls.contains($0.uuid)
    }
    return [
      "platform": "ios",
      "osVersion": "iOS \(UIDevice.current.systemVersion)",
      "model": machine(),
      "mode": modeName(session.mode),
      "category": session.category.rawValue.replacingOccurrences(
        of: "AVAudioSessionCategory", with: ""),
      "route": outputs.first.map { route($0.portType) } ?? "unknown",
      "phoneCall": otherCall,
      "bluetoothPresent": outputs.contains { route($0.portType) == "bluetooth" }
        || inputs.contains { route($0.portType) == "bluetooth" },
      "bluetoothPermissionNeeded": false,
      "capture": capture(session),
    ]
  }

  /// Session facts relevant to echo cancellation (numbers only). Whether
  /// voice processing (VPIO) runs is reported by LiveKit's processing state,
  /// not by the session.
  private func capture(_ session: AVAudioSession) -> [String: String] {
    return [
      "category_options": String(session.categoryOptions.rawValue),
      "sample_rate": String(Int(session.sampleRate)),
      "io_buffer_ms": String(format: "%.1f", session.ioBufferDuration * 1000),
      "in_latency_ms": String(format: "%.1f", session.inputLatency * 1000),
      "out_latency_ms": String(format: "%.1f", session.outputLatency * 1000),
      "out_volume": String(format: "%.2f", session.outputVolume),
      "input": session.currentRoute.inputs.first.map { route($0.portType) } ?? "none",
    ]
  }

  private func modeName(_ mode: AVAudioSession.Mode) -> String {
    let raw = mode.rawValue.replacingOccurrences(of: "AVAudioSessionMode", with: "")
    return raw.prefix(1).lowercased() + raw.dropFirst()
  }

  private func route(_ port: AVAudioSession.Port) -> String {
    switch port {
    case .builtInSpeaker: return "speaker"
    case .builtInReceiver: return "earpiece"
    case .headphones, .headsetMic: return "wired"
    case .bluetoothHFP, .bluetoothA2DP, .bluetoothLE: return "bluetooth"
    case .usbAudio: return "usb"
    default: return "other"
    }
  }

  private func machine() -> String {
    var info = utsname()
    uname(&info)
    let mirror = Mirror(reflecting: info.machine)
    return mirror.children.reduce(into: "") { acc, el in
      if let v = el.value as? Int8, v != 0 { acc.append(Character(UnicodeScalar(UInt8(v)))) }
    }
  }
}
