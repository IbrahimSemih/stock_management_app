import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';
import '../../l10n/app_localizations.dart';
import '../../models/product.dart';
import '../../providers/inventory/product_provider.dart';
import '../../providers/settings_provider.dart';
import '../../providers/stock/stock_history_provider.dart';
import '../../services/crash_reports.dart';
import '../../utils/app_theme.dart';
import '../../utils/constants.dart';
import '../../utils/formatters.dart';
import '../../utils/movement_reason.dart';
import '../../utils/stock_stats.dart';
import '../../widgets/data_rows.dart';
import '../../widgets/motion.dart';
import '../../widgets/movement_sheet.dart';
import '../../widgets/ui.dart';
import '../../widgets/press_button.dart';

class StockEntryScreen extends StatefulWidget {
  final int? productId;
  final String type; // 'IN' or 'OUT'
  const StockEntryScreen({super.key, this.productId, required this.type});

  @override
  State<StockEntryScreen> createState() => _StockEntryScreenState();
}

class _StockEntryScreenState extends State<StockEntryScreen> {
  final _amount = TextEditingController(text: '1');
  final _note = TextEditingController();
  late int? _productId = widget.productId;
  late String _type = widget.type;
  MovementReason? _reason;
  DateTime _date = DateTime.now();
  PressPhase _phase = PressPhase.idle;

  /// Ürünün kayıttan önceki hali; onay gösterilip sayfa kapanırken içerik
  /// yeni stoğa göre değişip kaymasın diye saklanır.
  Product? _saved;

  bool get _isIn => _type == AppConstants.stockTypeIn;
  int get _value => int.tryParse(_amount.text) ?? 0;

  @override
  void dispose() {
    _amount.dispose();
    _note.dispose();
    super.dispose();
  }

  void _setAmount(int value) {
    final text = '${value < 0 ? 0 : value}';
    setState(
      () => _amount.value = TextEditingValue(
        text: text,
        selection: TextSelection.collapsed(offset: text.length),
      ),
    );
  }

