import 'dart:io';
import 'package:firebase_auth/firebase_auth.dart' hide AuthProvider;
import 'package:firebase_auth_mocks/firebase_auth_mocks.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mobile_scanner/mobile_scanner.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:stock_management/l10n/app_localizations.dart';
import 'package:stock_management/l10n/app_tr.dart';
import 'package:stock_management/models/category.dart';
import 'package:stock_management/models/product.dart';
import 'package:stock_management/providers/auth_provider.dart';
import 'package:stock_management/providers/inventory/brand_provider.dart';
import 'package:stock_management/providers/inventory/category_provider.dart';
import 'package:stock_management/providers/inventory/product_provider.dart';
import 'package:stock_management/providers/settings_provider.dart';
import 'package:stock_management/providers/stock/stock_history_provider.dart';
import 'package:stock_management/screens/auth/login_screen.dart';
import 'package:stock_management/screens/products/product_edit_screen.dart';
import 'package:stock_management/screens/stock/barcode_scan_screen.dart';
import 'package:stock_management/services/db_helper.dart';
import 'package:stock_management/utils/app_theme.dart';
import 'package:stock_management/utils/constants.dart';

/// Hesap açılır ama ad ve doğrulama e-postası bağlantı hatası verir.
// ignore: must_be_immutable
class _UnluckyUser extends MockUser {
  _UnluckyUser() : super(uid: 'n1', isEmailVerified: false);
  static Never _fail() =>
      throw FirebaseAuthException(code: 'network-request-failed');
  @override
  Future<void> updateDisplayName(String? name) async => _fail();
  @override
  Future<void> sendEmailVerification([ActionCodeSettings? s]) async => _fail();
}

class _NewAccount extends MockFirebaseAuth {
  _NewAccount() : super(mockUser: _UnluckyUser());
  @override
  Future<UserCredential> createUserWithEmailAndPassword({
    required String? email,
    required String? password,
  }) =>
      signInWithEmailAndPassword(email: email!, password: password!);
}

class _Products extends ProductProvider {
  bool loaded = false;
  Product? added;
  @override
  List<Product> get products => const [];
  @override
  Future<void> loadAllProducts() async => loaded = true;
  @override
  Future<int> addProduct(Product product) async {
    added = product;
    return 1;
  }
}

class _Categories extends CategoryProvider {
  bool fails = false;
  @override
  List<Category> get categories => [Category(id: 7, name: 'Kırtasiye')];
  @override
  Future<void> loadCategories() async {
    if (fails) throw StateError('disk');
  }
}

class _Brands extends BrandProvider {
  @override
  Future<void> loadBrands() async {}
}

class _History extends StockHistoryProvider {
  @override
  Future<void> loadHistory() async {}
  @override
  Future<void> loadNew() async {}
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  sqfliteFfiInit();

  test('yeni kurulumda aynı anda gelen sorgular hazır veritabanını bulur',
      () async {
    // Ayrı iş parçacığı, telefondaki gibi sorguların araya girmesini sağlar.
    databaseFactory = databaseFactoryFfi;
    final db = DBHelper.instance;
    for (var i = 0; i < 5; i++) {
      final root = Directory.systemTemp.createTempSync('smartstock_test');
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(
        const MethodChannel('plugins.flutter.io/path_provider'),
        (_) async => root.path,
      );
      await Future.wait([
        for (final table in ['products', 'categories', 'brands', 'stock_history'])
          db.query(table, where: 'user_id = ?', whereArgs: ['u1']),
      ]);
      await db.closeDatabase();
      root.deleteSync(recursive: true);
    }
  });

  test('hesap açıldıysa sonraki aksama kaydı başarısız saymaz', () async {
    SharedPreferences.setMockInitialValues({});
    final provider = AuthProvider(auth: _NewAccount());
    expect(
      await provider.registerWithEmailPassword('a@example.com', 'x12345', 'Ada'),
      isTrue,
    );
    expect(provider.user?.uid, 'n1');
    expect(provider.errorMessage, isNull);
    final prefs = await SharedPreferences.getInstance();
    expect(prefs.getBool(AppConstants.keyIsLoggedIn), isTrue);
  });

  late _Products products;
  late _Categories categories;

  Future<void> settle(WidgetTester tester) async {
    // Tarayıcı çizgisi hiç durmadığından pumpAndSettle kullanılmaz.
    for (var i = 0; i < 12; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }
  }

