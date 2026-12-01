// DEVELOPMENT ONLY: pushed from the Settings developer section, which is
// built only when ExampleConfig.devTools is on. Never in the user flow.
import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:star_sphere_sdk/star_sphere_sdk.dart';

/// What the STUB platform does with the next voice message.
enum VoicePreviewScenario {
  transcribed('Transcribed'),
  transcriptionFailed('STT failed (retry)'),
  sttUnavailable('STT unavailable'),
  emptyTranscript('Empty transcript'),
  deletedAsset('Audio deleted'),
  uploadFails('Upload fails'),
  offline('Offline, then online');

  const VoicePreviewScenario(this.label);
  final String label;
}

/// Voice messages preview: the SDK's real composer voice mode (real
/// microphone, WAV 16 kHz on this device), the real reducer, bubbles and
/// player, driven by a STUB platform that simulates upload,
/// `user_message_accepted.voice_message`, `user_message_transcribed`,
/// `message_failed` (voice codes) and `deleted_asset` locally. Nothing
/// leaves the device; there is no route to any server here.
class VoiceMessagesPreviewPage extends StatefulWidget {
  const VoiceMessagesPreviewPage({
    this.recorder,
    this.step = const Duration(milliseconds: 900),
    super.key,
  });

  /// The recorder to use (tests); null: the device microphone.
  final NexaVoiceRecorderPort Function()? recorder;

  /// Simulated platform latency (zero in tests).
  final Duration step;

  @override
  State<VoiceMessagesPreviewPage> createState() =>
      _VoiceMessagesPreviewPageState();
}

class _VoiceMessagesPreviewPageState extends State<VoiceMessagesPreviewPage> {
  static const _reducer = ConversationReducer();
  static const _session = SessionId('ses_stub');

  ConversationState _conv = ConversationState.initial.copyWith(
    phase: ConversationPhase.active,
  );
  VoicePreviewScenario _scenario = VoicePreviewScenario.transcribed;
  String _lang = 'ar';
  int _seq = 0;
  int _ids = 0;

  /// Stub asset store: asset id → local file (a deleted one is missing).
  final Map<String, String> _assets = {};
  final Set<String> _deleted = {};
  final List<Timer> _timers = [];

  late final NexaVoiceRecorderController _recorder =
      NexaVoiceRecorderController(
        port: (widget.recorder ?? StarSphereVoiceRecorderPort.new)(),
      )..onSend = _send;
  late final StarSphereVoicePlaybackController _playback =
      StarSphereVoicePlaybackController(content: _content);

  @override
  void initState() {
    super.initState();
    unawaited(_recorder.attach('stub_conversation'));
  }

  @override
  void dispose() {
    for (final t in _timers) {
      t.cancel();
    }
    _recorder.dispose();
    _playback.dispose();
    super.dispose();
  }

  Future<Uint8List> _content(String assetId) async {
    final path = _assets[assetId];
    if (path == null || _deleted.contains(assetId)) {
      throw const ServerException(
        statusCode: 404,
        message: 'stub: asset gone',
        serverCode: 'asset_not_found',
      );
    }
    return File(path).readAsBytes();
  }

  void _later(Duration d, void Function() f) {
    _timers.add(
      Timer(d, () {
        if (mounted) f();
      }),
    );
  }

  void _apply(ConversationEvent e) =>
      setState(() => _conv = _reducer.reduce(_conv, e));

  ({EventId eventId, SessionId sessionId, int sequence, DateTime occurredAt})
  get _env => (
    eventId: EventId('ev_stub_${++_seq}'),
    sessionId: _session,
    sequence: _seq,
    occurredAt: DateTime.now().toUtc(),
  );

  void _update(
    String localId,
    ChatMessage Function(ChatMessage m, VoiceMessagePart v) f,
  ) => setState(() => _conv = _reducer.updateVoiceMessage(_conv, localId, f));

  // ------------------------------------------------------------ the stub

  bool _send(VoiceRecording rec) {
    final localId = 'rec_${++_ids}';
    final cid = ClientMessageId('cm_stub_$_ids');
    setState(
      () => _conv = _reducer.addPendingUserMessage(
        _conv,
        clientMessageId: cid,
        text: '',
        now: DateTime.now(),
        voice: VoiceMessagePart(
          localId: localId,
          localPath: rec.path,
          durationMs: rec.duration.inMilliseconds,
          sizeBytes: rec.sizeBytes,
          peaks: rec.peaks,
          uploadPhase: VoiceUploadPhase.uploading,
        ),
      ),
    );
    _upload(localId, _scenario);
    return true;
  }

