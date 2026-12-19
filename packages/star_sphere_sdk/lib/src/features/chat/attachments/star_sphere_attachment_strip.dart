import 'dart:io';

import 'package:flutter/material.dart';
import 'package:star_sphere_sdk/src/features/chat/attachments/star_sphere_attachment_draft.dart';
import 'package:star_sphere_ui/star_sphere_ui.dart';

/// One file the last pick could not add to the draft (the draft keeps no
/// copy: only its name and the reason remain).
@immutable
final class StarSphereRefusedFile {
  const StarSphereRefusedFile(this.name, this.problem);

  final String name;
  final StarSphereAttachmentProblem problem;
}

/// The files the last pick refused, kept beside [StarSphereAttachmentDraft]
/// (the attach sheet fills it, the tray shows each one ringed in the error
/// tone with one sentence until the user removes it). The message should
/// not be sent while [isNotEmpty].
final class StarSphereDraftRefusals extends ChangeNotifier {
  StarSphereDraftRefusals._();

  static final _of = Expando<StarSphereDraftRefusals>('refusals');

  /// The refusals of [draft] (one per draft, created on first use).
  static StarSphereDraftRefusals of(StarSphereAttachmentDraft draft) =>
      _of[draft] ??= StarSphereDraftRefusals._();

  final List<StarSphereRefusedFile> _files = [];

  List<StarSphereRefusedFile> get files => List.unmodifiable(_files);
  bool get isEmpty => _files.isEmpty;
  bool get isNotEmpty => _files.isNotEmpty;

  /// Replaces the refusals with those of a new pick (file name → problem).
  void set(Map<String, StarSphereAttachmentProblem> refused) {
    if (_files.isEmpty && refused.isEmpty) return;
    _files
      ..clear()
      ..addAll([
        for (final MapEntry(:key, :value) in refused.entries)
          StarSphereRefusedFile(key, value),
      ]);
    notifyListeners();
  }

  /// The user removed the refused file at [index].
  void removeAt(int index) {
    if (index < 0 || index >= _files.length) return;
    _files.removeAt(index);
    notifyListeners();
  }

  void clear() {
    if (_files.isEmpty) return;
    _files.clear();
    notifyListeners();
  }
}

/// The one sentence that says why [file] was not added.
String starSphereRefusalText(
  NexaLocalizations l10n,
  StarSphereAttachmentLimits limits,
  StarSphereRefusedFile file,
) {
  final name = file.name;
  return switch (file.problem) {
    StarSphereAttachmentProblem.tooMany => l10n.draftTooMany(limits.maxCount),
    StarSphereAttachmentProblem.tooLarge => l10n.draftTooLarge(
      name,
      '${limits.maxFileBytes ~/ (1024 * 1024)} MB',
    ),
    StarSphereAttachmentProblem.totalTooLarge => l10n.draftTotalTooLarge(
      name,
      '${limits.maxTotalBytes ~/ (1024 * 1024)} MB',
    ),
    StarSphereAttachmentProblem.unsupportedType => l10n.draftUnsupported(name),
    StarSphereAttachmentProblem.heic => l10n.draftHeic(name),
    StarSphereAttachmentProblem.unreadable => l10n.draftUnreadable(name),
  };
}

