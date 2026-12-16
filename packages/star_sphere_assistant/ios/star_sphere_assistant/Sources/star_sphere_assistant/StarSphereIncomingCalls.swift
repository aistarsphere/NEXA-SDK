import AVFoundation
import CallKit
import Foundation
import PushKit
import os

/// Native incoming calls for Star Sphere SDK hosts (iOS): PushKit VoIP pushes
/// ring through CallKit (the system call screen, also on the lock screen).
///
/// The host calls `StarSphereIncomingCalls.shared.start()` in
/// `application(_:didFinishLaunchingWithOptions:)`. Apple requires the VoIP
/// registry to exist at launch, before any Flutter engine, because a VoIP
/// push can launch the app in the background. Every VoIP push is reported
/// to CallKit (Apple terminates apps that do not); a push that is not a
/// usable invite is reported and ended at once.
///
/// Same states as Android: answered (then ended), declined, missed,
/// cancelled. Logs carry the call id only.
public final class StarSphereIncomingCalls: NSObject {
  public static let shared = StarSphereIncomingCalls()

  struct Event {
    let event: String
    let callId: String
    let conversationId: String?

    var map: [String: Any?] {
      ["type": "incoming_call", "event": event, "call_id": callId, "conversation_id": conversationId]
    }
  }

  private let log = CallLog()
  private let book = IncomingCallBook()
  private var registry: PKPushRegistry?
  private lazy var provider: CXProvider = {
    let p = CXProvider(configuration: Self.configuration())
    p.setDelegate(self, queue: nil)
    return p
  }()
  private let controller = CXCallController()
  /// This app's CallKit calls. Announced on every change: the voice
  /// transport's call-state check (star_sphere_realtime) must not take the
  /// app's own call for a phone call and stop listening.
  private var uuids: [String: UUID] = [:] {
    didSet {
      NotificationCenter.default.post(
        name: Notification.Name("StarSphereOwnCallKitCalls"),
        object: nil,
        userInfo: ["uuids": Array(uuids.values)]
      )
    }
  }
  private var conversations: [String: String] = [:]
  private var expiries: [String: DispatchWorkItem] = [:]
  private var pendingAnswer: Event?

  /// The plugin of each Flutter engine whose Dart side listens.
  var listeners: [ObjectIdentifier: (Event) -> Bool] = [:]

  /// The PushKit VoIP token (hex), once iOS issued it. The host registers it
  /// with its backend for invitations.
  public private(set) var voipToken: String?
  var onToken: ((String?) -> Void)?

  /// Call once at launch (main thread).
  public func start() {
    guard registry == nil else { return }
    let r = PKPushRegistry(queue: .main)
    r.delegate = self
    r.desiredPushTypes = [.voIP]
    registry = r
    _ = provider
  }

  /// A push that arrived another way (the cancel of an invite is not a VoIP
  /// push, see the contract). Returns false for anything not a call message.
  @discardableResult
  public func handlePush(_ data: [AnyHashable: Any]) -> Bool {
    let parsed = IncomingCallParse.parse(data, nowMs: Self.nowMs())
    switch parsed {
    case .notACall: return false
    case .cancel(let id): finish(id, .cancelled, reason: .remoteEnded)
    case .invalid(let reason): log.warning("push refused: \(reason)")
    case .expired, .invite:
      // An invite must come as a VoIP push (it has to be reported to CallKit).
      log.warning("invite outside PushKit ignored")
    }
    return true
  }

  // MARK: Dart

  func takePendingAnswer() -> [String: Any?]? {
    defer { pendingAnswer = nil }
    return pendingAnswer?.map
  }

  /// The host reports that the voice call of an answered call is over.
  func ended(_ callId: String) {
    guard book.move(callId, to: .ended), let uuid = uuids.removeValue(forKey: callId) else { return }
    log.info("ended \(callId)")
    controller.request(CXTransaction(action: CXEndCallAction(call: uuid))) { _ in }
  }

  // MARK: Calls

  private func report(_ parsed: IncomingCallParse, completion: @escaping () -> Void) {
    guard case .invite(let id, let conversationId, let name, let ringUntil) = parsed else {
      // Not usable: Apple still requires a reported call. End it at once.
      let uuid = UUID()
      provider.reportNewIncomingCall(with: uuid, update: Self.update(nil)) { [weak self] _ in
        self?.provider.reportCall(with: uuid, endedAt: nil, reason: .failed)
        completion()
      }
      if case .expired(let id, let conv) = parsed, book.missedUnrung(id) {
        deliver(Event(event: "missed", callId: id, conversationId: conv))
      }
      return
    }
    guard book.offer(id) else {
      log.info("invite repeated \(id)")
      let uuid = UUID()
      provider.reportNewIncomingCall(with: uuid, update: Self.update(name)) { [weak self] _ in
        self?.provider.reportCall(with: uuid, endedAt: nil, reason: .failed)
        completion()
      }
      return
    }
    let uuid = UUID()
    uuids[id] = uuid
    conversations[id] = conversationId
    provider.reportNewIncomingCall(with: uuid, update: Self.update(name)) { [weak self] error in
      guard let self else { return completion() }
      if error != nil {
        // Do Not Disturb, a blocked caller, or a call already running.
        self.log.info("callkit refused \(id)")
        self.finish(id, .missed, reason: nil)
      } else {
        self.log.info("ringing \(id)")
        let delay = max(0, Double(ringUntil - Self.nowMs()) / 1000)
        let expire = DispatchWorkItem { [weak self] in self?.finish(id, .missed, reason: .unanswered) }
        self.expiries[id] = expire
        DispatchQueue.main.asyncAfter(deadline: .now() + delay, execute: expire)
        self.deliver(Event(event: "ringing", callId: id, conversationId: conversationId))
      }
      completion()
    }
  }

