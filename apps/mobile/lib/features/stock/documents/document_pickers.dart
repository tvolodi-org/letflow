/// Master-data pickers of the stock feature: `POST /api/v1/entities/query`
/// for active, not deleted records, the first 200 (the web limit), and for
/// the names of the records a page of lines points at.
library;

import '../../../api/api_client.dart';

/// The largest page the entities query takes.
const int kEntityPageSize = 200;

class PickerOption {
  const PickerOption(this.id, this.label, this.fields);

  final String id;
  final String label;
  final Map<String, dynamic> fields;
}

/// Filters [all] by [query]: records whose CODE matches come first, then
/// those whose label (name) matches. An empty query keeps the order.
List<PickerOption> filterOptions(List<PickerOption> all, String query) {
  final q = query.trim().toLowerCase();
  if (q.isEmpty) return all;
  final byCode = <PickerOption>[];
  final byName = <PickerOption>[];
  for (final o in all) {
    final code = o.fields['code'];
    if (code is String && code.toLowerCase().contains(q)) {
      byCode.add(o);
    } else if (o.label.toLowerCase().contains(q)) {
      byName.add(o);
    }
  }
  return [...byCode, ...byName];
}

/// The one display rule for a record with a code: 'CODE  Name' (two spaces),
/// the code alone or the name alone when the other is missing or equal.
String codeNameLabel(String? code, String? name) {
  final c = code ?? '';
  final n = name ?? '';
  if (c.isEmpty) return n;
  if (n.isEmpty || n == c) return c;
  return '$c  $n';
}

const Map<String, String> _labelField = {
  'org_employee': 'full_name',
  'catalog_lot': 'code',
};

class PickerLoader {
  PickerLoader(this._client);

  final PostCapableHttpGateway _client;

  /// [itemId] narrows `catalog_lot` to one item. [search] asks the SERVER
  /// for records whose [field] contains the text, so a record beyond the
  /// first 200 is found. Throws `ApiError`.
  Future<List<PickerOption>> load(
    String entity, {
    String? itemId,
    String? search,
    String? field,
  }) async {
    final response = await _client.post(
      '/api/v1/entities/query',
      data: {
        'entity_type': entity,
        'filters': [
          {'field': 'active', 'op': 'eq', 'value': true},
          {'field': 'deleted', 'op': 'eq', 'value': false},
          if (itemId != null) {'field': 'item_id', 'op': 'eq', 'value': itemId},
          if (search != null && field != null)
            {'field': field, 'op': 'contains', 'value': search},
        ],
        'page_size': kEntityPageSize,
      },
    );
    return _parse(entity, response.data);
  }

  /// The records of [ids] of one type: ONE query per type of the page (the
  /// filter `record_id in` the ids), the shape the web reference labels use
  /// (web/src/lib/references/useReferenceLabels.ts). The ids are read in
  /// chunks of [kEntityPageSize], the largest page the route takes.
  Future<List<PickerOption>> loadByIds(String entity, List<String> ids) async {
    final out = <PickerOption>[];
    for (var i = 0; i < ids.length; i += kEntityPageSize) {
      final end = i + kEntityPageSize < ids.length
          ? i + kEntityPageSize
          : ids.length;
      final chunk = ids.sublist(i, end);
      final response = await _client.post(
        '/api/v1/entities/query',
        data: {
          'entity_type': entity,
          'filters': [
            {'field': 'record_id', 'op': 'in', 'value': chunk},
          ],
          'page_size': chunk.length,
        },
      );
      out.addAll(_parse(entity, response.data));
    }
    return out;
  }

  /// Server search by CODE and by NAME (the filters are AND-ed, so two
  /// queries); code matches first, no duplicates. Throws `ApiError`.
  Future<List<PickerOption>> search(
    String entity,
    String text, {
    String? itemId,
  }) async {
    final q = text.trim();
    final fixed = _labelField[entity];
    // An employee is known by the personnel CODE or the full name.
    final fields = entity == 'org_employee'
        ? ['code', 'full_name']
        : fixed != null
        ? [fixed]
        : ['code', 'name'];
    final seen = <String>{};
    final out = <PickerOption>[];
    for (final f in fields) {
      final found = await load(entity, itemId: itemId, search: q, field: f);
      for (final o in found) {
        if (seen.add(o.id)) out.add(o);
      }
    }
    return out;
  }

  /// One record by id; null when the query finds none.
  Future<PickerOption?> loadOne(String entity, String id) async {
    final response = await _client.post(
      '/api/v1/entities/query',
      data: {
        'entity_type': entity,
        'filters': [
          {'field': 'record_id', 'op': 'eq', 'value': id},
        ],
        'page_size': 1,
      },
    );
    final found = _parse(entity, response.data);
    return found.isEmpty ? null : found.first;
  }

  List<PickerOption> _parse(String entity, Object? body) {
    final items = body is Map ? body['items'] : null;
    if (items is! List) return const [];
    final out = <PickerOption>[];
    for (final raw in items) {
      if (raw is! Map) continue;
      final id = raw['record_id'];
      if (id is! String) continue;
      final fv = raw['field_values'] is Map
          ? Map<String, dynamic>.from(raw['field_values'] as Map)
          : <String, dynamic>{};
      String? pick(String key) {
        final v = fv[key];
        return v is String && v.isNotEmpty ? v : null;
      }

      final fixed = _labelField[entity];
      final code = pick('code');
      final name = pick('name');
      // Users know places and items by CODE: show it first ('RA12  Name').
      // Never the raw id: an unnamed record has an empty label.
      final label = fixed != null
          ? (pick(fixed) ?? name ?? code ?? '')
          : entity == 'catalog_uom'
          ? (code != null && name != null && name != code
                ? '$code — $name'
                : codeNameLabel(code, name))
          : codeNameLabel(code, name);
      out.add(PickerOption(id, label, fv));
    }
    return out;
  }
}
