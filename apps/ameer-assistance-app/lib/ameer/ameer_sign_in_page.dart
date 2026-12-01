import 'package:flutter/material.dart';
import 'package:nexa_example/ameer/ameer_session_controller.dart';
import 'package:nexa_example/assistant/app_strings.dart';
import 'package:nexa_example/assistant/dev_badge.dart';
import 'package:nexa_example/brand/ameer_logo.dart';
import 'package:nexa_example/brand/labeeb_brand.dart';
import 'package:nexa_example/example_config.dart';

/// AMEER mode, signed out: the brand, a short explanation and "Sign in with
/// Google", with the outcome of the last attempt (cancelled, failed,
/// temporarily unavailable, account disabled).
///
/// Signed in but not connected ([AmeerPhase.unavailable]): "assistant
/// unavailable" or "can't connect", with Try again and Sign out. The
/// session is kept; a network problem never signs the user out.
class AmeerSignInPage extends StatelessWidget {
  const AmeerSignInPage({
    required this.controller,
    this.devTools = ExampleConfig.devTools,
    super.key,
  });

  final AmeerSessionController controller;

  /// Shows the `DEV` mark: this build carries the developer tools (an
  /// internal QA or debug build, never a store build).
  final bool devTools;

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: controller,
    builder: (context, _) => Scaffold(
      body: SafeArea(
        child: Stack(
          children: [
            Center(
              child: SingleChildScrollView(
                padding: const EdgeInsets.all(24),
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 420),
                  child: switch (controller.phase) {
                    AmeerPhase.starting ||
                    AmeerPhase.ready => const _Starting(),
                    AmeerPhase.unavailable => _Unavailable(
                      controller: controller,
                    ),
                    AmeerPhase.signedOut ||
                    AmeerPhase.signingIn => _SignIn(controller: controller),
                  },
                ),
              ),
            ),
            if (devTools)
              const PositionedDirectional(
                top: 12,
                end: 16,
                child: DevBadge(key: Key('ameer_sign_in_dev_badge')),
              ),
          ],
        ),
      ),
    ),
  );
}

class _Starting extends StatelessWidget {
  const _Starting();

  @override
  Widget build(BuildContext context) => const Column(
    key: Key('ameer_starting'),
    mainAxisSize: MainAxisSize.min,
    children: [
      AmeerLogo(size: 96, semanticLabel: null),
      SizedBox(height: 24),
      SizedBox.square(
        dimension: 28,
        child: CircularProgressIndicator(strokeWidth: 3),
      ),
    ],
  );
}

class _Header extends StatelessWidget {
  const _Header({required this.title, required this.body});
  final String title;
  final String body;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        AmeerLogo(
          key: const Key('ameer_sign_in_logo'),
          size: 96,
          semanticLabel: Labeeb.name(
            Localizations.localeOf(context).languageCode,
          ),
        ),
        const SizedBox(height: 20),
        Text(
          title,
          textAlign: TextAlign.center,
          style: theme.textTheme.headlineSmall?.copyWith(
            fontWeight: FontWeight.w600,
          ),
        ),
        const SizedBox(height: 8),
        Text(
          body,
          textAlign: TextAlign.center,
          style: theme.textTheme.bodyMedium?.copyWith(
            color: theme.colorScheme.onSurfaceVariant,
          ),
        ),
      ],
    );
  }
}

class _SignIn extends StatelessWidget {
  const _SignIn({required this.controller});
  final AmeerSessionController controller;

  @override
  Widget build(BuildContext context) {
    final s = AppStrings.of(context);
    final busy = controller.phase == AmeerPhase.signingIn;
    final message = switch (controller.issue) {
      AmeerIssue.cancelled => s.signInCancelled,
      AmeerIssue.signInFailed => s.signInFailed,
      AmeerIssue.temporarilyUnavailable => s.signInUnavailable,
      AmeerIssue.accountDisabled => s.accountDisabled,
      AmeerIssue.assistantUnavailable => s.assistantUnavailableBody,
      null => null,
    };
    return Column(
      key: const Key('ameer_sign_in'),
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _Header(title: s.signInTitle, body: s.signInBody),
        const SizedBox(height: 28),
        if (message != null) ...[
          _Notice(
            key: Key('ameer_issue_${controller.issue!.name}'),
            text: message,
            error:
                controller.issue != AmeerIssue.cancelled &&
                controller.issue != AmeerIssue.temporarilyUnavailable,
          ),
          const SizedBox(height: 16),
        ],
        FilledButton.icon(
          key: const Key('ameer_sign_in_google'),
          onPressed: busy ? null : controller.signIn,
          style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(52)),
          icon: busy
              ? const SizedBox.square(
                  dimension: 18,
                  child: CircularProgressIndicator(strokeWidth: 2),
                )
              : const Icon(Icons.account_circle_outlined),
          label: Text(s.signInWithGoogle),
        ),
      ],
    );
  }
}

class _Unavailable extends StatelessWidget {
  const _Unavailable({required this.controller});
  final AmeerSessionController controller;

  @override
  Widget build(BuildContext context) {
    final s = AppStrings.of(context);
    final assistant = controller.issue == AmeerIssue.assistantUnavailable;
    return Column(
      key: Key(
        assistant ? 'ameer_assistant_unavailable' : 'ameer_connection_problem',
      ),
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _Header(
          title: assistant
              ? s.assistantUnavailableTitle
              : s.connectionProblemTitle,
          body: assistant
              ? s.assistantUnavailableBody
              : s.connectionProblemBody,
        ),
        if (controller.user case final user?) ...[
          const SizedBox(height: 20),
          Card(
            key: const Key('ameer_unavailable_account'),
            child: ListTile(
              leading: const Icon(Icons.account_circle_outlined),
              title: Text(
                user.displayName ?? user.email ?? '',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
              subtitle: user.email == null || user.displayName == null
                  ? null
                  : Text(
                      user.email!,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
            ),
          ),
        ],
        const SizedBox(height: 28),
        FilledButton.icon(
          key: const Key('ameer_retry'),
          onPressed: controller.retry,
          style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(52)),
          icon: const Icon(Icons.refresh_rounded),
          label: Text(s.tryAgain),
        ),
        const SizedBox(height: 8),
        TextButton(
          key: const Key('ameer_retry_sign_out'),
          onPressed: controller.signOut,
          child: Text(s.signOut),
        ),
        if (ExampleConfig.devTools) ...[
          const SizedBox(height: 16),
          OutlinedButton(
            key: const Key('ameer_debug_discard_access'),
            onPressed: controller.debugDiscardAccessToken,
            child: const Text('DEV: discard access token (test refresh)'),
          ),
        ],
      ],
    );
  }
}

class _Notice extends StatelessWidget {
  const _Notice({required this.text, required this.error, super.key});
  final String text;
  final bool error;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
      decoration: BoxDecoration(
        color: error ? scheme.errorContainer : scheme.surfaceContainerHigh,
        borderRadius: BorderRadius.circular(14),
      ),
      child: Row(
        children: [
          Icon(
            error ? Icons.error_outline_rounded : Icons.info_outline_rounded,
            size: 20,
            color: error ? scheme.onErrorContainer : scheme.onSurfaceVariant,
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Text(
              text,
              style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                color: error
                    ? scheme.onErrorContainer
                    : scheme.onSurfaceVariant,
              ),
            ),
          ),
        ],
      ),
    );
  }
}
