// D-231 (T-3569): 390 px pictures of the real document form with the field
// microphones. Writes PNGs to $TEAM_TASKDIR/shots (system temp when unset).
import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:letflow/auth/auth.dart';
import 'package:letflow/auth/kv_store.dart';
import 'package:letflow/bootstrap/navigation_bootstrap.dart'
    show tenantTokenStoreProvider;
import 'package:go_router/go_router.dart';
import 'package:letflow/features/stock/documents/documents_providers.dart';
import 'package:letflow/features/stock/stock.dart';
import 'package:letflow/features/stock/voice/voice_source.dart';
import 'package:letflow/i18n/ui_locale.dart';

import '../../support/fake_write_gateway.dart';
import '../../support/load_test_catalogue.dart';
import 'fakes_voice.dart';

const _docs = '/api/v1/modules/stock/documents';
const _query = '/api/v1/entities/query';
const _tx = '/api/v1/modules/stock/voice/transcribe';

final _key = GlobalKey();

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

  for (final (lang, brightness) in [
    for (final lang in ['ru', 'en', 'kk'])
      for (final brightness in Brightness.values) (lang, brightness),
  ]) {
    final theme = brightness.name;
    testWidgets('shots $lang $theme', (t) async {
      setUserUiLocale(lang);
      addTearDown(() => setUserUiLocale(null));
      t.view.physicalSize = const Size(390, 1500);
      t.view.devicePixelRatio = 1;
      addTearDown(t.view.reset);
      final gw = FakeWriteGateway()
        ..on('GET', '$_docs/d1', [
          {
            'id': 'd1',
            'kind': 'transfer',
            'state': 'draft',
            'event_time': '2026-11-05T10:00:00+05:00',
            'note': 'keep me',
            'lines': [
              {
                'line_no': 1,
                'catalog_item_id': 'item-1',
                'catalog_uom_id': 'uom-1',
                'quantity': '2',
              },
            ],
          },
        ])
        ..on('POST', _query, [
          {'items': <Object>[]},
        ])
        ..on('POST', _tx, [
          {
            'transcript': 'shelf',
            'match': 'name',
            'candidates': [
              for (final n in [1, 2, 3])
                {'id': 'id-$n', 'code': 'A-$n', 'name': 'Shelf $n', 'score': 1},
            ],
          },
          {'transcript': 'zzz', 'match': 'none', 'candidates': <Object>[]},
          {
            'transcript': 'эр дэ четыре',
            'match': 'code',
            'candidates': [
              {'id': 'rd4', 'code': 'RD4', 'name': 'Полка', 'score': 1},
            ],
          },
        ]);
      final src = FakeVoiceSource();
      final router = GoRouter(
        initialLocation: '$kStockDocumentsPath/d1',
        routes: stockRoutes(),
      );
      await t.pumpWidget(
        ProviderScope(
          overrides: [
            stockGatewayProvider.overrideWithValue(gw),
            tenantTokenStoreProvider.overrideWithValue(
              TenantTokenStore.withBackends(
                tokens: MemoryKv(),
                pointer: MemoryKv()..write('letflow.voice_lang', 'ru'),
              ),
            ),
            voiceSourceProvider.overrideWithValue(src),
            voiceUiLocaleProvider.overrideWithValue(lang),
          ],
          child: RepaintBoundary(
            key: _key,
            child: MaterialApp.router(
              theme: ThemeData(fontFamily: 'Roboto', brightness: brightness),
              routerConfig: router,
            ),
          ),
        ),
      );
      await t.pumpAndSettle();
      await _shot(t, 'form-$lang-$theme-390');

      final mic = find.byKey(const Key('stock-field-mic-location')).first;
      await t.tap(mic);
      await t.pump();
      await _shot(t, 'recording-$lang-$theme-390');
      await t.tap(mic);
      await t.pumpAndSettle();
      await _shot(t, 'choices-$lang-$theme-390');
      await t.tap(find.byKey(const Key('stock-field-choice-1')));
      await t.pumpAndSettle();

      await t.tap(mic);
      await t.pump();
      await t.tap(mic);
      await t.pumpAndSettle();
      await _shot(t, 'heard-$lang-$theme-390');
      await t.pump(const Duration(seconds: 5));
      await t.pumpAndSettle();
      await t.tap(mic);
      await t.pump();
      await t.tap(mic);
      await t.pumpAndSettle();
      expect(find.textContaining('RD4'), findsWidgets);
      await _shot(t, 'picked-rd4-$lang-$theme-390');
    });
  }
}
