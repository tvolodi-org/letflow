// T-3551: when the draft names no place, the likely places by name come as
// big choices; nothing is picked silently.
import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:letflow/api/api_client.dart';
import 'package:letflow/features/stock/voice/voice_api.dart';
import 'package:letflow/features/stock/voice/voice_controller.dart';
import 'package:letflow/features/stock/voice/voice_models.dart';

import 'fakes_voice.dart';

class _Gw implements PostCapableHttpGateway {
  _Gw(this.transcribe);
  final Object? Function() transcribe;
  final List<String> paths = [];

  @override
  Future<Response<dynamic>> post(String path, {Object? data}) async {
    paths.add(path);
    final body = path.endsWith('/transcribe')
        ? transcribe()
        : {
            'kind': 'receipt',
            'items': <Object>[],
            'location': null,
            'quantity': null,
            'transcript': 'на склад',
          };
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

Map<String, Object?> _answer(String match) => {
  'transcript': 'на склад',
  'match': match,
  'candidates': [
    {'id': 'p1', 'code': 'A-1', 'name': 'Склад А', 'score': 0.8},
    {'id': 'p2', 'code': 'B-1', 'name': 'Склад Б', 'score': 0.7},
  ],
};

Future<(VoiceController, _Gw, List<VoiceDraft>)> _run(String match) async {
  final gw = _Gw(() => _answer(match));
  final applied = <VoiceDraft>[];
  final c = VoiceController(
    source: FakeVoiceSource(),
    api: StockVoiceApi(gw),
    kind: 'receipt',
    onDraft: (_) {},
    lang: 'ru',
    tryApply: (d) async {
      applied.add(d);
      return null;
    },
  );
  await c.startRecording();
  await c.stopAndSend();
  return (c, gw, applied);
}

void main() {
  test(
    'no one place: the candidates show and a tap fills that place',
    () async {
      final (c, gw, applied) = await _run('none');
      expect(gw.paths.last, kVoiceTranscribePath);
      expect(c.placeChoices.map((p) => p.id), ['p1', 'p2']);
      expect(c.messageKey, 'stock.voice.status.choosePlace');
      expect(applied, isEmpty, reason: 'never a silent pick');
      await c.pickPlace(c.placeChoices.last);
      expect(applied.single.location?.id, 'p2');
      expect(c.placeChoices, isEmpty);
    },
  );

  test('one place found by the server: no choices are shown', () async {
    final (c, _, _) = await _run('name');
    expect(c.placeChoices, isEmpty);
  });

  test('the candidates call fails: the screen is unchanged', () async {
    final gw = _Gw(() => throw StateError('down'));
    final c = VoiceController(
      source: FakeVoiceSource(),
      api: StockVoiceApi(gw),
      kind: 'receipt',
      onDraft: (_) {},
      lang: 'ru',
      tryApply: (d) async => null,
    );
    await c.startRecording();
    await c.stopAndSend();
    expect(c.placeChoices, isEmpty);
  });

  test('the count screen never asks for places', () async {
    final gw = _Gw(() => _answer('none'));
    final c = VoiceController(
      source: FakeVoiceSource(),
      api: StockVoiceApi(gw),
      kind: 'count',
      onDraft: (_) {},
      lang: 'ru',
      tryApply: (d) async => null,
    );
    await c.startRecording();
    await c.stopAndSend();
    expect(gw.paths.any((p) => p.endsWith('/transcribe')), isFalse);
  });
}
