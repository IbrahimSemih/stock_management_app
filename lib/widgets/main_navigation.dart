import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import '../l10n/app_localizations.dart';
import '../screens/home/dashboard_screen.dart';
import '../screens/products/products_list_screen.dart';
import '../screens/reports/reports_screen.dart';
import '../screens/stock/stock_history_screen.dart';
import '../providers/reminder_provider.dart';
import '../utils/app_theme.dart';
import '../utils/constants.dart';
import 'motion.dart';

enum AppTab { home, products, movements, reports }

class MainNavigation extends StatefulWidget {
  final AppTab initialTab;
  const MainNavigation({super.key, this.initialTab = AppTab.home});

  /// Sekmeler arasında yeni sayfa açmadan geçiş yapar.
  static void goTo(BuildContext context, AppTab tab) =>
      context.findAncestorStateOfType<_MainNavigationState>()?._select(tab);

  @override
  State<MainNavigation> createState() => _MainNavigationState();
}

class _MainNavigationState extends State<MainNavigation>
    with SingleTickerProviderStateMixin {
  static const _screens = [
    DashboardScreen(),
    ProductsListScreen(),
    StockHistoryScreen(),
    ReportsScreen(),
  ];

  late AppTab _tab = widget.initialTab;
  late final _switch = AnimationController(
    vsync: this,
    duration: Motion.base,
    value: 1,
  );
  late final _fade = CurvedAnimation(parent: _switch, curve: Motion.curve);

  late final ReminderProvider _reminder = context.read<ReminderProvider>();

  @override
  void initState() {
    super.initState();
    _reminder.addListener(_showAlerts);
    WidgetsBinding.instance.addPostFrameCallback((_) => _showAlerts());
  }

  /// Hatırlatmaya dokununca azalan ürünler açılır.
  void _showAlerts() {
    if (!mounted || !_reminder.takeOpened()) return;
    Navigator.pushNamed(context, AppConstants.routeAlerts);
  }

  @override
  void dispose() {
    _reminder.removeListener(_showAlerts);
    _fade.dispose();
    _switch.dispose();
    super.dispose();
  }

  void _select(AppTab tab) {
    if (tab == _tab) return;
    FocusManager.instance.primaryFocus?.unfocus();
    setState(() => _tab = tab);
    _switch.forward(from: 0);
  }

  @override
  Widget build(BuildContext context) => PopScope(
        // Geri tuşu önce ana sayfaya döner, oradan uygulamadan çıkar.
        canPop: _tab == AppTab.home,
        onPopInvokedWithResult: (didPop, _) {
          if (!didPop) _select(AppTab.home);
        },
        child: Scaffold(
          body: FadeTransition(
            // Sıfırdan başlamaz; yoksa ekran bir an boş görünür.
            opacity: _fade.drive(Tween(begin: .35, end: 1)),
            child: IndexedStack(
              index: _tab.index,
              children: [
                for (final (i, screen) in _screens.indexed)
                  // Gizli sekmenin hareketi, sekme açılana dek bekler.
                  TickerMode(
                    enabled: i == _tab.index,
                    child: HeroMode(enabled: i == _tab.index, child: screen),
                  ),
              ],
            ),
          ),
          bottomNavigationBar: DecoratedBox(
            position: DecorationPosition.foreground,
            decoration: BoxDecoration(
              border: Border(top: BorderSide(color: context.c.line)),
            ),
            child: NavigationBar(
              selectedIndex: _tab.index,
              onDestinationSelected: (i) => _select(AppTab.values[i]),
              destinations: [
                NavigationDestination(
                  icon: const Icon(Icons.home_outlined),
                  selectedIcon: const Icon(Icons.home),
                  label: context.tr('dashboard'),
                ),
                NavigationDestination(
                  icon: const Icon(Icons.inventory_2_outlined),
                  selectedIcon: const Icon(Icons.inventory_2),
                  label: context.tr('products'),
                ),
                NavigationDestination(
                  icon: const Icon(Icons.swap_vert),
                  label: context.tr('movements_tab'),
                ),
                NavigationDestination(
                  icon: const Icon(Icons.bar_chart_outlined),
                  selectedIcon: const Icon(Icons.bar_chart),
                  label: context.tr('reports'),
                ),
              ],
            ),
          ),
        ),
      );
}
