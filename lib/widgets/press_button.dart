import 'dart:async';
import 'dart:ui' show PathMetric;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../utils/app_theme.dart';
import 'motion.dart';

/// Düğmenin anlamı; yüz ve kenar rengi buradan gelir.
enum PressTone { primary, stockIn, stockOut, danger, plain }

/// Kaydetme gibi süren işlerde düğmenin üzerinde gösterilen aşama.
enum PressPhase { idle, busy, done }

/// Basınca kenarının üzerine çöken düğme.
///
/// Odak, klavye ve ekran okuyucu davranışı [FilledButton]'dan gelir; burada
/// yalnızca görünüm ve basma hareketi çizilir.
class PressButton extends StatefulWidget {
  final VoidCallback? onPressed;
  final String? label;
  final IconData? icon;
  final PressTone tone;
  final PressPhase phase;

  /// Sade düğmede ikonun ve kenarın alacağı renk.
  final Color? accent;

  /// Basılıyken ikonun kayacağı yön: girişte içeri, çıkışta dışarı.
  final Offset drift;

  /// İkon düğmelerinin adı; [label] yoksa verilmelidir.
  final String? tooltip;

  /// İkon düğmelerinin yüz genişliği ve yüksekliği.
  final double extent;
  final double radius;

  /// Basılı tutulunca [onPressed] giderek hızlanarak yinelensin mi?
  final bool repeats;

  const PressButton({
    super.key,
    required this.onPressed,
    required String this.label,
    this.icon,
    this.tone = PressTone.primary,
    this.phase = PressPhase.idle,
    this.accent,
    this.drift = Offset.zero,
  }) : tooltip = null,
       extent = 48,
       radius = Radii.control,
       repeats = false;

  const PressButton.icon({
    super.key,
    required this.onPressed,
    required IconData this.icon,
    required String this.tooltip,
    this.tone = PressTone.plain,
    this.extent = 48,
    this.radius = Radii.control,
    this.repeats = false,
  }) : label = null,
       phase = PressPhase.idle,
       accent = null,
       drift = Offset.zero;

  /// Stok girişi: ok içeri iner.
  const PressButton.stockIn({
    super.key,
    required this.onPressed,
    required String this.label,
  }) : icon = Icons.south_west,
       tone = PressTone.stockIn,
       phase = PressPhase.idle,
       accent = null,
       drift = const Offset(-3, 3),
       tooltip = null,
       extent = 48,
       radius = Radii.control,
       repeats = false;

  /// Stok çıkışı: ok dışarı çıkar.
  PressButton.stockOut(
    BuildContext context, {
    super.key,
    required this.onPressed,
    required String this.label,
  }) : icon = Icons.north_east,
       tone = PressTone.plain,
       phase = PressPhase.idle,
       accent = context.c.stockOut,
       drift = const Offset(3, -3),
       tooltip = null,
       extent = 48,
       radius = Radii.control,
       repeats = false;

  /// Düğme yüzünün altında görünen kenarın yüksekliği.
  static const depth = 3.0;

  /// Onay işaretinin çizilip okunması için beklenecek süre.
  static Future<void> showDone(BuildContext context) =>
      MediaQuery.disableAnimationsOf(context)
      ? Future.value()
      : Future.delayed(const Duration(milliseconds: 450));

  @override
  State<PressButton> createState() => _PressButtonState();
}

