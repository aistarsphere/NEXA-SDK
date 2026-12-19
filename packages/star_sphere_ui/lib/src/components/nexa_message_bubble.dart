import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:star_sphere_core/star_sphere_core.dart';
import 'package:star_sphere_ui/l10n/generated/nexa_localizations.dart';
import 'package:star_sphere_ui/src/components/nexa_rich_text.dart';
import 'package:star_sphere_ui/src/components/nexa_streaming_caret.dart';
import 'package:star_sphere_ui/src/components/nexa_typing_indicator.dart';
import 'package:star_sphere_ui/src/theme/nexa_colors.dart';
import 'package:star_sphere_ui/src/theme/nexa_motion.dart';
import 'package:star_sphere_ui/src/theme/star_sphere_skin.dart';

/// One [ChatMessage]. Tool results are rendered separately by
/// `NexaToolResultCard`; this widget only shows text and status.
///
/// Design (NEXA Assistant Phone): the user's message is a primary-colour
/// bubble with a tucked end corner; the assistant's reply is unboxed rich
/// text with a copy action once it is complete. Each message takes its text
/// direction from its content, not from the UI language.
class NexaMessageBubble extends StatelessWidget {
  const NexaMessageBubble({
    required this.message,
    this.onRetry,
    this.onDelete,
    super.key,
  });

  final ChatMessage message;

  /// Shown for failed, retryable user messages.
  final VoidCallback? onRetry;

  /// Removes a failed user message from this device (design "Failed: …
  /// Resend and Delete").
  final VoidCallback? onDelete;

  @override
  Widget build(BuildContext context) {
    final l10n = NexaLocalizations.of(context);
    final colors = NexaColors.of(context);
    final theme = Theme.of(context);
    final isUser = message.role == MessageRole.user;
    final showTyping = message.isInProgress && message.text.isEmpty;
    final width = MediaQuery.sizeOf(context).width;

    final semanticsLabel = isUser
        ? l10n.semanticsUserMessage(message.text)
        : l10n.semanticsAssistantMessage(message.text);

    final Widget content;
    if (isUser) {
      content = Container(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
        decoration: BoxDecoration(
          color: colors.userBubble,
          // Glass (`--ub`): the bubble in the accent's gradient, unless the
          // host gave its own bubble colour.
          gradient: switch (Theme.of(context).extension<StarSphereSkin>()) {
            final skin?
                when skin.userBubbleGradient.length >= 2 &&
                    skin.userBubble == colors.userBubble =>
              LinearGradient(
                begin: AlignmentDirectional.topStart,
                end: AlignmentDirectional.bottomEnd,
                colors: skin.userBubbleGradient,
              ),
            _ => null,
          },
          borderRadius: const BorderRadiusDirectional.only(
            topStart: Radius.circular(22),
            topEnd: Radius.circular(22),
            bottomStart: Radius.circular(22),
            bottomEnd: Radius.circular(6),
          ),
          // A message that did not go through never looks sent.
          border: message.status == MessageStatus.failed
              ? Border.all(color: StarSphereSkin.of(context).error, width: 1.5)
              : null,
        ),
        child: Text(
          message.text,
          textDirection: nexaTextDirectionOf(message.text),
          style: theme.textTheme.bodyLarge?.copyWith(
            color: colors.onUserBubble,
          ),
        ),
      );
    } else if (showTyping) {
      content = Padding(
        padding: const EdgeInsets.symmetric(vertical: 8),
        child: NexaTypingIndicator(color: theme.colorScheme.onSurfaceVariant),
      );
    } else {
      content = NexaRichText(
        message.text,
        style: theme.textTheme.bodyLarge?.copyWith(
          color: message.status == MessageStatus.cancelled
              ? theme.colorScheme.onSurfaceVariant
              : theme.colorScheme.onSurface,
        ),
        trailing: message.isInProgress
            ? NexaStreamingCaret(color: theme.colorScheme.primary)
            : null,
      );
    }

    return Align(
      alignment: isUser
          ? AlignmentDirectional.centerEnd
          : AlignmentDirectional.centerStart,
      child: ConstrainedBox(
        constraints: BoxConstraints(maxWidth: width * (isUser ? 0.82 : 0.92)),
        child: Column(
          crossAxisAlignment: isUser
              ? CrossAxisAlignment.end
              : CrossAxisAlignment.stretch,
          mainAxisSize: MainAxisSize.min,
          children: [
            Semantics(
              label: showTyping ? null : semanticsLabel,
              excludeSemantics: !showTyping,
              child: AnimatedSize(
                duration: NexaMotion.of(context, NexaMotion.short),
                curve: NexaMotion.standard,
                alignment: AlignmentDirectional.topStart,
                child: content,
              ),
            ),
            _StatusRow(message: message, onRetry: onRetry, onDelete: onDelete),
          ],
        ),
      ),
    );
  }
}

class _StatusRow extends StatelessWidget {
  const _StatusRow({required this.message, this.onRetry, this.onDelete});

  final ChatMessage message;
  final VoidCallback? onRetry;
  final VoidCallback? onDelete;

