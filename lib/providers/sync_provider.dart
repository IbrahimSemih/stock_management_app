import 'dart:async';
import 'dart:io';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../services/inventory_repository.dart';
import '../services/sync_service.dart';
import '../services/user_data.dart';
import '../utils/constants.dart';

/// Bulut kopyasının durumunu ekranlara taşır. Ayar ve son yükleme zamanı
/// hesaba özeldir; oturum değişince yeni hesabınkiler okunur.
///
/// Kopya açıkken kayıtlardaki değişiklikler kısa bir beklemeden sonra
/// kendiliğinden yüklenir. Bağlantı yoksa sonraki değişiklikte, uygulamaya
/// dönünce ya da bir süre sonra yeniden denenir.
class SyncProvider with ChangeNotifier {
  SyncProvider({
    SyncService? service,
    FirebaseAuth? auth,
    InventoryRepository? repository,
    this.delay = const Duration(seconds: 8),
  })  : _service = service ?? SyncService(),
        _repository = repository ??
            InventoryRepository(
              account: () => (auth ?? FirebaseAuth.instance).currentUser?.uid,
            ),
        _givenAuth = auth {
    try {
      final auth = _givenAuth ?? FirebaseAuth.instance;
      _load(auth.currentUser?.uid);
      _accountChanges =
          auth.authStateChanges().listen((user) => _load(user?.uid));
      _recordChanges = _repository.changes.listen((_) => markChanged());
      _lifecycle = AppLifecycleListener(onHide: flush, onResume: flush);
    } catch (e) {
      debugPrint('Sync unavailable: $e');
    }
  }

  final SyncService _service;
  final FirebaseAuth? _givenAuth;
  final InventoryRepository _repository;

  /// Art arda yapılan değişiklikler birlikte yüklensin diye beklenen süre.
  final Duration delay;
  static const _retryDelay = Duration(minutes: 2);

  StreamSubscription<User?>? _accountChanges;
  StreamSubscription<void>? _recordChanges;
  AppLifecycleListener? _lifecycle;
  Timer? _timer;
  Future<void>? _running;

  /// Her değişiklikte artar; yükleme sürerken gelen değişiklik kaçmasın.
  int _revision = 0;
  bool _hasPending = false;
  CloudCopy? _conflict;

  /// Ayarları okunan hesap.
  String? _account;

  bool _isSyncEnabled = false;
  bool _isSyncing = false;
  DateTime? _lastSyncTime;

  bool get isSyncEnabled => _isSyncEnabled;
  bool get isSyncing => _isSyncing;
  DateTime? get lastSyncTime => _lastSyncTime;

  /// Buluta henüz yüklenmemiş değişiklik var.
  bool get hasPending => _isSyncEnabled && _hasPending;

  /// Bulutta başka bir cihazın kopyası var; hangisinin kalacağını kullanıcı
  /// seçene kadar kendiliğinden yükleme durur.
  bool get needsDecision => _isSyncEnabled && _conflict != null;

  String? get _uid => (_givenAuth ?? FirebaseAuth.instance).currentUser?.uid;

  @override
  void dispose() {
    _accountChanges?.cancel();
    _recordChanges?.cancel();
    _lifecycle?.dispose();
    _timer?.cancel();
    super.dispose();
  }

  static String _enabledKey(String uid) =>
      '${AppConstants.keySyncEnabled}_$uid';
  static String _pendingKey(String uid) => 'sync_pending_$uid';
  static String _timeKey(String uid) => '${AppConstants.keyLastSyncTime}_$uid';

  Future<void> _load(String? uid) async {
    if (uid != null && uid == _account) return;
    _account = uid;
    _timer?.cancel();
    _isSyncEnabled = false;
    _lastSyncTime = null;
    _hasPending = false;
    _conflict = null;
    notifyListeners();
    if (uid == null) return;
    final prefs = await SharedPreferences.getInstance();
    await _adoptOldSettings(prefs, uid);
    if (_account != uid) return;
    _isSyncEnabled = prefs.getBool(_enabledKey(uid)) ?? false;
    _lastSyncTime = DateTime.tryParse(prefs.getString(_timeKey(uid)) ?? '');
    _hasPending = prefs.getBool(_pendingKey(uid)) ?? false;
    notifyListeners();
    _schedule(delay);
  }

