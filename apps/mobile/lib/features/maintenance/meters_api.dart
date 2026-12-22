/// The meter routes of module `maintenance` as the phone uses them (REQ-923
/// part 2, BP-MAINTENANCE-28): the meters of an asset card, the readings of
/// one meter and the entry of a new reading. Throws `ApiError` on a
/// transport or HTTP failure and [FormatException] on an unreadable 2xx
/// body (the controller shows the latter as a fetch failure).
///
/// The idempotency key travels in the JSON BODY as `idempotency_key` (the
/// maintenance routes pop it out of the body, they do not read a header).
library;

import '../../api/api_client.dart';
import 'meters_models.dart';

/// The base path of the module's routes.
const String kMaintenanceBase = '/api/v1/modules/maintenance';

/// The value text the server accepts: an integer `0..999999999999` or a
/// decimal with at most three decimals. The server refuses a JSON float, so
/// a decimal is sent as a string.
final RegExp _valuePattern = RegExp(r'^\d{1,12}(\.\d{1,3})?$');

/// True when [text] is a value the server accepts.
bool isValidMeterValue(String text) => _valuePattern.hasMatch(text);

class MetersApi {
  MetersApi(this._client);

  final PostCapableHttpGateway _client;

  String _cardMeters(String cardId) =>
      '$kMaintenanceBase/cards/${Uri.encodeComponent(cardId)}/meters';

  String _meterReadings(String meterId) =>
      '$kMaintenanceBase/meters/${Uri.encodeComponent(meterId)}/readings';

  /// The meters of one asset card, with the last reading of each.
  Future<CardMeters> cardMeters(String cardId) async {
    final r = await _client.get(_cardMeters(cardId));
    return CardMeters.fromJson(r.data);
  }

  /// The readings of one meter, newest first.
  Future<MeterReadingsPage> readings(
    String meterId, {
    String? cursor,
    int limit = 50,
  }) async {
    final r = await _client.get(
      _meterReadings(meterId),
      queryParameters: {
        'limit': limit,
        if (cursor != null && cursor.isNotEmpty) 'cursor': cursor,
      },
    );
    return MeterReadingsPage.fromJson(r.data);
  }

  /// Enters one reading. The body carries only the keys the route accepts:
  /// `value`, `correction` and the idempotency key always, `read_at` and
  /// `note` only when they carry something. The value text goes as it was
  /// given, after the client check of [isValidMeterValue].
  Future<MeterReading> enterReading(
    String meterId, {
    required String value,
    required String key,
    String? readAt,
    String? note,
    bool correction = false,
  }) async {
    if (!isValidMeterValue(value)) {
      throw FormatException('value "$value" is not a meter value');
    }
    final r = await _client.post(
      _meterReadings(meterId),
      data: <String, dynamic>{
        'value': value,
        'correction': correction,
        'idempotency_key': key,
        if (readAt != null && readAt.isNotEmpty) 'read_at': readAt,
        if (note != null && note.isNotEmpty) 'note': note,
      },
    );
    return MeterReading.fromJson(r.data);
  }
}
