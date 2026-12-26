import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:provider/provider.dart';
import 'providers/inventory/product_provider.dart';
import 'providers/inventory/category_provider.dart';
import 'providers/inventory/brand_provider.dart';
import 'providers/reminder_provider.dart';
import 'providers/settings_provider.dart';
import 'providers/auth_provider.dart';
import 'providers/stock/stock_history_provider.dart';
import 'providers/sync_provider.dart';
import 'utils/app_theme.dart';
import 'utils/constants.dart';
import 'routes.dart';
import 'services/inventory_repository.dart';
import 'widgets/session_guard.dart';
import 'widgets/status_bar_wrapper.dart';
import 'l10n/app_localizations.dart';

class SmartStockApp extends StatelessWidget {
  const SmartStockApp({super.key});

  static final _navigator = GlobalKey<NavigatorState>();

  @override
  Widget build(BuildContext context) {
    return MultiProvider(
      providers: [
        ChangeNotifierProvider(
          create: (_) {
            final provider = SettingsProvider();
            provider.loadSettings();
            return provider;
          },
        ),
        ChangeNotifierProvider(create: (_) => AuthProvider()),
        // Veriler login sonrası yüklenecek, app başlangıcında yükleme yapılmayacak
        Provider(create: (_) => InventoryRepository()),
        ChangeNotifierProvider(create: (c) => ProductProvider(c.read())),
        ChangeNotifierProvider(create: (c) => CategoryProvider(c.read())),
        ChangeNotifierProvider(create: (c) => BrandProvider(c.read())),
        ChangeNotifierProvider(create: (c) => StockHistoryProvider(c.read())),
        // Ekranı açılmasa da değişiklikleri izleyip yüklemelidir.
        ChangeNotifierProvider(
          lazy: false,
          create: (c) => SyncProvider(repository: c.read()),
        ),
        ChangeNotifierProvider(
          lazy: false,
          create: (c) => ReminderProvider(
            auth: c.read(),
            products: c.read(),
            settings: c.read(),
          ),
        ),
      ],
      child: Consumer<SettingsProvider>(
        builder: (context, settings, _) {
          return MaterialApp(
            navigatorKey: _navigator,
            title: AppConstants.appName,
            debugShowCheckedModeBanner: false,
            theme: AppTheme.lightTheme,
            darkTheme: AppTheme.darkTheme,
            themeMode: settings.themeMode,
            locale: settings.locale,
            supportedLocales: AppLocalizations.supportedLocales,
            localizationsDelegates: const [
              AppLocalizations.delegate,
              GlobalMaterialLocalizations.delegate,
              GlobalWidgetsLocalizations.delegate,
              GlobalCupertinoLocalizations.delegate,
            ],
            initialRoute: AppConstants.routeSplash,
            onGenerateRoute: AppRoutes.generateRoute,
            builder: (context, child) {
              // Her sayfa için status bar wrapper ile sarmala
              return StatusBarWrapper(
                child: SessionGuard(
                  navigator: _navigator,
                  child: child ?? const SizedBox.shrink(),
                ),
              );
            },
          );
        },
      ),
    );
  }
}

