import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:turfirm/navigation/app_routes.dart';
import 'package:turfirm/screens/bookings_list_screen.dart';
import 'package:turfirm/screens/tour_link_screen.dart';
import 'package:turfirm/services/api_service.dart';
import 'package:turfirm/widgets/auth_guard.dart';

void main() {
  setUp(() {
    SharedPreferences.setMockInitialValues({});
    ApiService.userNotifier.value = null;
  });

  group('Ссылки на тур', () {
    test('распознаёт /tour/<id>, /tours/<id> и /?tour=<id>', () {
      expect(AppRoutes.tourIdFromRouteName('/tour/tour-f16ccf5e'),
          'tour-f16ccf5e');
      expect(AppRoutes.tourIdFromRouteName('/tours/abc'), 'abc');
      expect(AppRoutes.tourIdFromRouteName('/tour/abc?ref=BLOG'), 'abc');
      expect(AppRoutes.tourIdFromRouteName('/?tour=xyz'), 'xyz');
      expect(AppRoutes.tourIdFromRouteName('/?ref=BLOG&tour=xyz'), 'xyz');
    });

    test('остальные адреса — не тур', () {
      expect(AppRoutes.tourIdFromRouteName('/'), isNull);
      expect(AppRoutes.tourIdFromRouteName('/tour'), isNull);
      expect(AppRoutes.tourIdFromRouteName('/tour/a/b'), isNull);
      expect(AppRoutes.tourIdFromRouteName('/privacy'), isNull);
      expect(AppRoutes.tourIdFromRouteName(null), isNull);
    });

    test('ссылка «Поделиться» ведёт на /tour/<id>', () {
      expect(AppRoutes.tourShareUrl('tour-1'),
          startsWith('https://sapargo.kz/tour/tour-1'));
    });

    test('onGenerateRoute открывает тур по ссылке, а / оставляет home', () {
      final route =
          AppRoutes.onGenerateRoute(const RouteSettings(name: '/tour/t-1'));
      expect(route, isNotNull);
      expect(route!.settings.name, '/tour/t-1');
      expect(AppRoutes.onGenerateRoute(const RouteSettings(name: '/')), isNull);
    });

    testWidgets('ссылка на тур открывается поверх каталога (назад → каталог)',
        (tester) async {
      await tester.pumpWidget(const MaterialApp(
        home: Scaffold(body: Text('CATALOG')),
        initialRoute: '/tour/t-404',
        onGenerateRoute: AppRoutes.onGenerateRoute,
      ));
      // Экран загрузки тура по ссылке поверх каталога.
      expect(find.byType(TourLinkScreen), findsOneWidget);
      final navigator = tester.state<NavigatorState>(find.byType(Navigator));
      expect(navigator.canPop(), isTrue);
    });
  });

  group('Гость', () {
    testWidgets('«Мои брони» без входа — приглашение войти, без запроса к API',
        (tester) async {
      expect(ApiService.isLoggedIn, isFalse);
      await tester.pumpWidget(const MaterialApp(home: BookingsListScreen()));
      await tester.pump();
      expect(find.byType(GuestGateView), findsOneWidget);
      expect(find.text('Здесь будут ваши брони'), findsOneWidget);
      expect(find.text('Войти'), findsOneWidget);
    });

    testWidgets('бронь без входа: окно «зачем входить», «Не сейчас» → false',
        (tester) async {
      bool? result;
      await tester.pumpWidget(MaterialApp(
        home: Builder(
          builder: (context) => Scaffold(
            body: ElevatedButton(
              onPressed: () async =>
                  result = await requireLogin(context, LoginReason.booking),
              child: const Text('BOOK'),
            ),
          ),
        ),
      ));
      await tester.tap(find.text('BOOK'));
      await tester.pumpAndSettle();
      expect(find.text('Войдите, чтобы забронировать'), findsOneWidget);
      expect(find.text('Создать аккаунт'), findsOneWidget);
      await tester.tap(find.text('Не сейчас'));
      await tester.pumpAndSettle();
      expect(result, isFalse);
      expect(find.text('BOOK'), findsOneWidget);
    });

    testWidgets('отзыв без входа: окно с текстом про отзывы', (tester) async {
      await tester.pumpWidget(MaterialApp(
        home: Builder(
          builder: (context) => Scaffold(
            body: ElevatedButton(
              onPressed: () => requireLogin(context, LoginReason.review),
              child: const Text('REVIEW'),
            ),
          ),
        ),
      ));
      await tester.tap(find.text('REVIEW'));
      await tester.pumpAndSettle();
      expect(find.text('Войдите, чтобы оставить отзыв'), findsOneWidget);
    });
  });
}
