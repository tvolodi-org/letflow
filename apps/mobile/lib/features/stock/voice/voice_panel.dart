/// The voice block shared by the count screen and the stock document forms
/// (REQ-747): a status line, a microphone button and a typed-phrase field. It only
/// reports the reviewed draft to [onDraft] on Apply; it saves nothing.
library;

import 'dart:async';
import 'dart:typed_data';

import 'package:flutter/gestures.dart' show kTouchSlop;
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../api/api_client.dart' show PostCapableHttpGateway;
import '../../../auth/auth.dart'
    show
        readVoiceModePref,
        readVoicePausePref,
        writeVoicePausePref,
        writeVoiceModePref;
import '../../../bootstrap/navigation_bootstrap.dart'
    show tenantTokenStoreProvider;
import '../../../i18n/i18n.dart';
import '../../../renderers/renderer_state.dart';
import '../../../renderers/renderer_state_view.dart';
import '../../../offline/install_state.dart' show currentInstallPlatform;
import 'voice_api.dart';
import 'voice_controller.dart';
import '../stock_bars.dart';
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

/// "Voice options" stay as the user left them for the session.
final stockVoiceOptionsOpenProvider = StateProvider<bool>((ref) => false);

/// An offer to choose from: outlined, full width, 48 px.
class VoiceOffer extends StatelessWidget {
  const VoiceOffer({super.key, required this.label, required this.onPressed});

  final String label;
  final VoidCallback? onPressed;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(bottom: 8),
    child: OutlinedButton(
      style: OutlinedButton.styleFrom(
        minimumSize: const Size(double.infinity, 48),
      ),
      onPressed: onPressed,
      child: Text(label, textAlign: TextAlign.center),
    ),
  );
}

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
    this.onPostCommand,
    this.onSaveCommand,
    this.filledMic = true,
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
  final void Function(Uint8List, String)? onPostCommand;

  /// T-3627: save the open draft by voice.
  final void Function()? onSaveCommand;
  final Duration maxRecording;

  /// The microphone is the filled button of the screen; false where another
  /// button is, such as Save on a document form. It decides the microphone
  /// only: Stop and Apply are the next step whenever they are shown, so they
  /// are always filled, and a heard phrase that waits takes the fill from the
  /// microphone.
  final bool filledMic;

  @override
  ConsumerState<VoicePanel> createState() => _VoicePanelState();
}

