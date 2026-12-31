/// POST BY VOICE (T-3582): the summary on the whole screen and the LARGE
/// Confirm / Cancel buttons (72 px), always there as the fallback. Leaving the
/// page or sending the app to the background cancels.
library;

import 'package:flutter/material.dart';

import '../../../i18n/i18n.dart';
import '../stock_bars.dart';
import 'post_voice_controller.dart';

/// The text below the title bar says WHICH document: the spoken summary
/// opens with the words of the title ("Post the document: ..."), which the
/// screen writes once, in the title bar. The speech keeps the whole phrase.
String postSummaryText(String summary) {
  for (final locale in kEntitiesUiLocales) {
    final prefix = '${tr('stock.voice.post.title', uiLocale: locale)}:';
    if (summary.startsWith(prefix)) {
      final rest = summary.substring(prefix.length).trimLeft();
      if (rest.isEmpty) return summary;
      return rest[0].toUpperCase() + rest.substring(1);
    }
  }
  return summary;
}

class PostVoicePage extends StatefulWidget {
  const PostVoicePage({super.key, required this.controller});
  final PostVoiceController controller;

  @override
  State<PostVoicePage> createState() => _PostVoicePageState();
}

class _PostVoicePageState extends State<PostVoicePage>
    with WidgetsBindingObserver {
  PostVoiceController get _c => widget.controller;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState s) {
    if (s != AppLifecycleState.resumed) _c.cancel();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _c.cancel();
    super.dispose();
  }

  static const _big = Size(double.infinity, 72);

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: _c,
    builder: (context, _) {
      final ended =
          _c.state == PostVoiceState.done ||
          _c.state == PostVoiceState.cancelled ||
          _c.state == PostVoiceState.failed;
      return Scaffold(
        appBar: AppBar(title: Text(tr('stock.voice.post.title'))),
        body: SafeArea(
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                if (_c.training) const PracticeNotice(canTurnOff: false),
                Expanded(
                  child: SingleChildScrollView(
                    child: Semantics(
                      label: tr('stock.voice.post.title'),
                      child: Text(
                        key: const Key('post-voice-summary'),
                        postSummaryText(_c.summary),
                        style: Theme.of(context).textTheme.headlineSmall,
                      ),
                    ),
                  ),
                ),
                if (_c.state == PostVoiceState.checking ||
                    _c.state == PostVoiceState.sending)
                  const Padding(
                    padding: EdgeInsets.only(bottom: 8),
                    child: LinearProgressIndicator(
                      key: Key('post-voice-progress'),
                    ),
                  ),
                if (_c.noVoice)
                  Text(
                    key: const Key('post-voice-no-voice'),
                    tr('stock.voice.post.noVoice'),
                    style: Theme.of(context).textTheme.titleMedium,
                  ),
                Semantics(
                  liveRegion: true,
                  child: Text(
                    key: const Key('post-voice-message'),
                    tr(_c.messageKey),
                    style: Theme.of(context).textTheme.titleMedium,
                  ),
                ),
                const SizedBox(height: 12),
                if (ended)
                  FilledButton(
                    key: const Key('post-voice-close'),
                    style: FilledButton.styleFrom(minimumSize: _big),
                    onPressed: () => Navigator.of(context).maybePop(),
                    child: Text(tr('stock.voice.post.close')),
                  )
                else ...[
                  FilledButton(
                    key: const Key('post-voice-confirm'),
                    style: FilledButton.styleFrom(minimumSize: _big),
                    onPressed: _c.canConfirm ? _c.confirmByButton : null,
                    child: Text(tr('stock.voice.post.confirm')),
                  ),
                  const SizedBox(height: 12),
                  OutlinedButton(
                    key: const Key('post-voice-cancel'),
                    style: OutlinedButton.styleFrom(minimumSize: _big),
                    onPressed: _c.state == PostVoiceState.sending
                        ? null
                        : _c.cancel,
                    child: Text(tr('stock.voice.post.cancel')),
                  ),
                ],
              ],
            ),
          ),
        ),
      );
    },
  );
}
