// REQ-747 (D3c): voice on the count screen and the stock document forms,
// against a fake gateway and a fake voice source. No microphone, no network.
import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:letflow/api/api_client.dart';
import 'package:letflow/api/api_error.dart';
import 'package:letflow/auth/auth.dart';
import 'package:letflow/auth/kv_store.dart';
import 'package:letflow/auth/web_pointer_kv.dart';
import 'package:letflow/bootstrap/navigation_bootstrap.dart'
    show tenantTokenStoreProvider;
import 'package:letflow/features/codes/scan_source.dart';
import 'package:letflow/features/stock/count_detail_screen.dart';
import 'package:letflow/features/stock/documents/document_kinds.dart';
import 'package:letflow/features/stock/documents/document_form_controller.dart';
import 'package:letflow/features/stock/documents/document_draft.dart';
import 'package:letflow/features/stock/documents/document_pickers.dart';
import 'package:letflow/features/stock/documents/documents_api.dart';
import 'package:letflow/features/stock/voice/voice_models.dart';
import 'package:letflow/features/stock/documents/documents_providers.dart'
    as docs;
import 'package:letflow/features/stock/stock.dart';
import 'package:letflow/features/stock/stock_providers.dart' as counts;
import 'package:letflow/features/stock/voice/voice_api.dart';
import 'package:letflow/features/stock/voice/voice_language.dart';
import 'package:letflow/features/stock/voice/voice_panel.dart';
import 'package:letflow/features/stock/voice/voice_source.dart';
import 'package:letflow/i18n/i18n.dart';
import 'package:letflow/renderers/renderer_state_view.dart';

import '../../support/fake_put_capable_http_gateway.dart' as put;
import '../../support/fake_write_gateway.dart';
import '../../support/load_test_catalogue.dart';
import '../codes/fakes.dart';
import 'fakes_voice.dart';

const _loc = '11111111-1111-4111-8111-111111111111';
const _item = '22222222-2222-4222-8222-222222222222';
const _item2 = '44444444-4444-4444-8444-444444444444';
const _unit = '33333333-3333-4333-8333-333333333333';
const _query = '/api/v1/entities/query';

late FakeVoiceSource voice;
late FakeScanSource scan;
late FakeWriteGateway gw;

Map<String, dynamic> _draft({
  String kind = 'count',
  List<String> items = const [_item],
  String? quantity = '7.5',
  bool withLocation = true,
  bool withTo = false,
  String? notice,
  String? lineStatus,
}) => {
  'kind': kind,
  'items': [
    for (final id in items)
      {
        'id': id,
        'code': 'C-$id'.substring(0, 5),
        'name': 'Bolt',
        'base_unit': 'pcs',
      },
  ],
  'location': withLocation ? {'id': _loc, 'code': 'L1', 'name': 'Shelf'} : null,
  'to_location': withTo
      ? {'id': 'location_node-2', 'code': 'L2', 'name': 'Rack'}
      : null,
  'quantity': quantity,
  'transcript': 'seven and a half bolts',
  'dropped': <String>[],
  'notice': ?notice,
  if (lineStatus != null) 'lines_version': 1,
  if (lineStatus != null)
    'lines': [
      {'status': lineStatus, 'quantity': quantity},
    ],
};

Map<String, dynamic> _line({int no = 1, String item = _item}) => {
  'line_no': no,
  'location_id': _loc,
  'catalog_item_id': item,
  'unit_ref': _unit,
  'book_quantity': '5.000',
  'counted_quantity': '2.500',
};

String? _ui;

void _ru(WidgetTester tester) => _ui = 'ru';

void _kk(WidgetTester tester) => _ui = 'kk';

void _big(WidgetTester tester, [Size size = const Size(900, 9000)]) {
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
}

// -- count screen -----------------------------------------------------------------

late put.FakePutCapableHttpGateway cg;

Future<void> _count(
  WidgetTester tester, {
  Object? Function(put.RecordedCall)? voiceAnswer,
  String status = 'counting',
  List<Map<String, dynamic>>? lines,
}) async {
  _big(tester);
  cg = put.FakePutCapableHttpGateway((c) {
    if (c.path.contains('/voice/')) return voiceAnswer!(c);
    if (c.method == 'PUT') return {..._line(), 'counted_quantity': '7.5'};
    if (c.path.endsWith('/lines')) {
      return {
        'rows': lines ?? [_line()],
        'next_cursor': null,
      };
    }
    return {'id': 'c1', 'status': status, 'number': 'N-7'};
  });
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        scanSourceProvider.overrideWithValue(() => scan),
        counts.stockGatewayProvider.overrideWithValue(cg),
        stockVoiceOptionsOpenProvider.overrideWith((ref) => true),
        voiceSourceProvider.overrideWithValue(voice),
        voiceUiLocaleProvider.overrideWithValue(_ui),
      ],
      child: const MaterialApp(home: CountDetailScreen(countId: 'c1')),
    ),
  );
  await tester.pumpAndSettle();
}

Future<void> _speak(WidgetTester tester) async {
  await tester.tap(find.byKey(const Key('stock-voice-button')));
  await tester.pumpAndSettle();
  await tester.tap(find.byKey(const Key('stock-voice-stop')));
  await tester.pumpAndSettle();
  await _apply(tester);
}

Future<void> _apply(WidgetTester tester) async {
  if (find.byKey(const Key('stock-voice-apply')).evaluate().isNotEmpty) {
    await _tap(tester, 'stock-voice-apply');
  }
}

/// Stops while the answer is held: the sending spinner never settles.
Future<void> _stopHeld(WidgetTester tester) async {
  await tester.tap(find.byKey(const Key('stock-voice-stop')));
  await tester.pump();
}

Future<void> _type(WidgetTester tester, String text) async {
  await tester.enterText(find.byKey(const Key('stock-voice-text')), text);
  await tester.pump();
  await tester.tap(find.byKey(const Key('stock-voice-text-send')));
  await tester.pumpAndSettle();
  await _apply(tester);
}

Future<void> _send(WidgetTester tester, String text) async {
  await tester.enterText(find.byKey(const Key('stock-voice-text')), text);
  await tester.pump();
  await tester.tap(find.byKey(const Key('stock-voice-text-send')));
  await tester.pumpAndSettle();
}

// -- panel alone: language default and memory -------------------------------------

class _BrokenKv implements KvStore {
  @override
  Future<String?> read(String key) async => throw StateError('read');
  @override
  Future<void> write(String key, String value) async =>
      throw StateError('write');
  @override
  Future<void> delete(String key) async {}
}

/// Answers a read only when [done] is completed (a late read).
class _SlowKv extends MemoryKv {
  final done = Completer<String?>();
  @override
  Future<String?> read(String key) => done.future;
}

