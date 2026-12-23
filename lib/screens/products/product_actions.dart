import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';
import 'package:qr_flutter/qr_flutter.dart';
import '../../l10n/app_localizations.dart';
import '../../models/product.dart';
import '../../providers/inventory/product_provider.dart';
import '../../providers/stock/stock_history_provider.dart';
import '../../utils/app_theme.dart';
import '../../utils/constants.dart';
import '../../widgets/data_rows.dart';
import '../../widgets/ui.dart';

/// Listede uzun basınca açılan işlemler.
Future<void> showProductActions(BuildContext context, Product product) async {
  Widget tile(IconData icon, String label, VoidCallback action, {bool danger = false}) =>
      Builder(
        builder: (ctx) => ListTile(
          leading: Icon(icon, color: danger ? ctx.c.danger : null),
          title: Text(label),
          textColor: danger ? ctx.c.danger : null,
          onTap: () {
            Navigator.pop(ctx);
            action();
          },
        ),
      );
  await showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    builder: (ctx) => SafeArea(
      child: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(Gap.l, 0, Gap.l, Gap.s),
              child: Text(product.name, style: ctx.t.titleLarge),
            ),
            tile(
              Icons.south_west,
              context.tr('stock_in'),
              () => openStockEntry(
                context,
                AppConstants.stockTypeIn,
                product.id,
              ),
            ),
            tile(
              Icons.north_east,
              context.tr('stock_out'),
              () => openStockEntry(
                context,
                AppConstants.stockTypeOut,
                product.id,
              ),
            ),
            tile(
              Icons.edit_outlined,
              context.tr('edit'),
              () => Navigator.pushNamed(
                context,
                AppConstants.routeProductEdit,
                arguments: {'productId': product.id},
              ),
            ),
            if (product.barcode != null)
              tile(
                Icons.qr_code,
                context.tr('show_code'),
                () => showProductCode(context, product),
              ),
            tile(
              Icons.delete_outline,
              context.tr('delete'),
              () => deleteProduct(context, product),
              danger: true,
            ),
          ],
        ),
      ),
    ),
  );
}

/// Silindiyse true döner.
Future<bool> deleteProduct(BuildContext context, Product product) async {
  final ok = await confirm(
    context,
    title: context.tr('delete_product'),
    message: '${product.name}: ${context.tr('delete_product_detail')}',
    action: context.tr('delete'),
  );
  if (!ok || !context.mounted) return false;
  final history = context.read<StockHistoryProvider>();
  await context.read<ProductProvider>().deleteProduct(product.id!);
  await history.loadHistory();
  if (context.mounted) showMessage(context, context.tr('product_deleted'));
  return true;
}

void showProductCode(BuildContext context, Product product) =>
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      builder: (ctx) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(Gap.xl, 0, Gap.xl, Gap.xl),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                product.name,
                textAlign: TextAlign.center,
                style: ctx.t.titleLarge,
              ),
              const SizedBox(height: Gap.xl),
              // Koyu temada da okunabilsin diye zemin her zaman beyazdır.
              Container(
                padding: const EdgeInsets.all(Gap.l),
                decoration: BoxDecoration(
                  color: Colors.white,
                  borderRadius: BorderRadius.circular(Radii.control),
                  border: Border.all(color: ctx.c.line),
                ),
                child: QrImageView(
                  data: product.barcode!,
                  size: 200,
                  padding: EdgeInsets.zero,
                ),
              ),
              const SizedBox(height: Gap.l),
              Text(
                product.barcode!,
                style: ctx.t.titleMedium!.copyWith(fontFeatures: tabular),
              ),
              const SizedBox(height: Gap.s),
              TextButton.icon(
                onPressed: () {
                  Clipboard.setData(ClipboardData(text: product.barcode!));
                  Navigator.pop(ctx);
                  showMessage(context, context.tr('barcode_copied'));
                },
                icon: const Icon(Icons.copy, size: 18),
                label: Text(context.tr('copy_barcode')),
              ),
            ],
          ),
        ),
      ),
    );
