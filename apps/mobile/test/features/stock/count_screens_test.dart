// D3a: the count screens against a fake gateway and the fake scan source.
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:letflow/api/api_error.dart';
import 'package:letflow/features/codes/codes.dart';
import 'package:letflow/features/stock/count_detail_screen.dart';
import 'package:letflow/features/stock/count_list_screen.dart';
import 'package:letflow/features/stock/stock_providers.dart';
import 'package:letflow/i18n/ui_locale.dart';
import 'package:letflow/renderers/renderer_state_view.dart';

import '../../support/fake_put_capable_http_gateway.dart';
import '../../support/load_test_catalogue.dart';
import '../codes/fakes.dart';

const _loc = '11111111-1111-4111-8111-111111111111';
const _item = '22222222-2222-4222-8222-222222222222';
const _unit = '33333333-3333-4333-8333-333333333333';
const _unit2 = '44444444-4444-4444-8444-444444444444';

/// The route the masters are read with (the names of the lines, the lists
/// of the surplus pickers).
const _query = '/api/v1/entities/query';

late FakeScanSource source;

Widget _app(FakePutCapableHttpGateway g, Widget home) => ProviderScope(
  overrides: [
    scanSourceProvider.overrideWithValue(() => source),
    stockGatewayProvider.overrideWithValue(g),
  ],
  child: MaterialApp(home: home),
);

Map<String, dynamic> _line() => {
  'line_no': 1,
  'location_id': _loc,
  'catalog_item_id': _item,
  'unit_ref': _unit,
  'book_quantity': '5.000',
  'counted_quantity': '2.500',
};

/// A master the count screens read: its id, its code and its name.
class _Master {
  const _Master(this.id, this.code, this.name);

  final String id;
  final String code;
  final String name;
}

/// The masters of every type the count screens ask for.
const _masters = <String, List<_Master>>{
  'catalog_item': [_Master(_item, 'IT-1', 'Widget')],
  'location_node': [_Master(_loc, 'ST-1', 'Main store')],
  'catalog_uom': [
    _Master(_unit, 'PCS', 'Pieces'),
    _Master(_unit2, 'KG', 'Kilograms'),
  ],
  'catalog_lot': [
    _Master('55555555-5555-4555-8555-555555555555', 'LOT-1', 'Lot one'),
  ],
};

/// The ids one entities query asks for (its `record_id` filter).
List<String> _idsOf(Map<String, dynamic> data) {
  final filters = data['filters'];
  if (filters is! List) return const [];
  final out = <String>[];
  for (final f in filters) {
    if (f is! Map || f['field'] != 'record_id') continue;
    final v = f['value'];
    if (v is String) out.add(v);
    if (v is List) out.addAll(v.whereType<String>());
  }
  return out;
}

/// The answer of one entities query: the masters of the type, the asked
/// ids only (the whole type when the query asks for no id).
Map<String, dynamic> _answer(Map<String, dynamic> data) {
  final type = data['entity_type'] as String;
  final all = _masters[type] ?? const <_Master>[];
  final ids = _idsOf(data);
  final chosen = ids.isEmpty
      ? all
      : all.where((m) => ids.contains(m.id)).toList();
  return {
    'items': [
      for (final m in chosen)
        {
          'record_id': m.id,
          'field_values': {'code': m.code, 'name': m.name},
        },
    ],
  };
}

/// The gateway of the count screen with one counted line: every code but
/// the place resolves to the item of the line, and every scan is refused with
/// [reason]. The place is the code 'L'; every other code is an item code.
FakePutCapableHttpGateway _refusedGateway(String reason) =>
    FakePutCapableHttpGateway((c) {
      if (c.path == _query) return _answer(c.data as Map<String, dynamic>);
      if (c.path.endsWith('/codes/resolve')) {
        final value = (c.data as Map)['value'];
        return value == 'L'
            ? {
                'status': 'assigned',
                'value': 'L',
                'target_type': 'location_node',
                'target_id': _loc,
              }
            : {
                'status': 'assigned',
                'value': value,
                'target_type': 'catalog_item',
                'target_id': _item,
              };
      }
      if (c.path.endsWith('/scan')) {
        throw ValidationError(fieldErrors: const [], reason: reason);
      }
      if (c.path.endsWith('/surplus-lines')) {
        return {..._line(), 'line_no': 2, 'counted_quantity': '4'};
      }
      if (c.path.endsWith('/lines')) {
        return {
          'rows': [_line()],
          'next_cursor': null,
        };
      }
      return {'id': 'c1', 'status': 'counting', 'number': 'N-7'};
    });

