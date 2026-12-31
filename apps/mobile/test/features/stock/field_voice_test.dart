import 'dart:convert';

// D-231 (T-3569): the microphone beside a field. Fake recorder, fake gateway.
import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:letflow/auth/auth.dart';
import 'package:letflow/auth/kv_store.dart';
import 'package:letflow/bootstrap/navigation_bootstrap.dart'
    show tenantTokenStoreProvider;
import 'package:letflow/i18n/i18n.dart';
import 'package:letflow/features/stock/documents/document_pickers.dart';
import 'package:letflow/features/stock/documents/documents_providers.dart';
import 'package:letflow/features/stock/voice/field_voice.dart';
import 'package:letflow/features/stock/voice/voice_source.dart';

import '../../support/fake_write_gateway.dart';
import '../../support/load_test_catalogue.dart';
import 'fakes_voice.dart';

const _path = '/api/v1/modules/stock/voice/transcribe';

Map<String, Object?> _answer(
  String match,
  List<(String, String)> c, [
  String t = 'ab 12',
]) => {
  'transcript': t,
  'match': match,
  'candidates': [
    for (final (code, name) in c)
      {'id': 'id-$code', 'code': code, 'name': name, 'score': 1},
  ],
};

void main() {
  setUpAll(loadTestMessageCatalogue);

  test('voice field targets exclude org unit and responsible', () {
    expect(kFieldVoiceTargets, isNot(contains('org_unit')));
    expect(kFieldVoiceTargets, isNot(contains('org_employee')));
  });

  late FakeWriteGateway gw;
  PickerOption? picked;
  String note = 'old';

  Future<void> pump(
    WidgetTester t,
    Object? answer, {
    bool noteMode = false,
    FakeVoiceSource? src,
    String ui = 'ru',
    MemoryKv? prefs,
  }) async {
    gw = FakeWriteGateway()..on('POST', _path, [answer as Object]);
    picked = null;
    note = 'old';
    await t.pumpWidget(
      ProviderScope(
        overrides: [
          stockGatewayProvider.overrideWithValue(gw),
          voiceSourceProvider.overrideWithValue(src ?? FakeVoiceSource()),
          voiceUiLocaleProvider.overrideWithValue(ui),
          tenantTokenStoreProvider.overrideWithValue(
            TenantTokenStore.withBackends(
              tokens: MemoryKv(),
              pointer: prefs ?? MemoryKv(),
            ),
          ),
        ],
        child: MaterialApp(
          home: Scaffold(
            body: noteMode
                ? NoteVoiceField(
                    fieldKey: const Key('n'),
                    initial: note,
                    enabled: true,
                    labelText: 'note',
                    onChanged: (v) => note = v,
                  )
                : FieldMic(
                    target: 'location',
                    onUndoPick: () {
                      final previous = picked;
                      return () => picked = previous;
                    },
                    onPick: (o) => picked = o,
                  ),
          ),
        ),
      ),
    );
  }

  Future<void> speak(WidgetTester t, String target) async {
    final k = find.byKey(Key('stock-field-mic-$target'));
    await t.tap(k);
    await t.pump();
    await t.tap(k);
    await t.pumpAndSettle();
  }

  for (final ui in ['ru', 'kk', 'en']) {
    for (final (phrase, code) in [
      ('эр дэ четыре', 'RD4'),
      ('эл а три', 'LA3'),
      ('эр а двенадцать', 'RA12'),
    ]) {
      testWidgets('$ui: $phrase uses the document speech language', (t) async {
        await pump(
          t,
          _answer('code', [(code, 'Shelf')], phrase),
          ui: ui,
          prefs: MemoryKv()..write('letflow.voice_lang', 'ru'),
        );
        await speak(t, 'location');
        final form = gw.callsTo('POST', _path).single.data as FormData;
        expect(Map.fromEntries(form.fields)['lang'], 'ru');
        expect(Map.fromEntries(form.fields)['target'], 'location');
        expect(picked?.id, 'id-$code');
      });
    }
  }

  testWidgets('reads the latest choice and preserves Kazakh speech', (t) async {
    final prefs = MemoryKv()..write('letflow.voice_lang', 'ru');
    await pump(t, _answer('code', [('LA3', 'Shelf')]), prefs: prefs);
    await prefs.write('letflow.voice_lang', 'kk');
    await speak(t, 'location');
    final form = gw.callsTo('POST', _path).single.data as FormData;
    expect(Map.fromEntries(form.fields)['lang'], 'kk');
    expect(picked?.id, 'id-LA3');
  });

  testWidgets('invalid saved language falls back to the UI language', (
    t,
  ) async {
    await pump(
      t,
      _answer('code', [('LA3', 'Shelf')]),
      ui: 'kk',
      prefs: MemoryKv()..write('letflow.voice_lang', 'en'),
    );
    await speak(t, 'location');
    final form = gw.callsTo('POST', _path).single.data as FormData;
    expect(Map.fromEntries(form.fields)['lang'], 'kk');
  });

  testWidgets('one exact code match selects by itself', (t) async {
    await pump(t, _answer('code', [('A-1', 'Shelf')]));
    await speak(t, 'location');
    expect(picked?.id, 'id-A-1');
    expect(gw.callsTo('POST', _path), hasLength(1));
  });

  testWidgets(
    'a spoken location replaces the filled field and Undo restores it',
    (t) async {
      await pump(t, _answer('code', [('NEW', 'New shelf')]));
      picked = const PickerOption('old', 'Old shelf', {});
      await speak(t, 'location');
      expect(picked?.id, 'id-NEW');
      expect(find.byType(SnackBarAction), findsOneWidget);
      await t.tap(find.byType(SnackBarAction));
      await t.pumpAndSettle();
      expect(picked?.id, 'old');
    },
  );

  testWidgets(
    'several candidates: numbered buttons, nothing picked until tap',
    (t) async {
      await pump(t, _answer('name', [('A-1', 'Shelf'), ('A-2', 'Shelf two')]));
      await speak(t, 'location');
      expect(picked, isNull);
      expect(find.byKey(const Key('stock-field-choice-2')), findsOneWidget);
      await t.tap(find.byKey(const Key('stock-field-choice-2')));
      await t.pumpAndSettle();
      expect(picked?.id, 'id-A-2');
    },
  );

  testWidgets('a name match with one candidate still asks', (t) async {
    await pump(t, _answer('name', [('A-1', 'Shelf')]));
    await speak(t, 'location');
    expect(picked, isNull);
    expect(find.byKey(const Key('stock-field-choice-1')), findsOneWidget);
  });

  testWidgets('nothing found: says what it heard, field keeps its value', (
    t,
  ) async {
    await pump(t, _answer('none', const [], 'zzz'));
    await speak(t, 'location');
    expect(picked, isNull);
    expect(find.textContaining('zzz'), findsOneWidget);
  });

  testWidgets('note: text is added after the old text, Undo restores it', (
    t,
  ) async {
    await pump(t, _answer('none', const [], 'new words'), noteMode: true);
    await speak(t, 'note');
    expect(note, 'old new words');
    await t.tap(find.byType(SnackBarAction));
    await t.pumpAndSettle();
    expect(note, 'old');
  });

  testWidgets('note: a transcript past 500 bytes is cut and says so', (
    t,
  ) async {
    await pump(t, _answer('none', const [], 'ы' * 400), noteMode: true);
    await speak(t, 'note');
    expect(utf8.encode(note).length, lessThanOrEqualTo(500));
    expect(note.startsWith('old ы'), isTrue);
    expect(find.text(tr('stock.fieldvoice.cut')), findsOneWidget);
    expect(find.textContaining('500'), findsNothing);
    expect(cutToBytes('ab', 1), 'a');
  });

  testWidgets('a refused microphone says so and sends nothing', (t) async {
    await pump(
      t,
      _answer('code', const []),
      src: FakeVoiceSource(startResult: const VoicePermissionDenied()),
    );
    await t.tap(find.byKey(const Key('stock-field-mic-location')));
    await t.pumpAndSettle();
    expect(gw.callsTo('POST', _path), isEmpty);
    expect(find.byType(SnackBar), findsOneWidget);
  });
}
