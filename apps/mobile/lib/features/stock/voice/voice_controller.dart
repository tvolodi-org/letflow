/// Records or takes a typed phrase, sends it to the voice route and hands the
/// answered draft to the screen on Apply (REQ-747). Independent of the count and form
/// controllers: a voice failure never blocks typing or scanning. It never
/// saves, counts or posts; audio, transcript and draft live in memory only.
library;

import 'dart:async';

import 'package:flutter/foundation.dart';

import '../../../api/api_error.dart';
import '../../../i18n/catalogue.dart';
import '../../../renderers/renderer_state.dart';
import '../count_models.dart';
import '../../../offline/install_state.dart' show InstallPlatform;
import 'voice_api.dart';
import 'voice_failure.dart';
import 'voice_language.dart';
import 'voice_level.dart';
import 'voice_models.dart';
import 'voice_source.dart';

/// The kinds a phrase can name (the server answers `unknown` otherwise).
const _kinds = {'receipt', 'issue', 'transfer', 'count'};

/// The status line's state; [starting] waits for the browser or phone.
enum VoiceStatus {
  ready,
  notAllowed,
  starting,
  listening,
  sending,
  understood,
  nothing,
  problem,
}

class VoiceController extends ChangeNotifier {
  VoiceController({
    required this.source,
    required this.api,
    required this.kind,
    required this.onDraft,
    this.maxRecording = const Duration(seconds: 60),
    required this.lang,
    this.tryApply,
    this.onUndo,
    this.appliedFields,
    this.needsChoice,
    this.platform = InstallPlatform.other,
    this.onPostCommand,
    this.onSaveCommand,
  });

  /// T-3627: the exact save phrase was heard; null where no document is open.
  final void Function()? onSaveCommand;

  /// T-3582: the exact post command was heard (with its audio, for the
  /// server to hear again); the post dialogue starts there.
  final void Function(Uint8List audio, String lang)? onPostCommand;

  /// Picks the fix text of a refused microphone (iOS, Android, else the
  /// desktop Chrome or Edge text).
  final InstallPlatform platform;

  final Future<String?> Function(VoiceDraft)? tryApply;

  final void Function()? onUndo;

  final List<String> Function()? appliedFields;

  final bool Function(VoiceDraft)? needsChoice;

  final VoiceSource source;
  final StockVoiceApi api;
  final String kind; // of the screen: `count`, `receipt`, ...
  final void Function(VoiceDraft) onDraft;
  final Duration maxRecording;

  VoiceStatus status = VoiceStatus.ready;

  /// `ru` or `kk`.
  String lang;
  bool _chosen = false;
  String messageKey = 'stock.voice.status.ready';
  RendererState<Object?>? failure;

  /// The words of the last answer (empty: none), kept until the next start.
  String? transcript;

  /// The kind heard when it is not the kind of the screen.
  String? saidKind;
  VoiceDraft? pendingDraft;

  /// Likely places when the words matched no one place (T-3551): the user
  /// picks one; nothing is chosen silently.
  List<VoicePlace> placeChoices = const [];
  VoiceDraft? _lastDraft;

  bool undoAvailable = false;
  String? filledFields;
  VoiceDraft? _filled;
  Timer? _undoTimer;
  String? _lastText;
  Timer? _cap;
  StreamSubscription<double>? _levels;
  double level = 0; // the bar while listening, 0..1
  bool _disposed = false;

  /// `toggle` (tap, tap or the pause) or `hold` (push to talk).
  String mode = 'toggle';

  /// Training (design section 11): nothing is applied or saved; the panel only
  /// says what it understood.
  bool training = false;

  /// Called when training turns on, so the form drops pending item choices.
  void Function()? onTrainingOn;

  void setTraining(bool on) {
    training = on;
    if (on) {
      // Section 11: training must not reach the live draft, so a pending Undo
      // of an earlier real fill is dropped.
      undoAvailable = false;
      _undoTimer?.cancel();
      onTrainingOn?.call();
    }
    _notify();
  }

  bool _held = false;
  bool _tapStart = false;
  bool _modeChosen = false;
  final Stopwatch _heldFor = Stopwatch();

  bool get recording => status == VoiceStatus.listening;

  bool get busy =>
      recording ||
      status == VoiceStatus.starting ||
      status == VoiceStatus.sending;

  void chooseLang(String l) {
    if (!isVoiceLang(l)) return;
    lang = l;
    _chosen = true;
    _notify();
  }

  /// The choice remembered on the device; a late answer never overrides a
  /// language the user already tapped.
  void restoreLang(String? saved) {
    if (_chosen || saved == null || !isVoiceLang(saved)) return;
    lang = saved;
    _notify();
  }

