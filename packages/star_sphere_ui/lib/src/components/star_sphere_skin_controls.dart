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
