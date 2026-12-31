// T-5508: the stock screens and the task screen at 390 x 844.
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:letflow/features/stock/count_detail_screen.dart';
import 'package:letflow/features/stock/count_models.dart';
import 'package:letflow/features/stock/documents/document_kinds.dart';
import 'package:letflow/features/stock/stock_bars.dart';
import 'package:letflow/features/stock/voice/post_voice_controller.dart';
import 'package:letflow/features/stock/voice/post_voice_page.dart';
import 'package:letflow/features/stock/voice/voice_api.dart';
import 'package:letflow/features/stock/voice/voice_panel.dart';
import 'package:letflow/i18n/i18n.dart';
import 'package:letflow/i18n/screen_text.dart';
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

  /// The filled buttons of the screen are exactly the ones with [keys].
  void expectFilled(WidgetTester t, List<String> keys) {
    expect(_filled(), findsNWidgets(keys.length));
    for (final key in keys) {
      expect(t.widget(find.byKey(Key(key))), isA<FilledButton>(), reason: key);
    }
  }

  Future<void> tapKey(WidgetTester t, String key) async {
    await t.ensureVisible(find.byKey(Key(key)));
    await t.tap(find.byKey(Key(key)));
    await t.pumpAndSettle();
  }

  Future<void> record(WidgetTester t) async {
    await t.tap(find.byKey(const Key('stock-voice-button')));
    await t.pump();
  }

  testWidgets('count sheet: recording, heard phrase and proposal each have '
      'one filled button', (t) async {
    await pumpStock(t, '/stock/counts/c1', size: const Size(390, 2400));
    expectFilled(t, ['stock-voice-button']);
    await record(t);
    expectFilled(t, ['stock-voice-stop']);
    await tapKey(t, 'stock-voice-stop');
    expectFilled(t, ['stock-voice-apply']);
    expect(
      t.widget(find.byKey(const Key('stock-voice-button'))),
      isA<OutlinedButton>(),
    );
    await tapKey(t, 'stock-voice-apply');
    expectFilled(t, ['stock-voice-confirm']);
    expect(
      t.widget(find.byKey(const Key('stock-voice-button'))),
      isA<OutlinedButton>(),
    );
  });

  testWidgets('count sheet: "which one?" has no filled button', (t) async {
    await pumpStock(
      t,
      '/stock/counts/c1',
      size: const Size(390, 2400),
      voiceItems: 2,
    );
    await record(t);
    await tapKey(t, 'stock-voice-stop');
    await tapKey(t, 'stock-voice-apply');
    expect(find.byKey(const Key('stock-voice-choices')), findsOneWidget);
    expect(_filled(), findsNothing);
  });

  testWidgets('document form: Stop is filled beside Save while it records', (
    t,
  ) async {
    await pumpStock(
      t,
      '/stock/documents/new/receipt',
      size: const Size(390, 2400),
    );
    await record(t);
    expectFilled(t, ['stock-voice-stop', 'stock-doc-save']);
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

  testWidgets('12 px after a field and its hint, 20 px above a heading', (
    t,
  ) async {
    await pumpStock(
      t,
      '/stock/documents/new/transfer',
      size: const Size(390, 2400),
    );
    Finder field(String key) => find.byKey(Key('stock-doc-field-$key'));
    final spec = documentKindSpecs[DocKind.transfer]!;
    Finder boxOf(Finder f) =>
        find.descendant(of: f, matching: find.byType(InputDecorator));
    double gap(Finder above, Finder below) =>
        t.getTopLeft(below).dy - t.getBottomLeft(above).dy;
    final from = spec.sideFields(Side.from);
    for (var i = 1; i < from.length; i++) {
      expect(gap(boxOf(field(from[i - 1].key)), field(from[i].key)), 12);
    }
    final from0 = find.text(tr('stock.doc.side.from'));
    expect(gap(find.byType(VoicePanel), from0), 20);
    expect(
      gap(boxOf(field(from.last.key)), find.text(tr('stock.doc.side.to'))),
      20,
    );
    final lines = find.text(tr('stock.doc.lines'));
    final lastSide = spec.sideFields(Side.single).isEmpty
        ? spec.sideFields(Side.to).last
        : spec.sideFields(Side.single).last;
    expect(
      gap(boxOf(field(lastSide.key)).first, lines),
      greaterThanOrEqualTo(20),
    );
    expect(
      gap(
        boxOf(find.byKey(const Key('stock-doc-line-0-item'))),
        find.byKey(const Key('stock-doc-line-0-uom')),
      ),
      12,
    );
  });

  // T-5541: the name of a field sits on the top edge of its box, so a heading
  // right above the box runs into it.
  for (final lang in ['ru', 'kk']) {
    for (final kind in DocKind.values.where((k) => k.isTwoSide)) {
      testWidgets('group headings of ${kind.wire} do not touch the field names '
          'below, $lang', (t) async {
        await pumpStock(
          t,
          '/stock/documents/new/${kind.wire}',
          lang: lang,
          size: const Size(390, 844),
        );
        t.view.physicalSize = const Size(390, 2400);
        await t.pumpAndSettle();
        final spec = documentKindSpecs[kind]!;
        for (final side in [Side.from, Side.to]) {
          final heading = find.text(tr('stock.doc.side.${side.name}'));
          final key = spec.sideFields(side).first.key;
          final field = find.byKey(Key('stock-doc-field-$key'));
          final box = find.descendant(
            of: field,
            matching: find.byType(InputDecorator),
          );
          final name = find.descendant(
            of: field,
            matching: find.textContaining(tr('stock.doc.field.$key')),
          );
          expect(t.getTopLeft(box).dy - t.getBottomLeft(heading).dy, 12);
          expect(
            t.getRect(name.first).top,
            greaterThan(t.getRect(heading).bottom),
          );
        }
        final lines = find.text(tr('stock.doc.lines'));
        final item = find.byKey(const Key('stock-doc-line-0-item'));
        expect(
          t.getTopLeft(item).dy - t.getBottomLeft(lines).dy,
          greaterThanOrEqualTo(12),
        );
      });
    }
  }

  testWidgets('the count sheet keeps 12 px between Send and the voice block', (
    t,
  ) async {
    await pumpStock(t, '/stock/counts/c1', size: const Size(390, 2400));
    final above = find.byKey(const Key('stock-scan-again'));
    final send = above.evaluate().isEmpty
        ? find.byKey(const Key('stock-send'))
        : above;
    expect(
      t.getTopLeft(find.byType(VoicePanel)).dy - t.getBottomLeft(send).dy,
      12,
    );
  });

  for (final (lang, word, numbers) in [
    ('ru', 'Голосом', 'По учёту 5, посчитано 2,5'),
    ('kk', 'Дауыспен', 'Есеп бойынша 5, саналғаны 2,5'),
    ('en', 'By voice', 'Book 5, counted 2.5'),
  ]) {
    testWidgets('voice block at rest and the count line, $lang', (t) async {
      await pumpStock(
        t,
        '/stock/counts/c1',
        lang: lang,
        size: const Size(390, 2400),
      );
      expect(
        t.widget<Text>(find.byKey(const Key('stock-voice-message'))).data,
        word,
      );
      expect(find.byKey(const Key('stock-voice-ready-hint')), findsNothing);
      final row = find.byKey(const Key('stock-voice-row'));
      expect(t.getSize(row).height, lessThanOrEqualTo(64));
      expect(find.textContaining(numbers), findsOneWidget);
      await t.tap(find.byKey(const Key('stock-voice-options')));
      await t.pumpAndSettle();
      expect(
        t.widget<Text>(find.byKey(const Key('stock-voice-ready-hint'))).data,
        tr('stock.voice.status.ready'),
      );
    });
  }

  testWidgets('the counted quantity dialog has Cancel left of Save', (t) async {
    await pumpStock(t, '/stock/counts/c1', size: const Size(390, 2400));
    await t.tap(find.byKey(const Key('stock-line-1')));
    await t.pumpAndSettle();
    final cancel = find.byKey(const Key('stock-qty-cancel'));
    expect(
      t.getTopLeft(cancel).dx,
      lessThan(t.getTopLeft(find.byKey(const Key('stock-qty-save'))).dx),
    );
    await t.tap(cancel);
    await t.pumpAndSettle();
    expect(find.byKey(const Key('stock-qty-field')), findsNothing);
  });

  for (final (lang, typed, mask) in [
    ('ru', '31-12-2026', 'DD-MM-YYYY'),
    ('kk', '31-12-2026', 'DD-MM-YYYY'),
    ('en', '2026-12-31', 'YYYY-MM-DD'),
  ]) {
    testWidgets('dates on the screen follow the language, $lang', (t) async {
      setUserUiLocale(lang);
      final at = DateTime(2026, 12, 31, 7, 57);
      expect(screenDateText(at), typed);
      expect(screenDateText(at, withTime: true), '$typed 07:57');
      expect(screenDateMask(), mask);
      // The server still gets the ISO day.
      expect(storedDate(typed), '2026-12-31');
      expect(screenDateInput('2026-12-31'), typed);
      await pumpStock(
        t,
        '/stock/documents/new/receipt',
        lang: lang,
        size: const Size(390, 2400),
      );
      final field = find.byKey(const Key('stock-doc-field-received_on'));
      final shown = t
          .widget<EditableText>(
            find.descendant(of: field, matching: find.byType(EditableText)),
          )
          .controller
          .text;
      expect(screenDateText(DateTime.parse(storedDate(shown))), shown);
    });
  }

  test('the planned date of the count list follows the language', () {
    final order = CountOrder.fromJson({
      'id': 'c1',
      'status': 'ordered',
      'planned_start': '2026-12-31T12:00:00Z',
    });
    setUserUiLocale('kk');
    expect(countPlannedDateText(order), '31-12-2026');
    setUserUiLocale('en');
    expect(countPlannedDateText(order), '2026-12-31');
  });

  test('a quantity loses its zeros and takes the sign of the language', () {
    setUserUiLocale('ru');
    expect(screenQuantityText('5.000'), '5');
    expect(screenQuantityText('100'), '100');
    expect(screenQuantityText('2.500'), '2,5');
    expect(
      screenQuantityText('12345678901234567890.000100'),
      '12345678901234567890,0001',
    );
  });
}
