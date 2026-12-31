// T-5429: 390 and 1440 px pictures of the app in its theme (sign-in, home, count list,
// count sheet, a document form, a process instance, a task, an error), en/ru/kk, light/dark. Writes PNGs
// to $TEAM_TASKDIR/shots (system temp when unset).
import 'package:flutter/material.dart';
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
import '../support/theme_shots.dart';

/// The picture of the screen, in the app's own theme (T-5456: the shared
/// wrapper of every picture test of the app).
Future<void> _shot(
  WidgetTester t,
  String page,
  String lang,
  String theme,
) async {
  final locale = lang == 'en' ? '' : '-$lang';
  await takeShot(
    t,
    'app-$page$locale-$theme-${t.view.physicalSize.width.round()}.png',
  );
}

void main() {
  setUpAll(() async {
    await loadTestMessageCatalogue();
    await loadLetflowFonts();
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
            child: shotApp(brightness, home: const TenantSlugEntryScreen()),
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
            child: shotApp(brightness, router: router),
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
              child: shotApp(brightness, home: screen),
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
            child: shotApp(brightness, router: router),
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
              'definition_id': 'd1',
              'status': 'ACTIVE',
              'started_at': '2026-01-01T00:00:00Z',
            },
          )
          ..getResponses['$path/timeline'] = ScriptedResponse(
            data: {
              'items': [
                {
                  'event_id': 'ev-1',
                  'event_type': 'NODE_ENTERED',
                  'node_id': 'review',
                  'timestamp': '2026-01-01T00:00:00Z',
                },
              ],
              'next_cursor': null,
            },
          )
          ..getResponses['/api/v1/definitions/d1'] = ScriptedResponse(
            data: {
              'id': 'd1',
              'name': 'Onboarding',
              'graph': {
                'nodes': [
                  {'id': 'review', 'label': 'Review order'},
                ],
              },
            },
          );
        await t.pumpWidget(
          ProviderScope(
            overrides: [
              instanceDetailControllerProvider.overrideWith(
                (ref, id) =>
                    InstanceDetailController(client: gateway, instanceId: id),
              ),
            ],
            child: shotApp(
              brightness,
              home: const ProcessInstanceScreen(instanceId: 'i1'),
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
            child: shotApp(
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
          shotApp(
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
        child: shotApp(Brightness.light, home: const CountListScreen()),
      ),
    );
    await t.pumpAndSettle();
    expect(t.takeException(), isNull);
    await _shot(t, 'count-list', 'en', 'light');
  });
}
