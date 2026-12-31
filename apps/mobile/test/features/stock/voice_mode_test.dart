// Part 5: toggle/hold modes, big button. Kazakh: machine draft (BA).
import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:letflow/auth/auth.dart';
import 'package:letflow/auth/kv_store.dart';
import 'package:letflow/auth/web_pointer_kv.dart';
import 'package:letflow/bootstrap/navigation_bootstrap.dart'
    show tenantTokenStoreProvider;
import 'package:letflow/features/stock/voice/voice_api.dart';
import 'package:letflow/features/stock/voice/voice_controller.dart';
import 'package:letflow/features/stock/voice/voice_panel.dart';
import 'package:letflow/features/stock/voice/voice_source.dart';
import 'package:letflow/features/stock/voice/voice_level.dart';
import 'package:letflow/i18n/i18n.dart';

import '../../support/fake_write_gateway.dart';
import '../../support/keep_signed_in_harness.dart' show MapStorage;
import '../../support/load_test_catalogue.dart';
import 'fakes_voice.dart';

class _LevelVoice extends FakeVoiceSource implements LevelSource {
  final ctrl = StreamController<double>.broadcast(sync: true);
  @override
  Stream<double> levels() => ctrl.stream;
}

late FakeVoiceSource voice;
const _hold = Key('stock-voice-hold');

Future<void> _panel(WidgetTester tester, MemoryKv prefs) async {
  tester.view.physicalSize = const Size(390, 2000);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(
    ProviderScope(
      key: UniqueKey(),
      overrides: [
        stockVoiceOptionsOpenProvider.overrideWith((ref) => true),
        voiceSourceProvider.overrideWithValue(voice),
        voiceUiLocaleProvider.overrideWithValue('ru'),
        tenantTokenStoreProvider.overrideWithValue(
          TenantTokenStore.withBackends(tokens: MemoryKv(), pointer: prefs),
        ),
      ],
      child: MaterialApp(
        home: Scaffold(
          body: ListView(
            children: [
              VoicePanel(
                gateway: FakeWriteGateway()
                  ..on('POST', '/api/v1/modules/stock/voice/draft', [
                    {
                      'kind': 'receipt',
                      'items': <Object>[],
                      'location': {'id': 'l-1', 'code': 'L1', 'name': 'Shelf'},
                      'dropped': <String>[],
                    },
                  ]),
                kind: 'receipt',
                onDraft: (_) {},
              ),
            ],
          ),
        ),
      ),
    ),
  );
  await tester.pumpAndSettle();
}

Future<void> _holdFor(WidgetTester t, {bool long = true}) async {
  final g = await t.startGesture(t.getCenter(find.byKey(_hold)));
  await t.pump();
  if (long) {
    await t.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 350)),
    );
  }
  await g.up();
  await t.pump();
}

void main() {
  setUpAll(loadTestMessageCatalogue);
  setUp(() => voice = FakeVoiceSource());
  MemoryKv holdPrefs() => MemoryKv()..write('letflow.voice_mode', 'hold');

  testWidgets('M1: toggle default, 48 px button; the mode is remembered', (
    tester,
  ) async {
    final prefs = MemoryKv();
    await _panel(tester, prefs);
    final big = find.byKey(const Key('stock-voice-button'));
    expect(tester.getSize(big).height, greaterThanOrEqualTo(48));
    await tester.tap(find.byKey(const Key('stock-voice-mode-hold')));
    await tester.pumpAndSettle();
    expect(await prefs.read('letflow.voice_mode'), 'hold');
    await _panel(tester, prefs);
    expect(tester.getSize(find.byKey(_hold)).height, greaterThanOrEqualTo(72));
    final store = TenantTokenStore.withBackends(
      tokens: MemoryKv(),
      pointer: WebPointerKv(MapStorage()),
    );
    await writeVoiceModePref(store, 'hold');
    expect(await readVoiceModePref(store), 'hold');
  });

  testWidgets('M2: short release drops, long sends', (tester) async {
    await _panel(tester, holdPrefs());
    await _holdFor(tester, long: false);
    expect(voice.stops, 0);
    expect(voice.cancels, 1);
    expect(find.text(tr('stock.voice.hold.short')), findsOneWidget);
    await _holdFor(tester);
    expect(voice.stops, 1);
    final g = await tester.startGesture(tester.getCenter(find.byKey(_hold)));
    await tester.pump();
    await g.cancel();
    await tester.pump();
    expect(voice.stops, 1);
    expect(voice.cancels, 2);
  });

  testWidgets('M9: a scroll move then release discards', (tester) async {
    await _panel(tester, holdPrefs());
    final g = await tester.startGesture(tester.getCenter(find.byKey(_hold)));
    // The controller times the hold with a real Stopwatch: wait real time
    // past 300 ms so a short-hold cancel cannot stand in for the scroll one.
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 450)),
    );
    await g.moveBy(const Offset(0, -60));
    await tester.pump();
    expect(voice.cancels, 1); // cancelled by the move, before the release
    expect(voice.stops, 0);
    await g.up();
    await tester.pump();
    expect(voice.stops, 0);
    expect(voice.cancels, 1);
  });

  testWidgets('M4: early release sends nothing', (tester) async {
    voice.startGate = Completer<void>();
    await _panel(tester, holdPrefs());
    await _holdFor(tester, long: false);
    voice.startGate!.complete();
    await tester.pumpAndSettle();
    expect(voice.stops, 0);
    expect(voice.cancels, 1);
    expect(find.text(tr('stock.voice.hold.again')), findsOneWidget);
  });

  testWidgets('M5: no again in hold, kept in toggle', (tester) async {
    await _panel(tester, holdPrefs());
    expect(find.byKey(const Key('stock-voice-hold-gesture')), findsOneWidget);
    await _holdFor(tester);
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('stock-voice-apply')), findsOneWidget);
    expect(find.byKey(const Key('stock-voice-again')), findsNothing);
    await _panel(tester, MemoryKv());
    await tester.tap(find.byKey(const Key('stock-voice-button')));
    await tester.pump();
    await tester.tap(find.byKey(const Key('stock-voice-stop')));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('stock-voice-again')), findsOneWidget);
  });

  testWidgets('M8: a pause never sends while held', (tester) async {
    final lv = _LevelVoice();
    voice = lv;
    await _panel(tester, holdPrefs());
    final g = await tester.startGesture(tester.getCenter(find.byKey(_hold)));
    await tester.pump();
    expect(lv.ctrl.hasListener, isTrue);
    List.filled(5, -30.0).forEach(lv.ctrl.add);
    List.filled(40, -60.0).forEach(lv.ctrl.add);
    await tester.pump();
    expect(lv.stops, 0);
    expect(lv.cancels, 0);
    await g.up();
  });

  test('M6: a late stored mode loses to a tap', () {
    final c = VoiceController(
      source: voice,
      api: StockVoiceApi(FakeWriteGateway()),
      kind: 'receipt',
      onDraft: (_) {},
      lang: 'ru',
    );
    c.chooseMode('hold');
    c.restoreMode('toggle');
    expect(c.mode, 'hold');
  });
}
