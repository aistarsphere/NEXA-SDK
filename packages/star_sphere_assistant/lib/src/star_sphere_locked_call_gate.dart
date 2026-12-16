import 'package:flutter/material.dart';
import 'package:star_sphere_assistant/src/star_sphere_incoming_calls_feature.dart';
import 'package:star_sphere_sdk/star_sphere_sdk.dart';

/// Keeps the app private while an answered call is shown over the lock
/// screen: only the call's controls are drawn (state, mute, speaker,
/// hang-up) and an "Unlock" button. The app itself stays mounted but
/// hidden (its call screen keeps the call), so nothing private (chats,
/// lists, banners, tool cards, the transcript) is visible before the
/// unlock.
///
/// Put it outermost in `MaterialApp.builder`:
///
/// ```dart
/// builder: (context, child) => StarSphereLockedCallGate(
///   calls: calls,
///   child: child ?? const SizedBox.shrink(),
/// ),
/// ```
class StarSphereLockedCallGate extends StatelessWidget {
  const StarSphereLockedCallGate({
    required this.calls,
    required this.child,
    super.key,
  });

  final StarSphereIncomingCallsFeature calls;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<bool>(
      valueListenable: calls.lockedCallOnly,
      builder: (context, locked, _) => Stack(
        fit: StackFit.expand,
        children: [
          Offstage(
            offstage: locked,
            child: TickerMode(
              enabled: !locked,
              child: ExcludeFocus(
                excluding: locked,
                child: ExcludeSemantics(excluding: locked, child: child),
              ),
            ),
          ),
          if (locked) _LockedCall(calls: calls),
        ],
      ),
    );
  }
}

/// Above the app's navigator: an overlay of its own (tooltips, menus).
class _LockedCall extends StatefulWidget {
  const _LockedCall({required this.calls});

  final StarSphereIncomingCallsFeature calls;

  @override
  State<_LockedCall> createState() => _LockedCallState();
}

class _LockedCallState extends State<_LockedCall> {
  late final OverlayEntry _entry = OverlayEntry(
    builder: (context) => _LockedCallBody(calls: widget.calls),
  );

  @override
  Widget build(BuildContext context) => Overlay(initialEntries: [_entry]);
}

class _LockedCallBody extends StatelessWidget {
  const _LockedCallBody({required this.calls});

  final StarSphereIncomingCallsFeature calls;

  @override
  Widget build(BuildContext context) {
    final l10n = NexaLocalizations.of(context);
    return Material(
      key: const Key('star_sphere_locked_call'),
      color: Theme.of(context).colorScheme.surface,
      child: SafeArea(
        child: Column(
          children: [
            Expanded(child: calls.client.voiceView(forLockScreen: true)),
            Padding(
              padding: const EdgeInsets.fromLTRB(24, 4, 24, 16),
              child: TextButton.icon(
                key: const Key('star_sphere_locked_call_unlock'),
                onPressed: calls.requestUnlock,
                icon: const Icon(Icons.lock_open_rounded),
                label: Text(l10n.callUnlockToOpenApp),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
