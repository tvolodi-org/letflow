// T-5508: the fakes and pumps shared by the layout test and the pictures.
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:letflow/api/api_error.dart';
import 'package:letflow/auth/kv_store.dart';
import 'package:letflow/design_system/design_system.dart';
import 'package:letflow/features/codes/scan_source.dart';
import 'package:letflow/features/stock/documents/documents_providers.dart'
    as docs;
import 'package:letflow/features/stock/stock.dart';
import 'package:letflow/features/stock/stock_bars.dart';
import 'package:letflow/features/stock/stock_providers.dart' as counts;
import 'package:letflow/features/stock/voice/voice_panel.dart';
import 'package:letflow/features/stock/voice/voice_source.dart';
import 'package:letflow/i18n/i18n.dart';
import 'package:letflow/renderers/task/task.dart';

import '../../support/fake_post_capable_http_gateway.dart';
import '../../support/fake_put_capable_http_gateway.dart' as put;
import '../../support/fake_write_gateway.dart';
import '../codes/fakes.dart';
import 'fakes_voice.dart';

const _query = '/api/v1/entities/query';
const _voice = '/api/v1/modules/stock/voice';
const kLoc = '11111111-1111-4111-8111-111111111111';
const kItem = '22222222-2222-4222-8222-222222222222';
const kUnit = '33333333-3333-4333-8333-333333333333';

/// The documents gateway: the voice answers ask "which place?".
class PlaceGateway {
  static FakeWriteGateway none() => FakeWriteGateway();

  static FakeWriteGateway create() => FakeWriteGateway()
    ..on('GET', '/api/v1/modules/stock/documents', [
      {'rows': <Object>[], 'next_cursor': null},
    ])
    ..on('POST', _query, [
      {'items': <Object>[]},
    ])
    ..on('POST', '$_voice/draft', [
      {
        'kind': 'receipt',
        'items': <Object>[],
        'location': null,
        'quantity': null,
        'transcript': 'shelf',
      },
    ])
    ..on('POST', '$_voice/transcribe', [
      {
        'transcript': 'shelf',
        'match': 'none',
        'candidates': [
          {'id': 'p1', 'code': 'A-1', 'name': 'Стеллаж 1', 'score': 1},
          {'id': 'p2', 'code': 'B-2', 'name': 'Стеллаж 2', 'score': 1},
          {'id': 'p3', 'code': 'C-3', 'name': 'Холодный склад', 'score': 1},
        ],
      },
    ]);
}

/// The count sheet; a spoken phrase names [voiceItems] items at the place.
put.FakePutCapableHttpGateway _countGateway(int voiceItems) =>
    put.FakePutCapableHttpGateway((c) {
      if (c.path == '$_voice/draft') {
        return {
          'kind': 'count',
          'items': [
            for (var i = 0; i < voiceItems; i++)
              {'id': kItem, 'code': 'PT-036$i', 'name': 'Краска', 'score': 1},
          ],
          'location': {
            'id': kLoc,
            'code': 'RA12',
            'name': 'Стеллаж 12',
            'score': 1,
          },
          'quantity': '3',
          'transcript': 'paint',
        };
      }
      if (c.path == _query) {
        final type = (c.data as Map)['entity_type'];
        final (id, name, code) = switch (type) {
          'catalog_item' => (kItem, 'Краска белая', 'PT-0364'),
          'location_node' => (kLoc, 'Стеллаж 12', 'RA12'),
          'catalog_uom' => (kUnit, 'шт', 'pcs'),
          _ => ('', '', ''),
        };
        return {
          'items': [
            if (id.isNotEmpty)
              {
                'record_id': id,
                'field_values': {'name': name, 'code': code},
              },
          ],
        };
      }
      if (c.path.endsWith('/codes/resolve')) {
        return {
          'value': 'x',
          'status': 'assigned',
          'kind': 'barcode',
          'target_type': 'location_node',
          'target_id': kLoc,
        };
      }
      if (c.path.endsWith('/scan')) {
        throw const ValidationError(fieldErrors: [], reason: 'scan_no_line');
      }
      if (c.path.endsWith('/lines')) {
        return {
          'rows': [
            {
              'line_no': 1,
              'location_id': kLoc,
              'catalog_item_id': kItem,
              'unit_ref': kUnit,
              'book_quantity': '5.000',
              'counted_quantity': '2.500',
            },
          ],
          'next_cursor': null,
        };
      }
      if (c.path.endsWith('/counts')) {
        return {'rows': <Object>[], 'next_cursor': null};
      }
      return {'id': 'c1', 'status': 'counting', 'number': 'N-7'};
    });