  @override
  Widget build(BuildContext context) {
    final l10n = NexaLocalizations.of(context);
    final scheme = Theme.of(context).colorScheme;
    final style = Theme.of(context).textTheme.labelSmall;
    final isUser = message.role == MessageRole.user;

    switch (message.status) {
      case MessageStatus.failed when isUser:
        // Design "Failed": «ما انرسلت» with Resend and Delete right under
        // the bubble; icon and words, never colour alone.
        final skin = StarSphereSkin.of(context);
        Widget action(String key, String label, VoidCallback onTap) =>
            TextButton(
              key: Key(key),
              onPressed: onTap,
              style: TextButton.styleFrom(
                foregroundColor: skin.error,
                minimumSize: const Size(48, 36),
                padding: const EdgeInsets.symmetric(horizontal: 8),
              ),
              child: Text(
                label,
                style: const TextStyle(
                  fontSize: 12.5,
                  fontWeight: FontWeight.w700,
                ),
              ),
            );
        return Padding(
          key: const Key('nexa_message_failed_row'),
          padding: const EdgeInsets.only(top: 4),
          child: Wrap(
            crossAxisAlignment: WrapCrossAlignment.center,
            alignment: WrapAlignment.end,
            children: [
              Icon(Icons.error_outline_rounded, size: 15, color: skin.error),
              const SizedBox(width: 4),
              Text(
                l10n.messageNotSent,
                style: TextStyle(
                  fontSize: 12.5,
                  fontWeight: FontWeight.w600,
                  color: skin.error,
                ),
              ),
              if (message.retryable && onRetry != null)
                action('nexa_message_resend', l10n.messageResend, onRetry!),
              if (onDelete != null)
                action('nexa_message_delete', l10n.messageDelete, onDelete!),
            ],
          ),
        );
      case MessageStatus.failed:
        // The assistant's reply failed: one strip in its block with Retry.
        final skin = StarSphereSkin.of(context);
        return Padding(
          padding: const EdgeInsets.only(top: 4),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(Icons.warning_amber_rounded, size: 15, color: skin.error),
              const SizedBox(width: 4),
              Flexible(
                child: Text(
                  isUser ? l10n.messageFailed : l10n.sessionError,
                  style: TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w600,
                    color: skin.error,
                  ),
                ),
              ),
              if (message.retryable && onRetry != null)
                TextButton(
                  onPressed: onRetry,
                  style: TextButton.styleFrom(
                    foregroundColor: skin.error,
                    minimumSize: const Size(48, 32),
                    padding: const EdgeInsets.symmetric(horizontal: 8),
                  ),
                  child: Text(
                    l10n.retry,
                    style: const TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
            ],
          ),
        );
      case MessageStatus.cancelled:
        return Padding(
          padding: const EdgeInsets.only(top: 4),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(
                Icons.stop_circle_outlined,
                size: 16,
                color: scheme.onSurfaceVariant,
              ),
              const SizedBox(width: 6),
              Text(
                l10n.messageCancelled,
                style: style?.copyWith(color: scheme.onSurfaceVariant),
              ),
            ],
          ),
        );
      case MessageStatus.pending:
        return Padding(
          padding: const EdgeInsets.only(top: 4),
          child: SizedBox(
            width: 12,
            height: 12,
            child: CircularProgressIndicator(
              strokeWidth: 1.5,
              color: scheme.onSurfaceVariant,
            ),
          ),
        );
      case MessageStatus.completed:
        if (isUser || message.text.isEmpty) return const SizedBox.shrink();
        // Under the start of the text, which follows the reply's language.
        return Directionality(
          textDirection:
              nexaTextDirectionOf(message.text) ?? Directionality.of(context),
          child: Align(
            alignment: AlignmentDirectional.centerStart,
            child: _CopyButton(text: message.text),
          ),
        );
      case MessageStatus.sent:
      case MessageStatus.streaming:
        return const SizedBox.shrink();
    }
  }
}

class _CopyButton extends StatefulWidget {
  const _CopyButton({required this.text});
  final String text;

  @override
  State<_CopyButton> createState() => _CopyButtonState();
}

class _CopyButtonState extends State<_CopyButton> {
  bool _copied = false;
  Timer? _reset;

  @override
  void dispose() {
    _reset?.cancel();
    super.dispose();
  }

  Future<void> _copy() async {
    await Clipboard.setData(ClipboardData(text: widget.text));
    if (!mounted) return;
    setState(() => _copied = true);
    _reset?.cancel();
    _reset = Timer(const Duration(seconds: 2), () {
      if (mounted) setState(() => _copied = false);
    });
  }

  @override
  Widget build(BuildContext context) {
    final l10n = NexaLocalizations.of(context);
    final scheme = Theme.of(context).colorScheme;
    return Padding(
      // Optically align the icon with the text start (design: -10px).
      padding: const EdgeInsetsDirectional.only(top: 2),
      child: Transform.translate(
        offset: Offset(
          Directionality.of(context) == TextDirection.rtl ? 10 : -10,
          0,
        ),
        child: IconButton(
          key: const Key('nexa_message_copy'),
          tooltip: _copied ? l10n.messageCopied : l10n.messageCopy,
          onPressed: _copy,
          iconSize: 18,
          color: _copied
              ? NexaColors.of(context).success
              : scheme.onSurfaceVariant,
          icon: Icon(
            _copied ? Icons.check_rounded : Icons.content_copy_rounded,
          ),
        ),
      ),
    );
  }
}
