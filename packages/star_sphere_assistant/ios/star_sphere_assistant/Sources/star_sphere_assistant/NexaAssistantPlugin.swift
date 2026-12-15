import Flutter
import UIKit

/// iOS bridge of star_sphere_assistant: native incoming calls only (the
/// in-call service is Android's). Same channels and event shapes as Android.
public class NexaAssistantPlugin: NSObject, FlutterPlugin, FlutterStreamHandler {
  private var sink: FlutterEventSink?
  private let calls = StarSphereIncomingCalls.shared

  public static func register(with registrar: FlutterPluginRegistrar) {
    let instance = NexaAssistantPlugin()
    let methods = FlutterMethodChannel(name: "nexa_assistant/methods", binaryMessenger: registrar.messenger())
    registrar.addMethodCallDelegate(instance, channel: methods)
    FlutterEventChannel(name: "nexa_assistant/events", binaryMessenger: registrar.messenger())
      .setStreamHandler(instance)
    // A host that did not call start() at launch still rings while running.
    instance.calls.start()
    instance.calls.listeners[ObjectIdentifier(instance)] = { [weak instance] e in
      guard let instance, let sink = instance.sink else { return false }
      sink(e.map)
      return true
    }
    instance.calls.onToken = { [weak instance] token in
      instance?.sink?(["type": "incoming_call_token", "token": token])
    }
  }

  public func handle(_ call: FlutterMethodCall, result: @escaping FlutterResult) {
    let args = call.arguments as? [String: Any]
    switch call.method {
    case "incomingCalls.takeAnswered":
      result(calls.takePendingAnswer())
    case "incomingCalls.ended":
      if let id = args?["callId"] as? String { calls.ended(id) }
      result(nil)
    case "incomingCalls.voipToken":
      result(calls.voipToken)
    case "device.locked":
      result(nil) // not reported on iOS yet: the Engine treats it as locked
    case "incomingCalls.handlePush":
      result(calls.handlePush(args?["data"] as? [String: Any] ?? [:]))
    default:
      result(FlutterMethodNotImplemented)
    }
  }

  public func onListen(withArguments arguments: Any?, eventSink events: @escaping FlutterEventSink) -> FlutterError? {
    sink = events
    return nil
  }

  public func onCancel(withArguments arguments: Any?) -> FlutterError? {
    sink = nil
    return nil
  }
}
