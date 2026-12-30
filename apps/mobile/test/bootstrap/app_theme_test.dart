// T-5429: the real LetflowApp (lib/app.dart) wires the Letflow theme, light and
// dark, following the phone.
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_secure_storage_platform_interface/flutter_secure_storage_platform_interface.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:letflow/api/api_client.dart';
import 'package:letflow/app.dart';
import 'package:letflow/auth/auth.dart';
import 'package:letflow/bootstrap/navigation_bootstrap.dart';
import 'package:letflow/definitions/definitions.dart';
import 'package:letflow/definitions/pinned_form_cache.dart';
import 'package:letflow/design_system/design_system.dart';

import '../support/fake_app_auth_adapter.dart';
import '../support/fake_http_gateway.dart';
import '../support/fake_secure_storage_platform.dart';
import '../support/load_test_catalogue.dart';

void main() {
  setUpAll(loadTestMessageCatalogue);
  setUp(() {
    FlutterSecureStoragePlatform.instance = FakeSecureStoragePlatform();
  });

  testWidgets('LetflowApp uses the Letflow theme, light and dark', (t) async {
    final controller = BootstrapController(
      client: FakeHttpGateway(),
      tokenStore: const TenantTokenStore(FlutterSecureStorage()),
      activeRealm: ActiveRealmHolder(),
      definitionCache: ActiveDefinitionCacheHolder(),
      pinnedFormCache: ActivePinnedFormCacheHolder(),
      cacheOpener: (_) async => InMemoryDefinitionCacheRepository(),
      pinnedFormCacheOpener: (_) async => InMemoryPinnedFormCacheRepository(),
      appAuthAdapter: FakeAppAuthAdapter(),
    );
    await t.pumpWidget(
      ProviderScope(
        overrides: [
          bootstrapControllerProvider.overrideWith((ref) => controller),
        ],
        child: const LetflowApp(),
      ),
    );
    await t.pump();

    final app = t.widget<MaterialApp>(find.byType(MaterialApp));
    expect(app.theme?.brightness, Brightness.light);
    expect(app.theme?.scaffoldBackgroundColor, kLetflowLight.paper);
    expect(app.darkTheme?.brightness, Brightness.dark);
    expect(app.darkTheme?.scaffoldBackgroundColor, kLetflowDark.paper);
    expect(app.themeMode, ThemeMode.system);
  });
}
