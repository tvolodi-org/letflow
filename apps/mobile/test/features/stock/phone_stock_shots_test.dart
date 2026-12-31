// T-5508: pictures of the stock screens and the task screen at 390 x 844,
// with the state bar of the phone drawn over the safe area, so that nothing
// can lie under it. Writes PNGs to $TEAM_TASKDIR/shots.
import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../support/load_test_catalogue.dart';
import '../../support/theme_shots.dart';
import 'phone_stock_harness.dart';

final _key = GlobalKey();
const double _barHeight = 40;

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
      testWidgets('phone stock shots $lang ${brightness.name}', (t) async {
        t.view.padding = const FakeViewPadding(top: _barHeight);
        t.view.viewPadding = const FakeViewPadding(top: _barHeight);
        String name(String page) =>
            shotFileName(page, lang, brightness.name, 390);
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
        await _shot(t, name('stock-home'));
        await open(receipt);
        await _shot(t, name('doc-form'));
        await open(receipt, options: true);
        await _shot(t, name('doc-form-options'));
        await open(receipt);
        await askPlace(t);
        await _shot(t, name('doc-form-place'));
        await open(receipt, practice: true);
        await _shot(t, name('doc-form-practice'));
        await open('/stock/counts/c1');
        await _shot(t, name('count-sheet'));
        await t.ensureVisible(find.byKey(const Key('stock-line-1')));
        await t.tap(find.byKey(const Key('stock-line-1')));
        await t.pumpAndSettle();
        await _shot(t, name('count-qty-dialog'));
        await t.tap(find.byKey(const Key('stock-qty-cancel')));
        await t.pumpAndSettle();
        await openSurplus(t);
        await _shot(t, name('surplus-dialog'));
        await pumpTask(t, lang: lang, brightness: brightness, frame: _frame);
        await _shot(t, name('task'));
      });
    }
  }
}