  /// Eski sürümler ayarı hesap belirtmeden saklıyordu; açık hesaba aktarılır.
  static Future<void> _adoptOldSettings(
    SharedPreferences prefs,
    String uid,
  ) async {
    final enabled = prefs.getBool(AppConstants.keySyncEnabled);
    if (enabled == null) return;
    final time = prefs.getString(AppConstants.keyLastSyncTime);
    await prefs.setBool(_enabledKey(uid), enabled);
    if (time != null) await prefs.setString(_timeKey(uid), time);
    await prefs.remove(AppConstants.keySyncEnabled);
    await prefs.remove(AppConstants.keyLastSyncTime);
  }

  /// Hesabın bu cihazdaki bulut ayarını siler (çıkış, hesap silme).
  static Future<void> forget(String uid) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.remove(_enabledKey(uid));
    await prefs.remove(_timeKey(uid));
    await prefs.remove(_pendingKey(uid));
  }

  Future<void> setEnabled(bool enabled) async {
    final uid = _account;
    if (uid == null) return;
    _isSyncEnabled = enabled;
    notifyListeners();
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool(_enabledKey(uid), enabled);
    // İlk yükleme ya da kapalıyken yapılanlar; yüklenemezse yeniden denenir.
    if (enabled) await markChanged();
  }

  Future<void> _setPending(String uid, bool pending) async {
    if (uid == _account) _hasPending = pending;
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool(_pendingKey(uid), pending);
  }

  /// Kayıtlar değişti; kopya açıksa yüklemeyi sıraya koyar.
  Future<void> markChanged() async {
    final uid = _account;
    _revision++;
    if (uid == null || !_isSyncEnabled) return;
    if (_hasPending) return _schedule(delay);
    final saved = _setPending(uid, true);
    _schedule(delay);
    notifyListeners();
    await saved;
  }

  void _schedule(Duration wait) {
    _timer?.cancel();
    if (hasPending) _timer = Timer(wait, flush);
  }

  /// Bekleyen değişiklikleri hemen yükler; hata vermez, sonra yeniden dener.
  Future<void> flush() async {
    if (_isSyncing) await _running;
    if (!hasPending || needsDecision || _isSyncing) return;
    try {
      await upload();
    } on CloudConflict {
      // Durum ayarlarda gösterilir, seçim orada yapılır.
    } catch (e) {
      debugPrint('Auto upload error: $e');
      _schedule(_retryDelay);
    }
  }

  Future<void> _setTime(String uid, DateTime time) async {
    if (uid == _account) _lastSyncTime = time;
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_timeKey(uid), time.toIso8601String());
  }

  Future<T> _busy<T>(Future<T> Function() job) async {
    _isSyncing = true;
    notifyListeners();
    final run = job();
    _running = run.then((_) {}, onError: (_) {});
    try {
      return await run;
    } finally {
      _isSyncing = false;
      notifyListeners();
    }
  }

  /// Cihazdaki kayıtları buluta yükler. Bulutta başka bir kopya varsa
  /// [CloudConflict] fırlatır.
  Future<void> upload({bool overwrite = false}) => _busy(() async {
        final uid = _uid;
        if (uid == null) throw StateError('User not authenticated');
        final revision = _revision;
        _timer?.cancel();
        try {
          final data = await _repository.snapshot();
          if (_uid != uid) throw StateError('Account changed');
          await _service.upload(data, overwrite: overwrite);
        } on CloudConflict catch (e) {
          _conflict = e.copy;
          rethrow;
        }
        _conflict = null;
        await _setTime(uid, DateTime.now());
        if (revision == _revision) {
          await _setPending(uid, false);
        } else {
          _schedule(delay);
        }
      });

  /// Buluttaki kopyanın özeti; yoksa null.
  Future<CloudCopy?> peek() => _busy(_service.peek);

  /// Cihazdaki kayıtları buluttakilerle değiştirir; kopya yoksa false.
  Future<bool> restore() => _busy(() async {
        final uid = _uid;
        if (uid == null) throw StateError('User not authenticated');
        final done = await _service.download((data) async {
          final local = UserData(
            categories: data.categories,
            brands: data.brands,
            products: [
              for (final row in data.products)
                {
                  ...row,
                  // Fotoğraflar buluta gitmez; bu cihazda duruyorsa korunur.
                  'image_path': switch (row['image_path']) {
                    final String path when File(path).existsSync() => path,
                    _ => null,
                  },
                },
            ],
            stockHistory: data.stockHistory,
            priceHistory: data.priceHistory,
          );
          await _repository.replaceAll(local);
        });
        if (done) {
          _timer?.cancel();
          _conflict = null;
          await _setPending(uid, false);
        }
        return done;
      });
}
