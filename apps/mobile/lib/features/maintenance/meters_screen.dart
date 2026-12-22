/// The meters of one asset card on the phone (REQ-923 part 2,
/// BP-MAINTENANCE-28): the card's meters with their last reading (value,
/// date, who), and the entry of one reading through the bottom sheet.
///
/// The technician holds `MaintenanceRead` for the list and the narrow atom
/// `MaintenanceMeterReadingEnter` for the entry, and nothing else; how a
/// non-admin technician gets the atom is an open owner decision and not
/// part of this screen.
library;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../bootstrap/navigation_bootstrap.dart'
    show formattingLocaleProvider;
import '../../i18n/i18n.dart';
import '../../renderers/renderer_state.dart';
import '../../renderers/renderer_state_view.dart';
import '../../shared/sheet_back_guard.dart';
import 'meter_reading_sheet.dart';
import 'meters_api.dart';
import 'meters_controller.dart';
import 'meters_models.dart';
import 'work_orders_screen.dart' show maintenanceGatewayProvider;

/// The name of the meter as the technician reads it: its code and, when it
/// has one, its name.
String meterTitle(MeterRow meter) {
  final name = meter.name;
  if (name == null || name.isEmpty) return meter.code;
  return '${meter.code} · $name';
}

/// The reading time as the technician reads it, in the device's own zone,
/// in the tenant's formatting locale.
String meterReadAtText(String readAt, String formattingLocale) {
  final at = DateTime.tryParse(readAt);
  if (at == null) return readAt;
  return localizedDateFormat(
    'yyyy-MM-dd HH:mm',
    formattingLocale,
  ).format(at.toLocal());
}

/// The meters of one asset card.
class MetersScreen extends ConsumerStatefulWidget {
  const MetersScreen({super.key, required this.cardId, this.pickReadAt});

  /// The asset card whose meters are shown.
  final String cardId;

  /// How the reading time is picked in the sheet. The default opens the
  /// date and the time picker; a test overrides it.
  final ReadAtPicker? pickReadAt;

  @override
  ConsumerState<MetersScreen> createState() => _MetersScreenState();
}

class _MetersScreenState extends ConsumerState<MetersScreen> {
  late final MetersController _controller;

  @override
  void initState() {
    super.initState();
    _controller = MetersController(
      MetersApi(ref.read(maintenanceGatewayProvider)),
    )..addListener(_changed);
    _controller.load(widget.cardId);
  }

  @override
  void didUpdateWidget(MetersScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    // Another equipment item: the route carries its id, and the router
    // rebuilds this screen with the new one instead of mounting a new
    // screen — the list has to follow.
    if (oldWidget.cardId != widget.cardId) {
      _controller.load(widget.cardId);
    }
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

  Future<void> _openSheet(MeterRow meter) async {
    // The formatting locale is read here, not inside the builder of the
    // sheet: the sheet is built in the overlay of the navigator, where the
    // screen's own element is already deactivated and a read of a provider
    // would fail.
    final locale = ref.read(formattingLocaleProvider);
    final saved = await showBackClosableSheet<bool>(
      context,
      isScrollControlled: true,
      builder: (context) => MeterReadingSheet(
        meter: meter,
        controller: _controller,
        formattingLocale: locale,
        pickReadAt: widget.pickReadAt,
      ),
    );
    if (!mounted || saved != true) return;
    await _controller.load(widget.cardId);
    if (!mounted) return;
    ScaffoldMessenger.of(
      context,
    ).showSnackBar(SnackBar(content: Text(tr('maintenance.meters.saved'))));
  }

  @override
  Widget build(BuildContext context) {
    final state = _controller.state;
    final card = state is RendererContent<CardMeters> ? state.data : null;
    // The tenant's formatting locale: the reading times are formatted in
    // it, not in a bare, locale-less one.
    final locale = ref.watch(formattingLocaleProvider);
    return Scaffold(
      key: const Key('maintenance-meters-screen'),
      appBar: AppBar(
        title: _title(card),
        actions: [
          IconButton(
            key: const Key('maintenance-meters-refresh'),
            tooltip: tr('maintenance.meters.refresh'),
            icon: const Icon(Icons.refresh),
            onPressed: () => _controller.load(widget.cardId),
          ),
        ],
      ),
      body: RendererStateView<CardMeters>(
        state: state,
        onRetryBackpressure: () => _controller.load(widget.cardId),
        contentBuilder: (context, card) => _body(card, locale),
      ),
    );
  }

  /// The equipment the meters belong to: its name and its inventory
  /// number, as the answer of the card carries them.
  Widget _title(CardMeters? card) {
    if (card == null) return Text(tr('maintenance.meters.title'));
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(
          card.cardName,
          style: Theme.of(context).textTheme.titleMedium,
          // A long name of an equipment item does not push the toolbar
          // out of the screen: it is cut with an ellipsis.
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
        ),
        Text(
          card.inventoryNumber,
          style: Theme.of(context).textTheme.bodySmall,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
        ),
      ],
    );
  }

  Widget _body(CardMeters card, String locale) {
    if (card.meters.isEmpty) {
      return Center(
        key: const Key('maintenance-meters-empty'),
        child: Text(tr('maintenance.meters.empty')),
      );
    }
    return ListView(
      key: const Key('maintenance-meters-list'),
      children: [for (final meter in card.meters) _tile(meter, locale)],
    );
  }

  Widget _tile(MeterRow meter, String locale) {
    final last = meter.last;
    return Card(
      key: Key('maintenance-meter-${meter.id}'),
      child: ListTile(
        title: Text(meterTitle(meter)),
        isThreeLine: last != null,
        subtitle: last == null
            // A meter without a reading still says what it is measured in.
            ? Text('${tr('maintenance.meters.never')} · ${meter.unit}')
            : Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text('${last.value} ${meter.unit}'),
                  Text(
                    '${tr('maintenance.meters.last')}: '
                    '${meterReadAtText(last.readAt, locale)}',
                  ),
                  Text(
                    '${tr('maintenance.meters.by')}: '
                    '${last.readByName ?? last.readBy}',
                  ),
                  if (last.correction)
                    Text(tr('maintenance.meters.correctionFlag')),
                ],
              ),
        trailing: TextButton(
          key: Key('maintenance-meter-enter-${meter.id}'),
          onPressed: () => _openSheet(meter),
          child: Text(tr('maintenance.meters.enter')),
        ),
      ),
    );
  }
}
