// T-3578: a unit, item, lot or place shows its code and name, never a raw id.
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:letflow/auth/kv_store.dart';
import 'package:letflow/features/stock/documents/document_draft.dart';
import 'package:letflow/features/stock/documents/document_form_controller.dart';
import 'package:letflow/features/stock/documents/document_kinds.dart';
import 'package:letflow/features/stock/documents/document_pickers.dart';
import 'package:letflow/features/stock/documents/documents_api.dart';
import 'package:letflow/features/stock/documents/documents_providers.dart';
import 'package:letflow/features/stock/stock.dart';
import 'package:letflow/i18n/i18n.dart';

import '../../../support/fake_write_gateway.dart';
import '../../../support/load_test_catalogue.dart';

const _query = '/api/v1/entities/query';
const _uuid = 'aaaaaaaa-1111-4222-8333-bbbbbbbbbbbb';
const _item = 'bbbbbbbb-1111-4222-8333-cccccccccccc';
const _ou = 'ffffffff-1111-4222-8333-111111111111';
final _uuidPattern = RegExp(
  r'[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}',
);

late FakeWriteGateway gw;

/// Answers `entities/query` by `record_id` from [known]; others find nothing.
void _script(Map<String, Map<String, dynamic>> known) {
  gw.on('POST', _query, [
    (Object? data) {
      final d = data as Map;
      final filters = (d['filters'] as List).cast<Map>();
      final byId = filters.where((f) => f['field'] == 'record_id');
      final id = byId.isEmpty ? null : byId.first['value'];
      return {
        'items': [
          if (id != null && known.containsKey(id))
            {'record_id': id, 'field_values': known[id]},
        ],
      };
    },
  ]);
}

DocFormController _controller(DocDraft draft) => DocFormController(
  api: StockDocumentsApi(gw),
  pickers: PickerLoader(gw),
  choices: MemoryKv(),
  draft: draft,
);

DocDraft _draft({String uom = _uuid}) => DocDraft(
  kind: DocKind.receipt,
  eventTime: '2026-12-01T10:00:00+05:00',
  lines: [DocLine(item: _item, uom: uom, quantity: '1')],
);

void main() {
  setUpAll(loadTestMessageCatalogue);
  setUp(() => gw = FakeWriteGateway());

  test('a unit shows code and name', () async {
    _script({
      _uuid: {'code': 'шт', 'name': 'штука'},
    });
    final c = _controller(_draft());
    await c.resolveNames();
    expect(c.labelOf(_uuid, 'catalog_uom'), 'шт — штука');
  });

  test('an unknown unit shows the plain text, never the id', () async {
    _script({});
    final c = _controller(_draft());
    await c.resolveNames();
    expect(
      c.labelOf(_uuid, 'catalog_uom'),
      tr('stock.doc.unknown.catalog_uom'),
    );
    expect(
      c.labelOf(_item, 'catalog_item'),
      tr('stock.doc.unknown.catalog_item'),
    );
  });

  test('the unit preset from an item base unit is named at once', () async {
    _script({
      _uuid: {'code': 'кг', 'name': 'килограмм'},
    });
    final c = _controller(_draft(uom: ''));
    c.chooseItem(
      0,
      const PickerOption(_item, 'A1  Flour', {'base_uom_id': _uuid}),
    );
    await c.resolveNames();
    expect(c.draft.lines[0].uom, _uuid);
    expect(c.labelOf(_uuid, 'catalog_uom'), 'кг — килограмм');
  });

  test('the picker never makes the id a label', () async {
    _script({_uuid: <String, dynamic>{}});
    final one = await PickerLoader(gw).loadOne('catalog_uom', _uuid);
    expect(one!.label, '');
  });

  Future<void> pumpLoaded(
    WidgetTester tester,
    Map<String, Map<String, dynamic>> known,
  ) async {
    tester.view.physicalSize = const Size(390, 3000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    gw.on('GET', '$kStockDocumentsApi/doc-1', [
      {
        'id': 'doc-1',
        'kind': 'receipt',
        'state': 'draft',
        'org_unit_id': _ou,
        'lines': [
          {
            'line_no': 1,
            'catalog_item_id': _item,
            'catalog_uom_id': _uuid,
            'quantity': '2',
          },
        ],
      },
    ]);
    _script(known);
    final router = GoRouter(
      initialLocation: '$kStockDocumentsPath/doc-1',
      routes: stockRoutes(),
    );
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          stockGatewayProvider.overrideWithValue(gw),
          lastChoicesProvider.overrideWithValue(MemoryKv()),
        ],
        child: MaterialApp.router(routerConfig: router),
      ),
    );
    await tester.pumpAndSettle();
    for (final t in tester.widgetList<Text>(find.byType(Text))) {
      expect(_uuidPattern.hasMatch(t.data ?? ''), isFalse, reason: t.data);
    }
  }

  testWidgets('a loaded document shows header and line names', (tester) async {
    await pumpLoaded(tester, {
      _uuid: {'code': 'шт', 'name': 'штука'},
      _item: {'code': 'A1', 'name': 'Flour'},
      _ou: {'code': 'HQ', 'name': 'Head office'},
    });
    expect(find.text('шт — штука'), findsOneWidget);
    expect(find.text('A1  Flour'), findsOneWidget);
    expect(find.textContaining('Head office'), findsOneWidget);
    expect(find.text(tr('stock.doc.unknown.org_unit')), findsNothing);
  });

  testWidgets('a loaded document with unknown header shows plain text', (
    tester,
  ) async {
    await pumpLoaded(tester, {
      _uuid: {'code': 'шт', 'name': 'штука'},
      _item: {'code': 'A1', 'name': 'Flour'},
    });
    expect(find.text('шт — штука'), findsOneWidget);
    expect(find.text(tr('stock.doc.unknown.org_unit')), findsOneWidget);
  });
}
