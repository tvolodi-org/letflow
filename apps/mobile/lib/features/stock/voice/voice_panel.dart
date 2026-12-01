/// The voice block shared by the count screen and the stock document forms
/// (REQ-747): a status line, a microphone button, the phrase language chips (the
/// choice is remembered on the device) and a typed-phrase field. It only
/// reports the answered draft to [onDraft]; it saves nothing.
library;

import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../api/api_client.dart' show PostCapableHttpGateway;
import '../../../auth/auth.dart' show readVoiceLangPref, writeVoiceLangPref;
import '../../../bootstrap/navigation_bootstrap.dart'
    show tenantTokenStoreProvider;
import '../../../i18n/i18n.dart';
import '../../../renderers/renderer_state.dart';
import '../../../renderers/renderer_state_view.dart';
import '../documents/document_pickers.dart';
import 'voice_api.dart';
import 'voice_controller.dart';
import 'voice_language.dart';
import 'voice_models.dart';
import 'voice_source.dart';

const _statusIcons = {
  VoiceStatus.ready: Icons.mic,
  VoiceStatus.notAllowed: Icons.mic_off,
  VoiceStatus.starting: Icons.mic_none,
  VoiceStatus.listening: Icons.fiber_manual_record,
  VoiceStatus.understood: Icons.check_circle,
  VoiceStatus.nothing: Icons.help_outline,
  VoiceStatus.problem: Icons.warning_amber,
};

class VoicePanel extends ConsumerStatefulWidget {
  const VoicePanel({
    super.key,
    required this.gateway,
    required this.kind,
    required this.onDraft,
    this.maxRecording = const Duration(seconds: 60),
  });

  final PostCapableHttpGateway gateway;
  final String kind;
  final void Function(VoiceDraft) onDraft;
  final Duration maxRecording;

  @override
  ConsumerState<VoicePanel> createState() => _VoicePanelState();
}

class _VoicePanelState extends ConsumerState<VoicePanel> {
  late final VoiceController _c;
  final TextEditingController _typed = TextEditingController();
  String _examplePlace = 'RA12'; // until a tenant place loads

  @override
  void initState() {
    super.initState();
    _c = VoiceController(
      source: ref.read(voiceSourceProvider),
      api: StockVoiceApi(widget.gateway),
      kind: widget.kind,
      onDraft: (d) => widget.onDraft(d),
      maxRecording: widget.maxRecording,
      lang: defaultVoiceLang(ref.read(voiceUiLocaleProvider)),
    )..addListener(_onChange);
    unawaited(
      readVoiceLangPref(
        ref.read(tenantTokenStoreProvider),
      ).then(_c.restoreLang),
    );
    unawaited(_loadExamplePlace());
  }

  Future<void> _loadExamplePlace() async {
    try {
      final all = await PickerLoader(widget.gateway).load('location_node');
      final codes = all.map((p) => p.fields['code']).whereType<String>();
      final code = codes.where((c) => c.isNotEmpty).firstOrNull;
      if (code != null && mounted) setState(() => _examplePlace = code);
    } on Object {
      // Any failed read keeps the fixed example.
    }
  }

  Widget _langChip(String lang) => ChoiceChip(
    key: Key('stock-voice-lang-$lang'),
    label: Text(tr('stock.voice.lang.$lang')),
    visualDensity: VisualDensity.compact,
    selected: _c.lang == lang,
    onSelected: _c.busy
        ? null
        : (_) {
            _c.chooseLang(lang);
            unawaited(
              writeVoiceLangPref(ref.read(tenantTokenStoreProvider), lang),
            );
          },
  );

