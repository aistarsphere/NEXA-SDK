import Foundation

/// An incoming-call push (contract `docs/contracts/incoming-call-v1.proposed.md`),
/// the same rules as Android's `IncomingCallPayload`. Pure: no CallKit types.
enum IncomingCallParse: Equatable {
  /// Not a call message: the host handles it as before.
  case notACall
  /// A call message that cannot be used (reason is safe to log).
  case invalid(String)
  /// An invite that arrived after its expiry: not rung, reported as missed.
  case expired(callId: String, conversationId: String?)
  case invite(callId: String, conversationId: String?, callerName: String?, ringUntilMs: Int64)
  case cancel(callId: String)

  static let maxRingMs: Int64 = 60_000

  static func parse(_ data: [AnyHashable: Any], nowMs: Int64) -> IncomingCallParse {
    func str(_ key: String) -> String? {
      (data[key] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines)
    }
    guard let kind = data["ss_kind"] as? String else { return .notACall }
    guard kind == "call.invite" || kind == "call.cancel" else {
      return kind.hasPrefix("call.") ? .invalid("unknown_kind") : .notACall
    }
    guard let callId = str("call_id"), !callId.isEmpty, callId.count <= 128 else {
      return .invalid("call_id")
    }
    if kind == "call.cancel" { return .cancel(callId: callId) }
    let conversationId = str("conversation_id").flatMap { $0.isEmpty || $0.count > 128 ? nil : $0 }
    guard let expiresAt = str("expires_at").flatMap({ Int64($0) }) else {
      return .invalid("expires_at")
    }
    if expiresAt <= nowMs { return .expired(callId: callId, conversationId: conversationId) }
    let name = str("caller_name").flatMap { $0.isEmpty ? nil : String($0.prefix(64)) }
    return .invite(
      callId: callId,
      conversationId: conversationId,
      callerName: name,
      ringUntilMs: min(expiresAt, nowMs + maxRingMs)
    )
  }
}

/// Where an incoming call is. Every call ends in exactly one terminal state.
enum IncomingCallState: String {
  case ringing, answered, declined, missed, cancelled, ended

  var isTerminal: Bool { self != .ringing && self != .answered }
}

/// The calls this process knows (same rules as Android's `IncomingCallBook`).
final class IncomingCallBook {
  private var order: [String] = []
  private var states: [String: IncomingCallState] = [:]
  private let remember: Int

  init(remember: Int = 32) { self.remember = remember }

  func state(_ id: String) -> IncomingCallState? { states[id] }

  /// True when the call is new and now ringing.
  func offer(_ id: String) -> Bool { add(id, .ringing) }

  /// Records a call that was never rung (it arrived expired).
  func missedUnrung(_ id: String) -> Bool { add(id, .missed) }

  func move(_ id: String, to: IncomingCallState) -> Bool {
    guard let from = states[id] else { return false }
    let ok: Bool
    switch from {
    case .ringing: ok = to != .ringing && to != .ended
    case .answered: ok = to == .ended
    default: ok = false
    }
    if ok { states[id] = to }
    return ok
  }

  private func add(_ id: String, _ state: IncomingCallState) -> Bool {
    guard states[id] == nil else { return false }
    states[id] = state
    order.append(id)
    while order.count > remember,
      let oldest = order.firstIndex(where: { states[$0]?.isTerminal == true })
    {
      states[order.remove(at: oldest)] = nil
    }
    return true
  }
}