  /// Ana sayfadan [screen] açılır; dönen değer sayfanın sonucudur.
  Future<List<Object?>> open(
    WidgetTester tester,
    Widget screen, {
    MockFirebaseAuth? auth,
  }) async {
    SharedPreferences.setMockInitialValues({});
    tester.view
      ..physicalSize = const Size(400, 1600)
      ..devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    products = _Products();
    categories = _Categories();
    final results = <Object?>[];
    await tester.pumpWidget(
      MultiProvider(
        providers: [
          ChangeNotifierProvider(create: (_) => SettingsProvider()),
          ChangeNotifierProvider(
            create: (_) => AuthProvider(auth: auth ?? MockFirebaseAuth()),
          ),
          ChangeNotifierProvider<ProductProvider>.value(value: products),
          ChangeNotifierProvider<CategoryProvider>.value(value: categories),
          ChangeNotifierProvider<BrandProvider>(create: (_) => _Brands()),
          ChangeNotifierProvider<StockHistoryProvider>(
            create: (_) => _History(),
          ),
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
          onGenerateRoute: (s) =>
              MaterialPageRoute(builder: (_) => Text('rota ${s.name}')),
          home: Builder(
            builder: (context) => TextButton(
              onPressed: () async => results.add(
                await Navigator.push<Object?>(
                  context,
                  MaterialPageRoute(builder: (_) => screen),
                ),
              ),
              child: const Text('aç'),
            ),
          ),
        ),
      ),
    );
    await settle(tester);
    await tester.tap(find.text('aç'));
    await settle(tester);
    return results;
  }

  testWidgets('kayıtlar yüklenemezse giriş takılmaz, yeniden denenebilir', (
    tester,
  ) async {
    await open(
      tester,
      const LoginScreen(),
      auth: MockFirebaseAuth(mockUser: MockUser(uid: 'u1')),
    );
    categories.fails = true;
    Future<void> submit() async {
      await tester.enterText(find.byType(TextFormField).at(0), 'a@example.com');
      await tester.enterText(find.byType(TextFormField).at(1), 'x12345');
      await tester.testTextInput.receiveAction(TextInputAction.done);
      await settle(tester);
    }

    await submit();
    expect(find.text(appTr['data_load_failed']!), findsOneWidget);
    expect(find.byType(CircularProgressIndicator), findsNothing);
    categories.fails = false;
    products.loaded = false;
    await submit();
    expect(products.loaded, isTrue);
    expect(find.text(appTr['data_load_failed']!), findsNothing);
  });

  testWidgets('elle kod girilirken kamera okursa tarayıcı kilitlenmez', (
    tester,
  ) async {
    final results =
        await open(tester, const BarcodeScanScreen(pickOnly: true));
    void see(String code) => tester
        .widget<MobileScanner>(
          find.byType(MobileScanner, skipOffstage: false),
        )
        .onDetect!(BarcodeCapture(barcodes: [Barcode(rawValue: code)]));

    await tester.tap(find.byIcon(Icons.keyboard_outlined));
    await settle(tester);
    see('111');
    await settle(tester);
    expect(find.byType(AlertDialog), findsOneWidget);
    await tester.tap(find.text(appTr['cancel']!));
    await settle(tester);
    see('222');
    await settle(tester);
    expect(results, ['222']);
  });

  group('ürün formu', () {
    Future<void> back(WidgetTester tester) async {
      await tester.binding.handlePopRoute();
      await settle(tester);
    }

    testWidgets('değişmediyse sormadan kapanır', (tester) async {
      await open(tester, const ProductEditScreen(barcode: '111'));
      await back(tester);
      expect(find.byType(ProductEditScreen), findsNothing);
    });

    testWidgets('değiştiyse çıkmadan önce sorar', (tester) async {
      await open(tester, const ProductEditScreen());
      await tester.enterText(find.byType(TextFormField).first, 'Kalem');
      await settle(tester);
      await back(tester);
      expect(find.text(appTr['unsaved_changes']!), findsOneWidget);
      await tester.tap(find.text(appTr['cancel']!));
      await settle(tester);
      expect(find.text('Kalem'), findsOneWidget);
      await back(tester);
      await tester.tap(find.text(appTr['leave_without_saving']!));
      await settle(tester);
      expect(find.byType(ProductEditScreen), findsNothing);
      expect(products.added, isNull);
    });

    testWidgets('kaydedince sormadan kapanır', (tester) async {
      await open(tester, const ProductEditScreen());
      final fields = find.byType(TextFormField);
      await tester.enterText(fields.first, 'Kalem');
      for (final label in ['purchase_price', 'sale_price']) {
        await tester.enterText(
          find.widgetWithText(TextFormField, appTr[label]!),
          '5',
        );
      }
      await tester.tap(find.text(appTr['category']!));
      await settle(tester);
      await tester.tap(find.text('Kırtasiye').last);
      await settle(tester);
      await tester.tap(find.text(appTr['add_product']!).last);
      await settle(tester);
      expect(products.added?.name, 'Kalem');
      expect(find.byType(ProductEditScreen), findsNothing);
      expect(find.text(appTr['unsaved_changes']!), findsNothing);
    });
  });
}
