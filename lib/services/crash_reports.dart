import 'package:firebase_core/firebase_core.dart';
import 'package:firebase_crashlytics/firebase_crashlytics.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sqflite/sqflite.dart';

/// Beklenmeyen hataları Firebase Crashlytics'e bildirir. Yalnızca yayın
/// sürümünde ve kullanıcı ayarlardan kapatmadıysa çalışır.
class CrashReports {
  static const _key = 'crash_reports';
  static bool _active = false;

  /// Firebase açıldıktan sonra bir kez çağrılır.
  static Future<void> start() async {
    if (!kReleaseMode) return;
    try {
      await _apply(await isEnabled());
      FlutterError.onError = (details) {
        FlutterError.presentError(details);
        record(details.exception, details.stack);
      };
      PlatformDispatcher.instance.onError = (error, stack) {
        record(error, stack);
        return true;
      };
    } catch (e) {
      debugPrint('Crash reports unavailable: $e');
    }
  }

  static Future<bool> isEnabled() async =>
      (await SharedPreferences.getInstance()).getBool(_key) ?? true;

  static Future<void> setEnabled(bool enabled) async {
    await (await SharedPreferences.getInstance()).setBool(_key, enabled);
    if (kReleaseMode) await _apply(enabled);
  }

  static Future<void> _apply(bool enabled) async {
    _active = false;
    final crashlytics = FirebaseCrashlytics.instance;
    await crashlytics.setCrashlyticsCollectionEnabled(enabled);
    if (!enabled) await crashlytics.deleteUnsentReports();
    _active = enabled;
  }

  /// Hatayı günlüğe yazar ve açıksa bildirir.
  static void record(Object error, StackTrace? stack) {
    debugPrint('Error: $error\n$stack');
    if (!_active) return;
    FirebaseCrashlytics.instance
        .recordError(describe(error), stack, printDetails: false)
        .ignore();
  }

  /// Hatanın türü ve kodu. Mesajı eklenmez: veritabanı hataları ürün adı gibi
  /// kullanıcının kayıtlarını içerebilir.
  static String describe(Object error) {
    final code = switch (error) {
      FirebaseException(:final code) => code,
      PlatformException(:final code) => code,
      DatabaseException() => error.getResultCode(),
      _ => null,
    };
    return code == null ? '${error.runtimeType}' : '${error.runtimeType} ($code)';
  }
}
