/// `TenantHomeScreen` (design §8) — the definitions module's own
/// entry-point screen: lists the active tenant's cached definitions (type,
/// name/id, version), read from an already-resolved [DefinitionCacheEntry]
/// list. No definition renderer exists yet (REQ-426..428 build them); this
/// screen only lists identity, never a definition's rendered content.
///
/// Kept in its own file, separate from `definitions.dart` (design §1 item
/// 5), because it is UI (widgets + provider wiring), not storage/sync
/// logic.
library;

import 'dart:async' show unawaited;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:go_router/go_router.dart';

import '../api/api_client.dart' show HttpGateway;
import '../bootstrap/navigation_bootstrap.dart'
    show
        apiClientProvider,
        installedModulesProvider,
        isModuleInstalled,
        kCodesScanRoutePath,
        kStockHomeRoutePath,
        kMaintenanceOrdersRoutePath;
import '../i18n/i18n.dart';
import '../bootstrap/language_switcher.dart';
import '../offline/install_hint_card.dart';
import 'definitions.dart';

// ── §8.2 `DefinitionHomeController` ────────────────────────────────────────

/// Drives [TenantHomeScreen]'s content. `entries` is always already-resolved
/// data — never fetched inside a widget `build`/`initState` — so the screen
/// itself never needs a `FutureBuilder` (design §8.1: a `FutureBuilder`
/// inherently renders a `ConnectionState.waiting` frame, which would fail
/// the airplane-mode "no loading indicator at any frame" acceptance
/// criterion regardless of how briefly it is visible).
class DefinitionHomeController extends ChangeNotifier {
  DefinitionHomeController({
    required this.repository,
    required this.syncService,
  });

  final DefinitionCacheRepository repository;
  final DefinitionSyncService syncService;

  List<DefinitionCacheEntry> entries = const [];

  /// Loads [entries] from the cache, sorted by `(name, version)` ascending
  /// for a stable on-screen order (the repository interface's own ordering
  /// is unspecified). Must be awaited and completed **before**
  /// [TenantHomeScreen] is constructed/pushed.
  Future<void> loadFromCache() async {
    final loaded = await repository.listAvailable();
    loaded.sort((a, b) {
      final byName = a.name.compareTo(b.name);
      if (byName != 0) return byName;
      return a.version.compareTo(b.version);
    });
    entries = loaded;
    notifyListeners();
  }

  /// Runs [syncService.syncOnce] then reloads from cache — fire-and-forget
  /// from [TenantHomeScreen]'s post-first-frame hook, which is what makes
  /// this "background" (design §8.2). [syncOnce] never throws by its own
  /// contract, so the guard here is stated explicitly rather than assumed.
  Future<void> refreshInBackground() async {
    try {
      await syncService.syncOnce();
    } catch (_) {
      return;
    }
    await loadFromCache();
  }
}

// ── §8.3 The screen widget ─────────────────────────────────────────────────

class TenantHomeScreen extends ConsumerStatefulWidget {
  const TenantHomeScreen({super.key});

  @override
  ConsumerState<TenantHomeScreen> createState() => _TenantHomeScreenState();
}

class _TenantHomeScreenState extends ConsumerState<TenantHomeScreen> {
  bool _scheduledRefresh = false;

