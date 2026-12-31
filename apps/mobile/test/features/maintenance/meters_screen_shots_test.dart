// T-4959 (REQ-923 part 2, BP-MAINTENANCE-28): 390 px renders of the meter
// screen of the phone and of the reading sheet. The renders are driven
// through the real screen of the slice -- MetersScreen over the fake
// gateway, the controller, the models and the refusal map -- so the picture
// shows the shipped code, not a mock of it.
//
// Writes PNGs to $TEAM_TASKDIR/shots (the system temp folder when unset).
import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:letflow/api/api_error.dart';
import 'package:letflow/design_system/design_system.dart';
import 'package:letflow/api/api_client.dart';
import 'package:letflow/features/maintenance/meters_screen.dart';
import 'package:letflow/features/maintenance/work_orders_screen.dart';
import 'package:letflow/i18n/i18n.dart';

import '../../support/fake_post_capable_http_gateway.dart';
import '../../support/fake_write_gateway.dart';
import '../../support/load_test_catalogue.dart';
import '../../support/theme_shots.dart' show loadLetflowFonts, shotFileName;

const _cardPath = '/api/v1/modules/maintenance/cards/card-1/meters';
const _readingsPath = '/api/v1/modules/maintenance/meters/meter-1/readings';

final _key = GlobalKey();

Map<String, dynamic> _meter({String code = 'hours', String unit = 'h'}) => {
  'id': 'meter-1',
  'asset_card_id': 'card-1',
  'code': code,
  'name': 'Motor hours',
  'unit': unit,
  'active': true,
  'created_at': '2026-01-01T00:00:00Z',
  'last': {
    'value': '100',
    'read_at': '2026-01-01T00:00:00Z',
    'read_by': 'user-1',
    'read_by_name': 'A. Technician',
    'correction': false,
  },
};

FakeWriteGateway _gateway() => FakeWriteGateway()
  ..on('GET', _cardPath, [
    {
      'card': {'id': 'card-1', 'inventory_number': 'INV-1', 'name': 'Pump 1'},
      'meters': [_meter()],
    },
  ])
  // The server refuses a value below the last reading.
  ..on('POST', _readingsPath, [
    const ValidationError(fieldErrors: [], reason: 'value_below_last'),
  ])
  // The work orders of the module (the screen whose gateway the slice
  // widened to a post-capable one).
  ..on('GET', '/api/v1/tasks/inbox', [
    {
      'items': [
        {
          'id': 't1',
          'instance_id': 'i-t1',
          'node_id': 'maintenance_work',
          'node_name': 'maintenance_work',
          'status': 'PENDING',
          'created_at': '2026-01-01T00:00:00Z',
        },
      ],
      'next_cursor': null,
    },
  ])
  ..on('GET', '/api/v1/instances/i-t1', [
    {
      'variables': {
        'maintenance_order_number': 'MO-1',
        'asset_inventory_number': 'INV-1',
        'asset_name': 'Pump 1',
        'urgency': 'normal',
        'description': 'The pump does not start',
      },
    },
  ]);

/// The card without a meter: the empty state of the list.
FakeWriteGateway _emptyGateway() => FakeWriteGateway()
  ..on('GET', _cardPath, [
    {
      'card': {'id': 'card-1', 'inventory_number': 'INV-1', 'name': 'Pump 1'},
      'meters': <Object>[],
    },
  ]);

/// The card whose reading never reaches the server: the state of the sheet
/// while the entry is on its way.
FakePostCapableHttpGateway _hangingGateway() => FakePostCapableHttpGateway()
  ..getResponses[_cardPath] = ScriptedResponse(
    data: {
      'card': {'id': 'card-1', 'inventory_number': 'INV-1', 'name': 'Pump 1'},
      'meters': [_meter()],
    },
  )
  ..postResponseQueue.add(ScriptedResponse.hang());

Future<void> _shot(WidgetTester t, String name) async {
  final dir = Directory(
    '${Platform.environment['TEAM_TASKDIR'] ?? Directory.systemTemp.path}/shots',
  )..createSync(recursive: true);
  await t.runAsync(() async {
    final b = _key.currentContext!.findRenderObject()! as RenderRepaintBoundary;
    final img = await b.toImage(pixelRatio: 1);
    final data = await img.toByteData(format: ui.ImageByteFormat.png);
    File('${dir.path}/$name.png').writeAsBytesSync(data!.buffer.asUint8List());
  });
}

Future<void> _pump(
  WidgetTester t,
  Brightness brightness,
  PostCapableHttpGateway gateway,
) async {
  await t.pumpWidget(
    RepaintBoundary(
      key: _key,
      child: ProviderScope(
        overrides: [maintenanceGatewayProvider.overrideWithValue(gateway)],
        child: MaterialApp(
          // A new gateway is a new screen: the tree of the previous pump
          // is reused otherwise, and the screen would keep the card of the
          // first one (its controller is built in `initState`).
          key: ValueKey(gateway),
          debugShowCheckedModeBanner: false,
          theme: letflowTheme(brightness),
          home: const MetersScreen(cardId: 'card-1'),
        ),
      ),
    ),
  );
  await t.pumpAndSettle();
}

