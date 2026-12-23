import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import '../../l10n/app_localizations.dart';
import '../../models/stock_history.dart';
import '../../providers/inventory/product_provider.dart';
import '../../providers/stock/stock_history_provider.dart';
import '../../utils/app_theme.dart';
import '../../utils/constants.dart';
import '../../utils/formatters.dart';
import '../../utils/stock_stats.dart';
import '../../widgets/data_rows.dart';
import '../../widgets/motion.dart';
import '../../widgets/ui.dart';

class StockHistoryScreen extends StatefulWidget {
  /// Verilirse yalnızca bu ürünün hareketleri gösterilir.
  final int? productId;
  const StockHistoryScreen({super.key, this.productId});

  @override
  State<StockHistoryScreen> createState() => _StockHistoryScreenState();
}

class _StockHistoryScreenState extends State<StockHistoryScreen> {
  String? _type;
  DateTimeRange? _range;

  Future<void> _pickRange() async {
    final picked = await showDateRangePicker(
      context: context,
      firstDate: DateTime(2020),
      lastDate: DateTime.now(),
      initialDateRange: _range,
    );
    if (picked != null) setState(() => _range = picked);
  }

  @override
  Widget build(BuildContext context) {
    final provider = context.watch<StockHistoryProvider>();
    final products = context.watch<ProductProvider>();
    final product = products.findById(widget.productId);

    var list = provider.history;
    if (widget.productId != null) {
      list = list.where((h) => h.productId == widget.productId).toList();
    }
    final any = list.isNotEmpty;
    if (_type != null) list = list.where((h) => h.type == _type).toList();
    if (_range != null) {
      list = movementsBetween(list, _range!.start, _range!.end);
    }

    // Gün başlıkları ve satırlar tek, tembel kurulan bir listede.
    final entries = <Object>[];
    DateTime? day;
    for (final h in list) {
      final date = DateTime.tryParse(h.date);
      if (date != null && dayOf(date) != day) {
        day = dayOf(date);
        entries.add(day);
      }
      entries.add(h);
    }

    Widget chip(String label, String? type) => PressScale(child: FilterChip(
      label: Text(label),
      selected: _type == type,
      onSelected: (_) => setState(() => _type = type),
    ));

    return Scaffold(
      appBar: AppBar(
        title: widget.productId == null
            ? Text(context.tr('stock_movements'))
            : Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(context.tr('stock_history')),
                  if (product != null)
                    Text(product.name, style: context.t.bodySmall),
                ],
              ),
      ),
      body: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            padding: const EdgeInsets.fromLTRB(Gap.l, Gap.xs, Gap.l, Gap.s),
            child: Row(
              spacing: Gap.s,
              children: [
                chip(context.tr('all'), null),
                chip(context.tr('in_movement'), AppConstants.stockTypeIn),
                chip(context.tr('out_movement'), AppConstants.stockTypeOut),
                PressScale(child: InputChip(
                  avatar: const Icon(Icons.calendar_today_outlined, size: 16),
                  label: Text(
                    _range == null
                        ? context.tr('date_range')
                        : '${context.shortDay(_range!.start)} – '
                              '${context.shortDay(_range!.end)}',
                  ),
                  selected: _range != null,
                  onPressed: _pickRange,
                  onDeleted: _range == null
                      ? null
                      : () => setState(() => _range = null),
                  deleteButtonTooltipMessage: context.tr('clear'),
                )),
              ],
            ),
          ),
          Expanded(
            child: FadeIn(
              key: ValueKey((_type, _range, entries.isEmpty)),
              child: entries.isEmpty
                  ? provider.isLoading
                        ? const Center(child: CircularProgressIndicator())
                        : EmptyState(
                            icon: Icons.swap_vert,
                            title: context.tr(
                              any ? 'empty_history' : 'no_stock_history',
                            ),
                            message: context.tr(
                              any ? 'empty_filter_hint' : 'no_history_hint',
                            ),
                          )
                  : RefreshIndicator(
                      onRefresh: provider.loadHistory,
                      child: ListView.builder(
                        padding: const EdgeInsets.only(bottom: Gap.xl),
                        itemCount: entries.length,
                        itemBuilder: (context, i) {
                          final e = entries[i];
                          if (e is DateTime) {
                            return _DayHeader(
                              e,
                              movementTotals(movementsBetween(list, e, e)),
                            );
                          }
                          final h = e as StockHistory;
                          final last =
                              i == entries.length - 1 ||
                              entries[i + 1] is DateTime;
                          return Material(
                            color: context.c.surface,
                            child: Column(
                              children: [
                                MovementRow(
                                  h,
                                  product: products.findById(h.productId),
                                  showProduct: widget.productId == null,
                                  timeOnly: true,
                                ),
                                Divider(indent: last ? 0 : 52),
                              ],
                            ),
                          );
                        },
                      ),
                    ),
            ),
          ),
        ],
      ),
    );
  }
}

class _DayHeader extends StatelessWidget {
  final DateTime day;
  final ({int stockIn, int stockOut}) totals;
  const _DayHeader(this.day, this.totals);

  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.fromLTRB(Gap.l, Gap.l, Gap.l, Gap.s),
    decoration: BoxDecoration(
      border: Border(bottom: BorderSide(color: context.c.line)),
    ),
    child: Row(
      children: [
        Expanded(
          child: Semantics(
            header: true,
            child: Text(context.relativeDay(day), style: context.t.titleSmall),
          ),
        ),
        Text(
          '+${context.number(totals.stockIn)}  '
          '−${context.number(totals.stockOut)}',
          style: context.t.bodySmall!.copyWith(fontFeatures: tabular),
        ),
      ],
    ),
  );
}
