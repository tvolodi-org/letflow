/// The voice block shared by the count screen and the stock document forms
/// (REQ-747): a status line, a microphone button, the phrase language control
/// (the choice is remembered on the device) and a typed-phrase field. It only
/// reports the reviewed draft to [onDraft] on Apply; it saves nothing.
library;

import 'dart:async';

import 'package:flutter/gestures.dart' show kTouchSlop;
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../api/api_client.dart' show PostCapableHttpGateway;
import '../../../auth/auth.dart'
    show
        readVoiceLangPref,
        readVoiceModePref,
        readVoicePausePref,
        writeVoicePausePref,
        writeVoiceLangPref,
        writeVoiceModePref;
import '../../../bootstrap/navigation_bootstrap.dart'
    show tenantTokenStoreProvider;
import '../../../i18n/i18n.dart';
import '../../../renderers/renderer_state.dart';
import '../../../renderers/renderer_state_view.dart';
import '../../../offline/install_state.dart' show currentInstallPlatform;
import 'voice_api.dart';
import 'voice_controller.dart';
import 'voice_help.dart';
import 'voice_language.dart';
import 'voice_models.dart';
import 'voice_source.dart';

/// A whole phrase per form, in the phrase language: the words of the demo
/// catalogue. The Kazakh phrases are a MACHINE DRAFT: no native speaker has
/// checked them (for the BA).
const _examples = {
  'ru': {
    'receipt': 'место RA12, позиция краска-0364 15 штук, ответственный я',
    'issue': 'позиция краска-0364 15 штук, со места RA12',
    'transfer': 'позиция краска-0364 15 штук, с места RA12 на место RB03',
    'write_off': 'позиция краска-0364 2 штуки, место RA12',
    'count': 'место RA12, позиция краска-0364 15 штук',
  },
  'kk': {
    'receipt': 'орын RA12, позиция краска-0364 15 дана, жауаптысы мен',
    'issue': 'позиция краска-0364 15 дана, RA12 орнынан',
    'transfer': 'позиция краска-0364 15 дана, RA12 орнынан RB03 орнына',
    'write_off': 'позиция краска-0364 2 дана, орын RA12',
    'count': 'орын RA12, позиция краска-0364 15 дана',
  },
};

String _kindName(String kind) =>
    tr(kind == 'count' ? 'stock.voice.kind.count' : 'stock.doc.kind.$kind');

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
    this.tryApply,
    this.onUndo,
    this.appliedFields,
    this.needsChoice,
    this.chosenEpoch = 0,
    this.onTrainingOn,
  });

  final PostCapableHttpGateway gateway;
  final String kind;
  final void Function(VoiceDraft) onDraft;

  final Future<String?> Function(VoiceDraft)? tryApply;
  final void Function()? onUndo;
  final List<String> Function()? appliedFields;
  final bool Function(VoiceDraft)? needsChoice;

  final int chosenEpoch;
  final void Function()? onTrainingOn;
  final Duration maxRecording;

  @override
  ConsumerState<VoicePanel> createState() => _VoicePanelState();
}

class _VoicePanelState extends ConsumerState<VoicePanel> {
  late final VoiceController _c;
  final TextEditingController _typed = TextEditingController();
  final FocusNode _textFocus = FocusNode();

  @override
  void didUpdateWidget(VoicePanel old) {
    super.didUpdateWidget(old);
    if (old.chosenEpoch != widget.chosenEpoch) _c.itemChosen();
  }

  @override
  void initState() {
    super.initState();
    _c = VoiceController(
      source: ref.read(voiceSourceProvider),
      api: StockVoiceApi(widget.gateway),
      kind: widget.kind,
      onDraft: (d) => widget.onDraft(d),
      tryApply: widget.tryApply,
      onUndo: widget.onUndo,
      appliedFields: widget.appliedFields,
      needsChoice: widget.needsChoice,
      maxRecording: widget.maxRecording,
      platform: currentInstallPlatform(),
      lang: defaultVoiceLang(ref.read(voiceUiLocaleProvider)),
    )..addListener(_onChange);
    _c.onTrainingOn = () => widget.onTrainingOn?.call();
    unawaited(
      readVoiceLangPref(
        ref.read(tenantTokenStoreProvider),
      ).then(_c.restoreLang),
    );
    unawaited(
      readVoiceModePref(
        ref.read(tenantTokenStoreProvider),
      ).then(_c.restoreMode),
    );
    unawaited(
      readVoicePausePref(
        ref.read(tenantTokenStoreProvider),
      ).then(_c.restorePause),
    );
  }

  static const _big = Size(double.infinity, 72);

