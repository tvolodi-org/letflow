/// The ONE registry of the voice commands this build implements. The help
/// panel lists exactly these, so a later part (save, post with confirmation,
/// cancel) adds its line by registering the command here when it exists; there
/// is no "coming soon" entry.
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
];
