// D3s: every stock key exists, non-empty, in en, ru and kk, and the stock
// home renders its texts in Russian and in Kazakh.
import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:letflow/features/stock/stock_home_screen.dart';
import 'package:letflow/i18n/ui_locale.dart';

import '../../support/load_test_catalogue.dart';

void main() {
  setUpAll(loadTestMessageCatalogue);

  test('S2a: stock keys are present and non-empty in en/ru/kk', () {
    final catalogues = {
      for (final l in ['en', 'ru', 'kk'])
        l:
            jsonDecode(File('lib/i18n/l10n/app_$l.arb').readAsStringSync())
                as Map<String, dynamic>,
    };
    bool isStock(String k) =>
        k.startsWith('stock.') || k.startsWith('home.stock.');
    final keys = catalogues['en']!.keys.where(isStock).toSet();
    expect(keys.length, greaterThanOrEqualTo(3));
    for (final l in catalogues.keys) {
      expect(catalogues[l]!.keys.where(isStock).toSet(), keys, reason: l);
      for (final k in keys) {
        final v = catalogues[l]![k];
        expect(v is String && v.isNotEmpty, isTrue, reason: '$l:$k');
      }
    }
  });

  for (final lang in ['ru', 'kk']) {
    testWidgets('S2b: the stock home renders its $lang texts', (tester) async {
      setUserUiLocale(lang);
      addTearDown(() => setUserUiLocale(null));

      final arb =
          jsonDecode(File('lib/i18n/l10n/app_$lang.arb').readAsStringSync())
              as Map<String, dynamic>;

      await tester.pumpWidget(
        const ProviderScope(child: MaterialApp(home: StockHomeScreen())),
      );

      // The texts of the screen are the ones of the catalogue of this
      // language, read from the catalogue itself, so the test cannot drift
      // from the ARB.
      expect(find.text(arb['stock.home.title'] as String), findsOneWidget);
      expect(find.text(arb['stock.counts.title'] as String), findsOneWidget);
      expect(find.text(arb['stock.home.documents'] as String), findsOneWidget);
      expect(find.text(arb['stock.home.empty'] as String), findsOneWidget);

      // The English texts are gone: the locale really took effect.
      expect(
        find.text('Nothing here yet. Counts and movements will appear here.'),
        findsNothing,
      );
      expect(find.text('Stock documents'), findsNothing);
    });
  }
}
