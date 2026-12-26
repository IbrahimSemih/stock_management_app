import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:image_picker/image_picker.dart';
import 'package:path/path.dart' as path;
import 'package:path_provider/path_provider.dart';
import 'package:provider/provider.dart';
import '../../l10n/app_localizations.dart';
import '../../models/brand.dart';
import '../../models/category.dart';
import '../../models/product.dart';
import '../../providers/inventory/brand_provider.dart';
import '../../providers/inventory/category_provider.dart';
import '../../providers/inventory/product_provider.dart';
import '../../providers/settings_provider.dart';
import '../../providers/stock/stock_history_provider.dart';
import '../../services/crash_reports.dart';
import '../../utils/app_theme.dart';
import '../../utils/constants.dart';
import '../../utils/formatters.dart';
import '../../utils/stock_stats.dart';
import '../../widgets/ui.dart';
import '../../widgets/press_button.dart';

class ProductEditScreen extends StatefulWidget {
  final int? productId;
  final String? barcode;
  const ProductEditScreen({super.key, this.productId, this.barcode});

  @override
  State<ProductEditScreen> createState() => _ProductEditScreenState();
}

class _ProductEditScreenState extends State<ProductEditScreen> {
  /// Listedeki "yeni ekle" seçeneğinin değeri.
  static const _createNew = -1;

  final _formKey = GlobalKey<FormState>();
  final _name = TextEditingController();
  final _barcode = TextEditingController();
  final _model = TextEditingController();
  final _stock = TextEditingController(text: '0');
  final _minStock = TextEditingController();
  final _purchase = TextEditingController();
  final _sale = TextEditingController();
  final _description = TextEditingController();
  Product? _original;
  int? _categoryId;
  int? _brandId;
  String? _imagePath;
  PressPhase _phase = PressPhase.idle;

  /// "Yeni ekle" seçilince artar; seçim kutusu bu değer üzerinde takılı kalmaz.
  int _pickerRun = 0;

  /// Formun açıldığı andaki hali; değişiklik olup olmadığı buna göre anlaşılır.
  late final Object _initial;

  Object get _values => (
        _name.text,
        _barcode.text,
        _model.text,
        _stock.text,
        _minStock.text,
        _purchase.text,
        _sale.text,
        _description.text,
        _categoryId,
        _brandId,
        _imagePath,
      );

  Future<void> _confirmLeave() async {
    if (_phase != PressPhase.idle) return; // Kayıt bitince sayfa kapanır.
    final navigator = Navigator.of(context);
    final leave = await confirm(
      context,
      title: context.tr('unsaved_changes'),
      message: context.tr('unsaved_changes_desc'),
      action: context.tr('leave_without_saving'),
    );
    if (leave && mounted) navigator.pop();
  }

  @override
  void initState() {
    super.initState();
    _original = context.read<ProductProvider>().findById(widget.productId);
    final p = _original;
    if (p == null) {
      _barcode.text = widget.barcode ?? '';
      _initial = _values;
      return;
    }
    _name.text = p.name;
    _barcode.text = p.barcode ?? '';
    _model.text = p.model ?? '';
    _stock.text = '${p.stock}';
    _minStock.text = '${p.minStock ?? ''}';
    _purchase.text = _priceText(p.purchasePrice);
    _sale.text = _priceText(p.salePrice);
    _description.text = p.description ?? '';
    _categoryId = p.categoryId;
    _brandId = p.brandId;
    _imagePath = p.imagePath;
    _initial = _values;
  }

  String _priceText(double value) {
    final text = value.toStringAsFixed(2);
    final turkish =
        context.read<SettingsProvider>().locale.languageCode == 'tr';
    return turkish ? text.replaceFirst('.', ',') : text;
  }

  @override
  void dispose() {
    for (final c in [
      _name,
      _barcode,
      _model,
      _stock,
      _minStock,
      _purchase,
      _sale,
      _description,
    ]) {
      c.dispose();
    }
    super.dispose();
  }

  Future<void> _pickImage() async {
    final choice = await chooseOne<String>(
      context,
      title: context.tr('image'),
      selected: null,
      options: [
        (value: 'camera', label: context.tr('camera'), detail: null),
        (value: 'gallery', label: context.tr('gallery'), detail: null),
        if (_imagePath != null)
          (value: 'remove', label: context.tr('remove_image'), detail: null),
      ],
    );
    if (choice == null) return;
    if (choice == 'remove') return setState(() => _imagePath = null);
    try {
      final image = await ImagePicker().pickImage(
        source: choice == 'camera' ? ImageSource.camera : ImageSource.gallery,
        maxWidth: 1200,
        imageQuality: 85,
      );
      if (image != null && mounted) setState(() => _imagePath = image.path);
    } catch (e) {
      debugPrint('Image pick error: $e');
      if (mounted) {
        showMessage(context, context.tr('image_failed'), error: true);
      }
    }
  }

