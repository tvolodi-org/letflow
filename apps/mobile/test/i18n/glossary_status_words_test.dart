// T-5429: one glossary, one word per term (the product's docs/glossary-ui.md).
// The phone reads the platform's own status words (web/src/i18n/glossary.ts), so
// the app and the web never show one status in two ways. Fails when the web's
// glossary changes and the mobile catalogue is not taken from it again.
//
// The English cells of the glossary are the platform's tokens (ACTIVE, DRAFT, ...)
// and the app keeps its own sentence case; the Russian and Kazakh cells are the
// words, so those are the ones compared here.
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

const String kWebGlossaryPath = '../../web/src/i18n/glossary.ts';

/// `'status.active': { en: 'ACTIVE', ru: 'Активно', kk: 'Белсенді' },`
final RegExp _entry = RegExp(r"'status\.([a-zA-Z]+)'\s*:\s*\{([^}]*)\}");

/// The mobile key -> the platform's glossary key (the part after `status.`).
const Map<String, String> _appToGlossary = {
  'process.instance.status.active': 'active',
  'process.instance.status.completed': 'completed',
  'process.instance.status.cancelled': 'cancelled',
  'process.instance.status.error': 'error',
  'task.status.pending': 'pending',
  'task.status.completed': 'completed',
  'task.status.cancelled': 'cancelled',
};

Map<String, Map<String, String>> _webGlossary() {
  final text = File(kWebGlossaryPath).readAsStringSync().replaceAll('\r\n', '\n');
  final out = <String, Map<String, String>>{};
  for (final m in _entry.allMatches(text)) {
    final body = m.group(2)!;
    final ru = RegExp(r"ru:\s*'([^']*)'").firstMatch(body)?.group(1);
    final kk = RegExp(r"kk:\s*'([^']*)'").firstMatch(body)?.group(1);
    if (ru == null || kk == null) continue;
    out[m.group(1)!] = {'ru': ru, 'kk': kk};
  }
  return out;
}

String _arbValue(String locale, String key) {
  final file = File('lib/i18n/l10n/app_$locale.arb');
  expect(file.existsSync(), isTrue, reason: 'the catalogue $file is missing');
  for (final line in file.readAsLinesSync()) {
    final text = line.trim();
    if (!text.startsWith('"$key":')) continue;
    final open = text.indexOf('"', text.indexOf(':') + 1);
    final close = text.lastIndexOf('"');
    return text.substring(open + 1, close);
  }
  fail('the key "$key" is not in app_$locale.arb');
}

void main() {
  test('the phone takes the platform status words, not words of its own', () {
    final glossary = _webGlossary();
    expect(glossary, isNotEmpty, reason: 'the web glossary was not read');
    for (final entry in _appToGlossary.entries) {
      final word = glossary[entry.value];
      expect(
        word,
        isNotNull,
        reason: 'the web glossary has no status.${entry.value} '
            '(web/src/i18n/glossary.ts)',
      );
      expect(
        _arbValue('ru', entry.key),
        word!['ru'],
        reason: '${entry.key} (ru): the platform word is "${word['ru']}"',
      );
      expect(
        _arbValue('kk', entry.key),
        word['kk'],
        reason: '${entry.key} (kk): the platform word is "${word['kk']}"',
      );
    }
  });
}
