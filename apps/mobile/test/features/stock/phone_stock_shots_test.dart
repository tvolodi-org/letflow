// T-5508: pictures of the stock screens and the task screen at 390 x 844
// (and at 1440, which the evidence matrix asks for), with the state bar of the phone drawn over the safe area, so that nothing
// can lie under it. Writes PNGs to $TEAM_TASKDIR/shots.
import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:letflow/design_system/design_system.dart';
import 'package:letflow/features/stock/voice/post_voice_controller.dart';
import 'package:letflow/features/stock/voice/post_voice_page.dart';
import 'package:letflow/features/stock/voice/voice_api.dart';

import '../../support/load_test_catalogue.dart';
import '../../support/theme_shots.dart';
import 'fakes_voice.dart';
import 'phone_stock_harness.dart';

final _key = GlobalKey();
const double _barHeight = 40;

const _summaries = {
  'en': 'Post the document: issue. Line 1: white paint, 3 pcs.',
  'ru': 'Провести документ: расход. Позиция 1: краска белая, 3 шт.',
  'kk': 'Құжатты өткізу: шығыс. Жол 1: ақ бояу, 3 дана.',
};

Widget _frame(Widget app) => RepaintBoundary(
  key: _key,
  child: Directionality(
    textDirection: TextDirection.ltr,
    child: Stack(
      children: [
        app,
        const Positioned(
          top: 0,
          left: 0,
          right: 0,
          height: _barHeight,
          child: ColoredBox(
            color: Color(0xff000000),
            child: Padding(
              padding: EdgeInsets.symmetric(horizontal: 16, vertical: 10),
              child: Text(
                '9:41',
                style: TextStyle(
                  color: Color(0xffffffff),
                  fontFamily: 'Roboto',
                  fontSize: 14,
                ),
              ),
            ),
          ),
        ),
      ],
    ),
  ),
);

Future<void> _shot(WidgetTester t, String name) async {
  expect(t.takeException(), isNull, reason: name);
  final dir = shotDirectory();
  await t.runAsync(() async {
    final b = _key.currentContext!.findRenderObject()! as RenderRepaintBoundary;
    final img = await b.toImage(pixelRatio: 1);
    final data = await img.toByteData(format: ui.ImageByteFormat.png);
    File('${dir.path}/$name').writeAsBytesSync(data!.buffer.asUint8List());
  });
}

void main() {
  setUpAll(() async {
    await loadTestMessageCatalogue();
    await loadLetflowFonts();
  });

  for (final lang in ['ru', 'kk', 'en']) {
    for (final brightness in Brightness.values) {
      // T-5541: the group headings of a form with two sides.
      testWidgets('transfer headings $lang ${brightness.name}', (t) async {
        t.view.padding = const FakeViewPadding(top: _barHeight);
        t.view.viewPadding = const FakeViewPadding(top: _barHeight);
        await pumpStock(
          t,
          '/stock/documents/new/transfer',
          lang: lang,
          brightness: brightness,
          frame: _frame,
        );
        for (final width in const [390, 1440]) {
          t.view.physicalSize = Size(width.toDouble(), 844);
          await t.pumpAndSettle();
          await _shot(
            t,
            shotFileName('transfer-form', lang, brightness.name, width),
          );
          // The second heading stands below the first screen.
          await t.ensureVisible(
            find.byKey(const Key('stock-doc-field-to_responsible_id')),
          );
          await t.pumpAndSettle();
          await _shot(
            t,
            shotFileName('transfer-form-to', lang, brightness.name, width),
          );
          // Back to the top for the next width.
          await t.drag(find.byType(Scrollable).first, const Offset(0, 2000));
          await t.pumpAndSettle();
        }
      });

      testWidgets('phone stock shots $lang ${brightness.name}', (t) async {
        t.view.padding = const FakeViewPadding(top: _barHeight);
        t.view.viewPadding = const FakeViewPadding(top: _barHeight);
        Future<void> both(String page) async {
          for (final width in const [390, 1440]) {
            t.view.physicalSize = Size(width.toDouble(), 844);
            await t.pumpAndSettle();
            await _shot(t, shotFileName(page, lang, brightness.name, width));
          }
          t.view.physicalSize = const Size(390, 844);
          await t.pumpAndSettle();
        }

        Future<void> open(
          String path, {
          bool practice = false,
          bool options = false,
        }) => pumpStock(
          t,
          path,
          lang: lang,
          brightness: brightness,
          practice: practice,
          options: options,
          frame: _frame,
        );
        const receipt = '/stock/documents/new/receipt';

        await open('/stock');
        await both('stock-home');
        await open(receipt);
        await both('doc-form');
        await open(receipt, options: true);
        await both('doc-form-options');
        await open(receipt);
        await askPlace(t);
        await both('doc-form-place');
        await open(receipt, practice: true);
        await both('doc-form-practice');
        await open('/stock/counts/c1');
        await both('count-sheet');
        await t.ensureVisible(find.byKey(const Key('stock-line-1')));
        await t.tap(find.byKey(const Key('stock-line-1')));
        await t.pumpAndSettle();
        await both('count-qty-dialog');
        await t.tap(find.byKey(const Key('stock-qty-cancel')));
        await t.pumpAndSettle();
        await openSurplus(t);
        await both('surplus-dialog');
        await pumpTask(t, lang: lang, brightness: brightness, frame: _frame);
        await both('task');

        await open('/stock/documents');
        await both('doc-list');
        if (lang == 'en' && brightness == Brightness.light) {
          t.view.physicalSize = const Size(2133, 844);
          await t.pumpAndSettle();
          await _shot(t, shotFileName('doc-list', lang, 'light', 2133));
          t.view.physicalSize = const Size(390, 844);
        }

        final post = PostVoiceController(
          api: StockVoiceApi(PlaceGateway.none()),
          source: FakeVoiceSource(),
          saveFirst: () async => 'd',
          lang: lang,
        );
        post
          ..state = PostVoiceState.done
          ..messageKey = 'stock.voice.post.posted'
          ..summary = _summaries[lang]!;
        await t.pumpWidget(
          ProviderScope(
            key: UniqueKey(),
            child: _frame(
              MaterialApp(
                debugShowCheckedModeBanner: false,
                theme: letflowTheme(brightness),
                home: PostVoicePage(controller: post),
              ),
            ),
          ),
        );
        await t.pumpAndSettle();
        await both('post-page');
      });
    }
  }
}