  /// The name of the company the app is signed in to (T-5456); null while
  /// it is not known, then the title of the screen is the app's own name.
  String? _companyName;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_scheduledRefresh) return;
    _scheduledRefresh = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      // Fire-and-forget — not awaited, no `setState`/spinner gating its
      // start (design §8.3).
      unawaited(
        ref.read(definitionHomeControllerProvider).refreshInBackground(),
      );
      unawaited(_loadCompanyName());
    });
  }

  /// Reads the name of the company: the first membership of the signed-in
  /// user is the tenant of this session (the bootstrap checks the same
  /// first entry). A membership that cannot be read leaves the title as
  /// the app's own name — it is never a failure of the screen.
  Future<void> _loadCompanyName() async {
    try {
      final response = await ref
          .read(homeGatewayProvider)
          .get('/api/v1/me/memberships');
      final data = response.data as Map<String, dynamic>;
      final memberships = data['memberships'];
      if (memberships is! List || memberships.isEmpty) return;
      final first = memberships.first;
      if (first is! Map) return;
      final name = first['tenant_display_name'];
      if (name is! String || name.isEmpty) return;
      if (!mounted) return;
      setState(() => _companyName = name);
    } on Object {
      return;
    }
  }

  @override
  Widget build(BuildContext context) {
    final controller = ref.watch(definitionHomeControllerProvider);
    final entries = controller.entries;
    final codesInstalled = isModuleInstalled(
      ref.watch(installedModulesProvider),
      'codes',
    );

    // The stock feature depends on `codes` (module_manifest.json), so its
    // entry is shown only when the installed list holds BOTH modules
    // (docs/assets/phone-flows.md §1 point 2). A tenant with `stock` alone
    // still gets the stock home and its entries, but the count screens set
    // the place through the codes resolver (`codes/resolve`), and such a
    // tenant has no codes to resolve.
    final stockInstalled =
        codesInstalled &&
        isModuleInstalled(ref.watch(installedModulesProvider), 'stock');

    final maintenanceInstalled = isModuleInstalled(
      ref.watch(installedModulesProvider),
      'maintenance',
    );

    return Scaffold(
      key: const Key('tenant-home-screen'),
      appBar: AppBar(
        title: Text(
          _companyName ?? tr('home.appBarTitle'),
          key: const Key('tenant-home-title'),
        ),
        actions: const [LanguageSwitcher(), SizedBox(width: 8)],
      ),
      // Deliberately no `CircularProgressIndicator`/`LinearProgressIndicator`
      // or any other loading-indicator widget anywhere in this build
      // method — not gated behind a flag, simply never constructed
      // (design §8.3).
      body: Column(
        children: [
          const InstallHintCard(),
          if (codesInstalled)
            ListTile(
              key: const Key('tenant-home-codes-entry'),
              leading: const Icon(Icons.qr_code_scanner),
              title: Text(tr('home.codes.scan')),
              onTap: () => context.go(kCodesScanRoutePath),
            ),
          if (stockInstalled)
            ListTile(
              key: const Key('tenant-home-stock-entry'),
              leading: const Icon(Icons.inventory_2_outlined),
              title: Text(tr('home.stock.entry')),
              onTap: () => context.go(kStockHomeRoutePath),
            ),
          if (maintenanceInstalled)
            ListTile(
              key: const Key('tenant-home-maintenance-entry'),
              leading: const Icon(Icons.build_outlined),
              title: Text(tr('home.maintenance.entry')),
              onTap: () => context.go(kMaintenanceOrdersRoutePath),
            ),
          Expanded(
            child: entries.isEmpty
                ? Center(
                    key: const Key('tenant-home-empty'),
                    child: Text(tr('home.emptyMessage')),
                  )
                : ListView.builder(
                    key: const Key('tenant-home-list'),
                    itemCount: entries.length,
                    itemBuilder: (context, index) {
                      final entry = entries[index];
                      final displayName = entry.name.isEmpty
                          ? entry.id
                          : entry.name;
                      return ListTile(
                        key: Key('tenant-home-entry-${entry.compositeKey}'),
                        title: Text(displayName),
                        subtitle: Text(
                          '${_typeLabel(entry.type)} · v${entry.version}',
                        ),
                      );
                    },
                  ),
          ),
        ],
      ),
    );
  }
}

// ── §8.4 Providers ──────────────────────────────────────────────────────────

/// The gateway the home screen reads the name of the company with (T-5456)
/// — the app's own API client; a test overrides it with a fake.
final homeGatewayProvider = Provider<HttpGateway>(
  (ref) => ref.watch(apiClientProvider),
);

final definitionCacheHolderProvider = Provider<ActiveDefinitionCacheHolder>((
  ref,
) {
  return ActiveDefinitionCacheHolder();
});

final definitionSyncServiceProvider = Provider<DefinitionSyncService>((ref) {
  final repo = ref.watch(definitionCacheHolderProvider).current;
  if (repo == null) {
    throw StateError(
      'definitionSyncServiceProvider read before ActiveDefinitionCacheHolder'
      '.openFor has run — this is a wiring bug, not a case this provider '
      'silently falls back for.',
    );
  }
  return DefinitionSyncService(
    repository: repo,
    client: ref.watch(apiClientProvider),
  );
});

final definitionHomeControllerProvider =
    ChangeNotifierProvider<DefinitionHomeController>((ref) {
      final repo = ref.watch(definitionCacheHolderProvider).current;
      if (repo == null) {
        throw StateError(
          'definitionHomeControllerProvider read before '
          'ActiveDefinitionCacheHolder.openFor has run.',
        );
      }
      return DefinitionHomeController(
        repository: repo,
        syncService: ref.watch(definitionSyncServiceProvider),
      );
    });

/// The word for a definition type; the cache holds process definitions only.
String _typeLabel(String type) => type == kProcessDefinitionCacheType
    ? tr('definitions.type.process')
    : tr('definitions.type.other');
