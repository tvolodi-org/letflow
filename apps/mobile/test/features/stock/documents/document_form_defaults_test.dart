// T-3532: the defaults of a new stock document form (the signed-in user's
// employee, the only org unit, today as the receive date).
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:letflow/api/api_error.dart';
import 'package:letflow/auth/kv_store.dart';
import 'package:letflow/features/stock/documents/document_draft.dart';
import 'package:letflow/features/stock/documents/document_form_controller.dart';
import 'package:letflow/features/stock/documents/document_kinds.dart';
import 'package:letflow/features/stock/documents/document_pickers.dart';
import 'package:letflow/features/stock/documents/documents_api.dart';
import 'package:letflow/features/stock/documents/documents_providers.dart';
import 'package:letflow/features/stock/stock.dart';
import 'package:letflow/features/stock/voice/voice_models.dart';
import 'package:letflow/i18n/i18n.dart';

import '../../../support/fake_write_gateway.dart';
import '../../../support/load_test_catalogue.dart';

const _docs = '/api/v1/modules/stock/documents';
const _query = '/api/v1/entities/query';
const _me = '/api/v1/me/access';

late FakeWriteGateway gw;
late MemoryKv kv;

Map<String, dynamic> _record(String id, [String? userId]) => {
  'record_id': id,
  'field_values': {'name': id, 'full_name': id, 'user_id': ?userId},
};

/// [units] org units; the second of two employees is linked to user `U-1`.
void _script({int units = 1, Object me = const {'user_id': 'u-1'}}) {
  gw.on('GET', _me, [me]);
  gw.on('POST', _query, [
    (Object? data) {
      final entity = (data as Map)['entity_type'];
      return {
        'items': switch (entity) {
          'org_unit' => [for (var i = 1; i <= units; i++) _record('unit-$i')],
          'org_employee' => [_record('emp-1'), _record('emp-me', 'U-1')],
          _ => [_record('$entity-1')],
        },
      };
    },
  ]);
}

DocFormController _controller(DocKind kind) => DocFormController(
  api: StockDocumentsApi(gw),
  pickers: PickerLoader(gw),
  choices: kv,
  draft: DocDraft(kind: kind, eventTime: '2026-12-01T10:00:00+05:00'),
);

Future<void> _pump(WidgetTester tester, String start) async {
  tester.view.physicalSize = const Size(390, 3000);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  final router = GoRouter(initialLocation: start, routes: stockRoutes());
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        stockGatewayProvider.overrideWithValue(gw),
        lastChoicesProvider.overrideWithValue(kv),
      ],
      child: MaterialApp.router(routerConfig: router),
    ),
  );
  await tester.pumpAndSettle();
}

/// The text a picker field shows.
Finder _shown(String key, String text) => find.descendant(
  of: find.byKey(Key('stock-doc-field-$key')),
  matching: find.text(text),
);

