/// The equipment picker of the meters on the phone (BP-MAINTENANCE-28,
/// slice g3-3): the technician finds the asset card by its inventory
/// number or its name and opens the card's meters.
///
/// The search asks the server for `assets_card` records through `POST
/// /api/v1/entities/query` — the same entity type and the same
/// active / not-deleted filters the web orders page reads. The server
/// AND-s the filters, so the inventory number and the name are TWO
/// queries; the answers are merged by record id and sorted by inventory
/// number, exactly as the web's `searchCards` does. Only the FIRST page
/// of each answer is read (`page_size`): the server's `next_cursor` is
/// not followed here, so more cards may exist than the list shows.
///
/// **What the server answers to a caller who may not read the type.**
/// The generic query route serves a denied or an absent entity type as
/// the SAME 200-empty envelope (`render_type_hidden`,
/// `lib/letflow/routers/entities.ex`), so a caller whose every role is
/// switch-governed for `AssetsRead` (the tenant has the assets module
/// switched off) sees an empty list, not a refusal. The refusal needs
/// BOTH parts of the server's rule (`module_read_gate.ex`): NO role of
/// the caller allows `AssetsRead`, AND every role of the caller is one
/// the tenant switch governs — a caller holding a role the switch does
/// not govern (a scoped worker, REQ-748) keeps the generic read. The
/// forbidden state of this screen answers a 403 (no `EntitiesQuery` at
/// all) and a 404 of the route itself.
library;

import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../api/api_client.dart' show PostCapableHttpGateway;
import '../../api/api_error.dart';
import '../../i18n/i18n.dart';
import '../../renderers/renderer_state_view.dart'
    show rendererLoadingKey, rendererPermissionDeniedKey;
import 'maintenance_routes.dart';
import 'work_orders_screen.dart' show maintenanceGatewayProvider;

/// The entity type of the asset cards the picker searches.
const String kAssetsCardEntityType = 'assets_card';

/// The fields of the card the picker searches, one query each: the server
/// AND-s the filters, so one query cannot search the inventory number
/// and the name at once.
const List<String> kEquipmentSearchFields = ['inventory_number', 'name'];

/// The cards one query answers at most — the web's card page size.
const int kEquipmentPageSize = 100;

/// The shortest text that starts a search.
const int kEquipmentMinSearchLength = 2;

/// The pause before a typed text reaches the server.
const Duration kEquipmentSearchDebounce = Duration(milliseconds: 300);

/// The wildcard characters of a `contains` filter, escaped: the server
/// reads `%` and `_` as wildcards otherwise, so a search for them would
/// match everything. The web escapes them the same way.
String escapeLikeWildcards(String text) =>
    text.replaceAllMapped(RegExp(r'[\\%_]'), (m) => '\\${m[0]}');

/// One asset card of the picker: the record id (the card whose meters
/// are opened), its inventory number and its name.
@immutable
class EquipmentCard {
  const EquipmentCard({
    required this.id,
    required this.inventoryNumber,
    required this.name,
  });

  final String id;
  final String inventoryNumber;
  final String name;
}

/// The asset cards that match [text]: two queries (the inventory number
/// and the name), merged by record id and sorted by inventory number.
/// Throws [ApiError] on a transport or HTTP failure.
Future<List<EquipmentCard>> searchEquipmentCards(
  PostCapableHttpGateway client,
  String text,
) async {
  final value = escapeLikeWildcards(text.trim());
  final seen = <String>{};
  final cards = <EquipmentCard>[];
  for (final field in kEquipmentSearchFields) {
    final response = await client.post(
      '/api/v1/entities/query',
      data: {
        'entity_type': kAssetsCardEntityType,
        'filters': [
          {'field': 'active', 'op': 'eq', 'value': true},
          {'field': 'deleted', 'op': 'eq', 'value': false},
          {'field': field, 'op': 'contains', 'value': value},
        ],
        'page_size': kEquipmentPageSize,
      },
    );
    for (final card in _cardsOf(response.data)) {
      if (seen.add(card.id)) cards.add(card);
    }
  }
  cards.sort((a, b) => a.inventoryNumber.compareTo(b.inventoryNumber));
  return cards;
}

/// The cards of one query answer.
List<EquipmentCard> _cardsOf(Object? body) {
  final items = body is Map ? body['items'] : null;
  if (items is! List) return const [];
  final cards = <EquipmentCard>[];
  for (final raw in items) {
    if (raw is! Map) continue;
    final id = raw['record_id'];
    if (id is! String || id.isEmpty) continue;
    final values = raw['field_values'] is Map
        ? Map<String, dynamic>.from(raw['field_values'] as Map)
        : const <String, dynamic>{};
    cards.add(
      EquipmentCard(
        id: id,
        inventoryNumber: _text(values['inventory_number']),
        name: _text(values['name']),
      ),
    );
  }
  return cards;
}

