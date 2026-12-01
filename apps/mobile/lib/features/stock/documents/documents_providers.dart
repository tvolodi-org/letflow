import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:sembast/sembast.dart';

import '../../../api/api_client.dart' show WriteCapableHttpGateway;
import '../../../auth/kv_store.dart';
import '../../../bootstrap/navigation_bootstrap.dart' show apiClientProvider;
import '../../../definitions/sembast_platform.dart';

/// The gateway the document screens use: the app's one [ApiClient]. Tests
/// override it with a fake gateway.
final Provider<WriteCapableHttpGateway> stockGatewayProvider =
    Provider<WriteCapableHttpGateway>((ref) => ref.watch(apiClientProvider));

/// Last chosen record ids per user; its own file, so sign-out keeps them.
final Provider<KvStore> lastChoicesProvider = Provider((_) => _ChoiceKv());

class _ChoiceKv implements KvStore {
  static final _store = StoreRef<String, String>('stock_choices');
  late final Future<Database> _db = () async {
    final path = await productionDbPath('letflow_stock_choices');
    return (await productionDatabaseFactory()).openDatabase(path);
  }();

  @override
  Future<String?> read(String key) async => _store.record(key).get(await _db);
  @override
  Future<void> write(String key, String value) async =>
      _store.record(key).put(await _db, value);
  @override
  Future<void> delete(String key) async => _store.record(key).delete(await _db);
}