void main() {
  setUpAll(loadTestMessageCatalogue);
  setUp(() {
    gw = FakeWriteGateway();
    kv = MemoryKv();
  });

  testWidgets('F1: a new receipt has unit, responsible and today filled', (
    tester,
  ) async {
    _script();
    final before = DateTime.now();
    await _pump(tester, '$kStockDocumentsPath/new/receipt');
    expect(_shown('org_unit_id', 'unit-1'), findsOneWidget);
    expect(_shown('responsible_id', 'emp-me'), findsOneWidget);
    expect(_shown('location_id', tr('stock.doc.pick')), findsOneWidget);
    final days = {
      for (final t in [before, DateTime.now()])
        receivedOnDefault(t, t.timeZoneOffset),
    };
    final date = tester.widget<EditableText>(
      find.descendant(
        of: find.byKey(const Key('stock-doc-field-received_on')),
        matching: find.byType(EditableText),
      ),
    );
    expect(days, contains(date.controller.text));
    // The unit stays an ordinary field: its picker still opens.
    await tester.tap(find.byKey(const Key('stock-doc-field-org_unit_id')));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('stock-doc-option-unit-1')), findsOneWidget);
  });

  testWidgets('F2: the saved body carries the defaults and a changed date', (
    tester,
  ) async {
    _script();
    gw.on('POST', _docs, [
      (Object? d) => {...(d as Map), 'id': 'd1', 'state': 'draft'},
    ]);
    await _pump(tester, '$kStockDocumentsPath/new/receipt');
    for (final (field, option) in [
      ('stock-doc-field-location_id', 'location_node-1'),
      ('stock-doc-line-0-item', 'catalog_item-1'),
      ('stock-doc-line-0-uom', 'catalog_uom-1'),
    ]) {
      await tester.tap(find.byKey(Key(field)));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(Key('stock-doc-option-$option')));
      await tester.pumpAndSettle();
    }
    await tester.enterText(
      find.byKey(const Key('stock-doc-field-received_on')),
      '2026-11-30',
    );
    await tester.enterText(
      find.byKey(const Key('stock-doc-line-0-quantity')),
      '1',
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('stock-doc-save')));
    await tester.pumpAndSettle();
    final body = gw.callsTo('POST', _docs).single.data as Map;
    expect(body['org_unit_id'], 'unit-1');
    expect(body['responsible_id'], 'emp-me');
    expect(body['received_on'], '2026-11-30');
  });

  testWidgets('F3: a loaded draft gets no default', (tester) async {
    _script();
    gw.on('GET', '$_docs/d1', [
      {
        'id': 'd1',
        'kind': 'receipt',
        'state': 'draft',
        'event_time': '2026-11-05T10:00:00+05:00',
        'lines': const [],
      },
    ]);
    await _pump(tester, '$kStockDocumentsPath/d1');
    expect(_shown('org_unit_id', tr('stock.doc.pick')), findsOneWidget);
    expect(_shown('responsible_id', tr('stock.doc.pick')), findsOneWidget);
    expect(find.textContaining(RegExp(r'^\d{4}-\d\d-\d\d$')), findsNothing);
    expect(gw.callsTo('GET', _me), isEmpty);
  });

  test('C1: of two units the first, then the one chosen last', () async {
    _script(units: 2);
    final first = _controller(DocKind.issue);
    await first.proposeDefaults();
    expect(first.draft.value('org_unit_id'), 'unit-1');
    first.setField('org_unit_id', 'unit-2');
    first.setField('location_id', 'location_node-1');
    first.setField('responsible_id', 'emp-1');
    await pumpEventQueue();
    final next = _controller(DocKind.issue);
    await next.proposeDefaults();
    expect(next.draft.value('org_unit_id'), 'unit-2');
    expect(next.draft.value('location_id'), 'location_node-1');
    expect(next.draft.value('responsible_id'), 'emp-me'); // linked wins
    _script(units: 2, me: const {'user_id': 'u-2'});
    final other = _controller(DocKind.issue);
    await other.proposeDefaults();
    expect(other.draft.value('org_unit_id'), 'unit-1');
    expect(other.draft.value('location_id'), '');
  });

  testWidgets('M1: no employee link is said; a choice is remembered and can '
      'be forgotten', (tester) async {
    _script(me: const {'user_id': 'nobody'});
    await _pump(tester, '$kStockDocumentsPath/new/receipt');
    expect(find.text(tr('stock.doc.default.notLinked')), findsOneWidget);
    await tester.tap(find.byKey(const Key('stock-doc-field-responsible_id')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('stock-doc-option-emp-1')));
    await tester.pumpAndSettle();
    await tester.pumpWidget(const SizedBox());
    await _pump(tester, '$kStockDocumentsPath/new/receipt');
    expect(_shown('responsible_id', 'emp-1'), findsOneWidget);
    await tester.tap(find.byKey(const Key('stock-doc-forget')));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('stock-doc-forget')), findsNothing);
    expect(await kv.read('letflow.stock_choices.nobody'), '{}');
  });

  test('M2: no unit, an unread account and an unread list are said', () async {
    _script(units: 0, me: const NetworkUnavailableError());
    final c = _controller(DocKind.issue);
    await c.proposeDefaults();
    final [unit, _, person, ...] = c.draft.spec.fields;
    expect(c.defaultHint(unit), tr('stock.doc.default.noOrgUnit'));
    expect(c.defaultHint(person), contains(tr('session.noConnection')));
    gw.on('POST', _query, [const ForbiddenError()]);
    final next = _controller(DocKind.issue);
    await next.proposeDefaults();
    final refused = tr('renderer.state.permissionDenied');
    expect(next.defaultHint(unit), contains(refused));
  });

  test(
    'C2: no linked employee or no answer leaves responsible empty',
    () async {
      for (final me in <Object>[
        const {'user_id': 'someone-else'},
        const <String, dynamic>{},
        const NetworkUnavailableError(),
      ]) {
        gw = FakeWriteGateway();
        _script(me: me);
        final c = _controller(DocKind.issue);
        await c.proposeDefaults();
        expect(c.draft.value('responsible_id'), '', reason: '$me');
        expect(c.draft.value('org_unit_id'), 'unit-1', reason: '$me');
      }
    },
  );

  test('C3: two sides get the unit; only From gets the responsible', () async {
    for (final kind in [DocKind.transfer, DocKind.returnDoc]) {
      _script();
      final c = _controller(kind);
      await c.proposeDefaults();
      for (final f in c.draft.spec.fields.where(
        (f) => f.entity == 'org_unit',
      )) {
        expect(c.draft.value(f.key), 'unit-1', reason: f.key);
      }
      expect(c.draft.value('from_responsible_id'), 'emp-me');
      expect(c.draft.value('to_responsible_id'), '');
    }
  });

  test('C4: a choice made while the defaults load is kept', () async {
    _script();
    final c = _controller(DocKind.issue);
    final pending = c.proposeDefaults();
    c.setField('org_unit_id', 'chosen-unit');
    c.setField('responsible_id', 'emp-1');
    await pending;
    expect(c.draft.value('org_unit_id'), 'chosen-unit');
    expect(c.draft.value('responsible_id'), 'emp-1');
  });

  test('C5: a voice draft keeps the defaults, before and after them', () async {
    const voice = VoiceDraft(
      kind: 'receipt',
      items: [],
      location: VoicePlace(id: 'place-9', code: '', name: 'Shelf'),
      toLocation: null,
      quantity: null,
      transcript: '',
    );
    for (final voiceFirst in [false, true]) {
      _script();
      final c = _controller(DocKind.receipt);
      c.setField('received_on', '2026-12-01');
      final pending = c.proposeDefaults();
      if (!voiceFirst) await pending;
      await c.applyVoiceDraft(voice);
      await pending;
      expect(c.draft.header, {
        'received_on': '2026-12-01',
        'location_id': 'place-9',
        'org_unit_id': 'unit-1',
        'responsible_id': 'emp-me',
      });
    }
    // Speech replaces a proposed or manually chosen place.
    await kv.write('letflow.stock_choices.u-1', '{"location_id":"proposed"}');
    gw.on('POST', _query, [
      {
        'items': [_record('proposed')],
      },
    ]);
    final c = _controller(DocKind.receipt);
    await c.proposeDefaults();
    await c.applyVoiceDraft(voice);
    expect(c.draft.value('location_id'), 'place-9');
    c.setField('location_id', 'by-hand');
    await c.applyVoiceDraft(voice);
    expect(c.draft.value('location_id'), 'place-9');
  });

  test(
    'voice replaces a filled place and Undo restores it; lines append',
    () async {
      _script();
      final c = _controller(DocKind.receipt);
      c.setField('location_id', 'old-place');
      c.setField('org_unit_id', 'unit-existing');
      c.setField('responsible_id', 'employee-existing');
      c.setField('received_on', '2026-12-01');
      const replace = VoiceDraft(
        kind: 'receipt',
        items: [],
        location: VoicePlace(id: 'new-place', code: '', name: 'New shelf'),
        toLocation: null,
        quantity: null,
        transcript: '',
      );
      await c.applyVoiceDraft(replace);
      expect(c.draft.value('location_id'), 'new-place');
      c.undoVoice();
      expect(c.draft.value('location_id'), 'old-place');

      const lines = VoiceDraft(
        kind: 'receipt',
        items: [
          VoiceItem(id: 'item-1', code: '', name: 'One', baseUnit: ''),
          VoiceItem(id: 'item-2', code: '', name: 'Two', baseUnit: ''),
        ],
        location: null,
        toLocation: null,
        quantity: '1',
        transcript: '',
      );
      c.draft = c.draft.copyWith(
        lines: [
          const DocLine(item: 'existing', quantity: '1'),
          const DocLine(),
        ],
      );
      await c.applyVoiceDraft(lines);
      await c.chooseVoiceItem(
        const VoiceItem(id: 'item-1', code: '', name: 'One', baseUnit: ''),
      );
      await c.applyVoiceDraft(lines);
      await c.chooseVoiceItem(
        const VoiceItem(id: 'item-2', code: '', name: 'Two', baseUnit: ''),
      );
      expect(
        c.draft.lines.map((line) => line.item).where((id) => id.isNotEmpty),
        ['existing', 'item-1', 'item-2'],
      );
      expect(c.draft.value('org_unit_id'), 'unit-existing');
      expect(c.draft.value('responsible_id'), 'employee-existing');
      expect(c.draft.value('received_on'), '2026-12-01');
    },
  );

  test('R1: the receive date is never after the server event day', () {
    final late = DateTime.utc(2026, 11, 30, 20); // 1 Dec 01:00 at UTC+5
    String day(int hours) => receivedOnDefault(late, Duration(hours: hours));
    expect(day(5), '2026-12-01'); // a phone in the stock zone
    expect(day(0), '2026-11-30'); // behind it: the phone's own day
    final evening = DateTime.utc(2026, 11, 30, 17); // 30 Nov 22:00 at UTC+5
    expect(
      receivedOnDefault(evening, const Duration(hours: 9)), // ahead of it
      '2026-11-30',
    );
  });
}
