import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:letflow/features/stock/documents/document_pickers.dart';
import 'package:letflow/features/stock/documents/picker_sheet.dart';
import 'package:letflow/shared/sheet_back_guard.dart';

import '../../../support/fake_write_gateway.dart';
import '../../../support/load_test_catalogue.dart';

Map<String, Object> _rec(String id, Map<String, Object> fv) => {
  'record_id': id,
  'field_values': fv,
};

Future<List<PickerOption>> _load(String entity, List<Object> items) {
  final gateway = FakeWriteGateway()
    ..on('POST', '/api/v1/entities/query', [
      {'items': items},
    ]);
  return PickerLoader(gateway).load(entity);
}

void main() {
  setUpAll(loadTestMessageCatalogue);

  test('location label shows the code first (real loader path)', () async {
    final out = await _load('location_node', [
      _rec('1', {'code': 'RA12', 'name': 'Shelf'}),
    ]);
    expect(out.single.label, 'RA12  Shelf');
  });

  test('org unit label shows the code first', () async {
    final out = await _load('org_unit', [
      _rec('1', {'code': 'D7', 'name': 'Depot'}),
    ]);
    expect(out.single.label, 'D7  Depot');
  });

  test('code equal to name or missing is shown once', () async {
    final out = await _load('location_node', [
      _rec('1', {'code': 'A1', 'name': 'A1'}),
      _rec('2', {'name': 'Only name'}),
    ]);
    expect(out.map((o) => o.label), ['A1', 'Only name']);
  });

  test('names by ids: one query for a short list, chunks of 200', () async {
    // The answer follows the ids the query asks for.
    Object? answer(Object? data) {
      final filters = (data! as Map)['filters'] as List;
      final asked = (filters.first as Map)['value'] as List;
      return {
        'items': [
          for (final id in asked) _rec(id as String, {'code': id}),
        ],
      };
    }

    final gateway = FakeWriteGateway()
      ..on('POST', '/api/v1/entities/query', [answer]);
    final out = await PickerLoader(
      gateway,
    ).loadByIds('catalog_item', ['a', 'b', 'c']);
    expect(out.map((o) => o.id), ['a', 'b', 'c']);
    final sent = gateway.callsTo('POST', '/api/v1/entities/query');
    expect(sent, hasLength(1));
    expect((sent.single.data! as Map)['filters'], [
      {
        'field': 'record_id',
        'op': 'in',
        'value': ['a', 'b', 'c'],
      },
    ]);

    // More ids than one page: the ids are read in chunks of 200.
    final many = List.generate(201, (i) => 'id$i');
    final gateway2 = FakeWriteGateway()
      ..on('POST', '/api/v1/entities/query', [answer]);
    expect(
      await PickerLoader(gateway2).loadByIds('catalog_item', many),
      hasLength(201),
    );
    expect(gateway2.callsTo('POST', '/api/v1/entities/query'), hasLength(2));
  });

  test('search by code finds the code match before a name match', () {
    final all = [
      const PickerOption('1', 'B7  RA12 shelf', {
        'code': 'B7',
        'name': 'RA12 shelf',
      }),
      const PickerOption('2', 'RA12  Rack', {'code': 'RA12', 'name': 'Rack'}),
      const PickerOption('3', 'C1  Cold', {'code': 'C1', 'name': 'Cold'}),
    ];
    expect(filterOptions(all, 'ra12').map((o) => o.id), ['2', '1']);
    expect(filterOptions(all, 'cold').map((o) => o.id), ['3']);
    expect(filterOptions(all, '').length, 3);
  });

  testWidgets('the sheet search (3 options) matches code first, then none', (
    tester,
  ) async {
    final options = [
      const PickerOption('1', 'B7  RA12 shelf', {
        'code': 'B7',
        'name': 'RA12 shelf',
      }),
      const PickerOption('2', 'RA12  Rack', {'code': 'RA12', 'name': 'Rack'}),
      const PickerOption('3', 'C1  Cold', {'code': 'C1', 'name': 'Cold'}),
    ];
    await tester.pumpWidget(
      MaterialApp(
        home: SheetBackScope(
          child: Builder(
            builder: (context) => TextButton(
              key: const Key('open'),
              onPressed: () => showFixedPicker(context, options),
              child: const Text('open'),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.byKey(const Key('open')));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('stock-doc-picker-search')), findsOneWidget);

    await tester.enterText(
      find.byKey(const Key('stock-doc-picker-search')),
      'ra12',
    );
    await tester.pumpAndSettle();
    final tiles = tester.widgetList<ListTile>(find.byType(ListTile)).toList();
    expect(tiles.length, 2);
    expect((tiles.first.title! as Text).data, 'RA12  Rack');

    await tester.enterText(
      find.byKey(const Key('stock-doc-picker-search')),
      'zzz',
    );
    await tester.pumpAndSettle();
    expect(find.byType(ListTile), findsNothing);
    expect(find.byKey(const Key('stock-doc-picker-nomatch')), findsOneWidget);
  });

  test(
    'server search asks by code then name, code first, no duplicates',
    () async {
      final gateway = FakeWriteGateway()
        ..on('POST', '/api/v1/entities/query', [
          {
            'items': [
              _rec('9', {'code': 'RA201', 'name': 'Far shelf'}),
            ],
          },
          {
            'items': [
              _rec('9', {'code': 'RA201', 'name': 'Far shelf'}),
              _rec('8', {'code': 'Z1', 'name': 'ra201 old'}),
            ],
          },
        ]);
      final out = await PickerLoader(
        gateway,
      ).search('location_node', ' ra201 ');
      expect(out.map((o) => o.id), ['9', '8']);
      final sent = gateway
          .callsTo('POST', '/api/v1/entities/query')
          .map((c) => (c.data! as Map)['filters'] as List)
          .toList();
      expect(sent[0].last, {
        'field': 'code',
        'op': 'contains',
        'value': 'ra201',
      });
      expect(sent[1].last, {
        'field': 'name',
        'op': 'contains',
        'value': 'ra201',
      });
    },
  );

  test('employee search asks by personnel code then full name', () async {
    final gateway = FakeWriteGateway()
      ..on('POST', '/api/v1/entities/query', [
        {
          'items': [
            _rec('e1', {'code': 'T-77', 'full_name': 'Ivan Petrov'}),
          ],
        },
        {
          'items': [
            _rec('e1', {'code': 'T-77', 'full_name': 'Ivan Petrov'}),
            _rec('e2', {'code': 'T-90', 'full_name': 'T-77 Sidorov'}),
          ],
        },
      ]);
    final out = await PickerLoader(gateway).search('org_employee', 't-77');
    expect(out.map((o) => o.id), ['e1', 'e2']);
    final sent = gateway
        .callsTo('POST', '/api/v1/entities/query')
        .map((c) => ((c.data! as Map)['filters'] as List).last)
        .toList();
    expect((sent[0] as Map)['field'], 'code');
    expect((sent[1] as Map)['field'], 'full_name');
  });

  testWidgets('server search: progress, a record beyond 200, then error', (
    tester,
  ) async {
    final gate = Completer<List<PickerOption>>();
    var fail = false;
    const far = PickerOption('9', 'RA201  Far', {'code': 'RA201'});
    await tester.pumpWidget(
      MaterialApp(
        home: SheetBackScope(
          child: Builder(
            builder: (context) => TextButton(
              key: const Key('open'),
              onPressed: () => showSearchPicker(
                context,
                loader: () async => [
                  const PickerOption('1', 'A1  Near', {'code': 'A1'}),
                ],
                searcher: (q) => fail ? throw StateError('down') : gate.future,
              ),
              child: const Text('open'),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.byKey(const Key('open')));
    await tester.pumpAndSettle();
    const search = Key('stock-doc-picker-search');
    await tester.enterText(find.byKey(search), 'ra201');
    await tester.pump(const Duration(milliseconds: 400));
    expect(find.byKey(const Key('stock-doc-picker-searching')), findsOneWidget);
    expect(find.byKey(const Key('stock-doc-picker-nomatch')), findsNothing);
    gate.complete([far]);
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('stock-doc-option-9')), findsOneWidget);
    fail = true;
    await tester.enterText(find.byKey(search), 'ra2012');
    await tester.pumpAndSettle(const Duration(milliseconds: 400));
    expect(find.byKey(const Key('stock-doc-picker-error')), findsOneWidget);
    expect(find.byKey(const Key('stock-doc-picker-nomatch')), findsNothing);
    expect(find.byKey(const Key('stock-doc-picker-retry')), findsOneWidget);
  });
}
