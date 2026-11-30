import AVFoundation
import Cocoa
import FlutterMacOS
import os

/// The island window: borderless, never activates AMEER (the frontmost app
/// keeps focus on a wake), above normal windows, on every Space.
final class IslandPanel: NSPanel {
  init() {
    super.init(contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel],
               backing: .buffered, defer: false)
    isFloatingPanel = true
    level = .statusBar
    collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary, .ignoresCycle]
    isOpaque = false
    backgroundColor = .clear
    hasShadow = false
    hidesOnDeactivate = false
    becomesKeyOnlyIfNeeded = true
    isMovable = false
    isReleasedWhenClosed = false
  }

  // Key (for clicks and hover) without activating the app.
  override var canBecomeKey: Bool { true }
  override var canBecomeMain: Bool { false }
}

/// `ameer/desktop`: wake delivery from the helper (ameer://wake), the
/// island window around the notch, the main window, and the microphone
/// hand-off with the helper (distributed notifications).
///
/// One Flutter view: in island mode the app's FlutterViewController moves
/// from the (hidden) main window into the island panel and back, so the
/// island costs no second engine and the call/UI state is shared.
final class DesktopBridge: NSObject {
  private let log = Logger(subsystem: "com.nexa.ameer", category: "desktop")
  private let window: NSWindow
  private let controller: FlutterViewController
  private let channel: FlutterMethodChannel
  private var panel: IslandPanel?
  private var anchor: IslandAnchor?
  private var islandSize = NSSize(width: 340, height: 76)
  private var pendingWake: [String: Any]?
  private var dartReady = false
  private var finishedLaunching = false
  private var mainWindowShown = false
  private var mainWasVisible = false
  private var mainFrame: NSRect?

