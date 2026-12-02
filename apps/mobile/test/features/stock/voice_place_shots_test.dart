// T-3551: 390 px pictures of the voice panel with the place choices (a long
// name included). Writes PNGs and STATE-TABLE.md to $TEAM_TASKDIR/shots.
import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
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
import 'fakes_voice.dart';

const _base = '/api/v1/modules/stock/voice';
final _key = GlobalKey();

void main() {
  setUpAll(() async {
    await loadTestMessageCatalogue();
    for (final w in ['Regular', 'Medium', 'Bold']) {
      final l = FontLoader('Roboto')
        ..addFont(
          File(
            'assets/fonts/Roboto-$w.ttf',
          ).readAsBytes().then((b) => ByteData.sublistView(b)),
        );
      await l.load();
    }
  });

  for (final lang in ['ru', 'en']) {
    testWidgets('place choices panel $lang', (t) async {
      setUserUiLocale(lang);
      addTearDown(() => setUserUiLocale(null));
      t.view.physicalSize = const Size(390, 1100);
      t.view.devicePixelRatio = 1;
      addTearDown(t.view.reset);
      final gw = FakeWriteGateway()
        ..on('POST', '$_base/draft', [
          {
            'kind': 'receipt',
            'items': <Object>[],
            'location': null,
            'quantity': null,
            'transcript': 'shelf',
          },
        ])
        ..on('POST', '$_base/transcribe', [
          {
            'transcript': 'shelf',
            'match': 'none',
            'candidates': [
              {'id': 'p1', 'code': 'A-1', 'name': 'Shelf one', 'score': 1},
              {'id': 'p2', 'code': 'B-2', 'name': 'Shelf two', 'score': 1},
              {
                'id': 'p3',
                'code': 'C-3',
                'name': 'Cold store, second floor, north wing, rack nine',
                'score': 1,
              },
            ],
          },
        ]);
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
              theme: ThemeData(fontFamily: 'Roboto'),
              home: Scaffold(
                body: SingleChildScrollView(
                  child: VoicePanel(
                    gateway: gw,
                    kind: 'receipt',
                    onDraft: (_) {},
                    tryApply: (_) async => null,
                  ),
                ),
              ),
            ),
          ),
        ),
      );
      await t.pumpAndSettle();
      await t.tap(find.byKey(const Key('stock-voice-button')));
      await t.pump();
      await t.tap(find.byKey(const Key('stock-voice-stop')));
      await t.pumpAndSettle();
      expect(find.byKey(const Key('stock-voice-place-p3')), findsOneWidget);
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
          '${dir.path}/panel-choices-$lang-light-390.png',
        ).writeAsBytesSync(data!.buffer.asUint8List());
      });
    });
  }
}
