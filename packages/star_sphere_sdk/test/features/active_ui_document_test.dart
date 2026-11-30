// nexa.ui/1 documents through the Active Interaction Surface (design
// "Flutter mapping": presentation → detent). The adapter only chooses the
// document and its detent; it never sends anything.
import 'package:flutter_test/flutter_test.dart';
import 'package:star_sphere_sdk/star_sphere_sdk.dart';

import '../helpers.dart';

int _seq = 0;

ConversationEvent _event(String type, Map<String, Object?> f) =>
    ConversationEvent.tryParse({
      'type': type,
      'event_id': 'evt_${++_seq}',
      'session_id': 'ses_1',
      'sequence': _seq,
      'occurred_at': DateTime.now().toUtc().toIso8601String(),
      ...f,
    })!;

ConversationEvent _ui(String id, String presentation) =>
    _event('ui_presented', {
      'tool_call_id': 'tc_$id',
      'ui': {
        'schema': 'nexa.ui/1',
        'id': id,
        'category': 'choices_forms',
        'presentation': presentation,
        'root': {'id': 'r', 'type': 'text', 'text': 'Hello'},
      },
    });

void main() {
  test('presentation → detent', () {
    expect(
      starSphereDetentForUi(NexaUiPresentation.inlineCard),
      StarSphereSurfaceDetent.peek,
    );
    expect(
      starSphereDetentForUi(NexaUiPresentation.expandable),
      StarSphereSurfaceDetent.peek,
    );
    expect(
      starSphereDetentForUi(NexaUiPresentation.bottomSheet),
      StarSphereSurfaceDetent.sheet,
    );
    expect(
      starSphereDetentForUi(NexaUiPresentation.modal),
      StarSphereSurfaceDetent.focus,
    );
    expect(
      starSphereDetentForUi(NexaUiPresentation.fullscreen),
      StarSphereSurfaceDetent.focus,
    );
  });

  group('StarSphereActiveUiDocumentController', () {
    late StarSphereClient client;
    late StarSphereActiveUiDocumentController docs;

    setUp(() async {
      _seq = 0;
      client = await initMockClient();
      docs = StarSphereActiveUiDocumentController(client.toolCalls);
    });
    tearDown(() async {
      docs.dispose();
      await client.dispose();
    });

    test('present / expand / typing / close / open; newest wins', () {
      client.toolCalls
        ..ingest(_ui('ui_a', 'expandable'))
        ..ingest(_ui('ui_b', 'bottom_sheet'));
      expect(docs.activeId, isNull);
      docs.present('ui_a');
      expect(docs.activeId, 'ui_a');
      expect(docs.detent, StarSphereSurfaceDetent.peek);
      expect(docs.canExpand, isTrue);
      docs.expand();
      expect(docs.detent, StarSphereSurfaceDetent.sheet);
      docs.noteUserTyping();
      expect(docs.detent, StarSphereSurfaceDetent.peek);
      expect(docs.activeId, 'ui_a');

      docs.present('ui_b');
      expect(docs.activeId, 'ui_b');
      expect(docs.detent, StarSphereSurfaceDetent.sheet);
      expect(docs.canExpand, isFalse);
      docs.expand();
      expect(docs.expanded, isFalse);

      docs.close();
      expect(docs.activeId, isNull);
      docs.open('ui_a');
      expect(docs.isActive('ui_a'), isTrue);
      // An unknown document is never shown.
      docs.present('ui_missing');
      expect(docs.activeId, 'ui_a');
    });

    test('a device approval makes it step aside; reset clears it', () {
      client.toolCalls.ingest(_ui('ui_a', 'inline_card'));
      docs.present('ui_a');
      client.toolCalls.ingest(
        _event('tool_call_updated', {
          'tool_call_id': 'tc_loc',
          'tool': 'device.location.get_current',
          'side': 'client',
          'status': 'awaiting_approval',
          'arguments': const <String, Object?>{},
        }),
      );
      expect(docs.activeId, isNull);
      docs.open('ui_a');
      expect(docs.activeId, 'ui_a');
      client.toolCalls.reset();
      expect(docs.activeId, isNull);
    });
  });
}
