import 'package:flutter/material.dart';

/// Hareket dili: kısa, sıçramasız ve yalnızca bir değişikliği anlatmak için.
///
/// Cihazda "animasyonları kaldır" açıksa Flutter bu süreleri kendiliğinden
/// yok denecek kadar kısaltır.
class Motion {
  /// Seçim ve vurgu gibi küçük durum değişiklikleri.
  static const fast = Duration(milliseconds: 150);

  /// İçeriğin yer değiştirmesi: sekme, filtre, form alanı.
  static const base = Duration(milliseconds: 240);

  /// Değerin değişimini gözle izletmek: sayı ve grafik.
  static const slow = Duration(milliseconds: 600);

  static const curve = Curves.easeOutCubic;
}

/// Sayıyı eski değerinden yenisine akıtır.
///
/// Değer, sayfa görünmüyorken değişirse (örneğin stok girişi ekranı üstteyken)
/// hareket saklanır ve kullanıcı sayfaya dönünce oynatılır.
class ValueMotion extends StatefulWidget {
  final double value;

  /// İlk görünüşte başlanacak değer; verilmezse ilk değer hareketsiz gelir.
  final double? from;
  final Duration duration;
  final Duration delay;
  final Widget Function(BuildContext context, double value) builder;

  const ValueMotion({
    super.key,
    required num value,
    this.from,
    this.duration = Motion.slow,
    this.delay = Duration.zero,
    required this.builder,
  }) : value = value + 0.0;

  @override
  State<ValueMotion> createState() => _ValueMotionState();
}

class _ValueMotionState extends State<ValueMotion>
    with SingleTickerProviderStateMixin, AutomaticKeepAliveClientMixin {
  /// Geri dönüş geçişi bitmeye yaklaşırken başlasın diye.
  static const _returnDelay = Duration(milliseconds: 250);

  late final _controller = AnimationController(vsync: this);
  late double _begin = widget.from ?? widget.value;
  late double _end = widget.value;
  late bool _pending = _begin != _end;
  Curve _curve = Motion.curve;
  bool _visible = false;
  bool _seen = false;

  // Liste kaydırılıp geri gelindiğinde giriş hareketi yinelenmesin.
  @override
  bool get wantKeepAlive => true;

  double get _current => _controller.value == 1 || _begin == _end
      ? _end
      : _begin + (_end - _begin) * _curve.transform(_controller.value);

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _visible = TickerMode.valuesOf(context).enabled;
    if (_visible) {
      _play(_seen ? _returnDelay : widget.delay);
      _seen = true;
    }
  }

  @override
  void didUpdateWidget(ValueMotion old) {
    super.didUpdateWidget(old);
    if (widget.value == _end) return;
    _begin = _current;
    _end = widget.value;
    _pending = true;
    _controller.value = 0;
    // Görünürlük aynı karede değişmiş olabilir; eski bilgiye güvenilmez.
    _visible = TickerMode.valuesOf(context).enabled;
    if (_visible) _play(Duration.zero);
  }

  void _play(Duration delay) {
    if (!_pending) return;
    _pending = false;
    final total = delay + widget.duration;
    _curve = Interval(
      delay.inMicroseconds / total.inMicroseconds,
      1,
      curve: Motion.curve,
    );
    _controller
      ..duration = total
      ..forward(from: 0);
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    super.build(context);
    return AnimatedBuilder(
      animation: _controller,
      builder: (context, _) => widget.builder(context, _current),
    );
  }
}

/// İçeriği belirirken yumuşatır. Yeniden oynatmak için [key] değiştirilir;
/// eski içerik beklemeden kalktığı için arayüz hızlı kalır.
class FadeIn extends StatefulWidget {
  final Widget child;
  final Duration delay;

  /// Belirirken aşağıdan kaç piksel yükseleceği.
  final double rise;

  const FadeIn({
    super.key,
    required this.child,
    this.delay = Duration.zero,
    this.rise = 0,
  });

  @override
  State<FadeIn> createState() => _FadeInState();
}

class _FadeInState extends State<FadeIn> with SingleTickerProviderStateMixin {
  late final _controller = AnimationController(
    vsync: this,
    duration: widget.delay + Motion.base,
  )..forward();
  late final _progress = CurvedAnimation(
    parent: _controller,
    curve: Interval(
      widget.delay.inMicroseconds / (widget.delay + Motion.base).inMicroseconds,
      1,
      curve: Motion.curve,
    ),
  );

  @override
  void dispose() {
    _progress.dispose();
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => FadeTransition(
    opacity: _progress,
    child: widget.rise == 0
        ? widget.child
        : AnimatedBuilder(
            animation: _progress,
            builder: (_, child) => Transform.translate(
              offset: Offset(0, widget.rise * (1 - _progress.value)),
              child: child,
            ),
            child: widget.child,
          ),
  );
}

/// Parmak altındaki küçük öğeyi hafifçe küçültür: filtre, ikon ve metin
/// düğmeleri. Kaydırma başlarsa bırakır.
class PressScale extends StatefulWidget {
  final Widget child;
  const PressScale({super.key, required this.child});

  /// Düğme temalarında kullanılmak üzere.
  static Widget layer(
    BuildContext context,
    Set<WidgetState> states,
    Widget? child,
  ) => states.contains(WidgetState.disabled)
      ? child ?? const SizedBox.shrink()
      : PressScale(child: child ?? const SizedBox.shrink());

  @override
  State<PressScale> createState() => _PressScaleState();
}

class _PressScaleState extends State<PressScale>
    with SingleTickerProviderStateMixin {
  late final _controller = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 80),
    reverseDuration: Motion.fast,
  );
  late final _scale = Tween<double>(begin: 1, end: .93).animate(_controller);
  Offset? _start;

  void _release() {
    if (_start == null) return;
    _start = null;
    _controller.forward().whenComplete(() {
      if (mounted && _start == null) _controller.reverse();
    });
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Listener(
    behavior: HitTestBehavior.translucent,
    onPointerDown: (e) {
      _start = e.position;
      _controller.forward();
    },
    onPointerMove: (e) {
      if (_start != null && (e.position - _start!).distance > 12) _release();
    },
    onPointerUp: (_) => _release(),
    onPointerCancel: (_) => _release(),
    child: ScaleTransition(scale: _scale, child: widget.child),
  );
}
