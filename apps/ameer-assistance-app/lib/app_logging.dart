import 'package:flutter/foundation.dart';
import 'package:star_sphere_sdk/star_sphere_sdk.dart';

// AUTH-11. A build without the developer tools (a store build) must not
// write to logcat / the device console: several log lines carry an
// exception's text, which can quote what the server sent. Debug and QA
// builds (ExampleConfig.devTools) log exactly as before.

/// Discards the line.
void silentDebugPrint(String? message, {int? wrapWidth}) {}

/// What `debugPrint` must be in this build: [current] with the developer
/// tools, a no-op without them. Set first thing in `main()`.
DebugPrintCallback debugPrintFor({
  required bool devTools,
  required DebugPrintCallback current,
}) => devTools ? current : silentDebugPrint;

/// The SDK's logger in this build: none without the developer tools (the
/// SDK then discards its log lines).
NexaLogger? sdkLoggerFor({required bool devTools}) =>
    devTools ? const DebugPrintNexaLogger() : null;

/// SDK log lines as `[nexa <level>] …` through `debugPrint`.
final class DebugPrintNexaLogger implements NexaLogger {
  const DebugPrintNexaLogger();

  @override
  void log(
    NexaLogLevel level,
    String message, {
    Object? error,
    StackTrace? stackTrace,
  }) {
    debugPrint(
      '[nexa ${level.name}] $message${error == null ? '' : ' $error'}',
    );
  }
}
