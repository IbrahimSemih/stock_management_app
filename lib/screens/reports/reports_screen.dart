import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import '../../l10n/app_localizations.dart';
import '../../providers/inventory/category_provider.dart';
import '../../providers/inventory/product_provider.dart';
import '../../providers/settings_provider.dart';
import '../../providers/stock/stock_history_provider.dart';
import '../../providers/auth_provider.dart';
import '../../services/export_service.dart';
import '../../services/crash_reports.dart';
import '../../utils/app_theme.dart';
import '../../utils/constants.dart';
import '../../utils/formatters.dart';
import '../../utils/movement_reason.dart';
import '../../utils/stock_stats.dart';
import '../../widgets/data_rows.dart';
import '../../widgets/motion.dart';
import '../../widgets/movement_chart.dart';
import '../../widgets/ui.dart';

enum _Period { today, week, month, custom }

class ReportsScreen extends StatefulWidget {
  const ReportsScreen({super.key});

  @override
  State<ReportsScreen> createState() => _ReportsScreenState();
}

class _ReportsScreenState extends State<ReportsScreen> {
  _Period _period = _Period.week;
  DateTimeRange? _custom;
  bool _exporting = false;

  DateTimeRange get _range {
    final now = DateTime.now();
    final today = dayOf(now);
    return switch (_period) {
      _Period.today => DateTimeRange(start: today, end: today),
      _Period.week => DateTimeRange(
          start: DateTime(now.year, now.month, now.day - 6),
          end: today,
        ),
      _Period.month =>
        DateTimeRange(start: DateTime(now.year, now.month), end: today),
      _Period.custom => _custom!,
    };
  }

  Future<void> _select(_Period period) async {
    if (period != _Period.custom) return setState(() => _period = period);
    final picked = await showDateRangePicker(
      context: context,
      firstDate: DateTime(2020),
      lastDate: DateTime.now(),
      initialDateRange: _custom ?? _range,
    );
    if (picked == null) return;
    setState(() {
      _custom = picked;
      _period = _Period.custom;
    });
  }

  Future<void> _export({required bool pdf}) async {
    final uid = context.read<AuthProvider>().user?.uid;
    if (uid == null) return;
    final l10n = context.l10n;
    final settings = context.read<SettingsProvider>();
    setState(() => _exporting = true);
    try {
      final path = pdf
          ? await ExportService.exportToPDF(
              uid,
              l10n,
              currency: settings.currency,
              currencySymbol: settings.currencySymbol,
            )
          : await ExportService.exportToExcel(uid, l10n);
      await ExportService.shareFile(path);
    } catch (e, st) {
      CrashReports.record(e, st);
      if (mounted) {
        showMessage(
          context,
          context.tr(pdf ? 'export_pdf_failed' : 'export_failed'),
          error: true,
        );
      }
    } finally {
      if (mounted) setState(() => _exporting = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final products = context.watch<ProductProvider>();
    final categories = context.watch<CategoryProvider>().categories;
    context.watch<SettingsProvider>();
    final range = _range;
    final moves = movementsBetween(
      context.watch<StockHistoryProvider>().history,
      range.start,
      range.end,
    );
    final totals = movementTotals(moves);
    final net = totals.stockIn - totals.stockOut;

    // En çok hareket gören ürünler (adet toplamına göre).
    final volume = <int, int>{};
    for (final h in moves) {
      volume[h.productId] = (volume[h.productId] ?? 0) + h.amount;
    }
    final top = volume.entries.toList()
      ..sort((a, b) => b.value.compareTo(a.value));

    // Yön ve nedene göre adetler.
    final reasons = <(String, MovementReason?), int>{};
    for (final h in moves) {
      reasons.update(
        (h.type, h.reason),
        (n) => n + h.amount,
        ifAbsent: () => h.amount,
      );
    }
    final byReason = reasons.entries.toList()
      ..sort((a, b) => b.value.compareTo(a.value));

    final byCategory = <String, double>{};
    for (final p in products.products) {
      final name =
          categories.where((c) => c.id == p.categoryId).firstOrNull?.name ??
              context.tr('uncategorized');
      byCategory[name] =
          (byCategory[name] ?? 0) + p.stock * p.purchasePrice;
    }
    final values = byCategory.entries.where((e) => e.value > 0).toList()
      ..sort((a, b) => b.value.compareTo(a.value));
    final totalValue = stockCost(products.products);

    Widget total(String label, String value, [Color? color]) => Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(label, style: context.t.bodySmall),
              FittedBox(
                child: Text(
                  value,
                  style: context.t.headlineSmall!
                      .copyWith(color: color, fontFeatures: tabular),
                ),
              ),
            ],
          ),
        );

