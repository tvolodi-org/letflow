// T-3582 POST BY VOICE part C: the confirmation dialogue against a scripted
// gateway and a fake source. No microphone, no network, no provider.
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:letflow/api/api_client.dart';
import 'package:letflow/api/api_error.dart';
import 'package:letflow/features/stock/voice/post_voice_controller.dart';
import 'package:letflow/features/stock/voice/speech_out.dart';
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

class _Speech implements SpeechPort {
  _Speech({this.voice = true, this.fail = false});
  final bool voice, fail;
  final List<String> said = [];
  final List<String> langs = [];
  @override
  Future<bool> hasVoice(String lang) async {
    langs.add(lang);
    return voice;
  }

  @override
  Future<void> speak(String text, String lang) async {
    if (fail) throw StateError('x');
    said.add(text);
  }

  @override
  void prime() {}
}

class _Cue implements CuePort {
  final List<int> beeps = [];
  @override
  Future<void> beep(int times) async => beeps.add(times);
}

void main() {
  setUpAll(loadTestMessageCatalogue);
  late _Gateway gw;
  late FakeVoiceSource src;
  final audio = Uint8List.fromList([1, 2, 3]);

  PostVoiceController make({
    SpeechPort? speech,
    CuePort? cue,
    String? practice,
    String lang = 'ru',
  }) => PostVoiceController(
    api: StockVoiceApi(gw),
    source: src,
    saveFirst: () async => 'doc-1',
    lang: lang,
    speech: speech,
    cue: cue,
    practiceSummary: practice,
    window: const Duration(milliseconds: 20),
    pause: const Duration(milliseconds: 3),
  );

  Future<void> settle(PostVoiceController c, PostVoiceState s) async {
    for (var i = 0; i < 200 && c.state != s; i++) {
      await Future<void>.delayed(const Duration(milliseconds: 5));
    }
  }

  setUp(() {
    gw = _Gateway();
    src = FakeVoiceSource();
  });

  test('spellCodes reads a code letter by letter, words stay', () {
    expect(spellCodes('место RD-4, 5 штук'), 'место R D 4, 5 штук');
  });

  test('the summary is read, the mic opens after, one beep', () async {
    gw.confirmAnswers.add({'outcome': 'posted'});
    final sp = _Speech(), cue = _Cue();
    final c = make(speech: sp, cue: cue);
    await c.start(audio);
    expect(sp.said, ['Провести документ: расход.']);
    expect(cue.beeps, [1]);
    expect(c.noVoice, isFalse);
    expect(src.starts, 1);
    await settle(c, PostVoiceState.done);
  });

  test('no voice for the language: large text, two beeps, buttons', () async {
    gw.confirmAnswers.add({'outcome': 'posted'});
    final sp = _Speech(voice: false), cue = _Cue();
    final c = make(speech: sp, cue: cue, lang: 'kk');
    await c.start(audio);
    expect(sp.said, isEmpty);
    expect(sp.langs, ['kk']);
    expect(c.noVoice, isTrue);
    expect(cue.beeps, [2]);
    c.cancel();
  });

  test('a speech failure falls back the same way', () async {
    final cue = _Cue();
    final c = make(speech: _Speech(fail: true), cue: cue);
    await c.start(audio);
    expect(c.noVoice, isTrue);
    expect(cue.beeps, [2]);
    expect(c.state, PostVoiceState.listening);
    c.cancel();
  });

  test('training rehearses the dialogue and sends NOTHING', () async {
    final c = make(practice: 'Практика');
    await c.start(audio);
    expect(c.summary, 'Практика');
    expect(c.state, PostVoiceState.listening);
    await settle(c, PostVoiceState.done);
    expect(c.messageKey, 'stock.voice.post.practiceDone');
    expect(c.outcome, 'practice');
    expect(gw.paths, isEmpty);
  });

  test('training: the Confirm button posts nothing either', () async {
    final c = make(practice: 'Практика');
    src.startResult = const VoiceUnavailable();
    await c.start(audio);
    await c.confirmByButton();
    expect(c.state, PostVoiceState.done);
    expect(gw.paths, isEmpty);
  });
}
