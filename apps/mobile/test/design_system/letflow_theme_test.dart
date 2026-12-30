// T-5429: the theme's colour mapping, fonts, touch targets and contrast, light
// and dark, and the Kazakh letters in the bundled fonts.
import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:letflow/design_system/design_system.dart';

double _channel(double v) =>
    v <= 0.04045 ? v / 12.92 : math.pow((v + 0.055) / 1.055, 2.4).toDouble();

double _luminance(Color c) =>
    0.2126 * _channel(c.r) + 0.7152 * _channel(c.g) + 0.0722 * _channel(c.b);

double _contrast(Color a, Color b) {
  final x = _luminance(a);
  final y = _luminance(b);
  return (math.max(x, y) + 0.05) / (math.min(x, y) + 0.05);
}

/// The code points a TrueType file maps (cmap format 4, BMP).
Set<int> _codePoints(String path) {
  final bytes = File(path).readAsBytesSync();
  final data = ByteData.sublistView(bytes);
  final tables = data.getUint16(4);
  var cmap = -1;
  for (var i = 0; i < tables; i++) {
    final record = 12 + i * 16;
    if (String.fromCharCodes(bytes, record, record + 4) == 'cmap') {
      cmap = data.getUint32(record + 8);
    }
  }
  final found = <int>{};
  for (var i = 0; i < data.getUint16(cmap + 2); i++) {
    final sub = cmap + data.getUint32(cmap + 4 + i * 8 + 4);
    if (data.getUint16(sub) != 4) continue;
    final segments = data.getUint16(sub + 6) ~/ 2;
    for (var s = 0; s < segments; s++) {
      final end = data.getUint16(sub + 14 + s * 2);
      final start = data.getUint16(sub + 16 + segments * 2 + s * 2);
      for (var c = start; c <= end && c != 0xFFFF; c++) {
        found.add(c);
      }
    }
  }
  return found;
}

void main() {
  for (final brightness in Brightness.values) {
    final theme = letflowTheme(brightness);
    final c = brightness == Brightness.dark ? kLetflowDark : kLetflowLight;
    final s = theme.colorScheme;

    group(brightness.name, () {
      test('maps the web tokens', () {
        expect(theme.brightness, brightness);
        expect(theme.scaffoldBackgroundColor, c.paper);
        expect(theme.cardTheme.color, c.paperRaised);
        expect(s.onSurface, c.ink);
        expect(s.primary, c.current);
        expect(s.onPrimary, c.onCurrent);
        expect(s.outline, c.lineStrong);
        expect(s.error, c.danger);
        expect(s.tertiaryContainer, c.warningTint);
      });

      test('text is readable (4.5:1) and control borders show (3:1)', () {
        final text = <String, (Color, Color)>{
          'ink on paper': (s.onSurface, c.paper),
          'ink on card': (s.onSurface, c.paperRaised),
          'ink on sunken': (s.onSurface, c.paperSunken),
          'muted on paper': (s.onSurfaceVariant, c.paper),
          'muted on card': (s.onSurfaceVariant, c.paperRaised),
          'on main button': (s.onPrimary, s.primary),
          'text button on paper': (s.primary, c.paper),
          'text button on card': (s.primary, c.paperRaised),
          'error on paper': (s.error, c.paper),
          'error on card': (s.error, c.paperRaised),
          'on error': (s.onError, s.error),
          'warning on paper': (s.tertiary, c.paper),
          'on current tint': (s.onPrimaryContainer, s.primaryContainer),
          'on warning tint': (s.onTertiaryContainer, s.tertiaryContainer),
          'on danger tint': (s.onErrorContainer, s.errorContainer),
          'on snackbar': (s.onInverseSurface, s.inverseSurface),
          'snackbar action': (s.inversePrimary, s.inverseSurface),
        };
        for (final MapEntry(key: name, value: pair) in text.entries) {
          expect(
            _contrast(pair.$1, pair.$2),
            greaterThanOrEqualTo(4.5),
            reason: name,
          );
        }
        for (final ground in [c.paper, c.paperRaised]) {
          expect(_contrast(s.outline, ground), greaterThanOrEqualTo(3));
        }
      });

      test('Onest for text, Geologica for screen titles', () {
        expect(theme.textTheme.bodyMedium!.fontFamily, kLetflowFont);
        expect(theme.textTheme.labelLarge!.fontFamily, kLetflowFont);
        expect(theme.textTheme.titleLarge!.fontFamily, kLetflowDisplayFont);
      });

      testWidgets('a screen title is Geologica at title size', (tester) async {
        await tester.pumpWidget(
          MaterialApp(
            theme: theme,
            home: Scaffold(appBar: AppBar(title: const Text('Title'))),
          ),
        );
        final style = tester
            .renderObject<RenderParagraph>(find.text('Title'))
            .text
            .style!;
        expect(style.fontFamily, kLetflowDisplayFont);
        expect(style.fontSize, greaterThanOrEqualTo(20));
      });

      testWidgets('buttons are at least 48 px', (tester) async {
        await tester.pumpWidget(
          MaterialApp(
            theme: theme,
            home: Scaffold(
              body: Column(
                children: [
                  FilledButton(onPressed: () {}, child: const SizedBox()),
                  TextButton(onPressed: () {}, child: const SizedBox()),
                  OutlinedButton(onPressed: () {}, child: const SizedBox()),
                  IconButton(onPressed: () {}, icon: const Icon(Icons.close)),
                ],
              ),
            ),
          ),
        );
        for (final type in [
          FilledButton,
          TextButton,
          OutlinedButton,
          IconButton,
        ]) {
          final size = tester.getSize(find.byType(type));
          expect(size.width, greaterThanOrEqualTo(48), reason: '$type');
          expect(size.height, greaterThanOrEqualTo(48), reason: '$type');
        }
      });
    });
  }

  test('the bundled fonts have the Kazakh letters', () {
    const letters = 'ӘәҒғҚқҢңӨөҰұҮүҺһІі';
    final files = [
      for (final w in ['Regular', 'Medium', 'SemiBold', 'Bold']) 'Onest-$w',
      'Geologica-Medium',
      'Geologica-SemiBold',
    ];
    final pubspec = File('pubspec.yaml').readAsStringSync();
    for (final name in files) {
      expect(pubspec, contains('assets/fonts/$name.ttf'));
      final found = _codePoints('assets/fonts/$name.ttf');
      expect(
        [
          for (final r in letters.runes)
            if (!found.contains(r)) r,
        ],
        isEmpty,
        reason: name,
      );
    }
    for (final family in ['Onest', 'Geologica']) {
      expect(File('assets/fonts/OFL-$family.txt').existsSync(), isTrue);
    }
  });
}
