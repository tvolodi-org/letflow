// T-3625: 390 px pictures of the one-tap «Провести» on the real document form:
// the buttons (four-eyes OFF / ON), the confirm dialog, the result lines and
// the help sheet. Writes PNGs to $TEAM_TASKDIR/shots (system temp when unset).
import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:letflow/api/api_error.dart';
import 'package:letflow/features/stock/documents/documents_providers.dart';
import 'package:letflow/features/stock/stock.dart';
import 'package:letflow/features/stock/voice/voice_help.dart';
import 'package:letflow/features/stock/voice/voice_source.dart';
import 'package:letflow/i18n/ui_locale.dart';

import '../../../support/fake_write_gateway.dart';
import '../../../support/load_test_catalogue.dart';
import '../fakes_voice.dart';

const _docs = '/api/v1/modules/stock/documents';
const _direct = '/api/v1/modules/stock/voice/documents/d1/post-direct';
const _t = '2026-11-05T10:00:00+05:00';
final _key = GlobalKey();

Map<String, Object?> _doc(String state, {required bool fourEyes}) => {
  'id': 'd1',
  'kind': 'receipt',
  'state': state,
  'event_time': _t,
  'org_unit_id': 'o',
  'location_id': 'l',
  'responsible_id': 'r',
  'can_post': true,
  'four_eyes_on': fourEyes,
  'lines': [
    {
      'line_no': 1,
      'catalog_item_id': 'i1',
      'catalog_uom_id': 'u1',
      'quantity': '2',
    },
  ],
};

Future<void> _shot(WidgetTester t, String name) async {
  final dir = Directory(
    '${Platform.environment['TEAM_TASKDIR'] ?? Directory.systemTemp.path}/shots',
  )..createSync(recursive: true);
  await t.runAsync(() async {
    final b = _key.currentContext!.findRenderObject()! as RenderRepaintBoundary;
    final img = await b.toImage(pixelRatio: 1);
    final data = await img.toByteData(format: ui.ImageByteFormat.png);
    File('${dir.path}/$name.png').writeAsBytesSync(data!.buffer.asUint8List());
  });
}

void main() {
  setUpAll(() async {
    await loadTestMessageCatalogue();
    final icons = FontLoader('MaterialIcons')
      ..addFont(
        File(
          '${Platform.environment['FLUTTER_ROOT']}/bin/cache/artifacts/material_fonts/MaterialIcons-Regular.otf',
        ).readAsBytes().then((b) => ByteData.sublistView(b)),
      );
    await icons.load();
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

  Future<void> open(
    WidgetTester t,
    FakeWriteGateway gw,
    Brightness brightness,
    Widget Function(Widget app)? wrap,
  ) async {
    final router = GoRouter(
      initialLocation: '$kStockDocumentsPath/d1',
      routes: stockRoutes(),
    );
    await t.pumpWidget(
      ProviderScope(
        overrides: [
          stockGatewayProvider.overrideWithValue(gw),
          voiceSourceProvider.overrideWithValue(FakeVoiceSource()),
        ],
        child: RepaintBoundary(
          key: _key,
          child: MaterialApp.router(
            theme: ThemeData(fontFamily: 'Roboto', brightness: brightness),
            routerConfig: router,
          ),
        ),
      ),
    );
    await t.pumpAndSettle();
  }

  for (final (lang, brightness) in [
    for (final lang in ['ru', 'en', 'kk'])
      for (final brightness in Brightness.values) (lang, brightness),
  ]) {
    final theme = brightness.name;
    testWidgets('post shots $lang $theme', (t) async {
      setUserUiLocale(lang);
      addTearDown(() => setUserUiLocale(null));
      t.view.physicalSize = const Size(390, 2600);
      t.view.devicePixelRatio = 1;
      addTearDown(t.view.reset);
      final suffix = '$lang-$theme-390';

      // Four-eyes ON: Выдать stays, Провести hidden.
      var gw = FakeWriteGateway()
        ..on('GET', '$_docs/d1', [_doc('draft', fourEyes: true)]);
      await open(t, gw, brightness, null);
      expect(find.byKey(const Key('stock-doc-post')), findsNothing);
      expect(find.byKey(const Key('stock-doc-issue')), findsOneWidget);
      await _shot(t, 'tap-buttons-foureyes-$suffix');

      // Four-eyes OFF: Провести shown, Выдать hidden; dialog; result.
      gw = FakeWriteGateway()
        ..on('GET', '$_docs/d1', [
          _doc('draft', fourEyes: false),
          _doc('issued', fourEyes: false),
        ])
        ..on('POST', _direct, [
          {'outcome': 'posted'},
        ]);
      await open(t, gw, brightness, null);
      expect(find.byKey(const Key('stock-doc-post')), findsOneWidget);
      expect(find.byKey(const Key('stock-doc-issue')), findsNothing);
      await _shot(t, 'tap-buttons-single-$suffix');
      await t.tap(find.byKey(const Key('stock-doc-post')));
      await t.pumpAndSettle();
      await _shot(t, 'tap-dialog-$suffix');
      await t.tap(find.byKey(const Key('stock-doc-post-yes')));
      await t.pumpAndSettle();
      expect(find.byKey(const Key('stock-doc-error')), findsOneWidget);
      await _shot(t, 'tap-result-posted-$suffix');

      // A refusal in plain words.
      gw = FakeWriteGateway()
        ..on('GET', '$_docs/d1', [_doc('draft', fourEyes: false)])
        ..on('POST', _direct, [const ForbiddenError()]);
      await open(t, gw, brightness, null);
      await t.tap(find.byKey(const Key('stock-doc-post')));
      await t.pumpAndSettle();
      await t.tap(find.byKey(const Key('stock-doc-post-yes')));
      await t.pumpAndSettle();
      expect(find.byKey(const Key('stock-doc-error')), findsOneWidget);
      await _shot(t, 'tap-result-refused-$suffix');
    });

    testWidgets('help shots $lang $theme', (t) async {
      setUserUiLocale(lang);
      addTearDown(() => setUserUiLocale(null));
      t.view.physicalSize = const Size(390, 1700);
      t.view.devicePixelRatio = 1;
      addTearDown(t.view.reset);
      await t.pumpWidget(
        ProviderScope(
          child: RepaintBoundary(
            key: _key,
            child: MaterialApp(
              theme: ThemeData(fontFamily: 'Roboto', brightness: brightness),
              home: Scaffold(
                body: VoiceHelpSheet(lang: lang == 'kk' ? 'kk' : 'ru'),
              ),
            ),
          ),
        ),
      );
      await t.pumpAndSettle();
      expect(find.byKey(const Key('stock-doc-help-words')), findsOneWidget);
      await _shot(t, 'tap-help-$lang-$theme-390');
    });
  }
}
