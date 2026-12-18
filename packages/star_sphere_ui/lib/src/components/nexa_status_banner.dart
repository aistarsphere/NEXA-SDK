import 'package:flutter/material.dart';
import 'package:star_sphere_ui/src/theme/star_sphere_skin.dart';

/// Tone of a [NexaStatusBanner].
enum NexaBannerTone { info, warning, error, success }

/// Inline banner for session-level states (ended, offline, quota, errors).
class NexaStatusBanner extends StatelessWidget {
  const NexaStatusBanner({
    required this.message,
    this.tone = NexaBannerTone.info,
    this.actionLabel,
    this.onAction,
    super.key,
  });

  final String message;
  final NexaBannerTone tone;
  final String? actionLabel;
  final VoidCallback? onAction;

  @override
  Widget build(BuildContext context) {
    // The design's banner: a soft tone surface, text and icon in the tone.
    final skin = StarSphereSkin.of(context);
    final (bg, fg, icon) = switch (tone) {
      NexaBannerTone.info => (
        skin.surface2,
        skin.ink,
        Icons.info_outline_rounded,
      ),
      NexaBannerTone.warning => (skin.warnSoft, skin.warn, Icons.wifi_rounded),
      NexaBannerTone.error => (
        skin.errorSoft,
        skin.error,
        Icons.warning_amber_rounded,
      ),
      NexaBannerTone.success => (skin.okSoft, skin.ok, Icons.check_rounded),
    };
    return Semantics(
      liveRegion: true,
      child: Container(
        margin: const EdgeInsets.fromLTRB(12, 4, 12, 6),
        padding: const EdgeInsetsDirectional.fromSTEB(14, 8, 8, 8),
        constraints: const BoxConstraints(minHeight: 44),
        decoration: BoxDecoration(
          color: bg,
          borderRadius: BorderRadius.circular(16),
        ),
        child: _layout(
          context,
          icon: Icon(icon, color: fg, size: 18),
          text: Text(
            message,
            style: TextStyle(fontSize: 13.5, height: 1.45, color: fg),
          ),
          action: actionLabel != null && onAction != null
              ? TextButton(
                  onPressed: onAction,
                  style: TextButton.styleFrom(
                    foregroundColor: tone == NexaBannerTone.info
                        ? skin.accentInk
                        : fg,
                  ),
                  child: Text(
                    actionLabel!,
                    style: const TextStyle(
                      fontWeight: FontWeight.w700,
                      decoration: TextDecoration.underline,
                    ),
                  ),
                )
              : null,
        ),
      ),
    );
  }

  /// One line (icon, message, action) normally; at large text the action
  /// moves under the message so nothing overflows.
  Widget _layout(
    BuildContext context, {
    required Widget icon,
    required Widget text,
    Widget? action,
  }) {
    final large = MediaQuery.textScalerOf(context).scale(10) >= 13;
    if (!large || action == null) {
      return Row(
        children: [
          icon,
          const SizedBox(width: 10),
          Expanded(child: text),
          ?action,
        ],
      );
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            icon,
            const SizedBox(width: 10),
            Expanded(child: text),
          ],
        ),
        Align(alignment: AlignmentDirectional.centerEnd, child: action),
      ],
    );
  }
}
