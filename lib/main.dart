import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:firebase_core/firebase_core.dart';
import 'app.dart';
import 'firebase_options.dart';
import 'services/crash_reports.dart';

void main() async {
  WidgetsFlutterBinding.ensureInitialized();

  // Status bar stilini ayarla
  SystemChrome.setSystemUIOverlayStyle(
    const SystemUiOverlayStyle(
      statusBarColor: Colors.transparent,
      statusBarIconBrightness: Brightness.dark,
      statusBarBrightness: Brightness.light,
    ),
  );

  // Edge-to-edge modu etkinleştir
  SystemChrome.setEnabledSystemUIMode(
    SystemUiMode.edgeToEdge,
    overlays: [SystemUiOverlay.top, SystemUiOverlay.bottom],
  );

  try {
    // Android ayarları google-services.json dosyasından gelir.
    await Firebase.initializeApp(
      options: defaultTargetPlatform == TargetPlatform.iOS
          ? DefaultFirebaseOptions.ios
          : null,
    );
    await CrashReports.start();
  } catch (e) {
    debugPrint('Firebase initialization failed: $e');
  }

  runApp(const SmartStockApp());
}
