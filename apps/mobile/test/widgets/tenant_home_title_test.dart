// T-5456: the title of the home screen is the name of the company, or
// "Letflow" when the server sends no name.
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:letflow/bootstrap/navigation_bootstrap.dart';
import 'package:letflow/definitions/definitions.dart';
import 'package:letflow/definitions/tenant_home_screen.dart';
import 'package:letflow/i18n/ui_locale.dart';

import '../support/fake_http_gateway.dart';
import '../support/load_test_catalogue.dart';

Future<void> _pump(
  WidgetTester t,
  FakeHttpGateway gateway,
) async {
  final repo = InMemoryDefinitionCacheRepository();
  final controller = DefinitionHomeController(
    repository: repo,
    syncService: DefinitionSyncService(repository: repo, client: gateway),
  );
  await controller.loadFromCache();
  await t.pumpWidget(
    ProviderScope(
      overrides: [
        homeGatewayProvider.overrideWithValue(gateway),
        definitionHomeControllerProvider.overrideWith((ref) => controller),
        installedModulesProvider.overrideWithValue(const []),
      ],
      child: const MaterialApp(home: TenantHomeScreen()),
    ),
  );
  await t.pumpAndSettle();
}

void main() {
  setUpAll(loadTestMessageCatalogue);
  tearDown(() => setUserUiLocale(null));

  testWidgets('the title is the name of the company', (t) async {
    setUserUiLocale('ru');
    final gateway = FakeHttpGateway()
      ..getResponses['/api/v1/me/memberships'] = ScriptedResponse(
        data: {
          'memberships': [
            {
              'tenant_id': 't1',
              'tenant_slug': 'known-co',
              'tenant_display_name': 'Acme Ltd',
            },
          ],
        },
      );
    await _pump(t, gateway);
    expect(t.takeException(), isNull);

    expect(
      t.widget<Text>(find.byKey(const Key('tenant-home-title'))).data,
      'Acme Ltd',
    );
  });

  testWidgets('the title is the app name when the company is not known', (
    t,
  ) async {
    setUserUiLocale('ru');
    final gateway = FakeHttpGateway()
      ..getResponses['/api/v1/me/memberships'] = ScriptedResponse(
        data: {
          'memberships': [
            {
              'tenant_id': 't1',
              'tenant_slug': 'known-co',
              'tenant_display_name': '',
            },
          ],
        },
      );
    await _pump(t, gateway);
    expect(t.takeException(), isNull);

    expect(
      t.widget<Text>(find.byKey(const Key('tenant-home-title'))).data,
      'Letflow',
    );
  });
}