/// The work orders screen of the module, whose gateway the slice widened.
Future<void> _pumpOrders(
  WidgetTester t,
  Brightness brightness,
  FakeWriteGateway gateway,
) async {
  await t.pumpWidget(
    RepaintBoundary(
      key: _key,
      child: ProviderScope(
        overrides: [maintenanceGatewayProvider.overrideWithValue(gateway)],
        child: MaterialApp(
          debugShowCheckedModeBanner: false,
          theme: letflowTheme(brightness),
          home: const WorkOrdersScreen(),
        ),
      ),
    ),
  );
  await t.pumpAndSettle();
}

/// The picture of [page] at the phone width and at the wide width of the
/// evidence matrix, under the matrix's own file names.
Future<void> _both(
  WidgetTester t,
  String page,
  String lang,
  String theme,
) async {
  for (final width in const [1440, 390]) {
    t.view.physicalSize = Size(width.toDouble(), 800);
    await t.pumpAndSettle();
    expect(t.takeException(), isNull, reason: '$page $width');
    final name = shotFileName(page, lang, theme, width);
    await _shot(t, name.substring(0, name.length - '.png'.length));
  }
}

void main() {
  setUpAll(() async {
    await loadTestMessageCatalogue();
    await loadLetflowFonts();
  });

  for (final lang in ['en', 'ru', 'kk']) {
    for (final brightness in Brightness.values) {
      final theme = brightness.name;
      testWidgets('meters screen and sheet $lang $theme', (t) async {
        setUserUiLocale(lang);
        addTearDown(() => setUserUiLocale(null));
        t.view.physicalSize = const Size(390, 800);
        t.view.devicePixelRatio = 1;
        addTearDown(t.view.reset);

        // The list of the card's meters, with the last reading of each.
        await _pump(t, brightness, _gateway());
        expect(
          find.byKey(const Key('maintenance-meters-list')),
          findsOneWidget,
        );
        expect(find.text('100 h'), findsOneWidget);
        expect(t.takeException(), isNull);
        await _both(t, 'maintenance-meters', lang, theme);

        // The reading sheet of the meter.
        await t.tap(find.byKey(const Key('maintenance-meter-enter-meter-1')));
        await t.pumpAndSettle();
        expect(
          find.byKey(const Key('maintenance-meter-sheet')),
          findsOneWidget,
        );
        expect(t.takeException(), isNull);
        await _both(t, 'maintenance-meter-reading-edit', lang, theme);

        // The refusal of the server: the sheet keeps what was typed and
        // says why the reading was refused.
        await t.enterText(
          find.byKey(const Key('maintenance-meter-value')),
          '50',
        );
        await t.pump();
        await t.tap(find.byKey(const Key('maintenance-meter-save')));
        await t.pumpAndSettle();
        expect(
          find.byKey(const Key('maintenance-meter-message')),
          findsOneWidget,
        );
        expect(t.takeException(), isNull);
        await _shot(t, 'maintenance-meter-reading-refusal-$lang-$theme-390');

        // A note over the cap: the field says so and Save waits (T-5541).
        await t.enterText(
          find.byKey(const Key('maintenance-meter-note')),
          List.filled(8, 'Счётчик заменён после ремонта насоса. ').join(),
        );
        await t.pumpAndSettle();
        expect(find.text(tr('maintenance.meters.noteTooLong')), findsOneWidget);
        expect(t.takeException(), isNull);
        await _shot(t, 'maintenance-meter-reading-long-note-$lang-$theme-390');

        // The empty state of the list: a card without a meter.
        await _pump(t, brightness, _emptyGateway());
        expect(
          find.byKey(const Key('maintenance-meters-empty')),
          findsOneWidget,
        );
        expect(t.takeException(), isNull);
        await _shot(t, 'maintenance-meters-empty-$lang-$theme-390');

        // The entry on its way: the button is disabled and the sheet shows
        // that the reading is being sent.
        await _pump(t, brightness, _hangingGateway());
        await t.tap(find.byKey(const Key('maintenance-meter-enter-meter-1')));
        await t.pumpAndSettle();
        await t.enterText(
          find.byKey(const Key('maintenance-meter-value')),
          '120',
        );
        await t.pump();
        await t.tap(find.byKey(const Key('maintenance-meter-save')));
        await t.pump();
        expect(
          find.byKey(const Key('maintenance-meter-saving')),
          findsOneWidget,
        );
        expect(t.takeException(), isNull);
        await _shot(t, 'maintenance-meter-reading-saving-$lang-$theme-390');

        // The work orders screen of the module, whose gateway the slice
        // widened to a post-capable one.
        await _pumpOrders(t, brightness, _gateway());
        expect(
          find.byKey(const Key('maintenance-orders-list')),
          findsOneWidget,
        );
        expect(t.takeException(), isNull);
        await _both(t, 'maintenance-orders', lang, theme);
      });
    }
  }
}
