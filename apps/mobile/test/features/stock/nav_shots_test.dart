// T-4054: pictures of the Stock home tiles, the list with a kind filter and
// the form opened from each, at 390 and 1440 px, en/ru/kk, light/dark.
// Writes PNGs to $TEAM_TASKDIR/shots (system temp when unset).
import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:letflow/design_system/design_system.dart';
import 'package:letflow/features/stock/documents/documents_providers.dart';
import 'package:letflow/features/stock/stock.dart';
import 'package:letflow/features/stock/voice/voice_source.dart';
import 'package:letflow/i18n/ui_locale.dart';

import '../../support/fake_write_gateway.dart';
import '../../support/load_test_catalogue.dart';
import '../../support/theme_shots.dart';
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
    await loadLetflowFonts();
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
              debugShowCheckedModeBanner: false,
              theme: letflowTheme(brightness),
              routerConfig: router,
            ),
          ),
        ),
      );
      await t.pumpAndSettle();

      // Every screen of the navigation is shot at both widths of the matrix
      // of a changed screen (390 and 1440) and named by the shared
      // convention of the app (`<page>[-ru|-kk]-<theme>-<width>.png`).
      Future<void> shot(String page) async {
        for (final width in const [390, 1440]) {
          t.view.physicalSize = Size(width.toDouble(), 900);
          await t.pumpAndSettle();
          await _shot(t, shotFileName(page, lang, theme, width));
        }
        // Back to the phone width: the next screen is reached by a tap.
        t.view.physicalSize = const Size(390, 900);
        await t.pumpAndSettle();
      }

      await shot('home');

      await t.tap(find.byKey(const Key('stock-home-new-receipt')));
      await t.pumpAndSettle();
      expect(find.byKey(const Key('stock-doc-form-screen')), findsOneWidget);
      await shot('form-from-home');
      router.pop();
      await t.pumpAndSettle();

      await t.tap(find.byKey(const Key('stock-home-documents-entry')));
      await t.pumpAndSettle();
      await t.tap(find.byKey(const Key('stock-doc-filter-receipt')));
      await t.pumpAndSettle();
      await shot('list-filter');
      await t.tap(find.byKey(const Key('stock-doc-new')));
      await t.pumpAndSettle();
      expect(find.byKey(const Key('stock-doc-form-screen')), findsOneWidget);
      await shot('form-from-list');
    });
  }
}