Future<void> _panel(
  WidgetTester tester,
  KvStore prefs, [
  HeldGateway? g,
  String kind = 'count',
]) async {
  _big(tester);
  await tester.pumpWidget(
    ProviderScope(
      key: UniqueKey(),
      overrides: [
        stockVoiceOptionsOpenProvider.overrideWith((ref) => true),
        voiceSourceProvider.overrideWithValue(voice),
        voiceUiLocaleProvider.overrideWithValue(_ui),
        tenantTokenStoreProvider.overrideWithValue(
          TenantTokenStore.withBackends(tokens: MemoryKv(), pointer: prefs),
        ),
      ],
      child: MaterialApp(
        home: Scaffold(
          body: VoicePanel(gateway: g ?? gw, kind: kind, onDraft: (_) {}),
        ),
      ),
    ),
  );
  await tester.pumpAndSettle();
}

/// A microphone whose start is answered only when [gate] completes.
class _SlowStart extends FakeVoiceSource {
  final gate = Completer<void>();
  @override
  Future<VoiceStart> start() async {
    await gate.future;
    return super.start();
  }
}

/// The status line shows this state: its icon and its text.
void _status(String state, String text) {
  expect(find.byKey(Key('stock-voice-icon-$state')), findsOneWidget);
  expect(
    find.descendant(
      of: find.byKey(const Key('stock-voice-status')),
      matching: find.textContaining(text),
    ),
    findsOneWidget,
  );
}

String _selected(WidgetTester tester) {
  final label = find.byKey(const Key('stock-voice-example'));
  return tester.widget<Text>(label).data!.contains('орын') ? 'kk' : 'ru';
}

Future<void> _setGui(WidgetTester t, String lang) async {
  setUserUiLocale(lang);
  await t.pumpAndSettle();
}

// -- document form ----------------------------------------------------------------

Object? _queryAnswer(Object? data) {
  final body = data as Map;
  final entity = body['entity_type'] as String;
  final filters = (body['filters'] as List).cast<Map>();
  final byId = filters.where((f) => f['field'] == 'record_id');
  if (byId.isNotEmpty) {
    final id = byId.first['value'] as String;
    return {
      'items': [
        {
          'record_id': id,
          'field_values': {'name': 'Bolt', 'code': 'B', 'base_uom_id': 'uom-9'},
        },
      ],
    };
  }
  return {
    'items': [
      for (final n in [1, 2])
        {
          'record_id': '$entity-$n',
          'field_values': {'name': '$entity $n', 'code': '$entity $n'},
        },
    ],
  };
}

Future<void> _form(WidgetTester tester, String kind) async {
  _big(tester);
  gw.on('POST', _query, [_queryAnswer]);
  final router = GoRouter(
    initialLocation: '$kStockDocumentsPath/new/$kind',
    routes: stockRoutes(),
  );
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        docs.stockGatewayProvider.overrideWithValue(gw),
        scanSourceProvider.overrideWithValue(() => scan),
        stockVoiceOptionsOpenProvider.overrideWith((ref) => true),
        voiceSourceProvider.overrideWithValue(voice),
        voiceUiLocaleProvider.overrideWithValue(_ui),
      ],
      child: MaterialApp.router(routerConfig: router),
    ),
  );
  await tester.pumpAndSettle();
}

Future<void> _tap(WidgetTester tester, String key) async {
  await tester.ensureVisible(find.byKey(Key(key)));
  await tester.tap(find.byKey(Key(key)));
  await tester.pumpAndSettle();
}

Future<void> _pick(WidgetTester tester, String field, String option) async {
  await _tap(tester, field);
  await _tap(tester, 'stock-doc-option-$option');
}

/// Picks every header field of [kind] except the keys voice fills.
Future<void> _pickHeader(
  WidgetTester tester,
  DocKind kind,
  Set<String> skip,
) async {
  for (final f in documentKindSpecs[kind]!.fields) {
    if (skip.contains(f.key)) continue;
    if (f.input == FieldInput.pick) {
      await _pick(tester, 'stock-doc-field-${f.key}', '${f.entity}-1');
    }
  }
}

class _MapStorage implements StringStorage {
  final m = <String, String>{};
  @override
  String? getItem(String key) => m[key];
  @override
  void setItem(String key, String value) => m[key] = value;
  @override
  void removeItem(String key) => m.remove(key);
}

ButtonStyleButton _btn(WidgetTester tester, String key) =>
    tester.widget<ButtonStyleButton>(find.byKey(Key(key)));

List<RecordedCall> _writes() => gw.calls
    .where(
      (c) =>
          c.method != 'GET' && !c.path.contains('/voice/') && c.path != _query,
    )
    .toList();

String _msg(WidgetTester tester) =>
    tester.widget<Text>(find.byKey(const Key('stock-voice-message'))).data!;

