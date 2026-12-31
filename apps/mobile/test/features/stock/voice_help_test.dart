// Part 9: the help panel and the training mode. Kazakh: machine draft (BA).
import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:letflow/auth/auth.dart';
import 'package:letflow/auth/kv_store.dart';
import 'package:letflow/auth/web_pointer_kv.dart';
import 'package:letflow/bootstrap/navigation_bootstrap.dart'
    show tenantTokenStoreProvider;
import 'package:letflow/features/stock/stock_home_screen.dart';
import 'package:letflow/features/stock/stock_bars.dart';
import 'package:letflow/features/stock/voice/voice_commands.dart';
import 'package:letflow/features/stock/voice/voice_help.dart';
import 'package:letflow/features/stock/voice/voice_models.dart';
import 'package:letflow/features/stock/voice/voice_panel.dart';
import 'package:letflow/features/stock/voice/voice_source.dart';
import 'package:letflow/i18n/i18n.dart';

import '../../support/fake_write_gateway.dart';
import '../../support/keep_signed_in_harness.dart' show MapStorage;
import '../../support/load_test_catalogue.dart';
import 'fakes_voice.dart';

Future<List<VoiceDraft>> _pump(
  WidgetTester tester,
  Widget body, {
  String ui = 'ru',
}) async {
  tester.view.physicalSize = const Size(390, 2400);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        stockVoiceOptionsOpenProvider.overrideWith((ref) => true),
        voiceSourceProvider.overrideWithValue(FakeVoiceSource()),
        voiceUiLocaleProvider.overrideWithValue(ui),
        tenantTokenStoreProvider.overrideWithValue(
          TenantTokenStore.withBackends(
            tokens: MemoryKv(),
            pointer: WebPointerKv(MapStorage()),
          ),
        ),
      ],
      child: MaterialApp(
        home: body is VoicePanel || body is SizedBox
            ? Scaffold(
                body: SingleChildScrollView(
                  child: Column(children: [const StockTools(), body]),
                ),
              )
            : Scaffold(body: SingleChildScrollView(child: body)),
      ),
    ),
  );
  await tester.pumpAndSettle();
  return [];
}

