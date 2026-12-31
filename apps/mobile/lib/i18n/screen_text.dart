/// How a date and a quantity are written on a screen: by the language of the
/// screen, as `web/src/i18n/format.ts` does it. What is sent to the server is
/// never changed by these.
library;

import 'i18n.dart';

/// ru and kk write `31-12-2026` and the decimal comma; en `2026-12-31` and
/// the point.
bool _isRuOrKk() => const {'ru', 'kk'}.contains(resolveUiLocale());

String _two(int n) => n.toString().padLeft(2, '0');

/// [at] as it stands (convert to the wanted zone first), with `HH:mm` when
/// [withTime].
String screenDateText(DateTime at, {bool withTime = false}) {
  final year = at.year.toString().padLeft(4, '0');
  final date = _isRuOrKk()
      ? '${_two(at.day)}-${_two(at.month)}-$year'
      : '$year-${_two(at.month)}-${_two(at.day)}';
  return withTime ? '$date ${_two(at.hour)}:${_two(at.minute)}' : date;
}

final RegExp _isoDay = RegExp(r'^(\d{4})-(\d{2})-(\d{2})$');
final RegExp _dayFirst = RegExp(r'^(\d{2})-(\d{2})-(\d{4})$');

/// The mask of a typed date.
String screenDateMask() => _isRuOrKk() ? 'DD-MM-YYYY' : 'YYYY-MM-DD';

/// A stored `YYYY-MM-DD` as the field shows it; other text comes back as is.
String screenDateInput(String iso) {
  final m = _isRuOrKk() ? _isoDay.firstMatch(iso) : null;
  return m == null ? iso : '${m[3]}-${m[2]}-${m[1]}';
}

/// A typed date as it is stored; text that is not a whole date comes back as
/// is, so that the draft's own check refuses it.
String storedDate(String typed) {
  final m = _isRuOrKk() ? _dayFirst.firstMatch(typed) : null;
  return m == null ? typed : '${m[3]}-${m[2]}-${m[1]}';
}

/// A server quantity (`5.000`, `2.500`) without its trailing zeros and with
/// the decimal sign of the language. Text work only: no precision is lost.
String screenQuantityText(String raw) {
  var text = raw;
  if (text.contains('.')) {
    text = text.replaceFirst(RegExp(r'0+$'), '');
    if (text.endsWith('.')) text = text.substring(0, text.length - 1);
  }
  return _isRuOrKk() ? text.replaceFirst('.', ',') : text;
}
