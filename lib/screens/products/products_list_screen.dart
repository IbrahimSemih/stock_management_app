import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../../l10n/app_localizations.dart';
import '../../models/product.dart';
import '../../providers/inventory/brand_provider.dart';
import '../../providers/inventory/category_provider.dart';
import '../../providers/inventory/product_provider.dart';
import '../../providers/settings_provider.dart';
import '../../utils/app_theme.dart';
import '../../utils/constants.dart';
import '../../utils/formatters.dart';
import '../../utils/stock_stats.dart';
import '../../widgets/data_rows.dart';
import '../../widgets/motion.dart';
import '../../widgets/ui.dart';
import '../../widgets/press_button.dart';
import 'product_actions.dart';

enum _Sort { name, newest, stockLow, priceHigh }

class ProductsListScreen extends StatefulWidget {
  const ProductsListScreen({super.key});

  @override
  State<ProductsListScreen> createState() => _ProductsListScreenState();
}

class _ProductsListScreenState extends State<ProductsListScreen> {
  final _search = TextEditingController();
  StockLevel? _level;
  int? _categoryId;
  int? _brandId;
  _Sort _sort = _Sort.name;
  bool _grid = false;
  bool _showAdd = true;
  Object? _shown;

  @override
  void initState() {
    super.initState();
    SharedPreferences.getInstance().then((prefs) {
      if (!mounted) return;
      setState(
        () => _grid = prefs.getString(AppConstants.keyViewMode) == 'grid',
      );
    });
  }

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  Future<void> _toggleView() async {
    setState(() => _grid = !_grid);
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(AppConstants.keyViewMode, _grid ? 'grid' : 'list');
  }

  /// Aşağı kaydırırken ekleme düğmesi satırların üstünden çekilir.
  bool _onScroll(UserScrollNotification n) {
    final show = switch (n.direction) {
      ScrollDirection.reverse => false,
      ScrollDirection.forward => true,
      ScrollDirection.idle => _showAdd,
    };
    if (show != _showAdd) setState(() => _showAdd = show);
    return false;
  }

  bool get _filtered =>
      _search.text.isNotEmpty ||
      _level != null ||
      _categoryId != null ||
      _brandId != null;

  void _clearFilters() => setState(() {
        _search.clear();
        _level = null;
        _categoryId = null;
        _brandId = null;
      });

  List<Product> _visible(List<Product> all, int threshold) {
    final q = searchKey(_search.text.trim());
    final list = all
        .where(
          (p) =>
              (q.isEmpty ||
                  searchKey(p.name).contains(q) ||
                  searchKey(p.model ?? '').contains(q) ||
                  searchKey(p.barcode ?? '').contains(q)) &&
              (_level == null || levelOf(p, threshold) == _level) &&
              (_categoryId == null || p.categoryId == _categoryId) &&
              (_brandId == null || p.brandId == _brandId),
        )
        .toList();
    switch (_sort) {
      case _Sort.name:
        break; // Sağlayıcı ada göre sıralı verir.
      case _Sort.newest:
        list.sort((a, b) => b.createdAt.compareTo(a.createdAt));
      case _Sort.stockLow:
        list.sort((a, b) => a.stock.compareTo(b.stock));
      case _Sort.priceHigh:
        list.sort((a, b) => b.salePrice.compareTo(a.salePrice));
    }
    return list;
  }

  Future<void> _pickSort() async {
    final picked = await chooseOne<_Sort>(
      context,
      title: context.tr('sort_by'),
      selected: _sort,
      options: [
        (value: _Sort.name, label: context.tr('sort_name_az'), detail: null),
        (value: _Sort.newest, label: context.tr('sort_newest'), detail: null),
        (
          value: _Sort.stockLow,
          label: context.tr('sort_stock_low'),
          detail: null,
        ),
        (
          value: _Sort.priceHigh,
          label: context.tr('sort_price_high'),
          detail: null,
        ),
      ],
    );
    if (picked != null) setState(() => _sort = picked);
  }

  /// 0 "tümü" anlamına gelir; null ise sayfa kapatılmıştır.
  Future<void> _pickCategory() async {
    final picked = await chooseOne<int>(
      context,
      title: context.tr('category'),
      selected: _categoryId ?? 0,
      options: [
        (value: 0, label: context.tr('all_categories'), detail: null),
        for (final c in context.read<CategoryProvider>().categories)
          (value: c.id!, label: c.name, detail: null),
      ],
    );
    if (picked != null) {
      setState(() => _categoryId = picked == 0 ? null : picked);
    }
  }

