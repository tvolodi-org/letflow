/// The surplus line form (phone-flows.md section 2 step 6). The item, the
/// unit and the lot are chosen from the active lists of the masters (one
/// entities query each, the lot of the chosen item); the ids the refused
/// scan found are pre-selected and shown by name. Save is enabled only
/// for a chosen item and unit and a valid quantity.
library;

import 'dart:async';

import 'package:flutter/material.dart';

import '../../i18n/i18n.dart';
import 'count_detail_controller.dart';
import 'count_names.dart';
import 'documents/document_pickers.dart';
import 'documents/picker_sheet.dart';

class SurplusResult {
  const SurplusResult({
    required this.locationId,
    required this.catalogItemId,
    required this.unitRef,
    required this.catalogLotId,
    required this.quantity,
  });

  final String locationId;
  final String catalogItemId;
  final String unitRef;
  final String catalogLotId;
  final String quantity;
}

class SurplusLineSheet extends StatefulWidget {
  const SurplusLineSheet({
    super.key,
    required this.draft,
    required this.pickers,
    this.refusalKey,
  });

  final SurplusDraft draft;

  /// The master data: the active items, the active units and the lots of
  /// the chosen item.
  final PickerLoader pickers;

  /// The key of the refusal that opened the form (REQ-745 AC4). Its sentence
  /// is the first line under the title: the sentence of the screen is hidden
  /// behind the form. Null when the form was opened in another way: the form
  /// says then what it always said.
  final String? refusalKey;

  @override
  State<SurplusLineSheet> createState() => _SurplusLineSheetState();
}

class _SurplusLineSheetState extends State<SurplusLineSheet> {
  late String _itemId = widget.draft.catalogItemId;
  late String _unitId = widget.draft.unitRef;
  late String _lotId = widget.draft.catalogLotId;
  String _itemLabel = '';
  String _unitLabel = '';
  String _lotLabel = '';
  final TextEditingController _qty = TextEditingController();

  @override
  void initState() {
    super.initState();
    unawaited(_readLabels());
  }

  @override
  void dispose() {
    _qty.dispose();
    super.dispose();
  }

  /// The names of the ids the refused scan found (one query each).
  Future<void> _readLabels() async {
    final item = widget.draft.catalogItemId;
    final unit = widget.draft.unitRef;
    final lot = widget.draft.catalogLotId;
    if (item.isEmpty && unit.isEmpty && lot.isEmpty) return;
    final itemLabel = item.isEmpty
        ? null
        : await _labelOf(kCountItemType, item);
    final unitLabel = unit.isEmpty
        ? null
        : await _labelOf(kCountUnitType, unit);
    final lotLabel = lot.isEmpty ? null : await _labelOf(kCountLotType, lot);
    if (!mounted) return;
    setState(() {
      if (itemLabel != null) _itemLabel = itemLabel;
      if (unitLabel != null) _unitLabel = unitLabel;
      if (lotLabel != null) _lotLabel = lotLabel;
    });
  }

  Future<String?> _labelOf(String type, String id) async {
    try {
      final option = await widget.pickers.loadOne(type, id);
      return option?.label;
    } on Object {
      // The name stays empty: the sheet says 'not chosen'.
      return null;
    }
  }

  bool get _valid =>
      isUuidText(widget.draft.locationId) &&
      isUuidText(_itemId) &&
      isUuidText(_unitId) &&
      (_lotId.isEmpty || isUuidText(_lotId)) &&
      isQuantityText(_qty.text);

  Future<void> _chooseItem() async {
    final chosen = await showSearchPicker(
      context,
      loader: () => widget.pickers.load(kCountItemType),
      searcher: (q) => widget.pickers.search(kCountItemType, q),
    );
    if (chosen == null || !mounted) return;
    setState(() {
      _itemId = chosen.id;
      _itemLabel = chosen.label;
      // The lot of the old item does not belong to the new one.
      _lotId = '';
      _lotLabel = '';
    });
  }

  Future<void> _chooseUnit() async {
    final chosen = await showSearchPicker(
      context,
      loader: () => widget.pickers.load(kCountUnitType),
      searcher: (q) => widget.pickers.search(kCountUnitType, q),
    );
    if (chosen == null || !mounted) return;
    setState(() {
      _unitId = chosen.id;
      _unitLabel = chosen.label;
    });
  }

  Future<void> _chooseLot() async {
    final chosen = await showSearchPicker(
      context,
      loader: () => widget.pickers.load(
        kCountLotType,
        itemId: _itemId.isEmpty ? null : _itemId,
      ),
      searcher: (q) => widget.pickers.search(
        kCountLotType,
        q,
        itemId: _itemId.isEmpty ? null : _itemId,
      ),
    );
    if (chosen == null || !mounted) return;
    setState(() {
      _lotId = chosen.id;
      _lotLabel = chosen.label;
    });
  }

  Widget _picker(
    String key,
    String labelKey,
    String label,
    VoidCallback onChoose,
  ) => Row(
    children: [
      Expanded(
        child: Text(
          key: Key(key),
          '${tr(labelKey)}: ${label.isEmpty ? tr('stock.surplus.notChosen') : label}',
        ),
      ),
      TextButton(
        key: Key('$key-choose'),
        onPressed: onChoose,
        child: Text(tr('stock.surplus.choose')),
      ),
    ],
  );

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      key: const Key('stock-surplus-sheet'),
      title: Text(tr('stock.surplus.title')),
      content: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            // The refusal that opened the form is on the screen behind it:
            // the form carries the sentence as its first line (REQ-745 AC4).
            if (widget.refusalKey != null)
              Text(
                key: const Key('stock-surplus-refusal'),
                tr(widget.refusalKey!),
              ),
            if (widget.draft.codeNotUsable)
              Text(
                key: const Key('stock-surplus-code-not-usable'),
                tr('stock.surplus.codeNotUsable'),
              ),
            _picker(
              'stock-surplus-item',
              'stock.surplus.item',
              _itemLabel,
              () => unawaited(_chooseItem()),
            ),
            _picker(
              'stock-surplus-unit',
              'stock.surplus.unit',
              _unitLabel,
              () => unawaited(_chooseUnit()),
            ),
            _picker(
              'stock-surplus-lot',
              'stock.surplus.lot',
              _lotLabel,
              () => unawaited(_chooseLot()),
            ),
            TextField(
              key: const Key('stock-surplus-qty'),
              controller: _qty,
              onChanged: (_) => setState(() {}),
              decoration: InputDecoration(
                labelText: tr('stock.surplus.quantity'),
              ),
            ),
            if (!isUuidText(widget.draft.locationId))
              Text(tr('stock.surplus.invalidId')),
          ],
        ),
      ),
      actions: [
        TextButton(
          key: const Key('stock-surplus-cancel'),
          onPressed: () => Navigator.of(context).pop(),
          child: Text(tr('stock.doc.cancel')),
        ),
        TextButton(
          key: const Key('stock-surplus-save'),
          onPressed: _valid
              ? () => Navigator.of(context).pop(
                  SurplusResult(
                    locationId: widget.draft.locationId,
                    catalogItemId: _itemId,
                    unitRef: _unitId,
                    catalogLotId: _lotId,
                    quantity: _qty.text,
                  ),
                )
              : null,
          child: Text(tr('stock.surplus.save')),
        ),
      ],
    );
  }
}
