<p align="center">
  <img src="portfolio/icon.png" width="96" alt="SmartStock icon">
</p>

<h1 align="center">SmartStock</h1>

<p align="center">
  Inventory tracking for small businesses: products, stock movements, barcodes and reports on your phone.
</p>

<p align="center">
  <a href="https://play.google.com/store/apps/details?id=com.devisb.stock_management">Google Play</a> ·
  <a href="https://ibrahimsemih.github.io/smartstock-privacy/privacy-policy.html">Privacy policy</a>
</p>

<p align="center">
  <img src="portfolio/screenshots/01-ana-sayfa.png" width="19%" alt="Home">
  <img src="portfolio/screenshots/02-urunler.png" width="19%" alt="Product list">
  <img src="portfolio/screenshots/03-urun-detayi.png" width="19%" alt="Product details">
  <img src="portfolio/screenshots/04-raporlar.png" width="19%" alt="Reports">
  <img src="portfolio/screenshots/05-koyu-tema.png" width="19%" alt="Dark theme">
</p>

## Features

- **Products:** photo, barcode, category, brand, model, purchase and sale price, price history.
- **Barcode and QR scanning** to find a product or start a new one.
- **Import from Excel:** see what will be added, skipped or rejected before anything is saved.
- **Stock movements** with a reason, note and date, and undo. Stock and its movement are saved in one transaction.
- **Low-stock list** with a general threshold or one per product, and an optional daily phone reminder.
- **Reports** by period: movement chart, most active products, movement reasons, stock value by category.
- **Export** to PDF and Excel, created on the device.
- **Backup file** with records and photos, and an optional **cloud copy** that uploads only what changed.
- Turkish and English, light and dark theme, ten currencies.

An account is required, so the first sign-in needs a connection. After that, stock work runs offline.
The published app targets Android. The iOS project is prepared but has not been released.

## Built with

Flutter · Provider · SQLite (`sqflite`) · Firebase Authentication, Cloud Firestore and Crashlytics · `mobile_scanner` · `flutter_local_notifications` · `pdf` · `excel`

## How it is organised

```
lib/
├── models/      Plain data classes
├── services/    Database, repository, cloud copy, backup, import and export, reminder, crash reports
├── providers/   Screen state; reads and writes records through the repository
├── screens/     One folder per area: auth, home, products, stock, inventory, reports, profile
├── widgets/     Shared UI, motion and chart
├── utils/       Theme, formatting, movement reasons, statistics
└── l10n/        Turkish and English texts
```

A few decisions worth a look:

- [`db_helper.dart`](lib/services/db_helper.dart): schema and upgrades run in a single transaction; tests check that every old version reaches the same schema as a new install.
- [`inventory_repository.dart`](lib/services/inventory_repository.dart): the single place that knows the database and the signed-in account.
- [`sync_service.dart`](lib/services/sync_service.dart): sends only changed records and never overwrites another device's copy without asking.
- [`user_data.dart`](lib/services/user_data.dart): one snapshot format shared by the backup file and the cloud copy, able to read older versions.

## Run it

You need Flutter 3.47 or newer and your own Firebase project.

1. In the [Firebase console](https://console.firebase.google.com), enable **Authentication → Email/Password** and create a **Firestore** database.
2. Connect the app to it. This writes `android/app/google-services.json` (not in the repository) and `lib/firebase_options.dart`:

   ```bash
   dart pub global activate flutterfire_cli
   flutterfire configure
   ```

3. Publish the security rules. They let each user reach only their own data and replace the rules that are live in that project:

   ```bash
   firebase deploy --only firestore:rules --project <your-project-id>
   ```

4. Start the app:

   ```bash
   flutter pub get
   flutter run
   ```

Release builds are signed with `android/key.properties` when it exists, otherwise with the debug key.

## Tests

```bash
flutter analyze
flutter test
```

The tests cover database upgrades, stock consistency, backup and restore, the cloud copy, exports and the main screens. They need no Firebase project. [CI](.github/workflows/ci.yml) runs them and builds the Android and iOS apps.

## License

Copyright © 2025–2026 İbrahim Semih Bakır. All rights reserved. The source is public for viewing; no license to reuse it is granted.
The bundled Roboto fonts have [their own license](assets/fonts/LICENSE.txt).
