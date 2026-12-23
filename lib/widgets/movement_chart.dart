import 'package:flutter/material.dart';
import '../l10n/app_localizations.dart';
import '../utils/app_theme.dart';
import '../utils/formatters.dart';
import '../utils/stock_stats.dart';
import 'motion.dart';

/// Giriş/çıkış hareketlerinin yan yana çubuk grafiği.
/// Bir güne dokunulduğunda değerleri başlıkta gösterir.
class MovementChart extends StatefulWidget {
  final List<MovementBucket> buckets;
  const MovementChart(this.buckets, {super.key});

  @override
  State<MovementChart> createState() => _MovementChartState();
}

class _MovementChartState extends State<MovementChart> {
  int? _picked;

  @override
  void didUpdateWidget(MovementChart old) {
    super.didUpdateWidget(old);
    if (old.buckets.length != widget.buckets.length) _picked = null;
  }

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    final buckets = widget.buckets;
    var peak = 1, sumIn = 0, sumOut = 0;
    for (final b in buckets) {
      if (b.stockIn > peak) peak = b.stockIn;
      if (b.stockOut > peak) peak = b.stockOut;
      sumIn += b.stockIn;
      sumOut += b.stockOut;
    }
    final picked = _picked == null ? null : buckets[_picked!];
    String range(MovementBucket b) => b.start == b.end
        ? context.shortDay(b.start)
        : '${context.shortDay(b.start)} – ${context.shortDay(b.end)}';

    Widget bar(int i, int value, Color color, Alignment side) => Expanded(
      child: Align(
        alignment: side,
        child: ValueMotion(
          value: value / peak,
          from: 0,
          delay: Duration(milliseconds: 30 * i),
          builder: (_, height) => FractionallySizedBox(
            heightFactor: height,
            child: AnimatedContainer(
              duration: Motion.fast,
              constraints: const BoxConstraints(maxWidth: 14),
              decoration: BoxDecoration(
                // Bir gün seçiliyken diğerleri geri çekilir.
                color: _picked == null || _picked == i
                    ? color
                    : color.withValues(alpha: .35),
                borderRadius: const BorderRadius.vertical(
                  top: Radius.circular(3),
                ),
              ),
            ),
          ),
        ),
      ),
    );

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            Expanded(
              child: _Legend(
                context.tr('in_movement'),
                picked?.stockIn ?? sumIn,
                c.stockIn,
              ),
            ),
            Expanded(
              child: _Legend(
                context.tr('out_movement'),
                picked?.stockOut ?? sumOut,
                c.stockOut,
              ),
            ),
            Text(
              picked == null ? context.tr('total') : range(picked),
              style: context.t.labelSmall,
            ),
          ],
        ),
        const SizedBox(height: Gap.l),
        SizedBox(
          height: 112,
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              for (var i = 0; i < buckets.length; i++)
                Expanded(
                  child: Semantics(
                    button: true,
                    label:
                        '${range(buckets[i])}: '
                        '${context.tr('in_movement')} ${buckets[i].stockIn}, '
                        '${context.tr('out_movement')} ${buckets[i].stockOut}',
                    child: InkWell(
                      borderRadius: BorderRadius.circular(4),
                      onTap: () =>
                          setState(() => _picked = _picked == i ? null : i),
                      child: Ink(
                        decoration: BoxDecoration(
                          color: _picked == i ? c.sunken : null,
                          borderRadius: BorderRadius.circular(4),
                        ),
                        padding: const EdgeInsets.symmetric(horizontal: 4),
                        child: Row(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            bar(
                              i,
                              buckets[i].stockIn,
                              c.stockIn,
                              Alignment.bottomRight,
                            ),
                            const SizedBox(width: 2),
                            bar(
                              i,
                              buckets[i].stockOut,
                              c.stockOut,
                              Alignment.bottomLeft,
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
            ],
          ),
        ),
        const Divider(),
        const SizedBox(height: Gap.xs),
        ExcludeSemantics(
          child: Row(
            children: [
              for (var i = 0; i < buckets.length; i++)
                Expanded(
                  child: Text(
                    // Etiketler sığsın diye uzun aralıklarda biri atlanır.
                    buckets.length <= 7 || i.isEven
                        ? '${buckets[i].start.day}'
                        : '',
                    textAlign: TextAlign.center,
                    style: context.t.labelSmall,
                  ),
                ),
            ],
          ),
        ),
      ],
    );
  }
}

class _Legend extends StatelessWidget {
  final String label;
  final int value;
  final Color color;
  const _Legend(this.label, this.value, this.color);

  @override
  Widget build(BuildContext context) => Row(
    children: [
      Container(
        width: 10,
        height: 10,
        decoration: BoxDecoration(
          color: color,
          borderRadius: BorderRadius.circular(2),
        ),
      ),
      const SizedBox(width: 6),
      Flexible(child: Text(label, style: context.t.bodySmall)),
      const SizedBox(width: 6),
      Text(
        context.number(value),
        style: context.t.titleSmall!.copyWith(fontFeatures: tabular),
      ),
    ],
  );
}
