/// The language hint of a spoken phrase (REQ-747): Russian or Kazakh, always
/// one of the two, so the microphone is usable at once. The choice the user
/// made on this device wins (the panel reads it); this is the default.
library;

import '../../../i18n/i18n.dart';

bool isVoiceLang(String? lang) => lang == 'ru' || lang == 'kk';

/// The app language ([ui]) when it is ru or kk, else the first ru or kk of
/// the device languages, else ru.
String defaultVoiceLang([String? ui, List<String>? deviceTags]) {
  final app = ui ?? resolveUiLocale();
  if (isVoiceLang(app)) return app;
  for (final tag in deviceTags ?? deviceLocaleTags()) {
    final base = tag.split('-').first.toLowerCase();
    if (isVoiceLang(base)) return base;
  }
  return 'ru';
}
