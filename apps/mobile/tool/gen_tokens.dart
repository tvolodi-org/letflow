// Generates lib/design_system/tokens.g.dart from the web design tokens
// (web/src/styles/tokens.css), so the phone app and the web share one set of
// colours and corners. Run from apps/mobile:
//
//     dart run tool/gen_tokens.dart
//
// test/design_system/tokens_in_step_test.dart fails when the committed file
// differs from what this produces. The company (tenant) colour is not read:
// `var(--tenant-x, #hex)` yields the #hex default.
import 'dart:io';

const String kWebTokensPath = '../../web/src/styles/tokens.css';
const String kGeneratedTokensPath = 'lib/design_system/tokens.g.dart';

const List<String> _colorTokens = [
  'paper',
  'paper-raised',
  'paper-sunken',
  'night',
  'line',
  'line-strong',
  'ink',
  'ink-muted',
  'on-night',
  'current',
  'on-current',
  'current-tint',
  'current-on-night',
  'focus',
  'info',
  'info-tint',
  'warning',
  'warning-tint',
  'success',
  'success-tint',
  'danger',
  'danger-tint',
  'scrim',
];

const List<String> _radiusTokens = ['radius-sm', 'radius-md', 'radius-lg'];

String _camel(String token) =>
    token.replaceAllMapped(RegExp(r'-(\w)'), (m) => m[1]!.toUpperCase());

/// The declarations of the first top-level rule whose selector is [selector].
Map<String, String> _block(String css, String selector) {
  final rule = RegExp(
    '^${RegExp.escape(selector)} \\{(.*?)^\\}',
    multiLine: true,
    dotAll: true,
  ).firstMatch(css);
  if (rule == null) throw FormatException('no rule "$selector" in tokens.css');
  return {
    for (final m in RegExp(r'--([\w-]+):\s*([^;]+);').allMatches(rule[1]!))
      m[1]!: m[2]!.trim(),
  };
}

/// A CSS colour (`#rrggbb`, `rgba()`, or a `var()` with such a fallback) as a
/// Dart `0xAARRGGBB` literal.
String _argb(String value) {
  final fallback = RegExp(r'^var\([^,]+,\s*(.+)\)$').firstMatch(value);
  final v = fallback == null ? value : fallback[1]!.trim();
  final hex = RegExp(r'^#([0-9a-fA-F]{6})$').firstMatch(v);
  if (hex != null) return '0xFF${hex[1]!.toUpperCase()}';
  final rgba = RegExp(
    r'^rgba\((\d+),\s*(\d+),\s*(\d+),\s*([\d.]+)\)$',
  ).firstMatch(v);
  if (rgba == null) throw FormatException('unsupported colour "$value"');
  final channels = [
    (double.parse(rgba[4]!) * 255).round(),
    for (var i = 1; i <= 3; i++) int.parse(rgba[i]!),
  ];
  final digits = channels
      .map((c) => c.toRadixString(16).padLeft(2, '0').toUpperCase())
      .join();
  return '0x$digits';
}

/// The whole generated Dart file for the given tokens.css text.
String generateTokens(String css) {
  final text = css.replaceAll('\r\n', '\n');
  final light = _block(text, ':root, [data-theme="light"]');
  final dark = _block(text, '[data-theme="dark"]');
  final shared = _block(text, ':root');
  final out = StringBuffer()
    ..writeln(
      '// GENERATED from web/src/styles/tokens.css by tool/gen_tokens.dart.',
    )
    ..writeln('// Do not edit.')
    ..writeln("import 'dart:ui' show Color;")
    ..writeln()
    ..writeln('/// The colour tokens of one theme.')
    ..writeln('class LetflowColors {')
    ..writeln('  const LetflowColors({');
  for (final t in _colorTokens) {
    out.writeln('    required this.${_camel(t)},');
  }
  out
    ..writeln('  });')
    ..writeln();
  for (final t in _colorTokens) {
    out.writeln('  final Color ${_camel(t)};');
  }
  out.writeln('}');
  for (final (name, values) in [
    ('kLetflowLight', light),
    ('kLetflowDark', dark),
  ]) {
    out
      ..writeln()
      ..writeln('const LetflowColors $name = LetflowColors(');
    for (final t in _colorTokens) {
      final value = values[t];
      if (value == null) throw FormatException('no --$t in $name');
      out.writeln('  ${_camel(t)}: Color(${_argb(value)}),');
    }
    out.writeln(');');
  }
  out.writeln();
  for (final t in _radiusTokens) {
    final px = shared[t]!.replaceAll('px', '');
    final name = _camel(t);
    out.writeln(
      'const double k${name[0].toUpperCase()}${name.substring(1)} = $px;',
    );
  }
  return out.toString();
}

void main() {
  File(
    kGeneratedTokensPath,
  ).writeAsStringSync(generateTokens(File(kWebTokensPath).readAsStringSync()));
}
