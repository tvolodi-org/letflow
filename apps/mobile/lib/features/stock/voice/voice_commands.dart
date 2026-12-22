/// The ONE registry of the voice commands this build implements. The help
/// panel lists exactly these, so a later part adds its line by registering the
/// command here when it exists; there is no "coming soon" entry.
///
/// `post` is registered: the phrase «проведи документ» opens the confirmation
/// of the posting, where the spoken word «Подтверждаю» confirms it and any
/// other word (or «отмена») cancels it. That cancel belongs to the
/// confirmation of the posting, so it has no own entry here: it is not a
/// command of the form.
library;

class VoiceCommand {
  const VoiceCommand(this.id, this.messageKey);
  final String id;

  /// The catalogue key of the one-line description.
  final String messageKey;
}

const List<VoiceCommand> implementedVoiceCommands = [
  VoiceCommand('fill', 'stock.voice.help.cmd.fill'),
  VoiceCommand('line', 'stock.voice.help.cmd.line'),
  VoiceCommand('save', 'stock.voice.help.cmd.save'),
  VoiceCommand('post', 'stock.voice.help.cmd.post'),
];
