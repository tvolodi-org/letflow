/// The browser's speechSynthesis (PWA), through `package:web`; needs a browser,
/// so the decisions live in pure Dart and the compile is checked by analyze.
library;

import 'dart:async';
import 'dart:js_interop';
import 'dart:js_interop_unsafe';

import 'package:web/web.dart' as web;

import 'speech_out.dart';

const _tags = {'ru': 'ru-RU', 'kk': 'kk-KZ', 'en': 'en-US'};

class _WebSpeech implements SpeechPort {
  @override
  Future<bool> hasVoice(String lang) async => web.window.speechSynthesis
      .getVoices()
      .toDart
      .any((v) => v.lang.toLowerCase().startsWith(lang.toLowerCase()));

  @override
  Future<void> speak(String text, String lang) {
    final done = Completer<void>();
    final u = web.SpeechSynthesisUtterance(text)..lang = _tags[lang] ?? lang;
    u.onend = ((web.Event _) {
      if (!done.isCompleted) done.complete();
    }).toJS;
    u.onerror = ((web.Event _) {
      if (!done.isCompleted) done.completeError(StateError('speech failed'));
    }).toJS;
    web.window.speechSynthesis.cancel();
    web.window.speechSynthesis.speak(u);
    return done.future.timeout(const Duration(seconds: 60));
  }

  @override
  void prime() => web.window.speechSynthesis.speak(
    web.SpeechSynthesisUtterance('')..volume = 0,
  );
}

SpeechPort? createSpeechPort() =>
    (web.window as JSObject).has('speechSynthesis') ? _WebSpeech() : null;
