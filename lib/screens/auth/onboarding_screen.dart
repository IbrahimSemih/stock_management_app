import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../../l10n/app_localizations.dart';
import '../../utils/app_theme.dart';
import '../../utils/constants.dart';
import '../../widgets/motion.dart';
import '../../widgets/press_button.dart';
import 'splash_screen.dart';

/// Uygulamanın ne yaptığını tek ekranda anlatır.
class OnboardingScreen extends StatelessWidget {
  const OnboardingScreen({super.key});

  Future<void> _finish(BuildContext context) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool(AppConstants.keyOnboardingCompleted, true);
    if (context.mounted) {
      Navigator.pushReplacementNamed(context, AppConstants.routeLogin);
    }
  }

  @override
  Widget build(BuildContext context) {
    // İçerik okuma sırasıyla belirir.
    Widget reveal(int order, Widget child) => FadeIn(
          delay: Duration(milliseconds: 120 + 70 * order),
          rise: 12,
          child: child,
        );
    Widget feature(IconData icon, int n) => Padding(
          padding: const EdgeInsets.only(bottom: Gap.xl),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Icon(icon, color: context.c.brand),
              const SizedBox(width: Gap.l),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      context.tr('onboarding_title_$n'),
                      style: context.t.titleMedium!
                          .copyWith(fontWeight: FontWeight.w600),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      context.tr('onboarding_desc_$n'),
                      style: context.t.bodyMedium!
                          .copyWith(color: context.c.inkMuted),
                    ),
                  ],
                ),
              ),
            ],
          ),
        );

    return Scaffold(
      body: SafeArea(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Expanded(
              child: SingleChildScrollView(
                padding: const EdgeInsets.fromLTRB(Gap.xl, 56, Gap.xl, Gap.l),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const AppMark(size: 56),
                    const SizedBox(height: Gap.xl),
                    reveal(
                      0,
                      Text(
                        context.tr('onboarding_headline'),
                        style: context.t.displaySmall,
                      ),
                    ),
                    const SizedBox(height: 40),
                    reveal(1, feature(Icons.swap_vert, 1)),
                    reveal(2, feature(Icons.qr_code_scanner, 2)),
                    reveal(3, feature(Icons.bar_chart, 3)),
                  ],
                ),
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(Gap.xl, 0, Gap.xl, Gap.l),
              child: PressButton(
                onPressed: () => _finish(context),
                label: context.tr('get_started'),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
