// BP-MAINTENANCE-28 (slice g3-3): 390 px renders of the equipment
// picker of the meters on the phone. The renders are driven through the
// real screen of the slice -- MeterEquipmentScreen over the fake gateway,
// its controller-free search and the states of the screen -- so the
// picture shows the shipped code, not a mock of it.
//
// Writes PNGs to $TEAM_TASKDIR/shots (the system temp folder when unset).
import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:letflow/api/api_error.dart';
import 'package:letflow/features/maintenance/meter_equipment_screen.dart';
import 'package:letflow/features/maintenance/work_orders_screen.dart';
import 'package:letflow/i18n/i18n.dart';
import 'package:letflow/renderers/renderer_state_view.dart';

import '../../support/fake_write_gateway.dart';
import '../../support/load_test_catalogue.dart';

const _queryPath = '/api/v1/entities/query';

final _key = GlobalKey();

/// The cards one query answers: the inventory number finds the first
/// card, the name the second (the server AND-s the filters).
Object? _cardsOf(Object? data) {
  final body = (data as Map).cast<String, dynamic>();
  final filters = (body['filters'] as List).cast<Map>();
  final field = filters.last['field'];
  return {
    'items': [
      if (field == 'inventory_number')
        {
          'record_id': 'card-1',
          'field_values': {'inventory_number': 'INV-1', 'name': 'Pump 1'},
        },
      if (field == 'name')
        {
          'record_id': 'card-2',
          'field_values': {'inventory_number': 'INV-2', 'name': 'Pump 2'},
        },
    ],
    'next_cursor': null,
  };
}

FakeWriteGateway _gateway() =>
    FakeWriteGateway()..on('POST', _queryPath, [_cardsOf]);

/// The gateway of a search that finds nothing.
FakeWriteGateway _emptyGateway() => FakeWriteGateway()
  ..on('POST', _queryPath, [
    {'items': <Object>[], 'next_cursor': null},
  ]);

/// The gateway of a search the server refuses.
FakeWriteGateway _failingGateway(Object error) =>
    FakeWriteGateway()..on('POST', _queryPath, [error]);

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

/// The picker of the equipment, over the given gateway.
Future<void> _pump(WidgetTester t, FakeWriteGateway gateway) async {
  await t.pumpWidget(
    RepaintBoundary(
      key: _key,
      child: ProviderScope(
        overrides: [maintenanceGatewayProvider.overrideWithValue(gateway)],
        child: MaterialApp(
          // A new gateway is a new screen: the tree of the previous pump
          // is reused otherwise.
          key: ValueKey(gateway),
          debugShowCheckedModeBanner: false,
          home: const MeterEquipmentScreen(),
        ),
      ),
    ),
  );
  await t.pumpAndSettle();
}

/// Types the search text and lets the debounce pass.
Future<void> _search(WidgetTester t, String text) async {
  await t.enterText(
    find.byKey(const Key('maintenance-meter-equipment-search')),
    text,
  );
  await t.pump(const Duration(milliseconds: 400));
  await t.pumpAndSettle();
}

void main() {
  setUpAll(() async {
    await loadTestMessageCatalogue();
    final icons = FontLoader('MaterialIcons')
      ..addFont(
        File(
          '${Platform.environment['FLUTTER_ROOT']}/bin/cache/artifacts/material_fonts/MaterialIcons-Regular.otf',
        ).readAsBytes().then((b) => ByteData.sublistView(b)),
      );
    await icons.load();
    for (final w in ['Regular', 'Medium', 'Bold']) {
      final l = FontLoader('Roboto')
        ..addFont(
          File(
            'assets/fonts/Roboto-$w.ttf',
          ).readAsBytes().then((b) => ByteData.sublistView(b)),
        );
      await l.load();
    }
  });

  for (final lang in ['en', 'ru', 'kk']) {
    for (final brightness in Brightness.values) {
      final theme = brightness.name;
      testWidgets('meter equipment picker $lang $theme', (t) async {
        setUserUiLocale(lang);
        addTearDown(() => setUserUiLocale(null));
        t.view.physicalSize = const Size(390, 800);
        t.view.devicePixelRatio = 1;
        addTearDown(t.view.reset);

        // The cards the search found: the inventory number and the name.
        await _pump(t, _gateway());
        await _search(t, 'INV');
        expect(
          find.byKey(const Key('maintenance-meter-equipment-list')),
          findsOneWidget,
        );
        expect(find.text('INV-1'), findsOneWidget);
        expect(find.text('Pump 2'), findsOneWidget);
        expect(t.takeException(), isNull);
        await _shot(t, 'meter-equipment-$lang-$theme-390');

        // The search that finds nothing.
        await _pump(t, _emptyGateway());
        await _search(t, 'INV');
        expect(
          find.byKey(const Key('maintenance-meter-equipment-empty')),
          findsOneWidget,
        );
        expect(t.takeException(), isNull);
        await _shot(t, 'meter-equipment-empty-$lang-$theme-390');

        // The text that is too short to search.
        await _pump(t, _gateway());
        await _search(t, 'I');
        expect(
          find.byKey(const Key('maintenance-meter-equipment-too-short')),
          findsOneWidget,
        );
        expect(t.takeException(), isNull);
        await _shot(t, 'meter-equipment-too-short-$lang-$theme-390');

        // The server that does not answer.
        await _pump(t, _failingGateway(const NetworkUnavailableError()));
        await _search(t, 'INV');
        expect(
          find.byKey(const Key('maintenance-meter-equipment-error')),
          findsOneWidget,
        );
        expect(t.takeException(), isNull);
        await _shot(t, 'meter-equipment-error-$lang-$theme-390');

        // The caller who may not read the type.
        await _pump(t, _failingGateway(const ForbiddenError()));
        await _search(t, 'INV');
        expect(find.byKey(rendererPermissionDeniedKey), findsOneWidget);
        expect(t.takeException(), isNull);
        await _shot(t, 'meter-equipment-forbidden-$lang-$theme-390');
      });
    }
  }
}
