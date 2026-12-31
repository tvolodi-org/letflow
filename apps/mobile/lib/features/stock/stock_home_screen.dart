import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

import '../../i18n/i18n.dart';
import 'documents/document_form_screen.dart'
    show kStockDocumentsPath, kindTitleKey;
import 'documents/document_kinds.dart';
import 'stock_bars.dart';

/// Home of the `stock` module: entries to the counts and the movement drafts.
class StockHomeScreen extends StatelessWidget {
  const StockHomeScreen({super.key});

  @override
  Widget build(BuildContext context) {
    return StockScaffold(
      screenKey: const Key('stock-home-screen'),
      title: tr('stock.home.title'),
      fallback: '/',
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          ListTile(
            key: const Key('stock-home-counts'),
            title: Text(tr('stock.counts.title')),
            trailing: const Icon(Icons.chevron_right),
            onTap: () => context.go('/stock/counts'),
          ),
          ListTile(
            key: const Key('stock-home-documents-entry'),
            title: Text(tr('stock.home.documents')),
            trailing: const Icon(Icons.chevron_right),
            onTap: () => context.push(kStockDocumentsPath),
          ),
          for (final k in DocKind.values)
            ListTile(
              key: Key('stock-home-new-${k.wire}'),
              leading: const Icon(Icons.add),
              title: Text(
                tr(
                  'stock.home.newKind',
                ).replaceAll('{kind}', tr(kindTitleKey(k))),
              ),
              // Pushed above the home page: back returns here (T-4054).
              onTap: () => context.push('$kStockDocumentsPath/new/${k.wire}'),
            ),
          Padding(
            key: const Key('stock-home-empty'),
            padding: const EdgeInsets.only(top: 16),
            child: Text(tr('stock.home.empty'), textAlign: TextAlign.center),
          ),
          const Divider(),
          const StockTools(),
        ],
      ),
    );
  }
}
