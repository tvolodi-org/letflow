/// The reading entry sheet of one meter (REQ-923 part 2, BP-MAINTENANCE-28):
/// the value, the time of the reading (now by default), an optional note and
/// the flag that marks the entry as the correction of a wrong reading.
///
/// A refusal of the server is shown in the sheet and keeps what was typed;
/// a success closes the sheet, and the list of the card reloads with the new
/// last value. A wrong reading is never edited: it is corrected by a new
/// flagged reading, which needs a note.
library;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../i18n/i18n.dart';
import 'meters_controller.dart';
import 'meters_models.dart';

/// The slack the server allows between the reading time and now
/// (`Letflow.Modules.Maintenance.Meters`'s `@future_slack 300`): a time
/// more than five minutes ahead is refused, here as it is there.
const Duration kMeterReadAtFutureSlack = Duration(seconds: 300);

/// The cap of the note (the server's `@max_note 500`).
const int kMeterNoteMaxLength = 500;

/// Picks the date and the time of the reading. Overridable in tests.
typedef ReadAtPicker =
    Future<DateTime?> Function(BuildContext context, DateTime current);

/// The value as the server reads it: the keypad of a phone writes a decimal
/// comma, the route accepts a decimal point.
String normaliseMeterValue(String text) => text.trim().replaceAll(',', '.');

/// Opens the date picker and then the time picker of the reading.
Future<DateTime?> pickMeterReadAt(
  BuildContext context,
  DateTime current,
) async {
  final date = await showDatePicker(
    context: context,
    initialDate: current,
    firstDate: DateTime(current.year - 10),
    lastDate: DateTime(current.year + 10),
  );
  if (date == null || !context.mounted) return null;
  final time = await showTimePicker(
    context: context,
    initialTime: TimeOfDay.fromDateTime(current),
  );
  if (time == null) return null;
  return DateTime(date.year, date.month, date.day, time.hour, time.minute);
}

/// The reading entry of one meter, as a bottom sheet.
class MeterReadingSheet extends StatefulWidget {
  const MeterReadingSheet({
    super.key,
    required this.meter,
    required this.controller,
    this.pickReadAt,
  });

  /// The meter the reading is entered for.
  final MeterRow meter;

  /// The controller of the card's meters; it owns the idempotency key of
  /// the entry (one key per entry, kept for a retry, renewed after a
  /// success or a changed value).
  final MetersController controller;

  /// How the reading time is picked. The default opens the date and the
  /// time picker; a test overrides it.
  final ReadAtPicker? pickReadAt;

  @override
  State<MeterReadingSheet> createState() => _MeterReadingSheetState();
}

class _MeterReadingSheetState extends State<MeterReadingSheet> {
  final TextEditingController _value = TextEditingController();
  final TextEditingController _note = TextEditingController();

  /// The time of the reading: now, until the technician changes it.
  DateTime _readAt = DateTime.now();

  /// Whether this entry corrects a wrong reading.
  bool _correction = false;

  /// Whether the entry is on its way to the server.
  bool _saving = false;

  /// The refusal (or the client-side refusal) shown in the sheet.
  String? _message;

  @override
  void dispose() {
    _value.dispose();
    _note.dispose();
    super.dispose();
  }

  /// The note as the server reads it: trimmed, and absent when empty.
  String? get _noteText {
    final text = _note.text.trim();
    return text.isEmpty ? null : text;
  }

  /// A correction needs a note; without one the entry is not sent.
  bool get _correctionNeedsNote => _correction && _noteText == null;

  bool get _canSave =>
      _value.text.trim().isNotEmpty && !_correctionNeedsNote && !_saving;

  /// The unit and the last value of the meter, as the hint of the field.
  String get _hint {
    final last = widget.meter.last;
    final unit = '${tr('maintenance.meters.unit')}: ${widget.meter.unit}';
    if (last == null) return '$unit · ${tr('maintenance.meters.never')}';
    return '$unit · ${tr('maintenance.meters.last')}: ${last.value}';
  }

  /// The name of the meter: its code and, when it has one, its name.
  String get _meterName {
    final name = widget.meter.name;
    if (name == null || name.isEmpty) return widget.meter.code;
    return '${widget.meter.code} · $name';
  }

  Future<void> _pickReadAt() async {
    final picker = widget.pickReadAt ?? pickMeterReadAt;
    final picked = await picker(context, _readAt);
    if (picked == null || !mounted) return;
    setState(() => _readAt = picked);
  }