void phoneView(WidgetTester t, Size size) {
  t.view.physicalSize = size;
  t.view.devicePixelRatio = 1;
  addTearDown(t.view.reset);
}

/// The stock routes at [path], in the app's own theme. [frame] wraps the app
/// (the pictures draw the state bar of the phone there).
Future<GoRouter> pumpStock(
  WidgetTester t,
  String path, {
  String lang = 'ru',
  Brightness brightness = Brightness.light,
  bool practice = false,
  bool options = false,
  Size size = const Size(390, 844),
  Widget Function(Widget app)? frame,
  int voiceItems = 1,
}) async {
  phoneView(t, size);
  setUserUiLocale(lang);
  addTearDown(() => setUserUiLocale(null));
  final router = GoRouter(initialLocation: path, routes: stockRoutes());
  addTearDown(router.dispose);
  final app = MaterialApp.router(
    debugShowCheckedModeBanner: false,
    theme: letflowTheme(brightness),
    routerConfig: router,
  );
  await t.pumpWidget(
    ProviderScope(
      key: UniqueKey(),
      overrides: [
        stockTrainingProvider.overrideWith((ref) => practice),
        stockVoiceOptionsOpenProvider.overrideWith((ref) => options),
        docs.stockGatewayProvider.overrideWithValue(PlaceGateway.create()),
        counts.stockGatewayProvider.overrideWithValue(
          _countGateway(voiceItems),
        ),
        docs.lastChoicesProvider.overrideWithValue(MemoryKv()),
        scanSourceProvider.overrideWithValue(FakeScanSource.new),
        voiceSourceProvider.overrideWithValue(FakeVoiceSource()),
        voiceUiLocaleProvider.overrideWithValue(lang),
      ],
      child: frame == null ? app : frame(app),
    ),
  );
  await t.pumpAndSettle();
  return router;
}

/// Speaks a phrase that names no place: the panel asks "which place?".
Future<void> askPlace(WidgetTester t) async {
  await t.tap(find.byKey(const Key('stock-voice-button')));
  await t.pump();
  await t.ensureVisible(find.byKey(const Key('stock-voice-stop')));
  await t.tap(find.byKey(const Key('stock-voice-stop')));
  await t.pumpAndSettle();
}

/// A typed code that matches no line opens the way to the surplus dialog.
Future<void> openSurplus(WidgetTester t) async {
  // First the place, then a code that no line holds.
  for (final code in ['LOC', 'ZZ-1']) {
    await t.ensureVisible(find.byKey(const Key('stock-typed')));
    await t.enterText(find.byKey(const Key('stock-typed')), code);
    await t.ensureVisible(find.byKey(const Key('stock-send')));
    await t.tap(find.byKey(const Key('stock-send')));
    await t.pumpAndSettle();
  }
  await t.ensureVisible(find.byKey(const Key('stock-surplus-open')));
  await t.tap(find.byKey(const Key('stock-surplus-open')));
  await t.pumpAndSettle();
}

Future<void> pumpTask(
  WidgetTester t, {
  String lang = 'ru',
  Brightness brightness = Brightness.light,
  Widget Function(Widget app)? frame,
}) async {
  phoneView(t, const Size(390, 844));
  setUserUiLocale(lang);
  addTearDown(() => setUserUiLocale(null));
  final gateway = FakePostCapableHttpGateway()
    ..getResponses['/api/v1/tasks/t1'] = ScriptedResponse(
      data: {
        'id': 't1',
        'instance_id': 'i1',
        'node_id': 'n1',
        'node_name': 'Review order',
        'status': 'PENDING',
        'created_at': '2026-01-01T00:00:00Z',
        'updated_at': '2026-01-01T00:00:00Z',
      },
    );
  final app = MaterialApp(
    debugShowCheckedModeBanner: false,
    theme: letflowTheme(brightness),
    home: const TaskDetailScreen(taskId: 't1'),
  );
  await t.pumpWidget(
    ProviderScope(
      key: UniqueKey(),
      overrides: [
        taskDetailControllerProvider.overrideWith(
          (ref, id) => TaskDetailController(client: gateway, taskId: id),
        ),
      ],
      child: frame == null ? app : frame(app),
    ),
  );
  await t.pumpAndSettle();
}