class _VoicePanelState extends ConsumerState<VoicePanel> {
  late final VoiceController _c;
  final TextEditingController _typed = TextEditingController();
  final FocusNode _textFocus = FocusNode();
  final GlobalKey _places = GlobalKey();
  bool _placesShown = false;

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
      onPostCommand: widget.onPostCommand,
      onSaveCommand: widget.onSaveCommand,
      platform: currentInstallPlatform(),
      lang: defaultVoiceLang(
        userUiLocale.value ?? ref.read(voiceUiLocaleProvider),
      ),
    )..addListener(_onChange);
    _c.onTrainingOn = () => widget.onTrainingOn?.call();
    userUiLocale.addListener(_followGui);
    _c.training = ref.read(stockTrainingProvider);
    ref.listenManual(stockTrainingProvider, (_, on) => _c.setTraining(on));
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
  static const _mic = Size(48, 56);

  /// The filled or the outlined form of a button (one filled per screen).
  Widget _button({
    required bool filled,
    Key? key,
    required VoidCallback? onPressed,
    required Widget label,
    Widget? icon,
    Size minimumSize = const Size(0, 48),
  }) {
    final style = ButtonStyle(
      minimumSize: WidgetStatePropertyAll(minimumSize),
      padding: const WidgetStatePropertyAll(
        EdgeInsets.symmetric(horizontal: 12, vertical: 8),
      ),
      visualDensity: VisualDensity.standard,
    );
    if (filled) {
      return icon == null
          ? FilledButton(
              key: key,
              style: style,
              onPressed: onPressed,
              child: label,
            )
          : FilledButton.icon(
              key: key,
              style: style,
              onPressed: onPressed,
              icon: icon,
              label: label,
            );
    }
    return icon == null
        ? OutlinedButton(
            key: key,
            style: style,
            onPressed: onPressed,
            child: label,
          )
        : OutlinedButton.icon(
            key: key,
            style: style,
            onPressed: onPressed,
            icon: icon,
            label: label,
          );
  }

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
      child: _button(
        filled: _micFilled,
        key: const Key('stock-voice-hold'),
        minimumSize: _mic,
        onPressed: _c.busy && !_c.recording ? null : () {},
        icon: Icon(_c.recording ? Icons.fiber_manual_record : Icons.mic),
        label: Text(
          tr(_c.recording ? 'stock.voice.hold.release' : 'stock.voice.hold'),
        ),
      ),
    ),
  );

  bool get _micFilled => widget.filledMic && _c.pendingDraft == null;

  void _followGui() => _c.chooseLang(defaultVoiceLang());

  /// Nothing to report: the line is one word, the sentence is in the options.
  bool get _atRest => _c.messageKey == _readyKey;

  static const _readyKey = 'stock.voice.status.ready';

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
        padding: const EdgeInsets.only(right: 8),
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
                      tr(_atRest ? 'stock.voice.title' : _c.messageKey)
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
    if (!mounted) return;
    setState(() {});
    final asks = _c.placeChoices.isNotEmpty;
    if (asks && !_placesShown) _showPlaces();
    _placesShown = asks;
  }

  /// "Which place?" comes into view.
  void _showPlaces() => WidgetsBinding.instance.addPostFrameCallback((_) {
    final context = _places.currentContext;
    if (context == null || !context.mounted) return;
    unawaited(
      Scrollable.ensureVisible(
        context,
        alignmentPolicy: ScrollPositionAlignmentPolicy.keepVisibleAtEnd,
      ),
    );
  });

  @override
  void dispose() {
    userUiLocale.removeListener(_followGui);
    _c
      ..removeListener(_onChange)
      ..dispose();
    _typed.dispose();
    _textFocus.dispose();
    super.dispose();
  }

  /// The typed phrase, the mode, the pause and the explanation.
  List<Widget> _options(String? transcript) {
    final c = _c;
    final body = Theme.of(context).textTheme.bodyMedium;
    return [
      _modeControl(),
      const SizedBox(height: 8),
      _pauseControl(),
      const SizedBox(height: 8),
      // Every Kazakh text here is a machine draft (see app_kk.arb).
      if (c.lang == 'kk' ||
          (ref.read(voiceUiLocaleProvider) ?? resolveUiLocale()) == 'kk')
        Text(
          key: const Key('stock-voice-kk-draft'),
          tr('stock.voice.kkDraft'),
          style: body?.copyWith(fontStyle: FontStyle.italic),
        ),
      Text(
        key: const Key('stock-voice-ready-hint'),
        tr(_readyKey),
        style: body,
      ),
      Text(
        key: const Key('stock-voice-fills'),
        tr('stock.voice.fills'),
        style: body,
      ),
      Text(
        key: const Key('stock-voice-example'),
        tr(
          'stock.voice.example',
        ).replaceAll('{phrase}', _examples[c.lang]![widget.kind]!),
        style: body,
      ),
      Text(
        key: const Key('stock-voice-hint'),
        tr('stock.voice.mic.hint'),
        style: body,
      ),
      const SizedBox(height: 8),
      TextField(
        key: const Key('stock-voice-text'),
        controller: _typed,
        focusNode: _textFocus,
        decoration: InputDecoration(hintText: tr('stock.voice.text.hint')),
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
    ];
  }

  void _editTranscript(String? transcript) {
    _typed.text = transcript ?? '';
    _typed.selection = TextSelection.collapsed(offset: _typed.text.length);
    _c.discardDraft();
    ref.read(stockVoiceOptionsOpenProvider.notifier).state = true;
    // The field exists from the next frame on.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _textFocus.requestFocus();
    });
  }

  @override
  Widget build(BuildContext context) {
    final c = _c;
    final transcript = c.transcript;
    final open = ref.watch(stockVoiceOptionsOpenProvider);
    final Widget? mic = c.mode == 'hold'
        ? _holdButton()
        : c.recording
        ? null
        : _button(
            filled: _micFilled,
            key: const Key('stock-voice-button'),
            minimumSize: _mic,
            onPressed: c.busy ? null : () => unawaited(c.startRecording()),
            icon: const Icon(Icons.mic),
            label: Text(
              tr(
                c.status == VoiceStatus.notAllowed
                    ? 'stock.voice.status.tryAgain'
                    : 'stock.voice.button',
              ),
              textAlign: TextAlign.center,
            ),
          );
    return Card(
      key: const Key('stock-voice-panel'),
      // The screen around it sets the gaps.
      margin: EdgeInsets.zero,
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              key: const Key('stock-voice-row'),
              children: [
                Expanded(child: _statusLine()),
                if (mic != null)
                  ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 160),
                    child: mic,
                  ),
              ],
            ),
            if (transcript != null)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 8),
                child: Text(
                  key: const Key('stock-voice-transcript'),
                  '${tr('stock.voice.transcript')}: '
                  '${transcript.trim().isEmpty ? tr('stock.voice.heardNothing') : transcript}',
                ),
              ),
            if (c.undoAvailable)
              OutlinedButton(
                key: const Key('stock-voice-undo'),
                style: OutlinedButton.styleFrom(
                  minimumSize: const Size(0, 48),
                  visualDensity: VisualDensity.standard,
                ),
                onPressed: c.undo,
                child: Text(tr('stock.voice.undo')),
              ),
            if (c.placeChoices.isNotEmpty)
              Padding(
                padding: const EdgeInsets.only(top: 8),
                child: Column(
                  key: _places,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    for (final p in c.placeChoices)
                      VoiceOffer(
                        key: Key('stock-voice-place-${p.id}'),
                        label: p.label,
                        onPressed: c.busy
                            ? null
                            : () => unawaited(c.pickPlace(p)),
                      ),
                  ],
                ),
              ),
            if (c.pendingDraft != null)
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  _button(
                    filled: true,
                    key: const Key('stock-voice-apply'),
                    onPressed: c.busy ? null : c.applyDraft,
                    label: Text(tr('stock.voice.apply')),
                  ),
                  for (final (action, callback) in <(String, VoidCallback)>[
                    ('edit', () => _editTranscript(transcript)),
                    if (c.mode != 'hold')
                      ('again', () => unawaited(c.startRecording())),
                    ('discard', c.discardDraft),
                  ])
                    OutlinedButton(
                      key: Key('stock-voice-$action'),
                      style: OutlinedButton.styleFrom(
                        minimumSize: const Size(0, 48),
                        visualDensity: VisualDensity.standard,
                      ),
                      onPressed: c.busy ? null : callback,
                      child: Text(tr('stock.voice.$action')),
                    ),
                ],
              ),
            if (c.recording) ...[
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 8),
                child: LinearProgressIndicator(
                  key: const Key('stock-voice-level'),
                  value: c.level,
                  minHeight: 12,
                ),
              ),
              if (c.mode != 'hold')
                Column(
                  children: [
                    _button(
                      filled: true,
                      key: const Key('stock-voice-stop'),
                      minimumSize: _big,
                      onPressed: () => unawaited(c.stopAndSend()),
                      label: Text(tr('stock.voice.stop')),
                    ),
                    TextButton(
                      key: const Key('stock-voice-cancel'),
                      onPressed: () => unawaited(c.cancelRecording()),
                      child: Text(tr('stock.voice.cancel')),
                    ),
                  ],
                ),
            ],
            TextButton.icon(
              key: const Key('stock-voice-options'),
              onPressed: () =>
                  ref.read(stockVoiceOptionsOpenProvider.notifier).state =
                      !open,
              icon: Icon(open ? Icons.expand_less : Icons.expand_more),
              label: Text(tr('stock.voice.options')),
            ),
            if (open) ..._options(transcript),
          ],
        ),
      ),
    );
  }
}
