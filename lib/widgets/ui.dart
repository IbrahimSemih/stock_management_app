import 'dart:io';
import 'package:flutter/material.dart';
import '../l10n/app_localizations.dart';
import '../models/product.dart';
import '../utils/app_theme.dart';
import '../utils/stock_stats.dart';
import 'press_button.dart';

/// Gölgesiz, ince çerçeveli yüzey. Satırları gruplamak için kullanılır.
class Panel extends StatelessWidget {
  final Widget child;
  final EdgeInsetsGeometry padding;

  const Panel({super.key, required this.child, this.padding = EdgeInsets.zero});

  /// Aralarında ayırıcı çizgi olan satırlar.
  factory Panel.rows(List<Widget> rows, {Key? key, double indent = Gap.l}) =>
      Panel(
        key: key,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            for (var i = 0; i < rows.length; i++) ...[
              if (i > 0) Divider(indent: indent),
              rows[i],
            ],
          ],
        ),
      );

  @override
  Widget build(BuildContext context) => Material(
        color: context.c.surface,
        clipBehavior: Clip.antiAlias,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(Radii.panel),
          side: BorderSide(color: context.c.line),
        ),
        child: Padding(padding: padding, child: child),
      );
}

class SectionTitle extends StatelessWidget {
  final String title;
  final String? action;
  final VoidCallback? onAction;

  const SectionTitle(this.title, {super.key, this.action, this.onAction});

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.only(top: Gap.xl, bottom: Gap.s),
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 32),
          child: Row(
            children: [
              Expanded(
                child: Semantics(
                  header: true,
                  child: Text(title, style: context.t.titleSmall),
                ),
              ),
              if (action != null)
                TextButton(onPressed: onAction, child: Text(action!)),
            ],
          ),
        ),
      );
}

/// Ayar ve işlem satırı.
class ActionRow extends StatelessWidget {
  final IconData icon;
  final String title;
  final String? subtitle;
  final String? value;
  final Widget? trailing;
  final VoidCallback? onTap;
  final bool destructive;

  const ActionRow({
    super.key,
    required this.icon,
    required this.title,
    this.subtitle,
    this.value,
    this.trailing,
    this.onTap,
    this.destructive = false,
  });

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    final color = destructive ? c.danger : c.ink;
    return InkWell(
      onTap: onTap,
      child: ConstrainedBox(
        constraints: const BoxConstraints(minHeight: 56),
        child: Padding(
          padding: const EdgeInsets.symmetric(
            horizontal: Gap.l,
            vertical: Gap.s,
          ),
          child: Row(
            children: [
              Icon(icon, size: 22, color: destructive ? c.danger : c.inkMuted),
              const SizedBox(width: Gap.l),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      title,
                      style: context.t.titleMedium!.copyWith(color: color),
                    ),
                    if (subtitle != null)
                      Text(subtitle!, style: context.t.bodySmall),
                  ],
                ),
              ),
              if (value != null) ...[
                const SizedBox(width: Gap.m),
                ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 170),
                  child: Text(
                    value!,
                    overflow: TextOverflow.ellipsis,
                    style: context.t.bodyMedium!.copyWith(color: c.inkMuted),
                  ),
                ),
              ],
              if (trailing != null) ...[
                const SizedBox(width: Gap.s),
                trailing!,
              ] else if (onTap != null && !destructive) ...[
                const SizedBox(width: Gap.xs),
                Icon(Icons.chevron_right, size: 20, color: c.inkMuted),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

/// Stok durumu: yalnızca renge dayanmaz, ikon ve metin de taşır.
class StockLevelTag extends StatelessWidget {
  final StockLevel level;
  const StockLevelTag(this.level, {super.key});

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    final (color, soft, icon, key) = switch (level) {
      StockLevel.out => (c.danger, c.dangerSoft, Icons.block, 'out_of_stock'),
      StockLevel.low => (
          c.stockOut,
          c.stockOutSoft,
          Icons.arrow_downward,
          'low_stock',
        ),
      StockLevel.ok => (c.stockIn, c.stockInSoft, Icons.check, 'in_stock'),
    };
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
      decoration: BoxDecoration(
        color: soft,
        borderRadius: BorderRadius.circular(4),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 12, color: color),
          const SizedBox(width: Gap.xs),
          Text(
            context.tr(key),
            maxLines: 1,
            softWrap: false,
            style: context.t.labelSmall!.copyWith(color: color),
          ),
        ],
      ),
    );
  }
}

