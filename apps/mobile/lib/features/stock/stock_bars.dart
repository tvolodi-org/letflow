import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../bootstrap/language_switcher.dart';
import '../../i18n/i18n.dart';
import 'voice/voice_help.dart';
import 'voice/voice_language.dart';

// Session-only, shared by the tools bar and the existing voice controller.
final stockTrainingProvider = StateProvider<bool>((ref) => false);

class StockPage extends StatelessWidget {
  const StockPage({super.key, required this.child});
  final Widget child;

  @override
  Widget build(BuildContext context) => Scaffold(
    body: SafeArea(
      child: Column(
        children: [
          const StockBars(),
          Expanded(child: child),
        ],
      ),
    ),
  );
}

class StockBars extends ConsumerWidget {
  const StockBars({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) => Column(
    children: [
      Text(tr('stock.home.title'), key: const Key('stock-status-bar')),
      Wrap(
        key: const Key('stock-tools-bar'),
        alignment: WrapAlignment.center,
        crossAxisAlignment: WrapCrossAlignment.center,
        children: [
          SwitchListTile(
            key: const Key('stock-voice-training'),
            secondary: const Icon(Icons.school_outlined),
            title: Text(tr('stock.voice.training')),
            value: ref.watch(stockTrainingProvider),
            onChanged: (v) =>
                ref.read(stockTrainingProvider.notifier).state = v,
          ),
          const LanguageSwitcher(),
          VoiceHelpButton(lang: defaultVoiceLang()),
          if (resolveUiLocale() == 'kk') Text(tr('stock.voice.kkDraft')),
        ],
      ),
    ],
  );
}
