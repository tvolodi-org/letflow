/// Wire models of the meter routes of module `maintenance` (REQ-923 part 2,
/// BP-MAINTENANCE-28): the meters of an asset card, the last reading of
/// each and the readings of one meter. Parsers are defensive: a body of the
/// wrong shape throws [FormatException], which the controller shows as a
/// fetch failure, never a crash (INV-8). A value stays a decimal string end
/// to end, exactly as the server stores it (a JSON float is refused there).
library;

import 'package:flutter/foundation.dart';

/// The value of a key that the wire shape declares. A key the body does not
/// carry is a [FormatException]: the parsers never invent a value.
Object? _required(Map<dynamic, dynamic> m, String key) {
  if (!m.containsKey(key)) throw FormatException('missing "$key"');
  return m[key];
}

String _str(Map<dynamic, dynamic> m, String key) {
  final v = _required(m, key);
  if (v is String) return v;
  throw FormatException('non-string "$key"');
}

/// A key the server may answer with `null` (no name, no note, no reader).
String? _nullableStr(Map<dynamic, dynamic> m, String key) {
  final v = _required(m, key);
  if (v == null) return null;
  if (v is String) return v;
  throw FormatException('non-string "$key"');
}

bool _bool(Map<dynamic, dynamic> m, String key) {
  final v = _required(m, key);
  if (v is bool) return v;
  throw FormatException('non-boolean "$key"');
}

Map<dynamic, dynamic> _map(Object? v) {
  if (v is Map) return v;
  throw FormatException('not an object');
}

/// The last reading of a meter, as the card's meters answer carries it.
@immutable
class MeterLast {
  const MeterLast({
    required this.value,
    required this.readAt,
    required this.readBy,
    required this.readByName,
    required this.correction,
  });

  factory MeterLast.fromJson(Object? json) {
    final m = _map(json);
    return MeterLast(
      value: _str(m, 'value'),
      readAt: _str(m, 'read_at'),
      readBy: _str(m, 'read_by'),
      readByName: _nullableStr(m, 'read_by_name'),
      correction: _bool(m, 'correction'),
    );
  }

  final String value;
  final String readAt;
  final String readBy;
  final String? readByName;
  final bool correction;
}

/// One meter of an asset card.
@immutable
class MeterRow {
  const MeterRow({
    required this.id,
    required this.assetCardId,
    required this.code,
    required this.name,
    required this.unit,
    required this.active,
    required this.createdAt,
    required this.last,
  });

  factory MeterRow.fromJson(Object? json) {
    final m = _map(json);
    final last = _required(m, 'last');
    return MeterRow(
      id: _str(m, 'id'),
      assetCardId: _str(m, 'asset_card_id'),
      code: _str(m, 'code'),
      name: _nullableStr(m, 'name'),
      unit: _str(m, 'unit'),
      active: _bool(m, 'active'),
      createdAt: _str(m, 'created_at'),
      last: last == null ? null : MeterLast.fromJson(last),
    );
  }

  final String id;
  final String assetCardId;
  final String code;
  final String? name;
  final String unit;
  final bool active;
  final String createdAt;

  /// The last reading of this meter, or null when it has none yet.
  final MeterLast? last;
}

/// One reading of a meter.
@immutable
class MeterReading {
  const MeterReading({
    required this.id,
    required this.meterId,
    required this.value,
    required this.readAt,
    required this.readBy,
    required this.readByName,
    required this.note,
    required this.correction,
    required this.previousValue,
    required this.createdAt,
  });

  factory MeterReading.fromJson(Object? json) {
    final m = _map(json);
    return MeterReading(
      id: _str(m, 'id'),
      meterId: _str(m, 'meter_id'),
      value: _str(m, 'value'),
      readAt: _str(m, 'read_at'),
      readBy: _str(m, 'read_by'),
      readByName: _nullableStr(m, 'read_by_name'),
      note: _nullableStr(m, 'note'),
      correction: _bool(m, 'correction'),
      previousValue: _nullableStr(m, 'previous_value'),
      createdAt: _str(m, 'created_at'),
    );
  }

  final String id;
  final String meterId;
  final String value;
  final String readAt;
  final String readBy;
  final String? readByName;
  final String? note;
  final bool correction;

  /// The value before this reading, or null for the first one.
  final String? previousValue;
  final String createdAt;
}

/// The meters of one asset card, with the card's own facts.
@immutable
class CardMeters {
  const CardMeters({
    required this.cardId,
    required this.inventoryNumber,
    required this.cardName,
    required this.meters,
  });

  factory CardMeters.fromJson(Object? json) {
    final m = _map(json);
    final card = _map(_required(m, 'card'));
    final meters = _required(m, 'meters');
    if (meters is! List) throw FormatException('non-list "meters"');
    return CardMeters(
      cardId: _str(card, 'id'),
      inventoryNumber: _str(card, 'inventory_number'),
      cardName: _str(card, 'name'),
      meters: meters.map(MeterRow.fromJson).toList(),
    );
  }

  final String cardId;
  final String inventoryNumber;
  final String cardName;
  final List<MeterRow> meters;
}

/// One page of the readings of a meter, newest first.
@immutable
class MeterReadingsPage {
  const MeterReadingsPage({required this.rows, required this.nextCursor});

  factory MeterReadingsPage.fromJson(Object? json) {
    final m = _map(json);
    final rows = _required(m, 'rows');
    if (rows is! List) throw FormatException('non-list "rows"');
    final next = _required(m, 'next_cursor');
    if (next != null && next is! String) {
      throw FormatException('non-string "next_cursor"');
    }
    return MeterReadingsPage(
      rows: rows.map(MeterReading.fromJson).toList(),
      nextCursor: next as String?,
    );
  }

  final List<MeterReading> rows;

  /// The cursor of the next page, or null when this is the last one.
  final String? nextCursor;
}
