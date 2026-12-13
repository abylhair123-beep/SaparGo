import 'package:flutter/material.dart';
import '../models/tour.dart';
import '../services/api_service.dart';
import '../services/locale_service.dart';
import '../theme/app_colors.dart';
import '../theme/app_text_styles.dart';
import '../widgets/tour_card.dart';
import '../navigation/app_routes.dart';
import 'auth_screen.dart';

class FavoritesScreen extends StatefulWidget {
  const FavoritesScreen({super.key});

  @override
  State<FavoritesScreen> createState() => _FavoritesScreenState();
}

class _FavoritesScreenState extends State<FavoritesScreen> {
  List<Tour> _favorites = [];
  bool _isLoading = true;

  @override
  void initState() {
    super.initState();
    _loadFavorites();
  }

  Future<void> _loadFavorites() async {
    setState(() => _isLoading = true);
    final tours = await ApiService.getFavorites();
    if (mounted) {
      setState(() {
        _favorites = tours;
        _isLoading = false;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppColors.bg,
      appBar: AppBar(
        backgroundColor: Colors.transparent,
        elevation: 0,
        title: Text(LocaleService.tr('my_favorites'),
            style: AppText.h3.copyWith(fontSize: 18)),
        centerTitle: true,
      ),
      body: SafeArea(
        child: Column(
          children: [
            ValueListenableBuilder(
              valueListenable: ApiService.userNotifier,
              builder: (context, user, _) =>
                  user == null ? _guestSyncBanner() : const SizedBox.shrink(),
            ),
            Expanded(
              child: RefreshIndicator(
                onRefresh: _loadFavorites,
                color: AppColors.teal,
                child: _isLoading
                    ? const Center(
                        child: CircularProgressIndicator(color: AppColors.teal))
                    : _favorites.isEmpty
                        ? _emptyView()
                        : ListView.separated(
                            padding: const EdgeInsets.symmetric(
                                horizontal: 20, vertical: 12),
                            itemCount: _favorites.length,
                            separatorBuilder: (_, __) =>
                                const SizedBox(height: 14),
                            itemBuilder: (context, index) {
                              final tour = _favorites[index];
                              return TourCard(
                                tour: tour,
                                onTap: () async {
                                  await Navigator.of(context).push(
                                    AppRoutes.tourRoute(tour),
                                  );
                                  _loadFavorites();
                                },
                              );
                            },
                          ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  /// Гость может сохранять туры (локально). Предлагаем войти, чтобы
  /// избранное не потерялось и было на всех устройствах.
  Widget _guestSyncBanner() {
    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 8, 20, 4),
      child: Material(
        color: AppColors.teal.withValues(alpha: 0.08),
        borderRadius: BorderRadius.circular(14),
        child: InkWell(
          borderRadius: BorderRadius.circular(14),
          onTap: () async {
            await Navigator.of(context).push(
              MaterialPageRoute<void>(builder: (_) => const AuthScreen()),
            );
            if (mounted) _loadFavorites();
          },
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
            child: Row(
              children: [
                const Icon(Icons.cloud_done_outlined,
                    color: AppColors.teal, size: 22),
                const SizedBox(width: 10),
                Expanded(
                  child: Text(
                    LocaleService.tr('gate_fav_hint'),
                    style: AppText.work(size: 13.5, color: AppColors.ink),
                  ),
                ),
                const SizedBox(width: 8),
                Text(LocaleService.tr('gate_login'),
                    style: AppText.work(
                        size: 13.5,
                        weight: FontWeight.w600,
                        color: AppColors.teal)),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _emptyView() {
    return ListView(
      children: [
        SizedBox(height: MediaQuery.of(context).size.height * 0.2),
        Center(
          child: Column(
            children: [
              Container(
                width: 80,
                height: 80,
                decoration: const BoxDecoration(
                  color: Color(0xFFFFEBEE),
                  shape: BoxShape.circle,
                ),
                child: const Icon(Icons.favorite_border_rounded,
                    size: 40, color: Color(0xFFE53935)),
              ),
              const SizedBox(height: 16),
              Text(
                LocaleService.tr('fav_empty_title'),
                style: AppText.h3.copyWith(fontSize: 17),
              ),
              const SizedBox(height: 6),
              Text(
                LocaleService.tr('fav_empty_desc'),
                textAlign: TextAlign.center,
                style: AppText.work(size: 13, color: AppColors.muted),
              ),
            ],
          ),
        ),
      ],
    );
  }
}
