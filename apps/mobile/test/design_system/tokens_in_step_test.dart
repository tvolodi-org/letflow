// T-5429: the phone's colours are the web's. Fails when
// web/src/styles/tokens.css changes and lib/design_system/tokens.g.dart is not
// generated again (`dart run tool/gen_tokens.dart`), and when a screen writes
// a colour of its own.
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

import '../../tool/gen_tokens.dart';

String _read(String path) =>
    File(path).readAsStringSync().replaceAll('\r\n', '\n');

final RegExp _ownColour = RegExp(
  r'\bColors\.(?!transparent\b)|\bColor(\.from\w+)?\(|\bColor\.fromARGB\b',
);

void main() {
  test('the committed tokens are what the web tokens generate', () {
    expect(
      _read(kGeneratedTokensPath),
      generateTokens(_read(kWebTokensPath)),
      reason: 'run: dart run tool/gen_tokens.dart (from apps/mobile)',
    );
  });

  test('a changed web colour changes the output, in its own theme only', () {
    final css = _read(kWebTokensPath);
    final changed = css.replaceFirst('--paper: #f3efe6;', '--paper: #010203;');
    expect(changed, isNot(css));
    final out = generateTokens(changed);
    expect(out, isNot(generateTokens(css)));
    final dark = out.substring(out.indexOf('kLetflowDark ='));
    expect(dark, isNot(contains('0xFF010203')));
  });

  test('no colour is written in a screen', () {
    final offenders = [
      for (final file in Directory('lib').listSync(recursive: true))
        if (file is File &&
            file.path.endsWith('.dart') &&
            !file.path.replaceAll('\\', '/').startsWith('lib/design_system/'))
          for (final line in file.readAsLinesSync())
            if (_ownColour.hasMatch(line)) '${file.path}: ${line.trim()}',
    ];
    expect(offenders, isEmpty);
  });
}