String _text(Object? value) =>
    value is String ? value : (value == null ? '' : '$value');

/// The picker of the equipment whose meters the technician reads.
class MeterEquipmentScreen extends ConsumerStatefulWidget {
  const MeterEquipmentScreen({super.key});

  @override
  ConsumerState<MeterEquipmentScreen> createState() =>
      _MeterEquipmentScreenState();
}

class _MeterEquipmentScreenState extends ConsumerState<MeterEquipmentScreen> {
  late final PostCapableHttpGateway _client;
  final TextEditingController _query = TextEditingController();
  Timer? _debounce;
  List<EquipmentCard> _cards = const [];
  String _typed = '';
  bool _searching = false;
  bool _searched = false;
  bool _tooShort = false;
  bool _forbidden = false;
  bool _failed = false;

  @override
  void initState() {
    super.initState();
    _client = ref.read(maintenanceGatewayProvider);
  }

  @override
  void dispose() {
    _debounce?.cancel();
    _query.dispose();
    super.dispose();
  }

  /// The text is typed: a search starts when it is long enough, and the
  /// server is asked once the typing pauses.
  void _onChanged(String value) {
    _debounce?.cancel();
    final trimmed = value.trim();
    final long = trimmed.length >= kEquipmentMinSearchLength;
    setState(() {
      _typed = value;
      _tooShort = trimmed.isNotEmpty && !long;
      _searching = long;
      _searched = false;
      _forbidden = false;
      _failed = false;
      _cards = const [];
    });
    if (!long) return;
    _debounce = Timer(kEquipmentSearchDebounce, () => _run(trimmed));
  }

  Future<void> _run(String text) async {
    try {
      final found = await searchEquipmentCards(_client, text);
      if (!mounted || _typed.trim() != text) return;
      setState(() {
        _cards = found;
        _searching = false;
        _searched = true;
      });
    } on ForbiddenError {
      // The caller may not read the type: the forbidden state.
      if (!mounted) return;
      setState(() {
        _forbidden = true;
        _searching = false;
      });
    } on NotFoundError {
      // The route itself is gone (or the type is hidden behind a 404):
      // the same forbidden state — the two are indistinguishable to the
      // caller (INV-5).
      if (!mounted) return;
      setState(() {
        _forbidden = true;
        _searching = false;
      });
    } on ApiError {
      if (!mounted) return;
      setState(() {
        _failed = true;
        _searching = false;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      key: const Key('maintenance-meter-equipment-screen'),
      appBar: AppBar(title: Text(tr('maintenance.meters.pick.title'))),
      body: Column(
        children: [
          Padding(
            padding: const EdgeInsets.all(12),
            child: TextField(
              key: const Key('maintenance-meter-equipment-search'),
              controller: _query,
              decoration: InputDecoration(
                labelText: tr('maintenance.meters.pick.search'),
                hintText: tr('maintenance.meters.pick.hint'),
                prefixIcon: const Icon(Icons.search),
                border: const OutlineInputBorder(),
              ),
              onChanged: _onChanged,
            ),
          ),
          Expanded(child: _body()),
        ],
      ),
    );
  }

  Widget _body() {
    if (_forbidden) {
      return Center(
        key: rendererPermissionDeniedKey,
        child: Text(tr('renderer.state.permissionDenied')),
      );
    }
    if (_failed) {
      return Center(
        key: const Key('maintenance-meter-equipment-error'),
        child: Text(tr('maintenance.meters.pick.error')),
      );
    }
    if (_tooShort) {
      return Center(
        key: const Key('maintenance-meter-equipment-too-short'),
        child: Text(tr('maintenance.meters.pick.tooShort')),
      );
    }
    if (_searching) {
      return const Center(
        key: rendererLoadingKey,
        child: CircularProgressIndicator(),
      );
    }
    if (_cards.isEmpty) {
      if (!_searched) return const SizedBox.shrink();
      return Center(
        key: const Key('maintenance-meter-equipment-empty'),
        child: Text(tr('maintenance.meters.pick.empty')),
      );
    }
    return ListView(
      key: const Key('maintenance-meter-equipment-list'),
      children: [for (final card in _cards) _tile(card)],
    );
  }

  Widget _tile(EquipmentCard card) => ListTile(
    key: Key('maintenance-meter-equipment-${card.id}'),
    title: Text(card.inventoryNumber),
    subtitle: card.name.isEmpty ? null : Text(card.name),
    trailing: const Icon(Icons.chevron_right),
    onTap: () => context.go(
      '$kMaintenanceMeterRoutePrefix/${Uri.encodeComponent(card.id)}/meters',
    ),
  );
}