  void _upload(String localId, VoicePreviewScenario scenario) {
    if (scenario == VoicePreviewScenario.offline) {
      _update(
        localId,
        (m, v) => m.copyWith(
          voice: v.copyWith(uploadPhase: VoiceUploadPhase.waitingNetwork),
        ),
      );
      _later(widget.step * 3, () {
        _update(
          localId,
          (m, v) => m.copyWith(
            voice: v.copyWith(uploadPhase: VoiceUploadPhase.uploading),
          ),
        );
        _upload(localId, VoicePreviewScenario.transcribed);
      });
      return;
    }
    for (var i = 1; i <= 4; i++) {
      _later(widget.step * (i / 4), () {
        _update(
          localId,
          (m, v) => m.copyWith(voice: v.copyWith(uploadProgress: i / 4)),
        );
      });
    }
    _later(widget.step * 1.2, () {
      if (scenario == VoicePreviewScenario.uploadFails) {
        _update(
          localId,
          (m, v) => m.copyWith(
            status: MessageStatus.failed,
            errorCode: 'internal_error',
            retryable: true,
            voice: v.copyWith(uploadPhase: VoiceUploadPhase.failed),
          ),
        );
        return;
      }
      _accept(localId, scenario);
    });
  }

  ChatMessage? _byLocal(String localId) {
    for (final m in _conv.messages) {
      if (m.voice?.localId == localId) return m;
    }
    return null;
  }

  void _accept(String localId, VoicePreviewScenario scenario) {
    final m = _byLocal(localId);
    final v = m?.voice;
    if (m == null || v == null) return;
    final asset = v.assetId ?? 'ast_stub_${++_ids}';
    final path = v.localPath;
    if (path != null) _assets[asset] = path;
    final messageId = MessageId('msg_stub_${++_ids}');
    final part = {
      'type': 'voice_message',
      'asset_id': asset,
      'mime': 'audio/wav',
      'size_bytes': v.sizeBytes ?? 0,
      'duration_ms': v.durationMs,
      'status': 'pending',
    };
    final e = _env;
    _apply(
      ConversationEvent.userMessageAccepted(
        eventId: e.eventId,
        sessionId: e.sessionId,
        sequence: e.sequence,
        occurredAt: e.occurredAt,
        messageId: messageId,
        clientMessageId: m.clientMessageId!,
        voiceMessage: part,
      ),
    );
    final reply = MessageId('msg_stub_reply_${++_ids}');
    final s = _env;
    _apply(
      ConversationEvent.assistantMessageStarted(
        eventId: s.eventId,
        sessionId: s.sessionId,
        sequence: s.sequence,
        occurredAt: s.occurredAt,
        messageId: reply,
        inReplyTo: messageId,
      ),
    );
    _later(widget.step * 1.6, () {
      final code = switch (scenario) {
        VoicePreviewScenario.transcriptionFailed ||
        VoicePreviewScenario.sttUnavailable =>
          VoiceMessageErrorCodes.transcriptionFailed,
        VoicePreviewScenario.emptyTranscript =>
          VoiceMessageErrorCodes.transcriptEmpty,
        _ => null,
      };
      if (code != null) {
        final f = _env;
        _apply(
          ConversationEvent.messageFailed(
            eventId: f.eventId,
            sessionId: f.sessionId,
            sequence: f.sequence,
            occurredAt: f.occurredAt,
            messageId: reply,
            error: EventError(
              code: code,
              message: 'stub',
              retryable: scenario != VoicePreviewScenario.sttUnavailable,
            ),
          ),
        );
        return;
      }
      final text = _lang == 'ar'
          ? 'هلا، أريد باچة لشخصين للبيت بالكرادة، بس تكون مفتوحة هسه وتوصل بسرعة.'
          : 'Hi, I want pacha for two delivered home in Karrada, open now and fast.';
      final t = _env;
      _apply(
        ConversationEvent.userMessageTranscribed(
          eventId: t.eventId,
          sessionId: t.sessionId,
          sequence: t.sequence,
          occurredAt: t.occurredAt,
          messageId: messageId,
          clientMessageId: m.clientMessageId,
          text: text,
          voiceMessage: {
            ...part,
            'status': 'transcribed',
            'transcript': text,
            'language': _lang,
          },
        ),
      );
      _later(widget.step, () {
        final c = _env;
        _apply(
          ConversationEvent.assistantMessageCompleted(
            eventId: c.eventId,
            sessionId: c.sessionId,
            sequence: c.sequence,
            occurredAt: c.occurredAt,
            messageId: reply,
            finishReason: FinishReason.stop,
            fullText: _lang == 'ar'
                ? '(رد تجريبي) تمام، أدور لك هسه.'
                : '(stub reply) Sure, looking now.',
          ),
        );
        if (scenario == VoicePreviewScenario.deletedAsset) {
          _deleted.add(asset);
          // As history shows it after DELETE /assets/{id}: deleted_asset,
          // the transcript stays readable.
          _update(
            localId,
            (m, v) =>
                m.copyWith(voice: v.copyWith(deleted: true, localPath: null)),
          );
          unawaited(_playback.release(localId));
        }
      });
    });
  }

