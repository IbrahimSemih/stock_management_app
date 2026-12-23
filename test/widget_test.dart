import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:stock_management/l10n/app_en.dart';
import 'package:stock_management/l10n/app_localizations.dart';
import 'package:stock_management/l10n/app_tr.dart';
import 'package:stock_management/models/product.dart';
import 'package:stock_management/models/stock_history.dart';
import 'package:stock_management/screens/stock/barcode_scan_screen.dart';
import 'package:stock_management/utils/app_theme.dart';
import 'package:stock_management/utils/stock_stats.dart';
import 'package:stock_management/widgets/motion.dart';
import 'package:stock_management/widgets/movement_chart.dart';
import 'package:stock_management/widgets/press_button.dart';

StockHistory move(String type, int amount, DateTime date) => StockHistory(
      productId: 1,
      type: type,
      amount: amount,
      date: date.toIso8601String(),
    );

Product product(String name, int stock) => Product(
      name: name,
      categoryId: 1,
      stock: stock,
      purchasePrice: 10,
      salePrice: 25,
      createdAt: '',
      updatedAt: '',
    );

double contrast(Color a, Color b) {
  final x = a.computeLuminance(), y = b.computeLuminance();
  return x > y ? (x + .05) / (y + .05) : (y + .05) / (x + .05);
}

