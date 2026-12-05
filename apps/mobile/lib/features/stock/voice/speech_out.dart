/// POST BY VOICE part D (T-3583, design `docs/voice-panel-first-use.md` s.12
/// "Reading aloud"): the summary is read aloud where the device has a voice
/// for the phrase language. A Kazakh text is NEVER read by a Russian voice:
/// no voice for the language = the fallback (large text, two cues).
library;

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'speech_out_platform.dart';

abstract class SpeechPort {
  /// A voice for [lang] exists on this device (language, not region, matches).
  Future<bool> hasVoice(String lang);

  /// Completes when the text has been read; throws when speech fails.
  Future<void> speak(String text, String lang);

  /// Unlocks speech inside a user gesture (iPhone): call on the mic press.
  void prime();
}

/// The cues: one beep after reading, two (and a vibration) on the fallback.
abstract class CuePort {
  Future<void> beep(int times);
}

class SystemCue implements CuePort {
  @override
  Future<void> beep(int times) async {
    for (var i = 0; i < times; i++) {
      await SystemSound.play(SystemSoundType.alert);
      if (times > 1) await HapticFeedback.vibrate();
      await Future<void>.delayed(const Duration(milliseconds: 250));
    }
  }
}

/// The native app has no text-to-speech package (no new dependency): null =
/// the fallback. The PWA uses the browser's speechSynthesis.
final Provider<SpeechPort?> speechPortProvider = Provider<SpeechPort?>(
  (ref) => createSpeechPort(),
);
final Provider<CuePort> cuePortProvider = Provider<CuePort>(
  (ref) => SystemCue(),
);

/// Quantities and units come in full from the server's spoken text; a CODE
/// (letters with digits, e.g. `RD-4`) is spelled letter by letter.
String spellCodes(String text) => text.replaceAllMapped(
  RegExp(r'\b[A-Za-zА-Яа-я]{1,3}-?\d+[A-Za-zА-Яа-я\d-]*\b'),
  (m) => m[0]!.split('').where((c) => c != '-').join(' '),
);