  void _retry(ChatMessage m) {
    final v = m.voice;
    final local = v?.localId;
    if (v == null || local == null) return;
    if (m.status == MessageStatus.failed) {
      _update(
        local,
        (m, v) => m.copyWith(
          status: MessageStatus.pending,
          retryable: false,
          errorCode: null,
          voice: v.copyWith(
            uploadPhase: VoiceUploadPhase.uploading,
            uploadProgress: 0,
          ),
        ),
      );
      _upload(local, VoicePreviewScenario.transcribed);
      return;
    }
    // Transcript retry: the same recording under a new key.
    setState(
      () => _conv = _reducer.rekeyVoiceMessage(
        _conv,
        local,
        ClientMessageId('cm_stub_${++_ids}'),
      ),
    );
    _later(widget.step, () => _accept(local, VoicePreviewScenario.transcribed));
  }

  void _discard(ChatMessage m, {required bool keepAsDraft}) {
    final v = m.voice;
    final local = v?.localId;
    if (v == null || local == null) return;
    setState(() => _conv = _reducer.removeLocalVoiceMessage(_conv, local));
    final path = v.localPath;
    if (keepAsDraft && path != null) {
      unawaited(
        _recorder.restore(
          VoiceRecording(
            path: path,
            duration: v.duration,
            sizeBytes: v.sizeBytes ?? 0,
            peaks: v.peaks,
          ),
        ),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final locale = NexaLocale.fromTag(_lang);
    return Scaffold(
      appBar: AppBar(
        title: const Text('Voice messages preview (dev)'),
        actions: [
          TextButton(
            key: const Key('vm_preview_lang'),
            onPressed: () =>
                setState(() => _lang = _lang == 'ar' ? 'en' : 'ar'),
            child: Text(_lang.toUpperCase()),
          ),
        ],
      ),
      body: Localizations(
        locale: locale,
        delegates: NexaLocale.delegatesOf(context),
        child: Directionality(
          textDirection: NexaLocale.directionOf(locale),
          child: Theme(
            data: NexaTheme.forBrightness(Theme.of(context).brightness, locale),
            child: Builder(builder: _body),
          ),
        ),
      ),
    );
  }

  Widget _body(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return ColoredBox(
      color: scheme.surface,
      child: Column(
        children: [
          Container(
            key: const Key('vm_preview_stub_banner'),
            width: double.infinity,
            color: scheme.tertiaryContainer,
            padding: const EdgeInsets.all(10),
            child: Text(
              'STUB — no server. Upload, acceptance, transcript, failures '
              'and deletion are simulated on this device; the recording and '
              'playback are real.',
              textDirection: TextDirection.ltr,
              style: TextStyle(color: scheme.onTertiaryContainer, fontSize: 12),
            ),
          ),
          SizedBox(
            height: 52,
            child: SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 8),
              child: Row(
                children: [
                  for (final s in VoicePreviewScenario.values)
                    Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 4),
                      child: ChoiceChip(
                        key: Key('vm_preview_${s.name}'),
                        label: Text(s.label),
                        selected: _scenario == s,
                        onSelected: (_) => setState(() => _scenario = s),
                      ),
                    ),
                ],
              ),
            ),
          ),
          Expanded(
            child: ListView.separated(
              key: const Key('vm_preview_list'),
              padding: const EdgeInsets.all(16),
              itemCount: _conv.messages.length,
              separatorBuilder: (_, _) => const SizedBox(height: 12),
              itemBuilder: (context, i) {
                final m = _conv.messages[i];
                if (m.isVoice && m.role == MessageRole.user) {
                  return NexaVoiceMessageBubble(
                    key: ValueKey(m.voice!.localId ?? m.id.value),
                    message: m,
                    playback: _playback,
                    animateIn: true,
                    onRetry: () => _retry(m),
                    onCancelUpload: () => _discard(m, keepAsDraft: true),
                    onDelete: () => _discard(m, keepAsDraft: false),
                  );
                }
                return Align(
                  alignment: AlignmentDirectional.centerStart,
                  child: Text(
                    m.text.isEmpty ? '…' : m.text,
                    style: Theme.of(context).textTheme.bodyLarge,
                  ),
                );
              },
            ),
          ),
          NexaComposer(
            onSend: (_) {},
            voiceMessage: NexaComposerVoice(
              controller: _recorder,
              playback: _playback,
            ),
          ),
        ],
      ),
    );
  }
}