    return Scaffold(
      appBar: AppBar(
        title: Text(context.tr('reports')),
        bottom: _exporting
            ? const PreferredSize(
                preferredSize: Size.fromHeight(2),
                child: LinearProgressIndicator(minHeight: 2),
              )
            : null,
      ),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(Gap.l, Gap.xs, Gap.l, Gap.xxl),
        children: [
          Wrap(
            spacing: Gap.s,
            children: [
              for (final (period, key) in const [
                (_Period.today, 'today'),
                (_Period.week, 'last_7_days'),
                (_Period.month, 'this_month'),
                (_Period.custom, 'custom_range'),
              ])
                PressScale(child: ChoiceChip(
                  label: Text(context.tr(key)),
                  selected: _period == period,
                  onSelected: (_) => _select(period),
                )),
            ],
          ),
          const SizedBox(height: Gap.s),
          Text(
            range.start == range.end
                ? context.fullDate(range.start)
                : '${context.fullDate(range.start)} – '
                    '${context.fullDate(range.end)}',
            style: context.t.bodySmall,
          ),
          const SizedBox(height: Gap.m),
          Panel(
            padding: const EdgeInsets.all(Gap.l),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  children: [
                    total(
                      context.tr('net_change'),
                      '${net > 0 ? '+' : net < 0 ? '−' : ''}'
                      '${context.number(net.abs())}',
                    ),
                    total(
                      context.tr('total_movements'),
                      context.number(moves.length),
                    ),
                  ],
                ),
                const SizedBox(height: Gap.l),
                const Divider(),
                const SizedBox(height: Gap.l),
                MovementChart(
                  bucketMovements(moves, range.start, range.end),
                ),
              ],
            ),
          ),
          SectionTitle(context.tr('most_active_products')),
          if (top.isEmpty)
            Text(
              context.tr('no_movement_in_period'),
              style: context.t.bodySmall,
            )
          else
            Panel.rows([
              for (final e in top.take(5))
                _ShareRow(
                  label: movementProductName(
                    context,
                    products.findAny(e.key),
                  ),
                  value: '${context.number(e.value)} ${context.tr('piece')}',
                  share: e.value / top.first.value,
                  onTap: products.findById(e.key) == null
                      ? null
                      : () => openProduct(context, e.key),
                ),
            ]),
          if (byReason.isNotEmpty) ...[
            SectionTitle(context.tr('movement_reasons')),
            Panel.rows([
              for (final MapEntry(key: (type, reason), value: amount)
                  in byReason)
                _ShareRow(
                  label: [
                    context.tr(
                      type == AppConstants.stockTypeIn
                          ? 'in_movement'
                          : 'out_movement',
                    ),
                    context.tr(reason?.labelKey ?? 'reason_none'),
                  ].join(' · '),
                  value: '${context.number(amount)} ${context.tr('piece')}',
                  share: amount / byReason.first.value,
                ),
            ]),
          ],
          if (values.isNotEmpty) ...[
            SectionTitle(context.tr('value_by_category')),
            Panel.rows([
              for (final e in values)
                _ShareRow(
                  label: e.key,
                  value: '${context.money(e.value, compact: true)} · '
                      '${context.percent(e.value / totalValue * 100)}',
                  share: e.value / totalValue,
                ),
              Padding(
                padding: const EdgeInsets.all(Gap.l),
                child: Row(
                  children: [
                    Expanded(
                      child: Text(
                        context.tr('stock_value_cost'),
                        style: context.t.titleSmall,
                      ),
                    ),
                    Text(
                      context.money(totalValue, compact: true),
                      style: context.t.titleSmall!
                          .copyWith(fontFeatures: tabular),
                    ),
                  ],
                ),
              ),
            ]),
          ],
          SectionTitle(context.tr('export_section')),
          Panel.rows([
            ActionRow(
              icon: Icons.table_chart_outlined,
              title: context.tr('export_to_excel'),
              subtitle: context.tr('export_to_excel_desc'),
              onTap: _exporting ? null : () => _export(pdf: false),
            ),
            ActionRow(
              icon: Icons.picture_as_pdf_outlined,
              title: context.tr('export_to_pdf'),
              subtitle: context.tr('export_to_pdf_desc'),
              onTap: _exporting ? null : () => _export(pdf: true),
            ),
          ], indent: 54),
        ],
      ),
    );
  }
}

/// Değer ve oranını ince bir çubukla gösteren satır.
class _ShareRow extends StatelessWidget {
  final String label, value;
  final double share;
  final VoidCallback? onTap;
  const _ShareRow({
    required this.label,
    required this.value,
    required this.share,
    this.onTap,
  });

  @override
  Widget build(BuildContext context) => InkWell(
        onTap: onTap,
        child: Padding(
          padding:
              const EdgeInsets.symmetric(horizontal: Gap.l, vertical: Gap.m),
          child: Column(
            children: [
              Row(
                children: [
                  Expanded(
                    child: Text(
                      label,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: context.t.bodyMedium,
                    ),
                  ),
                  const SizedBox(width: Gap.m),
                  Text(
                    value,
                    style:
                        context.t.labelMedium!.copyWith(fontFeatures: tabular),
                  ),
                ],
              ),
              const SizedBox(height: Gap.s),
              ExcludeSemantics(
                child: ValueMotion(
                  value: share,
                  from: 0,
                  builder: (context, v) => LinearProgressIndicator(
                    value: v,
                    minHeight: 4,
                    borderRadius: BorderRadius.circular(2),
                    color: context.c.brand,
                    backgroundColor: context.c.sunken,
                  ),
                ),
              ),
            ],
          ),
        ),
      );
}
