// T-5334: 390 px pictures of the tenant home with the stock entry (the
// installed list holds stock AND codes) and without it (the list holds only
// stock). Writes PNGs to $TEAM_TASKDIR/shots (system temp when unset).
import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:letflow/bootstrap/navigation_bootstrap.dart';
import 'package:letflow/definitions/definitions.dart';
import 'package:letflow/definitions/tenant_home_screen.dart';
import 'package:letflow/i18n/ui_locale.dart';

import '../support/fake_http_gateway.dart';
import '../support/load_test_catalogue.dart';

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

Future<void> _pumpHome(WidgetTester t, List<InstalledModule> mods) async {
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
        child: MaterialApp.router(routerConfig: router),
      ),
    ),
  );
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

  for (final lang in ['ru', 'kk']) {
    testWidgets('tenant home shots $lang', (t) async {
      setUserUiLocale(lang);
      addTearDown(() => setUserUiLocale(null));
      t.view.physicalSize = const Size(390, 900);
      t.view.devicePixelRatio = 1;
      addTearDown(t.view.reset);

      // Both modules: the stock entry is shown.
      await _pumpHome(t, const [_stock, _codes]);
      expect(find.byKey(const Key('tenant-home-stock-entry')), findsOneWidget);
      await _shot(t, 'tenant-home-stock-entry-$lang-light-390');

      // Only stock: the entry is hidden (the stock feature needs codes too).
      await _pumpHome(t, const [_stock]);
      expect(find.byKey(const Key('tenant-home-stock-entry')), findsNothing);
      await _shot(t, 'tenant-home-no-stock-entry-$lang-light-390');
    });
  }
}