  Future<void> _save() async {
    final value = normaliseMeterValue(_value.text);
    if (value.isEmpty) return;
    if (_correctionNeedsNote) {
      setState(() => _message = tr('maintenance.meters.correctionNeedsNote'));
      return;
    }
    // The server refuses a reading time more than five minutes ahead; the
    // sheet refuses it before the call, with the same rule.
    if (_readAt.toUtc().isAfter(
      DateTime.now().toUtc().add(kMeterReadAtFutureSlack),
    )) {
      setState(() => _message = tr('maintenance.meters.futureTime'));
      return;
    }
    setState(() {
      _saving = true;
      _message = null;
    });
    MeterSubmitOutcome outcome;
    try {
      outcome = await widget.controller.submit(
        widget.meter,
        value: value,
        note: _noteText,
        correction: _correction,
        readAt: _readAt.toUtc().toIso8601String(),
      );
    } on FormatException {
      // An unreadable answer is not a refusal of the entry: the sheet says
      // so and keeps what was typed.
      if (!mounted) return;
      setState(() {
        _saving = false;
        _message = tr('renderer.state.fetchFailure');
      });
      return;
    }
    if (!mounted) return;
    switch (outcome) {
      case MeterSubmitOk():
        Navigator.of(context).pop(true);
      case MeterSubmitRefused(:final refusal):
        setState(() {
          _saving = false;
          _message = tr(refusal.messageKey);
        });
    }
  }

  @override
  Widget build(BuildContext context) {
    final bottom = MediaQuery.of(context).viewInsets.bottom;
    return Padding(
      padding: EdgeInsets.fromLTRB(16, 16, 16, 16 + bottom),
      child: SingleChildScrollView(
        child: Column(
          key: const Key('maintenance-meter-sheet'),
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              tr('maintenance.meters.enter'),
              style: Theme.of(context).textTheme.titleMedium,
            ),
            const SizedBox(height: 4),
            Text(_meterName),
            const SizedBox(height: 16),
            TextField(
              key: const Key('maintenance-meter-value'),
              controller: _value,
              keyboardType: const TextInputType.numberWithOptions(
                decimal: true,
              ),
              inputFormatters: [
                FilteringTextInputFormatter.allow(RegExp(r'[0-9.,]')),
              ],
              onChanged: (_) => setState(() {}),
              decoration: InputDecoration(
                labelText: tr('maintenance.meters.value'),
                // The unit and the last value of the meter: a helper line,
                // so the technician reads them before typing.
                helperText: _hint,
              ),
            ),
            ListTile(
              key: const Key('maintenance-meter-read-at'),
              contentPadding: EdgeInsets.zero,
              title: Text(tr('maintenance.meters.readAt')),
              subtitle: Text(_readAtText()),
              trailing: const Icon(Icons.event),
              onTap: _pickReadAt,
            ),
            TextField(
              key: const Key('maintenance-meter-note'),
              controller: _note,
              maxLength: kMeterNoteMaxLength,
              maxLines: 2,
              onChanged: (_) => setState(() {}),
              decoration: InputDecoration(
                labelText: tr('maintenance.meters.note'),
              ),
            ),
            CheckboxListTile(
              key: const Key('maintenance-meter-correction'),
              value: _correction,
              onChanged: (v) => setState(() => _correction = v ?? false),
              controlAffinity: ListTileControlAffinity.leading,
              contentPadding: EdgeInsets.zero,
              title: Text(tr('maintenance.meters.correction')),
            ),
            if (_correctionNeedsNote)
              Text(
                key: const Key('maintenance-meter-correction-note'),
                tr('maintenance.meters.correctionNeedsNote'),
                style: TextStyle(color: Theme.of(context).colorScheme.error),
              ),
            if (_message != null)
              Text(
                key: const Key('maintenance-meter-message'),
                _message!,
                style: TextStyle(color: Theme.of(context).colorScheme.error),
              ),
            const SizedBox(height: 8),
            FilledButton(
              key: const Key('maintenance-meter-save'),
              onPressed: _canSave ? _save : null,
              child: Text(tr('maintenance.meters.save')),
            ),
          ],
        ),
      ),
    );
  }

  /// The reading time as the technician reads it, in the device's own zone.
  String _readAtText() => localizedDateFormat(
    'yyyy-MM-dd HH:mm',
    resolveFormattingLocale(),
  ).format(_readAt);
}
