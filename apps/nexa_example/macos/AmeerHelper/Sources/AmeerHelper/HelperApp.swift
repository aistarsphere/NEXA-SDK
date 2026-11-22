import AppKit
import AVFoundation
import os
import ServiceManagement
import WakeEngine

/// AMEER's menu-bar helper: listens locally for «أمير», shows the standby
/// pill at the notch and hands the microphone to AMEER on a wake. Nothing
/// here touches the network; audio never leaves the process.
final class HelperApp: NSObject, NSApplicationDelegate, NSMenuDelegate {
    enum State: Equatable {
        case starting, listening, paused, handedOff, inCall, micDenied
        case error(String)
    }

    private let log = Logger(subsystem: "com.nexa.ameer.helper", category: "helper")
    private let modelsDir: URL
    private let audioQueue = DispatchQueue(label: "com.nexa.ameer.helper.audio", qos: .userInitiated)
    private var detector: EmbeddingWakeDetector?
    private var mic: MicCapture?
    private let pill = StandbyPill()
    private var statusItem: NSStatusItem!
    private var handOffTimer: Timer?
    private var screenTimer: Timer?
    private var wasListeningBeforeSleep = false
    private let defaults = UserDefaults.standard
    private let strings = HelperStrings.current

    private(set) var state: State = .starting {
        didSet {
            guard state != oldValue else { return }
            log.notice("state \(String(describing: oldValue), privacy: .public) -> \(String(describing: self.state), privacy: .public)")
            refreshUI()
        }
    }

    private var userPaused: Bool {
        get { defaults.bool(forKey: "paused") }
        set { defaults.set(newValue, forKey: "paused") }
    }

    init(modelsDir: URL) {
        self.modelsDir = modelsDir
    }

    // MARK: - lifecycle