/// The files of the message being written, in a tray above the composer
/// (design: Attach board, step 2 Review): 68 px thumbnails (a type tile for
/// a document), each with ✕; an upload shows its percent on the thumbnail;
/// a failed upload or a refused file is ringed in the error tone with one
/// sentence under the tray; a failed one keeps Retry.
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
  Widget build(BuildContext context) {
    final refusals = StarSphereDraftRefusals.of(draft);
    return ListenableBuilder(
      listenable: Listenable.merge([draft, refusals]),
      builder: (context, _) {
        final files = draft.files;
        final refused = refusals.files;
        final l10n = NexaLocalizations.of(context);
        final skin = StarSphereSkin.of(context);
        final failed = files.any(
          (f) => f.status == StarSphereDraftFileStatus.failed,
        );
        final empty = files.isEmpty && refused.isEmpty;
        final notes = <Widget>[
          if (refused.isNotEmpty)
            _Note(
              key: const Key('star_sphere_draft_refused'),
              text: {
                for (final r in refused)
                  starSphereRefusalText(l10n, draft.limits, r),
              }.join('\n'),
              color: skin.error,
              icon: Icons.error_outline_rounded,
            )
          else if (failed && !draft.uploading)
            _Note(
              key: const Key('star_sphere_draft_failed'),
              text: l10n.draftSendFailed,
              color: skin.error,
              icon: Icons.error_outline_rounded,
            ),
          if (needsText && files.isNotEmpty && !draft.uploading)
            _Note(
              key: const Key('star_sphere_draft_needs_text'),
              text: l10n.draftNeedsText,
              color: skin.muted,
            ),
        ];
        return AnimatedSize(
          duration: NexaMotion.of(context, NexaMotion.medium),
          curve: Curves.easeInOutCubic,
          alignment: AlignmentDirectional.bottomStart,
          child: empty
              ? const SizedBox(width: double.infinity)
              : Padding(
                  padding: const EdgeInsets.fromLTRB(10, 4, 10, 8),
                  child: Semantics(
                    container: true,
                    label: l10n.draftFilesLabel,
                    child: StarSphereSkinSurface(
                      key: const Key('star_sphere_attachment_strip'),
                      radius: BorderRadius.circular(22),
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          SizedBox(
                            height: _Slot.size,
                            child: ListView(
                              scrollDirection: Axis.horizontal,
                              padding: const EdgeInsetsDirectional.only(
                                start: 12,
                                end: 4,
                              ),
                              children: [
                                for (final f in files)
                                  _FileSlot(
                                    key: ValueKey('star_sphere_draft_${f.id}'),
                                    file: f,
                                    onRemove: draft.uploading
                                        ? null
                                        : () => draft.remove(f.id),
                                    onRetry: draft.uploading ? null : onRetry,
                                  ),
                                for (final (i, r) in refused.indexed)
                                  _RefusedSlot(
                                    key: ValueKey(
                                      'star_sphere_draft_refused_$i',
                                    ),
                                    index: i,
                                    file: r,
                                    sentence: starSphereRefusalText(
                                      l10n,
                                      draft.limits,
                                      r,
                                    ),
                                    onRemove: () => refusals.removeAt(i),
                                  ),
                              ],
                            ),
                          ),
                          if (notes.isNotEmpty)
                            Padding(
                              padding: const EdgeInsetsDirectional.fromSTEB(
                                14,
                                6,
                                14,
                                0,
                              ),
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.stretch,
                                spacing: 4,
                                children: notes,
                              ),
                            ),
                          const SizedBox(height: 12),
                        ],
                      ),
                    ),
                  ),
                ),
        );
      },
    );
  }
}

class _Note extends StatelessWidget {
  const _Note({required this.text, required this.color, this.icon, super.key});

  final String text;
  final Color color;
  final IconData? icon;

  @override
  Widget build(BuildContext context) => Row(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      if (icon != null) ...[
        Padding(
          padding: const EdgeInsets.only(top: 2),
          child: Icon(icon, size: 15, color: color),
        ),
        const SizedBox(width: 6),
      ],
      Expanded(
        child: Text(
          text,
          style: TextStyle(
            fontSize: 12.5,
            height: 1.4,
            fontWeight: icon == null ? FontWeight.w400 : FontWeight.w600,
            color: color,
          ),
        ),
      ),
    ],
  );
}

/// The type label of a file: "PDF", "PNG", "JPG"…
String starSphereFileType(String? mime, String? name) {
  switch (mime) {
    case 'application/pdf':
      return 'PDF';
    case 'image/png':
      return 'PNG';
    case 'image/jpeg':
      return 'JPG';
    case 'image/webp':
      return 'WEBP';
  }
  final n = name ?? '';
  final dot = n.lastIndexOf('.');
  if (dot > 0 && dot < n.length - 1 && n.length - dot <= 6) {
    return n.substring(dot + 1).toUpperCase();
  }
  final sub = mime?.split('/').last ?? '';
  return sub.isEmpty || sub.length > 5 ? 'FILE' : sub.toUpperCase();
}

/// One thumbnail with room around its top-end corner for the 44 px ✕
/// target (a Stack hit-tests only inside its own bounds).
class _Slot extends StatelessWidget {
  const _Slot({
    required this.thumb,
    required this.removeKey,
    required this.removeTooltip,
    required this.onRemove,
  });

  static const double thumb68 = 68;
  static const double _head = 17;
  static const double size = thumb68 + _head;

  final Widget thumb;
  final Key removeKey;
  final String removeTooltip;
  final VoidCallback? onRemove;

