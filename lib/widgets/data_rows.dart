import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import '../l10n/app_localizations.dart';
import '../models/product.dart';
import '../models/stock_history.dart';
import '../providers/inventory/brand_provider.dart';
import '../providers/inventory/category_provider.dart';
import '../providers/settings_provider.dart';
import '../utils/app_theme.dart';
import '../utils/constants.dart';
import '../utils/formatters.dart';
import '../utils/stock_stats.dart';
import 'movement_sheet.dart';
import 'ui.dart';

/// "Elektronik · Nova · NV-210"
String productMeta(BuildContext context, Product p) {
  final category = context
      .read<CategoryProvider>()
      .categories
      .where((c) => c.id == p.categoryId)
      .firstOrNull;
  final brand = context.read<BrandProvider>().findById(p.brandId);
  return [
    category?.name ?? context.tr('uncategorized'),
    if (brand != null) brand.name,
    if (p.model?.isNotEmpty ?? false) p.model!,
  ].join(' · ');
}

void openProduct(BuildContext context, int? id) => Navigator.pushNamed(
      context,
      AppConstants.routeProductDetail,
      arguments: {'productId': id},
    );

void openStockEntry(BuildContext context, String type, [int? productId]) =>
    Navigator.pushNamed(
      context,
      AppConstants.routeStockEntry,
      arguments: {'type': type, 'productId': productId},
    );

class ProductRow extends StatelessWidget {
  final Product product;
  final VoidCallback? onTap;
  final VoidCallback? onLongPress;

  const ProductRow(this.product, {super.key, this.onTap, this.onLongPress});

  @override
  Widget build(BuildContext context) {
    final level = levelOf(
      product,
      context.watch<SettingsProvider>().lowStockThreshold,
    );
    return InkWell(
      onTap: onTap ?? () => openProduct(context, product.id),
      onLongPress: onLongPress,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: Gap.l, vertical: Gap.m),
        child: Row(
          children: [
            ProductThumb(product, hero: true),
            const SizedBox(width: Gap.m),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    product.name,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: context.t.titleMedium,
                  ),
                  Text(
                    productMeta(context, product),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: context.t.bodySmall,
                  ),
                  if (level != StockLevel.ok) ...[
                    const SizedBox(height: 6),
                    StockLevelTag(level),
                  ],
                ],
              ),
            ),
            const SizedBox(width: Gap.m),
            Column(
              crossAxisAlignment: CrossAxisAlignment.end,
              children: [
                Text(
                  '${context.number(product.stock)} ${context.tr('piece')}',
                  style:
                      context.t.titleSmall!.copyWith(fontFeatures: tabular),
                ),
                const SizedBox(height: 2),
                Text(
                  context.money(product.salePrice),
                  style: context.t.bodySmall!.copyWith(fontFeatures: tabular),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

/// Yeniden sipariş gerektiren ürün; doğrudan stok girişi yapılabilir.
class RestockRow extends StatelessWidget {
  final Product product;
  const RestockRow(this.product, {super.key});

  @override
  Widget build(BuildContext context) {
    final threshold = thresholdOf(
      product,
      context.watch<SettingsProvider>().lowStockThreshold,
    );
    final out = product.stock <= 0;
    return InkWell(
      onTap: () => openProduct(context, product.id),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(Gap.l, Gap.s, Gap.s, Gap.s),
        child: Row(
          children: [
            ProductThumb(product, hero: true),
            const SizedBox(width: Gap.m),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    product.name,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: context.t.titleMedium,
                  ),
                  Text(
                    out
                        ? context.tr('out_of_stock')
                        : '${product.stock} ${context.tr('piece')} · '
                            '${context.tr('threshold')} $threshold',
                    style: context.t.bodySmall!.copyWith(
                      color: out ? context.c.danger : context.c.stockOut,
                      fontWeight: FontWeight.w500,
                    ),
                  ),
                ],
              ),
            ),
            TextButton(
              onPressed: () => openStockEntry(
                context,
                AppConstants.stockTypeIn,
                product.id,
              ),
              child: Text(context.tr('restock')),
            ),
          ],
        ),
      ),
    );
  }
}

/// Hareketin nedeni ve kullanıcının notu; ikisi de yoksa null.
String? movementNote(BuildContext context, StockHistory h) {
  final note = h.note?.trim() ?? '';
  final parts = [
    if (h.reason != null) context.tr(h.reason!.labelKey),
    if (note.isNotEmpty) note,
  ];
  return parts.isEmpty ? null : parts.join(' – ');
}

/// Hareketin ürün adı; silinmiş ürün belirtilir.
String movementProductName(BuildContext context, Product? product) {
  if (product == null) return context.tr('deleted_product');
  return product.isDeleted
      ? '${product.name} (${context.tr('deleted_mark')})'
      : product.name;
}

class MovementRow extends StatelessWidget {
  final StockHistory movement;
  final Product? product;

  /// Ürün sayfasında ad yerine hareket türü gösterilir.
  final bool showProduct;

  /// Gün başlığı altında yalnızca saat yeterlidir.
  final bool timeOnly;

  const MovementRow(
    this.movement, {
    super.key,
    this.product,
    this.showProduct = true,
    this.timeOnly = false,
  });

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    final isIn = movement.type == AppConstants.stockTypeIn;
    final color = isIn ? c.stockIn : c.stockOut;
    final kind = context.tr(isIn ? 'stock_in' : 'stock_out');
    final note = movementNote(context, movement);
    final date = DateTime.tryParse(movement.date);
    final when = timeOnly && date != null
        ? context.clock(date)
        : context.dateTime(movement.date);

    return InkWell(
      onTap: () => showMovement(
        context,
        movement,
        product: product,
        linkProduct: showProduct,
      ),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: Gap.l, vertical: 10),
        child: Row(
          children: [
            Icon(
              isIn ? Icons.south_west : Icons.north_east,
              size: 20,
              color: color,
              semanticLabel: kind,
            ),
            const SizedBox(width: Gap.l),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    showProduct
                        ? movementProductName(context, product)
                        : note ?? kind,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: context.t.titleMedium,
                  ),
                  Text(
                    [when, if (showProduct) note ?? kind].join(' · '),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: context.t.bodySmall,
                  ),
                ],
              ),
            ),
            const SizedBox(width: Gap.m),
            Text(
              '${isIn ? '+' : '−'}${context.number(movement.amount)}',
              style: context.t.titleMedium!.copyWith(
                color: color,
                fontWeight: FontWeight.w600,
                fontFeatures: tabular,
              ),
            ),
          ],
        ),
      ),
    );
  }
}