  /// Seçici geçici klasöre yazar; yeni görsel kaydederken kalıcı klasöre
  /// kopyalanır. Böylece kaydedilmeyen seçimler telefonda birikmez.
  Future<String?> _keepImage() async {
    final picked = _imagePath;
    if (picked == null || picked == _original?.imagePath) return picked;
    final dir = await getApplicationDocumentsDirectory();
    final target = path.join(
      dir.path,
      'product_${DateTime.now().millisecondsSinceEpoch}'
      '${path.extension(picked)}',
    );
    await File(picked).copy(target);
    return target;
  }

  Future<void> _scan() async {
    final code = await Navigator.pushNamed(
      context,
      AppConstants.routeBarcodeScan,
      arguments: {'pick': true},
    );
    if (code is String && mounted) setState(() => _barcode.text = code);
  }

  Future<void> _createCategory() async {
    final provider = context.read<CategoryProvider>();
    final name = await promptText(
      context,
      title: context.tr('add_category'),
      label: context.tr('category_name'),
      action: context.tr('add'),
    );
    if (name == null) return;
    try {
      // Aynı adlı kategori varsa ikincisi açılmaz, o seçilir.
      final id = provider.findByName(name)?.id ??
          await provider.addCategory(Category(name: name));
      if (mounted) setState(() => _categoryId = id);
    } catch (e) {
      debugPrint('Category save error: $e');
      if (mounted) {
        showMessage(context, context.tr('save_failed'), error: true);
      }
    }
  }

  Future<void> _createBrand() async {
    final provider = context.read<BrandProvider>();
    final name = await promptText(
      context,
      title: context.tr('add_brand'),
      label: context.tr('brand_name'),
      action: context.tr('add'),
    );
    if (name == null) return;
    try {
      final id = provider.findByName(name)?.id ??
          await provider.addBrand(Brand(name: name));
      if (mounted) setState(() => _brandId = id);
    } catch (e) {
      debugPrint('Brand save error: $e');
      if (mounted) {
        showMessage(context, context.tr('save_failed'), error: true);
      }
    }
  }

  Future<void> _save() async {
    if (_phase != PressPhase.idle) return;
    final invalid = _formKey.currentState!.validateGranularly();
    if (invalid.isNotEmpty) {
      await Scrollable.ensureVisible(
        invalid.first.context,
        alignment: .2,
        duration: const Duration(milliseconds: 200),
      );
      return;
    }
    setState(() => _phase = PressPhase.busy);

    final products = context.read<ProductProvider>();
    final history = context.read<StockHistoryProvider>();
    final navigator = Navigator.of(context);
    final old = _original;
    final now = DateTime.now().toIso8601String();
    final stock = int.parse(_stock.text);
    String? optional(TextEditingController c) =>
        c.text.trim().isEmpty ? null : c.text.trim();

    Product build(String? image) => Product(
      id: old?.id,
      name: _name.text.trim(),
      barcode: optional(_barcode),
      categoryId: _categoryId!,
      brandId: _brandId,
      model: optional(_model),
      stock: stock,
      minStock: int.tryParse(_minStock.text),
      purchasePrice: parseDecimal(_purchase.text)!,
      salePrice: parseDecimal(_sale.text)!,
      imagePath: image,
      description: optional(_description),
      createdAt: old?.createdAt ?? now,
      updatedAt: now,
    );

    String? kept;
    try {
      kept = await _keepImage();
      final product = build(kept);
      if (old == null) {
        await products.addProduct(product);
      } else {
        await products.updateProduct(product);
      }
      kept = null; // Artık ürünün görselidir.
      await history.loadNew();
      if (!mounted) return;
      HapticFeedback.lightImpact();
      setState(() => _phase = PressPhase.done);
      await PressButton.showDone(context);
      if (!mounted) return;
      showMessage(
        context,
        context.tr(old == null ? 'product_added' : 'product_updated'),
      );
      navigator.pop();
    } catch (e, st) {
      CrashReports.record(e, st);
      if (kept != null && kept != old?.imagePath) {
        try {
          await File(kept).delete();
        } catch (e) {
          debugPrint('Photo cleanup error: $e');
        }
      }
      if (!mounted) return;
      setState(() => _phase = PressPhase.idle);
      showMessage(context, context.tr('save_failed'), error: true);
    }
  }

