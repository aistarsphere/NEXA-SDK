import 'package:flutter/material.dart';
import 'package:star_sphere_ui/src/theme/star_sphere_skin.dart';

/// A small grey heading over a group (the boards' section labels).
class StarSphereSectionLabel extends StatelessWidget {
  const StarSphereSectionLabel(this.text, {super.key});

  final String text;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsetsDirectional.fromSTEB(6, 18, 6, 8),
    child: Text(
      text,
      style: TextStyle(
        fontSize: 12.5,
        fontWeight: FontWeight.w600,
        color: StarSphereSkin.of(context).muted,
      ),
    ),
  );
}

/// Rows on one card, separated by hairlines (settings, menus, lists).
class StarSphereRowGroup extends StatelessWidget {
  const StarSphereRowGroup({required this.children, super.key});

  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    final skin = StarSphereSkin.of(context);
    return StarSphereSkinSurface(
      radius: BorderRadius.circular(18),
      child: Material(
        type: MaterialType.transparency,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            for (final (i, c) in children.indexed) ...[
              if (i > 0) Divider(height: 1, thickness: 1, color: skin.line),
              c,
            ],
          ],
        ),
      ),
    );
  }
}

/// One row of a [StarSphereRowGroup]: icon, label, value and a chevron.
class StarSphereRow extends StatelessWidget {
  const StarSphereRow({
    required this.label,
    this.icon,
    this.value,
    this.subtitle,
    this.onTap,
    this.danger = false,
    this.chevron = true,
    this.trailing,
    super.key,
  });

  final String label;
  final IconData? icon;
  final String? value;
  final String? subtitle;
  final VoidCallback? onTap;

  /// Red label and icon (destructive rows).
  final bool danger;
  final bool chevron;

  /// Replaces the value and chevron (a switch).
  final Widget? trailing;