class _PressButtonState extends State<PressButton>
    with SingleTickerProviderStateMixin {
  late final _press = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 70),
    reverseDuration: Motion.fast,
  );
  final _states = WidgetStatesController();
  Timer? _repeat;
  bool _down = false;

  @override
  void initState() {
    super.initState();
    _states.addListener(_sync);
  }

  @override
  void didUpdateWidget(PressButton old) {
    super.didUpdateWidget(old);
    if (widget.onPressed == null) _stopRepeat();
  }

  @override
  void dispose() {
    _repeat?.cancel();
    _states.dispose();
    _press.dispose();
    super.dispose();
  }

  void _sync() {
    final down =
        _repeat != null || _states.value.contains(WidgetState.pressed);
    if (down == _down) return;
    _down = down;
    // Hızlı dokunuşta da düğme önce tam iner, sonra kalkar.
    final sinking = _press.forward();
    if (!down) {
      sinking.whenComplete(() {
        if (mounted && !_down) _press.reverse();
      });
    }
  }

  void _startRepeat() {
    var wait = 110;
    void step() {
      final action = widget.onPressed;
      if (action == null) return _stopRepeat();
      if (wait > 60) HapticFeedback.selectionClick();
      action();
      _repeat = Timer(Duration(milliseconds: wait), step);
      if (wait > 30) wait -= 8;
    }

    _repeat = Timer(Duration.zero, step);
    _sync();
  }

  void _stopRepeat() {
    if (_repeat == null) return;
    _repeat!.cancel();
    _repeat = null;
    _sync();
  }

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    final live = widget.onPressed != null || widget.phase != PressPhase.idle;
    final plain = widget.tone == PressTone.plain;
    final accent = widget.accent;

    Color shade(Color color) => Color.lerp(color, Colors.black, .38)!;
    final fill = switch (widget.tone) {
      PressTone.primary => c.brand,
      PressTone.stockIn => c.stockIn,
      PressTone.stockOut => c.stockOut,
      PressTone.danger => c.danger,
      PressTone.plain => c.surface,
    };
    final ink = !live
        ? c.inkMuted.withValues(alpha: .6)
        : plain
        ? c.ink
        : widget.tone == PressTone.danger
        ? Theme.of(context).colorScheme.onError
        : c.onBrand;
    final face = live ? fill : c.sunken;
    final edge = !live
        ? c.line
        : plain
        ? Color.lerp(c.line, accent ?? c.inkMuted, accent == null ? .4 : .6)!
        : shade(fill);

    final icon = widget.icon == null
        ? null
        : AnimatedBuilder(
            animation: _press,
            builder: (_, child) => Transform.translate(
              offset: widget.drift * _press.value,
              child: child,
            ),
            child: Icon(
              widget.icon,
              size: widget.label == null ? 24 : 18,
              color: live ? accent ?? ink : ink,
              semanticLabel: widget.tooltip,
            ),
          );
    final content = widget.label == null
        ? icon!
        : Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (icon != null) ...[icon, const SizedBox(width: Gap.s)],
              Flexible(child: Text(widget.label!, textAlign: TextAlign.center)),
            ],
          );

    final small = widget.label == null;
    Widget button = FilledButton(
      statesController: _states,
      clipBehavior: Clip.none,
      onPressed: widget.phase != PressPhase.idle || widget.onPressed == null
          ? null
          : () {
              if (widget.repeats) HapticFeedback.selectionClick();
              widget.onPressed!();
            },
      onLongPress: widget.repeats && widget.onPressed != null
          ? _startRepeat
          : null,
      style: ButtonStyle(
        elevation: const WidgetStatePropertyAll(0),
        splashFactory: NoSplash.splashFactory,
        overlayColor: const WidgetStatePropertyAll(Colors.transparent),
        backgroundColor: const WidgetStatePropertyAll(Colors.transparent),
        foregroundColor: WidgetStatePropertyAll(ink),
        textStyle: WidgetStatePropertyAll(context.t.labelLarge),
        visualDensity: VisualDensity.standard,
        shape: WidgetStatePropertyAll(
          RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(widget.radius),
          ),
        ),
        minimumSize: WidgetStatePropertyAll(
          Size(small ? widget.extent : 64, widget.extent + PressButton.depth),
        ),
        padding: WidgetStatePropertyAll(
          small
              ? EdgeInsets.zero
              : EdgeInsets.symmetric(
                  horizontal: icon == null ? 18 : Gap.m,
                  vertical: Gap.s,
                ),
        ),
        backgroundBuilder: (_, states, child) => CustomPaint(
          painter: _KeyPainter(
            press: _press,
            face: face,
            edge: edge,
            line: plain || !live ? c.line : null,
            focus: states.contains(WidgetState.focused) ? c.ink : null,
            radius: widget.radius,
          ),
          child: Padding(
            padding: const EdgeInsets.only(bottom: PressButton.depth),
            child: AnimatedBuilder(
              animation: _press,
              builder: (_, child) => Transform.translate(
                offset: Offset(0, PressButton.depth * _press.value),
                child: child,
              ),
              child: child,
            ),
          ),
        ),
      ),
      child: _Phase(phase: widget.phase, color: ink, child: content),
    );
    if (widget.repeats) {
      button = Listener(
        onPointerUp: (_) => _stopRepeat(),
        onPointerCancel: (_) => _stopRepeat(),
        child: button,
      );
    }
    return widget.tooltip == null
        ? button
        : Tooltip(
            message: widget.tooltip,
            excludeFromSemantics: true,
            // Basılı tutma saymaya ayrılmışsa ipucu onu kapmasın.
            triggerMode: widget.repeats ? TooltipTriggerMode.manual : null,
            child: button,
          );
  }
}