void main() {
  setUpAll(loadTestMessageCatalogue);
  setUp(() => source = FakeScanSource());

  testWidgets('list: rows, empty and permission denied', (tester) async {
    var denied = false;
    final g = FakePutCapableHttpGateway((c) {
      if (denied) throw const ForbiddenError();
      return {
        'rows': [
          {'id': 'c1', 'status': 'counting', 'number': 'N-7'},
        ],
        'next_cursor': null,
      };
    });
    await tester.pumpWidget(_app(g, const CountListScreen()));
    await tester.pumpAndSettle();
    expect(find.text('N-7'), findsOneWidget);
    denied = true;
    await tester.tap(find.byKey(const Key('stock-counts-tab-ordered')));
    await tester.pumpAndSettle();
    expect(find.byKey(rendererPermissionDeniedKey), findsOneWidget);
  });

  testWidgets(
    'detail: typed place, scan_no_line, surplus form, camera refused',
    (tester) async {
      var resolves = 0;
      final g = FakePutCapableHttpGateway((c) {
        if (c.path == _query) return _answer(c.data as Map<String, dynamic>);
        if (c.path.endsWith('/codes/resolve')) {
          resolves++;
          return resolves == 1
              ? {
                  'status': 'assigned',
                  'value': 'L',
                  'target_type': 'location_node',
                  'target_id': _loc,
                }
              : {
                  'status': 'assigned',
                  'value': 'I',
                  'target_type': 'catalog_item',
                  'target_id': _item,
                };
        }
        if (c.path.endsWith('/scan')) {
          throw ValidationError(fieldErrors: const [], reason: 'scan_no_line');
        }
        if (c.path.endsWith('/surplus-lines')) {
          return {..._line(), 'line_no': 2, 'counted_quantity': '4'};
        }
        if (c.path.endsWith('/lines')) {
          return {
            'rows': [_line()],
            'next_cursor': null,
          };
        }
        return {'id': 'c1', 'status': 'counting', 'number': 'N-7'};
      });
      await tester.pumpWidget(_app(g, const CountDetailScreen(countId: 'c1')));
      await tester.pumpAndSettle();
      // T-5429: the status is a word, never its code.
      expect(
        tester.widget<Text>(find.byKey(const Key('stock-count-status'))).data,
        'Counting',
      );
      // T-5508: the number of the count is the title of the screen.
      expect(
        tester.widget<Text>(find.byKey(const Key('stock-title'))).data,
        'N-7',
      );
      source.controller.add(const ScanPermissionRefused());
      await tester.pumpAndSettle();
      expect(
        find.byKey(const Key('stock-count-camera-refused')),
        findsOneWidget,
      );

      await tester.enterText(find.byKey(const Key('stock-typed')), 'L');
      await tester.tap(find.byKey(const Key('stock-send')));
      await tester.pumpAndSettle();
      // T-5456: the place by its name and code, never its id.
      expect(
        tester.widget<Text>(find.byKey(const Key('stock-count-place'))).data,
        contains('ST-1  Main store'),
      );
      expect(find.textContaining(_loc), findsNothing);

      await tester.enterText(find.byKey(const Key('stock-typed')), 'I ');
      await tester.tap(find.byKey(const Key('stock-send')));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('stock-refusal')), findsOneWidget);
      // REQ-745 AC4: the surplus form opens by itself, not behind a button.
      expect(find.byKey(const Key('stock-surplus-sheet')), findsOneWidget);
      expect(find.byKey(const Key('stock-surplus-open')), findsNothing);

      // The item and the unit are pre-filled from the resolve answer and the
      // line, and shown by name: the ids are never on the sheet.
      final sheet = find.byKey(const Key('stock-surplus-sheet'));
      expect(
        find.descendant(of: sheet, matching: find.textContaining('IT-1')),
        findsOneWidget,
      );
      expect(
        find.descendant(of: sheet, matching: find.textContaining('PCS')),
        findsOneWidget,
      );
      expect(find.textContaining(_item), findsNothing);
      expect(find.textContaining(_unit), findsNothing);
      TextButton save() => tester.widget<TextButton>(
        find.byKey(const Key('stock-surplus-save')),
      );
      expect(save().onPressed, isNull);
      await tester.enterText(find.byKey(const Key('stock-surplus-qty')), '4');
      await tester.pump();
      expect(save().onPressed, isNotNull);
      await tester.tap(find.byKey(const Key('stock-surplus-save')));
      await tester.pumpAndSettle();
      final body = g.where('POST', '/surplus-lines').single.data as Map;
      expect(body['catalog_item_id'], _item);
      expect(body['unit_ref'], _unit);
      await tester.scrollUntilVisible(
        find.byKey(const Key('stock-line-2')),
        100,
        scrollable: find.byType(Scrollable).first,
      );
      expect(find.byKey(const Key('stock-line-2')), findsOneWidget);
    },
  );

  // REQ-745 AC4: a refusal that leads to a step opens that step by itself.
  // The surplus line form opens after scan_no_line, with the place and the
  // scanned item filled; the line list with the typed quantity opens after
  // scan_ambiguous. Neither of them waits for a button.
  testWidgets('AC4: the surplus form opens by itself after scan_no_line', (
    tester,
  ) async {
    var resolves = 0;
    final g = FakePutCapableHttpGateway((c) {
      if (c.path == _query) return _answer(c.data as Map<String, dynamic>);
      if (c.path.endsWith('/codes/resolve')) {
        resolves++;
        return resolves == 1
            ? {
                'status': 'assigned',
                'value': 'L',
                'target_type': 'location_node',
                'target_id': _loc,
              }
            : {
                'status': 'assigned',
                'value': 'I',
                'target_type': 'catalog_item',
                'target_id': _item,
              };
      }
      if (c.path.endsWith('/scan')) {
        throw ValidationError(fieldErrors: const [], reason: 'scan_no_line');
      }
      if (c.path.endsWith('/surplus-lines')) {
        return {..._line(), 'line_no': 2, 'counted_quantity': '4'};
      }
      if (c.path.endsWith('/lines')) {
        return {
          'rows': [_line()],
          'next_cursor': null,
        };
      }
      return {'id': 'c1', 'status': 'counting', 'number': 'N-7'};
    });
    await tester.pumpWidget(_app(g, const CountDetailScreen(countId: 'c1')));
    await tester.pumpAndSettle();
    // The place first, then a code of an item that is on no line.
    await tester.enterText(find.byKey(const Key('stock-typed')), 'L');
    await tester.tap(find.byKey(const Key('stock-send')));
    await tester.pumpAndSettle();
    await tester.enterText(find.byKey(const Key('stock-typed')), 'I');
    await tester.tap(find.byKey(const Key('stock-send')));
    await tester.pumpAndSettle();
    // The form is open: nothing was tapped to open it.
    final sheet = find.byKey(const Key('stock-surplus-sheet'));
    expect(sheet, findsOneWidget);
    expect(find.byKey(const Key('stock-surplus-open')), findsNothing);
    // The scanned item and its unit are filled, and shown by name.
    expect(
      find.descendant(of: sheet, matching: find.textContaining('IT-1')),
      findsOneWidget,
    );
    expect(
      find.descendant(of: sheet, matching: find.textContaining('PCS')),
      findsOneWidget,
    );
    // The saved line carries the place of the count and the scanned item.
    await tester.enterText(find.byKey(const Key('stock-surplus-qty')), '4');
    await tester.pump();
    await tester.tap(find.byKey(const Key('stock-surplus-save')));
    await tester.pumpAndSettle();
    final body = g.where('POST', '/surplus-lines').single.data as Map;
    expect(body['location_id'], _loc);
    expect(body['catalog_item_id'], _item);
    expect(body['unit_ref'], _unit);
    expect(body['counted_quantity'], '4');
  });

  testWidgets('AC4b: the line list opens by itself after scan_ambiguous', (
    tester,
  ) async {
    final g = FakePutCapableHttpGateway((c) {
      if (c.path == _query) return _answer(c.data as Map<String, dynamic>);
      if (c.path.endsWith('/codes/resolve')) {
        return {
          'status': 'assigned',
          'value': 'L',
          'target_type': 'location_node',
          'target_id': _loc,
        };
      }
      if (c.path.endsWith('/scan')) {
        throw ValidationError(fieldErrors: const [], reason: 'scan_ambiguous');
      }
      if (c.path.endsWith('/lines')) {
        return {
          'rows': [_line()],
          'next_cursor': null,
        };
      }
      if (c.path.endsWith('/entries')) {
        return {
          'rows': [
            {
              'entry_no': 1,
              'line_no': 1,
              'method': 'scan',
              'quantity_before': '5.000',
              'quantity_after': '2.500',
            },
          ],
          'next_cursor': null,
        };
      }
      return {'id': 'c1', 'status': 'counting', 'number': 'N-7'};
    });
    await tester.pumpWidget(_app(g, const CountDetailScreen(countId: 'c1')));
    await tester.pumpAndSettle();
    // The place first.
    await tester.enterText(find.byKey(const Key('stock-typed')), 'L');
    await tester.tap(find.byKey(const Key('stock-send')));
    await tester.pumpAndSettle();
    // The entry log is open when the scan is refused.
    await tester.tap(find.byKey(const Key('stock-tab-entries')));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('stock-entry-1')), findsOneWidget);
    // A code that fits more than one line.
    await tester.enterText(find.byKey(const Key('stock-typed')), 'I');
    await tester.tap(find.byKey(const Key('stock-send')));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('stock-refusal')), findsOneWidget);
    // The line list is open: the quantity of a line is typed there, and no
    // button was tapped to open it.
    expect(
      tester
          .widget<ChoiceChip>(find.byKey(const Key('stock-tab-lines')))
          .selected,
      isTrue,
    );
    expect(find.byKey(const Key('stock-entry-1')), findsNothing);
    expect(find.byKey(const Key('stock-type-quantity')), findsNothing);
  });

  // REQ-745 AC4: the sentence that explains the refusal is on the screen
  // behind the form, so the form carries it: it is the first line under the
  // title, and it is the sentence of scan_no_line itself (no new text).
  testWidgets('AC4c: the refusal sentence is the first line of the form', (
    tester,
  ) async {
    final g = _refusedGateway('scan_no_line');
    await tester.pumpWidget(_app(g, const CountDetailScreen(countId: 'c1')));
    await tester.pumpAndSettle();
    // The place first, then a code of an item that is on no line.
    await tester.enterText(find.byKey(const Key('stock-typed')), 'L');
    await tester.tap(find.byKey(const Key('stock-send')));
    await tester.pumpAndSettle();
    await tester.enterText(find.byKey(const Key('stock-typed')), 'I');
    await tester.tap(find.byKey(const Key('stock-send')));
    await tester.pumpAndSettle();
    final sheet = find.byKey(const Key('stock-surplus-sheet'));
    expect(sheet, findsOneWidget);
    final title = find.descendant(
      of: sheet,
      matching: find.text('Add a surplus line'),
    );
    expect(title, findsOneWidget);
    final refusal = find.descendant(
      of: sheet,
      matching: find.byKey(const Key('stock-surplus-refusal')),
    );
    expect(refusal, findsOneWidget);
    // The sentence of the refusal itself, not a new text.
    expect(
      tester.widget<Text>(refusal).data,
      'No line for this code in this place; add a surplus line',
    );
    // It stands under the title and above the first row of the form.
    expect(
      tester.getTopLeft(refusal).dy,
      greaterThan(tester.getTopLeft(title).dy),
    );
    expect(
      tester.getTopLeft(refusal).dy,
      lessThan(
        tester.getTopLeft(find.byKey(const Key('stock-surplus-item'))).dy,
      ),
    );
  });

  // REQ-745 AC4: the way back to the form is another scan. After 'Cancel' the
  // next unlisted scan opens the form again, and so does the same item.
  testWidgets('AC4d: after Cancel the next unlisted scan opens the form', (
    tester,
  ) async {
    final g = _refusedGateway('scan_no_line');
    await tester.pumpWidget(_app(g, const CountDetailScreen(countId: 'c1')));
    await tester.pumpAndSettle();
    await tester.enterText(find.byKey(const Key('stock-typed')), 'L');
    await tester.tap(find.byKey(const Key('stock-send')));
    await tester.pumpAndSettle();
    await tester.enterText(find.byKey(const Key('stock-typed')), 'I');
    await tester.tap(find.byKey(const Key('stock-send')));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('stock-surplus-sheet')), findsOneWidget);
    // Cancel closes the form.
    await tester.tap(find.byKey(const Key('stock-surplus-cancel')));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('stock-surplus-sheet')), findsNothing);
    // The same item again: the form opens again, with the item filled.
    await tester.enterText(find.byKey(const Key('stock-typed')), 'I');
    await tester.tap(find.byKey(const Key('stock-send')));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('stock-surplus-sheet')), findsOneWidget);
    expect(
      find.descendant(
        of: find.byKey(const Key('stock-surplus-sheet')),
        matching: find.textContaining('IT-1'),
      ),
      findsOneWidget,
    );
    // Cancel, then another unlisted code: the form opens again too.
    await tester.tap(find.byKey(const Key('stock-surplus-cancel')));
    await tester.pumpAndSettle();
    await tester.enterText(find.byKey(const Key('stock-typed')), 'J');
    await tester.tap(find.byKey(const Key('stock-send')));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('stock-surplus-sheet')), findsOneWidget);
  });

  // REQ-745 AC4: a scan that comes while the form is open puts no code into
  // the quantity and opens no second form.
  testWidgets('AC4e: a scan while the form is open opens no second form', (
    tester,
  ) async {
    final g = _refusedGateway('scan_no_line');
    await tester.pumpWidget(_app(g, const CountDetailScreen(countId: 'c1')));
    await tester.pumpAndSettle();
    await tester.enterText(find.byKey(const Key('stock-typed')), 'L');
    await tester.tap(find.byKey(const Key('stock-send')));
    await tester.pumpAndSettle();
    await tester.enterText(find.byKey(const Key('stock-typed')), 'I');
    await tester.tap(find.byKey(const Key('stock-send')));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('stock-surplus-sheet')), findsOneWidget);
    // A scan comes while the form is open. The barrier of the form covers the
    // screen, so the callback of the send button is called directly: the
    // scan reaches the controller the way a scan of the camera reaches it.
    final typed = tester.widget<TextField>(
      find.byKey(const Key('stock-typed')),
    );
    typed.controller!.text = 'K';
    final send = tester.widget<ButtonStyleButton>(
      find.byKey(const Key('stock-send')),
    );
    send.onPressed!();
    await tester.pumpAndSettle();
    // One form, not two.
    expect(find.byKey(const Key('stock-surplus-sheet')), findsOneWidget);
    // The code of the scan is in no quantity: the quantity of the form is
    // what the user typed, and the user typed nothing.
    final qty = tester.widget<TextField>(
      find.byKey(const Key('stock-surplus-qty')),
    );
    expect(qty.controller!.text, isNot(contains('K')));
    expect(qty.controller!.text, isEmpty);
  });

  // REQ-745 AC5: the names of the masters a page of lines points at, one
  // entities query per type of the page.
  testWidgets(
    'AC5: one entities query per type of the page; the lines show names',
    (tester) async {
      final g = FakePutCapableHttpGateway((c) {
        if (c.path == _query) return _answer(c.data as Map<String, dynamic>);
        if (c.path.endsWith('/lines')) {
          return {
            'rows': [_line()],
            'next_cursor': null,
          };
        }
        return {'id': 'c1', 'status': 'counting', 'number': 'N-7'};
      });
      await tester.pumpWidget(_app(g, const CountDetailScreen(countId: 'c1')));
      await tester.pumpAndSettle();
      // One query per type of the page: the item, the place and the unit.
      final queries = g.where('POST', _query).toList();
      expect(queries, hasLength(3));
      expect(queries.map((q) => (q.data as Map)['entity_type']).toSet(), {
        'catalog_item',
        'location_node',
        'catalog_uom',
      });
      for (final q in queries) {
        final filters = (q.data as Map)['filters'] as List;
        expect(filters, hasLength(1));
        expect(filters.first['field'], 'record_id');
        expect(filters.first['op'], 'in');
        expect(filters.first['value'], isNotEmpty);
      }
      // The line shows the names, never the ids. The lines are below the
      // voice panel: scroll to them.
      await tester.scrollUntilVisible(
        find.byKey(const Key('stock-line-1')),
        200,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.pumpAndSettle();
      expect(find.textContaining('IT-1'), findsOneWidget);
      expect(find.textContaining('ST-1'), findsOneWidget);
      expect(find.textContaining('PCS'), findsOneWidget);
      expect(find.textContaining(_item), findsNothing);
      expect(find.textContaining(_loc), findsNothing);
      expect(find.textContaining(_unit), findsNothing);
    },
  );

  testWidgets('AC5b: a failed name read shows the unknown text, not the id', (
    tester,
  ) async {
    final g = FakePutCapableHttpGateway((c) {
      if (c.path == _query) throw const ForbiddenError();
      if (c.path.endsWith('/lines')) {
        return {
          'rows': [_line()],
          'next_cursor': null,
        };
      }
      return {'id': 'c1', 'status': 'counting', 'number': 'N-7'};
    });
    await tester.pumpWidget(_app(g, const CountDetailScreen(countId: 'c1')));
    await tester.pumpAndSettle();
    await tester.scrollUntilVisible(
      find.byKey(const Key('stock-line-1')),
      200,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.pumpAndSettle();
    expect(find.textContaining('Unknown item'), findsOneWidget);
    expect(find.textContaining('Unknown place'), findsOneWidget);
    expect(find.textContaining('Unknown unit'), findsOneWidget);
    expect(find.textContaining(_item), findsNothing);
    expect(find.textContaining(_loc), findsNothing);
    expect(find.textContaining(_unit), findsNothing);
  });

  // REQ-745 AC6: the unit of the surplus line is picked from the active
  // catalog_uom list, and the saved line carries the chosen unit.
  testWidgets(
    'AC6: the unit comes from the active catalog_uom list; the line carries it',
    (tester) async {
      var resolves = 0;
      final g = FakePutCapableHttpGateway((c) {
        if (c.path == _query) return _answer(c.data as Map<String, dynamic>);
        if (c.path.endsWith('/codes/resolve')) {
          resolves++;
          return resolves == 1
              ? {
                  'status': 'assigned',
                  'value': 'L',
                  'target_type': 'location_node',
                  'target_id': _loc,
                }
              : {
                  'status': 'assigned',
                  'value': 'I',
                  'target_type': 'catalog_item',
                  'target_id': _item,
                };
        }
        if (c.path.endsWith('/scan')) {
          throw ValidationError(fieldErrors: const [], reason: 'scan_no_line');
        }
        if (c.path.endsWith('/surplus-lines')) {
          return {..._line(), 'line_no': 2, 'counted_quantity': '4'};
        }
        if (c.path.endsWith('/lines')) {
          return {
            'rows': [_line()],
            'next_cursor': null,
          };
        }
        return {'id': 'c1', 'status': 'counting', 'number': 'N-7'};
      });
      await tester.pumpWidget(_app(g, const CountDetailScreen(countId: 'c1')));
      await tester.pumpAndSettle();
      await tester.enterText(find.byKey(const Key('stock-typed')), 'L');
      await tester.tap(find.byKey(const Key('stock-send')));
      await tester.pumpAndSettle();
      await tester.enterText(find.byKey(const Key('stock-typed')), 'I ');
      await tester.tap(find.byKey(const Key('stock-send')));
      await tester.pumpAndSettle();
      // REQ-745 AC4: the surplus form opens by itself.
      expect(find.byKey(const Key('stock-surplus-sheet')), findsOneWidget);
      // The unit is chosen from the active list of the units.
      await tester.tap(find.byKey(const Key('stock-surplus-unit-choose')));
      await tester.pumpAndSettle();
      final list = g
          .where('POST', _query)
          .map((c) => c.data as Map<String, dynamic>)
          .lastWhere(
            (d) => d['entity_type'] == 'catalog_uom' && _idsOf(d).isEmpty,
          );
      expect(list['filters'], [
        {'field': 'active', 'op': 'eq', 'value': true},
        {'field': 'deleted', 'op': 'eq', 'value': false},
      ]);
      expect(list['page_size'], 200);
      await tester.tap(find.byKey(Key('stock-doc-option-$_unit2')));
      await tester.pumpAndSettle();
      final sheet = find.byKey(const Key('stock-surplus-sheet'));
      expect(
        find.descendant(of: sheet, matching: find.textContaining('KG')),
        findsOneWidget,
      );
      expect(find.textContaining(_unit), findsNothing);
      await tester.enterText(find.byKey(const Key('stock-surplus-qty')), '4');
      await tester.pump();
      await tester.tap(find.byKey(const Key('stock-surplus-save')));
      await tester.pumpAndSettle();
      final body = g.where('POST', '/surplus-lines').single.data as Map;
      expect(body['location_id'], _loc);
      expect(body['catalog_item_id'], _item);
      expect(body['unit_ref'], _unit2);
      expect(body['counted_quantity'], '4');
    },
  );

  // REQ-745 AC5: a quantity typed with a decimal comma is accepted by the
  // dialog and sent as the server's decimal text.
  testWidgets('AC5c: a quantity typed with a comma is sent as a dot', (
    tester,
  ) async {
    final g = FakePutCapableHttpGateway((c) {
      if (c.path == _query) return _answer(c.data as Map<String, dynamic>);
      if (c.path.endsWith('/lines')) {
        return {
          'rows': [_line()],
          'next_cursor': null,
        };
      }
      if (c.path.endsWith('/count')) {
        return {..._line(), 'counted_quantity': '12.5'};
      }
      return {'id': 'c1', 'status': 'counting', 'number': 'N-7'};
    });
    await tester.pumpWidget(_app(g, const CountDetailScreen(countId: 'c1')));
    await tester.pumpAndSettle();
    await tester.scrollUntilVisible(
      find.byKey(const Key('stock-line-1')),
      200,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('stock-line-1')));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('stock-qty-field')), findsOneWidget);
    await tester.enterText(find.byKey(const Key('stock-qty-field')), '12,5');
    await tester.pump();
    // The Save button is enabled: a comma is a decimal separator.
    final save = tester.widget<TextButton>(
      find.byKey(const Key('stock-qty-save')),
    );
    expect(save.onPressed, isNotNull);
    await tester.tap(find.byKey(const Key('stock-qty-save')));
    await tester.pumpAndSettle();
    final body = g.where('PUT', '/count').single.data as Map;
    expect(body['counted_quantity'], '12.5');
  });

  // T-5501: the dialog opens with the counted quantity as people write it
  // (2,5 in ru and kk, 2.5 in en, no trailing zeros), and saving it unchanged
  // sends the server's decimal text.
  FakePutCapableHttpGateway countedGateway() => FakePutCapableHttpGateway((c) {
    if (c.path == _query) return _answer(c.data as Map<String, dynamic>);
    if (c.path.endsWith('/lines')) {
      return {
        'rows': [_line()],
        'next_cursor': null,
      };
    }
    if (c.path.endsWith('/count')) {
      return {..._line(), 'counted_quantity': '2.5'};
    }
    return {'id': 'c1', 'status': 'counting', 'number': 'N-7'};
  });

  /// Opens the dialog of the first line: the gateway it used and the text of
  /// its field.
  Future<(FakePutCapableHttpGateway, String)> openQuantityDialog(
    WidgetTester tester,
  ) async {
    final g = countedGateway();
    await tester.pumpWidget(_app(g, const CountDetailScreen(countId: 'c1')));
    await tester.pumpAndSettle();
    await tester.scrollUntilVisible(
      find.byKey(const Key('stock-line-1')),
      200,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('stock-line-1')));
    await tester.pumpAndSettle();
    final field = tester.widget<TextField>(
      find.byKey(const Key('stock-qty-field')),
    );
    return (g, field.controller!.text);
  }

  testWidgets('AC5d: the dialog opens with 2,5 in ru; saving it sends 2.5', (
    tester,
  ) async {
    setUserUiLocale('ru');
    addTearDown(() => setUserUiLocale(null));
    final (g, text) = await openQuantityDialog(tester);
    // The server sent "2.500": the field reads it as people write it.
    expect(text, '2,5');
    // Saving it unchanged sends the server's decimal text.
    final save = tester.widget<TextButton>(
      find.byKey(const Key('stock-qty-save')),
    );
    expect(save.onPressed, isNotNull);
    await tester.tap(find.byKey(const Key('stock-qty-save')));
    await tester.pumpAndSettle();
    final body = g.where('PUT', '/count').single.data as Map;
    expect(body['counted_quantity'], '2.5');
  });

  for (final shown in {'en': '2.5', 'kk': '2,5'}.entries) {
    testWidgets('AC5e: the dialog opens with ${shown.value} in ${shown.key}', (
      tester,
    ) async {
      setUserUiLocale(shown.key);
      addTearDown(() => setUserUiLocale(null));
      final (_, text) = await openQuantityDialog(tester);
      expect(text, shown.value);
      expect(tester.takeException(), isNull);
    });
  }

  // PWA M4 S5: on web the count screen starts the camera only after a tap;
  // a refusal and an unavailable camera have their own texts.
  FakePutCapableHttpGateway countGateway() => FakePutCapableHttpGateway((c) {
    if (c.path.endsWith('/lines')) {
      return {
        'rows': [_line()],
        'next_cursor': null,
      };
    }
    return {'id': 'c1', 'status': 'counting', 'number': 'N-7'};
  });

  testWidgets('S5a: web waits for the tap, then starts the camera once', (
    tester,
  ) async {
    source.needsUserTap = true;
    await tester.pumpWidget(
      _app(countGateway(), const CountDetailScreen(countId: 'c1')),
    );
    await tester.pumpAndSettle();
    expect(source.starts, 0);
    expect(find.byKey(const Key('stock-count-camera-intro')), findsOneWidget);
    expect(find.byKey(const Key('fake-preview')), findsNothing);
    expect(find.byKey(const Key('stock-scan-again')), findsNothing);
    expect(find.byKey(const Key('stock-typed')), findsOneWidget);
    await tester.tap(find.byKey(const Key('stock-count-camera-start')));
    await tester.pumpAndSettle();
    expect(source.starts, 1);
    expect(find.byKey(const Key('fake-preview')), findsOneWidget);
    expect(find.byKey(const Key('stock-count-camera-intro')), findsNothing);
  });

  testWidgets('S5b: refused and unavailable texts, typed field stays', (
    tester,
  ) async {
    source.needsUserTap = true;
    await tester.pumpWidget(
      _app(countGateway(), const CountDetailScreen(countId: 'c1')),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('stock-count-camera-start')));
    await tester.pumpAndSettle();
    source.unavailable();
    await tester.pumpAndSettle();
    expect(
      find.byKey(const Key('stock-count-camera-unavailable')),
      findsOneWidget,
    );
    expect(find.byKey(const Key('stock-count-camera-refused')), findsNothing);
    expect(find.byKey(const Key('fake-preview')), findsNothing);
    expect(find.byKey(const Key('stock-typed')), findsOneWidget);
    source.refuse();
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('stock-count-camera-refused')), findsOneWidget);
    expect(find.byKey(const Key('stock-typed')), findsOneWidget);
  });

  testWidgets('S5c: native starts the camera at once (no tap)', (tester) async {
    await tester.pumpWidget(
      _app(countGateway(), const CountDetailScreen(countId: 'c1')),
    );
    await tester.pumpAndSettle();
    expect(source.starts, 1);
    expect(find.byKey(const Key('stock-count-camera-intro')), findsNothing);
    expect(find.byKey(const Key('fake-preview')), findsOneWidget);
  });
}
