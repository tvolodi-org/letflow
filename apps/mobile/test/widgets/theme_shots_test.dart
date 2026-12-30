// T-5429: 390 and 1440 px pictures of the app in its theme (sign-in, home, count list,
// count sheet, a document form, a process instance, a task, an error), en/ru/kk, light/dark. Writes PNGs
// to $TEAM_TASKDIR/shots (system temp when unset).
import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_secure_storage_platform_interface/flutter_secure_storage_platform_interface.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:letflow/api/api_client.dart';
import 'package:letflow/auth/auth.dart';
import 'package:letflow/bootstrap/navigation_bootstrap.dart';
import 'package:letflow/definitions/definitions.dart';
import 'package:letflow/definitions/pinned_form_cache.dart';
import 'package:letflow/definitions/tenant_home_screen.dart';
import 'package:letflow/design_system/design_system.dart';
import 'package:letflow/features/codes/codes.dart';
import 'package:letflow/features/stock/count_detail_screen.dart';
import 'package:letflow/features/stock/count_list_screen.dart';
import 'package:letflow/features/stock/documents/documents_providers.dart';
import 'package:letflow/features/stock/stock.dart';
import 'package:letflow/features/stock/stock_providers.dart' as counts;
import 'package:letflow/features/stock/voice/voice_source.dart';
import 'package:letflow/i18n/ui_locale.dart';
import 'package:letflow/renderers/process/process.dart';
import 'package:letflow/renderers/task/task.dart';

import '../features/codes/fakes.dart';
import '../features/stock/fakes_voice.dart';
import '../support/fake_app_auth_adapter.dart';
import '../support/fake_http_gateway.dart';
import '../support/fake_post_capable_http_gateway.dart' as post;
import '../support/fake_put_capable_http_gateway.dart';
import '../support/fake_secure_storage_platform.dart';
import '../support/fake_write_gateway.dart';
import '../support/load_test_catalogue.dart';

final _key = GlobalKey();

Future<void> _shot(
  WidgetTester t,
  String page,
  String lang,
  String theme,
) async {
  await t.pump(const Duration(milliseconds: 400));
  expect(t.takeException(), isNull);
  final dir = Directory(
    '${Platform.environment['TEAM_TASKDIR'] ?? Directory.systemTemp.path}/shots',
  )..createSync(recursive: true);
  final locale = lang == 'en' ? '' : '-$lang';
  await t.runAsync(() async {
    final b = _key.currentContext!.findRenderObject()! as RenderRepaintBoundary;
    final img = await b.toImage(pixelRatio: 1);
    final data = await img.toByteData(format: ui.ImageByteFormat.png);
    File(
      '${dir.path}/app-$page$locale-$theme-${t.view.physicalSize.width.round()}.png',
    ).writeAsBytesSync(data!.buffer.asUint8List());
  });
}

Future<void> _loadFont(String family, List<String> paths) async {
  final loader = FontLoader(family);
  for (final path in paths) {
    loader.addFont(
      File(path).readAsBytes().then((b) => ByteData.sublistView(b)),
    );
  }
  await loader.load();
}

/// The screen in the app's own theme, as [LetflowApp] builds it.
Widget _app(Brightness brightness, {Widget? home, GoRouter? router}) {
  final theme = letflowTheme(brightness);
  return RepaintBoundary(
    key: _key,
    child: router == null
        ? MaterialApp(
            debugShowCheckedModeBanner: false,
            theme: theme,
            home: home,
          )
        : MaterialApp.router(
            debugShowCheckedModeBanner: false,
            theme: theme,
            routerConfig: router,
          ),
  );
}

