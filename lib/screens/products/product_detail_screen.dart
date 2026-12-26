import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import '../../l10n/app_localizations.dart';
import '../../models/price_history.dart';
import '../../models/product.dart';
import '../../providers/inventory/brand_provider.dart';
import '../../providers/inventory/category_provider.dart';
import '../../providers/inventory/product_provider.dart';
import '../../providers/settings_provider.dart';
import '../../services/inventory_repository.dart';
import '../../providers/stock/stock_history_provider.dart';
import '../../utils/app_theme.dart';
import '../../utils/constants.dart';
import '../../utils/formatters.dart';
import '../../utils/stock_stats.dart';
import '../../widgets/data_rows.dart';
import '../../widgets/motion.dart';
import '../../widgets/ui.dart';
import '../../widgets/press_button.dart';
import 'product_actions.dart';

class ProductDetailScreen extends StatelessWidget {
  final int productId;
  const ProductDetailScreen({super.key, required this.productId});

  @override
  Widget build(BuildContext context) {
    final product = context.watch<ProductProvider>().findById(productId);
    context.watch<CategoryProvider>();
    context.watch<BrandProvider>();
    final general = context.watch<SettingsProvider>().lowStockThreshold;
    final history = context
        .watch<StockHistoryProvider>()
        .history
        .where((h) => h.productId == productId)
        .toList();

    if (product == null) {
      return Scaffold(
        appBar: AppBar(),
        body: EmptyState(
          icon: Icons.inventory_2_outlined,
          title: context.tr('product_not_found'),
        ),
      );
    }

    final threshold = thresholdOf(product, general);
    return Scaffold(
      appBar: AppBar(
        actions: [
          IconButton(
            tooltip: context.tr('edit'),
            onPressed: () => Navigator.pushNamed(
              context,
              AppConstants.routeProductEdit,
              arguments: {'productId': product.id},
            ),
            icon: const Icon(Icons.edit_outlined),
          ),
          PopupMenuButton<String>(
            tooltip: context.tr('more'),
            onSelected: (_) async {
              final nav = Navigator.of(context);
              if (await deleteProduct(context, product)) nav.pop();
            },
            itemBuilder: (ctx) => [
              PopupMenuItem(
                value: 'delete',
                child: Text(
                  ctx.tr('delete_product'),
                  style: TextStyle(color: ctx.c.danger),
                ),
              ),
            ],
          ),
          const SizedBox(width: Gap.xs),
        ],
      ),
      bottomNavigationBar: DecoratedBox(
        decoration: BoxDecoration(
          color: context.c.surface,
          border: Border(top: BorderSide(color: context.c.line)),
        ),
        child: SafeArea(
          minimum: const EdgeInsets.all(Gap.m),
          child: Row(
            children: [
              Expanded(
                child: PressButton.stockOut(
                  context,
                  onPressed: product.stock <= 0
                      ? null
                      : () => openStockEntry(
                            context,
                            AppConstants.stockTypeOut,
                            product.id,
                          ),
                  label: context.tr('stock_out'),
                ),
              ),
              const SizedBox(width: Gap.s),
              Expanded(
                child: PressButton.stockIn(
                  onPressed: () => openStockEntry(
                    context,
                    AppConstants.stockTypeIn,
                    product.id,
                  ),
                  label: context.tr('stock_in'),
                ),
              ),
            ],
          ),
        ),
      ),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(Gap.l, 0, Gap.l, Gap.xl),
        children: [
          Row(
            children: [
              ProductThumb(product, size: 72, hero: true),
              const SizedBox(width: Gap.l),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Semantics(
                      header: true,
                      child:
                          Text(product.name, style: context.t.headlineSmall),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      productMeta(context, product),
                      style: context.t.bodySmall,
                    ),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: Gap.l),
          _StockPanel(product, stockLevel(product.stock, threshold), threshold),
          const SizedBox(height: Gap.m),
          _PricePanel(product),
          SectionTitle(context.tr('product_info')),
          Panel.rows([
            if (product.barcode != null)
              _InfoRow(
                context.tr('barcode'),
                product.barcode!,
                icon: Icons.qr_code,
                onTap: () => showProductCode(context, product),
              ),
            _InfoRow(
              context.tr('created_at'),
              context.dateTime(product.createdAt),
            ),
            _InfoRow(
              context.tr('updated_at'),
              context.dateTime(product.updatedAt),
            ),
            if (product.description?.isNotEmpty ?? false)
              Padding(
                padding: const EdgeInsets.all(Gap.l),
                child: Text(product.description!, style: context.t.bodyMedium),
              ),
          ]),
          SectionTitle(
            context.tr('stock_history'),
            action: history.length > 5 ? context.tr('see_all') : null,
            onAction: () => Navigator.pushNamed(
              context,
              AppConstants.routeStockHistory,
              arguments: {'productId': product.id},
            ),
          ),
          if (history.isEmpty)
            Text(context.tr('no_stock_history'), style: context.t.bodySmall)
          else
            Panel.rows(
              [
                for (final h in history.take(5))
                  MovementRow(h, product: product, showProduct: false),
              ],
              indent: 52,
            ),
          _PriceChanges(product),
        ],
      ),
    );
  }
}

class _StockPanel extends StatelessWidget {
  final Product product;
  final StockLevel level;
  final int threshold;
  const _StockPanel(this.product, this.level, this.threshold);