void main() {
  setUpAll(loadTestMessageCatalogue);
  setUp(() {
    voice = FakeVoiceSource();
    scan = FakeScanSource();
    gw = FakeWriteGateway();
    _ui = null;
    setUserUiLocale(null);
  });

  group('api layer', () {
    test('F8: buildFileUploadFormData carries extra text fields', () {
      final withFields =
          buildFileUploadFormData(
                bytes: [1, 2],
                fileName: 'a.m4a',
                contentType: 'audio/mp4',
                partName: 'audio',
                fields: {'lang': 'kk'},
              )
              as FormData;
      expect(withFields.fields.map((e) => '${e.key}=${e.value}'), ['lang=kk']);
      expect(withFields.files.single.key, 'audio');
      final plain =
          buildFileUploadFormData(bytes: [1], fileName: 'f', contentType: 'a/b')
              as FormData;
      expect(plain.fields, isEmpty);
      expect(plain.files.single.key, 'file');
    });
  });

  testWidgets('H3: the example is in the phrase language, by form', (t) async {
    String shown() =>
        t.widget<Text>(find.byKey(const Key('stock-voice-example'))).data!;
    for (final ui in ['ru', 'en']) {
      _ui = ui;
      for (final (kind, ru, kk) in [
        ('receipt', 'место RA12, позиция', 'орын RA12, позиция'),
        ('issue', 'со места RA12', 'RA12 орнынан'),
        ('transfer', 'с места RA12 на место RB03', 'RA12 орнынан RB03 орнына'),
        ('write_off', '2 штуки', '2 дана'),
        ('count', 'место RA12, позиция', 'орын RA12, позиция'),
      ]) {
        setUserUiLocale(ui);
        await _panel(t, MemoryKv(), null, kind);
        expect(shown(), contains(ru));
        // An open form's phrase carries no kind word (the form's kind is sent).
        expect(
          shown(),
          isNot(matches(RegExp('приход|расход|переместил|по факту|списание'))),
        );
        expect(find.byKey(const Key('stock-voice-kk-draft')), findsNothing);
        await _setGui(t, 'kk');
        expect(shown(), contains(kk));
        expect(
          shown(),
          isNot(matches(RegExp('кіріс|шығыс|ауыстырдым|санадым|есептен'))),
        );
        // A Kazakh example is marked as a draft in any app language.
        expect(find.byKey(const Key('stock-voice-kk-draft')), findsOneWidget);
      }
    }
    for (final (lang, part) in [
      ('en', 'not filled by voice'),
      ('ru', 'голосом не заполняются'),
      ('kk', 'дауыс толтырмайды'),
    ]) {
      expect(tr('stock.voice.fills', uiLocale: lang), contains(part));
    }
  });

  group('I heard and empty answers', () {
    Future<HeldGateway> answer(
      WidgetTester tester,
      String kind,
      Map<String, dynamic> body,
    ) async {
      final g = HeldGateway();
      await _panel(tester, MemoryKv(), g, kind);
      await _tap(tester, 'stock-voice-button');
      await _stopHeld(tester);
      g.release(body);
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('stock-voice-example')), findsOneWidget);
      return g;
    }

    String heard(WidgetTester tester) => tester
        .widget<Text>(find.byKey(const Key('stock-voice-transcript')))
        .data!;

    testWidgets('H1: the words stay until the next start', (tester) async {
      await answer(tester, 'count', _draft());
      expect(heard(tester), 'I heard: seven and a half bolts');
      await _tap(tester, 'stock-voice-button');
      expect(find.byKey(const Key('stock-voice-transcript')), findsNothing);
    });

    testWidgets('H1: an empty transcript says nothing was heard', (
      tester,
    ) async {
      await answer(tester, 'count', {
        ..._draft(kind: 'unknown', items: [], quantity: null),
        'transcript': '  ',
      });
      expect(heard(tester), 'I heard: nothing');
      _status('nothing', 'Nothing filled');
    });

    for (final (form, said, text) in [
      ('receipt', 'issue', 'You said: Issue. This form is: Receipt.'),
      ('receipt', 'count', 'You said: Count. This form is: Receipt.'),
      ('count', 'transfer', 'You said: Transfer. This form is: Count.'),
      ('receipt', 'unknown', 'no kind word'),
    ]) {
      testWidgets('H1: a $said answer on a $form form', (tester) async {
        await answer(tester, form, _draft(kind: said));
        expect(heard(tester), contains('seven'));
        _status('nothing', text);
      });
    }

    for (final (form, to) in [('receipt', false), ('transfer', true)]) {
      testWidgets('H2: a $form draft with only a place says so', (
        tester,
      ) async {
        await answer(
          tester,
          form,
          _draft(
            kind: form,
            items: [],
            quantity: null,
            withLocation: !to,
            withTo: to,
          ),
        );
        _status('nothing', 'Only the place was filled. Say the item');
      });
    }
  });

  group('requests', () {
    testWidgets('A1: recognized audio waits for enabled review actions', (
      t,
    ) async {
      var applied = 0;
      _big(t, const Size(390, 1000));
      gw.on('POST', '/api/v1/modules/stock/voice/draft', [_draft()]);
      await t.pumpWidget(
        ProviderScope(
          overrides: [
            stockVoiceOptionsOpenProvider.overrideWith((ref) => true),
            voiceSourceProvider.overrideWithValue(voice),
          ],
          child: MaterialApp(
            home: Scaffold(
              body: SingleChildScrollView(
                child: VoicePanel(
                  gateway: gw,
                  kind: 'count',
                  onDraft: (_) => applied++,
                ),
              ),
            ),
          ),
        ),
      );
      await t.pumpAndSettle();
      await _tap(t, 'stock-voice-button');
      await _tap(t, 'stock-voice-stop');
      for (final action in ['apply', 'edit', 'again', 'discard']) {
        expect(
          t
              .widget<ButtonStyleButton>(find.byKey(Key('stock-voice-$action')))
              .onPressed,
          isNotNull,
        );
        expect(
          t.getSize(find.byKey(Key('stock-voice-$action'))).height,
          greaterThanOrEqualTo(48),
        );
      }
      expect(applied, 0);
      expect(
        t
            .widget<TextButton>(find.byKey(const Key('stock-voice-text-send')))
            .onPressed,
        isNotNull,
      );
      await _tap(t, 'stock-voice-edit');
      expect(
        t
            .widget<TextField>(find.byKey(const Key('stock-voice-text')))
            .controller!
            .text,
        'seven and a half bolts',
      );
      gw.on('POST', '/api/v1/modules/stock/voice/draft-text', [_draft()]);
      await _type(t, 'eight bolts');
      expect(applied, 1);
      await _tap(t, 'stock-voice-button');
      await _tap(t, 'stock-voice-stop');
      await _tap(t, 'stock-voice-discard');
      expect(find.byKey(const Key('stock-voice-transcript')), findsNothing);
      expect(applied, 1);
      await _tap(t, 'stock-voice-button');
      await _tap(t, 'stock-voice-stop');
      await _tap(t, 'stock-voice-again');
      expect(voice.starts, 4);
      expect(find.byKey(const Key('stock-voice-transcript')), findsNothing);
      await _tap(t, 'stock-voice-cancel');
    });

    test(
      'A2: applying preserves all typed fields and never supplies parties or date',
      () async {
        gw.on('POST', _query, [_queryAnswer]);
        for (final kind in [DocKind.receipt, DocKind.issue, DocKind.transfer]) {
          final header = {
            'location_id': 'manual',
            'from_location_id': 'from',
            'to_location_id': 'to',
            'org_unit_id': 'org',
            'responsible_id': 'person',
            'received_on': '2026-01-02',
          };
          final c = DocFormController(
            api: StockDocumentsApi(gw),
            pickers: PickerLoader(gw),
            draft: DocDraft(
              kind: kind,
              eventTime: '2026-01-02T00:00:00Z',
              header: header,
              lines: const [DocLine(uom: 'typed-unit', lot: 'typed-lot')],
            ),
          );
          addTearDown(c.dispose);
          final d = VoiceDraft.fromJson(_draft(kind: kind.wire, withTo: true));
          final wrong = VoiceDraft.fromJson(_draft(kind: 'unknown'));
          expect(await c.applyVoiceDraft(wrong), 'stock.voice.status.noKind');
          expect(c.draft.lines.first.item, isEmpty);
          await c.applyVoiceDraft(d);
          // D-254: a spoken place replaces the filled one (last said wins);
          // org unit, responsible and date are never filled by voice.
          final kept = {...c.draft.header}
            ..removeWhere((k, _) => k.endsWith('location_id'));
          expect(
            kept,
            {...header}..removeWhere((k, _) => k.endsWith('location_id')),
          );
          expect(c.draft.lines.first.uom, 'typed-unit');
          expect(c.draft.lines.first.lot, 'typed-lot');
          expect(c.draft.lines.last.item, _item);
          expect(c.draft.eventTime, '2026-01-02T00:00:00Z');
          c.draft = DocDraft(kind: kind, eventTime: 'unchanged');
          await c.applyVoiceDraft(d);
          expect(c.draft.value('org_unit_id'), isEmpty);
          expect(c.draft.value('responsible_id'), isEmpty);
          expect(c.draft.value('received_on'), isEmpty);
          expect(c.draft.eventTime, 'unchanged');
          c.draft = DocDraft(kind: kind, eventTime: 'unchanged');
          gw.on('POST', _query, [
            (Object? data) {
              c.setLine(0, const DocLine(lot: 'typed-during-lookup'));
              return _queryAnswer(data);
            },
          ]);
          await c.applyVoiceDraft(d);
          expect(c.draft.lines.first.lot, 'typed-during-lookup');
          gw.on('POST', _query, [_queryAnswer]);
        }
        expect(_writes(), isEmpty);
      },
    );

    test(
      'F1: a filled place is replaced and listed; a no-op says why',
      () async {
        gw.on('POST', _query, [_queryAnswer]);
        final c = DocFormController(
          api: StockDocumentsApi(gw),
          pickers: PickerLoader(gw),
          draft: DocDraft(
            kind: DocKind.receipt,
            eventTime: '2026-01-02T00:00:00Z',
            header: const {'location_id': 'manual'},
            lines: const [DocLine()],
          ),
        );
        addTearDown(c.dispose);
        final d = VoiceDraft.fromJson(_draft(kind: 'receipt'));
        expect(await c.applyVoiceDraft(d), isNull);
        expect(c.voiceApplied, contains('place'));
        expect(c.voiceApplied, contains('item'));
        final none = VoiceDraft.fromJson({
          'kind': 'receipt',
          'items': <Object?>[],
        });
        expect(await c.applyVoiceDraft(none), 'stock.voice.status.noChange');
      },
    );

    testWidgets('R1/R3/R4: audio goes out once with part, lang; button off', (
      tester,
    ) async {
      _kk(tester);
      await _count(tester, voiceAnswer: (_) => _draft());
      await _speak(tester);
      final call = cg.where('POST', '/voice/draft').single;
      final form = call.data as FormData;
      expect(form.fields.map((e) => '${e.key}=${e.value}'), ['lang=kk']);
      final part = form.files.single;
      expect(part.key, 'audio');
      expect(part.value.filename, 'voice.m4a');
      expect(part.value.contentType.toString(), 'audio/mp4');
      expect(await part.value.finalize().expand((b) => b).toList(), [1, 2, 3]);
    });

    testWidgets('R2: the typed phrase is sent unchanged with lang', (
      tester,
    ) async {
      _kk(tester);
      await _count(tester, voiceAnswer: (_) => _draft());
      await _type(tester, '  Болт  ЕКІ ');
      final call = cg.where('POST', '/voice/draft-text').single;
      expect(call.data, {'text': '  Болт  ЕКІ ', 'lang': 'kk'});
      expect(voice.starts, 0);
    });

    testWidgets('R4: English app: the mic works at once, in Russian', (
      tester,
    ) async {
      _ui = 'en';
      await _count(tester, voiceAnswer: (_) => _draft());
      await _speak(tester);
      final form = cg.where('POST', '/voice/draft').single.data as FormData;
      expect(form.fields.map((e) => '${e.key}=${e.value}'), ['lang=ru']);
      await _setGui(tester, 'kk');
      await _type(tester, 'two bolts');
      expect(
        (cg.where('POST', '/voice/draft-text').single.data as Map)['lang'],
        'kk',
      );
    });

    testWidgets('R3: the mic button is off while a request runs', (
      tester,
    ) async {
      _ru(tester);
      _big(tester);
      final held = HeldGateway();
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            stockVoiceOptionsOpenProvider.overrideWith((ref) => true),
            voiceSourceProvider.overrideWithValue(voice),
            voiceUiLocaleProvider.overrideWithValue(_ui),
          ],
          child: MaterialApp(
            home: Scaffold(
              body: VoicePanel(gateway: held, kind: 'count', onDraft: (_) {}),
            ),
          ),
        ),
      );
      await _tap(tester, 'stock-voice-button');
      await _stopHeld(tester);
      // The request is held: the button is disabled and shows "sending".
      final button = tester.widget<ButtonStyleButton>(
        find.byKey(const Key('stock-voice-button')),
      );
      expect(button.onPressed, isNull);
      expect(held.paths.where((p) => p != _query), [kVoiceDraftPath]);
      held.release(_draft());
      await tester.pumpAndSettle();
      expect(
        tester
            .widget<ButtonStyleButton>(
              find.byKey(const Key('stock-voice-button')),
            )
            .onPressed,
        isNotNull,
      );
    });
  });

  group('language', () {
    testWidgets('D254: GUI wins over the old voice preference, no chips', (
      t,
    ) async {
      _ui = 'kk';
      gw.on('POST', '/api/v1/modules/stock/voice/draft-text', [_draft()]);
      await _panel(t, MemoryKv()..write('letflow.voice_lang', 'ru'));
      await _type(t, 'bolts');
      expect(
        (gw.callsTo('POST', '/api/v1/modules/stock/voice/draft-text').last.data
            as Map)['lang'],
        'kk',
      );
      expect(find.byKey(const Key('stock-voice-lang')), findsNothing);
    });
    test('L1: app ru/kk, else first ru/kk device language, else ru', () {
      expect(defaultVoiceLang('kk', ['ru-RU']), 'kk');
      expect(defaultVoiceLang('ru', ['kk-KZ']), 'ru');
      expect(defaultVoiceLang('en', ['en-US', 'kk-KZ', 'ru-RU']), 'kk');
      expect(defaultVoiceLang('en', ['RU']), 'ru');
      expect(defaultVoiceLang('en', ['en-US', 'de-DE']), 'ru');
      expect(defaultVoiceLang('en', const []), 'ru');
    });

    testWidgets('L1: English, nothing stored: Speak shows, ru selected', (
      tester,
    ) async {
      _ui = 'en';
      await _panel(tester, MemoryKv());
      expect(find.byKey(const Key('stock-voice-button')), findsOneWidget);
      expect(_selected(tester), 'ru');
    });

    testWidgets('L2: GUI choice is used by a new panel', (tester) async {
      _ru(tester);
      final prefs = MemoryKv();
      await _panel(tester, prefs);
      expect(await prefs.read('letflow.voice_lang'), isNull);
      await _setGui(tester, 'kk');
      expect(userUiLocale.value, 'kk');
      _ui = 'kk';
      await _panel(tester, prefs);
      expect(_selected(tester), 'kk');
    });

    testWidgets('L2: a failing or foreign stored value changes nothing', (
      tester,
    ) async {
      _kk(tester);
      await _panel(tester, MemoryKv()..write('letflow.voice_lang', 'de'));
      expect(_selected(tester), 'kk');
      await _panel(tester, _BrokenKv());
      expect(_selected(tester), 'kk');
      await _setGui(tester, 'ru');
      expect(_selected(tester), 'ru');
      expect(tester.takeException(), isNull);
    });

    testWidgets('L2: a late old preference never overrides the GUI', (
      tester,
    ) async {
      _ru(tester);
      final prefs = _SlowKv();
      await _panel(tester, prefs);
      await _setGui(tester, 'ru');
      prefs.done.complete('kk');
      await tester.pumpAndSettle();
      expect(_selected(tester), 'ru');
    });

    test('L2: the browser store accepts the voice language key', () async {
      final store = TenantTokenStore.withBackends(
        tokens: MemoryKv(),
        pointer: WebPointerKv(_MapStorage()),
      );
      await writeVoiceLangPref(store, 'kk');
      expect(await readVoiceLangPref(store), 'kk');
    });

    testWidgets('L2: no voice language chips while listening and sending', (
      tester,
    ) async {
      _ru(tester);
      final held = HeldGateway();
      await _panel(tester, MemoryKv(), held);
      await _tap(tester, 'stock-voice-button');
      expect(find.byKey(const Key('stock-voice-lang')), findsNothing);
      await _stopHeld(tester);
      expect(find.byKey(const Key('stock-voice-lang')), findsNothing);
      held.release(_draft());
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('stock-voice-lang')), findsNothing);
    });

    testWidgets('L3: an empty typed field disables Send phrase', (
      tester,
    ) async {
      _ru(tester);
      await _panel(tester, MemoryKv());
      TextButton send() => tester.widget<TextButton>(
        find.byKey(const Key('stock-voice-text-send')),
      );
      expect(send().onPressed, isNull);
      await tester.enterText(find.byKey(const Key('stock-voice-text')), 'x');
      await tester.pump();
      expect(send().onPressed, isNotNull);
      await tester.enterText(find.byKey(const Key('stock-voice-text')), '');
      await tester.pump();
      expect(send().onPressed, isNull);
    });
  });

  group('status line', () {
    testWidgets('S1: ready, waiting, listening, sending, understood', (
      tester,
    ) async {
      final mic = _SlowStart();
      voice = mic;
      final g = HeldGateway();
      await _panel(tester, MemoryKv(), g);
      _status('ready', 'Ready. Press Speak');
      await tester.tap(find.byKey(const Key('stock-voice-button')));
      await tester.pump();
      _status('starting', 'Waiting for the microphone');
      expect(_btn(tester, 'stock-voice-button').onPressed, isNull);
      expect(find.byKey(const Key('stock-voice-lang')), findsNothing);
      mic.gate.complete();
      await tester.pump();
      _status('listening', 'Recording');
      await _stopHeld(tester);
      _status('sending', 'Sending');
      await tester.pump(const Duration(seconds: 10));
      _status('sending', 'Still working');
      g.release(_draft());
      await tester.pumpAndSettle();
      await tester.pump(const Duration(seconds: 10)); // no late notice
      _status('understood', 'Understood');
    });

    for (final (name, body, state, text) in [
      ('no quantity', _draft(quantity: null), 'understood', 'Item found'),
      ('no item', _draft(items: []), 'nothing', 'no item or place named'),
      ('another kind', _draft(kind: 'receipt'), 'nothing', 'Nothing filled'),
    ]) {
      testWidgets('S2: an answer with $name', (tester) async {
        final g = HeldGateway();
        await _panel(tester, MemoryKv(), g);
        await _tap(tester, 'stock-voice-button');
        await _stopHeld(tester);
        g.release(body);
        await tester.pumpAndSettle();
        _status(state, text);
      });
    }

    testWidgets('S4: no kind word shows a reason, no Apply', (tester) async {
      final g = HeldGateway();
      await _panel(tester, MemoryKv(), g);
      await _tap(tester, 'stock-voice-button');
      await _stopHeld(tester);
      g.release(_draft(kind: 'unknown'));
      await tester.pumpAndSettle();
      _status('nothing', 'I did not understand: no kind word');
      expect(find.byKey(const Key('stock-voice-proposal')), findsNothing);
    });

    testWidgets('S3: a refused and a missing microphone', (tester) async {
      voice = FakeVoiceSource(startResult: const VoicePermissionDenied());
      await _panel(tester, MemoryKv());
      await _tap(tester, 'stock-voice-button');
      _status('notAllowed', 'Microphone is blocked');
      expect(find.text('Try again'), findsOneWidget);
      voice.startResult = const VoiceUnavailable();
      await _tap(tester, 'stock-voice-button');
      _status('problem', 'cannot be used');
    });
  });

  group('Kazakh draft marker', () {
    for (final (ui, shown) in [('kk', true), ('ru', false), ('en', false)]) {
      testWidgets('D1: app $ui, draft marker shown: $shown', (tester) async {
        _ui = ui;
        await _panel(tester, MemoryKv());
        expect(
          find.byKey(const Key('stock-voice-kk-draft')),
          shown ? findsOneWidget : findsNothing,
        );
      });
    }

    test('D2: the .arb files mark the Kazakh voice texts as a draft', () {
      Map<String, dynamic> arb(String l) =>
          jsonDecode(File('lib/i18n/l10n/app_$l.arb').readAsStringSync())
              as Map<String, dynamic>;
      expect(arb('kk')['@@x-voice-draft'], contains('MACHINE DRAFT'));
      for (final l in ['en', 'ru', 'kk']) {
        expect(arb(l)['stock.voice.kkDraft'], isNotEmpty, reason: l);
        for (final action in ['apply', 'edit', 'again', 'discard']) {
          expect(arb(l)['stock.voice.$action'], isNotEmpty, reason: l);
        }
      }
    });
  });

  group('count', () {
    testWidgets('C1/C2: a count draft marks the line; confirm counts once', (
      tester,
    ) async {
      _ru(tester);
      await _count(tester, voiceAnswer: (_) => _draft(withLocation: false));
      // The place comes from the current place (C2): set it by typing.
      cg.handler = (c) {
        if (c.path.contains('/voice/')) return _draft(withLocation: false);
        if (c.path.endsWith('/codes/resolve')) {
          return {
            'status': 'assigned',
            'value': 'L',
            'target_type': 'location_node',
            'target_id': _loc,
          };
        }
        if (c.method == 'PUT') return {..._line(), 'counted_quantity': '7.5'};
        if (c.path.endsWith('/lines')) {
          return {
            'rows': [_line()],
            'next_cursor': null,
          };
        }
        return {'id': 'c1', 'status': 'counting', 'number': 'N-7'};
      };
      await tester.enterText(find.byKey(const Key('stock-typed')), 'L');
      await tester.tap(find.byKey(const Key('stock-send')));
      await tester.pumpAndSettle();
      await _speak(tester);
      expect(find.byKey(const Key('stock-voice-proposal')), findsOneWidget);
      expect(find.byKey(const Key('stock-voice-mark-1')), findsOneWidget);
      expect(find.textContaining('7.5'), findsWidgets);
      expect(cg.where('PUT', '/count'), isEmpty);
      await tester.tap(find.byKey(const Key('stock-voice-confirm')));
      await tester.pumpAndSettle();
      final put = cg.where('PUT', '/lines/1/count').single;
      expect(put.data, {'counted_quantity': '7.5'});
      expect(find.byKey(const Key('stock-voice-proposal')), findsNothing);
    });

    testWidgets('C1b: the draft place is used and dismiss sends nothing', (
      tester,
    ) async {
      _ru(tester);
      await _count(tester, voiceAnswer: (_) => _draft());
      await _speak(tester);
      expect(find.byKey(const Key('stock-voice-proposal')), findsOneWidget);
      await tester.tap(find.byKey(const Key('stock-voice-dismiss')));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('stock-voice-proposal')), findsNothing);
      expect(cg.where('PUT', '/count'), isEmpty);
    });

    testWidgets('C3: no matching line shows a message and sends nothing', (
      tester,
    ) async {
      _ru(tester);
      await _count(tester, voiceAnswer: (_) => _draft(items: [_item2]));
      await _speak(tester);
      expect(find.byKey(const Key('stock-voice-notice')), findsOneWidget);
      expect(find.byKey(const Key('stock-voice-proposal')), findsNothing);
      expect(cg.calls.where((c) => c.method == 'PUT'), isEmpty);
    });

    testWidgets('C4: a receipt draft on the count fills nothing', (
      tester,
    ) async {
      _ru(tester);
      await _count(tester, voiceAnswer: (_) => _draft(kind: 'receipt'));
      await _speak(tester);
      // The panel says it; the screen adds no second line.
      expect(find.byKey(const Key('stock-voice-notice')), findsNothing);
      expect(find.byKey(const Key('stock-voice-proposal')), findsNothing);
      expect(_msg(tester), contains('You said: Receipt.'));
    });

    testWidgets('C4b: no item on the count is said by the panel only', (
      tester,
    ) async {
      _ru(tester);
      await _count(tester, voiceAnswer: (_) => _draft(items: []));
      await _speak(tester);
      expect(find.byKey(const Key('stock-voice-notice')), findsNothing);
      expect(_msg(tester), contains('Nothing filled'));
    });

    testWidgets('C5: several items ask the user to choose', (tester) async {
      _ru(tester);
      await _count(
        tester,
        voiceAnswer: (_) => _draft(items: [_item, _item2]),
        lines: [
          _line(),
          _line(no: 2, item: _item2),
        ],
      );
      await _speak(tester);
      expect(find.byKey(const Key('stock-voice-choices')), findsOneWidget);
      expect(find.byKey(const Key('stock-voice-proposal')), findsNothing);
      await tester.tap(find.byKey(const Key('stock-voice-choice-1')));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('stock-voice-choices')), findsNothing);
      expect(find.byKey(const Key('stock-voice-mark-2')), findsOneWidget);
    });

    testWidgets('C6: no voice panel unless the count is open', (tester) async {
      _ru(tester);
      await _count(tester, status: 'ordered', voiceAnswer: (_) => _draft());
      expect(find.byKey(const Key('stock-voice-panel')), findsNothing);
    });
  });

  group('document form', () {
    for (final kind in [DocKind.receipt, DocKind.issue, DocKind.transfer]) {
      testWidgets('D1: ${kind.wire} is filled, nothing is written', (
        tester,
      ) async {
        _ru(tester);
        gw.on('POST', '/api/v1/modules/stock/voice/draft', [
          _draft(kind: kind.wire, withTo: kind == DocKind.transfer),
        ]);
        await _form(tester, kind.wire);
        await _speak(tester);
        if (kind == DocKind.transfer) {
          expect(find.textContaining('L1  Shelf'), findsOneWidget);
          expect(find.textContaining('L2  Rack'), findsOneWidget);
        } else {
          expect(find.textContaining('L1  Shelf'), findsOneWidget);
        }
        expect(find.text('B  Bolt'), findsOneWidget);
        expect(find.byKey(const Key('stock-doc-line-0')), findsOneWidget);
        final qty = tester.widget<TextFormField>(
          find.byKey(const Key('stock-doc-line-0-quantity')),
        );
        expect(qty.controller?.text ?? qty.initialValue, '7.5');
        // D4: only the voice route and read-only lookups were called.
        expect(_writes(), isEmpty);
      });
    }

    testWidgets('D2: two items disable Save until one is chosen', (
      tester,
    ) async {
      _ru(tester);
      gw.on('POST', '/api/v1/modules/stock/voice/draft', [
        _draft(kind: 'receipt', items: [_item, _item2]),
      ]);
      await _form(tester, 'receipt');
      await _pickHeader(tester, DocKind.receipt, {'location_id'});
      await _speak(tester);
      expect(find.byKey(const Key('stock-voice-choices')), findsOneWidget);
      expect(_btn(tester, 'stock-doc-save').onPressed, isNull);
      expect(_btn(tester, 'stock-doc-issue').onPressed, isNull);
      await _tap(tester, 'stock-voice-choice-0');
      expect(find.byKey(const Key('stock-voice-choices')), findsNothing);
      expect(_btn(tester, 'stock-doc-save').onPressed, isNotNull);
      expect(_writes(), isEmpty);
    });

    testWidgets('D2b: dismissing the choice enables the form again', (
      tester,
    ) async {
      _ru(tester);
      gw.on('POST', '/api/v1/modules/stock/voice/draft', [
        _draft(kind: 'receipt', items: [_item, _item2]),
      ]);
      await _form(tester, 'receipt');
      await _speak(tester);
      await _tap(tester, 'stock-voice-choice-dismiss');
      expect(find.byKey(const Key('stock-voice-choices')), findsNothing);
    });

    testWidgets('D3: no quantity heard leaves the quantity empty', (
      tester,
    ) async {
      _ru(tester);
      gw.on('POST', '/api/v1/modules/stock/voice/draft', [
        _draft(kind: 'issue', quantity: null),
      ]);
      await _form(tester, 'issue');
      await _speak(tester);
      final qty = tester.widget<TextFormField>(
        find.byKey(const Key('stock-doc-line-0-quantity')),
      );
      expect(qty.controller?.text ?? qty.initialValue ?? '', '');
    });

    testWidgets('D5: write off, hand over and return have no voice', (
      tester,
    ) async {
      _ru(tester);
      for (final kind in ['write_off', 'hand_over', 'return']) {
        await _form(tester, kind);
        expect(find.byKey(const Key('stock-voice-button')), findsNothing);
        expect(find.byKey(const Key('stock-voice-panel')), findsNothing);
      }
    });

    testWidgets('D6: a draft of another kind fills nothing', (tester) async {
      _ru(tester);
      gw.on('POST', '/api/v1/modules/stock/voice/draft', [
        _draft(kind: 'issue'),
      ]);
      await _form(tester, 'receipt');
      await _speak(tester);
      expect(find.textContaining('L1  Shelf'), findsNothing);
      expect(find.byKey(const Key('stock-doc-error')), findsNothing);
      expect(_msg(tester), contains('You said: Issue.'));
    });

    const owner = 'Добавь позицию краска-0364 15 штук';
    const textPath = '/api/v1/modules/stock/voice/draft-text';

    testWidgets('D7: the owner phrase without a kind word fills at once', (
      tester,
    ) async {
      _ru(tester);
      gw.on('POST', textPath, [_draft(kind: 'unknown', quantity: '15')]);
      await _form(tester, 'receipt');
      await _type(tester, owner);
      expect(find.byKey(const Key('stock-voice-apply')), findsNothing);
      _status('understood', 'Filled: place, item, quantity.');
      expect(find.text('B  Bolt'), findsOneWidget);
      final qty = tester.widget<TextFormField>(
        find.byKey(const Key('stock-doc-line-0-quantity')),
      );
      expect(qty.controller?.text ?? qty.initialValue, '15');
      expect(find.byKey(const Key('stock-voice-undo')), findsOneWidget);
      expect(_writes(), isEmpty);
      final sent = gw.calls.firstWhere((c) => c.path == textPath).data;
      expect((sent as Map)['kind'], 'receipt'); // D13: the form's kind goes out
      await tester.pump(const Duration(seconds: 11)); // D9: Undo goes
      expect(find.byKey(const Key('stock-voice-undo')), findsNothing);
      expect(find.text('B  Bolt'), findsOneWidget);
    });

    testWidgets('D8: Undo restores the earlier values, choices return', (
      tester,
    ) async {
      _ru(tester);
      gw.on('POST', textPath, [_draft(kind: 'receipt')]);
      await _form(tester, 'receipt');
      await _type(tester, owner);
      expect(find.text('B  Bolt'), findsOneWidget);
      await _tap(tester, 'stock-voice-undo');
      expect(find.text('B  Bolt'), findsNothing);
      expect(find.textContaining('L1  Shelf'), findsNothing);
      expect(find.byKey(const Key('stock-voice-undo')), findsNothing);
      for (final a in ['apply', 'edit', 'again', 'discard']) {
        expect(find.byKey(Key('stock-voice-$a')), findsOneWidget);
      }
      _status('nothing', 'Undone');
    });

    testWidgets('D10: no item and no place shows the reason, not silence', (
      tester,
    ) async {
      _ru(tester);
      gw.on('POST', textPath, [
        _draft(kind: 'unknown', items: [], withLocation: false),
      ]);
      await _form(tester, 'receipt');
      await _type(tester, owner);
      _status('nothing', 'no item or place named');
      expect(find.byKey(const Key('stock-voice-undo')), findsNothing);
    });

    testWidgets('D15: another kind shows the reason AND the choices', (
      tester,
    ) async {
      _ru(tester);
      gw.on('POST', textPath, [_draft(kind: 'issue')]);
      await _form(tester, 'receipt');
      await _send(tester, owner);
      expect(_msg(tester), contains('You said: Issue.'));
      for (final a in ['apply', 'edit', 'again']) {
        expect(find.byKey(Key('stock-voice-$a')), findsOneWidget);
      }
      await _tap(tester, 'stock-voice-apply');
      expect(_msg(tester), contains('You said: Issue.'));
      expect(find.text('B  Bolt'), findsNothing);
    });

    testWidgets('D17: two candidates say "choose" first, "filled" after', (
      tester,
    ) async {
      _ru(tester);
      gw.on('POST', textPath, [
        _draft(kind: 'receipt', items: [_item, _item2], quantity: '15'),
      ]);
      await _form(tester, 'receipt');
      await _send(tester, owner);
      await _tap(tester, 'stock-voice-apply');
      expect(_msg(tester), contains('Several items match'));
      expect(find.byKey(const Key('stock-voice-undo')), findsNothing);
      await _tap(tester, 'stock-voice-choice-0');
      expect(_msg(tester), startsWith('Filled:'));
      expect(find.byKey(const Key('stock-voice-undo')), findsOneWidget);
    });

    testWidgets('D18: a place-only phrase really fills the place', (
      tester,
    ) async {
      _ru(tester);
      gw.on('POST', textPath, [
        _draft(kind: 'receipt', items: [], quantity: null),
      ]);
      await _form(tester, 'receipt');
      await _type(tester, owner);
      _status('understood', 'Filled: place.');
      expect(find.textContaining('L1  Shelf'), findsWidgets);
      expect(find.byKey(const Key('stock-voice-undo')), findsOneWidget);
    });

    testWidgets('D19: choose with a place says the item is not filled', (
      tester,
    ) async {
      _ru(tester);
      gw.on('POST', textPath, [
        _draft(kind: 'receipt', items: [_item, _item2], quantity: '15'),
      ]);
      await _form(tester, 'receipt');
      await _type(tester, owner);
      _status('nothing', 'the item is not filled yet');
      expect(find.textContaining('L1  Shelf'), findsWidgets);
      expect(find.text('B  Bolt'), findsNothing);
    });

    test('D20: Undo keeps a manual edit made during the lookup', () async {
      final slow = _SlowPickers(gw);
      final c = DocFormController(
        api: StockDocumentsApi(gw),
        pickers: slow,
        draft: DocDraft(
          kind: DocKind.receipt,
          eventTime: '2026-01-02T00:00:00Z',
          lines: const [DocLine()],
        ),
      );
      final done = c.applyVoiceDraft(
        VoiceDraft.fromJson(_draft(kind: 'receipt')),
      );
      await Future<void>.delayed(Duration.zero);
      c.setLine(0, const DocLine(item: 'manual', quantity: '3'));
      slow.gate.complete();
      await done;
      expect(c.draft.lines.length, 2);
      c.undoVoice();
      expect(c.draft.lines.length, 1);
      expect(c.draft.lines.single.item, 'manual');
      expect(c.draft.lines.single.quantity, '3');
    });

    testWidgets('D21: an add-line phrase fills at once, with no place heard', (
      tester,
    ) async {
      gw.on('POST', textPath, [
        _draft(
          kind: 'receipt',
          withLocation: false,
          quantity: '15',
          lineStatus: 'ok',
        ),
      ]);
      await _form(tester, 'receipt');
      await _type(tester, owner);
      expect(find.byKey(const Key('stock-voice-apply')), findsNothing);
      expect(_msg(tester), allOf(startsWith('Filled:'), contains('× 15')));
      expect(find.byKey(const Key('stock-doc-line-0-quantity')), findsOne);
    });

    testWidgets('D22: an add-line phrase for an unknown item says so', (
      tester,
    ) async {
      gw.on('POST', textPath, [
        _draft(
          kind: 'receipt',
          items: [],
          quantity: '15',
          lineStatus: 'not_found',
        ),
      ]);
      await _form(tester, 'receipt');
      await _type(tester, owner);
      _status('nothing', 'I did not find that item');
      expect(find.byKey(const Key('stock-voice-apply')), findsNothing);
    });

    test(
      'D23: the 11th line is refused with the reason, nothing is added',
      () async {
        final slow = _SlowPickers(gw)..gate.complete();
        final c = DocFormController(
          api: StockDocumentsApi(gw),
          pickers: slow,
          draft: DocDraft(
            kind: DocKind.receipt,
            eventTime: '2026-01-02T00:00:00Z',
            lines: [
              for (var i = 0; i < kVoiceMaxLines; i++)
                DocLine(item: 'i$i', quantity: '1'),
            ],
          ),
        );
        final reason = await c.applyVoiceDraft(
          VoiceDraft.fromJson(_draft(kind: 'receipt', lineStatus: 'ok')),
        );
        expect(reason, 'stock.voice.status.lineCap');
        expect(c.draft.lines.length, kVoiceMaxLines);
      },
    );

    test(
      'D24: an item already on a line gets a NEW line, the old stays',
      () async {
        final slow = _SlowPickers(gw)..gate.complete();
        final c = DocFormController(
          api: StockDocumentsApi(gw),
          pickers: slow,
          draft: DocDraft(
            kind: DocKind.receipt,
            eventTime: '2026-01-02T00:00:00Z',
            lines: const [DocLine(item: _item, quantity: '3')],
          ),
        );
        await c.applyVoiceDraft(
          VoiceDraft.fromJson(
            _draft(kind: 'receipt', quantity: '15', lineStatus: 'ok'),
          ),
        );
        expect(c.draft.lines.length, 2);
        expect(c.draft.lines.first.quantity, '3');
        expect(c.draft.lines.last.quantity, '15');
      },
    );
  });

  group('failures', () {
    Future<void> failWith(WidgetTester tester, ApiError e) async {
      _ru(tester);
      await _count(tester, voiceAnswer: (_) => throw e);
      await _speak(tester);
    }

    ServerError server(int code, String? source, [String? reason]) =>
        ServerError(lastStatusCode: code, source: source, reason: reason);

    testWidgets('F1: speech down says so; typing and scanning still work', (
      tester,
    ) async {
      await failWith(tester, server(503, 'speech', 'speech_off'));
      expect(_msg(tester), contains('speech part'));
      // Typed phrase still goes out, the typed scan field still works.
      cg.handler = (c) {
        if (c.path.contains('/voice/')) return _draft();
        if (c.path.endsWith('/lines')) {
          return {
            'rows': [_line()],
          };
        }
        return {'id': 'c1', 'status': 'counting'};
      };
      await _type(tester, 'bolts');
      expect(cg.where('POST', '/voice/draft-text'), hasLength(1));
      expect(find.byKey(const Key('stock-voice-proposal')), findsOneWidget);
      expect(find.byKey(const Key('stock-typed')), findsOneWidget);
      expect(find.byKey(const Key('stock-send')), findsOneWidget);
    });

    for (final (code, source) in [(502, 'llm'), (504, 'llm')]) {
      testWidgets('F2: $code from the model says the model part is down', (
        tester,
      ) async {
        await failWith(tester, server(code, source, 'provider_error'));
        expect(_msg(tester), contains('understanding part'));
      });
    }

    testWidgets('F2b: 502 from speech names the speech part', (tester) async {
      await failWith(tester, server(502, 'speech', 'provider_error'));
      expect(_msg(tester), contains('speech part'));
    });

    testWidgets('F3: model off shows the transcript and fills nothing', (
      tester,
    ) async {
      _ru(tester);
      await _count(
        tester,
        voiceAnswer: (_) =>
            _draft(items: [], quantity: null, notice: 'llm_off'),
      );
      await _speak(tester);
      expect(find.byKey(const Key('stock-voice-transcript')), findsOneWidget);
      expect(find.byKey(const Key('stock-voice-message')), findsOneWidget);
      expect(find.byKey(const Key('stock-voice-proposal')), findsNothing);
      expect(find.byKey(const Key('stock-voice-notice')), findsNothing);
    });

    for (final e in [
      server(413, 'speech', 'audio_too_large'),
      server(415, 'speech', 'audio_format'),
      ValidationError(fieldErrors: const [], reason: 'bad_language'),
      ValidationError(fieldErrors: const [], reason: 'field_invalid'),
      const NotFoundError(),
    ]) {
      testWidgets('F4: $e shows its own message', (tester) async {
        await failWith(tester, e);
        expect(find.byKey(const Key('stock-voice-message')), findsOneWidget);
      });
    }

    for (final (name, e, key) in [
      ('forbidden', const ForbiddenError(), rendererPermissionDeniedKey),
      (
        'backpressure',
        const BackpressureError(retryAfterSeconds: 30),
        rendererBackpressureKey,
      ),
      ('network', const NetworkUnavailableError(), rendererFetchFailureKey),
    ]) {
      testWidgets('F5: $name uses the shared renderer state', (tester) async {
        await failWith(tester, e);
        expect(find.byKey(key), findsOneWidget);
      });
    }

    testWidgets('F6: a refused microphone says so; typing still works', (
      tester,
    ) async {
      voice = FakeVoiceSource(startResult: const VoicePermissionDenied());
      _ru(tester);
      await _count(tester, voiceAnswer: (_) => _draft());
      await tester.tap(find.byKey(const Key('stock-voice-button')));
      await tester.pumpAndSettle();
      expect(_msg(tester), contains('Microphone is blocked'));
      expect(find.byKey(const Key('stock-voice-stop')), findsNothing);
      await _type(tester, 'bolts');
      expect(cg.where('POST', '/voice/draft-text'), hasLength(1));
    });

    testWidgets('F6b: a recorder that cannot start says it is unavailable', (
      tester,
    ) async {
      voice = FakeVoiceSource(startResult: const VoiceUnavailable());
      _ru(tester);
      await _count(tester, voiceAnswer: (_) => _draft());
      await tester.tap(find.byKey(const Key('stock-voice-button')));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('stock-voice-message')), findsOneWidget);
    });

    testWidgets('F6c: cancel drops the recording and sends nothing', (
      tester,
    ) async {
      _ru(tester);
      await _count(tester, voiceAnswer: (_) => _draft());
      await tester.tap(find.byKey(const Key('stock-voice-button')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('stock-voice-cancel')));
      await tester.pumpAndSettle();
      expect(voice.cancels, 1);
      expect(cg.where('POST', '/voice/'), isEmpty);
    });
  });

  group('texts', () {
    for (final (name, setLocale) in [('ru', _ru), ('kk', _kk)]) {
      testWidgets('L3: the panel at 360 px in $name has no overflow', (
        tester,
      ) async {
        setLocale(tester);
        await _count(tester, voiceAnswer: (_) => throw server502());
        _big(tester, const Size(360, 9000));
        await tester.pumpAndSettle();
        await _speak(tester);
        expect(tester.takeException(), isNull);
      });
    }
  });
}

ServerError server502() =>
    const ServerError(lastStatusCode: 502, source: 'llm');

/// Holds the item lookup until the test lets it go.
class _SlowPickers extends PickerLoader {
  _SlowPickers(super.client);
  final gate = Completer<void>();
  @override
  Future<PickerOption?> loadOne(String entity, String id) async {
    await gate.future;
    return null;
  }
}
