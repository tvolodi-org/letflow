/// POST BY VOICE (T-3582, owner D-232 / D-234; design `docs/voice-panel-first-use.md`
/// section 12): idle -> checking -> reading -> listening -> sending -> done |
/// cancelled | failed. The server holds the one-time token and builds the summary
/// from the STORED document; here nothing but the exact confirmation word
/// (heard by the server) or the big button continues. Anything else cancels.
library;

import 'dart:async';

import 'package:flutter/foundation.dart';

import '../../../api/api_error.dart';
import '../count_models.dart' show MalformedStockAnswer;
import 'speech_out.dart';
import 'voice_api.dart';
import 'voice_level.dart';
import 'voice_source.dart';

enum PostVoiceState {
  idle,
  checking,
  reading,
  listening,
  sending,
  done,
  cancelled,
  failed,
}

class PostVoiceController extends ChangeNotifier {
  PostVoiceController({
    required this.api,
    required this.source,
    required this.saveFirst,
    required this.lang,
    this.speech,
    this.cue,
    this.practiceSummary,
    this.window = const Duration(seconds: 6),
    this.pause = const Duration(milliseconds: 1500),
  });

  final StockVoiceApi api;
  final VoiceSource source;

  /// Saves the open document when changed; null = a save error stops here.
  final Future<String?> Function() saveFirst;
  final String lang;

  /// Reads the summary aloud where the platform allows; null = screen only.
  final SpeechPort? speech;
  final CuePort? cue;

  /// TRAINING (the help page's practice copy): a practice document, the whole
  /// dialogue rehearsed, NOTHING saved, NOTHING sent to the server.
  final String? practiceSummary;
  bool get training => practiceSummary != null;

  /// No speech within this window (setting 3 to 10 s) = cancel.
  final Duration window;
  final Duration pause;

  PostVoiceState state = PostVoiceState.idle;
  String messageKey = '';
  String summary = '';

  /// `posted` or `issued_not_posted` once done.
  String? outcome;
  String? reason;

  /// No voice for the phrase language (or speech failed): read the screen.
  bool noVoice = false;

  String? _id;
  String? _token;
  Timer? _timer;
  StreamSubscription<double>? _levels;
  bool _disposed = false;

  bool get open =>
      state == PostVoiceState.reading || state == PostVoiceState.listening;

  /// The big buttons stay there from the summary until the answer.
  bool get canConfirm => open;

  Future<void> start(Uint8List audio) async {
    if (state != PostVoiceState.idle) return;
    if (training) {
      summary = practiceSummary!;
      _set(PostVoiceState.reading, 'stock.voice.post.reading');
      await _readAloud();
      if (_disposed || state != PostVoiceState.reading) return;
      return _listen();
    }
    _set(PostVoiceState.checking, 'stock.voice.post.checking');
    final id = await saveFirst();
    if (_disposed) return;
    if (id == null) {
      return _end(PostVoiceState.failed, 'stock.voice.post.save');
    }
    _id = id;
    try {
      final intent = await api.postIntent(id, audio, lang);
      if (_disposed) return;
      _token = intent.token;
      summary = intent.spoken;
    } on ApiError catch (e) {
      if (!_disposed) _end(PostVoiceState.failed, _refusal(e));
      return;
    }
    _set(PostVoiceState.reading, 'stock.voice.post.reading');
    await _readAloud();
    if (_disposed || state != PostVoiceState.reading) return;
    await _listen();
  }

  /// The microphone is closed while reading; then a short pause and a beep.
  /// No voice for [lang] or a speech failure: the large text stays, two cues.
  Future<void> _readAloud() async {
    var read = false;
    try {
      final s = speech;
      if (s != null && await s.hasVoice(lang)) {
        await s.speak(spellCodes(summary), lang);
        read = true;
      }
    } on Object {
      read = false;
    }
    if (_disposed) return;
    noVoice = !read;
    if (!read) notifyListeners();
    try {
      await cue?.beep(read ? 1 : 2);
    } on Object {
      // A cue is a help, never a failure.
    }
    if (read) await Future<void>.delayed(pause ~/ 3);
  }