/// Ürün görseli; görsel yoksa adın baş harfi.
class ProductThumb extends StatelessWidget {
  final Product product;
  final double size;

  /// Sayfalar arasında aynı ürünün görseli yerine taşınsın mı?
  final bool hero;

  const ProductThumb(
    this.product, {
    super.key,
    this.size = 44,
    this.hero = false,
  });

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    final initial = product.name.trim();
    // Harf, geçiş sırasında kutuyla birlikte ölçeklenir.
    final fallback = FittedBox(
      child: SizedBox.square(
        dimension: size,
        child: Center(
          child: Text(
            initial.isEmpty ? '?' : initial.characters.first.toUpperCase(),
            style: context.t.titleMedium!.copyWith(
              color: c.inkMuted,
              fontSize: size * .4,
              fontWeight: FontWeight.w600,
            ),
          ),
        ),
      ),
    );
    final thumb = ExcludeSemantics(
      child: Container(
        width: size,
        height: size,
        clipBehavior: Clip.antiAlias,
        decoration: BoxDecoration(
          color: c.sunken,
          borderRadius: BorderRadius.circular(Radii.control),
        ),
        child: product.imagePath == null
            ? fallback
            : ProductImage(product.imagePath!, fallback: fallback),
      ),
    );
    return hero && product.id != null
        ? Hero(
            tag: 'product-${product.id}',
            child: Material(type: MaterialType.transparency, child: thumb),
          )
        : thumb;
  }
}

class ProductImage extends StatelessWidget {
  final String path;
  final Widget fallback;
  const ProductImage(this.path, {super.key, required this.fallback});

  @override
  Widget build(BuildContext context) {
    Widget onError(BuildContext _, Object _, StackTrace? _) => fallback;
    return path.startsWith('http')
        ? Image.network(path, fit: BoxFit.cover, errorBuilder: onError)
        : Image.file(File(path), fit: BoxFit.cover, errorBuilder: onError);
  }
}

class EmptyState extends StatelessWidget {
  final IconData icon;
  final String title;
  final String? message;
  final String? action;
  final VoidCallback? onAction;

  /// Asıl düğmenin altındaki ikinci seçenek.
  final String? secondary;
  final VoidCallback? onSecondary;

  const EmptyState({
    super.key,
    required this.icon,
    required this.title,
    this.message,
    this.action,
    this.onAction,
    this.secondary,
    this.onSecondary,
  });

  @override
  Widget build(BuildContext context) => Center(
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(Gap.xxl),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(icon, size: 40, color: context.c.inkMuted),
              const SizedBox(height: Gap.l),
              Text(
                title,
                textAlign: TextAlign.center,
                style: context.t.titleLarge,
              ),
              if (message != null) ...[
                const SizedBox(height: Gap.xs),
                Text(
                  message!,
                  textAlign: TextAlign.center,
                  style: context.t.bodyMedium!
                      .copyWith(color: context.c.inkMuted),
                ),
              ],
              if (action != null) ...[
                const SizedBox(height: Gap.xl),
                PressButton(onPressed: onAction, label: action!),
              ],
              if (secondary != null) ...[
                const SizedBox(height: Gap.s),
                TextButton(onPressed: onSecondary, child: Text(secondary!)),
              ],
            ],
          ),
        ),
      );
}

void showMessage(
  BuildContext context,
  String message, {
  bool error = false,
  String? action,
  VoidCallback? onAction,
}) =>
    showMessageOn(
      ScaffoldMessenger.of(context),
      message,
      error: error,
      action: action,
      onAction: onAction,
    );

