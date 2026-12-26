import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import '../l10n/app_localizations.dart';
import '../models/product.dart';
import '../models/stock_history.dart';
import '../providers/inventory/product_provider.dart';
import '../providers/stock/stock_history_provider.dart';
import '../services/crash_reports.dart';
import '../utils/app_theme.dart';
import '../utils/constants.dart';
import '../utils/formatters.dart';
import 'data_rows.dart';
import 'ui.dart';

/// Hareketin ayrıntıları; buradan geri alınabilir.
Future<void> showMovement(
  BuildContext context,
  StockHistory movement, {
  Product? product,
  bool linkProduct = true,
}) async {
  final active = product != null && !product.isDeleted;
  final choice = await showModalBottomSheet<String>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    builder: (_) => _MovementSheet(
      movement,
      product: product,
      canOpen: active && linkProduct,
      canUndo: active,
    ),
  );
  if (!context.mounted) return;
  if (choice == 'open') openProduct(context, product!.id);
  if (choice != 'undo') return;
  final ok = await confirm(
    context,
    title: context.tr('undo_movement'),
    message: context.tr('undo_movement_confirm'),
    action: context.tr('undo'),
  );
  if (ok && context.mounted) await movementUndo(context, movement.id!)();
}

/// Hareketi geri alan işlem. Sayfa kapandıktan sonra da çalışsın diye gereken
/// her şeyi baştan alır.
Future<void> Function() movementUndo(BuildContext context, int movementId) {
  final messenger = ScaffoldMessenger.of(context);
  final products = context.read<ProductProvider>();
  final history = context.read<StockHistoryProvider>();
  final l10n = context.l10n;
  return () async {
    try {
      final done = await products.undoMovement(movementId);
      if (done) history.remove(movementId);
      showMessageOn(
        messenger,
        l10n.tr(done ? 'movement_undone' : 'undo_not_enough_stock'),
        error: !done,
      );
    } catch (e, st) {
      CrashReports.record(e, st);
      showMessageOn(messenger, l10n.tr('undo_failed'), error: true);
    }
  };
}

class _MovementSheet extends StatelessWidget {
  final StockHistory movement;
  final Product? product;
  final bool canOpen, canUndo;
  const _MovementSheet(
    this.movement, {
    required this.product,
    required this.canOpen,
    required this.canUndo,
  });

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    final isIn = movement.type == AppConstants.stockTypeIn;
    final note = movement.note?.trim() ?? '';
    final reason = movement.reason;
    return SafeArea(
      child: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(Gap.l, 0, Gap.l, Gap.m),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    movementProductName(context, product),
                    style: context.t.titleLarge,
                  ),
                  const SizedBox(height: Gap.xs),
                  Text(
                    '${context.tr(isIn ? 'stock_in' : 'stock_out')} '
                    '${isIn ? '+' : '−'}${context.number(movement.amount)} '
                    '${context.tr('piece')}',
                    style: context.t.titleMedium!.copyWith(
                      color: isIn ? c.stockIn : c.stockOut,
                      fontFeatures: tabular,
                    ),
                  ),
                  const SizedBox(height: Gap.m),
                  for (final (label, value) in [
                    (context.tr('date'), context.dateTime(movement.date)),
                    if (reason != null)
                      (context.tr('reason'), context.tr(reason.labelKey)),
                    if (note.isNotEmpty) (context.tr('note'), note),
                  ])
                    Padding(
                      padding: const EdgeInsets.only(bottom: Gap.xs),
                      child: Text.rich(
                        TextSpan(
                          text: '$label: ',
                          style: TextStyle(color: c.inkMuted),
                          children: [
                            TextSpan(
                              text: value,
                              style: TextStyle(color: c.ink),
                            ),
                          ],
                        ),
                        style: context.t.bodyMedium,
                      ),
                    ),
                ],
              ),
            ),
            if (canOpen || canUndo) const Divider(),
            if (canOpen)
              ActionRow(
                icon: Icons.inventory_2_outlined,
                title: context.tr('open_product'),
                onTap: () => Navigator.pop(context, 'open'),
              ),
            if (canUndo)
              ActionRow(
                icon: Icons.undo,
                title: context.tr('undo_movement'),
                subtitle: context.tr('undo_movement_desc'),
                destructive: true,
                onTap: () => Navigator.pop(context, 'undo'),
              ),
          ],
        ),
      ),
    );
  }
}
