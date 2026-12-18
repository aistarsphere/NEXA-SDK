import 'dart:async';

import 'package:star_sphere_sdk/star_sphere_sdk.dart';

/// Every test file: the call avatar draws a still frame, so screens settle.
Future<void> testExecutable(FutureOr<void> Function() testMain) async {
  AgentBuddy.animate = false;
  await testMain();
}