void main() {
  test('ondalık sayı Türkçe ve İngilizce yazımla okunur', () {
    expect(parseDecimal('12,5'), 12.5);
    expect(parseDecimal('12.5'), 12.5);
    expect(parseDecimal('1.249,50'), 1249.5);
    expect(parseDecimal('1,249.50'), 1249.5);
    expect(parseDecimal('1249.00'), 1249);
    expect(parseDecimal('1.249'), 1249);
    expect(parseDecimal('1.250.000'), 1250000);
    expect(parseDecimal('0.125'), 0.125);
    expect(parseDecimal(''), isNull);
    expect(parseDecimal('1,2,3'), isNull);
  });

  test('stok durumu ve değerleri', () {
    expect(stockLevel(0, 10), StockLevel.out);
    expect(stockLevel(10, 10), StockLevel.low);
    expect(stockLevel(11, 10), StockLevel.ok);
    final list = [product('A', 8), product('B', 40), product('C', 0)];
    expect(
      productsNeedingStock(list, 10).map((p) => p.name),
      ['C', 'A'],
    );
    expect(stockCost(list), 480);
    expect(stockSaleValue(list), 1200);
    expect(profitMargin(10, 25), 60);
    expect(profitMargin(10, 0), isNull);
  });

  test('arama Türkçe I/İ farkını yok sayar', () {
    expect(searchKey('IŞIK İpi'), searchKey('ışık ipi'));
  });

  test('tarih aralığı sınır günlerini eksiksiz ve fazlasız kapsar', () {
    final moves = [
      move('IN', 1, DateTime(2026, 3, 9, 23, 59)),
      move('IN', 2, DateTime(2026, 3, 10)),
      move('OUT', 4, DateTime(2026, 3, 11, 23, 59, 59)),
      move('IN', 8, DateTime(2026, 3, 12)),
    ];
    final hit = movementsBetween(
      moves,
      DateTime(2026, 3, 10, 15),
      DateTime(2026, 3, 11),
    );
    expect(hit.map((h) => h.amount), [2, 4]);
    expect(movementTotals(hit), (stockIn: 2, stockOut: 4));
  });

  test('grafik dilimleri tüm hareketleri kapsar', () {
    final start = DateTime(2026, 3), end = DateTime(2026, 3, 31);
    final moves = [
      for (var d = 1; d <= 31; d++) move('IN', 1, DateTime(2026, 3, d, 12)),
    ];
    final buckets = bucketMovements(moves, start, end);
    expect(buckets.length, lessThanOrEqualTo(10));
    expect(buckets.fold<int>(0, (s, b) => s + b.stockIn), 31);
    expect(buckets.last.end, end);
    expect(bucketMovements(moves, end, end).single.stockIn, 1);
  });

  test('iki dilde de aynı metin anahtarları var', () {
    expect(appTr.keys.toSet(), appEn.keys.toSet());
  });

  test('metin renkleri 4.5:1 kontrastı sağlar', () {
    for (final c in [AppColors.light, AppColors.dark]) {
      final pairs = {
        'ink/canvas': (c.ink, c.canvas),
        'muted/surface': (c.inkMuted, c.surface),
        'muted/canvas': (c.inkMuted, c.canvas),
        'muted/sunken': (c.inkMuted, c.sunken),
        'brand/surface': (c.brand, c.surface),
        'onBrand/brand': (c.onBrand, c.brand),
        'onBrand/in': (c.onBrand, c.stockIn),
        'onBrand/out': (c.onBrand, c.stockOut),
        'in/soft': (c.stockIn, c.stockInSoft),
        'out/soft': (c.stockOut, c.stockOutSoft),
        'danger/soft': (c.danger, c.dangerSoft),
      };
      pairs.forEach(
        (name, p) =>
            expect(contrast(p.$1, p.$2), greaterThanOrEqualTo(4.5), reason: name),
      );
    }
  });

  testWidgets('grafikte güne dokununca o günün değerleri görünür', (
    tester,
  ) async {
    final day = DateTime(2026, 3, 10);
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.lightTheme,
        locale: const Locale('tr', 'TR'),
        supportedLocales: AppLocalizations.supportedLocales,
        localizationsDelegates: const [
          AppLocalizations.delegate,
          GlobalMaterialLocalizations.delegate,
          GlobalWidgetsLocalizations.delegate,
          GlobalCupertinoLocalizations.delegate,
        ],
        home: Scaffold(
          body: MovementChart(
            bucketMovements(
              [move('IN', 30, day), move('OUT', 12, DateTime(2026, 3, 11))],
              day,
              DateTime(2026, 3, 11),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('30'), findsOneWidget);
    expect(find.text('12'), findsOneWidget);
    await tester.tap(find.byType(InkWell).first);
    await tester.pumpAndSettle();
    expect(find.text('10 Mar'), findsOneWidget);
    expect(find.text('0'), findsOneWidget);
  });

  testWidgets('sayfa kapalıyken değişen değer, dönünce eskisinden akar', (
    tester,
  ) async {
    Future<void> show(int value, {required bool visible}) => tester.pumpWidget(
          MaterialApp(
            home: TickerMode(
              enabled: visible,
              child: ValueMotion(
                value: value,
                builder: (_, v) => Text('${v.round()}'),
              ),
            ),
          ),
        );
    await show(31, visible: true);
    expect(find.text('31'), findsOneWidget);
    await show(50, visible: false);
    await tester.pump(const Duration(seconds: 2));
    expect(find.text('31'), findsOneWidget);
    await show(50, visible: true);
    await tester.pump(const Duration(milliseconds: 350));
    final shown = int.parse(tester.widget<Text>(find.byType(Text)).data!);
    expect(shown, inExclusiveRange(31, 50));
    await tester.pumpAndSettle();
    expect(find.text('50'), findsOneWidget);
  });

  testWidgets('tarama çizgisi, animasyonlar kapalıysa durur', (tester) async {
    Future<void> show({required bool still}) => tester.pumpWidget(
          MaterialApp(
            home: MediaQuery(
              data: MediaQueryData(disableAnimations: still),
              child: const Center(child: ScanFrame()),
            ),
          ),
        );
    await show(still: false);
    expect(tester.hasRunningAnimations, isTrue);
    await show(still: true);
    await tester.pumpAndSettle();
    expect(tester.hasRunningAnimations, isFalse);
  });

  Future<void> showButton(WidgetTester tester, Widget button) =>
      tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.lightTheme,
          home: Scaffold(body: Center(child: button)),
        ),
      );

  testWidgets('düğme çok hızlı dokunuşta da çöker ve geri kalkar', (
    tester,
  ) async {
    var taps = 0;
    await showButton(
      tester,
      PressButton(onPressed: () => taps++, label: 'Kaydet'),
    );
    final rest = tester.getTopLeft(find.text('Kaydet')).dy;
    await tester.tap(find.text('Kaydet'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 60));
    expect(tester.getTopLeft(find.text('Kaydet')).dy, greaterThan(rest + 2));
    await tester.pumpAndSettle();
    expect(tester.getTopLeft(find.text('Kaydet')).dy, rest);
    expect(taps, 1);
  });

  testWidgets('basılı tutunca sayma hızlanır, bırakınca durur', (
    tester,
  ) async {
    var count = 0;
    await showButton(
      tester,
      PressButton.icon(
        onPressed: () => count++,
        icon: Icons.add,
        tooltip: 'Artır',
        repeats: true,
      ),
    );
    await tester.tap(find.byType(PressButton));
    await tester.pumpAndSettle();
    expect(count, 1);

    final finger = await tester.startGesture(
      tester.getCenter(find.byType(PressButton)),
    );
    await tester.pump(const Duration(milliseconds: 510));
    Future<int> during(int ms) async {
      final before = count;
      for (var i = 0; i < ms; i += 10) {
        await tester.pump(const Duration(milliseconds: 10));
      }
      return count - before;
    }

    final slow = await during(500);
    await during(1000);
    final fast = await during(500);
    expect(slow, greaterThan(1));
    expect(fast, greaterThan(slow * 2));
    await finger.up();
    expect(await during(500), 0);
    await tester.pumpAndSettle();
  });

  testWidgets('kaydederken ve onayda düğme ikinci kez çalışmaz', (
    tester,
  ) async {
    var taps = 0;
    for (final phase in [PressPhase.busy, PressPhase.done]) {
      await showButton(
        tester,
        PressButton(onPressed: () => taps++, label: 'Kaydet', phase: phase),
      );
      await tester.tap(find.byType(PressButton));
      await tester.pump(const Duration(milliseconds: 300));
    }
    expect(taps, 0);
  });
}
