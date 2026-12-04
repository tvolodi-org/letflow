// T-3571: leaving a picker keeps the document and what was typed. The web
// build's browser history is faked; Back sends it as the engine's popstate does.
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:letflow/api/api_error.dart';
import 'package:letflow/auth/auth.dart';
import 'package:letflow/auth/kv_store.dart';
import 'package:letflow/bootstrap/navigation_bootstrap.dart'
    show tenantTokenStoreProvider;
import 'package:letflow/features/codes/scan_source.dart';
import 'package:letflow/features/stock/documents/document_kinds.dart';
import 'package:letflow/features/stock/documents/documents_providers.dart';
import 'package:letflow/features/stock/stock.dart';
import 'package:letflow/features/stock/voice/voice_source.dart';
import 'package:letflow/i18n/i18n.dart';
import 'package:letflow/shared/sheet_back_guard.dart';

import '../../../support/fake_write_gateway.dart';
import '../../../support/load_test_catalogue.dart';
import '../../codes/fakes.dart';
import '../fakes_voice.dart';

final List<Map<dynamic, dynamic>> _history = [];
int _at = -1;
Future<void> _browserBack(WidgetTester tester) async {
  final entry = _history[--_at];
  await tester.binding.defaultBinaryMessenger.handlePlatformMessage(
    SystemChannels.navigation.name,
    SystemChannels.navigation.codec.encodeMethodCall(
      MethodCall('pushRouteInformation', {
        'location': entry['uri'],
        'state': entry['state'],
      }),
    ),
    (_) {},
  );
  await tester.pumpAndSettle();
}

Future<FakeWriteGateway> _openNewDocument(
  WidgetTester tester,
  DocKind kind,
) async {
  tester.view.physicalSize = const Size(390, 3000);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  _history.clear();
  _at = -1;
  tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
    SystemChannels.navigation,
    (call) async {
      if (call.method != 'routeInformationUpdated') return null;
      final entry = call.arguments as Map<dynamic, dynamic>;
      if (entry['replace'] != true || _at < 0) _at++;
      _history
        ..removeRange(_at, _history.length)
        ..add(entry);
      return null;
    },
  );
  final gateway = FakeWriteGateway()
    ..on('GET', '/api/v1/me/access', [<String, Object>{}])
    ..on('GET', '/api/v1/modules/stock/documents', [
      {'rows': <Object>[]},
    ])
    ..on('POST', '/api/v1/entities/query', [
      (Object? data) => {
        'items': [
          {
            'record_id': '${(data as Map)['entity_type']}-1',
            'field_values': {'name': 'one'},
          },
        ],
      },
    ]);
  gateway.on('POST', '/api/v1/modules/stock/voice/transcribe', [
    {
      'transcript': 'Shelf',
      'match': 'name',
      'candidates': [
        {'id': 'location_node-1', 'code': 'A1', 'name': 'Shelf'},
      ],
    },
  ]);
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        stockGatewayProvider.overrideWithValue(gateway),
        scanSourceProvider.overrideWithValue(FakeScanSource.new),
        voiceSourceProvider.overrideWithValue(FakeVoiceSource()),
        tenantTokenStoreProvider.overrideWithValue(
          TenantTokenStore.withBackends(
            tokens: MemoryKv(),
            pointer: MemoryKv(),
          ),
        ),
      ],
      child: SheetBackScope(
        child: MaterialApp.router(
          routerConfig: GoRouter(
            initialLocation: kStockDocumentsPath,
            routes: stockRoutes(),
          ),
        ),
      ),
    ),
  );
  await tester.pumpAndSettle();
  await _tap(tester, 'stock-doc-new');
  await _tap(tester, 'stock-doc-new-${kind.wire}');
  return gateway;
}

Future<void> _tap(WidgetTester tester, String key) async {
  await tester.tap(find.byKey(Key(key)));
  await tester.pumpAndSettle();
}

final _form = find.byKey(const Key('stock-doc-form-screen'));
final _list = find.byKey(const Key('stock-doc-list-screen'));
final _question = find.byKey(const Key('stock-doc-leave'));

/// Every control that opens a sheet and the record it offers (null: scan).
Map<String, String?> _pickers(DocKind kind) => {
  for (final f in documentKindSpecs[kind]!.fields) ...{
    if (f.input == FieldInput.pick) 'stock-doc-field-${f.key}': '${f.entity}-1',
    if (f.input == FieldInput.reason)
      'stock-doc-field-${f.key}': kWriteOffReasons.first,
    if (f.isLocation) 'stock-doc-scan-location-${f.side.name}': null,
  },
  'stock-doc-line-0-item': 'catalog_item-1',
  'stock-doc-line-0-uom': 'catalog_uom-1',
  'stock-doc-line-0-lot': 'catalog_lot-1',
  'stock-doc-scan-line-0': null,
};

