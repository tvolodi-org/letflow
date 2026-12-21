// T-4958 (REQ-923 part 2, BP-MAINTENANCE-28): 390 px renders of the meter
// surface of the phone. The slice adds no screen of its own (the sheet is
// slice g3-2), so the picture shows what the slice produces: the card's
// meters with their last reading, and the refusal text of the catalogue
// after an entry the server refuses. The render is driven through the real
// data layer of the slice -- MetersApi over the fake gateway, the
// MetersController, the models and the refusal map -- so the picture shows
// the shipped code, not a mock of it.
//
// Writes PNGs to $TEAM_TASKDIR/shots (the system temp folder when unset).
import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:letflow/api/api_error.dart';
import 'package:letflow/features/maintenance/meters_api.dart';
import 'package:letflow/features/maintenance/meters_controller.dart';
import 'package:letflow/features/maintenance/meters_models.dart';
import 'package:letflow/i18n/i18n.dart';
import 'package:letflow/renderers/renderer_state.dart';

import '../../support/fake_write_gateway.dart';
import '../../support/load_test_catalogue.dart';

const _cardPath = '/api/v1/modules/maintenance/cards/card-1/meters';
const _readingsPath = '/api/v1/modules/maintenance/meters/meter-1/readings';

final _key = GlobalKey();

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

FakeWriteGateway _gateway() => FakeWriteGateway()
  ..on('GET', _cardPath, [
    {
      'card': {'id': 'card-1', 'inventory_number': 'INV-1', 'name': 'Pump 1'},
      'meters': [_meter()],
    },
  ])
  // The server refuses a value below the last reading.
  ..on('POST', _readingsPath, [
    const ValidationError(fieldErrors: [], reason: 'value_below_last'),
  ]);

Future<void> _shot(WidgetTester t, String name) async {
  final dir = Directory(
    '${Platform.environment['TEAM_TASKDIR'] ?? Directory.systemTemp.path}/shots',
  )..createSync(recursive: true);
  await t.runAsync(() async {
    final b = _key.currentContext!.findRenderObject()! as RenderRepaintBoundary;
    final img = await b.toImage(pixelRatio: 1);
    final data = await img.toByteData(format: ui.ImageByteFormat.png);
    File('${dir.path}/$name.png').writeAsBytesSync(data!.buffer.asUint8List());
  });
}

/// The preview of the meter surface: the card's meters with their last
/// reading, and the refusal the server answered for the entry.
class _MetersPreview extends StatefulWidget {
  const _MetersPreview({super.key, required this.gateway, this.submit = true});

  final FakeWriteGateway gateway;

  /// Whether the entry that the server refuses is made (the refusal state).
  /// Without it the picture holds the loaded card alone (the view state).
  final bool submit;

  @override
  State<_MetersPreview> createState() => _MetersPreviewState();
}

class _MetersPreviewState extends State<_MetersPreview> {
  late final MetersController _controller = MetersController(
    MetersApi(widget.gateway),
  );
  MeterSubmitOutcome? _outcome;

  @override
  void initState() {
    super.initState();
    _controller.addListener(_changed);
    _run();
  }

  Future<void> _run() async {
    await _controller.load('card-1');
    if (!widget.submit) return;
    final state = _controller.state;
    if (state is! RendererContent<CardMeters>) return;
    if (state.data.meters.isEmpty) return;
    // A value below the last reading: the server refuses it.
    final outcome = await _controller.submit(
      state.data.meters.first,
      value: '50',
    );
    if (mounted) setState(() => _outcome = outcome);
  }

  void _changed() {
    if (mounted) setState(() {});
  }

  @override
  void dispose() {
    _controller
      ..removeListener(_changed)
      ..dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final state = _controller.state;
    final data = state is RendererContent<CardMeters> ? state.data : null;
    final outcome = _outcome;
    return Scaffold(
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          if (data != null) ...[
            Text(
              '${data.inventoryNumber} · ${data.cardName}',
              style: Theme.of(context).textTheme.titleMedium,
            ),
            const SizedBox(height: 8),
            for (final meter in data.meters)
              Card(
                key: const Key('meters-sheet-meter'),
                child: ListTile(
                  title: Text('${meter.code} · ${meter.name ?? ''}'),
                  subtitle: Text(
                    meter.last == null
                        ? ''
                        : '${meter.last!.value} ${meter.unit}',
                  ),
                ),
              ),
          ],
          if (outcome is MeterSubmitRefused)
            Card(
              key: const Key('meters-sheet-refusal'),
              color: Theme.of(context).colorScheme.errorContainer,
              child: ListTile(title: Text(tr(outcome.refusal.messageKey))),
            ),
        ],
      ),
    );
  }
}

void main() {
  setUpAll(() async {
    await loadTestMessageCatalogue();
    final icons = FontLoader('MaterialIcons')
      ..addFont(
        File(
          '${Platform.environment['FLUTTER_ROOT']}/bin/cache/artifacts/material_fonts/MaterialIcons-Regular.otf',
        ).readAsBytes().then((b) => ByteData.sublistView(b)),
      );
    await icons.load();
    for (final w in ['Regular', 'Medium', 'Bold']) {
      final l = FontLoader('Roboto')
        ..addFont(
          File(
            'assets/fonts/Roboto-$w.ttf',
          ).readAsBytes().then((b) => ByteData.sublistView(b)),
        );
      await l.load();
    }
  });

  for (final lang in ['en', 'ru', 'kk']) {
    for (final brightness in Brightness.values) {
      final theme = brightness.name;
      testWidgets('meters sheet $lang $theme', (t) async {
        setUserUiLocale(lang);
        addTearDown(() => setUserUiLocale(null));
        t.view.physicalSize = const Size(390, 300);
        t.view.devicePixelRatio = 1;
        addTearDown(t.view.reset);

        await t.pumpWidget(
          RepaintBoundary(
            key: _key,
            child: MaterialApp(
              debugShowCheckedModeBanner: false,
              theme: ThemeData(fontFamily: 'Roboto', brightness: brightness),
              home: _MetersPreview(
                key: const ValueKey('view'),
                gateway: _gateway(),
                submit: false,
              ),
            ),
          ),
        );
        await t.pumpAndSettle();

        // The loaded card with the meter and its last reading.
        expect(find.byKey(const Key('meters-sheet-meter')), findsOneWidget);
        expect(find.text('100 h'), findsOneWidget);
        expect(t.takeException(), isNull);

        await _shot(t, 'meters-$lang-$theme-390');

        // The refusal of the catalogue is on the screen, in this language --
        // the text of the catalogue, not the raw message id.
        await t.pumpWidget(
          RepaintBoundary(
            key: _key,
            child: MaterialApp(
              debugShowCheckedModeBanner: false,
              theme: ThemeData(fontFamily: 'Roboto', brightness: brightness),
              home: _MetersPreview(
                key: const ValueKey('refusal'),
                gateway: _gateway(),
              ),
            ),
          ),
        );
        await t.pumpAndSettle();
        expect(find.byKey(const Key('meters-sheet-refusal')), findsOneWidget);
        expect(
          find.text(tr('maintenance.meters.refusal.value_below_last')),
          findsOneWidget,
        );
        expect(t.takeException(), isNull);

        await _shot(t, 'meters-refusal-$lang-$theme-390');
      });
    }
  }
}