  @override
  Widget build(BuildContext context) {
    final categories = context.watch<CategoryProvider>().categories;
    final brands = context.watch<BrandProvider>().brands;
    final settings = context.watch<SettingsProvider>();
    final symbol = settings.currencySymbol;
    final general = settings.lowStockThreshold;
    final isNew = _original == null;
    const space = SizedBox(height: Gap.l);

    String? price(String? v) => parseDecimal(v ?? '') == null ||
            parseDecimal(v!)! < 0
        ? context.tr('enter_valid_price')
        : null;

    final page = Scaffold(
      appBar: AppBar(
        title: Text(context.tr(isNew ? 'add_product' : 'edit_product')),
      ),
      bottomNavigationBar: DecoratedBox(
        decoration: BoxDecoration(
          color: context.c.surface,
          border: Border(top: BorderSide(color: context.c.line)),
        ),
        child: SafeArea(
          minimum: const EdgeInsets.all(Gap.m),
          child: PressButton(
            onPressed: _save,
            phase: _phase,
            label: context.tr(isNew ? 'add_product' : 'save_changes'),
          ),
        ),
      ),
      body: Form(
        key: _formKey,
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(Gap.l, Gap.s, Gap.l, Gap.xl),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  _ImageTile(path: _imagePath, onTap: _pickImage),
                  const SizedBox(width: Gap.l),
                  Expanded(
                    child: TextFormField(
                      autovalidateMode: AutovalidateMode.onUserInteractionIfError,
                      controller: _name,
                      textCapitalization: TextCapitalization.sentences,
                      textInputAction: TextInputAction.next,
                      decoration: InputDecoration(
                        labelText: context.tr('product_name'),
                      ),
                      validator: (v) => v == null || v.trim().isEmpty
                          ? context.tr('enter_product_name')
                          : null,
                    ),
                  ),
                ],
              ),
              space,
              TextFormField(
                autovalidateMode: AutovalidateMode.onUserInteractionIfError,
                controller: _barcode,
                textInputAction: TextInputAction.next,
                decoration: InputDecoration(
                  labelText: context.tr('barcode_optional'),
                  suffixIcon: IconButton(
                    tooltip: context.tr('scan_barcode'),
                    onPressed: _scan,
                    icon: const Icon(Icons.qr_code_scanner),
                  ),
                ),
                validator: (v) {
                  final code = v?.trim() ?? '';
                  if (code.isEmpty) return null;
                  final taken = context.read<ProductProvider>().products.any(
                        (p) => p.barcode == code && p.id != _original?.id,
                      );
                  return taken ? context.tr('barcode_in_use') : null;
                },
              ),
              SectionTitle(context.tr('classification')),
              DropdownButtonFormField<int>(
                autovalidateMode: AutovalidateMode.onUserInteractionIfError,
                // Yeni kayıt eklendiğinde alan yeni değerle kurulur.
                key: ValueKey('c$_categoryId/$_pickerRun'),
                initialValue: categories.any((c) => c.id == _categoryId)
                    ? _categoryId
                    : null,
                isExpanded: true,
                decoration: InputDecoration(labelText: context.tr('category')),
                items: [
                  for (final c in categories)
                    DropdownMenuItem(value: c.id, child: Text(c.name)),
                  _createItem(context.tr('new_category')),
                ],
                onChanged: (v) {
                  if (v != _createNew) {
                    setState(() => _categoryId = v);
                  } else {
                    setState(() {
                      _categoryId = null;
                      _pickerRun++;
                    });
                    _createCategory();
                  }
                },
                validator: (v) => v == null || v == _createNew
                    ? context.tr('select_category_first')
                    : null,
              ),
              space,
              DropdownButtonFormField<int?>(
                key: ValueKey('b$_brandId/$_pickerRun'),
                initialValue:
                    brands.any((b) => b.id == _brandId) ? _brandId : null,
                isExpanded: true,
                decoration:
                    InputDecoration(labelText: context.tr('brand_optional')),
                items: [
                  DropdownMenuItem(
                    value: null,
                    child: Text(context.tr('no_brand')),
                  ),
                  for (final b in brands)
                    DropdownMenuItem(value: b.id, child: Text(b.name)),
                  _createItem(context.tr('new_brand')),
                ],
                onChanged: (v) {
                  if (v != _createNew) {
                    setState(() => _brandId = v);
                  } else {
                    setState(() {
                      _brandId = null;
                      _pickerRun++;
                    });
                    _createBrand();
                  }
                },
              ),
              space,
              TextFormField(
                autovalidateMode: AutovalidateMode.onUserInteractionIfError,
                controller: _model,
                decoration:
                    InputDecoration(labelText: context.tr('model_optional')),
              ),
              SectionTitle(context.tr('price_and_stock')),
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(
                    child: _PriceField(
                      _purchase,
                      context.tr('purchase_price'),
                      symbol,
                      price,
                    ),
                  ),
                  const SizedBox(width: Gap.m),
                  Expanded(
                    child: _PriceField(
                      _sale,
                      context.tr('sale_price'),
                      symbol,
                      price,
                    ),
                  ),
                ],
              ),
              ListenableBuilder(
                listenable: Listenable.merge([_purchase, _sale]),
                builder: (context, _) {
                  final buy = parseDecimal(_purchase.text);
                  final sell = parseDecimal(_sale.text);
                  final margin = buy == null || sell == null
                      ? null
                      : profitMargin(buy, sell);
                  if (margin == null) return const SizedBox.shrink();
                  final loss = margin < 0;
                  return Padding(
                    padding: const EdgeInsets.only(top: Gap.s),
                    child: Text(
                      '${context.tr(loss ? 'unit_loss' : 'unit_profit')}: '
                      '${context.money((sell! - buy!).abs())} · '
                      '${context.tr('profit_margin')} ${context.percent(margin)}',
                      style: context.t.bodySmall!.copyWith(
                        color: loss ? context.c.danger : null,
                        fontFeatures: tabular,
                      ),
                    ),
                  );
                },
              ),
              space,
              TextFormField(
                autovalidateMode: AutovalidateMode.onUserInteractionIfError,
                controller: _stock,
                keyboardType: TextInputType.number,
                inputFormatters: [FilteringTextInputFormatter.digitsOnly],
                decoration: InputDecoration(
                  labelText:
                      context.tr(isNew ? 'opening_stock' : 'stock_quantity'),
                  suffixText: context.tr('piece'),
                  helperText: isNew ? null : context.tr('stock_edit_hint'),
                  helperMaxLines: 2,
                ),
                validator: (v) => int.tryParse(v ?? '') == null
                    ? context.tr('enter_valid_quantity')
                    : null,
              ),
              space,
              TextFormField(
                autovalidateMode: AutovalidateMode.onUserInteractionIfError,
                controller: _minStock,
                keyboardType: TextInputType.number,
                inputFormatters: [FilteringTextInputFormatter.digitsOnly],
                decoration: InputDecoration(
                  labelText: context.tr('product_threshold'),
                  suffixText: context.tr('piece'),
                  helperText: context
                      .tr('product_threshold_hint')
                      .replaceAll('{n}', '$general'),
                  helperMaxLines: 2,
                ),
                validator: (v) => (v ?? '').isEmpty || int.tryParse(v!) != null
                    ? null
                    : context.tr('enter_valid_quantity'),
              ),
              space,
              TextFormField(
                autovalidateMode: AutovalidateMode.onUserInteractionIfError,
                controller: _description,
                minLines: 3,
                maxLines: 6,
                textCapitalization: TextCapitalization.sentences,
                decoration: InputDecoration(
                  labelText: context.tr('description_optional'),
                  alignLabelWithHint: true,
                ),
              ),
            ],
          ),
        ),
      ),
    );

    return ListenableBuilder(
      listenable: Listenable.merge([
        _name,
        _barcode,
        _model,
        _stock,
        _minStock,
        _purchase,
        _sale,
        _description,
      ]),
      builder: (context, child) => PopScope(
        canPop: _phase == PressPhase.idle && _values == _initial,
        onPopInvokedWithResult: (didPop, _) {
          if (!didPop) _confirmLeave();
        },
        child: child!,
      ),
      child: page,
    );
  }

  DropdownMenuItem<int> _createItem(String label) => DropdownMenuItem(
        value: _createNew,
        child: Row(
          children: [
            Icon(Icons.add, size: 18, color: context.c.brand),
            const SizedBox(width: Gap.s),
            Text(label, style: TextStyle(color: context.c.brand)),
          ],
        ),
      );
}

