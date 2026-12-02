// Part 2b: the per-platform fix text of a refused microphone; "no
// microphone" keeps its own text and never says "not allowed".
import 'package:flutter_test/flutter_test.dart';
import 'package:letflow/features/stock/voice/voice_api.dart';
import 'package:letflow/features/stock/voice/voice_controller.dart';
import 'package:letflow/features/stock/voice/voice_source.dart';
import 'package:letflow/i18n/i18n.dart';
import 'package:letflow/offline/install_state.dart';

import '../../support/fake_write_gateway.dart';
import '../../support/load_test_catalogue.dart';
import 'fakes_voice.dart';

VoiceController _c(VoiceStart start, InstallPlatform p) => VoiceController(
  source: FakeVoiceSource(startResult: start),
  api: StockVoiceApi(FakeWriteGateway()),
  kind: 'receipt',
  onDraft: (_) {},
  lang: 'ru',
  platform: p,
);

void main() {
  const keys = {
    InstallPlatform.other: 'stock.voice.mic.denied.desktop',
    InstallPlatform.ios: 'stock.voice.mic.denied.ios',
    InstallPlatform.android: 'stock.voice.mic.denied.android',
  };

  for (final e in keys.entries) {
    test('denied on ${e.key.name} shows ${e.value}', () async {
      final c = _c(const VoicePermissionDenied(), e.key);
      await c.startRecording();
      expect(c.status, VoiceStatus.notAllowed);
      expect(c.messageKey, e.value);
    });

    test('unavailable on ${e.key.name} keeps its own text', () async {
      final c = _c(const VoiceUnavailable(), e.key);
      await c.startRecording();
      expect(c.status, VoiceStatus.problem);
      expect(c.messageKey, 'stock.voice.mic.unavailable');
    });
  }

  test('classifyPlatform: Windows Chrome is desktop, iPhone ios', () {
    expect(
      classifyPlatform('Mozilla/5.0 (Windows NT 10.0) Chrome/120 Edg/120', 0),
      InstallPlatform.other,
    );
    expect(
      classifyPlatform('Mozilla/5.0 (iPhone; CPU iPhone OS 17)', 5),
      InstallPlatform.ios,
    );
    expect(
      classifyPlatform('Mozilla/5.0 (Linux; Android 14)', 5),
      InstallPlatform.android,
    );
  });

  test('ru, en, kk texts exist; kk is marked as a machine draft', () async {
    await loadTestMessageCatalogue();
    for (final lang in ['ru', 'en', 'kk']) {
      for (final k in keys.values) {
        final t = appMessageCatalogue.message(k, uiLocale: lang);
        expect(t, isNot(k), reason: '$lang $k');
        expect(t.contains('not allowed'), isFalse);
        if (lang == 'kk') expect(t, contains('машина аудармасы'));
      }
    }
    final un = appMessageCatalogue.message(
      'stock.voice.mic.unavailable',
      uiLocale: 'en',
    );
    expect(un.toLowerCase().contains('not allowed'), isFalse);
  });
}
