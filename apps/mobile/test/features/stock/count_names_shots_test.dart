// T-5335 (REQ-745): the pictures of the count screen with the names of the
// masters on its lines, of the typed quantity of a line, of the surplus sheet
// with its pickers and of the unit picker with the active catalog_uom list,
// at 390 and 1440 px, en/ru/kk, light/dark.
// T-5501 (REQ-745): the typed quantity is a changed surface, so it carries
// the whole matrix of the design system; every picture of this file is named
// by the shared convention of the app (shotFileName).
// Writes the PNGs to $TEAM_TASKDIR/shots: the evidence of the state table.
import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:letflow/design_system/design_system.dart';
import 'package:letflow/api/api_error.dart';
import 'package:letflow/features/codes/codes.dart';
import 'package:letflow/features/stock/count_detail_screen.dart';
import 'package:letflow/features/stock/stock_providers.dart';
import 'package:letflow/features/stock/voice/voice_source.dart';
import 'package:letflow/i18n/ui_locale.dart';

import '../../support/fake_put_capable_http_gateway.dart';
import '../../support/load_test_catalogue.dart';
import '../../support/theme_shots.dart';
import '../codes/fakes.dart';
import 'fakes_voice.dart';

final _key = GlobalKey();

const _loc = '11111111-1111-4111-8111-111111111111';
const _item = '22222222-2222-4222-8222-222222222222';
const _unit = '33333333-3333-4333-8333-333333333333';
const _unit2 = '44444444-4444-4444-8444-444444444444';

/// The route the masters are read with.
const _query = '/api/v1/entities/query';

late FakeScanSource source;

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

/// The answer of one entities query: the masters of the type, the asked ids
/// only (the whole type when the query asks for no id).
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

Widget _app(FakePutCapableHttpGateway g, Widget home, bool dark) =>
    RepaintBoundary(
      key: _key,
      child: ProviderScope(
        overrides: [
          scanSourceProvider.overrideWithValue(() => source),
          stockGatewayProvider.overrideWithValue(g),
          // The count screen shows the voice panel: without a fake recorder
          // the native plugin is called and the test dies of it.
          voiceSourceProvider.overrideWithValue(FakeVoiceSource()),
        ],
        child: MaterialApp(
          debugShowCheckedModeBanner: false,
          theme: letflowTheme(dark ? Brightness.dark : Brightness.light),
          home: home,
        ),
      ),
    );

/// The picture of the screen as it is now.
Future<void> _shot(WidgetTester t, String name) async {
  await t.pump(const Duration(milliseconds: 400));
  expect(t.takeException(), isNull);
  await t.runAsync(() async {
    final b = _key.currentContext!.findRenderObject()! as RenderRepaintBoundary;
    final img = await b.toImage(pixelRatio: 1);
    final data = await img.toByteData(format: ui.ImageByteFormat.png);
    File(
      '${shotDirectory().path}/$name',
    ).writeAsBytesSync(data!.buffer.asUint8List());
  });
}

/// The gateway of the count screen with its one counted line.
FakePutCapableHttpGateway _countedGateway() => FakePutCapableHttpGateway((c) {
  if (c.path == _query) return _answer(c.data as Map<String, dynamic>);
  if (c.path.endsWith('/lines')) {
    return {
      'rows': [_line()],
      'next_cursor': null,
    };
  }
  return {'id': 'c1', 'status': 'counting', 'number': 'N-7'};
});

/// The count screen with its one counted line, ready for a picture.
Future<void> _countScreen(
  WidgetTester t,
  FakePutCapableHttpGateway g,
  bool dark,
) async {
  await t.pumpWidget(_app(g, const CountDetailScreen(countId: 'c1'), dark));
  await t.pumpAndSettle();
  // The lines are below the voice panel: scroll to them.
  await t.scrollUntilVisible(
    find.byKey(const Key('stock-line-1')),
    200,
    scrollable: find.byType(Scrollable).first,
  );
  await t.pumpAndSettle();
}

