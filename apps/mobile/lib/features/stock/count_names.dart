/// The names of the masters the count lines point at: one
/// POST /api/v1/entities/query per type of the page (the filter
/// `record_id in` the ids of the page), the shape the web reference labels
/// use (web/src/lib/references/useReferenceLabels.ts). A record that
/// cannot be read shows its 'unknown' text, never its id.
library;

import '../../i18n/i18n.dart';
import 'count_models.dart';
import 'documents/document_pickers.dart';

/// The master types a count line points at.
const String kCountItemType = 'catalog_item';
const String kCountLocationType = 'location_node';
const String kCountUnitType = 'catalog_uom';
const String kCountLotType = 'catalog_lot';

/// The department of a count (its org unit) — the count list shows it when
/// the count names no place (T-5456).
const String kCountDepartmentType = 'org_unit';

/// The text of a record that cannot be read, per type.
const Map<String, String> kCountUnknownKey = {
  kCountItemType: 'stock.count.unknown.item',
  kCountLocationType: 'stock.count.unknown.place',
  kCountUnitType: 'stock.count.unknown.unit',
  kCountLotType: 'stock.count.unknown.lot',
  kCountDepartmentType: 'stock.count.unknown.department',
};

/// The ids of a page of lines, per type: the item, the place, the unit
/// and the lot of every line.
Map<String, List<String>> countIdsByType(List<CountLine> page) => {
  kCountItemType: [for (final l in page) l.catalogItemId],
  kCountLocationType: [for (final l in page) l.locationId],
  kCountUnitType: [for (final l in page) l.unitRef],
  kCountLotType: [
    for (final l in page)
      if (l.catalogLotId != null && l.catalogLotId!.isNotEmpty) l.catalogLotId!,
  ],
};

/// The names of the ids of the lines of a count.
class CountNames {
  CountNames(this.pickers);

  final PickerLoader pickers;

  /// The labels of the records that were read, by id.
  final Map<String, String> labels = {};

  /// The types whose names are being read now.
  final Set<String> reading = {};

  /// The types whose names could not be read.
  final Set<String> unreadable = {};

  /// Reads the names of the ids of [idsByType] that are not known yet: one
  /// query per type of the page. A failed query leaves the type unreadable
  /// and the ids without a name.
  Future<void> read(Map<String, List<String>> idsByType) async {
    final wanted = <String, List<String>>{};
    for (final e in idsByType.entries) {
      final missing = e.value.where((id) => !labels.containsKey(id)).toList();
      if (missing.isNotEmpty) wanted[e.key] = missing;
    }
    if (wanted.isEmpty) return;
    reading.addAll(wanted.keys);
    await Future.wait([
      for (final e in wanted.entries)
        () async {
          try {
            final found = await pickers.loadByIds(e.key, e.value);
            for (final o in found) {
              if (o.label.isNotEmpty) labels[o.id] = o.label;
            }
          } on Object {
            unreadable.add(e.key);
          } finally {
            reading.remove(e.key);
          }
        }(),
    ]);
  }

  /// The name of [id] of [type]: its label, the loading text while the
  /// type is read, the 'unknown' text when it cannot be read. Never the
  /// raw id.
  String nameOf(String id, String type) {
    if (id.isEmpty) return '';
    final known = labels[id];
    if (known != null && known.isNotEmpty) return known;
    if (reading.contains(type)) return tr('stock.count.names.loading');
    return tr(kCountUnknownKey[type] ?? kCountUnknownKey[kCountItemType]!);
  }
}
