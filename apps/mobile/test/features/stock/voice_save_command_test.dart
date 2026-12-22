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
}
