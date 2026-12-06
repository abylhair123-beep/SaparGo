import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'screens/auth_screen.dart';
import 'screens/home_screen.dart';
import 'screens/onboarding_screen.dart';
import 'services/api_service.dart';
import 'services/locale_service.dart';
import 'services/notification_service.dart';
import 'services/pwa_service.dart';
import 'services/sentry_service.dart';
import 'theme/app_theme.dart';

void main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await ApiService.init();
  await LocaleService.init();
  await PwaService.init();

  await SentryService.init(
    appRunner: () => runApp(const SaparApp()),
  );
}

class SaparApp extends StatelessWidget {
  const SaparApp({super.key});

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<Locale>(
      valueListenable: LocaleService.localeNotifier,
      builder: (context, locale, _) {
        return MaterialApp(
          title: 'Sapar',
          debugShowCheckedModeBanner: false,
          theme: AppTheme.light,
          navigatorKey: NotificationService.navigatorKey,
          locale: locale,
          supportedLocales: const [
            Locale('ru'),
            Locale('kk'),
            Locale('en'),
          ],
          localizationsDelegates: const [
            GlobalMaterialLocalizations.delegate,
            GlobalWidgetsLocalizations.delegate,
            GlobalCupertinoLocalizations.delegate,
          ],
          home: _startScreen(),
        );
      },
    );
  }

  /// Стартовый экран:
  /// 1) не прошёл онбординг → онбординг;
  /// 2) прошёл, но не вошёл → авторизация (а не каталог «как будто вошёл»);
  /// 3) вошёл → каталог.
  Widget _startScreen() {
    if (!ApiService.hasSeenOnboarding) return const OnboardingScreen();
    if (ApiService.isLoggedIn) return const HomeScreen();
    return AuthScreen(
      onSuccess: () =>
          NotificationService.navigatorKey.currentState?.pushReplacement(
        MaterialPageRoute(builder: (_) => const HomeScreen()),
      ),
    );
  }
}
