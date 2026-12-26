import 'dart:io';
import 'package:file_picker/file_picker.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import '../../l10n/app_localizations.dart';
import '../../models/product.dart';
import '../../providers/inventory/brand_provider.dart';
import '../../providers/inventory/category_provider.dart';
import '../../providers/inventory/product_provider.dart';
import '../../providers/stock/stock_history_provider.dart';
import '../../services/crash_reports.dart';
import '../../services/export_service.dart';
import '../../services/product_import.dart';
import '../../utils/app_theme.dart';
import '../../utils/formatters.dart';
import '../../widgets/press_button.dart';
import '../../widgets/ui.dart';

/// Excel dosyasındaki ürünleri önce gösterir, onaylanınca ekler.
class ProductImportScreen extends StatefulWidget {
  /// Yalnızca testler içindir: dosya seçiciyi atlayıp planla başlar.
  final ImportPlan? plan;
  const ProductImportScreen({super.key, this.plan});

  @override
  State<ProductImportScreen> createState() => _ProductImportScreenState();
}

ImportPlan _parse((Uint8List, List<Product>) input) =>
    ImportPlan.read(input.$1, input.$2);

class _ProductImportScreenState extends State<ProductImportScreen> {
  static const _maxFileSize = 10 * 1024 * 1024;

  late ImportPlan? _plan = widget.plan;
  bool _reading = false;
  PressPhase _phase = PressPhase.idle;

  Future<void> _pick() async {
    final products = context.read<ProductProvider>();
    setState(() => _reading = true);
    try {
      // Bazı dosya yöneticileri .xlsx türünü tanımadığından tümü gösterilir.
      final path = (await FilePicker.pickFile())?.path;
      if (path == null) return;
      final file = File(path);
      if (await file.length() > _maxFileSize) {
        throw const FormatException('import_too_many');
      }
      final plan = await compute(
        _parse,
        (await file.readAsBytes(), products.products),
      );
      if (mounted) setState(() => _plan = plan);
    } on FormatException catch (e) {
      if (mounted) showMessage(context, context.tr(e.message), error: true);
    } catch (e, st) {
      CrashReports.record(e, st);
      if (mounted) {
        showMessage(context, context.tr('import_failed'), error: true);
      }
    } finally {
      if (mounted) setState(() => _reading = false);
    }
  }

  Future<void> _template() async {
    try {
      await ExportService.shareFile(
        await ExportService.importTemplate(context.l10n),
      );
    } catch (e, st) {
      CrashReports.record(e, st);
      if (mounted) {
        showMessage(context, context.tr('export_failed'), error: true);
      }
    }
  }

  Future<void> _save(ImportPlan plan) async {
    if (_phase != PressPhase.idle) return;
    setState(() => _phase = PressPhase.busy);
    final products = context.read<ProductProvider>();
    final categories = context.read<CategoryProvider>();
    final brands = context.read<BrandProvider>();
    final history = context.read<StockHistoryProvider>();
    final navigator = Navigator.of(context);
    try {
      await products.importProducts(plan.items);
      await Future.wait([
        categories.loadCategories(),
        brands.loadBrands(),
        history.loadNew(),
      ]);
      if (!mounted) return;
      setState(() => _phase = PressPhase.done);
      await PressButton.showDone(context);
      if (!mounted) return;
      showMessage(
        context,
        context
            .tr('import_done')
            .replaceAll('{n}', context.number(plan.items.length)),
      );
      navigator.pop();
    } catch (e, st) {
      CrashReports.record(e, st);
      if (!mounted) return;
      setState(() => _phase = PressPhase.idle);
      showMessage(context, context.tr('import_failed'), error: true);
    }
  }