void main() {
  setUpAll(() async {
    await loadTestMessageCatalogue();
    await _loadFont('MaterialIcons', [
      '${Platform.environment['FLUTTER_ROOT']}/bin/cache/artifacts/material_fonts/MaterialIcons-Regular.otf',
    ]);
    await _loadFont('Onest', [
      for (final w in ['Regular', 'Medium', 'SemiBold', 'Bold'])
        'assets/fonts/Onest-$w.ttf',
    ]);
    await _loadFont('Geologica', [
      'assets/fonts/Geologica-Medium.ttf',
      'assets/fonts/Geologica-SemiBold.ttf',
    ]);
    await _loadFont('Roboto', [
      for (final w in ['Regular', 'Medium', 'Bold'])
        'assets/fonts/Roboto-$w.ttf',
    ]);
  });

  setUp(() {
    FlutterSecureStoragePlatform.instance = FakeSecureStoragePlatform();
  });

  for (final lang in ['en', 'ru', 'kk']) {
    for (final brightness in Brightness.values) {
      final theme = brightness.name;

      void shots(String name, Future<void> Function(WidgetTester t) body) {
        for (final size in const [Size(390, 844), Size(1440, 900)]) {
          testWidgets('$name $lang $theme ${size.width}', (t) async {
            setUserUiLocale(lang);
            addTearDown(() => setUserUiLocale(null));
            t.view.physicalSize = size;
            t.view.devicePixelRatio = 1;
            addTearDown(t.view.reset);
            await body(t);
          });
        }
      }

      shots('sign-in', (t) async {
        final controller = BootstrapController(
          client: FakeHttpGateway(),
          tokenStore: const TenantTokenStore(FlutterSecureStorage()),
          activeRealm: ActiveRealmHolder(),
          definitionCache: ActiveDefinitionCacheHolder(),
          pinnedFormCache: ActivePinnedFormCacheHolder(),
          cacheOpener: (_) async => InMemoryDefinitionCacheRepository(),
          pinnedFormCacheOpener: (_) async =>
              InMemoryPinnedFormCacheRepository(),
          appAuthAdapter: FakeAppAuthAdapter(),
        );
        await t.pumpWidget(
          ProviderScope(
            overrides: [
              bootstrapControllerProvider.overrideWith((ref) => controller),
            ],
            child: _app(brightness, home: const TenantSlugEntryScreen()),
          ),
        );
        await t.pumpAndSettle();
        await _shot(t, 'sign-in', lang, theme);
      });

      shots('home', (t) async {
        final repo = InMemoryDefinitionCacheRepository();
        await repo.putAll([
          DefinitionCacheEntry.fromDeltaItem({
            'id': 'd1',
            'version': 3,
            'name': 'Onboarding',
            'status': 'ACTIVE',
          }, type: kProcessDefinitionCacheType),
        ]);
        final controller = DefinitionHomeController(
          repository: repo,
          syncService: DefinitionSyncService(
            repository: repo,
            client: FakeHttpGateway(),
          ),
        );
        await controller.loadFromCache();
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
              definitionHomeControllerProvider.overrideWith(
                (ref) => controller,
              ),
              installedModulesProvider.overrideWithValue(const [
                InstalledModule(moduleId: 'stock', version: '1.0.0'),
                InstalledModule(moduleId: 'codes', version: '1.0.0'),
                InstalledModule(moduleId: 'maintenance', version: '1.0.0'),
              ]),
            ],
            child: _app(brightness, router: router),
          ),
        );
        await t.pumpAndSettle();
        await _shot(t, 'home', lang, theme);
      });

      shots('count list and sheet', (t) async {
        final gateway = FakePutCapableHttpGateway((c) {
          if (c.path.endsWith('/entities/query')) return {'items': <Object>[]};
          if (c.path.endsWith('/lines')) {
            return {'rows': <Object>[], 'next_cursor': null};
          }
          if (c.path.endsWith('/c1')) {
            return {'id': 'c1', 'status': 'counting', 'number': 'N-7'};
          }
          return {
            'rows': [
              {'id': 'c1', 'status': 'counting', 'number': 'N-7'},
              {'id': 'c2', 'status': 'counting', 'number': 'N-8'},
            ],
            'next_cursor': null,
          };
        });
        for (final (page, screen) in [
          ('count-list', const CountListScreen() as Widget),
          ('count-sheet', const CountDetailScreen(countId: 'c1')),
        ]) {
          await t.pumpWidget(
            ProviderScope(
              key: ValueKey(page),
              overrides: [
                scanSourceProvider.overrideWithValue(() => FakeScanSource()),
                counts.stockGatewayProvider.overrideWithValue(gateway),
                voiceSourceProvider.overrideWithValue(FakeVoiceSource()),
              ],
              child: _app(brightness, home: screen),
            ),
          );
          await t.pumpAndSettle();
          await _shot(t, page, lang, theme);
        }
      });

      shots('document form', (t) async {
        final gateway = FakeWriteGateway()
          ..on('POST', '/api/v1/entities/query', [
            {'items': <Object>[]},
          ]);
        final router = GoRouter(
          initialLocation: kStockHomePath,
          routes: stockRoutes(),
        );
        await t.pumpWidget(
          ProviderScope(
            overrides: [
              stockGatewayProvider.overrideWithValue(gateway),
              voiceSourceProvider.overrideWithValue(FakeVoiceSource()),
            ],
            child: _app(brightness, router: router),
          ),
        );
        await t.pumpAndSettle();
        await t.tap(find.byKey(const Key('stock-home-new-receipt')));
        await t.pumpAndSettle();
        await _shot(t, 'document-form', lang, theme);
      });

      shots('process instance', (t) async {
        const path = '/api/v1/instances/i1';
        final gateway = FakeHttpGateway()
          ..getResponses[path] = ScriptedResponse(
            data: {
              'instance_id': 'i1',
              'status': 'ACTIVE',
              'started_at': '2026-01-01T00:00:00Z',
            },
          )
          ..getResponses['$path/timeline'] = ScriptedResponse(
            data: {'items': <Object>[], 'next_cursor': null},
          );
        await t.pumpWidget(
          ProviderScope(
            overrides: [
              instanceDetailControllerProvider.overrideWith(
                (ref, id) =>
                    InstanceDetailController(client: gateway, instanceId: id),
              ),
            ],
            child: _app(
              brightness,
              home: const Scaffold(
                body: SafeArea(child: ProcessInstanceScreen(instanceId: 'i1')),
              ),
            ),
          ),
        );
        await t.pumpAndSettle();
        await _shot(t, 'process-instance', lang, theme);
      });

      shots('task', (t) async {
        final gateway = post.FakePostCapableHttpGateway()
          ..getResponses['/api/v1/tasks/t1'] = post.ScriptedResponse(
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
        await t.pumpWidget(
          ProviderScope(
            overrides: [
              taskDetailControllerProvider.overrideWith(
                (ref, id) => TaskDetailController(client: gateway, taskId: id),
              ),
            ],
            child: _app(
              brightness,
              home: const Scaffold(
                body: SafeArea(child: TaskDetailScreen(taskId: 't1')),
              ),
            ),
          ),
        );
        await t.pumpAndSettle();
        await _shot(t, 'task', lang, theme);
      });

      shots('error', (t) async {
        await t.pumpWidget(
          _app(
            brightness,
            home: buildErrorScreen(
              BootstrapFailureReason.networkUnavailable,
              onRetry: () {},
            ),
          ),
        );
        await t.pumpAndSettle();
        await _shot(t, 'error', lang, theme);
      });
    }
  }

  // T-5418: a list screen owes one wide frame of the list. The mobile tier has no side menu,
  // so the wide frame is the phone layout at the wide width.
  testWidgets('count list wide frame en light 2133', (t) async {
    setUserUiLocale('en');
    addTearDown(() => setUserUiLocale(null));
    t.view.physicalSize = const Size(2133, 900);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    final gateway = FakePutCapableHttpGateway((c) {
      if (c.path.endsWith('/entities/query')) return {'items': <Object>[]};
      if (c.path.endsWith('/lines')) {
        return {'rows': <Object>[], 'next_cursor': null};
      }
      return {
        'rows': [
          {'id': 'c1', 'status': 'counting', 'number': 'N-7'},
          {'id': 'c2', 'status': 'counting', 'number': 'N-8'},
        ],
        'next_cursor': null,
      };
    });
    await t.pumpWidget(
      ProviderScope(
        overrides: [
          scanSourceProvider.overrideWithValue(() => FakeScanSource()),
          counts.stockGatewayProvider.overrideWithValue(gateway),
          voiceSourceProvider.overrideWithValue(FakeVoiceSource()),
        ],
        child: _app(Brightness.light, home: const CountListScreen()),
      ),
    );
    await t.pumpAndSettle();
    expect(t.takeException(), isNull);
    await _shot(t, 'count-list', 'en', 'light');
  });
}
