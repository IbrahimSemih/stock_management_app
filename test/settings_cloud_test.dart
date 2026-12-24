import 'package:firebase_auth_mocks/firebase_auth_mocks.dart';
import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:stock_management/l10n/app_localizations.dart';
import 'package:stock_management/l10n/app_tr.dart';
import 'package:stock_management/providers/auth_provider.dart';
import 'package:stock_management/providers/inventory/category_provider.dart';
import 'package:stock_management/providers/inventory/product_provider.dart';
import 'package:stock_management/providers/settings_provider.dart';
import 'package:stock_management/providers/sync_provider.dart';
import 'package:stock_management/screens/auth/login_screen.dart';
import 'package:stock_management/screens/profile/settings_screen.dart';
import 'package:stock_management/services/sync_service.dart';
import 'package:stock_management/utils/app_theme.dart';

class FakeSync extends SyncProvider {
  FakeSync(MockFirebaseAuth auth) : super(auth: auth);
  final uploads = <bool>[];

  @override
  Future<void> upload({bool overwrite = false}) async {
    uploads.add(overwrite);
    if (!overwrite) {
      throw CloudConflict(CloudCopy(time: DateTime(2026, 12, 1), products: 42));
    }
  }

  @override
  Future<CloudCopy?> peek() async => null;
}

void main() {
  final auth = MockFirebaseAuth(
    signedIn: true,
    mockUser: MockUser(uid: 'u1', email: 'a@example.com', displayName: 'Ada'),
  );

  Future<FakeSync> show(WidgetTester tester, Widget screen) async {
    SharedPreferences.setMockInitialValues({'sync_enabled': true});
    tester.view
      ..physicalSize = const Size(360, 2400)
      ..devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final sync = FakeSync(auth);
    await tester.pumpWidget(
      MultiProvider(
        providers: [
          ChangeNotifierProvider(create: (_) => SettingsProvider()),
          ChangeNotifierProvider(create: (_) => AuthProvider(auth: auth)),
          ChangeNotifierProvider(create: (_) => ProductProvider()),
          ChangeNotifierProvider(create: (_) => CategoryProvider()),
          ChangeNotifierProvider<SyncProvider>.value(value: sync),
        ],
        child: MaterialApp(
          theme: AppTheme.lightTheme,
          locale: const Locale('tr', 'TR'),
          supportedLocales: AppLocalizations.supportedLocales,
          localizationsDelegates: const [
            AppLocalizations.delegate,
            GlobalMaterialLocalizations.delegate,
            GlobalWidgetsLocalizations.delegate,
            GlobalCupertinoLocalizations.delegate,
          ],
          home: screen,
        ),
      ),
    );
    await tester.pumpAndSettle();
    return sync;
  }

  testWidgets('buluttaki farklı kopya sorulmadan ezilmez', (tester) async {
    final sync = await show(tester, const SettingsScreen());
    await tester.tap(find.text(appTr['sync_now']!));
    await tester.pumpAndSettle();
    expect(find.textContaining('Bulutta: 42 ürün, 1 Ara 2026'), findsOneWidget);

    await tester.tap(find.text(appTr['cancel']!));
    await tester.pumpAndSettle();
    expect(sync.uploads, [false]);

    await tester.tap(find.text(appTr['sync_now']!));
    await tester.pumpAndSettle();
    await tester.tap(find.text(appTr['cloud_overwrite']!));
    await tester.pumpAndSettle();
    expect(sync.uploads, [false, false, true]);
    expect(find.text(appTr['sync_success']!), findsOneWidget);
  });

  testWidgets('bulutta kopya yoksa geri yükleme bunu söyler', (tester) async {
    await show(tester, const SettingsScreen());
    await tester.tap(find.text(appTr['cloud_restore']!));
    await tester.pumpAndSettle();
    expect(find.text(appTr['no_cloud_copy']!), findsOneWidget);
  });

  testWidgets('kapanan oturum giriş ekranında açıklanır', (tester) async {
    await show(tester, const LoginScreen(sessionEnded: true));
    expect(find.text(appTr['session_ended']!), findsOneWidget);
  });
}
