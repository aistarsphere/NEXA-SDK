import AVFoundation
import Cocoa
import FlutterMacOS
import os

/// `ameer/desktop`: what the macOS window needs around a voice call: the
/// microphone permission, the privacy settings page, and closing a running
/// call before the app quits.
final class DesktopBridge: NSObject {
  private let log = Logger(subsystem: "com.starsphere.ameer", category: "desktop")
  private let window: NSWindow
  private let channel: FlutterMethodChannel

  init(window: NSWindow, controller: FlutterViewController) {
    self.window = window
    channel = FlutterMethodChannel(name: "ameer/desktop", binaryMessenger: controller.engine.binaryMessenger)
    super.init()
    channel.setMethodCallHandler { [weak self] call, result in self?.handle(call, result) }
    NotificationCenter.default.addObserver(
      self, selector: #selector(didFinishLaunching), name: NSApplication.didFinishLaunchingNotification, object: nil)
  }

  /// A call is running: quitting must close it first.
  private(set) var callActive = false

  /// Ends the call through Dart (server session and room closed), then
  /// [done]. Bounded so a hung teardown never blocks the quit.
  func prepareToQuit(_ done: @escaping () -> Void) {
    var finished = false
    let finish = {
      if finished { return }
      finished = true
      done()
    }
    log.notice("quit with an active call: ending it first")
    channel.invokeMethod("prepareQuit", arguments: nil) { _ in DispatchQueue.main.async(execute: finish) }
    DispatchQueue.main.asyncAfter(deadline: .now() + 5, execute: finish)
  }

  @objc private func didFinishLaunching() {
    showMainWindow(activate: false)
    // Builds before 2026-12-01 embedded a menu-bar helper that kept running
    // after AMEER quit. It is removed; one still running from an older build
    // is asked to stop. It listens for this exact name, so the name keeps
    // the bundle id those builds had; do not rename it. No-op otherwise.
    DistributedNotificationCenter.default().postNotificationName(
      Notification.Name("com.nexa.ameer.helperQuit"), object: nil, userInfo: nil, deliverImmediately: true)
  }

  func showMainWindow(activate: Bool) {
    window.makeKeyAndOrderFront(nil)
    if activate { NSApp.activate(ignoringOtherApps: true) }
  }

  private func handle(_ call: FlutterMethodCall, _ result: @escaping FlutterResult) {
    let args = call.arguments as? [String: Any] ?? [:]
    switch call.method {
    case "voiceSession":
      callActive = args["active"] as? Bool ?? false
      result(nil)
    case "microphone":
      let request = args["request"] as? Bool ?? false
      switch AVCaptureDevice.authorizationStatus(for: .audio) {
      case .authorized: result(true)
      case .notDetermined where request:
        AVCaptureDevice.requestAccess(for: .audio) { ok in DispatchQueue.main.async { result(ok) } }
      default: result(false)
      }
    case "openPrivacySettings":
      if let u = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Microphone") {
        NSWorkspace.shared.open(u)
      }
      result(nil)
    default:
      result(FlutterMethodNotImplemented)
    }
  }
}
