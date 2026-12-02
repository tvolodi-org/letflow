// Part 5: toggle/hold modes, big button. Kazakh: machine draft (BA).
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:letflow/auth/auth.dart';
import 'package:letflow/auth/kv_store.dart';
import 'package:letflow/auth/web_pointer_kv.dart';
import 'package:letflow/bootstrap/navigation_bootstrap.dart'
    show tenantTokenStoreProvider;
import 'dart:async';

import 'package:letflow/features/stock/voice/voice_api.dart';
import 'package:letflow/features/stock/voice/voice_controller.dart';
import 'package:letflow/features/stock/voice/voice_panel.dart';
import 'package:letflow/features/stock/voice/voice_source.dart';
import 'package:letflow/features/stock/voice/voice_level.dart';
import 'package:letflow/i18n/i18n.dart';

import '../../support/fake_write_gateway.dart';
import '../../support/load_test_catalogue.dart';
import 'fakes_voice.dart';

class _MapStorage implements StringStorage {
  final m = <String, String>{};
  @override
  String? getItem(String key) => m[key];
  @override
  void setItem(String key, String value) => m[key] = value;
  @override
  void removeItem(String key) => m.remove(key);
}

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

void main() {
  setUpAll(loadTestMessageCatalogue);
  setUp(() => voice = FakeVoiceSource());
  MemoryKv holdPrefs() => MemoryKv()..write('letflow.voice_mode', 'hold');

  testWidgets('M1: toggle default, 72 px button; the mode is remembered', (
    tester,
  ) async {
    final prefs = MemoryKv();
    await _panel(tester, prefs);
    final size = tester.getSize(find.byKey(const Key('stock-voice-button')));
    expect(size.height, greaterThanOrEqualTo(72));
    expect(size.width, greaterThan(300));
    await tester.tap(find.byKey(const Key('stock-voice-mode-hold')));
    await tester.pumpAndSettle();
    expect(await prefs.read('letflow.voice_mode'), 'hold');
    await _panel(tester, prefs);
    expect(tester.getSize(find.byKey(_hold)).height, greaterThanOrEqualTo(72));
  });

  testWidgets('M2: a release under 0.3 s sends nothing', (tester) async {
    await _panel(tester, holdPrefs());
    final g = await tester.startGesture(tester.getCenter(find.byKey(_hold)));
    await tester.pump();
    expect(voice.starts, 1);
    await g.up();
    await tester.pump();
    expect(voice.stops, 0);
    expect(voice.cancels, 1);
    expect(find.text(tr('stock.voice.hold.short')), findsOneWidget);
  });

  testWidgets('M3: a long hold sends on release; a cancelled touch drops', (
    tester,
  ) async {
    await _panel(tester, holdPrefs());
    var g = await tester.startGesture(tester.getCenter(find.byKey(_hold)));
    await tester.pump();
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 350)),
    );
    await g.up();
    await tester.pump();
    expect(voice.stops, 1);
    await tester.pumpAndSettle();
    g = await tester.startGesture(tester.getCenter(find.byKey(_hold)));
    await tester.pump();
    await g.cancel();
    await tester.pump();
    expect(voice.stops, 1);
    expect(voice.cancels, 1);
  });

  testWidgets('M4: a release before the recorder confirmed sends nothing', (
    tester,
  ) async {
    voice.startGate = Completer<void>();
    await _panel(tester, holdPrefs());
    final g = await tester.startGesture(tester.getCenter(find.byKey(_hold)));
    await tester.pump();
    await g.up();
    await tester.pump();
    voice.startGate!.complete();
    await tester.pumpAndSettle();
    expect(voice.stops, 0);
    expect(voice.cancels, 1);
    expect(find.text(tr('stock.voice.hold.again')), findsOneWidget);
  });

  testWidgets('M5: the hold button swallows a long press; no again in hold', (
    tester,
  ) async {
    Future<void> holdLong() async {
      final g = await tester.startGesture(tester.getCenter(find.byKey(_hold)));
      await tester.pump();
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 350)),
      );
      await g.up();
      await tester.pumpAndSettle();
    }

    await _panel(tester, holdPrefs());
    expect(find.byKey(const Key('stock-voice-hold-gesture')), findsOneWidget);
    await holdLong();
    // The pending-draft row is on screen, and carries no 'again' in hold.
    expect(find.byKey(const Key('stock-voice-apply')), findsOneWidget);
    expect(find.byKey(const Key('stock-voice-again')), findsNothing);
  });

  testWidgets('M5b: toggle mode keeps the again button', (tester) async {
    await _panel(tester, MemoryKv());
    await tester.tap(find.byKey(const Key('stock-voice-button')));
    await tester.pump();
    await tester.tap(find.byKey(const Key('stock-voice-stop')));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('stock-voice-apply')), findsOneWidget);
    expect(find.byKey(const Key('stock-voice-again')), findsOneWidget);
  });

  test('M7: the browser store round-trips the mode key', () async {
    final store = TenantTokenStore.withBackends(
      tokens: MemoryKv(),
      pointer: WebPointerKv(_MapStorage()),
    );
    await writeVoiceModePref(store, 'hold');
    expect(await readVoiceModePref(store), 'hold');
  });

  testWidgets('M8: in hold mode a pause never sends while held', (
    tester,
  ) async {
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
    await g.cancel();
    await tester.pump();
  });

  test('M6: a late stored mode never overrides a tapped one', () {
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
    final d = VoiceController(
      source: voice,
      api: StockVoiceApi(FakeWriteGateway()),
      kind: 'receipt',
      onDraft: (_) {},
      lang: 'ru',
    )..restoreMode('hold');
    expect(d.mode, 'hold');
  });
}
