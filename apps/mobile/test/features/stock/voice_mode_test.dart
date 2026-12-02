// Part 5: toggle and push-to-talk, the big button, the mode remembered.
// The Kazakh strings are a machine draft (for the BA). No microphone.
import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:letflow/auth/auth.dart';
import 'package:letflow/auth/kv_store.dart';
import 'package:letflow/bootstrap/navigation_bootstrap.dart'
    show tenantTokenStoreProvider;
import 'package:letflow/features/stock/voice/voice_panel.dart';
import 'package:letflow/features/stock/voice/voice_source.dart';
import 'package:letflow/i18n/i18n.dart';

import '../../support/fake_write_gateway.dart';
import '../../support/load_test_catalogue.dart';
import 'fakes_voice.dart';

late FakeVoiceSource voice;

Future<void> _panel(
  WidgetTester tester,
  MemoryKv prefs, {
  double width = 390,
  FakeWriteGateway? gateway,
}) async {
  tester.view.physicalSize = Size(width, 2000);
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
            padding: const EdgeInsets.all(16),
            children: [
              VoicePanel(
                gateway: gateway ?? FakeWriteGateway(),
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

  testWidgets('M1: toggle is the default and the button is 72 px high', (
    tester,
  ) async {
    await _panel(tester, MemoryKv());
    final size = tester.getSize(find.byKey(const Key('stock-voice-button')));
    expect(size.height, greaterThanOrEqualTo(72));
    expect(size.width, greaterThan(300));
    expect(find.byKey(const Key('stock-voice-hold')), findsNothing);
  });

  testWidgets('M2: the chosen mode is stored and restored', (tester) async {
    final prefs = MemoryKv();
    await _panel(tester, prefs);
    await tester.tap(find.byKey(const Key('stock-voice-mode-hold')));
    await tester.pumpAndSettle();
    expect(await prefs.read('letflow.voice_mode'), 'hold');
    expect(find.byKey(const Key('stock-voice-hold')), findsOneWidget);
    expect(
      tester.getSize(find.byKey(const Key('stock-voice-hold'))).height,
      greaterThanOrEqualTo(72),
    );
    await _panel(tester, prefs);
    expect(find.byKey(const Key('stock-voice-hold')), findsOneWidget);
    await _panel(tester, MemoryKv()..write('letflow.voice_mode', 'x'));
    expect(find.byKey(const Key('stock-voice-button')), findsOneWidget);
  });

  testWidgets('M3: a release under 0.3 s sends nothing', (tester) async {
    await _panel(tester, MemoryKv()..write('letflow.voice_mode', 'hold'));
    final g = await tester.startGesture(
      tester.getCenter(find.byKey(const Key('stock-voice-hold'))),
    );
    await tester.pump();
    expect(voice.starts, 1);
    await g.up();
    await tester.pump();
    expect(voice.stops, 0);
    expect(voice.cancels, 1);
    expect(find.text(tr('stock.voice.hold.short')), findsOneWidget);
  });

  testWidgets('M4: a long hold records and the release sends', (tester) async {
    final gw = FakeWriteGateway()
      ..on('POST', '/api/v1/modules/stock/voice/draft', [
        {
          'kind': 'receipt',
          'items': <Object>[],
          'location': null,
          'to_location': null,
          'quantity': null,
          'transcript': 'x',
          'dropped': <String>[],
        },
      ]);
    await _panel(
      tester,
      MemoryKv()..write('letflow.voice_mode', 'hold'),
      gateway: gw,
    );
    final g = await tester.startGesture(
      tester.getCenter(find.byKey(const Key('stock-voice-hold'))),
    );
    await tester.pump();
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 350)),
    );
    await g.up();
    await tester.pump();
    expect(voice.stops, 1);
    expect(voice.cancels, 0);
    expect(gw.calls, hasLength(1));
  });

  testWidgets('M5: a cancelled touch discards the recording', (tester) async {
    await _panel(tester, MemoryKv()..write('letflow.voice_mode', 'hold'));
    final g = await tester.startGesture(
      tester.getCenter(find.byKey(const Key('stock-voice-hold'))),
    );
    await tester.pump();
    await g.cancel();
    await tester.pump();
    expect(voice.stops, 0);
    expect(voice.cancels, 1);
  });

  testWidgets('M6: released before the recorder confirmed: nothing sent', (
    tester,
  ) async {
    final slow = _SlowSource();
    voice = slow;
    await _panel(tester, MemoryKv()..write('letflow.voice_mode', 'hold'));
    final g = await tester.startGesture(
      tester.getCenter(find.byKey(const Key('stock-voice-hold'))),
    );
    await tester.pump();
    await g.up();
    await tester.pump();
    slow.gate.complete();
    await tester.pump();
    await tester.pump();
    expect(slow.stops, 0);
    expect(slow.cancels, 1);
    expect(find.text(tr('stock.voice.hold.again')), findsOneWidget);
  });
}

class _SlowSource extends FakeVoiceSource {
  final gate = Completer<void>();

  @override
  Future<VoiceStart> start() async {
    await gate.future;
    return super.start();
  }
}
