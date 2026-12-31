// Part 4b: the pause setting (0.5 to 4 s, step 0.5, default 1.5 s, remembered).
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
import 'package:letflow/features/stock/voice/voice_level.dart';
import 'package:letflow/features/stock/voice/voice_panel.dart';
import 'package:letflow/features/stock/voice/voice_source.dart';

import '../../support/fake_write_gateway.dart';
import '../../support/keep_signed_in_harness.dart' show MapStorage;
import '../../support/load_test_catalogue.dart';
import 'fakes_voice.dart';

class _LevelVoice extends FakeVoiceSource implements LevelSource {
  final ctrl = StreamController<double>.broadcast(sync: true);
  @override
  Stream<double> levels() => ctrl.stream;
}

VoiceController _controller(VoiceSource s) => VoiceController(
  source: s,
  api: StockVoiceApi(
    FakeWriteGateway()..on('POST', '/api/v1/modules/stock/voice/draft', [
      {
        'kind': 'receipt',
        'items': <Object>[],
        'location': {'id': 'l-1', 'code': 'L1', 'name': 'Shelf'},
        'dropped': <String>[],
      },
    ]),
  ),
  kind: 'receipt',
  onDraft: (_) {},
  lang: 'ru',
);

/// Speech, then [quiet] silent samples; returns the stops seen.
Future<int> _stopsAfter(int pauseMs, int quiet) async {
  final lv = _LevelVoice();
  final c = _controller(lv)..choosePause(pauseMs);
  await c.startRecording();
  List.filled(5, -30.0).forEach(lv.ctrl.add);
  List.filled(quiet, -60.0).forEach(lv.ctrl.add);
  await Future<void>.delayed(Duration.zero);
  final n = lv.stops;
  c.dispose();
  return n;
}

String _shown(WidgetTester t) =>
    (t.widget(find.byKey(const Key('stock-voice-pause-value'))) as Text).data!;

Future<void> _panel(WidgetTester tester, MemoryKv prefs) async {
  tester.view.physicalSize = const Size(390, 2000);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(
    ProviderScope(
      key: UniqueKey(),
      overrides: [
        stockVoiceOptionsOpenProvider.overrideWith((ref) => true),
        voiceSourceProvider.overrideWithValue(FakeVoiceSource()),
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
                gateway: FakeWriteGateway(),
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

  test('P1: the default is 1.5 s', () {
    expect(_controller(FakeVoiceSource()).pauseMs, 1500);
  });

  test('P2: the setting moves the stop moment', () async {
    expect(await _stopsAfter(500, 5), 1);
    expect(await _stopsAfter(1500, 5), 0);
    expect(await _stopsAfter(1500, 15), 1);
    expect(await _stopsAfter(4000, 15), 0);
    expect(await _stopsAfter(4000, 40), 1);
  });

  test('P3: the bounds and the step hold', () {
    final c = _controller(FakeVoiceSource());
    for (final bad in [0, 400, 4500, 1250, -500]) {
      c.choosePause(bad);
      expect(c.pauseMs, 1500, reason: '$bad');
    }
    c.choosePause(500);
    expect(c.pauseMs, 500);
    c.choosePause(4000);
    expect(c.pauseMs, 4000);
    c.restorePause(1250);
    c.restorePause(null);
    expect(c.pauseMs, 4000);
  });

  test('P4: a late stored value loses to a tap', () {
    final c = _controller(FakeVoiceSource())
      ..choosePause(2000)
      ..restorePause(3000);
    expect(c.pauseMs, 2000);
    expect((_controller(FakeVoiceSource())..restorePause(3000)).pauseMs, 3000);
  });

  testWidgets('P5: the stepper changes and remembers the pause', (
    tester,
  ) async {
    final prefs = MemoryKv();
    await _panel(tester, prefs);
    expect(_shown(tester), startsWith('1.5'));
    await tester.tap(find.byKey(const Key('stock-voice-pause-more')));
    await tester.pumpAndSettle();
    expect(_shown(tester), startsWith('2.0'));
    expect(await prefs.read('letflow.voice_pause'), '2000');
    await _panel(tester, prefs);
    expect(_shown(tester), startsWith('2.0'));
    await tester.tap(find.byKey(const Key('stock-voice-pause-less')));
    await tester.pumpAndSettle();
    expect(_shown(tester), startsWith('1.5'));
  });

  test('P6: the preference round-trips through the web store', () async {
    final store = TenantTokenStore.withBackends(
      tokens: MemoryKv(),
      pointer: WebPointerKv(MapStorage()),
    );
    expect(await readVoicePausePref(store), isNull);
    await writeVoicePausePref(store, 2500);
    expect(await readVoicePausePref(store), 2500);
  });
}
