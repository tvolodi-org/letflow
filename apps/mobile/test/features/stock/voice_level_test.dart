// T-3548: level stream, level bar and auto-stop. No microphone, no network.
import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:letflow/auth/auth.dart';
import 'package:letflow/auth/kv_store.dart';
import 'package:letflow/bootstrap/navigation_bootstrap.dart'
    show tenantTokenStoreProvider;
import 'package:letflow/features/stock/voice/record_voice_source.dart';
import 'package:letflow/features/stock/voice/voice_level.dart';
import 'package:letflow/features/stock/voice/voice_panel.dart';
import 'package:letflow/features/stock/voice/voice_source.dart';
import 'package:letflow/features/stock/voice/web_recorder_port.dart';
import 'package:letflow/features/stock/voice/web_voice_source.dart';

import '../../support/load_test_catalogue.dart';
import 'fakes_voice.dart';

class _LevelVoice extends FakeVoiceSource implements LevelSource {
  final ctrl = StreamController<double>.broadcast(sync: true);
  @override
  Stream<double> levels() => ctrl.stream;
  Future<void>? slow;
  @override
  stop() => super.stop().then((b) async {
    await slow;
    return b;
  });
}

class _NativePort extends FakeRecorderPort implements LevelSource {
  @override
  Stream<double> levels() => Stream.value(-30);
}

class _WebPort extends Fake implements WebRecorderPort, LevelSource {
  @override
  Stream<double> levels() => Stream.value(-20);
}

bool _feed(LevelDetector d, List<(double, int)> runs) => [
  for (final (db, count) in runs)
    for (var i = 0; i < count; i++) d.add(db),
].contains(true);

void main() {
  setUpAll(loadTestMessageCatalogue);

  for (final (ms, n) in [(1500, 15), (3000, 30)]) {
    test('A1: speech then a $ms ms pause stops, one sample less not', () {
      final d = LevelDetector(pause: Duration(milliseconds: ms));
      // Early speech counts as the floor drops; -45 restarts the pause.
      final runs = [(-30.0, 5), (-60.0, n - 1), (-45.0, 1), (-60.0, n - 1)];
      expect(_feed(d, runs), isFalse);
      expect(d.add(-160), isTrue); // digital silence counts as quiet
    });
  }

  test('A2: silence, noise, -160 and one loud sample never stop', () {
    for (final runs in <List<(double, int)>>[
      [(-70, 50), (-62, 50), (-70, 50)],
      [(-160, 100)],
      [(-60, 5), (-30, 1), (-60, 50)],
    ]) {
      expect(_feed(LevelDetector(), runs), isFalse, reason: '$runs');
    }
  });

  test('both sources pass the level stream of their recorder on', () async {
    expect(await RecordVoiceSource(_NativePort()).levels().toList(), [-30]);
    expect(await WebVoiceSource(_WebPort()).levels().toList(), [-20]);
    final silent = RecordVoiceSource(FakeRecorderPort());
    expect(await silent.levels().toList(), isEmpty);
  });

  late _LevelVoice voice;
  late HeldGateway gw;

  Future<void> record(WidgetTester tester) async {
    voice = _LevelVoice();
    gw = HeldGateway();
    final kv = MemoryKv();
    final store = TenantTokenStore.withBackends(tokens: kv, pointer: kv);
    final panel = VoicePanel(gateway: gw, kind: 'count', onDraft: (_) {});
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          voiceSourceProvider.overrideWithValue(voice),
          tenantTokenStoreProvider.overrideWithValue(store),
        ],
        child: MaterialApp(
          home: Scaffold(body: SingleChildScrollView(child: panel)),
        ),
      ),
    );
    await tester.tap(find.byKey(const Key('stock-voice-button')));
    await tester.pump();
  }

  Future<void> hear(WidgetTester tester, double db, int count) async {
    List.filled(count, db).forEach(voice.ctrl.add);
    await tester.pump();
  }

  final bar = find.byKey(const Key('stock-voice-level'));
  final stop = find.byKey(const Key('stock-voice-stop'));

  testWidgets('A1: the bar moves, the pause sends once', (tester) async {
    await record(tester);
    await hear(tester, -60, 3);
    await hear(tester, -40, 2);
    expect(tester.widget<LinearProgressIndicator>(bar).value, 0.5);
    await hear(tester, -60, 14);
    expect(voice.stops, 0);
    await hear(tester, -60, 20);
    expect((voice.stops, gw.paths.length), (1, 1));
    expect(voice.ctrl.hasListener, isFalse);
    expect(bar, findsNothing);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('cancel unlistens; a stream error leaves Stop, once', (
    tester,
  ) async {
    await record(tester);
    await tester.tap(find.byKey(const Key('stock-voice-cancel')));
    await tester.pump();
    expect(voice.ctrl.hasListener, isFalse);
    await tester.tap(find.byKey(const Key('stock-voice-button')));
    await tester.pump();
    voice.ctrl.addError(StateError('no levels'));
    await hear(tester, -60, 40);
    expect(gw.paths, isEmpty);
    final slow = Completer<void>();
    voice.slow = slow.future;
    await tester.tap(stop);
    await tester.pump();
    expect(stop, findsNothing); // no second Stop while the recorder stops
    slow.complete();
    await tester.pump();
    expect((voice.stops, gw.paths.length), (1, 1));
    await tester.pumpWidget(const SizedBox());
  });
}
