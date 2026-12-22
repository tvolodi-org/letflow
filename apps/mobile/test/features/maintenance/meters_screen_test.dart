// REQ-923 part 2 (BP-MAINTENANCE-28): the phone meters screen of one
// equipment item and the reading entry sheet.
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/intl.dart';
import 'package:letflow/api/api_client.dart';
import 'package:letflow/api/api_error.dart';
import 'package:letflow/bootstrap/navigation_bootstrap.dart'
    show formattingLocaleProvider;
import 'package:letflow/features/maintenance/maintenance_routes.dart';
import 'package:letflow/features/maintenance/meter_reading_sheet.dart';
import 'package:letflow/features/maintenance/meters_screen.dart';
import 'package:letflow/features/maintenance/work_orders_screen.dart';
import 'package:letflow/i18n/i18n.dart';

import '../../support/fake_post_capable_http_gateway.dart';
import '../../support/fake_write_gateway.dart';
import '../../support/load_test_catalogue.dart';

const _cardPath = '/api/v1/modules/maintenance/cards/card-1/meters';
const _readingsPath = '/api/v1/modules/maintenance/meters/meter-1/readings';
const _readingsPath2 = '/api/v1/modules/maintenance/meters/meter-2/readings';

late FakeWriteGateway gw;

Map<String, dynamic> _card() => {
  'id': 'card-1',
  'inventory_number': 'INV-1',
  'name': 'Pump 1',
};

Map<String, dynamic> _meter({
  String value = '100',
  bool correction = false,
  String? name = 'Motor hours',
}) => {
  'id': 'meter-1',
  'asset_card_id': 'card-1',
  'code': 'hours',
  'name': name,
  'unit': 'h',
  'active': true,
  'created_at': '2026-01-01T00:00:00Z',
  'last': {
    'value': value,
    'read_at': '2026-01-01T00:00:00Z',
    'read_by': 'user-1',
    'read_by_name': 'A. Technician',
    'correction': correction,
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

/// The reading time as the screen writes it: the instant in the device's
/// own zone.
String _readAtText(String iso) =>
    DateFormat('yyyy-MM-dd HH:mm').format(DateTime.parse(iso).toLocal());

/// The counter of the note, in the words of the catalogue: the bytes the
/// note takes of the cap the server sets.
String _noteCounter(String used) => tr(
  'maintenance.meters.noteCounter',
).replaceAll('{used}', used).replaceAll('{max}', '500');

Future<void> _pump(
  WidgetTester tester, {
  ReadAtPicker? pickReadAt,
  PostCapableHttpGateway? gateway,
  String? formattingLocale,
  String cardId = 'card-1',
}) async {
  tester.view.physicalSize = const Size(900, 1800);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        maintenanceGatewayProvider.overrideWithValue(gateway ?? gw),
        if (formattingLocale != null)
          formattingLocaleProvider.overrideWithValue(formattingLocale),
      ],
      child: MaterialApp(
        home: MetersScreen(cardId: cardId, pickReadAt: pickReadAt),
      ),
    ),
  );
  await tester.pumpAndSettle();
}

/// Opens the reading sheet of a meter.
Future<void> _openSheet(WidgetTester tester, [String meterId = 'meter-1']) async {
  await tester.tap(
    find.byKey(Key('maintenance-meter-enter-$meterId')),
  );
  await tester.pumpAndSettle();
}

/// Picks the reading time through the sheet's picker.
Future<void> _pickReadAt(WidgetTester tester) async {
  await tester.tap(find.byKey(const Key('maintenance-meter-read-at')));
  await tester.pumpAndSettle();
}

/// Closes the reading sheet (a refusal keeps it open).
Future<void> _closeSheet(WidgetTester tester) async {
  Navigator.of(
    tester.element(find.byKey(const Key('maintenance-meter-sheet'))),
  ).pop();
  await tester.pumpAndSettle();
}

/// Types the value and saves.
Future<void> _save(WidgetTester tester, String value) async {
  await tester.enterText(
    find.byKey(const Key('maintenance-meter-value')),
    value,
  );
  await tester.pump();
  await tester.tap(find.byKey(const Key('maintenance-meter-save')));
  await tester.pumpAndSettle();
}

