import 'package:flutter/foundation.dart';
import '../l10n/app_localizations.dart';
import '../services/stock_reminder.dart';
import '../utils/stock_stats.dart';
import 'auth_provider.dart';
import 'inventory/product_provider.dart';
import 'settings_provider.dart';

/// Günlük stok hatırlatmasını kayıtlarla ve ayarlarla uyumlu tutar.
///
/// Stok yalnızca uygulamadan değiştiği için bildirimin metni, her değişiklikte
/// yeniden yazılarak güncel kalır. Azalan ürün yoksa bildirim kurulmaz.
class ReminderProvider with ChangeNotifier {
  ReminderProvider({
    required AuthProvider auth,
    required ProductProvider products,
    required SettingsProvider settings,
    StockReminder? reminder,
  })  : _auth = auth,
        _products = products,
        _settings = settings,
        _reminder = reminder ?? StockReminder() {
    for (final source in [_auth, _products, _settings]) {
      source.addListener(_update);
    }
    _reminder.onOpened = _open;
    _reminder.launchedApp().then((opened) {
      if (opened) _open();
    }, onError: (Object e) => debugPrint('Reminder unavailable: $e'));
    _update();
  }

  final AuthProvider _auth;
  final ProductProvider _products;
  final SettingsProvider _settings;
  final StockReminder _reminder;

  /// En son kurulan bildirim; değişmediyse yeniden kurulmaz.
  Object? _current;
  Future<void> _work = Future.value();
  bool _opened = false;
  bool _disposed = false;

  /// Testler için: sıradaki işlemlerin bitmesi.
  @visibleForTesting
  Future<void> get idle => _work;

  @override
  void dispose() {
    _disposed = true;
    for (final source in [_auth, _products, _settings]) {
      source.removeListener(_update);
    }
    super.dispose();
  }

  void _open() {
    if (_disposed) return;
    _opened = true;
    notifyListeners();
  }

  /// Bildirime dokunulduysa bir kez true döner.
  bool takeOpened() {
    final opened = _opened;
    _opened = false;
    return opened;
  }

  /// Hatırlatmayı açar; bildirim izni verilmediyse açmaz ve false döner.
  Future<bool> enable() async {
    if (!await _reminder.askPermission()) return false;
    await _settings.setReminderEnabled(true);
    return true;
  }

  void _update() {
    if (!_settings.isLoaded) return;
    final signedOut = _auth.isFirebaseInitialized && _auth.user == null;
    final Object? wanted;
    if (!_settings.reminderEnabled || signedOut) {
      wanted = null;
    } else if (!_products.isLoaded) {
      return; // Ürünler okunana dek önceden kurulan bildirim geçerlidir.
    } else {
      wanted = _message();
    }
    if (wanted == _current && _applied) return;
    _applied = true;
    _current = wanted;
    _work = _work.then((_) => _apply(wanted)).catchError((Object e) {
      debugPrint('Reminder error: $e');
      _applied = false; // Sonraki değişiklikte yeniden denenir.
    });
  }

  /// Uygulama her açıldığında bir kez yeniden kurulur; saat dilimi değişmiş
  /// olabilir.
  bool _applied = false;

  _Message? _message() {
    final low = productsNeedingStock(
      _products.products,
      _settings.lowStockThreshold,
    );
    if (low.isEmpty) return null;
    final l10n = AppLocalizations(_settings.locale);
    final names = low.take(3).map((p) => p.name).join(', ');
    final rest = low.length - 3;
    return (
      minutes: _settings.reminderMinutes,
      title: l10n.tr('reminder_title').replaceAll('{n}', '${low.length}'),
      body: rest > 0
          ? l10n
              .tr('reminder_more')
              .replaceAll('{names}', names)
              .replaceAll('{n}', '$rest')
          : names,
      channel: l10n.tr('low_stock_alerts'),
    );
  }

  Future<void> _apply(Object? wanted) => switch (wanted) {
        final _Message m => _reminder.schedule(
            minutes: m.minutes,
            title: m.title,
            body: m.body,
            channelName: m.channel,
          ),
        _ => _reminder.cancel(),
      };
}

typedef _Message = ({int minutes, String title, String body, String channel});
