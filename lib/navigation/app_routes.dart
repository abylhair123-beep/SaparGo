import 'package:flutter/material.dart';

import '../models/tour.dart';
import '../screens/home_screen.dart';
import '../screens/tour_detail_screen.dart';
import '../screens/tour_link_screen.dart';
import '../services/api_service.dart';

/// Адреса экранов, которые можно открыть по ссылке
/// (сайт sapargo.kz и диплинки в приложении).
///
/// - `/tour/<id>` — карточка тура (основной адрес, им делятся);
/// - `/tours/<id>` и `/?tour=<id>` — старые формы ссылок, тоже открываются.
///
/// Каталог, поиск и карточка тура доступны без входа: аккаунт нужен
/// только для брони, отзыва и раздела «Мои брони».
class AppRoutes {
  AppRoutes._();

  static const siteUrl = 'https://sapargo.kz';

  static String tourPath(String tourId) =>
      '/tour/${Uri.encodeComponent(tourId)}';

  /// Ссылка «Поделиться»: с реферальным кодом блогера, если он есть.
  static String tourShareUrl(String tourId) {
    final ref = ApiService.activeReferralCode;
    final base = '$siteUrl${tourPath(tourId)}';
    return ref != null ? '$base?ref=${Uri.encodeQueryComponent(ref)}' : base;
  }

  /// Достаёт id тура из имени маршрута / пути ссылки, иначе `null`.
  static String? tourIdFromRouteName(String? name) {
    if (name == null || name.isEmpty) return null;
    final uri = Uri.tryParse(name);
    if (uri == null) return null;
    final segments = uri.pathSegments.where((s) => s.isNotEmpty).toList();
    if (segments.length == 2 &&
        (segments[0] == 'tour' || segments[0] == 'tours')) {
      return segments[1];
    }
    if (segments.isEmpty) {
      final q = uri.queryParameters['tour'];
      if (q != null && q.trim().isNotEmpty) return q.trim();
    }
    return null;
  }

  /// Маршрут карточки тура с именем `/tour/<id>`: на сайте адрес в строке
  /// браузера меняется, и ссылку можно скопировать.
  static Route<void> tourRoute(Tour tour) => MaterialPageRoute<void>(
        settings: RouteSettings(name: tourPath(tour.id)),
        builder: (_) => TourDetailScreen(tour: tour),
      );

  static Future<void> openTour(BuildContext context, Tour tour) =>
      Navigator.of(context).push(tourRoute(tour));

  /// Для `MaterialApp.onGenerateRoute`: ссылки на тур.
  /// `/` обслуживает `home`, всё остальное — `null`.
  static Route<dynamic>? onGenerateRoute(RouteSettings settings) {
    final tourId = tourIdFromRouteName(settings.name);
    if (tourId != null) {
      return MaterialPageRoute<void>(
        settings: RouteSettings(
            name: tourPath(tourId), arguments: settings.arguments),
        builder: (_) => TourLinkScreen(tourId: tourId),
      );
    }
    return null;
  }

  /// Неизвестный адрес → каталог (а не красный экран ошибки).
  static Route<dynamic> onUnknownRoute(RouteSettings settings) =>
      MaterialPageRoute<void>(
        settings: const RouteSettings(name: '/'),
        builder: (_) => const HomeScreen(),
      );
}
