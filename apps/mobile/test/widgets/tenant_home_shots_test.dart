// T-5334: pictures of the tenant home with the stock entry (the
// installed list holds stock AND codes) and without it (the list holds only
// stock), at 390 and 1440 px, en/ru/kk, light/dark.
// Writes PNGs to $TEAM_TASKDIR/shots (system temp when unset).
import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:letflow/design_system/design_system.dart';
import 'package:letflow/bootstrap/navigation_bootstrap.dart';
import 'package:letflow/definitions/definitions.dart';
import 'package:letflow/definitions/tenant_home_screen.dart';
import 'package:letflow/i18n/ui_locale.dart';

import '../support/fake_http_gateway.dart';
import '../support/load_test_catalogue.dart';
import '../support/theme_shots.dart';

const _stock = InstalledModule(moduleId: 'stock', version: '1.0.0');
const _codes = InstalledModule(moduleId: 'codes', version: '1.0.0');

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

Future<void> _pumpHome(
  WidgetTester t,
  List<InstalledModule> mods,
  Brightness brightness,
) async {
  final repo = InMemoryDefinitionCacheRepository();
  final controller = DefinitionHomeController(
    repository: repo,
    syncService: DefinitionSyncService(
      repository: repo,
      client: FakeHttpGateway(),
    ),
  );
  final router = GoRouter(
    initialLocation: '/home',
    routes: [
      GoRoute(
        path: '/home',
        builder: (context, state) => const TenantHomeScreen(),
      ),
    ],
  );
  await t.pumpWidget(
    ProviderScope(
      overrides: [
        definitionHomeControllerProvider.overrideWith((ref) => controller),
        installedModulesProvider.overrideWithValue(mods),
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
}

void main() {
  setUpAll(() async {
    await loadTestMessageCatalogue();
    await loadLetflowFonts();
  });

  for (final lang in ['en', 'ru', 'kk']) {
    for (final brightness in Brightness.values) {
      final theme = brightness.name;
      testWidgets('tenant home shots $lang $theme', (t) async {
        setUserUiLocale(lang);
        addTearDown(() => setUserUiLocale(null));
        t.view.physicalSize = const Size(390, 900);
        t.view.devicePixelRatio = 1;
        addTearDown(t.view.reset);

        // Both widths of the matrix of a changed screen (390 and 1440),
        // named by the shared convention of the app.
        Future<void> shot(String page) async {
          for (final width in const [390, 1440]) {
            t.view.physicalSize = Size(width.toDouble(), 900);
            await t.pumpAndSettle();
            await _shot(t, shotFileName(page, lang, theme, width));
          }
          t.view.physicalSize = const Size(390, 900);
          await t.pumpAndSettle();
        }

        // Both modules: the stock entry is shown.
        await _pumpHome(t, const [_stock, _codes], brightness);
        expect(find.byKey(const Key('tenant-home-stock-entry')), findsOneWidget);
        await shot('tenant-home-stock-entry');

        // Only stock: the entry is hidden (the stock feature needs codes too).
        await _pumpHome(t, const [_stock], brightness);
        expect(find.byKey(const Key('tenant-home-stock-entry')), findsNothing);
        await shot('tenant-home-no-stock-entry');
      });
    }
  }
}