  init(window: NSWindow, controller: FlutterViewController) {
    self.window = window
    self.controller = controller
    channel = FlutterMethodChannel(name: "ameer/desktop", binaryMessenger: controller.engine.binaryMessenger)
    super.init()
    channel.setMethodCallHandler { [weak self] call, result in self?.handle(call, result) }
    let nc = NotificationCenter.default
    nc.addObserver(self, selector: #selector(installURLHandler), name: NSApplication.willFinishLaunchingNotification, object: nil)
    nc.addObserver(self, selector: #selector(didFinishLaunching(_:)), name: NSApplication.didFinishLaunchingNotification, object: nil)
    nc.addObserver(self, selector: #selector(screensChanged), name: NSApplication.didChangeScreenParametersNotification, object: nil)
    DistributedNotificationCenter.default().addObserver(
      self, selector: #selector(endSessionRequested), name: AmeerIPC.endSession, object: nil)
    DistributedNotificationCenter.default().addObserver(
      self, selector: #selector(wakeNotified(_:)), name: AmeerIPC.wake, object: nil)
  }

  var islandVisible: Bool { panel?.isVisible ?? false }

  /// A call is running (any window): quitting must close it first.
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

  // MARK: - launch and URLs

  /// ameer:// arrives as a GURL Apple Event. Installed at will- and
  /// did-finish-launching so a plugin's own GURL handler can't hide it.
  @objc private func installURLHandler() {
    NSAppleEventManager.shared().setEventHandler(
      self, andSelector: #selector(handleGetURL(_:reply:)),
      forEventClass: AEEventClass(kInternetEventClass), andEventID: AEEventID(kAEGetURL))
  }

  @objc private func handleGetURL(_ event: NSAppleEventDescriptor, reply: NSAppleEventDescriptor) {
    guard let s = event.paramDescriptor(forKeyword: keyDirectObject)?.stringValue,
          let url = URL(string: s) else { return }
    open(url)
  }

  @objc private func didFinishLaunching(_ n: Notification) {
    finishedLaunching = true
    installURLHandler()
    // FlutterViewController starts its engine in viewWillAppear, which a
    // wake launch (no main window) never reaches: start it here. The
    // controller skips its own launch when the engine already runs.
    _ = controller.engine.run(withEntrypoint: nil) // false: already running
    let isDefault = (n.userInfo?[NSApplication.launchIsDefaultUserInfoKey] as? Bool) ?? true
    log.notice("launched default=\(isDefault, privacy: .public) wakePending=\(self.pendingWake != nil, privacy: .public)")
    if pendingWake != nil {
      NSApp.setActivationPolicy(.accessory) // island only: no Dock icon
    } else if isDefault {
      showMainWindow(activate: false)
    } else {
      // Launched for a URL that may still be on its way.
      DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) { [weak self] in
        guard let self, self.pendingWake == nil, !self.islandVisible, !self.mainWindowShown else { return }
        self.showMainWindow(activate: false)
      }
    }
    startHelperIfNeeded()
  }

  /// ameer:// URLs (AppDelegate.application(_:open:)).
  func open(_ url: URL) {
    guard url.scheme == "ameer" else { return }
    switch url.host {
    case "wake":
      var args: [String: Any] = ["source": "wake"]
      for q in URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems ?? [] {
        if let v = q.value { args[q.name] = v }
      }
      deliverWake(args)
    default:
      showMainWindow(activate: true)
    }
  }

  @objc private func wakeNotified(_ n: Notification) {
    var args: [String: Any] = ["source": "wake"]
    for (k, v) in n.userInfo ?? [:] { if let k = k as? String, let v = v as? String { args[k] = v } }
    deliverWake(args)
  }

  @objc private func endSessionRequested() {
    log.notice("end conversation requested")
    channel.invokeMethod("endSession", arguments: nil)
  }

  private func deliverWake(_ args: [String: Any]) {
    log.notice("wake received (finishedLaunching=\(self.finishedLaunching, privacy: .public))")
    if !mainWindowShown && !islandVisible { NSApp.setActivationPolicy(.accessory) }
    if dartReady {
      channel.invokeMethod("wake", arguments: args)
    } else {
      pendingWake = args
    }
  }

  // MARK: - channel

  private func handle(_ call: FlutterMethodCall, _ result: @escaping FlutterResult) {
    let args = call.arguments as? [String: Any] ?? [:]
    log.debug("channel \(call.method, privacy: .public)")
    func size() -> NSSize {
      NSSize(width: (args["width"] as? NSNumber)?.doubleValue ?? 340,
             height: (args["height"] as? NSNumber)?.doubleValue ?? 76)
    }
    switch call.method {
    case "takePendingWake":
      dartReady = true
      result(pendingWake)
      pendingWake = nil
    case "showIsland":
      let display = (args["display"] as? NSNumber)?.uint32Value
      result(showIsland(size(), display: display))
    case "resizeIsland":
      resizeIsland(size())
      result(nil)
    case "hideIsland":
      hideIsland()
      result(nil)
    case "openMainWindow":
      hidePanel()
      showMainWindow(activate: true)
      result(nil)
    case "voiceSession":
      let active = args["active"] as? Bool ?? false
      callActive = active
      DistributedNotificationCenter.default().postNotificationName(
        active ? AmeerIPC.voiceSessionStarted : AmeerIPC.voiceSessionEnded,
        object: nil, userInfo: nil, deliverImmediately: true)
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

  // MARK: - island

  private func showIsland(_ size: NSSize, display: UInt32?) -> [String: Any] {
    let screen = display.flatMap { IslandAnchor.screen(displayID: $0) } ?? IslandAnchor.screenWithMouse()
    let a = IslandAnchor.of(screen)
    anchor = a
    islandSize = size
    let p = panel ?? IslandPanel()
    panel = p
    if p.contentViewController !== controller {
      mainWasVisible = window.isVisible
      mainFrame = window.frame
      window.orderOut(nil)
      window.contentViewController = nil
      controller.backgroundColor = .clear
      p.contentViewController = controller
    }
    p.setFrame(a.frame(size), display: true)
    p.orderFrontRegardless() // never activates AMEER
    log.notice("island shown display=\(a.displayID, privacy: .public) notch=\(a.notch != nil, privacy: .public) size=\(Int(size.width), privacy: .public)x\(Int(size.height), privacy: .public)")
    return notchInfo(a)
  }

  private func notchInfo(_ a: IslandAnchor) -> [String: Any] {
    guard let n = a.notch else { return [:] }
    return ["notchWidth": n.width, "notchHeight": n.height]
  }

  private func resizeIsland(_ size: NSSize) {
    islandSize = size
    guard let p = panel, p.isVisible, let a = anchor else { return }
    p.setFrame(a.frame(size), display: true)
  }

  @objc private func screensChanged() {
    guard let p = panel, p.isVisible, let old = anchor else { return }
    let screen = IslandAnchor.screen(displayID: old.displayID) ?? IslandAnchor.screenWithMouse()
    let a = IslandAnchor.of(screen)
    anchor = a
    p.setFrame(a.frame(islandSize), display: true)
    if a.notch != old.notch { channel.invokeMethod("notch", arguments: notchInfo(a)) }
  }

  /// Moves the Flutter view back into the main window (hidden or not).
  private func hidePanel() {
    guard let p = panel else { return }
    p.orderOut(nil)
    if p.contentViewController === controller {
      p.contentViewController = nil
      controller.backgroundColor = nil
      window.contentViewController = controller
      if let f = mainFrame { window.setFrame(f, display: false) }
    }
  }

  private func hideIsland() {
    log.notice("island hidden (launchedOnlyForIsland=\(!(self.mainWindowShown || self.mainWasVisible), privacy: .public))")
    hidePanel()
    if mainWasVisible {
      window.orderFront(nil)
      mainWasVisible = false
    } else if !mainWindowShown {
      // Launched only for the island: back to helper-only standby.
      DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) { NSApp.terminate(nil) }
    }
  }

  func showMainWindow(activate: Bool) {
    hidePanel()
    mainWindowShown = true
    NSApp.setActivationPolicy(.regular)
    window.makeKeyAndOrderFront(nil)
    if activate { NSApp.activate(ignoringOtherApps: true) }
  }

  // MARK: - helper

  /// Starts the embedded wake helper (Contents/Library/LoginItems) unless
  /// it already runs. It needs no window and keeps running after AMEER quits.
  private func startHelperIfNeeded() {
    let helper = Bundle.main.bundleURL.appendingPathComponent("Contents/Library/LoginItems/AmeerHelper.app")
    guard FileManager.default.fileExists(atPath: helper.path),
          NSRunningApplication.runningApplications(withBundleIdentifier: AmeerIPC.helperBundleId).isEmpty
    else { return }
    let config = NSWorkspace.OpenConfiguration()
    config.activates = false
    config.addsToRecentItems = false
    NSWorkspace.shared.openApplication(at: helper, configuration: config) { _, error in
      if let error { Logger(subsystem: "com.nexa.ameer", category: "desktop").error("helper did not start: \(String(describing: error), privacy: .public)") }
    }
  }
}
