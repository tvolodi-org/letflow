// T-5456: the count list shows the state, the place (or the department) and
// the planned date under the number; the count sheet shows the current
// place by its name and code, never by its id.
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:letflow/features/codes/camera_status_view.dart';
import 'package:letflow/features/codes/codes.dart';
import 'package:letflow/features/stock/count_detail_screen.dart';
import 'package:letflow/features/stock/count_list_screen.dart';
import 'package:letflow/features/stock/stock_providers.dart';
import 'package:letflow/features/stock/voice/voice_source.dart';
import 'package:letflow/i18n/ui_locale.dart';

import '../../support/fake_put_capable_http_gateway.dart';
import '../../support/load_test_catalogue.dart';
import '../codes/fakes.dart';
import 'fakes_voice.dart';

const String _loc = '11111111-1111-4111-8111-111111111111';

void main() {
  setUpAll(loadTestMessageCatalogue);
  tearDown(() => setUserUiLocale(null));

  testWidgets('the row of the list shows the state, the place and the date', (
    t,
  ) async {
    setUserUiLocale('ru');
    final g = FakePutCapableHttpGateway((c) {
      if (c.path == '/api/v1/entities/query') {
        return {
          'items': [
            {
              'record_id': _loc,
              'field_values': {'code': 'ST-1', 'name': 'Main store'},
            },
          ],
        };
      }
      return {
        'rows': [
          {
            'id': 'c1',
            'status': 'counting',
            'number': 'N-7',
            'location_ids': [_loc],
            'org_unit_id': 'unit-1',
            'planned_start': '2026-02-01T00:00:00Z',
          },
        ],
        'next_cursor': null,
      };
    });
    await t.pumpWidget(
      ProviderScope(
        overrides: [
          stockGatewayProvider.overrideWithValue(g),
          voiceSourceProvider.overrideWithValue(FakeVoiceSource()),
        ],
        child: const MaterialApp(home: CountListScreen()),
      ),
    );
    await t.pumpAndSettle();
    expect(t.takeException(), isNull);

    // The state in words, the place by its name and code, the planned date.
    final row = find.byKey(const Key('stock-count-c1'));
    final subtitle = t.widget<Text>(
      find.descendant(of: row, matching: find.byType(Text)).last,
    );
    expect(subtitle.data, contains('Идёт подсчёт'));
    expect(subtitle.data, contains('ST-1  Main store'));
    expect(subtitle.data, contains('Плановые'));
    // Never the id of the place.
    expect(subtitle.data, isNot(contains(_loc)));
  });

  testWidgets('the sheet shows the current place by its name and code', (
    t,
  ) async {
    setUserUiLocale('ru');
    final g = FakePutCapableHttpGateway((c) {
      if (c.path.endsWith('/codes/resolve')) {
        return {
          'value': 'x',
          'status': 'assigned',
          'kind': 'barcode',
          'target_type': 'location_node',
          'target_id': _loc,
        };
      }
      if (c.path == '/api/v1/entities/query') {
        return {
          'items': [
            {
              'record_id': _loc,
              'field_values': {'code': 'ST-1', 'name': 'Main store'},
            },
          ],
        };
      }
      if (c.path.endsWith('/lines')) {
        return {'rows': <Object>[], 'next_cursor': null};
      }
      if (c.path.endsWith('/c1')) {
        return {'id': 'c1', 'status': 'counting', 'number': 'N-7'};
      }
      return {'rows': <Object>[], 'next_cursor': null};
    });
    await t.pumpWidget(
      ProviderScope(
        overrides: [
          scanSourceProvider.overrideWithValue(() => FakeScanSource()),
          stockGatewayProvider.overrideWithValue(g),
          voiceSourceProvider.overrideWithValue(FakeVoiceSource()),
        ],
        child: const MaterialApp(home: CountDetailScreen(countId: 'c1')),
      ),
    );
    await t.pumpAndSettle();
    expect(t.takeException(), isNull);

    await t.enterText(find.byKey(const Key('stock-typed')), 'LOC-1');
    await t.tap(find.byKey(const Key('stock-send')));
    await t.pumpAndSettle();
    expect(t.takeException(), isNull);

    final place = t.widget<Text>(find.byKey(const Key('stock-count-place')));
    expect(place.data, contains('ST-1'));
    expect(place.data, contains('Main store'));
    expect(place.data, isNot(contains(_loc)));
  });

  testWidgets('no gap between the place and the code field while the camera is off', (
    t,
  ) async {
    setUserUiLocale('ru');
    final g = FakePutCapableHttpGateway((c) {
      if (c.path.endsWith('/lines')) {
        return {'rows': <Object>[], 'next_cursor': null};
      }
      if (c.path.endsWith('/c1')) {
        return {'id': 'c1', 'status': 'counting', 'number': 'N-7'};
      }
      return {'rows': <Object>[], 'next_cursor': null};
    });
    final source = FakeScanSource();
    await t.pumpWidget(
      ProviderScope(
        overrides: [
          scanSourceProvider.overrideWithValue(() => source),
          stockGatewayProvider.overrideWithValue(g),
          voiceSourceProvider.overrideWithValue(FakeVoiceSource()),
        ],
        child: const MaterialApp(home: CountDetailScreen(countId: 'c1')),
      ),
    );
    await t.pumpAndSettle();
    expect(t.takeException(), isNull);

    // The camera is off: the camera block is the only thing between the
    // place line and the code field -- never an empty band (a SizedBox).
    source.controller.add(const ScanPermissionRefused());
    await t.pumpAndSettle();
    expect(t.takeException(), isNull);

    // The place line and the code field are neighbours: the camera block
    // is the only thing between them, and it touches both -- no empty
    // band. With the camera off the block is absent and the two are
    // direct neighbours.
    final placeBottom = t
        .getBottomLeft(find.byKey(const Key('stock-count-place-row')))
        .dy;
    final fieldTop = t.getTopLeft(find.byKey(const Key('stock-typed'))).dy;
    final camera = find.byType(CameraStatusView);
    expect(camera, findsOneWidget);
    expect(t.getTopLeft(camera).dy, placeBottom);
    expect(fieldTop, t.getBottomLeft(camera).dy);
  });
}
