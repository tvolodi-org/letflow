import 'package:flutter/material.dart';

import '../../../i18n/i18n.dart';
import '../../../shared/sheet_back_guard.dart';
import 'document_form_controller.dart';
import 'document_pickers.dart';

/// A bottom sheet listing the options of one entity type (first 200 active
/// records); resolves to the chosen option or null.
Future<PickerOption?> showEntityPicker(
  BuildContext context,
  DocFormController controller,
  String entity, {
  String? itemId,
}) {
  return showBackClosableSheet<PickerOption>(
    context,
    isScrollControlled: true,
    builder: (_) =>
        _PickerBody(loader: () => controller.options(entity, itemId: itemId)),
  );
}

/// A fixed option list (the write-off reasons).
Future<PickerOption?> showFixedPicker(
  BuildContext context,
  List<PickerOption> options,
) {
  return showBackClosableSheet<PickerOption>(
    context,
    builder: (_) => _PickerBody(loader: () async => options),
  );
}

class _PickerBody extends StatefulWidget {
  const _PickerBody({required this.loader});

  final Future<List<PickerOption>> Function() loader;

  @override
  State<_PickerBody> createState() => _PickerBodyState();
}

class _PickerBodyState extends State<_PickerBody> {
  late final Future<List<PickerOption>> _future = widget.loader();
  String _query = '';

  @override
  Widget build(BuildContext context) {
    return SafeArea(
      child: FutureBuilder<List<PickerOption>>(
        future: _future,
        builder: (context, snapshot) {
          if (!snapshot.hasData) {
            return const SizedBox(
              height: 120,
              child: Center(child: CircularProgressIndicator()),
            );
          }
          final options = snapshot.data!;
          if (options.isEmpty) {
            return SizedBox(
              height: 120,
              child: Center(
                key: const Key('stock-doc-picker-empty'),
                child: Text(tr('stock.doc.pick.empty')),
              ),
            );
          }
          final shown = filterOptions(options, _query);
          return ListView(
            shrinkWrap: true,
            children: [
              Padding(
                padding: const EdgeInsets.all(8),
                child: TextField(
                  key: const Key('stock-doc-picker-search'),
                  decoration: InputDecoration(
                    prefixIcon: const Icon(Icons.search),
                    hintText: tr('stock.doc.pick.search'),
                  ),
                  onChanged: (v) => setState(() => _query = v),
                ),
              ),
              if (shown.isEmpty)
                Padding(
                  padding: const EdgeInsets.all(16),
                  child: Center(
                    key: const Key('stock-doc-picker-nomatch'),
                    child: Text(tr('stock.doc.pick.nomatch')),
                  ),
                ),
              for (final o in shown)
                ListTile(
                  key: Key('stock-doc-option-${o.id}'),
                  title: Text(o.label),
                  onTap: () => Navigator.of(context).pop(o),
                ),
            ],
          );
        },
      ),
    );
  }
}