  /// The pause that ends the phrase: 0.5 to 4 s in 0.5 s steps, 1.5 s default.
  static const pauseMinMs = 500, pauseMaxMs = 4000, pauseStepMs = 500;
  int pauseMs = 1500;
  bool _pauseChosen = false;

  void choosePause(int ms) {
    if (ms < pauseMinMs || ms > pauseMaxMs || ms % pauseStepMs != 0) return;
    _pauseChosen = true;
    pauseMs = ms;
    _notify();
  }

  void restorePause(int? saved) {
    if (_pauseChosen || saved == null) return;
    if (saved < pauseMinMs || saved > pauseMaxMs || saved % pauseStepMs != 0) {
      return;
    }
    pauseMs = saved;
    _notify();
  }

  void chooseMode(String m) {
    if (busy || (m != 'toggle' && m != 'hold')) return;
    _modeChosen = true;
    mode = m;
    _notify();
  }

  void restoreMode(String? saved) {
    if (_modeChosen || busy || (saved != 'toggle' && saved != 'hold')) return;
    mode = saved!;
    _notify();
  }

  Future<void> holdStart() async {
    if (busy) return;
    _held = true;
    _heldFor
      ..reset()
      ..start();
    await startRecording();
  }

  /// A release before the recorder confirmed, or under 0.3 s, sends nothing.
  Future<void> holdEnd() async {
    final wasHeld = _held;
    _held = false;
    if (!wasHeld || !recording) return;
    if (_heldFor.elapsedMilliseconds < 300) {
      await cancelRecording();
      _show(VoiceStatus.ready, 'stock.voice.hold.short');
      return;
    }
    await stopAndSend();
  }

  Future<void> holdCancel() async {
    _held = false;
    await cancelRecording();
  }

  Future<void> startRecording() async {
    if (busy) return;
    _tapStart = !_held;
    _clear();
    _show(VoiceStatus.starting, 'stock.voice.status.waiting');
    final started = await source.start();
    if (_disposed) {
      unawaited(source.cancel());
      return;
    }
    switch (started) {
      case VoiceStarted() when mode == 'hold' && !_held && !_tapStart:
        await source.cancel();
        _show(VoiceStatus.ready, 'stock.voice.hold.again');
      case VoiceStarted():
        _cap = Timer(maxRecording, () => unawaited(stopAndSend()));
        _listen();
        _show(VoiceStatus.listening, 'stock.voice.recording');
      case VoicePermissionDenied():
        _show(VoiceStatus.notAllowed, switch (platform) {
          InstallPlatform.ios => 'stock.voice.mic.denied.ios',
          InstallPlatform.android => 'stock.voice.mic.denied.android',
          InstallPlatform.other => 'stock.voice.mic.denied.desktop',
        });
      case VoiceUnavailable():
        _show(VoiceStatus.problem, 'stock.voice.mic.unavailable');
    }
  }

  /// Moves the bar and stops after speech and a pause. A recorder without
  /// levels, or a failing level stream, leaves Stop and the cap.
  void _listen() {
    level = 0;
    final source = this.source;
    if (source is! LevelSource) return;
    final detector = LevelDetector(pause: Duration(milliseconds: pauseMs));
    _levels = (source as LevelSource).levels().listen((db) {
      final pause = detector.add(db);
      level = detector.fill;
      pause && mode == 'toggle' ? unawaited(stopAndSend()) : _notify();
    }, onError: (Object _) {});
  }

  void _unlisten() {
    _cap?.cancel();
    unawaited(_levels?.cancel());
    _levels = null;
  }

  Future<void> stopAndSend() async {
    if (!recording) return;
    _unlisten();
    final l = lang;
    // Sending at once: a second Stop, or the pause, cannot stop twice.
    _show(VoiceStatus.sending, 'stock.voice.sending');
    final bytes = await source.stop();
    if (_disposed) return;
    if (bytes == null) {
      _show(VoiceStatus.problem, 'stock.voice.mic.unavailable');
      return;
    }
    await _send(() => api.draftAudio(bytes, l, kind: _formKind), spoken: true);
    if (!_disposed && _lastDraft?.isPostCommand == true && !training) {
      onPostCommand?.call(bytes, l);
    }
    await _offerPlaces(bytes, l);
  }

  Future<void> cancelRecording() async {
    if (!recording) return;
    _unlisten();
    _show(VoiceStatus.ready, 'stock.voice.status.ready');
    await source.cancel();
  }

  /// [text] is sent unchanged; only the empty string is refused here.
  Future<void> sendText(String text) async {
    final l = lang;
    if (text.isEmpty || busy) return;
    _lastText = text;
    _clear();
    await _send(() => api.draftText(text, l, kind: _formKind));
  }

