// T-3582: 390 px pictures of the post confirmation page, every state, ru/en,
// light/dark. Writes PNGs and STATE-TABLE.md to $TEAM_TASKDIR/shots.
import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:letflow/api/api_client.dart';
import 'package:letflow/features/stock/voice/post_voice_controller.dart';
import 'package:letflow/features/stock/voice/post_voice_page.dart';
import 'package:letflow/features/stock/voice/voice_api.dart';
import 'package:letflow/i18n/ui_locale.dart';

import '../../support/load_test_catalogue.dart';
import 'fakes_voice.dart';

final _key = GlobalKey();

const _states = <String, (PostVoiceState, String)>{
  'checking': (PostVoiceState.checking, 'stock.voice.post.checking'),
  'reading': (PostVoiceState.reading, 'stock.voice.post.reading'),
  'listening': (PostVoiceState.listening, 'stock.voice.post.listening'),
  'sending': (PostVoiceState.sending, 'stock.voice.post.sending'),
  'done': (PostVoiceState.done, 'stock.voice.post.posted'),
  'cancelled': (PostVoiceState.cancelled, 'stock.voice.post.cancelled'),
  'novoice': (PostVoiceState.listening, 'stock.voice.post.listening'),
  'practice': (PostVoiceState.done, 'stock.voice.post.practiceDone'),
  'failed': (PostVoiceState.failed, 'stock.voice.post.unknown'),
};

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
    for (final dark in [false, true]) {
      testWidgets('post page states $lang dark=$dark', (t) async {
        setUserUiLocale(lang);
        addTearDown(() => setUserUiLocale(null));
        t.view.physicalSize = const Size(390, 780);
        t.view.devicePixelRatio = 1;
        addTearDown(t.view.reset);
        final dir = Directory(
          '${Platform.environment['TEAM_TASKDIR'] ?? Directory.systemTemp.path}/shots',
        )..createSync(recursive: true);
        for (final e in _states.entries) {
          final c = PostVoiceController(
            api: StockVoiceApi(_NoGateway()),
            source: FakeVoiceSource(),
            saveFirst: () async => 'd',
            lang: lang,
          );
          c.state = e.value.$1;
          c.noVoice = e.key == 'novoice';
          c.messageKey = e.value.$2;
          c.summary = e.key == 'checking'
              ? ''
              : lang == 'ru'
              ? 'Провести документ: расход № 15, 3 строки.'
              : 'Post document: issue no. 15, 3 lines.';
          await t.pumpWidget(
            RepaintBoundary(
              key: _key,
              child: MaterialApp(
                theme: ThemeData(
                  fontFamily: 'Roboto',
                  brightness: dark ? Brightness.dark : Brightness.light,
                ),
                home: PostVoicePage(controller: c),
              ),
            ),
          );
          await t.pump(const Duration(milliseconds: 400));
          expect(t.takeException(), isNull);
          await t.runAsync(() async {
            final b =
                _key.currentContext!.findRenderObject()!
                    as RenderRepaintBoundary;
            final img = await b.toImage(pixelRatio: 1);
            final data = await img.toByteData(format: ui.ImageByteFormat.png);
            File(
              '${dir.path}/post-${e.key}-$lang-${dark ? 'dark' : 'light'}-390.png',
            ).writeAsBytesSync(data!.buffer.asUint8List());
          });
        }
      });
    }
  }
}

class _NoGateway implements PostCapableHttpGateway {
  @override
  dynamic noSuchMethod(Invocation i) => throw UnimplementedError();
}
