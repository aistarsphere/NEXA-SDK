import 'package:flutter/material.dart';
import 'package:star_sphere_assistant/src/nexa_assistant_models.dart';
import 'package:star_sphere_assistant/src/star_sphere_incoming_calls_feature.dart';
import 'package:star_sphere_sdk/star_sphere_sdk.dart';

/// The incoming call's screens in the app's own design, above the app:
/// * while a call rings: the ringing screen (caller, Decline, Answer), also
///   over the lock screen; Answer turns it into the call;
/// * while an answered call is shown over the lock screen: only the call's
///   controls (state, mute, speaker, hang-up) and an "Unlock" button. The app itself stays mounted but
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
class StarSphereLockedCallGate extends StatefulWidget {
  const StarSphereLockedCallGate({
    required this.calls,
    required this.child,
    super.key,
  });

  final StarSphereIncomingCallsFeature calls;
  final Widget child;

  @override
  State<StarSphereLockedCallGate> createState() =>
      _StarSphereLockedCallGateState();
}

class _StarSphereLockedCallGateState extends State<StarSphereLockedCallGate> {
  /// The name of the call that rang last: the locked call's top bar shows
  /// it after Answer (the answered call carries none of its own).
  String? _callerName;

  @override
  Widget build(BuildContext context) {
    final calls = widget.calls;
    return ListenableBuilder(
      listenable: Listenable.merge([calls.ringing, calls.lockedCallOnly]),
      builder: (context, _) {
        final ringing = calls.ringing.value;
        final locked = calls.lockedCallOnly.value;
        if (ringing?.callerName case final name?) _callerName = name;
        final cover = ringing != null || locked;
        return Stack(
          fit: StackFit.expand,
          children: [
            Offstage(
              offstage: cover,
              child: TickerMode(
                enabled: !cover,
                child: ExcludeFocus(
                  excluding: cover,
                  child: ExcludeSemantics(
                    excluding: cover,
                    child: widget.child,
                  ),
                ),
              ),
            ),
            if (ringing != null)
              _OwnOverlay(
                key: const Key('star_sphere_ringing_call'),
                child: _RingingCall(calls: calls, call: ringing),
              )
            else if (locked)
              _OwnOverlay(
                key: const Key('star_sphere_locked_call_overlay'),
                child: _LockedCallBody(calls: calls, title: _callerName),
              ),
          ],
        );
      },
    );
  }
}

/// Above the app's navigator: an overlay of its own (tooltips, menus).
class _OwnOverlay extends StatefulWidget {
  const _OwnOverlay({required this.child, super.key});

  final Widget child;

  @override
  State<_OwnOverlay> createState() => _OwnOverlayState();
}

class _OwnOverlayState extends State<_OwnOverlay> {
  late final OverlayEntry _entry = OverlayEntry(builder: (_) => widget.child);

  @override
  void didUpdateWidget(_OwnOverlay old) {
    super.didUpdateWidget(old);
    _entry.markNeedsBuild();
  }

  @override
  Widget build(BuildContext context) => Overlay(initialEntries: [_entry]);
}

/// The ringing call in the app's own design (the call screen's background,
/// orb and type): the caller, Decline and Answer. Answer turns this screen
/// into the call.
class _RingingCall extends StatelessWidget {
  const _RingingCall({required this.calls, required this.call});

  final StarSphereIncomingCallsFeature calls;
  final NexaIncomingCall call;

  @override
  Widget build(BuildContext context) {
    final l10n = NexaLocalizations.of(context);
    final skin = StarSphereSkin.of(context);
    // The style's page (Glass: the warm glow) under the ringing call.
    // Design "AMEER calls you · Ringing screen": the caller large, "Incoming
    // call", the orb in its wake look, Decline and Answer.
    return StarSphereSkinBackdrop(
      child: Material(
        type: MaterialType.transparency,
        child: SafeArea(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(24, 72, 24, 40),
            child: Column(
              children: [
                Text(
                  call.callerName ?? '',
                  style: TextStyle(
                    fontSize: 30,
                    height: 1.33,
                    fontWeight: FontWeight.w700,
                    color: skin.ink,
                  ),
                  textAlign: TextAlign.center,
                ),
                const SizedBox(height: 4),
                Text(
                  l10n.incomingCallTitle,
                  style: TextStyle(fontSize: 15, color: skin.muted),
                ),
                const Expanded(
                  child: Center(
                    child: NexaVoiceOrb(mode: NexaOrbMode.wake, size: 150),
                  ),
                ),
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 28),
                  child: Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      _RoundAction(
                        key: const Key('star_sphere_ringing_decline'),
                        icon: Icons.call_end_rounded,
                        label: l10n.incomingCallDecline,
                        color: StarSphereCallColors.endCall,
                        onColor: StarSphereCallColors.onEndCall,
                        onPressed: calls.decline,
                      ),
                      _RoundAction(
                        key: const Key('star_sphere_ringing_answer'),
                        icon: Icons.call_rounded,
                        label: l10n.incomingCallAnswer,
                        color: skin.call,
                        onColor: StarSphereCallColors.onEndCall,
                        onPressed: calls.answer,
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _RoundAction extends StatelessWidget {
  const _RoundAction({
    required this.icon,
    required this.label,
    required this.color,
    required this.onColor,
    required this.onPressed,
    super.key,
  });

  final IconData icon;
  final String label;
  final Color color;
  final Color onColor;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) {
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Semantics(
          button: true,
          label: label,
          excludeSemantics: true,
          child: Material(
            color: color,
            shape: const CircleBorder(),
            child: InkWell(
              customBorder: const CircleBorder(),
              onTap: onPressed,
              child: SizedBox.square(
                dimension: 72,
                child: Icon(icon, color: onColor, size: 32),
              ),
            ),
          ),
        ),
        const SizedBox(height: 8),
        Text(
          label,
          style: TextStyle(
            fontSize: 13,
            fontWeight: FontWeight.w600,
            color: StarSphereSkin.of(context).ink,
          ),
        ),
      ],
    );
  }
}

/// Design "Locked call · call controls only": the call's top bar with a
/// "Locked" badge, the call (orb, label, controls) and "Unlock to open the
/// app".
class _LockedCallBody extends StatelessWidget {
  const _LockedCallBody({required this.calls, this.title});

  final StarSphereIncomingCallsFeature calls;
  final String? title;

  @override
  Widget build(BuildContext context) {
    final l10n = NexaLocalizations.of(context);
    final skin = StarSphereSkin.of(context);
    return StarSphereSkinBackdrop(
      child: Material(
        key: const Key('star_sphere_locked_call'),
        type: MaterialType.transparency,
        child: Column(
          children: [
            StarSphereCallTopBar(
              voice: calls.client.voice,
              title: title,
              locked: true,
              onUnlock: calls.requestUnlock,
            ),
            Expanded(
              child: SafeArea(
                top: false,
                child: Column(
                  children: [
                    Expanded(
                      child: calls.client.voiceView(forLockScreen: true),
                    ),
                    Padding(
                      padding: const EdgeInsets.fromLTRB(24, 0, 24, 12),
                      child: TextButton.icon(
                        key: const Key('star_sphere_locked_call_unlock'),
                        onPressed: calls.requestUnlock,
                        style: TextButton.styleFrom(
                          foregroundColor: skin.muted,
                          textStyle: const TextStyle(fontSize: 13),
                        ),
                        icon: const Icon(Icons.lock_outline_rounded, size: 16),
                        label: Text(l10n.callUnlockToOpenApp),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
