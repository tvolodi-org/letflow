/// Picks the speech port by platform at compile time (see `voice_source_platform.dart`).
library;

export 'speech_out_native.dart'
    if (dart.library.js_interop) 'speech_out_web.dart';
