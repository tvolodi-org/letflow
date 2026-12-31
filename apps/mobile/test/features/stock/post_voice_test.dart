// T-3582 POST BY VOICE part C: the confirmation dialogue against a scripted
// gateway and a fake source. No microphone, no network, no provider.
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:letflow/api/api_client.dart';
import 'package:letflow/api/api_error.dart';
import 'package:letflow/features/stock/voice/post_voice_controller.dart';
import 'package:letflow/features/stock/voice/post_voice_page.dart';
import 'package:letflow/features/stock/voice/voice_api.dart';
import 'package:letflow/features/stock/voice/voice_source.dart';
import 'package:letflow/features/stock/voice/voice_models.dart';

import '../../support/load_test_catalogue.dart';
import 'fakes_voice.dart';

class _Gateway implements PostCapableHttpGateway {
  final List<String> paths = [];
  final List<Object?> bodies = [];
  final List<Object> confirmAnswers = [];
  Object intent = {'token': 'tok', 'spoken': 'Провести документ: расход.'};
  Object? intentError;

  @override
  Future<Response<dynamic>> post(String path, {Object? data}) async {
    paths.add(path);
    bodies.add(data);
    Object? body;
    if (path.endsWith('post-intent')) {
      if (intentError != null) throw intentError!;
      body = intent;
    } else {
      final a = confirmAnswers.removeAt(0);
      if (a is ApiError) throw a;
      body = a;
    }
    return Response<dynamic>(
      requestOptions: RequestOptions(path: path),
      statusCode: 200,
      data: body,
    );
  }

  @override
  Future<Response<dynamic>> get(
    String path, {
    Map<String, dynamic>? queryParameters,
  }) => throw UnimplementedError();

  @override
  Future<Response<dynamic>> getUnauthenticated(
    String path, {
    Map<String, dynamic>? queryParameters,
  }) => throw UnimplementedError();
}