  @override
  Widget build(BuildContext context) {
    final skin = StarSphereSkin.of(context);
    final ink = danger ? skin.error : skin.ink;
    final rtl = Directionality.of(context) == TextDirection.rtl;
    return InkWell(
      onTap: onTap,
      child: ConstrainedBox(
        constraints: const BoxConstraints(minHeight: 56),
        child: Padding(
          padding: const EdgeInsetsDirectional.fromSTEB(16, 10, 12, 10),
          child: Row(
            children: [
              if (icon != null) ...[
                Icon(icon, size: 22, color: ink),
                const SizedBox(width: 14),
              ],
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      label,
                      style: TextStyle(
                        fontSize: 15,
                        fontWeight: FontWeight.w600,
                        color: ink,
                      ),
                    ),
                    if (subtitle != null)
                      Padding(
                        padding: const EdgeInsets.only(top: 2),
                        child: Text(
                          subtitle!,
                          style: TextStyle(fontSize: 12.5, color: skin.muted),
                        ),
                      ),
                  ],
                ),
              ),
              if (trailing != null)
                trailing!
              else ...[
                if (value != null)
                  Padding(
                    padding: const EdgeInsetsDirectional.only(start: 8),
                    child: Text(
                      value!,
                      style: TextStyle(fontSize: 13.5, color: skin.muted),
                    ),
                  ),
                if (chevron && onTap != null)
                  Icon(
                    rtl
                        ? Icons.chevron_left_rounded
                        : Icons.chevron_right_rounded,
                    color: skin.muted,
                  ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

/// The boards' pill switcher: options in a soft track, the chosen one filled
/// ([accent] = accent fill; otherwise a raised surface).
class StarSphereSegmented<T> extends StatelessWidget {
  const StarSphereSegmented({
    required this.options,
    required this.selected,
    required this.onChanged,
    this.accent = false,
    super.key,
  });

  final List<(T, String)> options;
  final T selected;
  final ValueChanged<T> onChanged;
  final bool accent;

  @override
  Widget build(BuildContext context) {
    final skin = StarSphereSkin.of(context);
    return Container(
      padding: const EdgeInsets.all(4),
      decoration: BoxDecoration(
        color: skin.surface2,
        borderRadius: BorderRadius.circular(24),
      ),
      child: Row(
        children: [
          for (final (value, label) in options)
            Expanded(
              child: Semantics(
                selected: value == selected,
                button: true,
                child: GestureDetector(
                  key: ValueKey('segment_$value'),
                  behavior: HitTestBehavior.opaque,
                  onTap: () => onChanged(value),
                  child: AnimatedContainer(
                    duration: const Duration(milliseconds: 180),
                    height: 40,
                    alignment: Alignment.center,
                    decoration: BoxDecoration(
                      color: value != selected
                          ? Colors.transparent
                          : accent
                          ? skin.accent
                          : skin.surface,
                      borderRadius: BorderRadius.circular(20),
                    ),
                    child: Text(
                      label,
                      style: TextStyle(
                        fontSize: 14,
                        fontWeight: value == selected
                            ? FontWeight.w700
                            : FontWeight.w500,
                        color: value == selected && accent
                            ? skin.onAccent
                            : skin.ink,
                      ),
                    ),
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }
}

/// The tone of a [StarSphereNotice].
enum StarSphereTone { neutral, ok, warn, error, info }

/// One line that says what happened, with at most one way out (the boards'
/// banners: offline, failed, cancelled, saved copy, done).
class StarSphereNotice extends StatelessWidget {
  const StarSphereNotice({
    required this.text,
    this.tone = StarSphereTone.neutral,
    this.icon,
    this.actionLabel,
    this.onAction,
    super.key,
  });

  final String text;
  final StarSphereTone tone;
  final IconData? icon;
  final String? actionLabel;
  final VoidCallback? onAction;

  @override
  Widget build(BuildContext context) {
    final skin = StarSphereSkin.of(context);
    final (bg, fg) = switch (tone) {
      StarSphereTone.neutral => (skin.surface2, skin.ink),
      StarSphereTone.ok => (skin.okSoft, skin.ok),
      StarSphereTone.warn => (skin.warnSoft, skin.warn),
      StarSphereTone.error => (skin.errorSoft, skin.error),
      StarSphereTone.info => (skin.infoSoft, skin.info),
    };
    final glyph =
        icon ??
        switch (tone) {
          StarSphereTone.neutral => Icons.info_outline_rounded,
          StarSphereTone.ok => Icons.check_rounded,
          StarSphereTone.warn ||
          StarSphereTone.error => Icons.warning_amber_rounded,
          StarSphereTone.info => Icons.info_outline_rounded,
        };
    return Container(
      constraints: const BoxConstraints(minHeight: 44),
      padding: const EdgeInsetsDirectional.fromSTEB(14, 8, 8, 8),
      decoration: BoxDecoration(
        color: bg,
        borderRadius: BorderRadius.circular(16),
      ),
      child: Row(
        children: [
          Icon(glyph, size: 18, color: fg),
          const SizedBox(width: 10),
          Expanded(
            child: Text(
              text,
              style: TextStyle(fontSize: 13.5, height: 1.45, color: fg),
            ),
          ),
          if (actionLabel != null && onAction != null)
            TextButton(
              onPressed: onAction,
              style: TextButton.styleFrom(
                foregroundColor: tone == StarSphereTone.neutral
                    ? skin.accentInk
                    : fg,
                minimumSize: const Size(48, 36),
              ),
              child: Text(
                actionLabel!,
                style: const TextStyle(
                  fontWeight: FontWeight.w700,
                  decoration: TextDecoration.underline,
                ),
              ),
            ),
        ],
      ),
    );
  }
}

/// A first-run or nothing-here state: a round icon, a title, one sentence
/// and at most one action.
class StarSphereEmptyState extends StatelessWidget {
  const StarSphereEmptyState({
    required this.icon,
    required this.title,
    this.body,
    this.action,
    super.key,
  });

  final IconData icon;
  final String title;
  final String? body;
  final Widget? action;

  @override
  Widget build(BuildContext context) {
    final skin = StarSphereSkin.of(context);
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              width: 64,
              height: 64,
              decoration: BoxDecoration(
                color: skin.surface2,
                shape: BoxShape.circle,
              ),
              child: Icon(icon, size: 28, color: skin.ink),
            ),
            const SizedBox(height: 14),
            Text(
              title,
              textAlign: TextAlign.center,
              style: TextStyle(
                fontSize: 17,
                fontWeight: FontWeight.w700,
                color: skin.ink,
              ),
            ),
            if (body != null) ...[
              const SizedBox(height: 6),
              Text(
                body!,
                textAlign: TextAlign.center,
                style: TextStyle(
                  fontSize: 13.5,
                  height: 1.5,
                  color: skin.muted,
                ),
              ),
            ],
            if (action != null) ...[const SizedBox(height: 18), action!],
          ],
        ),
      ),
    );
  }
}

/// Skeleton rows shaped like a list (loading).
class StarSphereSkeletonRows extends StatelessWidget {
  const StarSphereSkeletonRows({this.rows = 4, super.key});

  final int rows;

  @override
  Widget build(BuildContext context) {
    final skin = StarSphereSkin.of(context);
    Widget bar(double w, double h) => FractionallySizedBox(
      widthFactor: w,
      alignment: AlignmentDirectional.centerStart,
      child: Container(
        height: h,
        decoration: BoxDecoration(
          color: skin.skeleton,
          borderRadius: BorderRadius.circular(h / 2),
        ),
      ),
    );
    return Semantics(
      label: MaterialLocalizations.of(context).refreshIndicatorSemanticLabel,
      child: Column(
        children: [
          for (var i = 0; i < rows; i++) ...[
            if (i > 0) Divider(height: 1, color: skin.line),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 16),
              child: Column(
                children: [
                  bar(0.6, 12),
                  const SizedBox(height: 10),
                  bar(0.9, 10),
                ],
              ),
            ),
          ],
        ],
      ),
    );
  }
}
