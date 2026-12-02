import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart';
import 'package:star_sphere_sdk/src/features/voice/nexa_voice_controller.dart';
import 'package:star_sphere_sdk/src/features/voice/presentation/star_sphere_call_pill.dart';
import 'package:star_sphere_sdk/src/nexa.dart';
import 'package:star_sphere_ui/star_sphere_ui.dart';

/// The space the floating call control takes at the bottom of the screen,
/// for surfaces that must stay clear of it.
///
/// Read it with [StarSphereCallControlInsets.of] (rebuilds when it changes)
/// or [StarSphereCallControlInsets.listenableOf]. [zero] when no call
/// control floats: no call, a call view or the chat's own pill on screen,
/// or no `StarSphereCallOverlay` above.
@immutable
final class StarSphereCallControlInsets {
  const StarSphereCallControlInsets({
    required this.visible,
    required this.height,
    required this.bottom,
  });

  static const zero = StarSphereCallControlInsets(
    visible: false,
    height: 0,
    bottom: 0,
  );

  /// The control is floating over the screen.
  final bool visible;

  /// The control's own height with its margins (0 when hidden).
  final double height;

  /// From the lower edge of the overlay (normally the screen) up to the
  /// control's upper edge: [height] plus what the control stands on (the
  /// keyboard, the bottom safe area, the host's `bottomOffset`). A surface
  /// that reaches the lower edge keeps this much free; 0 when hidden.
  final double bottom;

  /// The insets of the nearest `StarSphereCallOverlay` ([zero] without
  /// one). Rebuilds [context] when they change.
  static StarSphereCallControlInsets of(BuildContext context) =>
      context
          .dependOnInheritedWidgetOfExactType<_CallControlInsetsScope>()
          ?.insets ??
      zero;

  /// The same as a listenable (no rebuild of [context]); a constant
  /// [zero] without an overlay above.
  static ValueListenable<StarSphereCallControlInsets> listenableOf(
    BuildContext context,
  ) =>
      context
          .getInheritedWidgetOfExactType<_CallControlInsetsScope>()
          ?.listenable ??
      const _ZeroInsets();

  @override
  bool operator ==(Object other) =>
      other is StarSphereCallControlInsets &&
      other.visible == visible &&
      other.height == height &&
      other.bottom == bottom;

  @override
  int get hashCode => Object.hash(visible, height, bottom);

  @override
  String toString() =>
      'StarSphereCallControlInsets(visible: $visible, height: $height, '
      'bottom: $bottom)';
}

final class _ZeroInsets
    implements ValueListenable<StarSphereCallControlInsets> {
  const _ZeroInsets();

  @override
  StarSphereCallControlInsets get value => StarSphereCallControlInsets.zero;

  @override
  void addListener(VoidCallback listener) {}

  @override
  void removeListener(VoidCallback listener) {}
}

class _CallControlInsetsScope extends InheritedWidget {
  const _CallControlInsetsScope({
    required this.insets,
    required this.listenable,
    required super.child,
  });

  final StarSphereCallControlInsets insets;
  final ValueListenable<StarSphereCallControlInsets> listenable;

  @override
  bool updateShouldNotify(_CallControlInsetsScope old) => old.insets != insets;
}

/// Keeps the live call one tap away on every screen of the host.
///
/// Put it **once, above the navigator** (for example as
/// `MaterialApp.builder` content):
///
/// ```dart
/// MaterialApp.router(
///   routerConfig: router,
///   builder: (context, child) => StarSphereCallOverlay(
///     client: client,
///     onOpenCall: () => router.push('/call'),
///     child: child!,
///   ),
/// )
/// ```
///
/// While a call is live it floats the call pill (`StarSphereCallPill`:
/// state, elapsed time, mute, hang-up) at the bottom of every route,
/// above the keyboard and the bottom safe area. It hides the pill while a
/// call view or the chat's own call pill is on screen (they have the same
/// controls), and shows it again when that screen is left: the call is
/// the client's, not the screen's. Tapping the pill calls [onOpenCall];
/// the host opens its call route, which attaches to the running call.
///
/// A call that fails stays in the pill with "call again" and "dismiss". A
/// request of the call that waits while no screen shows it (a tool
/// approval, a review) is marked on the pill.
///
/// Surfaces under it read the space it takes from
/// [StarSphereCallControlInsets].
class StarSphereCallOverlay extends StatefulWidget {
  const StarSphereCallOverlay({
    required this.client,
    required this.child,
    this.onOpenCall,
    this.bottomOffset = 0,
    super.key,
  });

  final StarSphereClient client;

  /// The host's app (the navigator).
  final Widget child;

  /// Opens the host's call route (the pill's tap). Null: the pill shows
  /// and controls the call but opens nothing.
  final VoidCallback? onOpenCall;

  /// Extra distance from the bottom, for a host bar the control must not
  /// cover (a bottom navigation bar).
  final double bottomOffset;

  @override
  State<StarSphereCallOverlay> createState() => _StarSphereCallOverlayState();
}

class _StarSphereCallOverlayState extends State<StarSphereCallOverlay> {
  late NexaVoiceController _voice;
  final ValueNotifier<StarSphereCallControlInsets> _insets = ValueNotifier(
    StarSphereCallControlInsets.zero,
  );

  /// A call was live while this overlay was mounted: only such a call's
  /// failure is shown (never an old error found at launch).
  bool _sawCall = false;