  @override
  Widget build(BuildContext context) => Panel(
        padding: const EdgeInsets.all(Gap.l),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.end,
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    context.tr('current_stock'),
                    style: context.t.bodySmall,
                  ),
                  const SizedBox(height: Gap.xs),
                  ValueMotion(
                    value: product.stock,
                    builder: (context, v) => Text.rich(
                      TextSpan(
                        text: context.number(v.round()),
                        style: context.t.displaySmall!
                            .copyWith(fontFeatures: tabular),
                        children: [
                          TextSpan(
                            text: ' ${context.tr('piece')}',
                            style: context.t.bodyLarge!
                                .copyWith(color: context.c.inkMuted),
                          ),
                        ],
                      ),
                    ),
                  ),
                ],
              ),
            ),
            Column(
              crossAxisAlignment: CrossAxisAlignment.end,
              children: [
                StockLevelTag(level),
                const SizedBox(height: 6),
                Text(
                  '${context.tr('threshold')}: $threshold',
                  style: context.t.bodySmall,
                ),
              ],
            ),
          ],
        ),
      );
}

class _PricePanel extends StatelessWidget {
  final Product product;
  const _PricePanel(this.product);

  @override
  Widget build(BuildContext context) {
    final margin = profitMargin(product.purchasePrice, product.salePrice);
    Widget cell(String label, String value, {Color? color}) => Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(label, style: context.t.bodySmall),
              const SizedBox(height: 2),
              FittedBox(
                fit: BoxFit.scaleDown,
                child: Text(
                  value,
                  style: context.t.titleMedium!.copyWith(
                    color: color,
                    fontWeight: FontWeight.w600,
                    fontFeatures: tabular,
                  ),
                ),
              ),
            ],
          ),
        );
    return Panel(
      padding: const EdgeInsets.all(Gap.l),
      child: Column(
        children: [
          Row(
            children: [
              cell(
                context.tr('purchase_price'),
                context.money(product.purchasePrice),
              ),
              cell(context.tr('sale_price'), context.money(product.salePrice)),
            ],
          ),
          const SizedBox(height: Gap.l),
          Row(
            children: [
              cell(
                context.tr('profit_margin'),
                margin == null ? '–' : context.percent(margin),
                color: margin != null && margin < 0 ? context.c.danger : null,
              ),
              cell(
                context.tr('stock_value'),
                context.money(product.stock * product.purchasePrice),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _InfoRow extends StatelessWidget {
  final String label, value;
  final IconData? icon;
  final VoidCallback? onTap;
  const _InfoRow(this.label, this.value, {this.icon, this.onTap});

  @override
  Widget build(BuildContext context) => InkWell(
        onTap: onTap,
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 48),
          child: Padding(
            padding: const EdgeInsets.symmetric(
              horizontal: Gap.l,
              vertical: Gap.s,
            ),
            child: Row(
              children: [
                Text(
                  label,
                  style: context.t.bodyMedium!
                      .copyWith(color: context.c.inkMuted),
                ),
                const SizedBox(width: Gap.l),
                Expanded(
                  child: Text(
                    value,
                    textAlign: TextAlign.end,
                    style:
                        context.t.bodyMedium!.copyWith(fontFeatures: tabular),
                  ),
                ),
                if (icon != null) ...[
                  const SizedBox(width: Gap.s),
                  Icon(icon, size: 20, color: context.c.brand),
                ],
              ],
            ),
          ),
        ),
      );
}

/// Ürün düzenlenirken kaydedilen fiyat değişiklikleri.
class _PriceChanges extends StatefulWidget {
  final Product product;
  const _PriceChanges(this.product);

  @override
  State<_PriceChanges> createState() => _PriceChangesState();
}

class _PriceChangesState extends State<_PriceChanges> {
  late Future<List<PriceHistory>> _future = _load();

  Future<List<PriceHistory>> _load() => context
      .read<InventoryRepository>()
      .priceHistory(widget.product.id!);

  @override
  void didUpdateWidget(_PriceChanges old) {
    super.didUpdateWidget(old);
    if (old.product.updatedAt != widget.product.updatedAt) _future = _load();
  }

  @override
  Widget build(BuildContext context) => FutureBuilder(
        future: _future,
        builder: (context, snapshot) {
          final changes = snapshot.data ?? const <PriceHistory>[];
          if (changes.isEmpty) return const SizedBox.shrink();
          Widget line(String label, double? from, double? to) => Text(
                '$label  ${context.money(from ?? 0)} → ${context.money(to ?? 0)}',
                style: context.t.bodyMedium!.copyWith(fontFeatures: tabular),
              );
          return Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              SectionTitle(context.tr('price_history')),
              Panel.rows([
                for (final p in changes.take(5))
                  Padding(
                    padding: const EdgeInsets.symmetric(
                      horizontal: Gap.l,
                      vertical: Gap.m,
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        if (p.oldPurchasePrice != p.newPurchasePrice)
                          line(
                            context.tr('purchase_short'),
                            p.oldPurchasePrice,
                            p.newPurchasePrice,
                          ),
                        if (p.oldSalePrice != p.newSalePrice)
                          line(
                            context.tr('sale_short'),
                            p.oldSalePrice,
                            p.newSalePrice,
                          ),
                        Text(
                          context.dateTime(p.date),
                          style: context.t.bodySmall,
                        ),
                      ],
                    ),
                  ),
              ]),
            ],
          );
        },
      );
}