  /// A word and an icon, read aloud on change; a renderer state replaces text.
  Widget _statusLine() {
    final failure = _c.failure;
    final status = _c.status;
    final theme = Theme.of(context);
    final iconKey = Key('stock-voice-icon-${status.name}');
    return Semantics(
      key: const Key('stock-voice-status'),
      container: true,
      liveRegion: true,
      child: Padding(
        padding: const EdgeInsets.only(bottom: 8),
        child: Row(
          children: [
            if (status == VoiceStatus.sending)
              SizedBox.square(
                key: iconKey,
                dimension: 24,
                child: const CircularProgressIndicator(),
              )
            else
              Icon(
                _statusIcons[status],
                key: iconKey,
                color: status == VoiceStatus.notAllowed
                    ? theme.colorScheme.error
                    : null,
              ),
            const SizedBox(width: 8),
            Expanded(
              child: failure != null && failure is! RendererContent<Object?>
                  ? RendererStateView<Object?>(
                      state: failure,
                      onRetryBackpressure: _c.retry,
                      contentBuilder: (context, _) => const SizedBox.shrink(),
                    )
                  : Text(
                      key: const Key('stock-voice-message'),
                      tr(_c.messageKey),
                      style: theme.textTheme.titleMedium,
                    ),
            ),
          ],
        ),
      ),
    );
  }

  void _onChange() {
    if (mounted) setState(() {});
  }

  @override
  void dispose() {
    _c
      ..removeListener(_onChange)
      ..dispose();
    _typed.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final c = _c;
    final transcript = c.transcript;
    return Card(
      key: const Key('stock-voice-panel'),
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            _statusLine(),
            if (c.recording)
              Wrap(
                spacing: 8,
                children: [
                  FilledButton(
                    key: const Key('stock-voice-stop'),
                    onPressed: () => unawaited(c.stopAndSend()),
                    child: Text(tr('stock.voice.stop')),
                  ),
                  TextButton(
                    key: const Key('stock-voice-cancel'),
                    onPressed: () => unawaited(c.cancelRecording()),
                    child: Text(tr('stock.voice.cancel')),
                  ),
                ],
              )
            else
              FilledButton.icon(
                key: const Key('stock-voice-button'),
                onPressed: c.busy ? null : () => unawaited(c.startRecording()),
                icon: const Icon(Icons.mic),
                label: Text(
                  tr(
                    c.status == VoiceStatus.notAllowed
                        ? 'stock.voice.status.tryAgain'
                        : 'stock.voice.button',
                  ),
                ),
              ),
            Wrap(
              spacing: 8,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                Text(
                  tr('stock.voice.lang.title'),
                  style: Theme.of(context).textTheme.bodySmall,
                ),
                _langChip('ru'),
                _langChip('kk'),
              ],
            ),
            // Every Kazakh text here is a machine draft (see app_kk.arb).
            if ((ref.read(voiceUiLocaleProvider) ?? resolveUiLocale()) == 'kk')
              Text(
                key: const Key('stock-voice-kk-draft'),
                tr('stock.voice.kkDraft'),
                style: Theme.of(
                  context,
                ).textTheme.labelSmall?.copyWith(fontStyle: FontStyle.italic),
              ),
            Text(
              key: const Key('stock-voice-example'),
              tr('stock.voice.example').replaceAll('{place}', _examplePlace),
              style: Theme.of(context).textTheme.bodySmall,
            ),
            Text(
              key: const Key('stock-voice-fills'),
              tr('stock.voice.fills'),
              style: Theme.of(context).textTheme.bodySmall,
            ),
            Text(
              key: const Key('stock-voice-hint'),
              tr('stock.voice.mic.hint'),
              style: Theme.of(context).textTheme.bodySmall,
            ),
            TextField(
              key: const Key('stock-voice-text'),
              controller: _typed,
              decoration: InputDecoration(
                hintText: tr('stock.voice.text.hint'),
              ),
            ),
            ValueListenableBuilder<TextEditingValue>(
              valueListenable: _typed,
              builder: (context, typed, _) => TextButton(
                key: const Key('stock-voice-text-send'),
                onPressed: c.busy || typed.text.isEmpty
                    ? null
                    : () => unawaited(c.sendText(_typed.text)),
                child: Text(tr('stock.voice.text.send')),
              ),
            ),
            if (transcript != null && transcript.isNotEmpty)
              Text(
                key: const Key('stock-voice-transcript'),
                '${tr('stock.voice.transcript')}: $transcript',
              ),
          ],
        ),
      ),
    );
  }
}
