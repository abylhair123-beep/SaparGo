import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_web_plugins/url_strategy.dart';
import 'navigation/app_routes.dart';
import 'screens/home_screen.dart';
import 'screens/onboarding_screen.dart';
import 'services/api_service.dart';
import 'services/locale_service.dart';
import 'services/notification_service.dart';
import 'services/pwa_service.dart';
import 'services/sentry_service.dart';
import 'theme/app_theme.dart';

void main() async {
  // Адреса без «#»: sapargo.kz/tour/<id> открывается напрямую и им можно делиться.
  usePathUrlStrategy();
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
          onGenerateRoute: AppRoutes.onGenerateRoute,
          onUnknownRoute: AppRoutes.onUnknownRoute,
        );
      },
    );
  }

  /// Стартовый экран: каталог открыт всем, вход нужен только для брони,
  /// отзыва и «Моих броней». Онбординг — один раз и только в приложении:
  /// на сайт приходят с рекламы и из поиска, их сразу встречают туры.
  Widget _startScreen() {
    final showOnboarding = !kIsWeb && !ApiService.hasSeenOnboarding;
    return showOnboarding ? const OnboardingScreen() : const HomeScreen();
  }
}