void main() {
  setUpAll(loadTestMessageCatalogue);
  for (final kind in [DocKind.receipt, DocKind.writeOff, DocKind.transfer]) {
    testWidgets('${kind.wire}: every picker returns to the document', (
      tester,
    ) async {
      await _openNewDocument(tester, kind);
      await tester.enterText(
        find.byKey(const Key('stock-doc-field-note')),
        'typed note',
      );
      await tester.enterText(
        find.byKey(const Key('stock-doc-line-0-quantity')),
        '7',
      );
      final state = tester.state(_form);
      for (final MapEntry(key: key, value: option) in _pickers(kind).entries) {
        final ways = <String, Future<void> Function()>{
          'browser back': () => _browserBack(tester),
          'system back': () => tester.binding.handlePopRoute(),
          'cancel': () => tester.tapAt(const Offset(5, 5)),
          if (option != null)
            'select': () => _tap(tester, 'stock-doc-option-$option'),
        };
        for (final way in ways.entries) {
          final reason = '$key: ${way.key}';
          await _tap(tester, key);
          expect(find.byType(BottomSheet), findsOneWidget, reason: reason);
          await way.value();
          await tester.pumpAndSettle();
          expect(find.byType(BottomSheet), findsNothing, reason: reason);
          expect(tester.state(_form), same(state), reason: reason);
          expect(find.text('typed note'), findsOneWidget, reason: reason);
          expect(find.text('7'), findsOneWidget, reason: reason);
        }
        final empty = find.descendant(
          of: find.byKey(Key(key)),
          matching: find.text(tr('stock.doc.pick')),
        );
        if (option != null) expect(empty, findsNothing, reason: key);
      }
      kind == DocKind.receipt
          ? await _browserBack(tester)
          : await tester.tap(find.byType(BackButton));
      await tester.pumpAndSettle();
      await _tap(tester, 'stock-doc-leave-discard');
      expect(_list, findsOneWidget);
    });
  }

  testWidgets('voice help browser back returns to the typed document', (
    tester,
  ) async {
    await _openNewDocument(tester, DocKind.receipt);
    await tester.enterText(
      find.byKey(const Key('stock-doc-field-note')),
      'typed note',
    );
    final state = tester.state(_form);
    await _tap(tester, 'stock-voice-help-button');
    expect(find.byKey(const Key('stock-voice-help')), findsOneWidget);
    await _browserBack(tester);
    expect(find.byKey(const Key('stock-voice-help')), findsNothing);
    expect(tester.state(_form), same(state));
    expect(find.text('typed note'), findsOneWidget);
  });

  testWidgets(
    'field voice choices browser back returns to the typed document',
    (tester) async {
      await _openNewDocument(tester, DocKind.receipt);
      await tester.enterText(
        find.byKey(const Key('stock-doc-field-note')),
        'typed note',
      );
      final state = tester.state(_form);
      await _tap(tester, 'stock-field-mic-location');
      await _tap(tester, 'stock-field-mic-location');
      expect(find.byKey(const Key('stock-field-choice-1')), findsOneWidget);
      await _browserBack(tester);
      expect(find.byKey(const Key('stock-field-choice-1')), findsNothing);
      expect(tester.state(_form), same(state));
      expect(find.text('typed note'), findsOneWidget);
    },
  );

  // T-3572: a form with unsaved changes asks before it is left.
  final ways = <String, Future<void> Function(WidgetTester)>{
    'browser back': _browserBack,
    'system back and gesture': (t) => t.binding.handlePopRoute(),
    'app bar arrow': (t) => t.tap(find.byType(BackButton), warnIfMissed: false),
  };
  for (final MapEntry(key: name, value: leave) in ways.entries) {
    testWidgets('leave guard: $name', (tester) async {
      Future<void> out() async {
        await leave(tester);
        await tester.pumpAndSettle();
      }

      // Only the proposed defaults: nothing to lose.
      await _openNewDocument(tester, DocKind.receipt);
      await out();
      expect(_list, findsOneWidget);

      await _tap(tester, 'stock-doc-new');
      await _tap(tester, 'stock-doc-new-receipt');
      final state = tester.state(_form);
      await tester.enterText(
        find.byKey(const Key('stock-doc-field-note')),
        'typed note',
      );
      await tester.pump();
      // Stay, by its button and by each way out while the question is open.
      for (final stay in [() => _tap(tester, 'stock-doc-leave-stay'), out]) {
        await out();
        expect(_question, findsOneWidget);
        expect(find.text(tr('stock.doc.leave.incomplete')), findsOneWidget);
        final save = find.byKey(const Key('stock-doc-leave-save'));
        expect(tester.widget<TextButton>(save).enabled, isFalse);
        // The app bar arrow is behind the dialog's barrier: a tap there is Stay.
        await stay();
        expect(_question, findsNothing);
        expect(tester.state(_form), same(state));
        expect(find.text('typed note'), findsOneWidget);
      }
      await out();
      await _tap(tester, 'stock-doc-leave-discard');
      expect(_list, findsOneWidget);
    });
  }

  testWidgets('leave guard: Save draft stores it, then leaves', (tester) async {
    final gateway = await _openNewDocument(tester, DocKind.receipt);
    const docs = '/api/v1/modules/stock/documents';
    gateway.on('POST', docs, [
      const NetworkUnavailableError(),
      (Object? d) => {...(d as Map), 'id': 'd1', 'state': 'draft'},
    ]);
    for (final (field, entity) in [
      ('field-location_id', 'location_node'),
      ('field-responsible_id', 'org_employee'),
      ('line-0-item', 'catalog_item'),
      ('line-0-uom', 'catalog_uom'),
    ]) {
      await _tap(tester, 'stock-doc-$field');
      await _tap(tester, 'stock-doc-option-$entity-1');
    }
    await tester.enterText(
      find.byKey(const Key('stock-doc-line-0-quantity')),
      '7',
    );
    await tester.pump();
    // A failed save stays on the form; the next one stores it and leaves.
    for (final page in [_form, _list]) {
      await _browserBack(tester);
      await _tap(tester, 'stock-doc-leave-save');
      expect(page, findsOneWidget);
    }
    expect(gateway.callsTo('POST', docs), hasLength(2));
  });
}
