import 'dart:async';

import 'package:star_sphere_ui/star_sphere_ui.dart';

/// Every test file: the call avatar draws a still frame, so screens settle.
Future<void> testExecutable(FutureOr<void> Function() testMain) async {
  AgentBuddy.animate = false;
  await testMain();
}
