// T-5508: the stock screens and the task screen at 390 x 844.
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:letflow/features/stock/count_detail_screen.dart';
import 'package:letflow/features/stock/documents/document_kinds.dart';
import 'package:letflow/features/stock/stock_bars.dart';
import 'package:letflow/features/stock/voice/post_voice_controller.dart';
import 'package:letflow/features/stock/voice/post_voice_page.dart';
import 'package:letflow/features/stock/voice/voice_api.dart';
import 'package:letflow/features/stock/voice/voice_panel.dart';
import 'package:letflow/i18n/i18n.dart';
import 'package:letflow/renderers/task/task.dart';

import '../../support/load_test_catalogue.dart';
import '../../support/theme_shots.dart';
import 'fakes_voice.dart';
import 'phone_stock_harness.dart';

Finder _filled() => find.byWidgetPredicate((w) => w is FilledButton);

void main() {
  setUpAll(() async {
    await loadTestMessageCatalogue();
    await loadLetflowFonts();
  });
  tearDown(() => setUserUiLocale(null));

  for (final lang in ['ru', 'kk']) {
    for (final kind in DocKind.values) {
      testWidgets('first field of ${kind.wire} starts above 400 px, $lang', (
        t,
      ) async {
        await pumpStock(t, '/stock/documents/new/${kind.wire}', lang: lang);
        final spec = documentKindSpecs[kind]!;
        final first = spec.isTwoSide
            ? spec.sideFields(Side.from).first
            : spec.fields.first;
        final field = find.byKey(Key('stock-doc-field-${first.key}'));
        expect(t.getTopLeft(field).dy, lessThan(400));
        expect(t.takeException(), isNull);
        // The whole form: Save is the one filled button.
        t.view.physicalSize = const Size(390, 2400);
        await t.pumpAndSettle();
        expect(_filled(), findsOneWidget);
        expect(
          t.widget(find.byKey(const Key('stock-doc-save'))),
          isA<FilledButton>(),
        );
      });
    }
  }

  testWidgets('voice options are closed at first and stay as left', (t) async {
    final router = await pumpStock(t, '/stock/documents/new/receipt');
    for (final key in [
      'stock-voice-text',
      'stock-voice-mode',
      'stock-voice-pause',
      'stock-voice-example',
    ]) {
      expect(find.byKey(Key(key)), findsNothing);
    }
    final mic = find.byKey(const Key('stock-voice-button'));
    expect(t.getSize(mic).height, greaterThanOrEqualTo(48));
    await t.tap(find.byKey(const Key('stock-voice-options')));
    await t.pumpAndSettle();
    expect(find.byKey(const Key('stock-voice-text')), findsOneWidget);
    final example = t.widget<Text>(
      find.byKey(const Key('stock-voice-example')),
    );
    final theme = Theme.of(t.element(mic));
    expect(example.style, theme.textTheme.bodyMedium);
    router.go('/stock/documents/new/issue');
    await t.pumpAndSettle();
    expect(find.byKey(const Key('stock-voice-text')), findsOneWidget);
  });

  testWidgets('"Which place?": outlined offers scroll into view', (t) async {
    await pumpStock(t, '/stock/documents/new/receipt', options: true);
    await askPlace(t);
    final last = find.byKey(const Key('stock-voice-place-p3'));
    expect(
      t.widget(
        find.descendant(
          of: last,
          matching: find.byWidgetPredicate((w) => w is OutlinedButton),
        ),
      ),
      isNotNull,
    );
    expect(t.getSize(last).width, greaterThan(300));
    expect(t.getBottomLeft(last).dy, lessThanOrEqualTo(844));
    expect(t.getTopLeft(last).dy, greaterThan(0));
    // Save is the only filled button of the form: none in the voice block.
    expect(
      find.descendant(of: find.byType(VoicePanel), matching: _filled()),
      findsNothing,
    );
  });

  for (final path in [
    '/stock',
    '/stock/counts',
    '/stock/counts/c1',
    '/stock/documents',
    '/stock/documents/new/write_off',
  ]) {
    testWidgets('the practice notice stands under the title bar on $path', (
      t,
    ) async {
      await pumpStock(t, path, practice: true);
      final notice = find.byKey(const Key('stock-practice-notice'));
      expect(notice, findsOneWidget);
      expect(
        find.descendant(
          of: notice,
          matching: find.text(tr('stock.practice.notice')),
        ),
        findsOneWidget,
      );
      expect(t.getTopLeft(notice).dy, t.getBottomLeft(find.byType(AppBar)).dy);
      await t.tap(find.byKey(const Key('stock-practice-off')));
      await t.pumpAndSettle();
      expect(notice, findsNothing);
    });
  }

  testWidgets('practice notice on the post page, without Turn off; the title '
      'is written once', (t) async {
    setUserUiLocale('ru');
    final c = PostVoiceController(
      api: StockVoiceApi(PlaceGateway.none()),
      source: FakeVoiceSource(),
      saveFirst: () async => 'd',
      lang: 'ru',
      practiceSummary: 'x',
    );
    c.summary = 'Провести документ: расход № 15, 3 строки.';
    await t.pumpWidget(
      ProviderScope(
        overrides: [stockTrainingProvider.overrideWith((ref) => true)],
        child: MaterialApp(home: PostVoicePage(controller: c)),
      ),
    );
    expect(find.byKey(const Key('stock-practice-notice')), findsOneWidget);
    expect(find.byKey(const Key('stock-practice-off')), findsNothing);
    expect(find.textContaining('Провести документ'), findsOneWidget);
    expect(find.text('Расход № 15, 3 строки.'), findsOneWidget);
  });

  testWidgets('count sheet: number as title, one filled button, Close last', (
    t,
  ) async {
    await pumpStock(t, '/stock/counts/c1', size: const Size(390, 2400));
    expect(find.byType(CountDetailScreen), findsOneWidget);
    expect(t.widget<Text>(find.byKey(const Key('stock-title'))).data, 'N-7');
    expect(find.byKey(const Key('stock-back')), findsOneWidget);
    expect(_filled(), findsOneWidget);
    expect(
      find.descendant(of: find.byType(VoicePanel), matching: _filled()),
      findsOneWidget,
    );
    final close = find.byKey(const Key('stock-count-close'));
    expect(t.widget(close), isA<OutlinedButton>());
    expect(
      t.getTopLeft(close).dy,
      greaterThan(t.getBottomLeft(find.byKey(const Key('stock-tab-lines'))).dy),
    );
    final send = find.byKey(const Key('stock-send'));
    expect(t.widget(send), isA<OutlinedButton>());
    expect(
      t.getTopLeft(send).dy -
          t.getBottomLeft(find.byKey(const Key('stock-typed'))).dy,
      8,
    );
  });

  testWidgets('the surplus dialog has Cancel beside Add the line', (t) async {
    await pumpStock(t, '/stock/counts/c1');
    await openSurplus(t);
    expect(find.byKey(const Key('stock-surplus-save')), findsOneWidget);
    await t.tap(find.byKey(const Key('stock-surplus-cancel')));
    await t.pumpAndSettle();
    expect(find.byKey(const Key('stock-surplus-sheet')), findsNothing);
  });

  testWidgets('task screen: title bar, 16 px, mark, filled Take', (t) async {
    await pumpTask(t, lang: 'ru');
    expect(
      t.widget<Text>(find.byKey(const Key('task-title'))).data,
      'Review order',
    );
    expect(find.byKey(const Key('task-back')), findsOneWidget);
    expect(find.byKey(taskStatusKey), findsOneWidget);
    final take = find.byKey(taskClaimButtonKey);
    expect(t.widget(take), isA<FilledButton>());
    expect(t.getTopLeft(take).dx, 16);
    expect(t.getSize(take).height, lessThanOrEqualTo(56));
  });

  test('the empty home speaks of processes', () {
    expect(tr('home.emptyMessage', uiLocale: 'en'), 'No processes yet');
    expect(tr('home.emptyMessage', uiLocale: 'ru'), 'Процессов пока нет');
    expect(tr('home.emptyMessage', uiLocale: 'kk'), 'Әзірге процестер жоқ');
  });

  testWidgets('Back on a deep-linked count list leads to the Stock home', (
    t,
  ) async {
    final GoRouter router = await pumpStock(t, '/stock/documents');
    await t.tap(find.byKey(const Key('stock-back')));
    await t.pumpAndSettle();
    expect(router.routeInformationProvider.value.uri.path, '/stock');
  });
}
