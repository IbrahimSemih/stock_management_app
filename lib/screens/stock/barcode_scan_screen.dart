import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:mobile_scanner/mobile_scanner.dart';
import 'package:provider/provider.dart';
import '../../l10n/app_localizations.dart';
import '../../providers/inventory/product_provider.dart';
import '../../utils/app_theme.dart';
import '../../utils/constants.dart';
import '../../widgets/ui.dart';

class BarcodeScanScreen extends StatefulWidget {
  /// true ise ürün aramaz, okunan kodu çağıran sayfaya döndürür.
  final bool pickOnly;
  const BarcodeScanScreen({super.key, this.pickOnly = false});

  @override
  State<BarcodeScanScreen> createState() => _BarcodeScanScreenState();
}

class _BarcodeScanScreenState extends State<BarcodeScanScreen> {
  final _controller = MobileScannerController();
  bool _busy = false;

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  Future<void> _handle(String code) async {
    if (_busy || code.isEmpty) return;
    _busy = true;
    HapticFeedback.mediumImpact();
    if (widget.pickOnly) return Navigator.pop(context, code);

    final product = context
        .read<ProductProvider>()
        .products
        .where((p) => p.barcode == code)
        .firstOrNull;
    if (product != null) {
      Navigator.pushReplacementNamed(
        context,
        AppConstants.routeProductDetail,
        arguments: {'productId': product.id},
      );
      return;
    }
    final create = await confirm(
      context,
      title: context.tr('product_not_found'),
      message: '$code\n${context.tr('barcode_unknown_hint')}',
      action: context.tr('create_product'),
      destructive: false,
    );
    if (!mounted) return;
    if (create) {
      Navigator.pushReplacementNamed(
        context,
        AppConstants.routeProductEdit,
        arguments: {'productId': null, 'barcode': code},
      );
    } else {
      _busy = false;
    }
  }

  Future<void> _manual() async {
    if (_busy) return;
    // Pencere açıkken kamera okursa tarayıcı yerine pencere kapanırdı.
    _busy = true;
    final code = await promptText(
      context,
      title: context.tr('enter_barcode'),
      label: context.tr('barcode'),
      action: context.tr(widget.pickOnly ? 'use_code' : 'search'),
    );
    _busy = false;
    if (code != null && mounted) await _handle(code);
  }

  @override
  Widget build(BuildContext context) => Scaffold(
        backgroundColor: Colors.black,
        appBar: AppBar(
          backgroundColor: Colors.black,
          foregroundColor: Colors.white,
          systemOverlayStyle: SystemUiOverlayStyle.light,
          title: Text(
            context.tr('scan_barcode'),
            style: context.t.titleLarge!.copyWith(color: Colors.white),
          ),
          actions: [
            ValueListenableBuilder(
              valueListenable: _controller,
              builder: (context, state, _) => IconButton(
                tooltip: context.tr('flashlight'),
                onPressed: state.torchState == TorchState.unavailable
                    ? null
                    : _controller.toggleTorch,
                icon: Icon(
                  state.torchState == TorchState.on
                      ? Icons.flashlight_on
                      : Icons.flashlight_off,
                ),
              ),
            ),
          ],
        ),
        body: Column(
          children: [
            Expanded(
              child: MobileScanner(
                controller: _controller,
                onDetect: (capture) {
                  final code = capture.barcodes.firstOrNull?.rawValue;
                  if (code != null) _handle(code);
                },
                errorBuilder: (context, _) => Center(
                  child: Padding(
                    padding: const EdgeInsets.all(Gap.xxl),
                    child: Text(
                      context.tr('camera_unavailable'),
                      textAlign: TextAlign.center,
                      style:
                          context.t.bodyLarge!.copyWith(color: Colors.white),
                    ),
                  ),
                ),
                overlayBuilder: (_, __) => const Center(child: ScanFrame()),
              ),
            ),
            SafeArea(
              top: false,
              child: Padding(
                padding: const EdgeInsets.all(Gap.l),
                child: Column(
                  children: [
                    Text(
                      context.tr('point_camera'),
                      style:
                          context.t.bodyMedium!.copyWith(color: Colors.white),
                    ),
                    const SizedBox(height: Gap.s),
                    TextButton.icon(
                      style: TextButton.styleFrom(
                        foregroundColor: Colors.white,
                      ),
                      onPressed: _manual,
                      icon: const Icon(Icons.keyboard_outlined, size: 20),
                      label: Text(context.tr('enter_barcode')),
                    ),
                  ],
                ),
              ),
            ),
          ],
        ),
      );
}

/// Barkodun hizalanacağı çerçeve; gezen çizgi taramanın sürdüğünü gösterir.
class ScanFrame extends StatefulWidget {
  const ScanFrame({super.key});

  @override
  State<ScanFrame> createState() => _ScanFrameState();
}

class _ScanFrameState extends State<ScanFrame>
    with SingleTickerProviderStateMixin {
  late final _controller = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 1800),
    value: .5,
  );
  late final _line = _controller.drive(
    AlignmentTween(
      begin: const Alignment(0, -.8),
      end: const Alignment(0, .8),
    ).chain(CurveTween(curve: Curves.easeInOut)),
  );

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    // Sürekli hareket istemeyenlerde çizgi ortada sabit kalır.
    if (MediaQuery.disableAnimationsOf(context)) {
      _controller
        ..stop()
        ..value = .5;
    } else if (!_controller.isAnimating) {
      _controller.repeat(reverse: true);
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Container(
        width: 280,
        height: 170,
        padding: const EdgeInsets.symmetric(horizontal: Gap.l),
        decoration: BoxDecoration(
          border: Border.all(color: Colors.white, width: 2),
          borderRadius: BorderRadius.circular(Radii.panel),
        ),
        child: AlignTransition(
          alignment: _line,
          child: Container(height: 2, color: AppColors.dark.brand),
        ),
      );
}
