/// The voice help panel (bottom sheet): three steps, the commands that work in
/// THIS build (from the registry), examples per document kind, and what voice
/// never does. The Kazakh text is a machine draft and is marked as such.
library;

import 'package:flutter/material.dart';

import '../../../i18n/i18n.dart';
import 'voice_commands.dart';

const _kinds = ['receipt', 'issue', 'transfer', 'write_off', 'count'];

String _kindLabel(String k) =>
    tr(k == 'count' ? 'stock.voice.kind.count' : 'stock.doc.kind.$k');

/// The `?` button: opens the help sheet. [lang] picks the phrase language of
/// the examples ('ru' or 'kk'); the sheet text follows the UI language.
class VoiceHelpButton extends StatelessWidget {
  const VoiceHelpButton({super.key, this.lang = 'ru'});
  final String lang;

  @override
  Widget build(BuildContext context) => IconButton(
    key: const Key('stock-voice-help-button'),
    tooltip: tr('stock.voice.help.title'),
    icon: const Icon(Icons.help_outline),
    onPressed: () => showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (_) => VoiceHelpSheet(lang: lang),
    ),
  );
}

class VoiceHelpSheet extends StatelessWidget {
  const VoiceHelpSheet({super.key, this.lang = 'ru'});
  final String lang;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final examples = voiceHelpExamples[lang] ?? voiceHelpExamples['ru']!;
    Widget h(String key) => Padding(
      padding: const EdgeInsets.only(top: 12, bottom: 4),
      child: Text(tr(key), style: text.titleMedium),
    );
    return SafeArea(
      child: SingleChildScrollView(
        key: const Key('stock-voice-help'),
        padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(tr('stock.voice.help.title'), style: text.titleLarge),
            h('stock.voice.help.steps'),
            for (var i = 1; i <= 3; i++)
              Text('$i. ${tr('stock.voice.help.step$i')}'),
            h('stock.voice.help.commands'),
            for (final c in implementedVoiceCommands)
              Text(
                '• ${tr(c.messageKey)}',
                key: Key('stock-voice-help-cmd-${c.id}'),
              ),
            h('stock.voice.help.examples'),
            Text(tr('stock.voice.help.openForm'), style: text.bodySmall),
            for (final k in _kinds) ...[
              Padding(
                padding: const EdgeInsets.only(top: 8),
                child: Text(_kindLabel(k), style: text.labelLarge),
              ),
              for (final p in examples[k] ?? const <String>[]) Text('«$p»'),
            ],
            if (lang == 'kk')
              Text(
                key: const Key('stock-voice-help-kk-draft'),
                tr('stock.voice.kkDraft'),
                style: text.labelSmall?.copyWith(fontStyle: FontStyle.italic),
              ),
            h('stock.voice.help.never'),
            Text(
              tr('stock.voice.help.neverText'),
              key: const Key('stock-voice-help-never'),
            ),
          ],
        ),
      ),
    );
  }
}