void main() {
  setUpAll(() async {
    await loadTestMessageCatalogue();
    await loadLetflowFonts();
    shotDirectory();
  });

  for (final lang in ['en', 'ru', 'kk']) {
    for (final dark in [false, true]) {
      final theme = dark ? 'dark' : 'light';

      testWidgets('count screen with the names $lang $theme', (t) async {
        setUserUiLocale(lang);
        addTearDown(() => setUserUiLocale(null));
        t.view.physicalSize = const Size(390, 1500);
        t.view.devicePixelRatio = 1;
        addTearDown(t.view.reset);
        source = FakeScanSource();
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
        await t.pumpWidget(
          _app(g, const CountDetailScreen(countId: 'c1'), dark),
        );
        await t.pumpAndSettle();
        // The lines are below the voice panel: scroll to them, so the
        // picture shows the names of the masters and not the ids.
        await t.scrollUntilVisible(
          find.byKey(const Key('stock-line-1')),
          200,
          scrollable: find.byType(Scrollable).first,
        );
        await t.pumpAndSettle();

        // The count screen at both widths of the matrix of a changed screen
        // (390 and 1440), named by the shared convention of the app.
        for (final width in const [390, 1440]) {
          t.view.physicalSize = Size(width.toDouble(), 1500);
          await t.pumpAndSettle();
          await _shot(
            t,
            shotFileName('count-detail-screen', lang, theme, width),
          );
        }
      });

      // The typed quantity of a line with a decimal comma: the field takes
      // it (no error text) and the Save button is on. It is a changed
      // surface, so it is shot in the whole matrix: the phone width and the
      // wide frame of the same layout.
      //
      // The names of these two states carry no "dialog" word: the trunk's
      // own picture file (T-5508, phone_stock_shots_test.dart) writes
      // `count-qty-dialog-*` for the same dialog, and two files writing one
      // name means the last of them wins. These two names are this file's
      // own.
      for (final width in [390, 1440]) {
        testWidgets(
          'quantity dialog with a decimal comma $lang $theme $width',
          (t) async {
            setUserUiLocale(lang);
            addTearDown(() => setUserUiLocale(null));
            t.view.physicalSize = Size(width.toDouble(), 900);
            t.view.devicePixelRatio = 1;
            addTearDown(t.view.reset);
            source = FakeScanSource();
            await _countScreen(t, _countedGateway(), dark);
            await t.tap(find.byKey(const Key('stock-line-1')));
            await t.pumpAndSettle();
            await t.enterText(find.byKey(const Key('stock-qty-field')), '12,5');
            await t.pumpAndSettle();
            await _shot(
              t,
              shotFileName('count-qty-comma', lang, theme, width),
            );
          },
        );
      }

      // The same dialog opened on a counted line: the field holds the
      // counted quantity as people write it ("2,5" in ru and kk, "2.5" in en,
      // no trailing zeros). It is a state of its own, so it is shot in the
      // whole matrix too.
      for (final width in [390, 1440]) {
        testWidgets(
          'quantity dialog with the counted value $lang $theme $width',
          (t) async {
            setUserUiLocale(lang);
            addTearDown(() => setUserUiLocale(null));
            t.view.physicalSize = Size(width.toDouble(), 900);
            t.view.devicePixelRatio = 1;
            addTearDown(t.view.reset);
            source = FakeScanSource();
            await _countScreen(t, _countedGateway(), dark);
            await t.tap(find.byKey(const Key('stock-line-1')));
            await t.pumpAndSettle();
            await _shot(
              t,
              shotFileName('count-qty-counted', lang, theme, width),
            );
          },
        );
      }

      // REQ-745 AC4: a refusal that leads to a step opens that step by
      // itself. The `scan_ambiguous` refusal opens the line list, where the
      // quantity of a line is typed: the picture shows the message of the
      // refusal and the lines.
      testWidgets('count screen with the ambiguous refusal $lang $theme', (
        t,
      ) async {
        setUserUiLocale(lang);
        addTearDown(() => setUserUiLocale(null));
        t.view.physicalSize = const Size(390, 1500);
        t.view.devicePixelRatio = 1;
        addTearDown(t.view.reset);
        source = FakeScanSource();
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
            throw ValidationError(
              fieldErrors: const [],
              reason: 'scan_ambiguous',
            );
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
        await t.pumpWidget(
          _app(g, const CountDetailScreen(countId: 'c1'), dark),
        );
        await t.pumpAndSettle();
        // The place first, then a code that fits more than one line.
        await t.enterText(find.byKey(const Key('stock-typed')), 'L');
        await t.tap(find.byKey(const Key('stock-send')));
        await t.pumpAndSettle();
        // The entry log is open when the scan is refused.
        await t.tap(find.byKey(const Key('stock-tab-entries')));
        await t.pumpAndSettle();
        await t.enterText(find.byKey(const Key('stock-typed')), 'I');
        await t.tap(find.byKey(const Key('stock-send')));
        await t.pumpAndSettle();
        // The line list is open: the quantity of a line is typed there.
        await t.scrollUntilVisible(
          find.byKey(const Key('stock-line-1')),
          200,
          scrollable: find.byType(Scrollable).first,
        );
        await t.pumpAndSettle();
        // The three widths of the matrix of a changed screen: the phone, the
        // wide frame of the same layout and the wide frame of the list.
        for (final width in const [390, 1440, 2133]) {
          t.view.physicalSize = Size(width.toDouble(), 1500);
          await t.pumpAndSettle();
          await _shot(
            t,
            shotFileName('count-ambiguous-line-list', lang, theme, width),
          );
        }
      });

      testWidgets('surplus sheet with the pickers $lang $theme', (t) async {
        setUserUiLocale(lang);
        addTearDown(() => setUserUiLocale(null));
        t.view.physicalSize = const Size(390, 900);
        t.view.devicePixelRatio = 1;
        addTearDown(t.view.reset);
        source = FakeScanSource();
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
            throw ValidationError(
              fieldErrors: const [],
              reason: 'scan_no_line',
            );
          }
          if (c.path.endsWith('/lines')) {
            return {
              'rows': [_line()],
              'next_cursor': null,
            };
          }
          return {'id': 'c1', 'status': 'counting', 'number': 'N-7'};
        });
        await t.pumpWidget(
          _app(g, const CountDetailScreen(countId: 'c1'), dark),
        );
        await t.pumpAndSettle();
        // The place first, then a code of an item that is not on a line:
        // the sheet opens for the surplus.
        await t.enterText(find.byKey(const Key('stock-typed')), 'L');
        await t.tap(find.byKey(const Key('stock-send')));
        await t.pumpAndSettle();
        await t.enterText(find.byKey(const Key('stock-typed')), 'I');
        await t.tap(find.byKey(const Key('stock-send')));
        await t.pumpAndSettle();
        // REQ-745 AC4: the surplus form opens by itself, not behind a button.
        expect(find.byKey(const Key('stock-surplus-sheet')), findsOneWidget);
        // Both widths of the matrix of a changed screen, named by the shared
        // convention of the app.
        for (final width in const [390, 1440]) {
          t.view.physicalSize = Size(width.toDouble(), 900);
          await t.pumpAndSettle();
          await _shot(
            t,
            shotFileName('surplus-line-sheet-dialog', lang, theme, width),
          );
        }
        // The unit picker: the active catalog_uom list.
        t.view.physicalSize = const Size(390, 900);
        await t.pumpAndSettle();
        await t.tap(find.byKey(const Key('stock-surplus-unit-choose')));
        await t.pumpAndSettle();
        for (final width in const [390, 1440]) {
          t.view.physicalSize = Size(width.toDouble(), 900);
          await t.pumpAndSettle();
          await _shot(
            t,
            shotFileName('surplus-unit-picker-dialog', lang, theme, width),
          );
        }
      });
    }
  }
}
