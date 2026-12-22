// REQ-923 part 2 (BP-MAINTENANCE-28): the meter readings data layer of the
// phone -- the paths and the body of the meter routes, the refusal map and
// the idempotency key of one open entry.
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:letflow/api/api_error.dart';
import 'package:letflow/features/maintenance/meters_api.dart';
import 'package:letflow/features/maintenance/meters_controller.dart';
import 'package:letflow/features/maintenance/meters_models.dart';
import 'package:letflow/features/maintenance/meters_refusal.dart';
import 'package:letflow/renderers/renderer_state.dart';

import '../../support/fake_write_gateway.dart';

const _cardPath = '/api/v1/modules/maintenance/cards/card-1/meters';
const _readingsPath = '/api/v1/modules/maintenance/meters/meter-1/readings';

late FakeWriteGateway gw;

Map<String, dynamic> _meter() => {
  'id': 'meter-1',
  'asset_card_id': 'card-1',
  'code': 'hours',
  'name': 'Motor hours',
  'unit': 'h',
  'active': true,
  'created_at': '2026-01-01T00:00:00Z',
  'last': {
    'value': '100',
    'read_at': '2026-01-01T00:00:00Z',
    'read_by': 'user-1',
    'read_by_name': 'A. Technician',
    'correction': false,
  },
};

Map<String, dynamic> _reading() => {
  'id': 'reading-1',
  'meter_id': 'meter-1',
  'value': '120',
  'read_at': '2026-01-02T00:00:00Z',
  'read_by': 'user-1',
  'read_by_name': 'A. Technician',
  'note': null,
  'correction': false,
  'previous_value': '100',
  'created_at': '2026-01-02T00:00:00Z',
};

Map<String, dynamic> _body(RecordedCall call) =>
    (call.data as Map).cast<String, dynamic>();