void main() {
  setUpAll(loadTestMessageCatalogue);

  testWidgets('H1: the ? button opens the help: steps, commands, examples', (
    tester,
  ) async {
    await _pump(tester, const Center(child: VoiceHelpButton()));
    await tester.tap(find.byKey(const Key('stock-voice-help-button')));
    await tester.pumpAndSettle();
    expect(find.text(tr('stock.voice.help.title')), findsWidgets);
    expect(
      find.textContaining(tr('stock.voice.help.cmd.fill').substring(0, 8)),
      findsOneWidget,
    );
    expect(find.textContaining('RA12'), findsWidgets);
    expect(find.byKey(const Key('stock-voice-help-never')), findsOneWidget);
    expect(find.byKey(const Key('stock-voice-help-kk-draft')), findsNothing);
  });

  testWidgets('H2: the help lists exactly the registered commands', (
    tester,
  ) async {
    await _pump(tester, const Center(child: VoiceHelpButton()));
    await tester.tap(find.byKey(const Key('stock-voice-help-button')));
    await tester.pumpAndSettle();
    for (final c in implementedVoiceCommands) {
      expect(find.byKey(Key('stock-voice-help-cmd-${c.id}')), findsOneWidget);
    }
    expect(find.byKey(const Key('stock-voice-help-cmd-post')), findsOneWidget);
    expect(find.textContaining('скоро'), findsNothing);
    expect(
      find.byWidgetPredicate(
        (w) => w.key.toString().contains('stock-voice-help-cmd-'),
      ),
      findsNWidgets(implementedVoiceCommands.length),
    );
  });

  test(
    'H2c: every registered command has a catalogue line in ru, kk and en',
    () {
      const postKey = 'stock.voice.help.cmd.post';
      expect(
        implementedVoiceCommands.map((c) => c.messageKey),
        contains(postKey),
        reason: 'the post command is registered with its catalogue key',
      );
      for (final l in ['ru', 'kk', 'en']) {
        final cat =
            jsonDecode(File('lib/i18n/l10n/app_$l.arb').readAsStringSync())
                as Map<String, dynamic>;
        expect(
          cat.containsKey(postKey),
          isTrue,
          reason: 'app_$l.arb: $postKey',
        );
        expect(
          cat[postKey],
          isA<String>().having((v) => v.isNotEmpty, 'isNotEmpty', isTrue),
          reason: 'app_$l.arb: $postKey',
        );
        for (final c in implementedVoiceCommands) {
          expect(
            cat.containsKey(c.messageKey),
            isTrue,
            reason: 'app_$l.arb: ${c.messageKey}',
          );
        }
      }
    },
  );

  testWidgets('H2b: the help explains the pause that ends the phrase', (
    tester,
  ) async {
    await _pump(tester, const Center(child: VoiceHelpButton()));
    await tester.tap(find.byKey(const Key('stock-voice-help-button')));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('stock-voice-help-pause')), findsOneWidget);
    expect(find.text(tr('stock.voice.help.pause')), findsOneWidget);
    final body = tr('stock.voice.help.pauseText');
    expect(body, contains('0.5 to 4 s'));
    expect(find.text(body), findsOneWidget);
    expect(find.text(tr('stock.voice.help.pauseExample')), findsOneWidget);
  });

  testWidgets('H3: the PWA home screen has the ? button', (tester) async {
    await _pump(tester, const SizedBox(height: 600, child: StockHomeScreen()));
    expect(find.byKey(const Key('stock-voice-help-button')), findsOneWidget);
  });

  testWidgets('H4: training shows what was understood and applies nothing', (
    tester,
  ) async {
    final applied = <VoiceDraft>[];
    await _pump(
      tester,
      VoicePanel(
        gateway: FakeWriteGateway()
          ..on('POST', '/api/v1/modules/stock/voice/draft-text', [
            {
              'kind': 'receipt',
              'items': [
                {'id': 'i1', 'code': 'B-1', 'name': 'Bolt', 'base_unit': 'pcs'},
              ],
              'quantity': '5',
              'location': {'id': 'l-1', 'code': 'L1', 'name': 'Shelf'},
              'dropped': <String>[],
            },
          ]),
        kind: 'receipt',
        onDraft: applied.add,
      ),
    );
    await tester.tap(find.byKey(const Key('stock-voice-training')));
    await tester.pumpAndSettle();
    await tester.enterText(find.byKey(const Key('stock-voice-text')), 'x');
    await tester.pump();
    await tester.tap(find.byKey(const Key('stock-voice-text-send')));
    await tester.pumpAndSettle();
    expect(
      find.textContaining(tr('stock.voice.status.trained').substring(0, 8)),
      findsWidgets,
    );
    expect(find.textContaining('B-1'), findsWidgets);
    expect(find.textContaining('L1'), findsWidgets);
    expect(applied, isEmpty);
  });

  testWidgets('H4b: training with the live form callbacks touches nothing', (
    tester,
  ) async {
    var tried = 0;
    var undone = 0;
    await _pump(
      tester,
      VoicePanel(
        gateway: FakeWriteGateway()
          ..on('POST', '/api/v1/modules/stock/voice/draft-text', [
            {
              'kind': 'receipt',
              'items': [
                {'id': 'i1', 'code': 'B-1', 'name': 'Bolt', 'base_unit': 'pcs'},
              ],
              'quantity': '5',
              'location': {'id': 'l-1', 'code': 'L1', 'name': 'Shelf'},
              'dropped': <String>[],
            },
            {
              'kind': 'receipt',
              'items': <Object>[],
              'location': {'id': 'l-2', 'code': 'RA12', 'name': 'Rack'},
              'dropped': <String>[],
            },
          ]),
        kind: 'receipt',
        onDraft: (_) {},
        tryApply: (_) async {
          tried++;
          return null;
        },
        onUndo: () => undone++,
      ),
    );
    await tester.tap(find.byKey(const Key('stock-voice-training')));
    await tester.pumpAndSettle();
    for (final said in ['x', 'y']) {
      await tester.enterText(find.byKey(const Key('stock-voice-text')), said);
      await tester.pump();
      await tester.tap(find.byKey(const Key('stock-voice-text-send')));
      await tester.pumpAndSettle();
      if (said == 'x') {
        expect(find.textContaining('B-1'), findsWidgets);
        expect(find.textContaining('5'), findsWidgets);
        expect(find.textContaining('L1'), findsWidgets);
      } else {
        expect(find.textContaining('RA12'), findsWidgets);
      }
    }
    expect(tried, 0);
    expect(undone, 0);
  });

  testWidgets('H4c: a normal fill, then training: Undo is gone', (
    tester,
  ) async {
    var undone = 0;
    await _pump(
      tester,
      VoicePanel(
        gateway: FakeWriteGateway()
          ..on('POST', '/api/v1/modules/stock/voice/draft-text', [
            {
              'kind': 'receipt',
              'items': [
                {'id': 'i1', 'code': 'B-1', 'name': 'Bolt', 'base_unit': 'pcs'},
              ],
              'quantity': '5',
              'location': {'id': 'l-1', 'code': 'L1', 'name': 'Shelf'},
              'dropped': <String>[],
            },
          ]),
        kind: 'receipt',
        onDraft: (_) {},
        tryApply: (_) async => null,
        onUndo: () => undone++,
      ),
    );
    await tester.enterText(find.byKey(const Key('stock-voice-text')), 'x');
    await tester.pump();
    await tester.tap(find.byKey(const Key('stock-voice-text-send')));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('stock-voice-undo')), findsOneWidget);
    await tester.tap(find.byKey(const Key('stock-voice-training')));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('stock-voice-undo')), findsNothing);
    expect(undone, 0);
  });

  testWidgets('H4d: training drops pending choices, a late pick stays inert', (
    tester,
  ) async {
    var dropped = 0;
    Widget panel(int epoch) => VoicePanel(
      gateway: FakeWriteGateway(),
      kind: 'receipt',
      onDraft: (_) {},
      tryApply: (_) async => null,
      onUndo: () {},
      chosenEpoch: epoch,
      onTrainingOn: () => dropped++,
    );
    await _pump(tester, panel(0));
    await tester.tap(find.byKey(const Key('stock-voice-training')));
    await tester.pumpAndSettle();
    expect(dropped, 1);
    // a pick that still reaches the form bumps the epoch: no Undo appears
    await _pump(tester, panel(1));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('stock-voice-undo')), findsNothing);
  });

  testWidgets('H5: a Kazakh UI marks the help as a machine draft', (
    tester,
  ) async {
    await _pump(tester, const Center(child: VoiceHelpButton()), ui: 'kk');
    await tester.tap(find.byKey(const Key('stock-voice-help-button')));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('stock-voice-help-kk-draft')), findsOneWidget);
  });

  testWidgets('H6: example phrases come from the catalogue per kind', (
    tester,
  ) async {
    await _pump(tester, const Center(child: VoiceHelpButton(lang: 'kk')));
    await tester.tap(find.byKey(const Key('stock-voice-help-button')));
    await tester.pumpAndSettle();
    expect(find.textContaining('LA3'), findsWidgets);
    expect(find.byKey(const Key('stock-voice-help-kk-draft')), findsOneWidget);
    expect(tr('stock.voice.help.ex.ru.count'), contains('|'));
    for (final lang in ['en', 'ru', 'kk']) {
      expect(
        tr('stock.voice.help.exLang', uiLocale: lang),
        isNot(matches(RegExp('panel|панел'))),
      );
    }
  });
}
