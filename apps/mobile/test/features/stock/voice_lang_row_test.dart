// D-254: one GUI language, tools outside the voice panel, stable form state.
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:letflow/auth/auth.dart';
import 'package:letflow/auth/kv_store.dart';
import 'package:letflow/bootstrap/navigation_bootstrap.dart'
    show tenantTokenStoreProvider;
import 'package:letflow/features/stock/documents/documents_providers.dart';
import 'package:letflow/features/stock/stock.dart';
import 'package:letflow/features/stock/stock_bars.dart';
import 'package:letflow/features/stock/stock_providers.dart' as counts;
import 'package:letflow/features/stock/voice/voice_source.dart';
import 'package:letflow/i18n/i18n.dart';
import '../../support/fake_write_gateway.dart';
import '../../support/fake_put_capable_http_gateway.dart' as put;
import '../../support/load_test_catalogue.dart';
import 'fakes_voice.dart';

void main() {
  setUpAll(() async {
    await loadTestMessageCatalogue();
    await (FontLoader(
      'Roboto',
    )..addFont(rootBundle.load('assets/fonts/Roboto-Regular.ttf'))).load();
  });
  for (final path in [
    '/stock',
    '/stock/counts',
    '/stock/counts/c1',
    '/stock/documents',
    '/stock/documents/new/receipt',
  ]) {
    testWidgets('bars and retained language on $path', (t) async {
      t.view.physicalSize = const Size(390, 1800);
      t.view.devicePixelRatio = 1;
      addTearDown(t.view.reset);
      setUserUiLocale('ru');
      addTearDown(() => setUserUiLocale(null));
      final prefs = MemoryKv();
      final gateway = FakeWriteGateway()
        ..on('GET', '/api/v1/modules/stock/documents', [
          {'items': <Object>[]},
        ])
        ..on('POST', '/api/v1/entities/query', [
          {'items': <Object>[]},
        ]);
      final router = GoRouter(initialLocation: path, routes: stockRoutes());
      addTearDown(router.dispose);
      await t.pumpWidget(
        ProviderScope(
          overrides: [
            stockTrainingProvider.overrideWith((ref) => true),
            stockGatewayProvider.overrideWithValue(gateway),
            counts.stockGatewayProvider.overrideWithValue(
              put.FakePutCapableHttpGateway(
                (c) => c.path.endsWith('/c1')
                    ? {'id': 'c1', 'status': 'counting'}
                    : {'rows': <Object>[], 'next_cursor': null},
              ),
            ),
            lastChoicesProvider.overrideWithValue(MemoryKv()),
            voiceSourceProvider.overrideWithValue(FakeVoiceSource()),
            tenantTokenStoreProvider.overrideWithValue(
              TenantTokenStore.withBackends(tokens: MemoryKv(), pointer: prefs),
            ),
          ],
          child: MaterialApp.router(routerConfig: router),
        ),
      );
      await t.pumpAndSettle();
      // T-5508: one title bar; the switch and the language on the home only.
      final home = path == '/stock' ? findsOneWidget : findsNothing;
      expect(find.byKey(const Key('stock-back')), findsOneWidget);
      expect(find.byKey(const Key('stock-voice-help-button')), findsOneWidget);
      expect(find.byKey(const Key('stock-practice-notice')), findsOneWidget);
      expect(find.byKey(const Key('stock-practice-off')), findsOneWidget);
      expect(find.byKey(const Key('stock-tools-bar')), home);
      expect(find.byKey(const Key('language-switcher')), home);
      expect(find.byKey(const Key('stock-voice-training')), home);
      if (path == '/stock/documents') {
        await t.tap(find.byKey(const Key('stock-doc-new')));
        await t.pumpAndSettle();
        expect(
          find.descendant(
            of: find.byType(BottomSheet),
            matching: find.byKey(const Key('stock-tools-bar')),
          ),
          findsNothing,
        );
        await t.tapAt(const Offset(10, 10));
        await t.pumpAndSettle();
      }
      await t.tap(find.byKey(const Key('stock-practice-off')));
      await t.pumpAndSettle();
      expect(find.byKey(const Key('stock-practice-notice')), findsNothing);
      if (!path.contains('/new/')) return;
      final form = find.byKey(const Key('stock-doc-form-screen'));
      final state = t.element(form);
      final note = find.byKey(const Key('stock-doc-field-note'));
      await t.ensureVisible(note);
      await t.enterText(note, 'keep my draft');
      // The switcher stands on the home; the same call it makes.
      setUserUiLocale('kk');
      await t.pumpAndSettle();
      expect(router.routeInformationProvider.value.uri.path, path);
      expect(t.element(form), same(state));
      expect(find.text('keep my draft'), findsOneWidget);
      expect(
        find.text(tr('stock.doc.kind.receipt', uiLocale: 'kk')),
        findsOneWidget,
      );
      expect(find.byKey(const Key('stock-voice-lang')), findsNothing);
      await t.ensureVisible(find.byKey(const Key('stock-voice-options')));
      await t.tap(find.byKey(const Key('stock-voice-options')));
      await t.pumpAndSettle();
      expect(find.byKey(const Key('stock-voice-kk-draft')), findsOneWidget);
      expect(t.takeException(), isNull);
    });
  }
}
