// T-4054: 390 px pictures of the Stock home tiles, the list with a kind
// filter and the form opened from each. Writes PNGs to $TEAM_TASKDIR/shots (system temp when unset).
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
    testWidgets('nav shots $lang $theme', (t) async {
      setUserUiLocale(lang);
      addTearDown(() => setUserUiLocale(null));
      t.view.physicalSize = const Size(390, 900);
      t.view.devicePixelRatio = 1;
      addTearDown(t.view.reset);
      final gw = FakeWriteGateway()
        ..on('GET', _docs, [
          {'rows': <Object>[], 'next_cursor': null},
          {'rows': <Object>[], 'next_cursor': null},
        ])
        ..on('POST', _query, [
          {'items': <Object>[]},
        ]);
      final router = GoRouter(
        initialLocation: kStockHomePath,
        routes: stockRoutes(),
      );
      await t.pumpWidget(
        ProviderScope(
          overrides: [
            stockGatewayProvider.overrideWithValue(gw),
            voiceSourceProvider.overrideWithValue(FakeVoiceSource()),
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
      await _shot(t, 'home-$lang-$theme-390');

      await t.tap(find.byKey(const Key('stock-home-new-receipt')));
      await t.pumpAndSettle();
      expect(find.byKey(const Key('stock-doc-form-screen')), findsOneWidget);
      await _shot(t, 'form-from-home-$lang-$theme-390');
      router.pop();
      await t.pumpAndSettle();

      await t.tap(find.byKey(const Key('stock-home-documents-entry')));
      await t.pumpAndSettle();
      await t.tap(find.byKey(const Key('stock-doc-filter-receipt')));
      await t.pumpAndSettle();
      await _shot(t, 'list-filter-$lang-$theme-390');
      await t.tap(find.byKey(const Key('stock-doc-new')));
      await t.pumpAndSettle();
      expect(find.byKey(const Key('stock-doc-form-screen')), findsOneWidget);
      await _shot(t, 'form-from-list-$lang-$theme-390');
    });
  }
}
