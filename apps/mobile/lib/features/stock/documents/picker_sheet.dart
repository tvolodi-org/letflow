import 'dart:async';

import 'package:flutter/material.dart';

import '../../../i18n/i18n.dart';
import '../../../shared/sheet_back_guard.dart';
import 'document_form_controller.dart';
import 'document_pickers.dart';

/// A bottom sheet listing the options of one entity type (first 200 active
/// records, the search asks the server); resolves to the chosen option or null.
Future<PickerOption?> showEntityPicker(
  BuildContext context,
  DocFormController controller,
  String entity, {
  String? itemId,
}) {
  return showBackClosableSheet<PickerOption>(
    context,
    isScrollControlled: true,
    builder: (_) => _PickerBody(
      loader: () => controller.options(entity, itemId: itemId),
      searcher: (q) => controller.searchOptions(entity, q, itemId: itemId),
    ),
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
  const _PickerBody({required this.loader, this.searcher});

  final Future<List<PickerOption>> Function() loader;

  /// Asks the server; null for a fixed list (filtered locally).
  final Future<List<PickerOption>> Function(String query)? searcher;

  @override
  State<_PickerBody> createState() => _PickerBodyState();
}

class _PickerBodyState extends State<_PickerBody> {
  late final Future<List<PickerOption>> _future = widget.loader();
  String _query = '';
  List<PickerOption>? _remote;
  Timer? _debounce;

  @override
  void dispose() {
    _debounce?.cancel();
    super.dispose();
  }

  void _onQuery(String v) {
    setState(() => _query = v);
    _debounce?.cancel();
    final search = widget.searcher;
    if (search == null || v.trim().isEmpty) {
      setState(() => _remote = null);
      return;
    }
    _debounce = Timer(const Duration(milliseconds: 300), () async {
      final found = await search(v);
      if (mounted && _query == v) setState(() => _remote = found);
    });
  }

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
          final shown = _remote ?? filterOptions(options, _query);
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
                  onChanged: _onQuery,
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