  Future<void> _pickProduct() async {
    final picked = await showModalBottomSheet<int>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      builder: (_) => const _ProductPicker(),
    );
    if (picked != null) setState(() => _productId = picked);
  }

  Future<void> _pickDate() async {
    final picked = await showDatePicker(
      context: context,
      initialDate: _date,
      firstDate: DateTime(2020),
      lastDate: DateTime.now(),
    );
    if (picked == null) return;
    final now = DateTime.now();
    // Geçmiş bir gün seçilince de gün içi sıra korunsun diye saat eklenir.
    setState(
      () => _date = DateTime(
        picked.year,
        picked.month,
        picked.day,
        now.hour,
        now.minute,
        now.second,
      ),
    );
  }

  Future<void> _save(Product product) async {
    setState(() {
      _phase = PressPhase.busy;
      _saved = product;
    });
    final products = context.read<ProductProvider>();
    final history = context.read<StockHistoryProvider>();
    final navigator = Navigator.of(context);
    final note = _note.text.trim();
    try {
      final movement = await products.changeStock(
        product.id!,
        _value,
        _type,
        reason: _reason,
        note: note.isEmpty ? null : note,
        date: _date,
      );
      await history.loadNew();
      if (!mounted) return;
      HapticFeedback.lightImpact();
      setState(() => _phase = PressPhase.done);
      await PressButton.showDone(context);
      if (!mounted) return;
      final after = product.stock + (_isIn ? _value : -_value);
      showMessage(
        context,
        '${product.name}: ${context.tr('new_stock')} $after',
        action: context.tr('undo'),
        onAction: movementUndo(context, movement),
      );
      navigator.pop();
    } catch (e, st) {
      CrashReports.record(e, st);
      if (!mounted) return;
      setState(() {
        _phase = PressPhase.idle;
        _saved = null;
      });
      showMessage(context, context.tr('save_failed'), error: true);
    }
  }

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    final current = context.watch<ProductProvider>().findById(_productId);
    final product = _saved ?? current;
    final stock = product?.stock ?? 0;
    final short = product != null && !_isIn && _value > stock;
    final ready = product != null && _value > 0 && !short;
    final reasons = _isIn
        ? const [
            MovementReason.purchase,
            MovementReason.customerReturn,
            MovementReason.count,
          ]
        : const [
            MovementReason.sale,
            MovementReason.waste,
            MovementReason.supplierReturn,
            MovementReason.count,
          ];

    return Scaffold(
      appBar: AppBar(title: Text(context.tr(_isIn ? 'stock_in' : 'stock_out'))),
      bottomNavigationBar: DecoratedBox(
        decoration: BoxDecoration(
          color: c.surface,
          border: Border(top: BorderSide(color: c.line)),
        ),
        child: SafeArea(
          minimum: const EdgeInsets.all(Gap.m),
          child: PressButton(
            onPressed: ready ? () => _save(product) : null,
            phase: _phase,
            tone: _isIn ? PressTone.stockIn : PressTone.stockOut,
            label: context.tr(_isIn ? 'save_stock_in' : 'save_stock_out'),
          ),
        ),
      ),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(Gap.l, Gap.s, Gap.l, Gap.xl),
        children: [
          SegmentedButton<String>(
            showSelectedIcon: false,
            segments: [
              ButtonSegment(
                value: AppConstants.stockTypeIn,
                icon: Icon(Icons.south_west, size: 18, color: c.stockIn),
                label: Text(context.tr('in_movement')),
              ),
              ButtonSegment(
                value: AppConstants.stockTypeOut,
                icon: Icon(Icons.north_east, size: 18, color: c.stockOut),
                label: Text(context.tr('out_movement')),
              ),
            ],
            selected: {_type},
            onSelectionChanged: (v) => setState(() {
              _type = v.first;
              _reason = null;
            }),
          ),
          SectionTitle(context.tr('product')),
          Panel(
            child: product == null
                ? ActionRow(
                    icon: Icons.search,
                    title: context.tr('select_product'),
                    onTap: _pickProduct,
                  )
                : Row(
                    children: [
                      Expanded(child: ProductRow(product, onTap: _pickProduct)),
                      Padding(
                        padding: const EdgeInsets.only(right: Gap.m),
                        child: Icon(
                          Icons.unfold_more,
                          size: 20,
                          color: c.inkMuted,
                        ),
                      ),
                    ],
                  ),
          ),
          SectionTitle(context.tr('quantity')),
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              PressButton.icon(
                tooltip: context.tr('decrease'),
                onPressed: _value > 1 ? () => _setAmount(_value - 1) : null,
                icon: Icons.remove,
                extent: 52,
                repeats: true,
              ),
              const SizedBox(width: Gap.s),
              Expanded(
                child: _AmountField(
                  controller: _amount,
                  onChanged: () => setState(() {}),
                  error: short
                      ? '${context.tr('insufficient_stock')}: '
                          '${context.tr('current_stock')} $stock'
                      : null,
                ),
              ),
              const SizedBox(width: Gap.s),
              PressButton.icon(
                tooltip: context.tr('increase'),
                onPressed: () => _setAmount(_value + 1),
                icon: Icons.add,
                extent: 52,
                repeats: true,
              ),
            ],
          ),
          const SizedBox(height: Gap.s),
          Wrap(
            spacing: Gap.s,
            children: [
              for (final n in const [5, 10, 25, 50])
                PressScale(child: ActionChip(
                  label: Text('+$n'),
                  onPressed: () => _setAmount(_value + n),
                )),
              if (!_isIn && product != null && product.stock > 0)
                PressScale(child: ActionChip(
                  label: Text(context.tr('all_stock')),
                  onPressed: () => _setAmount(product.stock),
                )),
            ],
          ),
          AnimatedSize(
            duration: Motion.base,
            curve: Motion.curve,
            alignment: Alignment.topCenter,
            child: product == null || short
                ? const SizedBox(width: double.infinity)
                : Padding(
                    padding: const EdgeInsets.only(top: Gap.m),
                    child: _Outcome(
                      before: stock,
                      after: stock + (_isIn ? _value : -_value),
                      threshold: product.minStock,
                    ),
                  ),
          ),
          SectionTitle(context.tr('reason')),
          Wrap(
            spacing: Gap.s,
            children: [
              for (final r in reasons)
                PressScale(child: ChoiceChip(
                  label: Text(context.tr(r.labelKey)),
                  selected: _reason == r,
                  onSelected: (on) => setState(() => _reason = on ? r : null),
                )),
            ],
          ),
          const SizedBox(height: Gap.l),
          Panel(
            child: ActionRow(
              icon: Icons.calendar_today_outlined,
              title: context.tr('date'),
              value: context.relativeDay(_date),
              onTap: _pickDate,
            ),
          ),
          const SizedBox(height: Gap.l),
          TextField(
            controller: _note,
            minLines: 1,
            maxLines: 3,
            textCapitalization: TextCapitalization.sentences,
            decoration:
                InputDecoration(labelText: context.tr('note_optional')),
          ),
        ],
      ),
    );
  }
}

/// Elle yazılabilen miktar. Düğmeyle değişince yeni sayı, artışta alttan,
/// azalışta üstten gelir.
class _AmountField extends StatefulWidget {
  final TextEditingController controller;
  final VoidCallback onChanged;
  final String? error;
  const _AmountField({
    required this.controller,
    required this.onChanged,
    this.error,
  });

  @override
  State<_AmountField> createState() => _AmountFieldState();
}