  /// The failure the user dismissed.
  Object? _dismissed;

  @override
  void initState() {
    super.initState();
    _attach();
  }

  void _attach() {
    _voice = widget.client.voice;
    _voice.state.addListener(_changed);
    _voice.callSurfaces.addListener(_changed);
    _sawCall = _voice.state.value.isActive;
    final surfaces = _voice.callSurfaces;
    SchedulerBinding.instance
      ..addPostFrameCallback(
        (_) => _guard(() => surfaces.overlay(mounted: true)),
      )
      ..ensureVisualUpdate();
  }

  void _detach() {
    _voice.state.removeListener(_changed);
    final surfaces = _voice.callSurfaces..removeListener(_changed);
    SchedulerBinding.instance.addPostFrameCallback(
      (_) => _guard(() => surfaces.overlay(mounted: false)),
    );
  }

  /// The client may be disposed before a deferred registration runs.
  static void _guard(VoidCallback run) {
    try {
      run();
    } on FlutterError {
      // Disposed: nothing to tell.
    }
  }

  @override
  void didUpdateWidget(StarSphereCallOverlay old) {
    super.didUpdateWidget(old);
    if (old.client != widget.client) {
      _detach();
      _attach();
    }
  }

  @override
  void dispose() {
    _detach();
    _insets.dispose();
    super.dispose();
  }

  void _changed() {
    if (!mounted) return;
    if (_voice.state.value.isActive) {
      _sawCall = true;
      _dismissed = null;
    }
    // The call's state can change while the tree is locked.
    if (SchedulerBinding.instance.schedulerPhase ==
        SchedulerPhase.persistentCallbacks) {
      SchedulerBinding.instance.addPostFrameCallback((_) {
        if (mounted) setState(() {});
      });
      return;
    }
    setState(() {});
  }

  bool get _showControl {
    final s = _voice.state.value;
    final surfaces = _voice.callSurfaces;
    // A call view or the chat's pill is on screen: its controls are the
    // call's controls there.
    if (surfaces.callViewVisible || surfaces.controlVisible) return false;
    if (s.isActive) return true;
    return _sawCall &&
        StarSphereCallPill.callFailed(s) &&
        !identical(s.error, _dismissed);
  }

  @override
  Widget build(BuildContext context) {
    final show = _showControl;
    final media = MediaQuery.maybeOf(context);
    final keyboard = media?.viewInsets.bottom ?? 0;
    // With the keyboard up the control stands on it: the safe area is
    // under the keyboard then.
    final safe = keyboard > 0 ? 0.0 : (media?.padding.bottom ?? 0);
    final below = keyboard + safe + widget.bottomOffset;
    final insets = show
        ? StarSphereCallControlInsets(
            visible: true,
            height: StarSphereCallPill.outerHeight,
            bottom: StarSphereCallPill.outerHeight + below,
          )
        : StarSphereCallControlInsets.zero;
    if (_insets.value != insets) {
      // Listeners (other surfaces) are told after this frame.
      SchedulerBinding.instance.addPostFrameCallback((_) {
        if (mounted) _insets.value = insets;
      });
    }
    return Stack(
      fit: StackFit.passthrough,
      textDirection: Directionality.maybeOf(context) ?? TextDirection.ltr,
      children: [
        _CallControlInsetsScope(
          insets: insets,
          listenable: _insets,
          child: widget.child,
        ),
        Positioned(
          left: 0,
          right: 0,
          bottom: below,
          child: _Scope(
            client: widget.client,
            child: Builder(
              builder: (context) => AnimatedSwitcher(
                duration: NexaMotion.of(context, NexaMotion.medium),
                reverseDuration: NexaMotion.of(context, NexaMotion.short),
                switchInCurve: NexaMotion.emphasizedDecelerate,
                switchOutCurve: NexaMotion.emphasizedAccelerate,
                transitionBuilder: (child, animation) => FadeTransition(
                  opacity: animation,
                  child: SlideTransition(
                    position: Tween(
                      begin: const Offset(0, 0.5),
                      end: Offset.zero,
                    ).animate(animation),
                    child: child,
                  ),
                ),
                child: show
                    ? StarSphereCallPill(
                        key: const ValueKey('star_sphere_call_overlay_pill'),
                        voice: _voice,
                        onOpen: widget.onOpenCall,
                        showFailure: true,
                        onDismiss: () => setState(
                          () => _dismissed = _voice.state.value.error,
                        ),
                        inline: false,
                      )
                    : const SizedBox.shrink(
                        key: ValueKey('star_sphere_call_overlay_none'),
                      ),
              ),
            ),
          ),
        ),
      ],
    );
  }
}

/// The SDK's locale, direction and theme for the control (as the chat and
/// voice views install them for themselves).
class _Scope extends StatelessWidget {
  const _Scope({required this.client, required this.child});

  final StarSphereClient client;
  final Widget child;

  @override
  Widget build(BuildContext context) => ValueListenableBuilder(
    valueListenable: client.uiSettings,
    builder: (context, settings, _) {
      final locale = NexaLocale.fromTag(settings.languageTag);
      return Localizations(
        locale: locale,
        delegates: NexaLocale.delegatesOf(context),
        child: Directionality(
          textDirection: NexaLocale.directionOf(locale),
          child: Theme(
            data: settings.resolveTheme(context, locale),
            child: child,
          ),
        ),
      );
    },
  );
}
