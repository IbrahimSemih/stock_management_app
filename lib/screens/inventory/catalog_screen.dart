import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import '../../l10n/app_localizations.dart';
import '../../models/brand.dart';
import '../../models/category.dart';
import '../../providers/inventory/brand_provider.dart';
import '../../providers/inventory/category_provider.dart';
import '../../providers/inventory/product_provider.dart';
import '../../utils/app_theme.dart';
import '../../utils/stock_stats.dart';
import '../../widgets/ui.dart';

/// Kategoriler ve markalar tek ekranda, iki sekmede yönetilir.
class CatalogScreen extends StatelessWidget {
  final bool showBrands;
  const CatalogScreen({super.key, this.showBrands = false});

  @override
  Widget build(BuildContext context) {
    final categories = context.watch<CategoryProvider>();
    final brands = context.watch<BrandProvider>();
    final products = context.watch<ProductProvider>().products;

    return DefaultTabController(
      length: 2,
      initialIndex: showBrands ? 1 : 0,
      child: Scaffold(
        appBar: AppBar(
          title: Text(context.tr('categories_and_brands')),
          bottom: TabBar(
            indicatorSize: TabBarIndicatorSize.tab,
            tabs: [
              Tab(text: context.tr('categories')),
              Tab(text: context.tr('brands')),
            ],
          ),
        ),
        body: TabBarView(
          children: [
            _NameList(
              kind: 'category',
              items: [
                for (final c in categories.categories)
                  (
                    id: c.id!,
                    name: c.name,
                    count: products.where((p) => p.categoryId == c.id).length,
                  ),
              ],
              onSave: (id, name) => id == null
                  ? categories.addCategory(Category(name: name))
                  : categories.updateCategory(Category(id: id, name: name)),
              onDelete: categories.deleteCategory,
            ),
            _NameList(
              kind: 'brand',
              items: [
                for (final b in brands.brands)
                  (
                    id: b.id!,
                    name: b.name,
                    count: products.where((p) => p.brandId == b.id).length,
                  ),
              ],
              onSave: (id, name) => id == null
                  ? brands.addBrand(Brand(name: name))
                  : brands.updateBrand(Brand(id: id, name: name)),
              onDelete: brands.deleteBrand,
              // Kullanımdaki marka sağlayıcı tarafından silinmez.
              lockUsed: true,
            ),
          ],
        ),
      ),
    );
  }
}

typedef _Item = ({int id, String name, int count});

class _NameList extends StatelessWidget {
  /// Çeviri anahtarlarının kökü: 'category' ya da 'brand'.
  final String kind;
  final List<_Item> items;
  final Future<void> Function(int? id, String name) onSave;
  final Future<void> Function(int id) onDelete;
  final bool lockUsed;

  const _NameList({
    required this.kind,
    required this.items,
    required this.onSave,
    required this.onDelete,
    this.lockUsed = false,
  });

  Future<void> _edit(BuildContext context, [_Item? item]) async {
    final name = await promptText(
      context,
      title: context.tr(item == null ? 'add_$kind' : 'edit_$kind'),
      label: context.tr('${kind}_name'),
      action: context.tr(item == null ? 'add' : 'save'),
      initial: item?.name ?? '',
    );
    if (name == null || !context.mounted) return;
    final taken = items.any(
      (i) => i.id != item?.id && sameName(i.name, name),
    );
    if (taken) {
      return showMessage(context, context.tr('name_in_use'), error: true);
    }
    try {
      await onSave(item?.id, name);
    } catch (e) {
      debugPrint('Catalog save error: $e');
      if (context.mounted) {
        showMessage(context, context.tr('save_failed'), error: true);
      }
    }
  }

  Future<void> _delete(BuildContext context, _Item item) async {
    if (lockUsed && item.count > 0) {
      return showMessage(context, context.tr('brand_in_use'), error: true);
    }
    final ok = await confirm(
      context,
      title: context.tr('delete_$kind'),
      message: context.tr('delete_${kind}_confirm'),
      action: context.tr('delete'),
    );
    if (!ok) return;
    try {
      await onDelete(item.id);
    } catch (e) {
      debugPrint('Catalog delete error: $e');
      if (context.mounted) {
        showMessage(context, context.tr('error_generic'), error: true);
      }
      return;
    }
    if (context.mounted) showMessage(context, context.tr('${kind}_deleted'));
  }

  @override
  Widget build(BuildContext context) {
    if (items.isEmpty) {
      return EmptyState(
        icon: Icons.folder_outlined,
        title: context.tr(kind == 'brand' ? 'no_brands' : 'no_categories'),
        message: context.tr('${kind}_hint'),
        action: context.tr('add_$kind'),
        onAction: () => _edit(context),
      );
    }
    return ListView(
      padding: const EdgeInsets.fromLTRB(Gap.l, Gap.l, Gap.l, Gap.xxl),
      children: [
        Panel.rows([
          for (final item in items)
            InkWell(
              onTap: () => _edit(context, item),
              child: Padding(
                padding: const EdgeInsets.fromLTRB(Gap.l, Gap.xs, Gap.xs, Gap.xs),
                child: Row(
                  children: [
                    Expanded(
                      child: Text(item.name, style: context.t.titleMedium),
                    ),
                    Text(
                      '${item.count} ${context.tr('product_count_unit')}',
                      style: context.t.bodySmall,
                    ),
                    IconButton(
                      tooltip: context.tr('delete'),
                      onPressed: () => _delete(context, item),
                      icon: Icon(
                        Icons.delete_outline,
                        size: 20,
                        color: context.c.inkMuted,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ActionRow(
            icon: Icons.add,
            title: context.tr('add_$kind'),
            trailing: const SizedBox.shrink(),
            onTap: () => _edit(context),
          ),
        ]),
      ],
    );
  }
}