  Widget _modeControl() => Wrap(
    key: const Key('stock-voice-mode'),
    spacing: 8,
    children: [
      for (final (m, label) in <(String, String)>[
        ('toggle', tr('stock.voice.mode.toggle')),
        ('hold', tr('stock.voice.mode.hold')),
      ])
        ChoiceChip(
          key: Key('stock-voice-mode-$m'),
          label: Text(label),
          selected: _c.mode == m,
          onSelected: _c.busy
              ? null
              : (_) {
                  _c.chooseMode(m);
                  unawaited(
                    writeVoiceModePref(ref.read(tenantTokenStoreProvider), m),
                  );
                },
        ),
    ],
  );

  void _setPause(int ms) {
    _c.choosePause(ms);
    unawaited(writeVoicePausePref(ref.read(tenantTokenStoreProvider), ms));
  }

  /// The pause that ends the phrase: a stepper, 0.5 to 4 s.
  Widget _pauseControl() {
    final ms = _c.pauseMs;
    final s = (ms / 1000).toStringAsFixed(1);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          tr('stock.voice.pause.title'),
          style: Theme.of(context).textTheme.bodySmall,
        ),
        Row(
          key: const Key('stock-voice-pause'),
          children: [
            IconButton(
              key: const Key('stock-voice-pause-less'),
              tooltip: tr('stock.voice.pause.less'),
              icon: const Icon(Icons.remove),
              onPressed: _c.busy || ms <= VoiceController.pauseMinMs
                  ? null
                  : () => _setPause(ms - VoiceController.pauseStepMs),
            ),
            Text(
              '$s ${tr('stock.voice.pause.unit')}',
              key: const Key('stock-voice-pause-value'),
            ),
            IconButton(
              key: const Key('stock-voice-pause-more'),
              tooltip: tr('stock.voice.pause.more'),
              icon: const Icon(Icons.add),
              onPressed: _c.busy || ms >= VoiceController.pauseMaxMs
                  ? null
                  : () => _setPause(ms + VoiceController.pauseStepMs),
            ),
          ],
        ),
      ],
    );
  }

  // The empty long-press handler claims the gesture (design section 8).
  // A move past the touch slop is a scroll: the take is discarded, and the
  // later release sends nothing (the parent list wins the gesture arena but
  // the Listener still gets raw events, so it must watch the movement).
  Offset? _holdDown;

  Widget _holdButton() => Listener(
    onPointerDown: (e) {
      _holdDown = e.position;
      unawaited(_c.holdStart());
    },
    onPointerMove: (e) {
      final d = _holdDown;
      if (d != null && (e.position - d).distance > kTouchSlop) {
        _holdDown = null;
        unawaited(_c.holdCancel());
      }
    },
    onPointerUp: (_) => unawaited(_c.holdEnd()),
    onPointerCancel: (_) => unawaited(_c.holdCancel()),
    child: GestureDetector(
      key: const Key('stock-voice-hold-gesture'),
      onLongPress: () {},
      onSecondaryTap: () {},
      child: FilledButton.icon(
        key: const Key('stock-voice-hold'),
        style: FilledButton.styleFrom(minimumSize: _big),
        onPressed: _c.busy && !_c.recording ? null : () {},
        icon: Icon(_c.recording ? Icons.fiber_manual_record : Icons.mic),
        label: Text(
          tr(_c.recording ? 'stock.voice.hold.release' : 'stock.voice.hold'),
        ),
      ),
    ),
  );

  /// The phrase language as one row that never wraps. A tap on the selected
  /// segment (an empty selection) still counts as the user's choice.
  Widget _langControl() => SegmentedButton<String>(
    key: const Key('stock-voice-lang'),
    showSelectedIcon: false,
    emptySelectionAllowed: true,
    style: const ButtonStyle(visualDensity: VisualDensity.compact),
    segments: [
      for (final lang in const ['ru', 'kk'])
        ButtonSegment<String>(
          value: lang,
          label: Text(
            tr('stock.voice.lang.$lang'),
            key: Key('stock-voice-lang-$lang'),
            maxLines: 1,
            softWrap: false,
            overflow: TextOverflow.ellipsis,
          ),
        ),
    ],
    selected: {_c.lang},
    onSelectionChanged: _c.busy
        ? null
        : (picked) {
            final lang = picked.isEmpty ? _c.lang : picked.single;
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
                      tr(_c.messageKey)
                          .replaceAll('{fields}', _c.filledFields ?? '')
                          .replaceAll('{said}', _kindName(_c.saidKind ?? ''))
                          .replaceAll('{form}', _kindName(widget.kind)),
                      style: theme.textTheme.titleMedium,
                    ),
            ),
          ],
        ),
      ),
    );
  }

  void _onChange() {
    if (_typed.text.isEmpty && _c.transcript != null) {
      _typed.text = _c.transcript!;
    }
    if (mounted) setState(() {});
  }

  @override
  void dispose() {
    _c
      ..removeListener(_onChange)
      ..dispose();
    _typed.dispose();
    _textFocus.dispose();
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
            Row(
              children: [
                Expanded(
                  child: SwitchListTile(
                    key: const Key('stock-voice-training'),
                    dense: true,
                    contentPadding: EdgeInsets.zero,
                    title: Text(tr('stock.voice.training')),
                    value: c.training,
                    onChanged: (v) => c.setTraining(v),
                  ),
                ),
                VoiceHelpButton(lang: c.lang),
              ],
            ),
            _statusLine(),
            if (transcript != null)
              Padding(
                padding: const EdgeInsets.only(bottom: 8),
                child: Text(
                  key: const Key('stock-voice-transcript'),
                  '${tr('stock.voice.transcript')}: '
                  '${transcript.trim().isEmpty ? tr('stock.voice.heardNothing') : transcript}',
                ),
              ),
            if (c.undoAvailable)
              FilledButton(
                key: const Key('stock-voice-undo'),
                style: FilledButton.styleFrom(
                  minimumSize: const Size(0, 48),
                  visualDensity: VisualDensity.standard,
                ),
                onPressed: c.undo,
                child: Text(tr('stock.voice.undo')),
              ),
            if (c.placeChoices.isNotEmpty)
              Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  for (final p in c.placeChoices)
                    Padding(
                      padding: const EdgeInsets.only(bottom: 8),
                      child: FilledButton(
                        key: Key('stock-voice-place-${p.id}'),
                        style: FilledButton.styleFrom(minimumSize: _big),
                        onPressed: c.busy
                            ? null
                            : () => unawaited(c.pickPlace(p)),
                        child: Text(p.label, textAlign: TextAlign.center),
                      ),
                    ),
                ],
              ),
            if (c.pendingDraft != null)
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  for (final (action, callback) in <(String, VoidCallback)>[
                    ('apply', c.applyDraft),
                    (
                      'edit',
                      () {
                        _typed.text = transcript ?? '';
                        _typed.selection = TextSelection.collapsed(
                          offset: _typed.text.length,
                        );
                        c.discardDraft();
                        FocusScope.of(context).requestFocus(_textFocus);
                      },
                    ),
                    if (c.mode != 'hold')
                      ('again', () => unawaited(c.startRecording())),
                    ('discard', c.discardDraft),
                  ])
                    FilledButton(
                      key: Key('stock-voice-$action'),
                      style: FilledButton.styleFrom(
                        minimumSize: const Size(0, 48),
                        visualDensity: VisualDensity.standard,
                      ),
                      onPressed: c.busy ? null : callback,
                      child: Text(tr('stock.voice.$action')),
                    ),
                ],
              ),
            if (c.recording)
              Padding(
                padding: const EdgeInsets.only(bottom: 8),
                child: LinearProgressIndicator(
                  key: const Key('stock-voice-level'),
                  value: c.level,
                  minHeight: 12,
                ),
              ),
            if (c.mode == 'hold')
              _holdButton()
            else if (c.recording)
              Column(
                children: [
                  FilledButton(
                    key: const Key('stock-voice-stop'),
                    style: FilledButton.styleFrom(minimumSize: _big),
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
                style: FilledButton.styleFrom(minimumSize: _big),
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
            const SizedBox(height: 8),
            _modeControl(),
            const SizedBox(height: 8),
            _pauseControl(),
            const SizedBox(height: 8),
            Text(
              tr('stock.voice.lang.title'),
              style: Theme.of(context).textTheme.bodySmall,
            ),
            _langControl(),
            const SizedBox(height: 4),
            // Every Kazakh text here is a machine draft (see app_kk.arb).
            if (c.lang == 'kk' ||
                (ref.read(voiceUiLocaleProvider) ?? resolveUiLocale()) == 'kk')
              Text(
                key: const Key('stock-voice-kk-draft'),
                tr('stock.voice.kkDraft'),
                style: Theme.of(
                  context,
                ).textTheme.labelSmall?.copyWith(fontStyle: FontStyle.italic),
              ),
            Text(
              key: const Key('stock-voice-fills'),
              tr('stock.voice.fills'),
              style: Theme.of(context).textTheme.bodySmall,
            ),
            Text(
              key: const Key('stock-voice-example'),
              tr(
                'stock.voice.example',
              ).replaceAll('{phrase}', _examples[c.lang]![widget.kind]!),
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
              focusNode: _textFocus,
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
          ],
        ),
      ),
    );
  }
}