class _PriceField extends StatelessWidget {
  final TextEditingController controller;
  final String label, symbol;
  final FormFieldValidator<String> validator;
  const _PriceField(this.controller, this.label, this.symbol, this.validator);

  @override
  Widget build(BuildContext context) => TextFormField(
    autovalidateMode: AutovalidateMode.onUserInteractionIfError,
        controller: controller,
        keyboardType: const TextInputType.numberWithOptions(decimal: true),
        inputFormatters: [FilteringTextInputFormatter.allow(RegExp('[0-9.,]'))],
        decoration: InputDecoration(labelText: label, suffixText: symbol),
        validator: validator,
      );
}

class _ImageTile extends StatelessWidget {
  final String? path;
  final VoidCallback onTap;
  const _ImageTile({required this.path, required this.onTap});

  @override
  Widget build(BuildContext context) {
    final placeholder = Icon(
      Icons.add_a_photo_outlined,
      color: context.c.inkMuted,
    );
    return Semantics(
      button: true,
      label: context.tr(path == null ? 'add_image' : 'change_image'),
      child: Material(
        color: context.c.sunken,
        clipBehavior: Clip.antiAlias,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(Radii.control),
          side: BorderSide(color: context.c.line),
        ),
        child: InkWell(
          onTap: onTap,
          child: SizedBox.square(
            dimension: 72,
            child: path == null
                ? placeholder
                : ProductImage(path!, fallback: placeholder),
          ),
        ),
      ),
    );
  }
}
