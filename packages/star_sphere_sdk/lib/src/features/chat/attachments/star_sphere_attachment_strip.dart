import 'dart:io';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:star_sphere_sdk/src/features/chat/attachments/star_sphere_attachment_draft.dart';
import 'package:star_sphere_ui/star_sphere_ui.dart';

/// The files of the message being written, above the composer: one
/// removable preview per file with its name, type, size and upload state
/// (progress while uploading, Retry after a failure).
class StarSphereAttachmentStrip extends StatelessWidget {
  const StarSphereAttachmentStrip({
    required this.draft,
    required this.onRetry,
    this.needsText = false,
    super.key,
  });

  final StarSphereAttachmentDraft draft;

  /// Sends the message again (the failed files upload again).
  final VoidCallback onRetry;

  /// The field is empty: a line says the files need a message.
  final bool needsText;

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: draft,
    builder: (context, _) {
      final files = draft.files;
      final l10n = NexaLocalizations.of(context);
      final skin = StarSphereSkin.of(context);
      return AnimatedSize(
        duration: NexaMotion.of(context, NexaMotion.medium),
        curve: Curves.easeInOutCubic,
        alignment: AlignmentDirectional.bottomStart,
        child: files.isEmpty
            ? const SizedBox(width: double.infinity)
            : Semantics(
                container: true,
                label: l10n.draftFilesLabel,
                child: Column(
                  key: const Key('star_sphere_attachment_strip'),
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    SizedBox(
                      // Grows with the text size (two lines of text at 2x).
                      height:
                          24 +
                          math.max(
                            56.0,
                            MediaQuery.textScalerOf(context).scale(32) + 14,
                          ),
                      child: ListView.separated(
                        scrollDirection: Axis.horizontal,
                        padding: const EdgeInsetsDirectional.fromSTEB(
                          16,
                          8,
                          16,
                          4,
                        ),
                        itemCount: files.length,
                        separatorBuilder: (_, _) => const SizedBox(width: 8),
                        itemBuilder: (context, i) => _FileChip(
                          key: ValueKey('star_sphere_draft_${files[i].id}'),
                          file: files[i],
                          onRemove: draft.uploading
                              ? null
                              : () => draft.remove(files[i].id),
                          onRetry: draft.uploading ? null : onRetry,
                        ),
                      ),
                    ),
                    if (needsText && !draft.uploading)
                      Padding(
                        padding: const EdgeInsetsDirectional.fromSTEB(
                          20,
                          0,
                          20,
                          4,
                        ),
                        child: Text(
                          l10n.draftNeedsText,
                          key: const Key('star_sphere_draft_needs_text'),
                          style: TextStyle(fontSize: 12.5, color: skin.muted),
                        ),
                      ),
                  ],
                ),
              ),
      );
    },
  );
}

class _FileChip extends StatelessWidget {
  const _FileChip({
    required this.file,
    required this.onRemove,
    required this.onRetry,
    super.key,
  });

  final StarSphereDraftFile file;
  final VoidCallback? onRemove;
  final VoidCallback? onRetry;

