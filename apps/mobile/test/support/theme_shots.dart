// T-5456: the ONE wrapper every picture test of the phone app uses.
//
// The older picture tests (the stock forms, the counts, the meters, posting
// a document, the voice panel) built a bare MaterialApp: their pictures
// were in the default purple, in the default font, and some of the icons
// were empty squares. The real app (lib/app.dart) applies `letflowTheme`.
// Every picture is now taken through this wrapper: the app's own theme
// (light or dark), the Onest font, the icon font, and no debug banner.
import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:letflow/design_system/design_system.dart';

/// The frame the pictures are taken of.
final GlobalKey shotBoundaryKey = GlobalKey();

/// Loads the fonts of the app: the icon font, the Onest of the text, the
/// Geologica of the display and the Roboto of the fallback. A font that is
/// not loaded is drawn in the default one — that is what made the older
/// pictures wrong.
Future<void> loadLetflowFonts() async {
  await _loadFont('MaterialIcons', [
    '${Platform.environment['FLUTTER_ROOT']}/bin/cache/artifacts/material_fonts/MaterialIcons-Regular.otf',
  ]);
  await _loadFont('Onest', [
    for (final w in ['Regular', 'Medium', 'SemiBold', 'Bold'])
      'assets/fonts/Onest-$w.ttf',
  ]);
  await _loadFont('Geologica', [
    'assets/fonts/Geologica-Medium.ttf',
    'assets/fonts/Geologica-SemiBold.ttf',
  ]);
  await _loadFont('Roboto', [
    for (final w in ['Regular', 'Medium', 'Bold']) 'assets/fonts/Roboto-$w.ttf',
  ]);
}

Future<void> _loadFont(String family, List<String> paths) async {
  final loader = FontLoader(family);
  for (final path in paths) {
    loader.addFont(
      File(path).readAsBytes().then((b) => ByteData.sublistView(b)),
    );
  }
  await loader.load();
}

/// The app's own frame: the theme of [brightness] (light or dark), the
/// Onest font, the icon font, no debug banner.
Widget shotApp(Brightness brightness, {Widget? home, GoRouter? router}) {
  final theme = letflowTheme(brightness);
  return RepaintBoundary(
    key: shotBoundaryKey,
    child: router == null
        ? MaterialApp(
            debugShowCheckedModeBanner: false,
            theme: theme,
            home: home,
          )
        : MaterialApp.router(
            debugShowCheckedModeBanner: false,
            theme: theme,
            routerConfig: router,
          ),
  );
}

/// The name of a capture: the design system's convention
/// `<page>[-ru|-kk]-<theme>-<width>.png` — the English captures carry no
/// language part. One place, so every picture test of the app names its
/// pictures the same way and the state table of a GUI change can be read by
/// its name alone (the matrix of a screen: 390 and 1440, light and dark,
/// en/ru, and kk for a screen with long labels).
String shotFileName(String page, String lang, String theme, int width) =>
    '$page${lang == 'en' ? '' : '-$lang'}-$theme-$width.png';

/// The folder the pictures are written to: `$TEAM_TASKDIR/shots`, the
/// system temp folder when the task folder is not set.
Directory shotDirectory() =>
    Directory(
      '${Platform.environment['TEAM_TASKDIR'] ?? Directory.systemTemp.path}/shots',
    )..createSync(recursive: true);

/// Writes the picture of the frame into the shots folder under [name].
Future<void> takeShot(WidgetTester t, String name) async {
  await t.pump(const Duration(milliseconds: 400));
  expect(t.takeException(), isNull);
  await t.runAsync(() async {
    final b = shotBoundaryKey.currentContext!.findRenderObject()!
        as RenderRepaintBoundary;
    final img = await b.toImage(pixelRatio: 1);
    final data = await img.toByteData(format: ui.ImageByteFormat.png);
    File('${shotDirectory().path}/$name').writeAsBytesSync(
      data!.buffer.asUint8List(),
    );
  });
}