  private func finish(_ id: String, _ to: IncomingCallState, reason: CXCallEndedReason?) {
    guard book.move(id, to: to) else { return }
    log.info("\(to.rawValue) \(id)")
    expiries.removeValue(forKey: id)?.cancel()
    if let uuid = uuids.removeValue(forKey: id), let reason {
      provider.reportCall(with: uuid, endedAt: nil, reason: reason)
    }
    deliver(Event(event: to.rawValue, callId: id, conversationId: conversations.removeValue(forKey: id)))
  }

  private func callId(_ uuid: UUID) -> String? { uuids.first(where: { $0.value == uuid })?.key }

  @discardableResult
  private func deliver(_ e: Event) -> Bool {
    var delivered = false
    for l in listeners.values where l(e) { delivered = true }
    return delivered
  }

  private static func nowMs() -> Int64 { Int64(Date().timeIntervalSince1970 * 1000) }

  private static func update(_ name: String?) -> CXCallUpdate {
    let u = CXCallUpdate()
    u.localizedCallerName = name ?? appName()
    u.remoteHandle = CXHandle(type: .generic, value: name ?? appName())
    u.hasVideo = false
    u.supportsHolding = false
    u.supportsGrouping = false
    u.supportsUngrouping = false
    u.supportsDTMF = false
    return u
  }

  private static func appName() -> String {
    Bundle.main.object(forInfoDictionaryKey: "CFBundleDisplayName") as? String
      ?? Bundle.main.object(forInfoDictionaryKey: "CFBundleName") as? String ?? ""
  }

  private static func configuration() -> CXProviderConfiguration {
    let c: CXProviderConfiguration
    if #available(iOS 14.0, *) {
      c = CXProviderConfiguration()
    } else {
      c = CXProviderConfiguration(localizedName: appName())
    }
    c.supportsVideo = false
    c.maximumCallGroups = 1
    c.maximumCallsPerCallGroup = 1
    c.supportedHandleTypes = [.generic]
    c.includesCallsInRecents = false
    return c
  }
}

extension StarSphereIncomingCalls: PKPushRegistryDelegate {
  public func pushRegistry(_ registry: PKPushRegistry, didUpdate credentials: PKPushCredentials, for type: PKPushType) {
    guard type == .voIP else { return }
    voipToken = credentials.token.map { String(format: "%02x", $0) }.joined()
    onToken?(voipToken)
  }

  public func pushRegistry(_ registry: PKPushRegistry, didInvalidatePushTokenFor type: PKPushType) {
    guard type == .voIP else { return }
    voipToken = nil
    onToken?(nil)
  }

  public func pushRegistry(
    _ registry: PKPushRegistry,
    didReceiveIncomingPushWith payload: PKPushPayload,
    for type: PKPushType,
    completion: @escaping () -> Void
  ) {
    guard type == .voIP else { return completion() }
    let parsed = IncomingCallParse.parse(payload.dictionaryPayload, nowMs: Self.nowMs())
    if case .cancel(let id) = parsed {
      // Not expected as VoIP (see the contract), but still reported.
      finish(id, .cancelled, reason: .remoteEnded)
    }
    report(parsed, completion: completion)
  }
}

extension StarSphereIncomingCalls: CXProviderDelegate {
  public func providerDidReset(_ provider: CXProvider) {
    for id in Array(uuids.keys) {
      if book.state(id) == .answered {
        _ = book.move(id, to: .ended)
        deliver(Event(event: "ended", callId: id, conversationId: nil))
      } else {
        finish(id, .missed, reason: nil)
      }
    }
    uuids.removeAll()
  }

  public func provider(_ provider: CXProvider, perform action: CXAnswerCallAction) {
    guard let id = callId(action.callUUID), book.move(id, to: .answered) else {
      return action.fail()
    }
    log.info("answered \(id)")
    expiries.removeValue(forKey: id)?.cancel()
    let e = Event(event: "answered", callId: id, conversationId: conversations[id])
    if !deliver(e) { pendingAnswer = e }
    action.fulfill()
  }

  public func provider(_ provider: CXProvider, perform action: CXEndCallAction) {
    guard let id = callId(action.callUUID) else { return action.fulfill() }
    switch book.state(id) {
    case .ringing:
      finish(id, .declined, reason: nil)
    case .answered:
      // Hung up from the system call screen: the host ends the voice call.
      _ = book.move(id, to: .ended)
      uuids[id] = nil
      log.info("ended \(id)")
      deliver(Event(event: "ended", callId: id, conversationId: conversations.removeValue(forKey: id)))
    default:
      break
    }
    action.fulfill()
  }

  public func provider(_ provider: CXProvider, didActivate audioSession: AVAudioSession) {
    // The voice transport (LiveKit) configures and uses the session.
  }

  public func provider(_ provider: CXProvider, didDeactivate audioSession: AVAudioSession) {}
}

/// Call-id-only log lines (os_log, public: they carry no personal data).
struct CallLog {
  private let log = OSLog(subsystem: "star_sphere_assistant", category: "ss-call")
  func info(_ m: String) { os_log("%{public}@", log: log, type: .info, m) }
  func warning(_ m: String) { os_log("%{public}@", log: log, type: .error, m) }
}
