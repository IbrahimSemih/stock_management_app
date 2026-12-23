import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import '../../l10n/app_localizations.dart';
import '../../providers/inventory/product_provider.dart';
import '../../providers/settings_provider.dart';
import '../../utils/app_theme.dart';
import '../../utils/stock_stats.dart';
import '../../widgets/data_rows.dart';
import '../../widgets/ui.dart';

/// Tükenen ve eşiğin altına düşen ürünler.
class AlertsScreen extends StatelessWidget {
  const AlertsScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final low = productsNeedingStock(
      context.watch<ProductProvider>().products,
      context.watch<SettingsProvider>().lowStockThreshold,
    );
    final out = low.where((p) => p.stock <= 0).toList();
    final below = low.where((p) => p.stock > 0).toList();

    return Scaffold(
      appBar: AppBar(title: Text(context.tr('low_stock_alerts'))),
      body: low.isEmpty
          ? EmptyState(
              icon: Icons.check_circle_outline,
              title: context.tr('all_stocked'),
              message: context.tr('all_stocked_desc'),
            )
          : ListView(
              padding: const EdgeInsets.fromLTRB(Gap.l, 0, Gap.l, Gap.xxl),
              children: [
                if (out.isNotEmpty) ...[
                  SectionTitle('${context.tr('out_of_stock')} (${out.length})'),
                  Panel.rows(
                    [for (final p in out) RestockRow(p)],
                    indent: 72,
                  ),
                ],
                if (below.isNotEmpty) ...[
                  SectionTitle(
                    '${context.tr('below_threshold')} (${below.length})',
                  ),
                  Panel.rows(
                    [for (final p in below) RestockRow(p)],
                    indent: 72,
                  ),
                ],
              ],
            ),
    );
  }
}