/// Sayfası kapanmış olabilecek işlemler için: [messenger] önceden alınır.
void showMessageOn(
  ScaffoldMessengerState messenger,
  String message, {
  bool error = false,
  String? action,
  VoidCallback? onAction,
}) {
  if (!messenger.mounted) return;
  messenger.hideCurrentSnackBar();
  messenger.showSnackBar(
    SnackBar(
      backgroundColor: error ? AppColors.light.danger : null,
      duration: Duration(seconds: action != null ? 6 : (error ? 5 : 3)),
      persist: false,
      content: Text(message),
      action: action == null
          ? null
          : SnackBarAction(label: action, onPressed: onAction ?? () {}),
    ),
  );
}

Future<bool> confirm(
  BuildContext context, {
  required String title,
  required String message,
  required String action,
  bool destructive = true,
}) async {
  final result = await showDialog<bool>(
    context: context,
    builder: (ctx) => AlertDialog(
      title: Text(title),
      content: Text(message),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(ctx, false),
          child: Text(context.tr('cancel')),
        ),
        PressButton(
          tone: destructive ? PressTone.danger : PressTone.primary,
          onPressed: () => Navigator.pop(ctx, true),
          label: action,
        ),
      ],
    ),
  );
  return result ?? false;
}

/// Tek satırlık metin ister; iptal edilirse null döner.
Future<String?> promptText(
  BuildContext context, {
  required String title,
  required String label,
  required String action,
  String initial = '',
  TextInputType? keyboardType,
  int? maxLength,
}) =>
    showDialog<String>(
      context: context,
      builder: (_) => _PromptDialog(
        title: title,
        label: label,
        action: action,
        initial: initial,
        keyboardType: keyboardType,
        maxLength: maxLength,
      ),
    );

class _PromptDialog extends StatefulWidget {
  final String title, label, action, initial;
  final TextInputType? keyboardType;
  final int? maxLength;
  const _PromptDialog({
    required this.title,
    required this.label,
    required this.action,
    required this.initial,
    this.keyboardType,
    this.maxLength,
  });

  @override
  State<_PromptDialog> createState() => _PromptDialogState();
}

class _PromptDialogState extends State<_PromptDialog> {
  late final _controller = TextEditingController(text: widget.initial);
  bool _missing = false;

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  void _submit() {
    final value = _controller.text.trim();
    if (value.isEmpty) return setState(() => _missing = true);
    Navigator.pop(context, value);
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
        title: Text(widget.title),
        content: TextField(
          controller: _controller,
          autofocus: true,
          keyboardType: widget.keyboardType,
          maxLength: widget.maxLength,
          textCapitalization: TextCapitalization.sentences,
          onSubmitted: (_) => _submit(),
          decoration: InputDecoration(
            labelText: widget.label,
            errorText: _missing ? context.tr('required_field') : null,
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: Text(context.tr('cancel')),
          ),
          PressButton(onPressed: _submit, label: widget.action),
        ],
      );
}

/// Alttan açılan tekli seçim listesi.
Future<T?> chooseOne<T>(
  BuildContext context, {
  required String title,
  required List<({T value, String label, String? detail})> options,
  required T? selected,
}) =>
    showModalBottomSheet<T>(
      context: context,
      isScrollControlled: true,
      builder: (ctx) => SafeArea(
        child: ConstrainedBox(
          constraints: BoxConstraints(
            maxHeight: MediaQuery.sizeOf(ctx).height * .7,
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(Gap.l, 0, Gap.l, Gap.s),
                child: Text(title, style: ctx.t.titleLarge),
              ),
              Flexible(
                child: ListView(
                  shrinkWrap: true,
                  children: [
                    for (final o in options)
                      ListTile(
                        title: Text(o.label),
                        subtitle: o.detail == null ? null : Text(o.detail!),
                        selected: o.value == selected,
                        selectedColor: ctx.c.brand,
                        trailing: o.value == selected
                            ? Icon(Icons.check, color: ctx.c.brand)
                            : null,
                        onTap: () => Navigator.pop(ctx, o.value),
                      ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
