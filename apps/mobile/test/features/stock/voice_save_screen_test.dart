// T-3627: the real form screen saves an open draft by voice through the same
// path as the Save button, names the empty field, and never posts or issues.
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:letflow/features/stock/documents/documents_providers.dart';
import 'package:letflow/features/stock/stock.dart';
import 'package:letflow/features/stock/voice/speech_out.dart';
import 'package:letflow/features/stock/voice/voice_panel.dart';
import 'package:letflow/features/stock/voice/voice_source.dart';
import 'package:letflow/i18n/i18n.dart';

import '../../support/fake_write_gateway.dart';
import '../../support/load_test_catalogue.dart';
import 'fakes_voice.dart';

const _docs = '/api/v1/modules/stock/documents';
const _voice = '/api/v1/modules/stock/voice';

Map<String, Object?> _doc({String? location = 'l'}) => {
  'id': 'd1',
  'kind': 'receipt',
  'state': 'draft',
  'event_time': '2026-11-05T10:00:00+05:00',
  'org_unit_id': 'o',
  'location_id': ?location,
  'responsible_id': 'r',
  'can_post': true,
  'four_eyes_on': false,
  'lines': [
    {
      'line_no': 1,
      'catalog_item_id': 'i1',
      'catalog_uom_id': 'u1',
      'quantity': '2',
    },
  ],
};

/// Writes to the documents or the post/issue routes (reads by POST excluded).
Iterable<RecordedCall> _writes(FakeWriteGateway gw) => gw.calls.where(
  (c) =>
      c.method != 'GET' &&
      (c.path.startsWith(_docs) || c.path.contains('/post')),
);

void main() {
  setUpAll(loadTestMessageCatalogue);
  setUp(() => setUserUiLocale('ru'));
  tearDown(() => setUserUiLocale(null));

  Future<FakeWriteGateway> say(
    WidgetTester t,
    Map<String, Object?> doc,
    _Speech speech,
  ) async {
    t.view.physicalSize = const Size(390, 2600);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    final gw = FakeWriteGateway()
      ..on('GET', '$_docs/d1', [doc])
      ..on('PUT', '$_docs/d1', [_doc()])
      ..on('POST', '$_voice/draft-text', [
        {
          'kind': 'unknown',
          'items': <Object>[],
          'transcript': 'сохрани',
          'command': 'save',
        },
      ]);
    final router = GoRouter(
      initialLocation: '$kStockDocumentsPath/d1',
      routes: stockRoutes(),
    );
    await t.pumpWidget(
      ProviderScope(
        overrides: [
          stockGatewayProvider.overrideWithValue(gw),
          stockVoiceOptionsOpenProvider.overrideWith((ref) => true),
          voiceSourceProvider.overrideWithValue(FakeVoiceSource()),
          speechPortProvider.overrideWithValue(speech),
        ],
        child: MaterialApp.router(routerConfig: router),
      ),
    );
    await t.pumpAndSettle();
    await t.enterText(find.byKey(const Key('stock-voice-text')), 'сохрани');
    await t.pump();
    await t.tap(find.byKey(const Key('stock-voice-text-send')));
    await t.pumpAndSettle();
    return gw;
  }

  testWidgets('SS-1: a valid draft is saved by the Save path; no post', (
    t,
  ) async {
    final speech = _Speech();
    final gw = await say(t, _doc(), speech);
    expect(find.text(tr('stock.voice.save.done')), findsOneWidget);
    expect(speech.said, [tr('stock.voice.save.done')]);
    expect(gw.callsTo('PUT', '$_docs/d1'), hasLength(1));
    final writes = _writes(gw);
    // The ONLY write is the draft save: no post, no issue, no new document.
    expect(writes.map((c) => c.key), ['PUT $_docs/d1']);
  });

  testWidgets('SS-2: an empty required field is named; nothing is sent', (
    t,
  ) async {
    final speech = _Speech();
    final gw = await say(t, _doc(location: null), speech);
    final text = tr(
      'stock.voice.save.missing',
    ).replaceAll('{field}', tr('stock.doc.field.location_id'));
    expect(find.text(text), findsOneWidget);
    expect(speech.said, [text]);
    expect(find.text(tr('stock.voice.save.done')), findsNothing);
    expect(_writes(gw).map((c) => c.key), isEmpty);
  });
}

class _Speech implements SpeechPort {
  final List<String> said = [];
  @override
  Future<bool> hasVoice(String lang) async => true;
  @override
  Future<void> speak(String text, String lang) async => said.add(text);
  @override
  void prime() {}
}
