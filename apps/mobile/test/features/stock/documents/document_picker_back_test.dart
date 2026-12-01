// T-3571: leaving a picker keeps the document and what was typed. The web
// build's browser history is faked; Back sends it as the engine's popstate does.
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:letflow/features/codes/scan_source.dart';
import 'package:letflow/features/stock/documents/document_kinds.dart';
import 'package:letflow/features/stock/documents/documents_providers.dart';
import 'package:letflow/features/stock/stock.dart';
import 'package:letflow/i18n/i18n.dart';
import 'package:letflow/shared/sheet_back_guard.dart';

import '../../../support/fake_write_gateway.dart';
import '../../../support/load_test_catalogue.dart';
import '../../codes/fakes.dart';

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

Future<void> _openNewDocument(WidgetTester tester, DocKind kind) async {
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
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        stockGatewayProvider.overrideWithValue(gateway),
        scanSourceProvider.overrideWithValue(FakeScanSource.new),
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
}

Future<void> _tap(WidgetTester tester, String key) async {
  await tester.tap(find.byKey(Key(key)));
  await tester.pumpAndSettle();
}

final _form = find.byKey(const Key('stock-doc-form-screen'));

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
      expect(find.byKey(const Key('stock-doc-list-screen')), findsOneWidget);
    });
  }
}