void main() {
  setUp(() => gw = FakeWriteGateway());

  test('the card\'s meters are read from the documented path', () async {
    gw.on('GET', _cardPath, [
      {
        'card': {'id': 'card-1', 'inventory_number': 'INV-1', 'name': 'Pump 1'},
        'meters': [_meter()],
      },
    ]);

    final card = await MetersApi(gw).cardMeters('card-1');

    expect(gw.callsTo('GET', _cardPath).length, 1);
    expect(card.cardId, 'card-1');
    expect(card.inventoryNumber, 'INV-1');
    expect(card.cardName, 'Pump 1');
    expect(card.meters.single.code, 'hours');
    expect(card.meters.single.unit, 'h');
    expect(card.meters.single.active, isTrue);
    expect(card.meters.single.last!.value, '100');
    expect(card.meters.single.last!.readByName, 'A. Technician');
    expect(card.meters.single.last!.correction, isFalse);
  });

  test('a card without a reading yet carries no last reading', () async {
    final meter = {..._meter()}..remove('last');
    meter['last'] = null;
    gw.on('GET', _cardPath, [
      {
        'card': {'id': 'card-1', 'inventory_number': 'INV-1', 'name': 'Pump 1'},
        'meters': [meter],
      },
    ]);

    final card = await MetersApi(gw).cardMeters('card-1');

    expect(card.meters.single.last, isNull);
  });

  test(
    'the readings of a meter are read newest first with the cursor',
    () async {
      gw.on('GET', _readingsPath, [
        {
          'rows': [_reading()],
          'next_cursor': 'cursor-2',
        },
      ]);

      final page = await MetersApi(gw).readings('meter-1');

      expect(gw.callsTo('GET', _readingsPath).single.query!['limit'], 50);
      expect(page.rows.single.value, '120');
      expect(page.rows.single.previousValue, '100');
      expect(page.nextCursor, 'cursor-2');
    },
  );

  test('a reading is posted to the documented path with the body keys the '
      'route accepts', () async {
    gw.on('POST', _readingsPath, [_reading()]);

    final reading = await MetersApi(
      gw,
    ).enterReading('meter-1', value: '120', key: 'key-1');

    final call = gw.callsTo('POST', _readingsPath).single;
    expect(call.path, '/api/v1/modules/maintenance/meters/meter-1/readings');
    expect(_body(call).keys.toSet(), {
      'value',
      'correction',
      'idempotency_key',
    });
    expect(_body(call)['idempotency_key'], 'key-1');
    expect(reading.id, 'reading-1');
    expect(reading.correction, isFalse);
  });

  test('read_at and note are sent only when they carry something', () async {
    gw.on('POST', _readingsPath, [_reading()]);
    final api = MetersApi(gw);

    await api.enterReading(
      'meter-1',
      value: '120',
      key: 'key-1',
      readAt: '2026-01-02T03:04:05Z',
      note: 'after the oil change',
    );
    await api.enterReading('meter-1', value: '121', key: 'key-2');

    final calls = gw.callsTo('POST', _readingsPath);
    expect(_body(calls.first).keys.toSet(), {
      'value',
      'correction',
      'idempotency_key',
      'read_at',
      'note',
    });
    expect(_body(calls.first)['read_at'], '2026-01-02T03:04:05Z');
    expect(_body(calls.last).keys.toSet(), {
      'value',
      'correction',
      'idempotency_key',
    });
  });

  test(
    'a decimal value is sent as a string, the way the server reads it',
    () async {
      gw.on('POST', _readingsPath, [_reading()]);

      await MetersApi(gw).enterReading('meter-1', value: '12.5', key: 'key-1');

      final body = _body(gw.callsTo('POST', _readingsPath).single);
      expect(body['value'], '12.5');
      expect(body['value'], isA<String>());
      expect(isValidMeterValue('12.5'), isTrue);
      expect(isValidMeterValue('12.5555'), isFalse);
      expect(isValidMeterValue('-1'), isFalse);
      expect(isValidMeterValue(''), isFalse);
    },
  );

  test('a refusal reason maps to its refusal and its message key', () async {
    gw.on('POST', _readingsPath, [
      const ValidationError(fieldErrors: [], reason: 'value_below_last'),
    ]);
    final controller = MetersController(MetersApi(gw));

    final outcome = await controller.submit(
      MeterRow.fromJson(_meter()),
      value: '10',
    );

    final refused = outcome as MeterSubmitRefused;
    expect(refused.refusal, MeterRefusal.valueBelowLast);
    expect(
      refused.refusal.messageKey,
      'maintenance.meters.refusal.value_below_last',
    );
  });

  test('an unknown reason maps to the unknown refusal', () {
    expect(MeterRefusal.fromReason('no_such_reason'), MeterRefusal.unknown);
    expect(MeterRefusal.fromReason(null), MeterRefusal.unknown);
    expect(
      MeterRefusal.unknown.messageKey,
      'maintenance.meters.refusal.unknown',
    );
  });

  test('a 403 maps to forbidden', () async {
    gw.on('POST', _readingsPath, [const ForbiddenError()]);
    final controller = MetersController(MetersApi(gw));

    final outcome = await controller.submit(
      MeterRow.fromJson(_meter()),
      value: '120',
    );

    final refused = outcome as MeterSubmitRefused;
    expect(refused.refusal, MeterRefusal.forbidden);
    expect(refused.refusal.messageKey, 'maintenance.meters.refusal.forbidden');
  });

  test('a 404 on an entry maps to not found', () async {
    // The route answers one body for an unknown, a malformed and another
    // tenant's id; on a module path the client reads it as the module's own
    // "not available" answer.
    gw.on('POST', _readingsPath, [
      const ModuleNotAvailableError(moduleId: 'maintenance'),
    ]);
    final controller = MetersController(MetersApi(gw));

    final outcome = await controller.submit(
      MeterRow.fromJson(_meter()),
      value: '120',
    );

    final refused = outcome as MeterSubmitRefused;
    expect(refused.refusal, MeterRefusal.notFound);
    expect(refused.refusal.messageKey, 'maintenance.meters.refusal.notFound');
  });

  test('a card that is not found is a fetch failure', () async {
    gw.on('GET', _cardPath, [const NotFoundError()]);
    final controller = MetersController(MetersApi(gw));

    await controller.load('card-1');

    expect(controller.state, isA<RendererFetchFailure>());
  });

  test(
    'the same key is reused on a retry and renewed after a success',
    () async {
      gw.on('POST', _readingsPath, [
        const ValidationError(fieldErrors: [], reason: 'value_below_last'),
        _reading(),
        _reading(),
      ]);
      final controller = MetersController(MetersApi(gw));
      final meter = MeterRow.fromJson(_meter());

      await controller.submit(meter, value: '10');
      await controller.submit(meter, value: '10');
      await controller.submit(meter, value: '10');

      final keys = gw
          .callsTo('POST', _readingsPath)
          .map((c) => _body(c)['idempotency_key'])
          .toList();
      expect(keys.length, 3);
      // The refused entry keeps its key: the retry is the same entry.
      expect(keys[1], keys[0]);
      // The success ends the entry: the next one starts with a new key.
      expect(keys[2], isNot(keys[1]));
    },
  );

  test('a changed value makes a new key', () async {
    gw.on('POST', _readingsPath, [
      const ValidationError(fieldErrors: [], reason: 'value_below_last'),
      _reading(),
    ]);
    final controller = MetersController(MetersApi(gw));
    final meter = MeterRow.fromJson(_meter());

    await controller.submit(meter, value: '10');
    await controller.submit(meter, value: '11');

    final keys = gw
        .callsTo('POST', _readingsPath)
        .map((c) => _body(c)['idempotency_key'])
        .toList();
    expect(keys[1], isNot(keys[0]));
  });

  test('a value the server refuses is refused before the request', () async {
    final controller = MetersController(MetersApi(gw));

    final outcome = await controller.submit(
      MeterRow.fromJson(_meter()),
      value: '12.5555',
    );

    final refused = outcome as MeterSubmitRefused;
    expect(refused.refusal, MeterRefusal.valueInvalid);
    expect(gw.callsTo('POST', _readingsPath), isEmpty);
  });

  test('a body of the wrong shape is a fetch failure, never a crash', () async {
    gw.on('GET', _cardPath, [
      {
        'card': {'id': 'card-1', 'inventory_number': 'INV-1', 'name': 'Pump 1'},
      },
    ]);
    final controller = MetersController(MetersApi(gw));

    await controller.load('card-1');

    expect(controller.state, isA<RendererFetchFailure>());
  });

  test('every refusal has a message key in en, ru and kk', () {
    for (final lg in ['en', 'ru', 'kk']) {
      final arb =
          jsonDecode(File('lib/i18n/l10n/app_$lg.arb').readAsStringSync())
              as Map<String, dynamic>;
      for (final refusal in MeterRefusal.values) {
        final key = refusal.messageKey;
        expect(arb[key], isA<String>(), reason: '$lg $key');
        expect((arb[key] as String).isNotEmpty, isTrue, reason: '$lg $key');
      }
    }
  });
}