  Future<void> _listen() async {
    final started = await source.start();
    if (_disposed || state != PostVoiceState.reading) {
      if (started is VoiceStarted) unawaited(source.cancel());
      return;
    }
    if (started is! VoiceStarted) {
      _set(PostVoiceState.reading, 'stock.voice.post.buttons');
      return; // no microphone: the buttons are the way
    }
    _set(PostVoiceState.listening, 'stock.voice.post.listening');
    final s = source;
    if (s is LevelSource) {
      final d = LevelDetector(pause: pause);
      _levels = (s as LevelSource).levels().listen((db) {
        if (d.add(db)) unawaited(_stopAndSend());
      }, onError: (Object _) {});
    }
    _timer = Timer(window, () => unawaited(_stopAndSend()));
  }

  Future<void> _stopAndSend() async {
    if (state != PostVoiceState.listening) return;
    _unlisten();
    final bytes = await source.stop();
    if (_disposed) return;
    if (bytes == null) {
      return _end(PostVoiceState.cancelled, 'stock.voice.post.nothing');
    }
    await _confirm(bytes);
  }

  /// The big Confirm button: the same token, `by: button`.
  Future<void> confirmByButton() async {
    if (!canConfirm) return;
    _unlisten();
    unawaited(source.cancel());
    await _confirm(null);
  }

  Future<void> _confirm(Uint8List? bytes) async {
    if (training) {
      outcome = 'practice';
      return _end(PostVoiceState.done, 'stock.voice.post.practiceDone');
    }
    _set(PostVoiceState.sending, 'stock.voice.post.sending');
    for (var attempt = 0; attempt < 2; attempt++) {
      try {
        final (out, why) = await api.postConfirm(
          _id!,
          _token!,
          lang,
          bytes: bytes,
        );
        if (_disposed) return;
        outcome = out;
        reason = why;
        return switch (out) {
          'posted' => _end(PostVoiceState.done, 'stock.voice.post.posted'),
          'issued_not_posted' => _end(
            PostVoiceState.done,
            'stock.voice.post.issuedNotPosted',
          ),
          _ => _end(PostVoiceState.cancelled, 'stock.voice.post.cancelled'),
        };
      } on ApiError catch (e) {
        if (_disposed) return;
        // A lost answer: ask again with the same token (the server returns the
        // FIRST outcome, so nothing is done twice); never assume.
        if (e is! NetworkUnavailableError && e is! ServerError) {
          return _end(PostVoiceState.failed, _refusal(e));
        }
        _set(PostVoiceState.sending, 'stock.voice.post.checkingState');
      } on MalformedStockAnswer {
        break;
      }
    }
    if (!_disposed) _end(PostVoiceState.failed, 'stock.voice.post.unknown');
  }

  /// The Cancel button, a form edit, leaving the screen, the app in the
  /// background: all the same. Once sending, the server decides.
  void cancel() {
    if (state == PostVoiceState.sending || state == PostVoiceState.done) return;
    if (state == PostVoiceState.cancelled || state == PostVoiceState.failed) {
      return;
    }
    _unlisten();
    unawaited(source.cancel());
    _end(PostVoiceState.cancelled, 'stock.voice.post.cancelled');
  }

  String _refusal(ApiError e) => switch (e) {
    ValidationError(:final reason) when reason == 'too_many_lines' =>
      'stock.voice.post.tooMany',
    ValidationError(:final reason) when reason == 'voice_post_off' =>
      'stock.voice.post.off',
    ForbiddenError() => 'stock.voice.post.forbidden',
    NetworkUnavailableError() => 'stock.voice.post.network',
    _ => 'stock.voice.post.failed',
  };

  void _unlisten() {
    _timer?.cancel();
    unawaited(_levels?.cancel());
    _levels = null;
  }

  void _end(PostVoiceState s, String key) {
    _unlisten();
    _token = null;
    _set(s, key);
  }

  void _set(PostVoiceState s, String key) {
    state = s;
    messageKey = key;
    if (!_disposed) notifyListeners();
  }

  @override
  void dispose() {
    _disposed = true;
    _unlisten();
    if (state == PostVoiceState.listening) unawaited(source.cancel());
    super.dispose();
  }
}
