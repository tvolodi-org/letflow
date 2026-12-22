/// The refusal reasons of the meter routes (REQ-923 part 2,
/// BP-MAINTENANCE-28), each with its own message key in en, ru and kk.
/// The nine server reasons come from the wire (`reason` of the refusal);
/// `forbidden` and `notFound` are the two answers the client maps itself
/// (403 without the atom, 404 for an unknown, malformed or other tenant's
/// id -- one body for all three, INV-5).
library;

enum MeterRefusal {
  valueBelowLast('value_below_last'),
  noteRequired('note_required'),
  valueInvalid('value_invalid'),
  readAtInvalid('read_at_invalid'),
  readAtBeforeLast('read_at_before_last'),
  readAtInFuture('read_at_in_future'),
  noteTooLong('note_too_long'),
  idempotencyKeyReuse('idempotency_key_reuse'),
  fieldInvalid('field_invalid'),
  forbidden('forbidden'),
  notFound('notFound'),
  unknown('unknown');

  const MeterRefusal(this.reason);

  final String reason;

  String get messageKey => 'maintenance.meters.refusal.$reason';

  /// An absent or unknown reason maps to [unknown].
  static MeterRefusal fromReason(String? reason) {
    for (final r in values) {
      if (r.reason == reason && r != unknown) return r;
    }
    return unknown;
  }
}
