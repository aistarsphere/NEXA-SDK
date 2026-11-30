import 'dart:typed_data';

import 'package:star_sphere_core/star_sphere_core.dart';
import 'package:test/test.dart';

/// Wire events of the Engine guide "Voice messages in text chat" §3-§5.
void main() {
  const reducer = ConversationReducer();
  final t0 = DateTime.utc(2026, 11, 30, 12);
  var seq = 0;

  Map<String, Object?> env(String type, Map<String, Object?> fields) => {
    'type': type,
    'event_id': 'ev_${++seq}',
    'session_id': 'ses_1',
    'sequence': seq,
    'occurred_at': t0.add(Duration(seconds: seq)).toIso8601String(),
    ...fields,
  };

  ConversationEvent parse(Map<String, Object?> json) =>
      ConversationEvent.tryParse(json)!;

  const part = {
    'type': 'voice_message',
    'asset_id': 'ast_7Qe',
    'mime': 'audio/wav',
    'size_bytes': 32044,
    'duration_ms': 1000,
    'status': 'pending',
  };

  ConversationState pendingVoice() => reducer.addPendingUserMessage(
    ConversationState.initial,
    clientMessageId: const ClientMessageId('cm-42'),
    text: '',
    now: t0,
    voice: const VoiceMessagePart(
      localId: 'rec_1',
      localPath: '/tmp/rec_1.wav',
      durationMs: 1000,
      peaks: [0.2, 0.9, 0.4],
      uploadPhase: VoiceUploadPhase.uploading,
      uploadProgress: 0.4,
    ),
  );

  setUp(() => seq = 0);

  group('events', () {
    test('user_message_accepted carries voice_message', () {
      final e = parse(
        env('user_message_accepted', {
          'message_id': 'msg_U1',
          'client_message_id': 'cm-42',
          'voice_message': part,
        }),
      );
      expect(e, isA<UserMessageAcceptedEvent>());
      expect(
        (e as UserMessageAcceptedEvent).voiceMessage?['asset_id'],
        'ast_7Qe',
      );
    });

    test('a malformed voice_message is dropped, the acceptance kept', () {
      final e = parse(
        env('user_message_accepted', {
          'message_id': 'msg_U1',
          'client_message_id': 'cm-42',
          'voice_message': 'oops',
        }),
      );
      expect(e, isA<UserMessageAcceptedEvent>());
      expect((e as UserMessageAcceptedEvent).voiceMessage, isNull);
    });

    test('user_message_transcribed parses; absent optional members ok', () {
      final e = parse(
        env('user_message_transcribed', {
          'message_id': 'msg_U1',
          'text': 'شنو حالة الطقس باچر',
        }),
      );
      expect(e, isA<UserMessageTranscribedEvent>());
      expect((e as UserMessageTranscribedEvent).clientMessageId, isNull);
    });

    test('an unknown status is pending', () {
      final p = VoiceMessagePart.tryParse({...part, 'status': 'queued'});
      expect(p!.status, VoiceTranscriptStatus.pending);
    });
  });

  group('reducer', () {
    test('accepted keeps the local recording and takes the server part', () {
      final s = reducer.reduce(
        pendingVoice(),
        parse(
          env('user_message_accepted', {
            'message_id': 'msg_U1',
            'client_message_id': 'cm-42',
            'voice_message': part,
          }),
        ),
      );
      final m = s.messages.single;
      expect(m.id, const MessageId('msg_U1'));
      expect(m.status, MessageStatus.sent);
      expect(m.voice!.assetId, 'ast_7Qe');
      expect(m.voice!.localPath, '/tmp/rec_1.wav');
      expect(m.voice!.peaks, [0.2, 0.9, 0.4]);
      expect(m.voice!.uploadPhase, VoiceUploadPhase.none);
      expect(m.voice!.transcribing, isTrue);
    });

    test('transcribed fills the transcript; the audio stays', () {
      var s = pendingVoice();
      for (final e in [
        env('user_message_accepted', {
          'message_id': 'msg_U1',
          'client_message_id': 'cm-42',
          'voice_message': part,
        }),
        env('assistant_message_started', {
          'message_id': 'msg_A1',
          'in_reply_to': 'msg_U1',
        }),
        env('user_message_transcribed', {
          'message_id': 'msg_U1',
          'client_message_id': 'cm-42',
          'text': 'شنو حالة الطقس باچر',
          'voice_message': {
            ...part,
            'status': 'transcribed',
            'transcript': 'شنو حالة الطقس باچر',
            'language': 'ar',
          },
        }),
      ]) {
        s = reducer.reduce(s, parse(e));
      }
      final m = s.messageById(const MessageId('msg_U1'))!;
      expect(m.text, 'شنو حالة الطقس باچر');
      expect(m.voice!.status, VoiceTranscriptStatus.transcribed);
      expect(m.voice!.language, 'ar');
      expect(m.voice!.localPath, '/tmp/rec_1.wav');
      expect(m.voice!.playable, isTrue);
      expect(
        s.messageById(const MessageId('msg_A1'))!.inReplyTo,
        const MessageId('msg_U1'),
      );
    });

    ConversationState failedVia(String failedId, String code, bool retryable) {
      var s = pendingVoice();
      for (final e in [
        env('user_message_accepted', {
          'message_id': 'msg_U1',
          'client_message_id': 'cm-42',
          'voice_message': part,
        }),
        env('assistant_message_started', {
          'message_id': 'msg_A1',
          'in_reply_to': 'msg_U1',
        }),
        env('message_failed', {
          'message_id': failedId,
          'error': {'code': code, 'message': 'x', 'retryable': retryable},
        }),
      ]) {
        s = reducer.reduce(s, parse(e));
      }
      return s;
    }

    test('transcription failed on the reply: user part fails, reply goes', () {
      final s = failedVia('msg_A1', 'voice_transcription_failed', true);
      expect(s.messages, hasLength(1));
      final m = s.messages.single;
      expect(m.status, MessageStatus.sent, reason: 'audio still delivered');
      expect(m.voice!.status, VoiceTranscriptStatus.failed);
      expect(m.voice!.errorCode, 'voice_transcription_failed');
      expect(m.voice!.transcriptRetryable, isTrue);
      expect(m.voice!.localPath, isNotNull, reason: 'audio never deleted');
    });

    test('transcription failed on the user message itself', () {
      final s = failedVia('msg_U1', 'voice_transcription_failed', false);
      final m = s.messageById(const MessageId('msg_U1'))!;
      expect(m.voice!.status, VoiceTranscriptStatus.failed);
      expect(m.voice!.transcriptRetryable, isFalse, reason: 'no STT');
    });

    test('empty transcript is always retryable', () {
      final s = failedVia('msg_A1', 'voice_transcript_empty', false);
      expect(s.messages.single.voice!.errorCode, 'voice_transcript_empty');
      expect(s.messages.single.voice!.transcriptRetryable, isTrue);
    });

    test('other failures keep the generic path', () {
      final s = failedVia('msg_A1', 'inference_failed', true);
      expect(
        s.messageById(const MessageId('msg_A1'))!.status,
        MessageStatus.failed,
      );
      expect(
        s.messageById(const MessageId('msg_U1'))!.voice!.status,
        VoiceTranscriptStatus.pending,
      );
    });

    test('retry re-keys the same bubble; acceptance reconciles it', () {
      var s = failedVia('msg_A1', 'voice_transcription_failed', true);
      s = reducer.rekeyVoiceMessage(s, 'rec_1', const ClientMessageId('cm-43'));
      expect(s.messages.single.status, MessageStatus.pending);
      expect(s.messages.single.voice!.status, VoiceTranscriptStatus.pending);
      s = reducer.reduce(
        s,
        parse(
          env('user_message_accepted', {
            'message_id': 'msg_U2',
            'client_message_id': 'cm-43',
            'voice_message': part,
          }),
        ),
      );
      expect(s.messages, hasLength(1));
      expect(s.messages.single.id, const MessageId('msg_U2'));
      expect(s.messages.single.voice!.assetId, 'ast_7Qe');
    });

    test('the reply ends without a transcript: no endless transcribing', () {
      var s = pendingVoice();
      for (final e in [
        env('user_message_accepted', {
          'message_id': 'msg_U1',
          'client_message_id': 'cm-42',
          'voice_message': part,
        }),
        env('assistant_message_started', {
          'message_id': 'msg_A1',
          'in_reply_to': 'msg_U1',
        }),
        env('message_cancelled', {'message_id': 'msg_A1'}),
      ]) {
        s = reducer.reduce(s, parse(e));
      }
      final v = s.messageById(const MessageId('msg_U1'))!.voice!;
      expect(v.transcribing, isFalse);
      expect(v.errorCode, VoiceMessageErrorCodes.notTranscribed);
      // A late transcript still lands.
      s = reducer.reduce(
        s,
        parse(
          env('user_message_transcribed', {
            'message_id': 'msg_U1',
            'text': 'late',
          }),
        ),
      );
      final late = s.messageById(const MessageId('msg_U1'))!;
      expect(late.text, 'late');
      expect(late.voice!.errorCode, isNull);
    });

    test('a cancelled upload removes the unaccepted bubble only', () {
      final s = reducer.removeLocalVoiceMessage(pendingVoice(), 'rec_1');
      expect(s.messages, isEmpty);
    });

    test('session end leaves a local recording retryable', () {
      final s = reducer.reduce(
        pendingVoice(),
        parse(env('session_ended', {'reason': 'expired'})),
      );
      expect(s.messages.single.status, MessageStatus.failed);
      expect(s.messages.single.retryable, isTrue);
    });

    test('history merge keeps the local recording', () {
      final accepted = reducer.reduce(
        pendingVoice(),
        parse(
          env('user_message_accepted', {
            'message_id': 'msg_U1',
            'client_message_id': 'cm-42',
            'voice_message': part,
          }),
        ),
      );
      final s = reducer.mergePersisted(accepted, [
        ChatMessage(
          id: const MessageId('msg_U1'),
          role: MessageRole.user,
          status: MessageStatus.sent,
          createdAt: t0,
          text: 'hi',
          voice: VoiceMessagePart.tryParse({
            ...part,
            'status': 'transcribed',
            'transcript': 'hi',
          }),
        ),
      ]);
      expect(s.messages.single.voice!.localPath, '/tmp/rec_1.wav');
      expect(s.messages.single.voice!.transcript, 'hi');
    });
  });

  group('history parts', () {
    test('voice_message part', () {
      final v = VoiceMessagePart.fromParts([
        {'type': 'text', 'text': 'x'},
        {...part, 'status': 'failed', 'error_code': 'voice_transcript_empty'},
      ]);
      expect(v!.status, VoiceTranscriptStatus.failed);
      expect(v.errorCode, 'voice_transcript_empty');
      expect(v.durationMs, 1000);
    });

    test('deleted_asset only when known to be a recording', () {
      const parts = [
        {'type': 'text', 'text': 'x'},
        {'type': 'deleted_asset'},
      ];
      expect(VoiceMessagePart.fromParts(parts), isNull);
      final v = VoiceMessagePart.fromParts(parts, deletedIsVoice: true)!;
      expect(v.deleted, isTrue);
      expect(v.playable, isFalse);
    });
  });

  group('WAV', () {
    Uint8List tone(int ms, {int rate = 16000}) => VoiceWav.encodePcm16([
      for (var i = 0; i < rate * ms ~/ 1000; i++) (i % 40 < 20 ? 8000 : -8000),
    ], sampleRate: rate);

    test('parses 16 kHz mono PCM', () {
      final info = WavInfo.parse(tone(1500))!;
      expect(info.sampleRate, 16000);
      expect(info.channels, 1);
      expect(info.bitsPerSample, 16);
      expect(info.duration, const Duration(milliseconds: 1500));
      expect(info.acceptedAsVoice, isTrue);
    });

    test('walks extra chunks before data (iOS)', () {
      final plain = tone(1000);
      // Insert a 6-byte `FLLR` chunk between fmt and data.
      final extra = Uint8List.fromList([
        ...plain.sublist(0, 36),
        ...'FLLR'.codeUnits,
        6,
        0,
        0,
        0,
        1,
        2,
        3,
        4,
        5,
        6,
        ...plain.sublist(36),
      ]);
      final info = WavInfo.parse(extra)!;
      expect(info.dataOffset, 58);
      expect(info.duration, const Duration(seconds: 1));
    });

    test('limits: too short, too long, too large, not WAV, format', () {
      expect(VoiceWav.validate(tone(1200)), isNull);
      expect(VoiceWav.validate(tone(800)), VoiceRecordingProblem.tooShort);
      expect(
        VoiceWav.validate(
          tone(3000),
          limits: const VoiceRecordingLimits(maxDuration: Duration(seconds: 2)),
        ),
        VoiceRecordingProblem.tooLong,
      );
      expect(
        VoiceWav.validate(
          tone(2000),
          limits: const VoiceRecordingLimits(maxBytes: 1000),
        ),
        VoiceRecordingProblem.tooLarge,
      );
      expect(
        VoiceWav.validate(Uint8List.fromList(List.filled(64, 1))),
        VoiceRecordingProblem.notWav,
      );
      final rate = tone(1200, rate: 96000);
      expect(VoiceWav.validate(rate), VoiceRecordingProblem.unsupportedFormat);
    });

    test('truncate cuts to the limit and rewrites the sizes', () {
      final cut = VoiceWav.truncate(tone(3000), const Duration(seconds: 2));
      final info = WavInfo.parse(cut)!;
      expect(info.duration, const Duration(seconds: 2));
      expect(cut.length, 44 + 64000);
      final v = ByteData.sublistView(cut);
      expect(v.getUint32(4, Endian.little), cut.length - 8);
      expect(v.getUint32(40, Endian.little), 64000);
      final same = VoiceWav.truncate(tone(1000), const Duration(seconds: 2));
      expect(WavInfo.parse(same)!.duration, const Duration(seconds: 1));
    });

    test('peaks: 30 values, loudest slice is 1, silence is flat', () {
      final samples = [for (var i = 0; i < 16000; i++) i < 8000 ? 4000 : 16000];
      final p = VoiceWav.peaks(VoiceWav.encodePcm16(samples));
      expect(p, hasLength(30));
      expect(p.last, 1.0);
      expect(p.first, closeTo(0.25, 0.01));
      final silent = VoiceWav.peaks(VoiceWav.encodePcm16(List.filled(800, 0)));
      expect(silent.toSet(), {0.08});
      expect(VoiceWav.resample(p, 16), hasLength(16));
    });

    test('recording json round trip', () {
      const r = VoiceRecording(
        path: '/a.wav',
        duration: Duration(milliseconds: 1400),
        sizeBytes: 44844,
        peaks: [0.1, 1],
      );
      final back = VoiceRecording.fromJson(r.toJson())!;
      expect(back.duration, r.duration);
      expect(back.peaks, [0.1, 1.0]);
    });
  });
}
