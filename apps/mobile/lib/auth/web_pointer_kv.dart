/// Persistent (browser) store for the non-secret last-active-tenant pointer
/// (PWA M2, D-112) and the language choices. It refuses every other key, so it
/// cannot hold credentials even by mistake; a source-scan guard
/// (`test/guards/`, storage boundary) keeps this file
/// free of anything credential-related.
library;

import 'kv_store.dart';

/// The one key this store accepts.
const String kWebPointerKey = 'letflow.last_active_tenant';

/// The second key: the language the user picked (`en`, `ru` or `kk`). A
/// display preference, not a credential.
const String kUiLocalePrefKey = 'letflow.ui_locale';

/// The third key: the language of spoken phrases (`ru` or `kk`).
const String kVoiceLangPrefKey = 'letflow.voice_lang';

/// The fourth key: the voice mode (`toggle` or `hold`).
const String kVoiceModePrefKey = 'letflow.voice_mode';

/// The fifth key: the pause that ends a phrase, in milliseconds.
const String kVoicePausePrefKey = 'letflow.voice_pause';

const Set<String> _allowedKeys = {
  kVoicePausePrefKey,
  kVoiceModePrefKey,
  kWebPointerKey,
  kUiLocalePrefKey,
  kVoiceLangPrefKey,
};

class WebPointerKv implements KvStore {
  WebPointerKv(this._storage);

  final StringStorage _storage;

  String _check(String key) {
    if (!_allowedKeys.contains(key)) {
      throw ArgumentError.value(
        key,
        'key',
        'only the tenant pointer and the language choices are allowed',
      );
    }
    return key;
  }

  @override
  Future<String?> read(String key) async => _storage.getItem(_check(key));

  @override
  Future<void> write(String key, String value) async {
    _storage.setItem(_check(key), value);
  }

  @override
  Future<void> delete(String key) async {
    _storage.removeItem(_check(key));
  }
}
