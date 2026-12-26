import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../../providers/auth_provider.dart';
import '../../services/crash_reports.dart';
import '../../utils/app_theme.dart';
import '../../utils/constants.dart';
import '../../utils/session.dart';

/// Oturumu ve verileri yükler; hazır olur olmaz ilgili ekrana geçer.
class SplashScreen extends StatefulWidget {
  const SplashScreen({super.key});

  @override
  State<SplashScreen> createState() => _SplashScreenState();
}

class _SplashScreenState extends State<SplashScreen> {
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _start());
  }

  Future<void> _start() async {
    var route = AppConstants.routeLogin;
    var sessionEnded = false;
    var loadFailed = false;
    try {
      final prefs = await SharedPreferences.getInstance();
      if (!mounted) return;
      if (!(prefs.getBool(AppConstants.keyOnboardingCompleted) ?? false)) {
        route = AppConstants.routeOnboarding;
      } else {
        final auth = context.read<AuthProvider>();
        if (auth.user == null) {
          sessionEnded = await auth.endedWhileClosed();
        } else {
          await loadAllData(context);
          route = AppConstants.routeDashboard;
        }
      }
    } catch (e, st) {
      CrashReports.record(e, st);
      loadFailed = true;
    }
    if (!mounted) return;
    Navigator.pushReplacementNamed(
      context,
      route,
      arguments: {'sessionEnded': sessionEnded, 'loadFailed': loadFailed},
    );
  }

  @override
  Widget build(BuildContext context) => Scaffold(
        body: Center(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const AppMark(size: 72),
              const SizedBox(height: Gap.l),
              Text(AppConstants.appName, style: context.t.headlineMedium),
            ],
          ),
        ),
      );
}

/// Uygulama ikonu.
class AppMark extends StatelessWidget {
  final double size;
  const AppMark({super.key, this.size = 48});

  @override
  Widget build(BuildContext context) => Hero(
        // Açılış ekranından giriş ekranına yerine süzülür.
        tag: 'app-mark',
        child: ClipRRect(
          borderRadius: BorderRadius.circular(size * .22),
          child: Image.asset(
            'assets/icon/app_icon.png',
            width: size,
            height: size,
            fit: BoxFit.contain,
            cacheWidth: (72 * MediaQuery.devicePixelRatioOf(context)).round(),
            excludeFromSemantics: true,
          ),
        ),
      );
}