  @override
  Widget build(BuildContext context) {
    final plan = _plan;
    return PopScope(
      canPop: _phase == PressPhase.idle,
      child: Scaffold(
        appBar: AppBar(
          title: Text(context.tr('import_products')),
          bottom: _reading
              ? const PreferredSize(
                  preferredSize: Size.fromHeight(2),
                  child: LinearProgressIndicator(minHeight: 2),
                )
              : null,
        ),
        bottomNavigationBar: DecoratedBox(
          decoration: BoxDecoration(
            color: context.c.surface,
            border: Border(top: BorderSide(color: context.c.line)),
          ),
          child: SafeArea(
            minimum: const EdgeInsets.all(Gap.m),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                if (plan != null && plan.items.isNotEmpty)
                  PressButton(
                    phase: _phase,
                    onPressed: () => _save(plan),
                    label: context
                        .tr('import_confirm')
                        .replaceAll('{n}', context.number(plan.items.length)),
                  )
                else
                  PressButton(
                    onPressed: _reading ? null : _pick,
                    label: context.tr('choose_file'),
                  ),
                if (plan != null && plan.items.isNotEmpty)
                  TextButton(
                    onPressed: _reading || _phase != PressPhase.idle
                        ? null
                        : _pick,
                    child: Text(context.tr('choose_another_file')),
                  ),
              ],
            ),
          ),
        ),
        body: plan == null ? _guide() : _preview(plan),
      ),
    );
  }

  Widget _guide() => ListView(
        padding: const EdgeInsets.fromLTRB(Gap.l, Gap.s, Gap.l, Gap.xl),
        children: [
          Text(context.tr('import_intro'), style: context.t.bodyLarge),
          SectionTitle(context.tr('import_columns')),
          Panel(
            padding: const EdgeInsets.all(Gap.l),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                for (final (i, (title, detail)) in [
                  (context.tr('product_name'), context.tr('import_required')),
                  (
                    [
                      for (final key in ExportService.importColumns.skip(1))
                        context.tr(key),
                    ].join(', '),
                    context.tr('import_optional'),
                  ),
                ].indexed) ...[
                  if (i > 0) const SizedBox(height: Gap.m),
                  Text(title, style: context.t.titleMedium),
                  Text(detail, style: context.t.bodySmall),
                ],
              ],
            ),
          ),
          const SizedBox(height: Gap.m),
          Panel(
            child: ActionRow(
              icon: Icons.description_outlined,
              title: context.tr('import_template'),
              subtitle: context.tr('import_template_desc'),
              onTap: _template,
            ),
          ),
        ],
      );

  Widget _preview(ImportPlan plan) {
    final sections = <(String, List<Widget>)>[
      if (plan.items.isNotEmpty)
        (
          context.tr('import_new'),
          [for (final item in plan.items) _item(item)],
        ),
      if (plan.invalid.isNotEmpty)
        (
          context.tr('import_invalid'),
          [for (final issue in plan.invalid) _issue(issue, bad: true)],
        ),
      if (plan.skipped.isNotEmpty)
        (
          context.tr('import_skipped'),
          [for (final issue in plan.skipped) _issue(issue)],
        ),
    ];
    return CustomScrollView(
      slivers: [
        if (plan.items.isEmpty)
          SliverPadding(
            padding: const EdgeInsets.fromLTRB(Gap.l, Gap.s, Gap.l, 0),
            sliver: SliverToBoxAdapter(
              child: Text(
                context.tr('import_nothing'),
                style: context.t.bodyLarge,
              ),
            ),
          ),
        for (final (title, rows) in sections) ...[
          SliverPadding(
            padding: const EdgeInsets.symmetric(horizontal: Gap.l),
            sliver: SliverToBoxAdapter(
              child: SectionTitle('$title (${context.number(rows.length)})'),
            ),
          ),
          SliverPadding(
            padding: const EdgeInsets.symmetric(horizontal: Gap.l),
            sliver: SliverList.separated(
              itemCount: rows.length,
              separatorBuilder: (_, _) => const Divider(),
              itemBuilder: (_, i) => rows[i],
            ),
          ),
        ],
        const SliverToBoxAdapter(child: SizedBox(height: Gap.xl)),
      ],
    );
  }

  Widget _item(ImportItem item) => _Line(
        title: item.product.name,
        detail: [
          item.category ?? context.tr('uncategorized'),
          if (item.brand != null) item.brand!,
          if (item.product.barcode != null) item.product.barcode!,
        ].join(' · '),
        value: '${context.number(item.product.stock)} ${context.tr('piece')}\n'
            '${context.money(item.product.salePrice)}',
      );

  Widget _issue(ImportIssue issue, {bool bad = false}) => _Line(
        title: issue.name ?? '–',
        detail: context.tr(issue.reasonKey),
        detailColor: bad ? context.c.danger : null,
        value: context
            .tr('import_row')
            .replaceAll('{n}', '${issue.row}'),
      );
}

class _Line extends StatelessWidget {
  final String title, detail, value;
  final Color? detailColor;
  const _Line({
    required this.title,
    required this.detail,
    required this.value,
    this.detailColor,
  });

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.symmetric(vertical: 10),
        child: Row(
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    title,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: context.t.titleMedium,
                  ),
                  Text(
                    detail,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: context.t.bodySmall!.copyWith(color: detailColor),
                  ),
                ],
              ),
            ),
            const SizedBox(width: Gap.m),
            Text(
              value,
              textAlign: TextAlign.end,
              style: context.t.bodySmall!.copyWith(fontFeatures: tabular),
            ),
          ],
        ),
      );
}
