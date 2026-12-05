// T-3625: the real form shows 'Провести' (and hides 'Выдать в работу') for a
// user who may post with four-eyes OFF, asks before the irreversible request,
// and the help sheet says the three words.
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:letflow/features/stock/documents/documents_providers.dart';
import 'package:letflow/features/stock/stock.dart';
import 'package:letflow/features/stock/voice/voice_help.dart';
import 'package:letflow/features/stock/voice/voice_source.dart';
import 'package:letflow/i18n/ui_locale.dart';

import '../../../support/fake_write_gateway.dart';
import '../../../support/load_test_catalogue.dart';
import '../fakes_voice.dart';

const _docs = '/api/v1/modules/stock/documents';
const _direct = '/api/v1/modules/stock/voice/documents/d1/post-direct';

Map<String, Object?> _doc(String state, {required bool fourEyes}) => {
  'id': 'd1',
  'kind': 'receipt',
  'state': state,
  'event_time': '2026-11-05T10:00:00+05:00',
  'org_unit_id': 'o',
  'location_id': 'l',
  'responsible_id': 'r',
  'can_post': true,
  'four_eyes_on': fourEyes,
  'lines': [
    {
      'line_no': 1,
      'catalog_item_id': 'i1',
      'catalog_uom_id': 'u1',
      'quantity': '2',
    },
  ],
};

void main() {
  setUpAll(loadTestMessageCatalogue);
  setUp(() => setUserUiLocale('ru'));
  tearDown(() => setUserUiLocale(null));

  Future<void> open(WidgetTester t, FakeWriteGateway gw) async {
    t.view.physicalSize = const Size(390, 2600);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    final router = GoRouter(
      initialLocation: '$kStockDocumentsPath/d1',
      routes: stockRoutes(),
    );
    await t.pumpWidget(
      ProviderScope(
        overrides: [
          stockGatewayProvider.overrideWithValue(gw),
          voiceSourceProvider.overrideWithValue(FakeVoiceSource()),
        ],
        child: MaterialApp.router(routerConfig: router),
      ),
    );
    await t.pumpAndSettle();
  }

  testWidgets('four-eyes ON keeps Issue and hides Post', (t) async {
    await open(
      t,
      FakeWriteGateway()
        ..on('GET', '$_docs/d1', [_doc('draft', fourEyes: true)]),
    );
    expect(find.byKey(const Key('stock-doc-post')), findsNothing);
    expect(find.byKey(const Key('stock-doc-issue')), findsOneWidget);
  });

  testWidgets('four-eyes OFF: Post only; confirm before the request', (
    t,
  ) async {
    final gw = FakeWriteGateway()
      ..on('GET', '$_docs/d1', [
        _doc('draft', fourEyes: false),
        _doc('issued', fourEyes: false),
      ])
      ..on('POST', _direct, [
        {'outcome': 'posted'},
      ]);
    await open(t, gw);
    expect(find.byKey(const Key('stock-doc-post')), findsOneWidget);
    expect(find.byKey(const Key('stock-doc-issue')), findsNothing);

    await t.tap(find.byKey(const Key('stock-doc-post')));
    await t.pumpAndSettle();
    expect(find.text('Провести документ? Остатки изменятся.'), findsOneWidget);
    expect(gw.callsTo('POST', _direct), isEmpty);

    await t.tap(find.byKey(const Key('stock-doc-post-no')));
    await t.pumpAndSettle();
    expect(gw.callsTo('POST', _direct), isEmpty);

    await t.tap(find.byKey(const Key('stock-doc-post')));
    await t.pumpAndSettle();
    await t.tap(find.byKey(const Key('stock-doc-post-yes')));
    await t.pumpAndSettle();
    expect(gw.callsTo('POST', _direct), hasLength(1));
    expect(find.text('Проведено'), findsOneWidget);
  });

  testWidgets('help sheet says the three words', (t) async {
    await t.pumpWidget(
      const ProviderScope(
        child: MaterialApp(home: Scaffold(body: VoiceHelpSheet())),
      ),
    );
    final text =
        (t.widget(find.byKey(const Key('stock-doc-help-words'))) as Text).data!;
    expect(text, contains('Сохранить'));
    expect(text, contains('Выдать в работу'));
    expect(text, contains('Провести'));
  });
}