  Future<void> _pickBrand() async {
    final picked = await chooseOne<int>(
      context,
      title: context.tr('brand'),
      selected: _brandId ?? 0,
      options: [
        (value: 0, label: context.tr('all_brands'), detail: null),
        for (final b in context.read<BrandProvider>().brands)
          (value: b.id!, label: b.name, detail: null),
      ],
    );
    if (picked != null) setState(() => _brandId = picked == 0 ? null : picked);
  }

  @override
  Widget build(BuildContext context) {
    final provider = context.watch<ProductProvider>();
    final threshold = context.watch<SettingsProvider>().lowStockThreshold;
    final categories = context.watch<CategoryProvider>().categories;
    final brands = context.watch<BrandProvider>().brands;
    final list = _visible(provider.products, threshold);
    // Arama sonuçları anında güncellenir; yalnızca görünüm değişince belirir.
    final view = (_grid, _level, _categoryId, _brandId, _sort, list.isEmpty);
    // Liste değişince düğme geri gelir; kısa listede kaydırıp açılamaz.
    if (_shown != (view, list.length)) {
      _shown = (view, list.length);
      _showAdd = true;
    }
    final categoryName =
        categories.where((c) => c.id == _categoryId).firstOrNull?.name;
    final brandName = brands.where((b) => b.id == _brandId).firstOrNull?.name;

    Widget levelChip(String label, StockLevel? level) => PressScale(child: FilterChip(
          label: Text(label),
          selected: _level == level,
          onSelected: (_) => setState(() => _level = level),
        ));
    Widget menuChip(String label, bool active, VoidCallback onTap) =>
        PressScale(child: FilterChip(
          label: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(label),
              const Icon(Icons.arrow_drop_down, size: 18),
            ],
          ),
          selected: active,
          onSelected: (_) => onTap(),
        ));

    return Scaffold(
      appBar: AppBar(
        title: Text(context.tr('products')),
        actions: [
          IconButton(
            tooltip: context.tr('sort_by'),
            onPressed: _pickSort,
            icon: const Icon(Icons.sort),
          ),
          IconButton(
            tooltip: context.tr(_grid ? 'list_view' : 'grid_view'),
            onPressed: _toggleView,
            icon: Icon(
              _grid ? Icons.view_list_outlined : Icons.grid_view_outlined,
            ),
          ),
          PopupMenuButton<String>(
            tooltip: context.tr('more'),
            onSelected: (route) => Navigator.pushNamed(context, route),
            itemBuilder: (ctx) => [
              PopupMenuItem(
                value: AppConstants.routeCategories,
                child: Text(ctx.tr('categories_and_brands')),
              ),
              PopupMenuItem(
                value: AppConstants.routeProductImport,
                child: Text(ctx.tr('import_products')),
              ),
            ],
          ),
          const SizedBox(width: Gap.xs),
        ],
      ),
      floatingActionButton: provider.products.isEmpty || !_showAdd
          ? null
          : PressButton.icon(
              tooltip: context.tr('add_product'),
              icon: Icons.add,
              tone: PressTone.primary,
              extent: 56,
              radius: Radii.panel,
              onPressed: () =>
                  Navigator.pushNamed(context, AppConstants.routeProductEdit),
            ),
      body: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(Gap.l, Gap.xs, Gap.l, Gap.s),
            child: TextField(
              controller: _search,
              textInputAction: TextInputAction.search,
              onChanged: (_) => setState(() {}),
              decoration: InputDecoration(
                hintText: context.tr('search_hint'),
                prefixIcon: const Icon(Icons.search),
                suffixIcon: _search.text.isEmpty
                    ? IconButton(
                        tooltip: context.tr('scan_barcode'),
                        onPressed: () => Navigator.pushNamed(
                          context,
                          AppConstants.routeBarcodeScan,
                        ),
                        icon: const Icon(Icons.qr_code_scanner),
                      )
                    : IconButton(
                        tooltip: context.tr('clear'),
                        onPressed: () => setState(_search.clear),
                        icon: const Icon(Icons.close),
                      ),
              ),
            ),
          ),
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            padding: const EdgeInsets.symmetric(horizontal: Gap.l),
            child: Row(
              spacing: Gap.s,
              children: [
                levelChip(context.tr('all'), null),
                levelChip(context.tr('low_stock'), StockLevel.low),
                levelChip(context.tr('out_of_stock'), StockLevel.out),
                if (categories.isNotEmpty)
                  menuChip(
                    categoryName ?? context.tr('category'),
                    _categoryId != null,
                    _pickCategory,
                  ),
                if (brands.isNotEmpty)
                  menuChip(
                    brandName ?? context.tr('brand'),
                    _brandId != null,
                    _pickBrand,
                  ),
              ],
            ),
          ),
          if (list.isNotEmpty)
            Padding(
              padding: const EdgeInsets.fromLTRB(Gap.l, Gap.s, Gap.l, Gap.s),
              child: Row(
                children: [
                  Expanded(
                    child: Text(
                      '${context.number(list.length)} ${context.tr('product_count_unit')}',
                      style: context.t.bodySmall,
                    ),
                  ),
                  Text(
                    '${context.tr('stock_value')} '
                    '${context.money(stockCost(list), compact: true)}',
                    style:
                        context.t.bodySmall!.copyWith(fontFeatures: tabular),
                  ),
                ],
              ),
            ),
          Expanded(
            child: NotificationListener<UserScrollNotification>(
              onNotification: _onScroll,
              child: FadeIn(
                key: ValueKey(view),
                child: _body(provider, list),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _body(ProductProvider provider, List<Product> list) {
    if (provider.products.isEmpty) {
      return provider.isLoading
          ? const Center(child: CircularProgressIndicator())
          : EmptyState(
              icon: Icons.inventory_2_outlined,
              title: context.tr('no_products'),
              message: context.tr('first_product_hint'),
              action: context.tr('add_product'),
              onAction: () =>
                  Navigator.pushNamed(context, AppConstants.routeProductEdit),
              secondary: context.tr('import_products'),
              onSecondary: () => Navigator.pushNamed(
                context,
                AppConstants.routeProductImport,
              ),
            );
    }
    if (list.isEmpty) {
      return EmptyState(
        icon: Icons.search_off,
        title: context.tr('empty_products'),
        message: context.tr('empty_filter_hint'),
        action: _filtered ? context.tr('clear_filters') : null,
        onAction: _clearFilters,
      );
    }
    if (_grid) {
      return GridView.builder(
        padding: const EdgeInsets.fromLTRB(Gap.l, 0, Gap.l, 96),
        gridDelegate: SliverGridDelegateWithMaxCrossAxisExtent(
          maxCrossAxisExtent: 240,
          mainAxisSpacing: Gap.m,
          crossAxisSpacing: Gap.m,
          mainAxisExtent: 128 + MediaQuery.textScalerOf(context).scale(92),
        ),
        itemCount: list.length,
        itemBuilder: (_, i) => _GridTile(list[i]),
      );
    }
    return DecoratedBox(
      decoration: BoxDecoration(
        color: context.c.surface,
        border: Border(top: BorderSide(color: context.c.line)),
      ),
      child: Material(
        type: MaterialType.transparency,
        child: ListView.separated(
          padding: const EdgeInsets.only(bottom: 88),
          itemCount: list.length,
          separatorBuilder: (_, _) => const Divider(indent: 72),
          itemBuilder: (_, i) => ProductRow(
            list[i],
            onLongPress: () => showProductActions(context, list[i]),
          ),
        ),
      ),
    );
  }
}

class _GridTile extends StatelessWidget {
  final Product product;
  const _GridTile(this.product);

  @override
  Widget build(BuildContext context) {
    final level = levelOf(
      product,
      context.watch<SettingsProvider>().lowStockThreshold,
    );
    return Panel(
      child: InkWell(
        onTap: () => openProduct(context, product.id),
        onLongPress: () => showProductActions(context, product),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            SizedBox(
              height: 112,
              child: ColoredBox(
                color: context.c.sunken,
                child: product.imagePath == null
                    ? Center(
                        child: ProductThumb(product, size: 64, hero: true),
                      )
                    : ProductImage(
                        product.imagePath!,
                        fallback:
                            Center(child: ProductThumb(product, size: 64)),
                      ),
              ),
            ),
            Expanded(
              child: Padding(
                padding: const EdgeInsets.all(Gap.m),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      product.name,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: context.t.titleSmall,
                    ),
                    Text(
                      '${product.stock} ${context.tr('piece')} · '
                      '${context.money(product.salePrice)}',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style:
                          context.t.bodySmall!.copyWith(fontFeatures: tabular),
                    ),
                    const Spacer(),
                    StockLevelTag(level),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
