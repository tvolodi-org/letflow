// The voice language chooser is one compact row that never wraps. A real font
// (the Roboto of the Flutter SDK) so that widths are the ones a phone shows;
// its own file because a loaded font stays loaded for the whole test file.
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:letflow/auth/auth.dart';
import 'package:letflow/auth/kv_store.dart';
import 'package:letflow/bootstrap/navigation_bootstrap.dart'
    show tenantTokenStoreProvider;
import 'package:letflow/features/stock/voice/voice_panel.dart';
import 'package:letflow/features/stock/voice/voice_source.dart';
import 'package:letflow/i18n/i18n.dart';

import '../../support/fake_write_gateway.dart';
import '../../support/load_test_catalogue.dart';
import 'fakes_voice.dart';

Future<void> _loadRoboto() async {
  final root = Platform.environment['FLUTTER_ROOT']!;
  final loader = FontLoader('Roboto');
  for (final weight in ['Regular', 'Medium']) {
    final file = File(
      '$root/bin/cache/artifacts/material_fonts/Roboto-$weight.ttf',
    );
    loader.addFont(file.readAsBytes().then(ByteData.sublistView));
  }
  await loader.load();
}

void main() {
  setUpAll(() async {
    await loadTestMessageCatalogue();
    await _loadRoboto();
  });

  for (final width in [320.0, 390.0, 1920.0]) {
    for (final ui in ['ru', 'kk', 'en']) {
      testWidgets('the language chooser is one row at $width px in $ui', (
        tester,
      ) async {
        tester.view.physicalSize = Size(width, 2000);
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.reset);
        // `tr` without a locale follows the user's choice.
        setUserUiLocale(ui);
        addTearDown(() => userUiLocale.value = null);
        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              voiceSourceProvider.overrideWithValue(FakeVoiceSource()),
              voiceUiLocaleProvider.overrideWithValue(ui),
              tenantTokenStoreProvider.overrideWithValue(
                TenantTokenStore.withBackends(
                  tokens: MemoryKv(),
                  pointer: MemoryKv(),
                ),
              ),
            ],
            child: MaterialApp(
              theme: ThemeData(platform: TargetPlatform.android),
              // The same side padding as the document form around the panel.
              home: Scaffold(
                body: ListView(
                  padding: const EdgeInsets.all(16),
                  children: [
                    VoicePanel(
                      gateway: FakeWriteGateway(),
                      kind: 'receipt',
                      onDraft: (_) {},
                    ),
                  ],
                ),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        final ru = find.byKey(const Key('stock-voice-lang-ru'));
        final kk = find.byKey(const Key('stock-voice-lang-kk'));
        expect(tester.takeException(), isNull);
        expect(tester.getCenter(ru).dy, tester.getCenter(kk).dy);
        // Both names are shown whole, on one line each.
        for (final lang in ['ru', 'kk']) {
          final name = find.text(tr('stock.voice.lang.$lang'));
          expect(name, findsOneWidget);
          final text = tester.renderObject<RenderParagraph>(
            find.descendant(of: name, matching: find.byType(RichText)),
          );
          expect(text.didExceedMaxLines, isFalse);
          expect(
            text.size.width,
            greaterThanOrEqualTo(
              text.getMaxIntrinsicWidth(double.infinity).floorToDouble(),
            ),
          );
        }
        // One segmented control, compact also on a wide screen.
        final control = find.byKey(const Key('stock-voice-lang'));
        expect(control, findsOneWidget);
        expect(tester.getSize(control).width, lessThanOrEqualTo(320 - 56));
      });
    }
  }
}
