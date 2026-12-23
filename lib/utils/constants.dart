class AppConstants {
  // App Info
  static const String appName = 'SmartStock';
  static const String appVersion = '1.0.0';

  // Database
  static const String dbName = 'smartstock.db';
  static const int dbVersion = 1;

  // Shared Preferences Keys
  static const String keyOnboardingCompleted = 'onboarding_completed';
  static const String keyIsLoggedIn = 'is_logged_in';
  static const String keyUserId = 'user_id';
  static const String keyUserEmail = 'user_email';
  static const String keyThemeMode = 'theme_mode';
  static const String keyViewMode = 'view_mode';
  static const String keySyncEnabled = 'sync_enabled';
  static const String keyLastSyncTime = 'last_sync_time';

  // Stock Types
  static const String stockTypeIn = 'IN';
  static const String stockTypeOut = 'OUT';

  // Date Format
  static const String dateFormat = 'dd/MM/yyyy';
  static const String dateTimeFormat = 'dd/MM/yyyy HH:mm';

  // Routes
  static const String routeSplash = '/';
  static const String routeOnboarding = '/onboarding';
  static const String routeLogin = '/login';
  static const String routeDashboard = '/dashboard';
  static const String routeProducts = '/products';
  static const String routeProductDetail = '/product-detail';
  static const String routeProductEdit = '/product-edit';
  static const String routeBarcodeScan = '/barcode-scan';
  static const String routeStockEntry = '/stock-entry';
  static const String routeCategories = '/categories';
  static const String routeBrands = '/brands';
  static const String routeReports = '/reports';
  static const String routeSettings = '/settings';
  static const String routeStockHistory = '/stock-history';
  static const String routeProfile = '/profile';
  static const String routeAlerts = '/alerts';

  // External Links
  static const String privacyPolicyUrl =
      'https://ibrahimsemih.github.io/smartstock-privacy/privacy-policy.html';
  static const String termsOfServiceUrl =
      'https://ibrahimsemih.github.io/smartstock-privacy/terms-of-service.html';
}
