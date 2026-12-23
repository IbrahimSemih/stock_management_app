import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import '../../l10n/app_localizations.dart';
import '../../models/product.dart';
import '../../providers/inventory/category_provider.dart';
import '../../providers/inventory/product_provider.dart';
import '../../providers/settings_provider.dart';
import '../../providers/stock/stock_history_provider.dart';
import '../../utils/app_theme.dart';
import '../../utils/constants.dart';
import '../../utils/formatters.dart';
import '../../utils/session.dart';
import '../../utils/stock_stats.dart';
import '../../widgets/data_rows.dart';
import '../../widgets/main_navigation.dart';
import '../../widgets/motion.dart';
import '../../widgets/movement_chart.dart';
import '../../widgets/ui.dart';
import '../../widgets/press_button.dart';

class DashboardScreen extends StatelessWidget {
  const DashboardScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final settings = context.watch<SettingsProvider>();
    final products = context.watch<ProductProvider>();
    final history = context.watch<StockHistoryProvider>().history;
    context.watch<CategoryProvider>();
    final low = productsNeedingStock(
      products.products,
      settings.lowStockThreshold,
    );
    final now = DateTime.now();

    return Scaffold(
      appBar: AppBar(
        toolbarHeight: 64,
        title: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(context.tr('stock_overview')),
            Text(context.fullDate(now), style: context.t.bodySmall),
          ],
        ),
        actions: [
          IconButton(
            tooltip: context.tr('low_stock_alerts'),
            onPressed: () =>
                Navigator.pushNamed(context, AppConstants.routeAlerts),
            icon: Badge.count(
              count: low.length,
              isLabelVisible: settings.notificationsEnabled && low.isNotEmpty,
              backgroundColor: context.c.danger,
              textColor: Theme.of(context).colorScheme.onError,
              child: const Icon(Icons.notifications_outlined),
            ),
          ),
          IconButton(
            tooltip: context.tr('settings'),
            onPressed: () =>
                Navigator.pushNamed(context, AppConstants.routeSettings),
            icon: const Icon(Icons.settings_outlined),
          ),
          const SizedBox(width: Gap.xs),
        ],
      ),
      body: products.products.isEmpty
          ? products.isLoading
              ? const Center(child: CircularProgressIndicator())
              : EmptyState(
                  icon: Icons.inventory_2_outlined,
                  title: context.tr('no_products'),
                  message: context.tr('first_product_hint'),
                  action: context.tr('add_product'),
                  onAction: () => Navigator.pushNamed(
                    context,
                    AppConstants.routeProductEdit,
                  ),
                )
          : RefreshIndicator(
              onRefresh: () => loadAllData(context),
              child: ListView(
                physics: const AlwaysScrollableScrollPhysics(),
                padding: const EdgeInsets.fromLTRB(
                  Gap.l,
                  Gap.s,
                  Gap.l,
                  Gap.xxl,
                ),
                children: [
                  _ValuePanel(products.products),
                  const SizedBox(height: Gap.m),
                  const _Actions(),
                  if (low.isNotEmpty) ...[
                    SectionTitle(
                      '${context.tr('needs_restock')} (${low.length})',
                      action:
                          low.length > 3 ? context.tr('see_all') : null,
                      onAction: () => Navigator.pushNamed(
                        context,
                        AppConstants.routeAlerts,
                      ),
                    ),
                    Panel.rows(
                      [for (final p in low.take(3)) RestockRow(p)],
                      indent: 72,
                    ),
                  ],
                  SectionTitle(context.tr('last_7_days')),
                  Panel(
                    padding: const EdgeInsets.all(Gap.l),
                    child: MovementChart(
                      bucketMovements(
                        history,
                        DateTime(now.year, now.month, now.day - 6),
                        now,
                      ),
                    ),
                  ),
                  if (history.isNotEmpty) ...[
                    SectionTitle(
                      context.tr('recent_movements'),
                      action: context.tr('see_all'),
                      onAction: () =>
                          MainNavigation.goTo(context, AppTab.movements),
                    ),
                    Panel.rows(
                      [
                        for (final h in history.take(5))
                          MovementRow(
                            h,
                            product: products.findById(h.productId),
                          ),
                      ],
                      indent: 52,
                    ),
                  ],
                ],
              ),
            ),
    );
  }
}

class _ValuePanel extends StatelessWidget {
  final List<Product> products;
  const _ValuePanel(this.products);

  @override
  Widget build(BuildContext context) {
    final cost = stockCost(products);
    final units = products.fold<int>(0, (sum, p) => sum + p.stock);
    String count(num v) => context.number(v.round());

    Widget figure(String label, num value, String Function(num) format) => Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: context.t.bodySmall,
              ),
              const SizedBox(height: 2),
              FittedBox(
                fit: BoxFit.scaleDown,
                child: ValueMotion(
                  value: value,
                  builder: (context, v) => Text(
                    format(v),
                    style: context.t.titleMedium!.copyWith(
                      fontWeight: FontWeight.w600,
                      fontFeatures: tabular,
                    ),
                  ),
                ),
              ),
            ],
          ),
        );

    return Panel(
      padding: const EdgeInsets.all(Gap.l),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(context.tr('stock_value_cost'), style: context.t.bodySmall),
          const SizedBox(height: Gap.xs),
          FittedBox(
            fit: BoxFit.scaleDown,
            child: ValueMotion(
              value: cost,
              builder: (context, v) => Text(
                context.money(v, compact: true),
                style: context.t.displaySmall!.copyWith(fontFeatures: tabular),
              ),
            ),
          ),
          const SizedBox(height: Gap.l),
          const Divider(),
          const SizedBox(height: Gap.m),
          Row(
            children: [
              figure(context.tr('product'), products.length, count),
              figure(context.tr('total_units'), units, count),
              figure(
                context.tr('sale_value'),
                stockSaleValue(products),
                (v) => context.money(v.toDouble(), compact: true),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _Actions extends StatelessWidget {
  const _Actions();

  @override
  Widget build(BuildContext context) => Row(
        children: [
          Expanded(
            child: PressButton.stockIn(
              onPressed: () =>
                  openStockEntry(context, AppConstants.stockTypeIn),
              label: context.tr('stock_in'),
            ),
          ),
          const SizedBox(width: Gap.s),
          Expanded(
            child: PressButton.stockOut(
              context,
              onPressed: () =>
                  openStockEntry(context, AppConstants.stockTypeOut),
              label: context.tr('stock_out'),
            ),
          ),
          const SizedBox(width: Gap.s),
          PressButton.icon(
            tooltip: context.tr('scan_barcode'),
            icon: Icons.qr_code_scanner,
            onPressed: () =>
                Navigator.pushNamed(context, AppConstants.routeBarcodeScan),
          ),
        ],
      );
}
