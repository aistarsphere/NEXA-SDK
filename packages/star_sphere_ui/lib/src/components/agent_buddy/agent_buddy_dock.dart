// AgentBuddyDock — moves the agent avatar between the middle of the call
// screen ("stage") and a small spot in a corner ("docked").
//
// Put it on top of the call screen's content in a Stack. Set [docked] to true
// whenever something needs the space (a menu, a form, the transcript) and back
// to false when it goes away; the avatar glides and resizes by itself and
// keeps animating the whole time.
//
// For the third placement, inside the controls bar, no wrapper is needed:
//   AgentBuddy(state: state, size: 40, showShadow: false)

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

import 'package:star_sphere_ui/src/components/agent_buddy/agent_buddy.dart';

class AgentBuddyDock extends StatelessWidget {
  const AgentBuddyDock({
    super.key,
    required this.docked,
    required this.state,
    this.level,
    this.colors = const AgentBuddyColors(),
    this.stageSize = 260,
    this.dockedSize = 64,
    this.stageAlignment = const Alignment(0, -0.2),
    this.dockAlignment = AlignmentDirectional.topEnd,
    this.padding = const EdgeInsets.all(16),
    this.duration = const Duration(milliseconds: 380),
    this.curve = Curves.easeInOutCubic,
    this.onTapDocked,
    this.semanticLabel,
  });

  /// false: large, in the middle. true: small, in the corner.
  final bool docked;

  final AgentBuddyState state;
  final ValueListenable<double>? level;
  final AgentBuddyColors colors;

  /// Size in the middle of the screen.
  final double stageSize;

  /// Size in the corner.
  final double dockedSize;

  /// Where it sits when large. Slightly above centre leaves room for the
  /// call controls.
  final AlignmentGeometry stageAlignment;

  /// Which corner it docks to. The default follows the text direction, so it
  /// is top-left in Arabic and top-right in English.
  final AlignmentGeometry dockAlignment;

  /// Space kept from the screen edges (add the safe area here if the Stack
  /// is not already inside a SafeArea).
  final EdgeInsetsGeometry padding;

  final Duration duration;
  final Curve curve;

  /// Called when the small avatar is tapped, e.g. to close the menu and
  /// bring it back to the middle.
  final VoidCallback? onTapDocked;

  final String? semanticLabel;

  @override
  Widget build(BuildContext context) {
    final size = docked ? dockedSize : stageSize;
    return AnimatedAlign(
      alignment: docked ? dockAlignment : stageAlignment,
      duration: duration,
      curve: curve,
      child: Padding(
        padding: padding,
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: docked ? onTapDocked : null,
          child: AnimatedContainer(
            duration: duration,
            curve: curve,
            width: size,
            height: size,
            // The avatar is always built at stageSize and scaled by the
            // FittedBox, so resizing never rebuilds or restarts it.
            child: FittedBox(
              child: AgentBuddy(
                state: state,
                level: level,
                colors: colors,
                size: stageSize,
                showShadow: !docked,
                semanticLabel: semanticLabel,
              ),
            ),
          ),
        ),
      ),
    );
  }
}

// Example
//
// Stack(
//   children: [
//     CallContent(),                         // transcript, menus, forms
//     AgentBuddyDock(
//       docked: menuIsOpen || transcriptIsOpen,
//       state: buddyState,
//       level: agentLevel,
//       onTapDocked: closeMenu,
//     ),
//     const Align(
//       alignment: Alignment.bottomCenter,
//       child: CallControls(),
//     ),
//   ],
// )