void main() {
  setUpAll(loadTestMessageCatalogue);
  setUp(() => gw = FakeWriteGateway());

  testWidgets('MS1: the list shows the last value, the date and the reader', (
    tester,
  ) async {
    gw.on('GET', _cardPath, [
      {
        'card': _card(),
        'meters': [_meter()],
      },
    ]);

    await _pump(tester);

    // The equipment of the card: its name and its inventory number.
    expect(find.text('Pump 1'), findsOneWidget);
    expect(find.text('INV-1'), findsOneWidget);
    // The meter and its last reading: the value with the unit, the date of
    // the reading and who took it.
    expect(find.text('hours · Motor hours'), findsOneWidget);
    expect(find.text('100 h'), findsOneWidget);
    expect(
      find.text(
        '${tr('maintenance.meters.last')}: ${_readAtText('2026-01-01T00:00:00Z')}',
      ),
      findsOneWidget,
    );
    expect(
      find.text('${tr('maintenance.meters.by')}: A. Technician'),
      findsOneWidget,
    );
    // A reading that is not a correction carries no flag.
    expect(find.text(tr('maintenance.meters.correctionFlag')), findsNothing);
  });

  testWidgets('MS2: a correction of the last reading carries the flag', (
    tester,
  ) async {
    gw.on('GET', _cardPath, [
      {
        'card': _card(),
        'meters': [_meter(correction: true)],
      },
    ]);

    await _pump(tester);

    expect(find.text(tr('maintenance.meters.correctionFlag')), findsOneWidget);
  });

  testWidgets('MS3: a card without a meter says so', (tester) async {
    gw.on('GET', _cardPath, [
      {'card': _card(), 'meters': <Object>[]},
    ]);

    await _pump(tester);

    expect(find.byKey(const Key('maintenance-meters-empty')), findsOneWidget);
    expect(find.text(tr('maintenance.meters.empty')), findsOneWidget);
  });

  testWidgets('MS4: the sheet sends exactly the body keys the route takes', (
    tester,
  ) async {
    gw.on('GET', _cardPath, [
      {
        'card': _card(),
        'meters': [_meter()],
      },
    ]);
    gw.on('POST', _readingsPath, [_reading()]);

    await _pump(tester);
    await _openSheet(tester);
    await _save(tester, '12,5');

    final body = _body(gw.callsTo('POST', _readingsPath).single);
    expect(body.keys.toSet(), {
      'value',
      'correction',
      'idempotency_key',
      'read_at',
    });
    // A decimal comma is normalised to the decimal point the route reads.
    expect(body['value'], '12.5');
    expect(body['correction'], isFalse);
    expect(body['idempotency_key'], isA<String>());
  });

  testWidgets('MS5: a note is sent when it carries something', (tester) async {
    gw.on('GET', _cardPath, [
      {
        'card': _card(),
        'meters': [_meter()],
      },
    ]);
    gw.on('POST', _readingsPath, [_reading()]);

    await _pump(tester);
    await _openSheet(tester);
    await tester.enterText(
      find.byKey(const Key('maintenance-meter-note')),
      'after the oil change',
    );
    await tester.pump();
    await _save(tester, '120');

    final body = _body(gw.callsTo('POST', _readingsPath).single);
    expect(body.keys.toSet(), {
      'value',
      'correction',
      'idempotency_key',
      'read_at',
      'note',
    });
    expect(body['note'], 'after the oil change');
  });

  testWidgets('MS6: a lower value is refused and what was typed is kept', (
    tester,
  ) async {
    gw.on('GET', _cardPath, [
      {
        'card': _card(),
        'meters': [_meter()],
      },
    ]);
    gw.on('POST', _readingsPath, [
      const ValidationError(fieldErrors: [], reason: 'value_below_last'),
    ]);

    await _pump(tester);
    await _openSheet(tester);
    await _save(tester, '50');

    // The refusal of the server, in the words of the catalogue.
    expect(
      find.text(tr('maintenance.meters.refusal.value_below_last')),
      findsOneWidget,
    );
    // The sheet stays open and keeps what the technician typed.
    expect(find.byKey(const Key('maintenance-meter-sheet')), findsOneWidget);
    final field = tester.widget<TextField>(
      find.byKey(const Key('maintenance-meter-value')),
    );
    expect(field.controller!.text, '50');
  });

  testWidgets('MS7: a correction without a note is blocked', (tester) async {
    gw.on('GET', _cardPath, [
      {
        'card': _card(),
        'meters': [_meter()],
      },
    ]);

    await _pump(tester);
    await _openSheet(tester);
    await tester.tap(find.byKey(const Key('maintenance-meter-correction')));
    await tester.pump();
    await tester.enterText(
      find.byKey(const Key('maintenance-meter-value')),
      '120',
    );
    await tester.pump();

    // The sheet says why the entry is not sent.
    expect(
      find.byKey(const Key('maintenance-meter-correction-note')),
      findsOneWidget,
    );
    expect(
      tester
          .widget<FilledButton>(find.byKey(const Key('maintenance-meter-save')))
          .onPressed,
      isNull,
    );
    await tester.tap(find.byKey(const Key('maintenance-meter-save')));
    await tester.pumpAndSettle();
    expect(gw.callsTo('POST', _readingsPath), isEmpty);
  });

  testWidgets('MS8: a saved reading closes the sheet and reloads the list', (
    tester,
  ) async {
    gw.on('GET', _cardPath, [
      {
        'card': _card(),
        'meters': [_meter()],
      },
      {
        'card': _card(),
        'meters': [_meter(value: '120')],
      },
    ]);
    gw.on('POST', _readingsPath, [_reading()]);

    await _pump(tester);
    await _openSheet(tester);
    await _save(tester, '120');

    // The sheet is closed and the list carries the new last value.
    expect(find.byKey(const Key('maintenance-meter-sheet')), findsNothing);
    expect(find.text('120 h'), findsOneWidget);
    expect(find.text('100 h'), findsNothing);
    expect(gw.callsTo('GET', _cardPath).length, 2);
  });

  testWidgets('MS9: a 403 shows the forbidden text', (tester) async {
    gw.on('GET', _cardPath, [
      {
        'card': _card(),
        'meters': [_meter()],
      },
    ]);
    gw.on('POST', _readingsPath, [const ForbiddenError()]);

    await _pump(tester);
    await _openSheet(tester);
    await _save(tester, '120');

    expect(
      find.text(tr('maintenance.meters.refusal.forbidden')),
      findsOneWidget,
    );
    // The sheet stays open with what was typed.
    expect(find.byKey(const Key('maintenance-meter-sheet')), findsOneWidget);
  });

  testWidgets('MS10: the key of an entry is stable for a retry', (
    tester,
  ) async {
    gw.on('GET', _cardPath, [
      {
        'card': _card(),
        'meters': [_meter()],
      },
    ]);
    gw.on('POST', _readingsPath, [
      const ValidationError(fieldErrors: [], reason: 'value_below_last'),
      const ValidationError(fieldErrors: [], reason: 'value_below_last'),
    ]);

    await _pump(tester);
    await _openSheet(tester);
    await _save(tester, '50');
    await _save(tester, '50');

    final calls = gw.callsTo('POST', _readingsPath);
    expect(calls.length, 2);
    // The retry of the same entry carries the key of the first attempt.
    expect(
      _body(calls.last)['idempotency_key'],
      _body(calls.first)['idempotency_key'],
    );
  });

  testWidgets('MS11: a reading time in the future is refused before the call', (
    tester,
  ) async {
    gw.on('GET', _cardPath, [
      {
        'card': _card(),
        'meters': [_meter()],
      },
    ]);

    await _pump(
      tester,
      pickReadAt: (context, current) async =>
          current.add(const Duration(hours: 1)),
    );
    await _openSheet(tester);
    await tester.tap(find.byKey(const Key('maintenance-meter-read-at')));
    await tester.pumpAndSettle();
    await tester.enterText(
      find.byKey(const Key('maintenance-meter-value')),
      '120',
    );
    await tester.pump();
    await tester.tap(find.byKey(const Key('maintenance-meter-save')));
    await tester.pumpAndSettle();

    expect(find.text(tr('maintenance.meters.futureTime')), findsOneWidget);
    expect(gw.callsTo('POST', _readingsPath), isEmpty);
  });

  testWidgets('MS12: the refresh action reads the card again', (tester) async {
    gw.on('GET', _cardPath, [
      {
        'card': _card(),
        'meters': [_meter()],
      },
    ]);

    await _pump(tester);
    await tester.tap(find.byKey(const Key('maintenance-meters-refresh')));
    await tester.pumpAndSettle();

    expect(gw.callsTo('GET', _cardPath).length, 2);
  });

  test('MS13: the route of the meters of a card is registered', () {
    expect(kMaintenanceCardMetersPath, '/maintenance/cards/:cardId/meters');
    expect(kMaintenanceMeterRoutePrefix, '/maintenance/cards');
    expect(kMaintenanceMetersPath, '/maintenance/meters');
  });

  testWidgets('MS14: the note is capped in bytes, the measure of the server', (
    tester,
  ) async {
    gw.on('GET', _cardPath, [
      {
        'card': _card(),
        'meters': [_meter()],
      },
    ]);

    await _pump(tester);
    await _openSheet(tester);
    await tester.enterText(
      find.byKey(const Key('maintenance-meter-value')),
      '120',
    );
    // 200 Cyrillic letters are 400 bytes: under the cap of the server.
    await tester.enterText(
      find.byKey(const Key('maintenance-meter-note')),
      List.filled(200, 'я').join(),
    );
    await tester.pump();

    expect(find.text(_noteCounter('400')), findsOneWidget);
    expect(
      tester
          .widget<FilledButton>(find.byKey(const Key('maintenance-meter-save')))
          .onPressed,
      isNotNull,
    );

    // 300 letters are 600 bytes: the server would refuse such a note, so
    // the sheet refuses it too and says why.
    await tester.enterText(
      find.byKey(const Key('maintenance-meter-note')),
      List.filled(300, 'я').join(),
    );
    await tester.pump();

    expect(find.text(_noteCounter('600')), findsOneWidget);
    expect(
      tester
          .widget<FilledButton>(find.byKey(const Key('maintenance-meter-save')))
          .onPressed,
      isNull,
    );
    expect(
      find.text(
        tr('maintenance.meters.noteTooLong').replaceAll('{max}', '500'),
      ),
      findsOneWidget,
    );
    // Nothing was sent to the server.
    await tester.tap(find.byKey(const Key('maintenance-meter-save')));
    await tester.pumpAndSettle();
    expect(gw.callsTo('POST', _readingsPath), isEmpty);
  });

  testWidgets('MS15: the entry is on its way: the button is disabled', (
    tester,
  ) async {
    final slow = FakePostCapableHttpGateway()
      ..getResponses[_cardPath] = ScriptedResponse(
        data: {
          'card': _card(),
          'meters': [_meter()],
        },
      )
      // The answer of the server never comes.
      ..postResponseQueue.add(ScriptedResponse.hang());

    await _pump(tester, gateway: slow);
    await _openSheet(tester);
    await tester.enterText(
      find.byKey(const Key('maintenance-meter-value')),
      '120',
    );
    await tester.pump();
    await tester.tap(find.byKey(const Key('maintenance-meter-save')));
    await tester.pump();

    // The call is on its way: the button cannot be pressed again and the
    // sheet shows that the entry is being sent.
    expect(
      tester
          .widget<FilledButton>(find.byKey(const Key('maintenance-meter-save')))
          .onPressed,
      isNull,
    );
    expect(find.byKey(const Key('maintenance-meter-saving')), findsOneWidget);
  });

  testWidgets('MS16: a meter without a reading says what it is measured in', (
    tester,
  ) async {
    gw.on('GET', _cardPath, [
      {
        'card': _card(),
        'meters': [
          {
            'id': 'meter-2',
            'asset_card_id': 'card-1',
            'code': 'litres',
            'name': null,
            'unit': 'l',
            'active': true,
            'created_at': '2026-01-01T00:00:00Z',
            'last': null,
          },
        ],
      },
    ]);

    await _pump(tester);

    expect(find.text('${tr('maintenance.meters.never')} · l'), findsOneWidget);
  });

  testWidgets(
    'MS17: a long name of the equipment does not push the toolbar out',
    (tester) async {
      final long = List.filled(
        4,
        'Very long name of an equipment item',
      ).join(' ');
      gw.on('GET', _cardPath, [
        {
          'card': {..._card(), 'name': long},
          'meters': [_meter()],
        },
      ]);

      await _pump(tester);

      final name = tester.widget<Text>(find.text(long));
      expect(name.maxLines, 1);
      expect(name.overflow, TextOverflow.ellipsis);
    },
  );

  testWidgets(
    'MS18: the list renders in a formatting locale that is not en-US',
    (tester) async {
      gw.on('GET', _cardPath, [
        {
          'card': _card(),
          'meters': [_meter()],
        },
      ]);

      // The tenant's formatting locale is 'en' (the platform's default
      // `default_locale`) and every ru/kk device falls back to it. `intl`
      // knows the date symbols of 'en_US' alone until they are loaded, so
      // a reading time formatted in 'en' threw and the list was never
      // built. The symbols are loaded by the formatter itself now.
      await _pump(tester, formattingLocale: 'en');

      expect(tester.takeException(), isNull);
      expect(find.byKey(const Key('maintenance-meters-list')), findsOneWidget);
      expect(
        find.text(
          '${tr('maintenance.meters.last')}: '
          '${_readAtText('2026-01-01T00:00:00Z')}',
        ),
        findsOneWidget,
      );
    },
  );

  testWidgets('MS19: a second meter gets its own key', (tester) async {
    gw.on('GET', _cardPath, [
      {
        'card': _card(),
        'meters': [
          _meter(),
          {
            ..._meter(),
            'id': 'meter-2',
            'code': 'litres',
            'name': null,
            'unit': 'l',
          },
        ],
      },
    ]);
    // The server refuses both entries: a refusal keeps the key of the
    // entry, so the second entry is the one that has to decide.
    gw.on('POST', _readingsPath, [
      const ValidationError(fieldErrors: [], reason: 'value_below_last'),
    ]);
    gw.on('POST', _readingsPath2, [
      const ValidationError(fieldErrors: [], reason: 'value_below_last'),
    ]);

    // The same reading time in both entries: the two bodies differ in
    // nothing but the meter.
    await _pump(
      tester,
      pickReadAt: (context, current) async => DateTime(2026, 3, 4, 10),
    );

    // The first entry: meter-1.
    await _openSheet(tester);
    await _pickReadAt(tester);
    await _save(tester, '50');
    await _closeSheet(tester);

    // The second entry: meter-2, the same value and the same time.
    await _openSheet(tester, 'meter-2');
    await _pickReadAt(tester);
    await _save(tester, '50');

    final first = _body(gw.callsTo('POST', _readingsPath).single);
    final second = _body(gw.callsTo('POST', _readingsPath2).single);
    // The server scopes a key to the tenant, not to the meter: a second
    // meter with the same body would be refused as a reused key, so the
    // client has to make a new one.
    expect(second['idempotency_key'], isNot(first['idempotency_key']));
  });

  testWidgets('MS20: another equipment item replaces the list', (
    tester,
  ) async {
    gw.on('GET', _cardPath, [
      {
        'card': _card(),
        'meters': [_meter()],
      },
    ]);
    gw.on('GET', '/api/v1/modules/maintenance/cards/card-2/meters', [
      {
        'card': {'id': 'card-2', 'inventory_number': 'INV-2', 'name': 'Pump 2'},
        'meters': <Object>[],
      },
    ]);

    await _pump(tester);
    expect(find.text('Pump 1'), findsOneWidget);

    // The route carries the id of the equipment item, and the router
    // rebuilds the screen with the new one instead of mounting a new
    // screen: the list has to follow.
    await _pump(tester, cardId: 'card-2');

    expect(find.text('Pump 2'), findsOneWidget);
    expect(find.text('Pump 1'), findsNothing);
    expect(find.byKey(const Key('maintenance-meters-empty')), findsOneWidget);
  });
}
