import 'package:flutter/material.dart';
import 'package:star_sphere_sdk/star_sphere_sdk.dart';

/// Marks a build that carries the developer tools (design: the "DEMO" tag in
/// the chat header). Shown in the app header and on the sign-in screen.
class DevBadge extends StatelessWidget {
  const DevBadge({super.key});

  @override
  Widget build(BuildContext context) {
    final colors = NexaColors.of(context);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 3),
      decoration: BoxDecoration(
        color: colors.warningContainer,
        borderRadius: BorderRadius.circular(5),
      ),
      child: Text(
        'DEV',
        style: Theme.of(context).textTheme.labelSmall?.copyWith(
          color: colors.warning,
          fontWeight: FontWeight.w600,
        ),
      ),
    );
  }
}
