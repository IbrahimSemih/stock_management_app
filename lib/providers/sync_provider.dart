import 'dart:io';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../services/db_helper.dart';
import '../services/sync_service.dart';
import '../services/user_data.dart';
import '../utils/constants.dart';

/// Bulut kopyasının durumunu ekranlara taşır.
class SyncProvider with ChangeNotifier {
  SyncProvider({SyncService? service, FirebaseAuth? auth})
      : _service = service ?? SyncService(),
        _givenAuth = auth {
    _load();
  }

  final SyncService _service;
  final FirebaseAuth? _givenAuth;

  bool _isSyncEnabled = false;
  bool _isSyncing = false;
  DateTime? _lastSyncTime;

  bool get isSyncEnabled => _isSyncEnabled;
  bool get isSyncing => _isSyncing;
  DateTime? get lastSyncTime => _lastSyncTime;

  String? get _uid => (_givenAuth ?? FirebaseAuth.instance).currentUser?.uid;

  Future<void> _load() async {
    final prefs = await SharedPreferences.getInstance();
    _isSyncEnabled = prefs.getBool(AppConstants.keySyncEnabled) ?? false;
    _lastSyncTime =
        DateTime.tryParse(prefs.getString(AppConstants.keyLastSyncTime) ?? '');
    notifyListeners();
  }

  Future<void> setEnabled(bool enabled) async {
    _isSyncEnabled = enabled;
    notifyListeners();
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool(AppConstants.keySyncEnabled, enabled);
  }

  Future<void> _setTime(DateTime? time) async {
    _lastSyncTime = time;
    final prefs = await SharedPreferences.getInstance();
    time == null
        ? await prefs.remove(AppConstants.keyLastSyncTime)
        : await prefs.setString(
            AppConstants.keyLastSyncTime,
            time.toIso8601String(),
          );
  }

  /// Oturum kapandığında: ayar sonraki hesaba geçmez.
  Future<void> reset() async {
    await _setTime(null);
    await setEnabled(false);
  }

  Future<T> _busy<T>(Future<T> Function() job) async {
    _isSyncing = true;
    notifyListeners();
    try {
      return await job();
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
        final data = await UserData.read(await DBHelper.instance.database, uid);
        await _service.upload(data, overwrite: overwrite);
        await _setTime(DateTime.now());
      });

  /// Buluttaki kopyanın özeti; yoksa null.
  Future<CloudCopy?> peek() => _busy(_service.peek);

  /// Cihazdaki kayıtları buluttakilerle değiştirir; kopya yoksa false.
  Future<bool> restore() => _busy(() async {
        final uid = _uid;
        if (uid == null) throw StateError('User not authenticated');
        return _service.download((data) async {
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
          await local.replaceFor(await DBHelper.instance.database, uid);
        });
      });
}