  @override
  Widget build(BuildContext context) {
    final l10n = NexaLocalizations.of(context);
    final skin = StarSphereSkin.of(context);
    final failed = file.status == StarSphereDraftFileStatus.failed;
    final uploading = file.status == StarSphereDraftFileStatus.uploading;
    final percent = ((file.progress ?? 0) * 100).round();
    final state = switch (file.status) {
      StarSphereDraftFileStatus.ready => l10n.draftReady,
      StarSphereDraftFileStatus.uploading => l10n.draftUploading(percent),
      StarSphereDraftFileStatus.uploaded => l10n.draftUploaded,
      StarSphereDraftFileStatus.failed => l10n.draftFailed,
    };
    final meta = '${_type(file.mimeType)} · ${formatBytes(file.size)}';
    return Semantics(
      label: '${file.name}, $meta, $state',
      child: Container(
        width: 232,
        padding: const EdgeInsetsDirectional.fromSTEB(6, 6, 2, 6),
        decoration: BoxDecoration(
          color: skin.surface2,
          borderRadius: BorderRadius.circular(14),
          border: Border.all(color: failed ? skin.error : skin.line),
        ),
        child: Row(
          children: [
            _Thumb(file: file),
            const SizedBox(width: 8),
            Expanded(
              child: ExcludeSemantics(
                child: Column(
                  mainAxisAlignment: MainAxisAlignment.center,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      file.name,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      textDirection: TextDirection.ltr,
                      style: TextStyle(
                        fontSize: 13,
                        fontWeight: FontWeight.w600,
                        color: skin.ink,
                      ),
                    ),
                    const SizedBox(height: 2),
                    if (uploading)
                      Padding(
                        padding: const EdgeInsets.symmetric(vertical: 4),
                        child: ClipRRect(
                          borderRadius: BorderRadius.circular(2),
                          child: LinearProgressIndicator(
                            key: Key('star_sphere_draft_progress_${file.id}'),
                            value: file.progress,
                            minHeight: 3,
                            color: skin.accent,
                            backgroundColor: skin.line,
                          ),
                        ),
                      )
                    else
                      Text(
                        failed ? state : meta,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 11.5,
                          color: failed ? skin.error : skin.muted,
                        ),
                      ),
                  ],
                ),
              ),
            ),
            if (failed)
              _IconAction(
                key: Key('star_sphere_draft_retry_${file.id}'),
                icon: Icons.refresh_rounded,
                tooltip: l10n.retry,
                onTap: onRetry,
              ),
            _IconAction(
              key: Key('star_sphere_draft_remove_${file.id}'),
              icon: Icons.close_rounded,
              tooltip: l10n.draftRemove(file.name),
              onTap: onRemove,
            ),
          ],
        ),
      ),
    );
  }

  static String _type(String mime) => switch (mime) {
    'application/pdf' => 'PDF',
    'image/png' => 'PNG',
    'image/jpeg' => 'JPEG',
    'image/webp' => 'WEBP',
    _ => mime.split('/').last.toUpperCase(),
  };
}

/// "84 KB", "2.6 MB" (Latin digits; file sizes read the same in both
/// languages).
String formatBytes(int bytes) {
  if (bytes < 1024) return '$bytes B';
  final kb = bytes / 1024;
  if (kb < 1024) return '${kb < 10 ? kb.toStringAsFixed(1) : kb.round()} KB';
  final mb = kb / 1024;
  return '${mb < 10 ? mb.toStringAsFixed(1) : mb.round()} MB';
}

class _Thumb extends StatelessWidget {
  const _Thumb({required this.file});

  final StarSphereDraftFile file;

  @override
  Widget build(BuildContext context) {
    final skin = StarSphereSkin.of(context);
    return ClipRRect(
      borderRadius: BorderRadius.circular(10),
      child: SizedBox.square(
        dimension: 44,
        child: file.isImage
            ? Image.file(
                File(file.path),
                fit: BoxFit.cover,
                cacheWidth: 132,
                errorBuilder: (_, _, _) => _icon(skin, Icons.image_outlined),
              )
            : _icon(skin, Icons.picture_as_pdf_outlined),
      ),
    );
  }

  static Widget _icon(StarSphereSkin skin, IconData icon) => ColoredBox(
    color: skin.accentSoft,
    child: Icon(icon, size: 22, color: skin.accentInk),
  );
}

class _IconAction extends StatelessWidget {
  const _IconAction({
    required this.icon,
    required this.tooltip,
    required this.onTap,
    super.key,
  });

  final IconData icon;
  final String tooltip;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final skin = StarSphereSkin.of(context);
    return IconButton(
      onPressed: onTap,
      tooltip: tooltip,
      icon: Icon(icon, size: 18),
      color: skin.muted,
      disabledColor: skin.muted.withValues(alpha: 0.4),
      constraints: const BoxConstraints.tightFor(width: 44, height: 44),
      padding: EdgeInsets.zero,
    );
  }
}
