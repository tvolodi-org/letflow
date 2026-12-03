// D-231 (T-3569): 390 px pictures of the real document form with the field
// microphones. Writes PNGs to $TEAM_TASKDIR/shots (system temp when unset).
import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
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

  for (final lang in ['ru', 'en']) {
    testWidgets('shots $lang', (t) async {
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
            voiceSourceProvider.overrideWithValue(src),
            voiceUiLocaleProvider.overrideWithValue(lang),
          ],
          child: RepaintBoundary(
            key: _key,
            child: MaterialApp.router(
              theme: ThemeData(fontFamily: 'Roboto'),
              routerConfig: router,
            ),
          ),
        ),
      );
      await t.pumpAndSettle();
      await _shot(t, 'form-$lang-light-390');

      final mic = find.byKey(const Key('stock-field-mic-location')).first;
      await t.tap(mic);
      await t.pump();
      await _shot(t, 'recording-$lang-light-390');
      await t.tap(mic);
      await t.pumpAndSettle();
      await _shot(t, 'choices-$lang-light-390');
      await t.tap(find.byKey(const Key('stock-field-choice-1')));
      await t.pumpAndSettle();

      await t.tap(mic);
      await t.pump();
      await t.tap(mic);
      await t.pumpAndSettle();
      await _shot(t, 'heard-$lang-light-390');
    });
  }
}
