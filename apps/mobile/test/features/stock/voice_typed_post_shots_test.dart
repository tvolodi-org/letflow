// T-5645: 390 px pictures of the voice panel with the answer to a TYPED post
// command (the wording that says what the phone does). Writes PNGs to
// $TEAM_TASKDIR/shots.
import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:letflow/design_system/design_system.dart';
import 'package:letflow/auth/auth.dart';
import 'package:letflow/auth/kv_store.dart';
import 'package:letflow/auth/web_pointer_kv.dart';
import 'package:letflow/bootstrap/navigation_bootstrap.dart'
    show tenantTokenStoreProvider;
import 'package:letflow/features/stock/voice/voice_panel.dart';
import 'package:letflow/features/stock/voice/voice_source.dart';
import 'package:letflow/i18n/ui_locale.dart';

import '../../support/fake_write_gateway.dart';
import '../../support/keep_signed_in_harness.dart' show MapStorage;
import '../../support/load_test_catalogue.dart';
import '../../support/theme_shots.dart';
import 'fakes_voice.dart';

const _base = '/api/v1/modules/stock/voice';
final _key = GlobalKey();

Map<String, Object?> _postAnswer() => {
  'kind': 'unknown',
  'items': <Object>[],
  'transcript': 'проведи документ',
  'command': 'post',
};

void main() {
  setUpAll(() async {
    await loadTestMessageCatalogue();
    await loadLetflowFonts();
  });

  for (final lang in ['ru', 'kk', 'en']) {
    testWidgets('the answer to a typed post command $lang', (t) async {
      setUserUiLocale(lang);
      addTearDown(() => setUserUiLocale(null));
      t.view.physicalSize = const Size(390, 1100);
      t.view.devicePixelRatio = 1;
      addTearDown(t.view.reset);
      final gw = FakeWriteGateway()
        ..on('POST', '$_base/draft-text', [_postAnswer()]);
      await t.pumpWidget(
        ProviderScope(
          overrides: [
            voiceSourceProvider.overrideWithValue(FakeVoiceSource()),
            voiceUiLocaleProvider.overrideWithValue(lang),
            tenantTokenStoreProvider.overrideWithValue(
              TenantTokenStore.withBackends(
                tokens: MemoryKv(),
                pointer: WebPointerKv(MapStorage()),
              ),
            ),
          ],
          child: RepaintBoundary(
            key: _key,
            child: MaterialApp(
              debugShowCheckedModeBanner: false,
              theme: letflowTheme(Brightness.light),
              home: Scaffold(
                body: SingleChildScrollView(
                  child: VoicePanel(
                    gateway: gw,
                    kind: 'receipt',
                    onDraft: (_) {},
                    tryApply: (_) async => null,
                    onPostCommand: (_, _) {},
                  ),
                ),
              ),
            ),
          ),
        ),
      );
      await t.pumpAndSettle();
      // The typed phrase: the server recognises it, no confirmation opens and
      // the status line says that nothing was posted. The panel starts
      // collapsed, so the field of the typed phrase is behind the Options.
      await t.tap(find.byKey(const Key('stock-voice-options')));
      await t.pumpAndSettle();
      await t.enterText(find.byKey(const Key('stock-voice-text')), 'проведи документ');
      await t.pump(); // the send button is enabled by the text of the field
      await t.tap(find.byKey(const Key('stock-voice-text-send')));
      await t.pumpAndSettle();
      expect(find.byKey(const Key('stock-voice-message')), findsOneWidget);

      expect(
        find.textContaining(
          {'ru': 'Ничего не проведено', 'kk': 'Ештеңе өткізілмеді', 'en': 'Nothing posted'}[lang]!,
        ),
        findsOneWidget,
        reason: 'the status line says that nothing was posted',
      );
      expect(t.takeException(), isNull);
      final dir = Directory(
        '${Platform.environment['TEAM_TASKDIR'] ?? Directory.systemTemp.path}/shots',
      )..createSync(recursive: true);
      await t.runAsync(() async {
        final b =
            _key.currentContext!.findRenderObject()! as RenderRepaintBoundary;
        final img = await b.toImage(pixelRatio: 1);
        final data = await img.toByteData(format: ui.ImageByteFormat.png);
        File(
          '${dir.path}/panel-typed-post-$lang-light-390.png',
        ).writeAsBytesSync(data!.buffer.asUint8List());
      });
    });
  }
}