/// Alttaki kenarı ve üzerinde inip kalkan yüzü çizer.
class _KeyPainter extends CustomPainter {
  final Animation<double> press;
  final Color face, edge;
  final Color? line, focus;
  final double radius;

  _KeyPainter({
    required this.press,
    required this.face,
    required this.edge,
    required this.line,
    required this.focus,
    required this.radius,
  }) : super(repaint: press);

  @override
  void paint(Canvas canvas, Size size) {
    const depth = PressButton.depth;
    final corner = Radius.circular(radius);
    final top = depth * press.value;
    final height = size.height - depth;
    canvas.drawRRect(
      RRect.fromLTRBR(0, top, size.width, size.height, corner),
      Paint()..color = edge,
    );
    final rect = RRect.fromLTRBR(0, top, size.width, top + height, corner);
    canvas.drawRRect(
      rect,
      Paint()..color = Color.lerp(face, edge, .12 * press.value)!,
    );
    if (line != null) {
      canvas.drawRRect(
        rect.deflate(.5),
        Paint()
          ..style = PaintingStyle.stroke
          ..color = line!,
      );
    }
    if (focus != null) {
      canvas.drawRRect(
        RRect.fromLTRBR(0, top, size.width, size.height, corner).inflate(2),
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 2
          ..color = focus!,
      );
    }
  }

  @override
  bool shouldRepaint(_KeyPainter old) =>
      old.face != face ||
      old.edge != edge ||
      old.line != line ||
      old.focus != focus ||
      old.radius != radius;
}

/// Yazının yerine bekleme halkası ya da çizilen onay işareti koyar; genişlik
/// değişmez.
class _Phase extends StatelessWidget {
  final PressPhase phase;
  final Color color;
  final Widget child;
  const _Phase({required this.phase, required this.color, required this.child});

  @override
  Widget build(BuildContext context) => Stack(
    alignment: Alignment.center,
    children: [
      AnimatedOpacity(
        opacity: phase == PressPhase.idle ? 1 : 0,
        // Yazı giderken beklemez, dönerken yumuşar.
        duration: phase == PressPhase.idle ? Motion.fast : Duration.zero,
        child: child,
      ),
      if (phase == PressPhase.busy)
        SizedBox.square(
          dimension: 20,
          child: CircularProgressIndicator(strokeWidth: 2, color: color),
        ),
      if (phase == PressPhase.done)
        TweenAnimationBuilder<double>(
          tween: Tween(begin: 0, end: 1),
          duration: const Duration(milliseconds: 260),
          curve: Motion.curve,
          builder: (_, t, __) => CustomPaint(
            size: const Size.square(24),
            painter: _CheckPainter(t, color),
          ),
        ),
    ],
  );
}

class _CheckPainter extends CustomPainter {
  final double progress;
  final Color color;
  const _CheckPainter(this.progress, this.color);

  @override
  void paint(Canvas canvas, Size size) {
    final PathMetric line = (Path()
          ..moveTo(size.width * .18, size.height * .54)
          ..lineTo(size.width * .42, size.height * .77)
          ..lineTo(size.width * .84, size.height * .26))
        .computeMetrics()
        .first;
    canvas.drawPath(
      line.extractPath(0, line.length * progress),
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2.6
        ..strokeCap = StrokeCap.round
        ..strokeJoin = StrokeJoin.round
        ..color = color,
    );
  }

  @override
  bool shouldRepaint(_CheckPainter old) =>
      old.progress != progress || old.color != color;
}