    func applicationDidFinishLaunching(_ notification: Notification) {
        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        let menu = NSMenu()
        menu.delegate = self
        statusItem.menu = menu
        pill.onClick = { [weak self] in self?.manualActivation() }

        do {
            let (d, phrase) = try WakeModels.detector(directory: modelsDir) { [weak self] score in
                DispatchQueue.main.async { self?.onWake(score: score) }
            }
            detector = d
            log.notice("wake phrase \(phrase.id, privacy: .public) threshold \(phrase.threshold, privacy: .public) hits \(phrase.hits, privacy: .public)")
        } catch {
            log.error("wake models failed: \(String(describing: error), privacy: .public)")
            state = .error(strings.modelsMissing)
        }
        mic = MicCapture(queue: audioQueue) { [weak self] samples in
            guard let d = self?.detector else { return }
            do { try d.accept(samples) } catch {
                self?.log.error("detector: \(String(describing: error), privacy: .public)")
            }
        }
        mic?.onInterrupted = { [weak self] in self?.restartCaptureIfListening() }

        let dnc = DistributedNotificationCenter.default()
        dnc.addObserver(self, selector: #selector(sessionStarted), name: AmeerIPC.voiceSessionStarted, object: nil)
        dnc.addObserver(self, selector: #selector(sessionEnded), name: AmeerIPC.voiceSessionEnded, object: nil)
        dnc.addObserver(self, selector: #selector(quitRequested), name: AmeerIPC.helperQuit, object: nil)
        let ws = NSWorkspace.shared.notificationCenter
        ws.addObserver(self, selector: #selector(appTerminated(_:)), name: NSWorkspace.didTerminateApplicationNotification, object: nil)
        ws.addObserver(self, selector: #selector(willSleep), name: NSWorkspace.willSleepNotification, object: nil)
        ws.addObserver(self, selector: #selector(didWake), name: NSWorkspace.didWakeNotification, object: nil)
        NotificationCenter.default.addObserver(self, selector: #selector(screensChanged),
                                               name: NSApplication.didChangeScreenParametersNotification, object: nil)
        // Follow the display the pointer is on (cheap: one point test).
        screenTimer = Timer.scheduledTimer(withTimeInterval: 2, repeats: true) { [weak self] _ in self?.followPointerScreen() }
        screenTimer?.tolerance = 1

        if case .error = state { refreshUI(); return }
        startListening()
    }

    func applicationWillTerminate(_ notification: Notification) {
        mic?.stop()
    }

    // MARK: - listening

    private func startListening() {
        if case .error = state { return }
        if userPaused { state = .paused; return }
        switch AVCaptureDevice.authorizationStatus(for: .audio) {
        case .authorized:
            break
        case .notDetermined:
            state = .starting
            AVCaptureDevice.requestAccess(for: .audio) { ok in
                DispatchQueue.main.async { ok ? self.startListening() : (self.state = .micDenied) }
            }
            return
        default:
            state = .micDenied
            return
        }
        audioQueue.sync { detector?.reset() }
        do {
            try mic?.start()
            state = .listening
        } catch {
            log.error("capture failed: \(String(describing: error), privacy: .public)")
            state = .error(strings.micUnavailable)
        }
    }

    private func stopListening() {
        mic?.stop()
        audioQueue.sync { detector?.reset() }
    }

    private func restartCaptureIfListening() {
        guard state == .listening else { return }
        stopListening()
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) { [weak self] in
            guard self?.state == .listening else { return }
            self?.startListening()
        }
    }

    // MARK: - wake hand-off

    private func onWake(score: Float) {
        guard state == .listening else { return } // one session at a time
        log.notice("wake detected score \(score, privacy: .public)")
        handOff(source: "wake")
    }

    private func manualActivation() {
        guard state == .listening || state == .paused else { return }
        log.notice("activation by click on the standby pill")
        handOff(source: "click")
    }

    /// Releases the microphone FIRST (one capture at a time; AMEER's own
    /// voice can't re-trigger), then wakes AMEER without taking focus.
    private func handOff(source: String) {
        stopListening()
        state = .handedOff
        let screen = IslandAnchor.screenWithMouse()
        pill.show(on: screen, look: .waking)
        var c = URLComponents()
        c.scheme = "ameer"
        c.host = "wake"
        c.queryItems = [
            URLQueryItem(name: "source", value: source),
            URLQueryItem(name: "display", value: String(IslandAnchor.of(screen).displayID)),
        ]
        let url = c.url!
        handOffTimer?.invalidate()
        handOffTimer = Timer.scheduledTimer(withTimeInterval: 45, repeats: false) { [weak self] _ in
            guard let self, self.state == .handedOff else { return }
            self.log.notice("no session after wake: listening again")
            self.resumeAfterSession()
        }
        if !NSRunningApplication.runningApplications(withBundleIdentifier: AmeerIPC.appBundleId).isEmpty {
            // Running: a distributed notification (no Apple Event, no activation).
            DistributedNotificationCenter.default().postNotificationName(
                AmeerIPC.wake, object: nil,
                userInfo: ["source": source, "display": String(IslandAnchor.of(screen).displayID)],
                deliverImmediately: true)
            return
        }
        let config = NSWorkspace.OpenConfiguration()
        config.activates = false
        config.addsToRecentItems = false
        let done: (NSRunningApplication?, Error?) -> Void = { [weak self] _, error in
            if let error { self?.log.error("open AMEER failed: \(String(describing: error), privacy: .public)") }
        }
        if let app = mainAppURL() {
            NSWorkspace.shared.open([url], withApplicationAt: app, configuration: config, completionHandler: done)
        } else {
            NSWorkspace.shared.open(url, configuration: config, completionHandler: done)
        }
    }

    @objc private func sessionStarted() {
        handOffTimer?.invalidate()
        if state == .listening { stopListening() }
        if state == .listening || state == .handedOff || state == .paused { state = .inCall }
        pill.hide() // AMEER shows the expanded island
    }

    @objc private func sessionEnded() {
        guard state == .inCall || state == .handedOff else { return }
        resumeAfterSession()
    }

    @objc private func appTerminated(_ n: Notification) {
        let app = n.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication
        guard app?.bundleIdentifier == AmeerIPC.appBundleId else { return }
        if state == .inCall || state == .handedOff { resumeAfterSession() }
    }

    private func resumeAfterSession() {
        handOffTimer?.invalidate()
        state = .starting
        // Give the call's audio unit a moment to let the device go.
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.6) { [weak self] in
            guard let self, self.state == .starting else { return }
            self.startListening()
        }
    }

    // MARK: - sleep / screens

    @objc private func willSleep() {
        wasListeningBeforeSleep = state == .listening
        if wasListeningBeforeSleep { stopListening(); state = .starting }
    }

    @objc private func didWake() {
        guard wasListeningBeforeSleep else { return }
        wasListeningBeforeSleep = false
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) { [weak self] in
            guard self?.state == .starting else { return }
            self?.startListening()
        }
    }

    @objc private func screensChanged() { refreshPill() }

    private func followPointerScreen() {
        guard pill.isVisible, let a = pill.anchor else { return }
        if IslandAnchor.of(IslandAnchor.screenWithMouse()) != a { refreshPill() }
    }

    // MARK: - UI

    private func refreshUI() {
        refreshPill()
        guard let button = statusItem?.button else { return }
        let (symbol, tip): (String, String) = switch state {
        case .listening: ("waveform", strings.listening)
        case .paused: ("pause.circle", strings.paused)
        case .micDenied: ("mic.slash", strings.micDenied)
        case .error(let m): ("exclamationmark.triangle", m)
        case .handedOff, .inCall: ("waveform.circle.fill", strings.inCall)
        case .starting: ("waveform", strings.starting)
        }
        button.image = NSImage(systemSymbolName: symbol, accessibilityDescription: tip)
        button.image?.isTemplate = true
        button.toolTip = "AMEER — \(tip)"
    }

    private func refreshPill() {
        let look: StandbyPill.Look
        switch state {
        case .listening, .starting: look = .listening
        case .paused: look = .paused
        case .micDenied, .error: look = .attention
        case .handedOff: look = .waking
        case .inCall: pill.hide(); return
        }
        pill.show(on: IslandAnchor.screenWithMouse(), look: look)
    }

    func menuNeedsUpdate(_ menu: NSMenu) {
        menu.removeAllItems()
        let status: String = switch state {
        case .listening: strings.listening
        case .paused: strings.paused
        case .micDenied: strings.micDenied
        case .error(let m): m
        case .handedOff, .inCall: strings.inCall
        case .starting: strings.starting
        }
        let head = NSMenuItem(title: status, action: nil, keyEquivalent: "")
        head.isEnabled = false
        menu.addItem(head)
        menu.addItem(.separator())
        menu.addItem(item(strings.openApp, #selector(openApp)))
        if state == .paused {
            menu.addItem(item(strings.resume, #selector(resume)))
        } else if state == .listening || state == .starting {
            menu.addItem(item(strings.pause, #selector(pause)))
        }
        if state == .inCall || state == .handedOff {
            menu.addItem(item(strings.endConversation, #selector(endConversation)))
        }
        if state == .micDenied {
            menu.addItem(item(strings.openPrivacy, #selector(openPrivacy)))
        }
        let login = item(strings.startAtLogin, #selector(toggleLogin))
        login.state = SMAppService.mainApp.status == .enabled ? .on : .off
        menu.addItem(login)
        menu.addItem(.separator())
        menu.addItem(item(strings.quit, #selector(quitAll)))
    }

    private func item(_ title: String, _ action: Selector) -> NSMenuItem {
        let i = NSMenuItem(title: title, action: action, keyEquivalent: "")
        i.target = self
        return i
    }

    @objc private func openApp() {
        let config = NSWorkspace.OpenConfiguration()
        config.activates = true
        if let app = mainAppURL() {
            NSWorkspace.shared.openApplication(at: app, configuration: config)
        }
    }

    @objc private func endConversation() {
        DistributedNotificationCenter.default().postNotificationName(
            AmeerIPC.endSession, object: nil, userInfo: nil, deliverImmediately: true)
    }

    @objc private func pause() {
        userPaused = true
        stopListening()
        state = .paused
    }

    @objc private func resume() {
        userPaused = false
        state = .starting
        startListening()
    }

    @objc private func openPrivacy() {
        if let u = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Microphone") {
            NSWorkspace.shared.open(u)
        }
    }

    @objc private func toggleLogin() {
        let service = SMAppService.mainApp
        do {
            if service.status == .enabled {
                try service.unregister()
            } else {
                try service.register()
            }
        } catch {
            log.error("login item: \(String(describing: error), privacy: .public)")
        }
        log.notice("login item status \(service.status.rawValue, privacy: .public)")
        if service.status == .requiresApproval { SMAppService.openSystemSettingsLoginItems() }
    }

    @objc private func quitRequested() { NSApp.terminate(nil) }

    @objc private func quitAll() {
        for app in NSRunningApplication.runningApplications(withBundleIdentifier: AmeerIPC.appBundleId) {
            app.terminate()
        }
        NSApp.terminate(nil)
    }

    /// AMEER.app around this helper (Contents/Library/LoginItems/), else
    /// the installed one.
    private func mainAppURL() -> URL? {
        let outer = Bundle.main.bundleURL
            .deletingLastPathComponent().deletingLastPathComponent()
            .deletingLastPathComponent().deletingLastPathComponent()
        if Bundle(url: outer)?.bundleIdentifier == AmeerIPC.appBundleId { return outer }
        return NSWorkspace.shared.urlForApplication(withBundleIdentifier: AmeerIPC.appBundleId)
    }
}

struct HelperStrings {
    let endConversation: String
    let listening, paused, micDenied, inCall, starting, openApp, pause, resume, openPrivacy, startAtLogin, quit,
        modelsMissing, micUnavailable: String

    static var current: HelperStrings {
        Locale.preferredLanguages.first?.hasPrefix("ar") == true ? ar : en
    }

    static let en = HelperStrings(
        endConversation: "End conversation",
        listening: "Listening for «أمير»", paused: "Listening paused",
        micDenied: "Microphone access needed", inCall: "AMEER is in a conversation",
        starting: "Starting…", openApp: "Open AMEER", pause: "Pause listening",
        resume: "Resume listening", openPrivacy: "Open Privacy Settings…",
        startAtLogin: "Start at login", quit: "Quit AMEER",
        modelsMissing: "Wake models missing", micUnavailable: "Microphone unavailable")

    static let ar = HelperStrings(
        endConversation: "إنهاء المحادثة",
        listening: "يستمع إلى «أمير»", paused: "الاستماع متوقف مؤقتًا",
        micDenied: "يلزم إذن الميكروفون", inCall: "أمير في محادثة",
        starting: "جارٍ البدء…", openApp: "فتح أمير", pause: "إيقاف الاستماع مؤقتًا",
        resume: "استئناف الاستماع", openPrivacy: "فتح إعدادات الخصوصية…",
        startAtLogin: "التشغيل عند تسجيل الدخول", quit: "إنهاء أمير",
        modelsMissing: "نماذج التنبيه غير موجودة", micUnavailable: "الميكروفون غير متاح")
}