  /// Re-runs the last typed phrase (an audio retry means recording again).
  Future<void> retry() async {
    final t = _lastText;
    if (t != null) await sendText(t);
  }

  void _clear() {
    failure = null;
    transcript = null;
    pendingDraft = null;
    placeChoices = const [];
    _lastDraft = null;
    undoAvailable = false;
    _undoTimer?.cancel();
  }

  Future<void> applyDraft() async {
    final draft = pendingDraft;
    if (busy || draft == null) return;
    pendingDraft = null;
    _notify();
    if (training) {
      _trainingPreview(draft);
      return;
    }
    if (tryApply == null) {
      onDraft(draft);
      return;
    }
    await _fill(draft);
  }

  /// Training: shows the parsed values and touches nothing (no apply, no undo).
  void _trainingPreview(VoiceDraft draft) {
    String? place(VoicePlace? p) => p?.label;
    final from = place(draft.location);
    final to = place(draft.toLocation);
    filledFields = [
      if (from != null || to != null)
        '${tr('stock.voice.field.place')}: ${[?from, ?to].join(' → ')}',
      if (draft.items.isNotEmpty)
        '${tr('stock.voice.field.item')}: ${draft.items.map((i) => i.label).join(', ')}',
      if (draft.quantity != null)
        '${tr('stock.voice.field.quantity')}: ${draft.quantity}',
    ].join('; ');
    pendingDraft = null;
    saidKind = draft.kind;
    _show(VoiceStatus.understood, 'stock.voice.status.trained');
  }

  String? get _formKind => tryApply != null ? kind : null;

  void itemChosen() {
    if (training) return;
    _markFilled(_filled ?? pendingDraft);
  }

  Future<void> _fill(VoiceDraft draft) async {
    final reason = await tryApply!(draft);
    if (_disposed) return;
    if (reason != null) {
      saidKind = draft.kind;
      _filled = draft; // Undo of the places already set, after the pick
      _show(VoiceStatus.nothing, reason);
      return;
    }
    _markFilled(draft);
  }

  void _markFilled(VoiceDraft? draft) {
    if (draft == null || _disposed || training) return;
    _filled = draft;
    final applied = appliedFields?.call() ?? ['place', 'item', 'quantity'];
    if (draft.addsLine && draft.items.length == 1) {
      // T-3629: the line added, as the person will see it.
      filledFields = [
        draft.items.first.label,
        if (draft.quantity != null) '× ${draft.quantity}',
      ].join(' ');
    } else {
      filledFields = _fieldWords(applied);
    }
    undoAvailable = true;
    _undoTimer?.cancel();
    _undoTimer = Timer(const Duration(seconds: 10), () {
      undoAvailable = false;
      _notify();
    });
    _show(VoiceStatus.understood, 'stock.voice.status.filled');
  }

  String _fieldWords(List<String> applied) {
    return [
      if (applied.contains('place')) tr('stock.voice.field.place'),
      if (applied.contains('item')) tr('stock.voice.field.item'),
      if (applied.contains('quantity')) tr('stock.voice.field.quantity'),
    ].join(', ');
  }

  void undo() {
    if (!undoAvailable) return;
    undoAvailable = false;
    _undoTimer?.cancel();
    onUndo?.call();
    pendingDraft = _filled;
    _show(VoiceStatus.nothing, 'stock.voice.status.undone');
  }

  void discardDraft() {
    if (busy) return;
    _clear();
    _show(VoiceStatus.ready, 'stock.voice.status.ready');
  }

  /// The draft named no place on a form that needs one: ask the server for
  /// the likely places by name. A failure here changes nothing.
  Future<void> _offerPlaces(Uint8List bytes, String l) async {
    final d = _lastDraft;
    if (_disposed ||
        d == null ||
        training ||
        tryApply == null ||
        kind == 'count' ||
        d.location != null ||
        d.addsLine ||
        undoAvailable ||
        (d.kind != kind && d.kind != 'unknown') ||
        !(status == VoiceStatus.nothing || status == VoiceStatus.understood)) {
      return;
    }
    List<VoicePlace> found;
    try {
      found = await api.placeCandidates(bytes, l);
    } on Object {
      return;
    }
    if (_disposed || found.isEmpty) return;
    placeChoices = found;
    _show(VoiceStatus.understood, 'stock.voice.status.choosePlace');
  }

  Future<void> pickPlace(VoicePlace place) async {
    final d = _lastDraft;
    if (d == null || busy || tryApply == null) return;
    placeChoices = const [];
    pendingDraft = null;
    await _fill(
      VoiceDraft(
        kind: kind,
        items: d.items,
        location: place,
        toLocation: d.toLocation,
        quantity: d.quantity,
        transcript: d.transcript,
        notice: d.notice,
        lineStatus: d.lineStatus,
      ),
    );
  }

