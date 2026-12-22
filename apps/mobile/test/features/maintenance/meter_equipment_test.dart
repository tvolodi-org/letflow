// BP-MAINTENANCE-28 (slice g3-3): the equipment picker of the meters on
// the phone — the search of the asset cards, the row that opens the card's
// meters and the entry from the My maintenance orders screen.
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:letflow/api/api_error.dart';
import 'package:letflow/features/maintenance/maintenance_routes.dart';
import 'package:letflow/features/maintenance/meter_equipment_screen.dart';
import 'package:letflow/features/maintenance/meters_screen.dart';
import 'package:letflow/features/maintenance/work_orders_screen.dart';
import 'package:letflow/renderers/renderer_state_view.dart';

import '../../support/fake_write_gateway.dart';
import '../../support/load_test_catalogue.dart';

const _queryPath = '/api/v1/entities/query';
const _inbox = '/api/v1/tasks/inbox';
const _cardMeters = '/api/v1/modules/maintenance/cards/card-1/meters';

late FakeWriteGateway gw;
late GoRouter router;

Map<String, dynamic> _card(String id, String number, String name) => {
  'record_id': id,
  'field_values': {'inventory_number': number, 'name': name},
};

/// The answer of the query of one field: the inventory number finds the
/// first card, the name the second.
Object? _cardsOf(Object? data) {
  final body = (data as Map).cast<String, dynamic>();
  final filters = (body['filters'] as List).cast<Map>();
  final field = filters.last['field'];
  return {
    'items': [
      if (field == 'inventory_number') _card('card-1', 'INV-1', 'Pump 1'),
      if (field == 'name') _card('card-2', 'INV-2', 'Pump 2'),
    ],
    'next_cursor': null,
  };
}

GoRouter _router(String initial) => GoRouter(
  initialLocation: initial,
  routes: [
    GoRoute(
      path: kMaintenanceOrdersPath,
      builder: (context, state) => const WorkOrdersScreen(),
    ),
    GoRoute(
      path: kMaintenanceMetersPath,
      builder: (context, state) => const MeterEquipmentScreen(),
    ),
    GoRoute(
      path: kMaintenanceCardMetersPath,
      builder: (context, state) =>
          MetersScreen(cardId: state.pathParameters['cardId'] ?? ''),
    ),
  ],
);

Future<void> _pump(WidgetTester tester, String initial) async {
  router = _router(initial);
  await tester.pumpWidget(
    ProviderScope(
      overrides: [maintenanceGatewayProvider.overrideWithValue(gw)],
      child: MaterialApp.router(routerConfig: router),
    ),
  );
  await tester.pumpAndSettle();
}

/// Types the search text and lets the debounce pass.
Future<void> _search(WidgetTester tester, String text) async {
  await tester.enterText(
    find.byKey(const Key('maintenance-meter-equipment-search')),
    text,
  );
  await tester.pump(const Duration(milliseconds: 400));
  await tester.pumpAndSettle();
}

/// The body of one query call.
Map<String, dynamic> _body(RecordedCall call) =>
    (call.data as Map).cast<String, dynamic>();

/// The filters of one query body.
List<Map<dynamic, dynamic>> _filters(RecordedCall call) =>
    (_body(call)['filters'] as List).cast<Map<dynamic, dynamic>>();

void main() {
  setUpAll(loadTestMessageCatalogue);
  setUp(() => gw = FakeWriteGateway());

  testWidgets('ME1: the search asks twice, with the escaped text', (
    tester,
  ) async {
    gw.on('POST', _queryPath, [_cardsOf]);

    await _pump(tester, kMaintenanceMetersPath);
    await _search(tester, r'A%b_c');

    final calls = gw.callsTo('POST', _queryPath);
    expect(calls.length, 2);
    for (final call in calls) {
      expect(_body(call)['entity_type'], 'assets_card');
      expect(_body(call)['page_size'], 100);
      final filters = _filters(call);
      expect(filters[0], {'field': 'active', 'op': 'eq', 'value': true});
      expect(filters[1], {'field': 'deleted', 'op': 'eq', 'value': false});
      expect(filters[2]['op'], 'contains');
      // The wildcards of the text are escaped: the server would read
      // them as wildcards otherwise.
      expect(filters[2]['value'], r'A\%b\_c');
    }
    expect(_filters(calls[0])[2]['field'], 'inventory_number');
    expect(_filters(calls[1])[2]['field'], 'name');
    expect(find.text('INV-1'), findsOneWidget);
    expect(find.text('Pump 2'), findsOneWidget);
  });

  testWidgets('ME2: a row opens the meters of the card it names', (
    tester,
  ) async {
    gw.on('POST', _queryPath, [_cardsOf]);
    gw.on('GET', _cardMeters, [
      {
        'card': {'id': 'card-1', 'inventory_number': 'INV-1', 'name': 'Pump 1'},
        'meters': [],
      },
    ]);

    await _pump(tester, kMaintenanceMetersPath);
    await _search(tester, 'INV');
    await tester.tap(
      find.byKey(const Key('maintenance-meter-equipment-card-1')),
    );
    await tester.pumpAndSettle();

    expect(
      router.routerDelegate.currentConfiguration.uri.path,
      '/maintenance/cards/card-1/meters',
    );
  });

  testWidgets('ME3: the orders screen opens the picker', (tester) async {
    gw.on('GET', _inbox, [
      {'items': <Object>[]},
    ]);

    await _pump(tester, kMaintenanceOrdersPath);
    await tester.tap(find.byKey(const Key('maintenance-meters-entry')));
    await tester.pumpAndSettle();

    expect(
      router.routerDelegate.currentConfiguration.uri.path,
      kMaintenanceMetersPath,
    );
    expect(
      find.byKey(const Key('maintenance-meter-equipment-screen')),
      findsOneWidget,
    );
  });

  testWidgets('ME4: a refused query shows the forbidden state', (tester) async {
    gw.on('POST', _queryPath, [const ForbiddenError()]);

    await _pump(tester, kMaintenanceMetersPath);
    await _search(tester, 'INV');

    expect(find.byKey(rendererPermissionDeniedKey), findsOneWidget);
    expect(
      find.byKey(const Key('maintenance-meter-equipment-error')),
      findsNothing,
    );
  });

  testWidgets('ME5: one character asks nothing', (tester) async {
    gw.on('POST', _queryPath, [_cardsOf]);

    await _pump(tester, kMaintenanceMetersPath);
    await _search(tester, 'P');

    expect(gw.callsTo('POST', _queryPath), isEmpty);
    expect(
      find.byKey(const Key('maintenance-meter-equipment-too-short')),
      findsOneWidget,
    );
  });

  testWidgets('ME6: no card answers the empty state', (tester) async {
    gw.on('POST', _queryPath, [
      {'items': <Object>[], 'next_cursor': null},
    ]);

    await _pump(tester, kMaintenanceMetersPath);
    await _search(tester, 'INV');

    expect(
      find.byKey(const Key('maintenance-meter-equipment-empty')),
      findsOneWidget,
    );
  });

  testWidgets('ME7: a failed query shows the error state', (tester) async {
    gw.on('POST', _queryPath, [const NetworkUnavailableError()]);

    await _pump(tester, kMaintenanceMetersPath);
    await _search(tester, 'INV');

    expect(
      find.byKey(const Key('maintenance-meter-equipment-error')),
      findsOneWidget,
    );
    expect(find.byKey(rendererPermissionDeniedKey), findsNothing);
  });
}