class _AmountFieldState extends State<_AmountField>
    with SingleTickerProviderStateMixin {
  late final _roll = AnimationController(
    vsync: this,
    duration: Motion.fast,
    value: 1,
  );
  late String _shown = widget.controller.text;
  String _previous = '';
  bool _up = true;

  @override
  void didUpdateWidget(_AmountField old) {
    super.didUpdateWidget(old);
    final text = widget.controller.text;
    if (text == _shown) return;
    _previous = _shown;
    _shown = text;
    _up = (int.tryParse(text) ?? 0) > (int.tryParse(_previous) ?? 0);
    _roll.forward(from: 0);
  }

  @override
  void dispose() {
    _roll.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final style = context.t.headlineMedium!.copyWith(fontFeatures: tabular);
    return AnimatedBuilder(
      animation: _roll,
      builder: (context, _) {
        final rolling = _roll.isAnimating;
        final t = Motion.curve.transform(_roll.value);
        final way = _up ? 1 : -1;
        Widget digits(String text, double shift, double opacity) => Center(
          child: Transform.translate(
            offset: Offset(0, shift),
            child: Text(
              text,
              style: style.copyWith(
                color: style.color!.withValues(alpha: opacity),
              ),
            ),
          ),
        );
        return Stack(
          children: [
            TextField(
              controller: widget.controller,
              onChanged: (text) {
                // Elle yazılan rakam kaymaz.
                _shown = text;
                widget.onChanged();
              },
              textAlign: TextAlign.center,
              keyboardType: TextInputType.number,
              inputFormatters: [
                FilteringTextInputFormatter.digitsOnly,
                LengthLimitingTextInputFormatter(7),
              ],
              style: rolling ? style.copyWith(color: Colors.transparent) : style,
              decoration: InputDecoration(
                contentPadding: const EdgeInsets.symmetric(vertical: 11),
                errorText: widget.error,
              ),
            ),
            if (rolling)
              Positioned(
                left: 0,
                right: 0,
                top: 1,
                height: 50,
                child: IgnorePointer(
                  child: ExcludeSemantics(
                    child: ClipRect(
                      child: Stack(
                        children: [
                          digits(_previous, -way * 24 * t, 1 - t),
                          digits(_shown, way * 24 * (1 - t), t),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
          ],
        );
      },
    );
  }
}

/// Kaydetmeden önce stoğun nasıl değişeceğini gösterir.
class _Outcome extends StatelessWidget {
  final int before, after;

  /// Ürüne özel eşik.
  final int? threshold;
  const _Outcome({
    required this.before,
    required this.after,
    required this.threshold,
  });

  @override
  Widget build(BuildContext context) {
    final level = stockLevel(
      after,
      threshold ?? context.watch<SettingsProvider>().lowStockThreshold,
    );
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: Gap.l, vertical: Gap.m),
      decoration: BoxDecoration(
        color: context.c.sunken,
        borderRadius: BorderRadius.circular(Radii.control),
      ),
      child: Row(
        children: [
          Expanded(
            child: ValueMotion(
              value: after,
              duration: Motion.base,
              builder: (context, v) => Text(
                '${context.tr('new_stock')}: '
                '${context.number(before)} → ${context.number(v.round())}',
                style: context.t.titleSmall!.copyWith(fontFeatures: tabular),
              ),
            ),
          ),
          AnimatedSwitcher(
            duration: Motion.fast,
            child: StockLevelTag(level, key: ValueKey(level)),
          ),
        ],
      ),
    );
  }
}

class _ProductPicker extends StatefulWidget {
  const _ProductPicker();

  @override
  State<_ProductPicker> createState() => _ProductPickerState();
}

class _ProductPickerState extends State<_ProductPicker> {
  String _query = '';

  @override
  Widget build(BuildContext context) {
    final q = searchKey(_query.trim());
    final list = context
        .watch<ProductProvider>()
        .products
        .where(
          (p) =>
              searchKey(p.name).contains(q) ||
              searchKey(p.barcode ?? '').contains(q),
        )
        .toList();
    return Padding(
      padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(context).bottom),
      child: Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(Gap.l, 0, Gap.l, Gap.m),
            child: TextField(
              autofocus: true,
              onChanged: (v) => setState(() => _query = v),
              decoration: InputDecoration(
                hintText: context.tr('search_hint'),
                prefixIcon: const Icon(Icons.search),
              ),
            ),
          ),
          Expanded(
            child: list.isEmpty
                ? EmptyState(
                    icon: Icons.search_off,
                    title: context.tr('empty_products'),
                  )
                : ListView.separated(
                    itemCount: list.length,
                    separatorBuilder: (_, _) => const Divider(indent: 72),
                    itemBuilder: (_, i) => ProductRow(
                      list[i],
                      onTap: () => Navigator.pop(context, list[i].id),
                    ),
                  ),
          ),
        ],
      ),
    );
  }
}
