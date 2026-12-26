import 'dart:io';
import 'package:firebase_core/firebase_core.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:stock_management/services/crash_reports.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('hata raporu kullanıcının kayıtlarını taşımaz', () async {
    sqfliteFfiInit();
    final db = await databaseFactoryFfiNoIsolate.openDatabase(':memory:');
    await db.execute('CREATE TABLE t(name TEXT UNIQUE)');
    await db.insert('t', {'name': 'Gizli ürün'});
    Object? error;
    try {
      await db.insert('t', {'name': 'Gizli ürün'});
    } catch (e) {
      error = e;
    }
    await db.close();
    expect('$error', contains('Gizli ürün'));
    expect(CrashReports.describe(error!), isNot(contains('Gizli')));
    expect(CrashReports.describe(error), contains('('));
    expect(
      CrashReports.describe(
        PlatformException(code: 'io', message: '/data/Gizli'),
      ),
      'PlatformException (io)',
    );
    expect(
      CrashReports.describe(
        FirebaseException(plugin: 'auth', code: 'offline', message: 'a@b.c'),
      ),
      'FirebaseException (offline)',
    );
    expect(CrashReports.describe(StateError('Gizli')), 'StateError');
  });

  test('tercih saklanır; kapalıyken ya da Firebase yokken hata vermez',
      () async {
    SharedPreferences.setMockInitialValues({});
    expect(await CrashReports.isEnabled(), isTrue);
    await CrashReports.setEnabled(false);
    expect(await CrashReports.isEnabled(), isFalse);
    CrashReports.record(StateError('x'), StackTrace.current);
  });

  test('README bağlantıları var olan dosyaları gösterir', () {
    final links = RegExp(r'(?:\]\(|src=")((?!https?:|#)[^)"]+)')
        .allMatches(File('README.md').readAsStringSync())
        .map((m) => m.group(1)!);
    expect(links, isNotEmpty);
    for (final link in links) {
      expect(File(link).existsSync(), isTrue, reason: link);
    }
  });
}