void main() {
  setUpAll(loadTestMessageCatalogue);
  late _Gateway gw;
  late FakeVoiceSource src;
  var saved = 'doc-1';
  final audio = Uint8List.fromList([1, 2, 3]);

  PostVoiceController make({String? id, Duration? window}) =>
      PostVoiceController(
        api: StockVoiceApi(gw),
        source: src,
        saveFirst: () async => id ?? saved,
        lang: 'ru',
        window: window ?? const Duration(milliseconds: 20),
      );

  Future<void> settle(PostVoiceController c, PostVoiceState s) async {
    for (var i = 0; i < 200 && c.state != s; i++) {
      await Future<void>.delayed(const Duration(milliseconds: 5));
    }
  }

  setUp(() {
    gw = _Gateway();
    src = FakeVoiceSource();
    saved = 'doc-1';
  });

  test(
    'idle -> reading -> listening -> sending -> done, summary shown',
    () async {
      gw.confirmAnswers.add({'outcome': 'posted'});
      final c = make();
      final seen = <PostVoiceState>[];
      c.addListener(() => seen.add(c.state));
      await c.start(audio);
      await settle(c, PostVoiceState.done);
      expect(seen.first, PostVoiceState.checking);
      expect(
        seen,
        containsAllInOrder([
          PostVoiceState.reading,
          PostVoiceState.listening,
          PostVoiceState.sending,
          PostVoiceState.done,
        ]),
      );
      expect(c.summary, 'Провести документ: расход.');
      expect(gw.paths.first, endsWith('/voice/documents/doc-1/post-intent'));
      expect(gw.paths.last, endsWith('/voice/documents/doc-1/post-confirm'));
      expect(c.messageKey, 'stock.voice.post.posted');
    },
  );

  test(
    'a word that is not the confirmation cancels (server outcome)',
    () async {
      gw.confirmAnswers.add({
        'outcome': 'cancelled',
        'reason': 'not_confirmed',
      });
      final c = make();
      await c.start(audio);
      await settle(c, PostVoiceState.cancelled);
      expect(c.state, PostVoiceState.cancelled);
      expect(c.outcome, 'cancelled');
    },
  );

  test('the Confirm button sends the same token with by=button', () async {
    gw.confirmAnswers.add({'outcome': 'issued_not_posted', 'reason': 'x'});
    final c = make(window: const Duration(seconds: 30));
    await c.start(audio);
    expect(c.state, PostVoiceState.listening);
    await c.confirmByButton();
    expect(gw.bodies.last, {'token': 'tok', 'by': 'button'});
    expect(src.cancels, 1);
    expect(c.messageKey, 'stock.voice.post.issuedNotPosted');
    c.dispose();
  });

  test('Cancel (also leaving or background) sends nothing', () async {
    final c = make(window: const Duration(seconds: 30));
    await c.start(audio);
    c.cancel();
    expect(c.state, PostVoiceState.cancelled);
    expect(gw.paths.where((p) => p.endsWith('post-confirm')), isEmpty);
    await c.confirmByButton(); // a late tap does nothing
    expect(gw.paths.length, 1);
    c.dispose();
  });

  test(
    'the silence in the window ends the dialogue: nothing heard, nothing sent',
    () async {
      // REQ-955 AC12 check 3: the window closes itself. The recorder answers
      // with no bytes (the contract of VoiceSource.stop: null = there is no
      // recording), so nothing was heard: the dialogue cancels and the token
      // is dropped.
      src.recorded = null; // the room was silent
      final c = make();
      await c.start(audio);
      await settle(c, PostVoiceState.cancelled);
      expect(c.state, PostVoiceState.cancelled);
      expect(c.messageKey, 'stock.voice.post.nothing');
      expect(gw.paths.where((p) => p.endsWith('post-confirm')), isEmpty);
      expect(gw.paths.length, 1); // the intent only
      await c.confirmByButton(); // a late tap does nothing: the token is gone
      expect(gw.paths.length, 1);
      c.dispose();
    },
  );

  test('a save error stops before the server is called', () async {
    final c = PostVoiceController(
      api: StockVoiceApi(gw),
      source: src,
      saveFirst: () async => null,
      lang: 'ru',
    );
    await c.start(audio);
    expect(c.state, PostVoiceState.failed);
    expect(c.messageKey, 'stock.voice.post.save');
    expect(gw.paths, isEmpty);
  });

  test('more than 10 lines and a refusal fail with their own text', () async {
    gw.intentError = const ValidationError(
      fieldErrors: [],
      reason: 'too_many_lines',
    );
    final c = make();
    await c.start(audio);
    expect(c.messageKey, 'stock.voice.post.tooMany');
    expect(src.starts, 0);
  });

  test(
    'a lost answer is asked again with the same token, then unknown',
    () async {
      gw.confirmAnswers.addAll([
        const NetworkUnavailableError(),
        {'outcome': 'posted'},
      ]);
      final c = make();
      await c.start(audio);
      await settle(c, PostVoiceState.done);
      expect(c.state, PostVoiceState.done);
      expect(gw.paths.where((p) => p.endsWith('post-confirm')).length, 2);

      gw.confirmAnswers.addAll([
        const NetworkUnavailableError(),
        const NetworkUnavailableError(),
      ]);
      final d = make();
      await d.start(audio);
      await settle(d, PostVoiceState.failed);
      expect(d.messageKey, 'stock.voice.post.unknown');
    },
  );

  test('no microphone: the buttons stay the way', () async {
    src.startResult = const VoiceUnavailable();
    final c = make();
    await c.start(audio);
    expect(c.state, PostVoiceState.reading);
    expect(c.messageKey, 'stock.voice.post.buttons');
    expect(c.canConfirm, isTrue);
  });

  test('the draft answer carries command post', () {
    final d = VoiceDraft.fromJson({
      'kind': 'unknown',
      'items': [],
      'command': 'post',
    });
    expect(d.isPostCommand, isTrue);
  });

  testWidgets('the Confirm and Cancel buttons are 72 px or more', (t) async {
    final c = make(window: const Duration(seconds: 30));
    await t.pumpWidget(MaterialApp(home: PostVoicePage(controller: c)));
    for (final k in ['post-voice-confirm', 'post-voice-cancel']) {
      expect(t.getSize(find.byKey(Key(k))).height, greaterThanOrEqualTo(72));
    }
    await t.pumpWidget(const SizedBox());
  });
}