  Future<void> _send(
    Future<VoiceDraft> Function() call, {
    bool spoken = false,
  }) async {
    _lastDraft = null;
    _show(VoiceStatus.sending, 'stock.voice.sending');
    _cap = Timer(
      const Duration(seconds: 10),
      () => _show(VoiceStatus.sending, 'stock.voice.status.stillWorking'),
    );
    VoiceDraft? draft;
    try {
      draft = await call();
    } on ApiError catch (e) {
      if (_disposed) return;
      switch (mapVoiceError(e)) {
        case VoiceMessage(:final key):
          messageKey = key;
        case VoiceState(:final state):
          failure = state;
      }
    } on MalformedStockAnswer {
      if (_disposed) return;
      failure = const RendererFetchFailure();
    }
    if (_disposed) return;
    _cap?.cancel();
    if (draft == null) {
      _show(VoiceStatus.problem, messageKey);
      return;
    }
    transcript = draft.transcript;
    _lastDraft = draft;
    if (draft.modelOff) {
      _show(VoiceStatus.problem, 'stock.voice.modelOff');
      return;
    }
    pendingDraft = null;
    if (draft.isSaveCommand && !training) {
      if (onSaveCommand == null) {
        _show(VoiceStatus.problem, 'stock.voice.save.noDocument');
      } else {
        _show(VoiceStatus.ready, 'stock.voice.status.ready');
        onSaveCommand!.call();
      }
      return;
    }
    if (draft.isPostCommand && !training && onPostCommand != null) {
      // T-5645: only the SPOKEN command opens the confirmation (the server
      // needs the audio of the command). A typed one is recognised and posts
      // nothing, so the answer must not promise a confirmation.
      _show(
        VoiceStatus.ready,
        spoken ? 'stock.voice.post.heard' : 'stock.voice.post.typed',
      );
      return;
    }
    if (training &&
        (draft.items.isNotEmpty ||
            draft.location != null ||
            draft.toLocation != null ||
            draft.quantity != null)) {
      _trainingPreview(draft);
      return;
    }
    if (tryApply != null && draft.kind == 'unknown') {
      draft = VoiceDraft(
        kind: kind,
        items: draft.items,
        location: draft.location,
        toLocation: draft.toLocation,
        quantity: draft.quantity,
        transcript: draft.transcript,
        notice: draft.notice,
        lineStatus: draft.lineStatus,
      );
    }
    // A count needs an item; a document form also takes a place alone.
    final place = switch (kind) {
      'count' => null,
      'transfer' => draft.location ?? draft.toLocation,
      _ => draft.location,
    };
    if (tryApply != null && draft.addsLine && draft.kind == kind) {
      // T-3629: «добавь позицию ...» adds ONE line whatever the place says.
      if (draft.lineStatus == 'not_found') {
        saidKind = draft.kind;
        _show(VoiceStatus.nothing, 'stock.voice.status.lineNotFound');
      } else if (draft.lineStatus == 'no_quantity') {
        pendingDraft = draft;
        _show(VoiceStatus.understood, 'stock.voice.status.noQuantity');
      } else {
        await _fill(draft);
      }
    } else if (draft.kind != kind && _kinds.contains(draft.kind)) {
      pendingDraft = draft; // Apply / Edit / Say again stay
      saidKind = draft.kind;
      _show(VoiceStatus.nothing, 'stock.voice.status.otherKind');
    } else if (tryApply != null &&
        draft.kind == kind &&
        draft.items.length == 1 &&
        draft.quantity != null &&
        !(needsChoice?.call(draft) ?? false)) {
      await _fill(draft);
    } else if (draft.kind == kind && draft.items.isNotEmpty) {
      pendingDraft = draft;
      _show(
        VoiceStatus.understood,
        draft.quantity == null
            ? 'stock.voice.status.noQuantity'
            : 'stock.voice.status.understood',
      );
    } else if (draft.kind == kind && place != null) {
      if (tryApply != null) {
        await _fill(draft); // the form says what it really changed
      } else {
        pendingDraft = draft;
        _show(VoiceStatus.nothing, 'stock.voice.status.onlyPlace');
      }
    } else if (!_kinds.contains(draft.kind)) {
      _show(VoiceStatus.nothing, 'stock.voice.status.noKind');
    } else {
      _show(VoiceStatus.nothing, 'stock.voice.status.nothing');
    }
  }

  void _show(VoiceStatus next, String key) {
    status = next;
    messageKey = key;
    _notify();
  }

  void _notify() {
    if (!_disposed) notifyListeners();
  }

  @override
  void dispose() {
    _disposed = true;
    _undoTimer?.cancel();
    _unlisten();
    if (recording) unawaited(source.cancel());
    super.dispose();
  }
}
