import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../bootstrap/language_switcher.dart';
import '../../i18n/i18n.dart';
import 'voice/voice_help.dart';
import 'voice/voice_language.dart';

// Session-only, shared by the Stock home and the existing voice controller.
final stockTrainingProvider = StateProvider<bool>((ref) => false);

/// The frame of every stock screen (T-5508): the ordinary title bar (Back,
/// title, help) and, while practice is on, the notice under it.
class StockScaffold extends StatelessWidget {
  const StockScaffold({
    super.key,
    this.screenKey,
    required this.title,
    required this.body,
    this.fallback = '/stock',
    this.floatingActionButton,
  });

  /// The key of the screen, carried by its [Scaffold].
  final Key? screenKey;
  final String title;
  final Widget body;

  /// Where Back leads when nothing is under this screen (a deep link).
  final String fallback;
  final Widget? floatingActionButton;

  Future<void> _back(BuildContext context) async {
    // `maybePop` asks the leave guard of the form first.
    final handled = await Navigator.of(context).maybePop();
    if (!handled && context.mounted) GoRouter.maybeOf(context)?.go(fallback);
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    key: screenKey,
    appBar: AppBar(
      leading: BackButton(
        key: const Key('stock-back'),
        onPressed: () => unawaited(_back(context)),
      ),
      title: Text(title, key: const Key('stock-title')),
      actions: [VoiceHelpButton(lang: defaultVoiceLang())],
    ),
    floatingActionButton: floatingActionButton,
    body: SafeArea(
      top: false,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const PracticeNotice(),
          Expanded(child: body),
        ],
      ),
    ),
  );
}

/// "Practice: nothing is saved", on every stock screen while practice is on.
class PracticeNotice extends ConsumerWidget {
  const PracticeNotice({super.key, this.canTurnOff = true});

  /// False on the post-by-voice page: the running dialogue stays a practice.
  final bool canTurnOff;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    if (!ref.watch(stockTrainingProvider)) return const SizedBox.shrink();
    final theme = Theme.of(context);
    final ink = theme.colorScheme.onTertiaryContainer;
    return Material(
      key: const Key('stock-practice-notice'),
      color: theme.colorScheme.tertiaryContainer,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
        child: Row(
          children: [
            Icon(Icons.school_outlined, color: ink),
            const SizedBox(width: 8),
            Expanded(
              child: Text(
                tr('stock.practice.notice'),
                style: theme.textTheme.titleSmall?.copyWith(
                  color: ink,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ),
            if (canTurnOff)
              TextButton(
                key: const Key('stock-practice-off'),
                onPressed: () =>
                    ref.read(stockTrainingProvider.notifier).state = false,
                child: Text(tr('stock.practice.off')),
              ),
          ],
        ),
      ),
    );
  }
}

/// The practice switch and the language: on the Stock home only.
class StockTools extends ConsumerWidget {
  const StockTools({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) => Column(
    key: const Key('stock-tools-bar'),
    children: [
      SwitchListTile(
        key: const Key('stock-voice-training'),
        secondary: const Icon(Icons.school_outlined),
        title: Text(tr('stock.voice.training')),
        value: ref.watch(stockTrainingProvider),
        onChanged: (v) => ref.read(stockTrainingProvider.notifier).state = v,
      ),
      const LanguageSwitcher(),
      if (resolveUiLocale() == 'kk') Text(tr('stock.voice.kkDraft')),
    ],
  );
}
