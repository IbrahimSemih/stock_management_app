import 'package:flutter/material.dart';
import 'l10n/app_localizations.dart';
import 'screens/auth/login_screen.dart';
import 'screens/auth/onboarding_screen.dart';
import 'screens/auth/splash_screen.dart';
import 'screens/home/alerts_screen.dart';
import 'screens/inventory/catalog_screen.dart';
import 'screens/products/product_detail_screen.dart';
import 'screens/products/product_edit_screen.dart';
import 'screens/products/product_import_screen.dart';
import 'screens/profile/profile_screen.dart';
import 'screens/profile/settings_screen.dart';
import 'screens/stock/barcode_scan_screen.dart';
import 'screens/stock/stock_entry_screen.dart';
import 'screens/stock/stock_history_screen.dart';
import 'utils/constants.dart';
import 'widgets/main_navigation.dart';
import 'widgets/ui.dart';

class AppRoutes {
  static Route<dynamic> generateRoute(RouteSettings settings) {
    final args = settings.arguments as Map<String, dynamic>? ?? const {};
    final productId = args['productId'] as int?;

    final Widget page = switch (settings.name) {
      AppConstants.routeSplash => const SplashScreen(),
      AppConstants.routeOnboarding => const OnboardingScreen(),
      AppConstants.routeLogin =>
        LoginScreen(
          sessionEnded: args['sessionEnded'] == true,
          loadFailed: args['loadFailed'] == true,
        ),
      AppConstants.routeDashboard => const MainNavigation(),
      AppConstants.routeProducts =>
        const MainNavigation(initialTab: AppTab.products),
      AppConstants.routeReports =>
        const MainNavigation(initialTab: AppTab.reports),
      AppConstants.routeAlerts => const AlertsScreen(),
      AppConstants.routeProductDetail when productId != null =>
        ProductDetailScreen(productId: productId),
      AppConstants.routeProductEdit => ProductEditScreen(
          productId: productId,
          barcode: args['barcode'] as String?,
        ),
      AppConstants.routeProductImport => const ProductImportScreen(),
      AppConstants.routeBarcodeScan =>
        BarcodeScanScreen(pickOnly: args['pick'] == true),
      AppConstants.routeStockEntry => StockEntryScreen(
          productId: productId,
          type: args['type'] as String? ?? AppConstants.stockTypeIn,
        ),
      AppConstants.routeStockHistory =>
        StockHistoryScreen(productId: productId),
      AppConstants.routeCategories => const CatalogScreen(),
      AppConstants.routeBrands => const CatalogScreen(showBrands: true),
      AppConstants.routeSettings => const SettingsScreen(),
      AppConstants.routeProfile => const ProfileScreen(),
      _ => const _NotFoundScreen(),
    };
    return MaterialPageRoute(settings: settings, builder: (_) => page);
  }
}

class _NotFoundScreen extends StatelessWidget {
  const _NotFoundScreen();

  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: AppBar(),
        body: EmptyState(
          icon: Icons.link_off,
          title: context.tr('page_not_found'),
        ),
      );
}
