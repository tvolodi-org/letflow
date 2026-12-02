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
];

/// Real phrases per document kind, in the code style of the pilot (RA12, LA3,
/// краска-0364), for the OPEN form: no kind word is needed there. Russian
/// first; the Kazakh phrases are a MACHINE DRAFT, not checked by a native
/// speaker (for the BA).
const Map<String, Map<String, List<String>>> voiceHelpExamples = {
  'ru': {
    'receipt': [
      'краска ноль три шесть четыре, двадцать штук, на LA3',
      'шайба восемь, сто штук, на RA12',
      'добавь позицию гайка м восемь десять штук',
    ],
    'issue': [
      'краска ноль три шесть четыре, пять штук, с LA3',
      'шайба восемь, десять штук, с RA12',
      'добавь позицию гайка м восемь две штуки',
    ],
    'transfer': [
      'краска ноль три шесть четыре, пять штук, с LA3 на RA12',
      'шайба восемь, двадцать штук, из RA12 в LA3',
      'добавь позицию гайка м восемь десять штук',
    ],
    'write_off': [
      'краска ноль три шесть четыре, одна штука, с LA3',
      'шайба восемь, три штуки, с RA12',
      'добавь позицию гайка м восемь пять штук',
    ],
    'count': [
      'краска ноль три шесть четыре, по факту двенадцать',
      'шайба восемь, по факту тридцать штук',
      'добавь позицию гайка м восемь по факту семь',
    ],
  },
  'kk': {
    'receipt': ['краска нөл үш алты төрт, жиырма дана, LA3 орнына'],
    'issue': ['краска нөл үш алты төрт, бес дана, LA3 орнынан'],
    'transfer': ['краска нөл үш алты төрт, бес дана, LA3 орнынан RA12 орнына'],
    'write_off': ['краска нөл үш алты төрт, бір дана, LA3 орнынан'],
    'count': ['краска нөл үш алты төрт, санағаны он екі'],
  },
};
