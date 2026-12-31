// T-3627: the exact save phrase reaches the screen's save callback and nothing
// else; with no open document it says so. Kazakh strings are machine drafts.
import 'package:flutter_test/flutter_test.dart';
import 'package:letflow/features/stock/voice/voice_api.dart';
import 'package:letflow/features/stock/voice/voice_commands.dart';
import 'package:letflow/features/stock/voice/voice_controller.dart';
import 'package:letflow/features/stock/voice/voice_models.dart';

import '../../support/fake_write_gateway.dart';
import 'fakes_voice.dart';

Map<String, Object?> _answer(String? command) => {
  'kind': 'unknown',
  'items': <Object>[],
  'transcript': 'x',
  'command': ?command,
};

VoiceController _make(String? command, {void Function()? onSave}) {
  final gw = FakeWriteGateway()
    ..on('POST', '/api/v1/modules/stock/voice/draft-text', [_answer(command)]);
  return VoiceController(
    source: FakeVoiceSource(),
    api: StockVoiceApi(gw),
    kind: 'receipt',
    onDraft: (_) => fail('a command is never applied as a draft'),
    lang: 'ru',
    onSaveCommand: onSave,
  );
}

void main() {
  test('S1: the draft answer carries command save', () {
    expect(VoiceDraft.fromJson(_answer('save')).isSaveCommand, isTrue);
    expect(VoiceDraft.fromJson(_answer('post')).isSaveCommand, isFalse);
    expect(VoiceDraft.fromJson(_answer(null)).isSaveCommand, isFalse);
  });

  test(
    'S2: command save calls the save callback once, applies nothing',
    () async {
      var saves = 0;
      final c = _make('save', onSave: () => saves++);
      addTearDown(c.dispose);
      await c.sendText('сохрани');
      expect(saves, 1);
    },
  );

  test('S3: no open document: it says so and saves nothing', () async {
    final c = _make('save');
    addTearDown(c.dispose);
    await c.sendText('сохрани');
    expect(c.messageKey, 'stock.voice.save.noDocument');
  });

  test(
    'S4: another answer never calls save; save is a registered command',
    () async {
      var saves = 0;
      final c = _make('post', onSave: () => saves++);
      addTearDown(c.dispose);
      await c.sendText('проведи документ');
      expect(saves, 0);
      expect(implementedVoiceCommands.map((e) => e.id), contains('save'));
    },
  );

  test('S5: the registry holds exactly fill, line, save and post', () {
    expect(implementedVoiceCommands.map((e) => e.id), [
      'fill',
      'line',
      'save',
      'post',
    ]);
    expect(
      implementedVoiceCommands.map((e) => e.messageKey),
      contains('stock.voice.help.cmd.post'),
    );
  });

  test(
    'S6: a TYPED post command opens no dialogue and sends nothing of the post',
    () async {
      // REQ-955 AC12 check 1: the callback that opens the confirmation dialogue
      // is called in the AUDIO branch alone (the server needs the audio of the
      // command). A typed phrase is only recognised by the server (the draft
      // route); no dialogue opens and nothing of the post is sent.
      var opened = 0;
      final gw = FakeWriteGateway()
        ..on('POST', '/api/v1/modules/stock/voice/draft-text', [
          _answer('post'),
        ])
        ..on('POST', '/api/v1/modules/stock/voice/draft', [_answer('post')]);
      final c = VoiceController(
        source: FakeVoiceSource(),
        api: StockVoiceApi(gw),
        kind: 'receipt',
        onDraft: (_) => fail('a command is never applied as a draft'),
        lang: 'ru',
        onPostCommand: (_, _) => opened++,
      );
      addTearDown(c.dispose);
      await c.sendText('проведи документ');
      expect(opened, 0); // no confirmation dialogue
      expect(
        gw.callsTo('POST', '/api/v1/modules/stock/voice/draft-text').length,
        1,
        reason: 'the typed phrase went to the server, which recognised it',
      );
      expect(gw.calls.where((c) => c.path.contains('post-intent')), isEmpty);
      expect(gw.calls.where((c) => c.path.contains('post-confirm')), isEmpty);
      expect(
        gw.calls.where((c) => !c.path.contains('/voice/draft-text')),
        isEmpty,
        reason: 'the typed phrase goes to the draft route and nowhere else',
      );
      // the contrast (the audio branch): the same callback opens the dialogue
      // there, so the silence of the typed branch is the difference and not a
      // callback that is never wired.
      await c.startRecording();
      await c.stopAndSend();
      expect(opened, 1);
    },
  );
}
