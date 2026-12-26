import 'package:firebase_auth/firebase_auth.dart' hide AuthProvider;
import 'package:firebase_auth_mocks/firebase_auth_mocks.dart';
import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:provider/single_child_widget.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:stock_management/l10n/app_localizations.dart';
import 'package:stock_management/l10n/app_tr.dart';
import 'package:stock_management/models/brand.dart';
import 'package:stock_management/models/category.dart';
import 'package:stock_management/providers/auth_provider.dart';
import 'package:stock_management/providers/inventory/brand_provider.dart';
import 'package:stock_management/providers/inventory/category_provider.dart';
import 'package:stock_management/providers/inventory/product_provider.dart';
import 'package:stock_management/providers/settings_provider.dart';
import 'package:stock_management/providers/sync_provider.dart';
import 'package:stock_management/screens/products/product_edit_screen.dart';
import 'package:stock_management/screens/profile/profile_screen.dart';
import 'package:stock_management/utils/app_theme.dart';
import 'package:stock_management/utils/stock_stats.dart';

/// Gönderilen e-postaların dilini kaydeder.
class _Mailer extends MockFirebaseAuth {
  _Mailer() : super(signedIn: true, mockUser: MockUser(uid: 'u1'));
  String? language;
  final sent = <String?>[];
  @override
  Future<void> setLanguageCode(String? code) async => language = code;
  @override
  Future<void> sendPasswordResetEmail({
    required String email,
    ActionCodeSettings? actionCodeSettings,
  }) async =>
      sent.add(language);
}

class _Categories extends CategoryProvider {
  final added = <String>[];
  @override
  List<Category> get categories => [
        Category(id: 7, name: 'İçecek'),
        for (final (i, name) in added.indexed) Category(id: 100 + i, name: name),
      ];
  @override
  Future<int> addCategory(Category c) async {
    added.add(c.name);
    return 99 + added.length;
  }
}

class _Brands extends BrandProvider {
  final added = <String>[];
  @override
  List<Brand> get brands => [Brand(id: 3, name: 'Nike')];
  @override
  Future<int> addBrand(Brand brand) async {
    added.add(brand.name);
    return 1;
  }
}

void main() {
  Widget app(Widget screen, List<SingleChildWidget> providers) =>
      MultiProvider(
        providers: [
          ChangeNotifierProvider(create: (_) => SettingsProvider()),
          ...providers,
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
      );

  test('adlar Türk alfabesine göre sıralanır', () {
    const sorted = [
      '2 li set', 'Armut', 'Cam', 'Çay', 'çilek', 'Defter', 'Gaz', 'Ğ', //
      'Hap', 'Ilık', 'İncir', 'kâğıt', 'Kalem', 'Oda', 'Ödül', 'Sabun',
      'Şeker', 'Un', 'Ün', 'Zeytin', 'Чай',
    ];
    expect(sortedByName(sorted.reversed, (s) => s), sorted);
  });

  testWidgets('ürün formunda var olan ad ikinci kez açılmaz', (tester) async {
    SharedPreferences.setMockInitialValues({});
    tester.view
      ..physicalSize = const Size(400, 1600)
      ..devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final categories = _Categories();
    final brands = _Brands();
    await tester.pumpWidget(
      app(const ProductEditScreen(), [
        ChangeNotifierProvider(create: (_) => ProductProvider()),
        ChangeNotifierProvider<CategoryProvider>.value(value: categories),
        ChangeNotifierProvider<BrandProvider>.value(value: brands),
      ]),
    );
    await tester.pumpAndSettle();

    Future<void> create(String field, String item, String name) async {
      await tester.tap(find
          .byWidgetPredicate((w) => w is DropdownButtonFormField<int?>)
          .at(field == 'category' ? 0 : 1));
      await tester.pumpAndSettle();
      await tester.tap(find.text(appTr[item]!).last);
      await tester.pumpAndSettle();
      await tester.enterText(
        find.descendant(
          of: find.byType(AlertDialog),
          matching: find.byType(TextField),
        ),
        name,
      );
      await tester.tap(find.text(appTr['add']!));
      await tester.pumpAndSettle();
    }

    await create('category', 'new_category', 'içecek');
    expect(categories.added, isEmpty);
    expect(find.text('İçecek'), findsOneWidget);
    await create('brand', 'new_brand', 'NIKE');
    expect(brands.added, isEmpty);
    expect(find.text('Nike'), findsOneWidget);
    await create('category', 'new_category', 'Temizlik');
    expect(categories.added, ['Temizlik']);
  });

  test('bulut ayarı sonraki hesaba geçmez, sahibine geri gelir', () async {
    // Eski sürümün hesap belirtmeyen ayarı açık hesaba aktarılır.
    SharedPreferences.setMockInitialValues({
      'sync_enabled': true,
      'last_sync_time': '2026-12-01T10:00:00.000',
    });
    final auth = MockFirebaseAuth(
      signedIn: true,
      mockUser: MockUser(uid: 'u1'),
    );
    final sync = SyncProvider(auth: auth);
    await pumpEventQueue();
    expect(sync.isSyncEnabled, isTrue);
    expect(sync.lastSyncTime, DateTime(2026, 12, 1, 10));

    Future<void> signIn(String uid) async {
      await auth.signOut(); // Uygulamanın çıkış düğmesinden değil.
      await pumpEventQueue();
      expect(sync.isSyncEnabled, isFalse);
      auth.mockUser = MockUser(uid: uid);
      await auth.signInWithEmailAndPassword(email: 'a', password: 'b');
      await pumpEventQueue();
    }

    await signIn('u2');
    expect(sync.isSyncEnabled, isFalse);
    expect(sync.lastSyncTime, isNull);
    await signIn('u1');
    expect(sync.isSyncEnabled, isTrue);
    expect(sync.lastSyncTime, isNotNull);
    await SyncProvider.forget('u1');
    await signIn('u1');
    expect(sync.isSyncEnabled, isFalse);
  });

  test('e-postalar uygulamanın dilinde gider', () async {
    final auth = _Mailer();
    final provider = AuthProvider(auth: auth);
    SharedPreferences.setMockInitialValues({});
    expect(await provider.resetPassword('a@example.com'), isTrue);
    SharedPreferences.setMockInitialValues({'locale': 'en'});
    expect(await provider.resetPassword('a@example.com'), isTrue);
    expect(auth.sent, ['tr', 'en']);
  });

  testWidgets('uygulamaya dönünce doğrulanan e-posta görünür', (tester) async {
    SharedPreferences.setMockInitialValues({});
    MockUser user({required bool verified}) => MockUser(
          uid: 'u1',
          email: 'a@example.com',
          isEmailVerified: verified,
        );
    final auth =
        MockFirebaseAuth(signedIn: true, mockUser: user(verified: false));
    await tester.pumpWidget(
      app(const ProfileScreen(), [
        ChangeNotifierProvider(create: (_) => AuthProvider(auth: auth)),
      ]),
    );
    await tester.pumpAndSettle();
    expect(find.text(appTr['not_verified']!), findsOneWidget);
    auth.mockUser = user(verified: true); // Bağlantıya dokunuldu.
    for (final state in [
      AppLifecycleState.inactive,
      AppLifecycleState.hidden,
      AppLifecycleState.paused,
      AppLifecycleState.hidden,
      AppLifecycleState.inactive,
      AppLifecycleState.resumed,
    ]) {
      tester.binding.handleAppLifecycleStateChanged(state);
    }
    await tester.pumpAndSettle();
    expect(find.text(appTr['verified']!), findsOneWidget);
  });
}