  @override
  Widget build(BuildContext context) {
    final skin = StarSphereSkin.of(context);
    return SizedBox(
      width: size,
      height: size,
      child: Stack(
        children: [
          PositionedDirectional(
            start: 0,
            bottom: 0,
            width: thumb68,
            height: thumb68,
            child: thumb,
          ),
          PositionedDirectional(
            top: 0,
            end: 0,
            width: 44,
            height: 44,
            child: Tooltip(
              message: removeTooltip,
              child: Semantics(
                button: true,
                enabled: onRemove != null,
                label: removeTooltip,
                excludeSemantics: true,
                child: InkResponse(
                  key: removeKey,
                  onTap: onRemove,
                  radius: 22,
                  child: Center(
                    child: AnimatedOpacity(
                      opacity: onRemove == null ? 0.4 : 1,
                      duration: NexaMotion.of(context, NexaMotion.short),
                      child: Container(
                        width: 26,
                        height: 26,
                        decoration: BoxDecoration(
                          color: skin.ink,
                          shape: BoxShape.circle,
                        ),
                        child: Icon(
                          Icons.close_rounded,
                          size: 15,
                          color: skin.bg,
                        ),
                      ),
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

/// The rounded 68 px square: a photo or a type tile, ringed in the error
/// tone when [ring], with [overlay] on top.
class _Thumb extends StatelessWidget {
  const _Thumb({
    required this.label,
    this.path,
    this.ring = false,
    this.overlay,
  });

  final String label;
  final String? path;
  final bool ring;
  final Widget? overlay;

  @override
  Widget build(BuildContext context) {
    final skin = StarSphereSkin.of(context);
    final tile = DecoratedBox(
      decoration: BoxDecoration(
        gradient: LinearGradient(
          begin: AlignmentDirectional.topStart,
          end: AlignmentDirectional.bottomEnd,
          colors: [skin.surface2, skin.accentSoft],
        ),
      ),
      child: Center(
        child: Text(
          label,
          textDirection: TextDirection.ltr,
          textScaler: TextScaler.noScaling,
          style: TextStyle(
            fontFamily: 'monospace',
            fontSize: 11,
            fontWeight: FontWeight.w600,
            color: skin.accentInk,
          ),
        ),
      ),
    );
    final p = path;
    return ClipRRect(
      borderRadius: BorderRadius.circular(16),
      child: Stack(
        fit: StackFit.expand,
        children: [
          if (p != null)
            Image.file(
              File(p),
              fit: BoxFit.cover,
              cacheWidth:
                  (_Slot.thumb68 * MediaQuery.devicePixelRatioOf(context))
                      .round(),
              errorBuilder: (_, _, _) => tile,
            )
          else
            tile,
          ?overlay,
          if (ring)
            IgnorePointer(
              child: DecoratedBox(
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(16),
                  border: Border.all(color: skin.error, width: 2),
                ),
              ),
            ),
        ],
      ),
    );
  }
}

class _FileSlot extends StatelessWidget {
  const _FileSlot({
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
    final type = starSphereFileType(file.mimeType, file.name);
    final meta = '$type · ${formatBytes(file.size)}';
    final Widget? overlay = uploading
        ? ColoredBox(
            color: skin.scrim,
            child: Center(
              child: Text(
                '$percent%',
                key: Key('star_sphere_draft_progress_${file.id}'),
                textDirection: TextDirection.ltr,
                textScaler: TextScaler.noScaling,
                style: const TextStyle(
                  // On the scrim over the photo, in every skin.
                  color: Colors.white,
                  fontSize: 12,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ),
          )
        : failed
        ? ColoredBox(
            color: skin.scrim,
            child: Center(
              child: IconButton(
                key: Key('star_sphere_draft_retry_${file.id}'),
                tooltip: l10n.retry,
                onPressed: onRetry,
                icon: const Icon(Icons.refresh_rounded, size: 22),
                color: skin.error,
                constraints: const BoxConstraints.tightFor(
                  width: 44,
                  height: 44,
                ),
                padding: EdgeInsets.zero,
              ),
            ),
          )
        : null;
    return Semantics(
      label: '${file.name}, $meta, $state',
      child: _Slot(
        removeKey: Key('star_sphere_draft_remove_${file.id}'),
        removeTooltip: l10n.draftRemove(file.name),
        onRemove: onRemove,
        thumb: _Thumb(
          label: type,
          path: file.isImage ? file.path : null,
          ring: failed,
          overlay: overlay,
        ),
      ),
    );
  }
}

class _RefusedSlot extends StatelessWidget {
  const _RefusedSlot({
    required this.index,
    required this.file,
    required this.sentence,
    required this.onRemove,
    super.key,
  });

  final int index;
  final StarSphereRefusedFile file;
  final String sentence;
  final VoidCallback onRemove;

  @override
  Widget build(BuildContext context) {
    final l10n = NexaLocalizations.of(context);
    final skin = StarSphereSkin.of(context);
    return Semantics(
      label: sentence,
      child: _Slot(
        removeKey: Key('star_sphere_draft_refused_remove_$index'),
        removeTooltip: l10n.draftRemove(file.name),
        onRemove: onRemove,
        thumb: _Thumb(
          label: starSphereFileType(null, file.name),
          ring: true,
          overlay: ColoredBox(
            color: skin.scrim,
            child: Center(
              child: Icon(
                Icons.error_outline_rounded,
                size: 22,
                color: skin.error,
              ),
            ),
          ),
        ),
      ),
    );
  }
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
