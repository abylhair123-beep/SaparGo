import 'dart:async';

import 'package:flutter/material.dart';
import '../models/tour.dart';
import '../services/api_service.dart';
import '../services/locale_service.dart';
import '../theme/app_colors.dart';
import '../theme/app_text_styles.dart';
import '../widgets/app_icon.dart';
import '../widgets/category_chip.dart';
import '../widgets/icon_circle_button.dart';
import '../widgets/sapar_logo.dart';
import '../widgets/tour_card.dart';
import 'bookings_list_screen.dart';
import 'create_tour_screen.dart';
import 'favorites_screen.dart';
import 'profile_screen.dart';
import 'search_screen.dart';
import 'tickets_screen.dart';
import 'tour_detail_screen.dart';

class HomeScreen extends StatefulWidget {
  const HomeScreen({super.key});

  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> {
  int _tabIndex = 0;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppColors.bg,
      body: SafeArea(
        child: _buildCurrentTab(),
      ),
      bottomNavigationBar: _BottomTabBar(
        index: _tabIndex,
        onChanged: (i) => setState(() => _tabIndex = i),
      ),
    );
  }

  Widget _buildCurrentTab() {
    switch (_tabIndex) {
      case 1:
        return const TicketsScreen();
      case 2:
        return const SearchScreen();
      case 3:
        return const BookingsListScreen();
      case 4:
        return const ProfileScreen();
      default:
        return _HomeCatalogTab(
          onOpenSearch: () => setState(() => _tabIndex = 2),
          onOpenTickets: () => setState(() => _tabIndex = 1),
        );
    }
  }
}

class _HomeCatalogTab extends StatefulWidget {
  const _HomeCatalogTab({required this.onOpenSearch, this.onOpenTickets});

  final VoidCallback onOpenSearch;
  final VoidCallback? onOpenTickets;

  @override
  State<_HomeCatalogTab> createState() => _HomeCatalogTabState();
}

class _HomeCatalogTabState extends State<_HomeCatalogTab> {
  String _activeCategory = 'Пляжный отдых';
  List<Tour> _tours = [];
  bool _isLoading = true;
  final TextEditingController _searchController = TextEditingController();
  final FocusNode _searchFocus = FocusNode();

  // Умный поиск (подсказки как в Kaspi)
  Timer? _searchDebounce;
  List<SearchSuggestion> _suggestions = [];
  bool _suggestLoading = false;

  static const _categories = [
    'Пляжный отдых',
    'Горы',
    'Визовые туры',
    'Санатории',
    'Круизы',
  ];

  @override
  void initState() {
    super.initState();
    _searchFocus.addListener(() => setState(() {}));
    _loadTours();
  }

  @override
  void dispose() {
    _searchDebounce?.cancel();
    _searchController.dispose();
    _searchFocus.dispose();
    super.dispose();
  }

  void _onHomeSearchChanged(String value) {
    _loadTours(); // живой фильтр каталога
    _searchDebounce?.cancel();
    final q = value.trim();
    if (q.isEmpty) {
      setState(() => _suggestions = []);
      return;
    }
    setState(() => _suggestLoading = true);
    _searchDebounce = Timer(const Duration(milliseconds: 250), () async {
      final items = await ApiService.getSuggestions(q);
      if (mounted) {
        setState(() {
          _suggestions = items;
          _suggestLoading = false;
        });
      }
    });
  }

  Future<void> _selectHomeSuggestion(String text) async {
    _searchController.text = text;
    _searchController.selection = TextSelection.collapsed(offset: text.length);
    _searchFocus.unfocus();
    await ApiService.addRecentSearch(text);
    setState(() => _suggestions = []);
    _loadTours();
  }

  Future<void> _loadTours() async {
    setState(() => _isLoading = true);
    try {
      final tours = await ApiService.getTours(
        category: _activeCategory,
        search: _searchController.text,
      );
      if (mounted) {
        setState(() {
          _tours = tours;
          _isLoading = false;
        });
      }
    } catch (_) {
      if (mounted) {
        setState(() => _isLoading = false);
      }
    }
  }

  void _onCategorySelected(String category) {
    if (_activeCategory == category) return;
    setState(() => _activeCategory = category);
    _loadTours();
  }

  Widget _buildHomeSuggestions() {
    if (!_suggestLoading && _suggestions.isEmpty) return const SizedBox.shrink();
    return Container(
      margin: const EdgeInsets.only(top: 6),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: AppColors.border),
      ),
      child: _suggestLoading && _suggestions.isEmpty
          ? const Padding(
              padding: EdgeInsets.all(16),
              child: Center(
                child: SizedBox(
                  width: 18, height: 18,
                  child: CircularProgressIndicator(strokeWidth: 2, color: AppColors.teal),
                ),
              ),
            )
          : Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                for (final s in _suggestions)
                  InkWell(
                    onTap: () => _selectHomeSuggestion(s.text),
                    child: Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 11),
                      child: Row(
                        children: [
                          Icon(_homeSuggestIcon(s.type), size: 19, color: AppColors.muted),
                          const SizedBox(width: 12),
                          Expanded(
                            child: Text(
                              s.text,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: AppText.work(size: 14, color: AppColors.ink),
                            ),
                          ),
                          const Icon(Icons.north_west_rounded, size: 15, color: AppColors.mutedLight),
                        ],
                      ),
                    ),
                  ),
              ],
            ),
    );
  }

  static IconData _homeSuggestIcon(String type) {
    switch (type) {
      case 'tour':
        return Icons.card_travel_rounded;
      case 'agency':
        return Icons.apartment_rounded;
      case 'category':
        return Icons.category_rounded;
      default:
        return Icons.place_outlined;
    }
  }

  Future<void> _openCreateTour() async {
    final created = await Navigator.of(context).push<bool>(
      MaterialPageRoute(builder: (_) => const CreateTourScreen()),
    );
    if (created == true && mounted) {
      // Показываем все туры, чтобы новый точно попал в список
      setState(() {
        _activeCategory = 'Все';
        _searchController.clear();
      });
      _loadTours();
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppColors.bg,
      // Кнопка «+Тур» доступна только турагентствам (роль agency).
      floatingActionButton: ValueListenableBuilder(
        valueListenable: ApiService.userNotifier,
        builder: (context, user, _) {
          if (user?.isAgency != true) return const SizedBox.shrink();
          return FloatingActionButton.extended(
            onPressed: _openCreateTour,
            backgroundColor: AppColors.teal,
            foregroundColor: Colors.white,
            icon: const Icon(Icons.add),
            label: Text(LocaleService.tr('fab_tour'), style: AppText.sora(size: 14, color: Colors.white)),
          );
        },
      ),
      body: RefreshIndicator(
        onRefresh: _loadTours,
        color: AppColors.teal,
        child: ListView(
          physics: const AlwaysScrollableScrollPhysics(),
          padding: const EdgeInsets.fromLTRB(20, 12, 20, 8),
          children: [
            _TopBar(),
            const SizedBox(height: 16),
            _SearchBar(
              controller: _searchController,
              focusNode: _searchFocus,
              onChanged: _onHomeSearchChanged,
              onSubmitted: (val) {
                if (val.trim().isNotEmpty) ApiService.addRecentSearch(val.trim());
                _searchFocus.unfocus();
                _loadTours();
              },
            ),
            if (_searchFocus.hasFocus && _searchController.text.trim().isNotEmpty)
              _buildHomeSuggestions(),
            const SizedBox(height: 14),
            // Быстрый переключатель сервисов
            Row(
              children: [
                Expanded(
                  child: _serviceQuickButton(
                    icon: Icons.beach_access_rounded,
                    label: LocaleService.tr('svc_tours'),
                    isActive: true,
                    onTap: () {},
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: _serviceQuickButton(
                    icon: Icons.flight_takeoff_rounded,
                    label: LocaleService.tr('svc_flights'),
                    isActive: false,
                    onTap: () {
                      Navigator.of(context).push(
                        MaterialPageRoute(builder: (_) => const TicketsScreen(initialTransportType: 'flight')),
                      );
                    },
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: _serviceQuickButton(
                    icon: Icons.train_rounded,
                    label: LocaleService.tr('svc_trains'),
                    isActive: false,
                    onTap: () {
                      Navigator.of(context).push(
                        MaterialPageRoute(builder: (_) => const TicketsScreen(initialTransportType: 'train')),
                      );
                    },
                  ),
                ),
              ],
            ),
            const SizedBox(height: 14),
            SizedBox(
              height: 40,
              child: ListView.separated(
                scrollDirection: Axis.horizontal,
                itemCount: _categories.length,
                separatorBuilder: (_, __) => const SizedBox(width: 8),
                itemBuilder: (context, i) {
                  final label = _categories[i];
                  return CategoryChip(
                    label: LocaleService.categoryLabel(label),
                    active: label == _activeCategory,
                    onTap: () => _onCategorySelected(label),
                  );
                },
              ),
            ),
            const SizedBox(height: 18),
            const _PromoBanner(),
            const SizedBox(height: 22),
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Text(LocaleService.tr('popular_tours'), style: AppText.h3),
                GestureDetector(
                  onTap: () {
                    setState(() {
                      _activeCategory = 'Все';
                      _searchController.clear();
                    });
                    _loadTours();
                  },
                  child: Text(
                    LocaleService.tr('all_tours'),
                    style: AppText.work(
                      size: 13.5,
                      weight: FontWeight.w600,
                      color: AppColors.teal,
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 12),
            if (_isLoading)
              const Padding(
                padding: EdgeInsets.symmetric(vertical: 40),
                child: Center(child: CircularProgressIndicator(color: AppColors.teal)),
              )
            else if (_tours.isEmpty)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 40),
                child: Center(
                  child: Column(
                    children: [
                      const Icon(Icons.search_off_rounded, size: 48, color: AppColors.mutedLight),
                      const SizedBox(height: 10),
                      Text(
                        LocaleService.tr('no_tours_in_category'),
                        style: AppText.work(size: 14, color: AppColors.muted),
                      ),
                    ],
                  ),
                ),
              )
            else
              for (final tour in _tours)
                Padding(
                  padding: const EdgeInsets.only(bottom: 14),
                  child: TourCard(
                    tour: tour,
                    onTap: () {
                      Navigator.of(context).push(
                        MaterialPageRoute(
                          builder: (_) => TourDetailScreen(tour: tour),
                        ),
                      );
                    },
                  ),
                ),
          ],
        ),
      ),
    );
  }

  Widget _serviceQuickButton({
    required IconData icon,
    required String label,
    required bool isActive,
    required VoidCallback onTap,
  }) {
    return Container(
      decoration: BoxDecoration(
        color: isActive ? AppColors.teal : Colors.white,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(
          color: isActive ? AppColors.teal : AppColors.border,
        ),
        boxShadow: isActive
            ? [
                BoxShadow(
                  color: AppColors.teal.withValues(alpha: 0.25),
                  blurRadius: 8,
                  offset: const Offset(0, 3),
                ),
              ]
            : null,
      ),
      child: Material(
        color: Colors.transparent,
        child: InkWell(
          onTap: onTap,
          borderRadius: BorderRadius.circular(14),
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: 10, horizontal: 8),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Icon(icon, size: 16, color: isActive ? Colors.white : AppColors.ink),
                const SizedBox(width: 6),
                Flexible(
                  child: Text(
                    label,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      color: isActive ? Colors.white : AppColors.ink,
                      fontSize: 12.5,
                      fontWeight: isActive ? FontWeight.w700 : FontWeight.w600,
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _TopBar extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder(
      valueListenable: ApiService.userNotifier,
      builder: (context, user, _) {
        final displayName = user?.fullName.isNotEmpty == true ? user!.fullName.split(' ').first : LocaleService.tr('guest');
        final initial = displayName.isNotEmpty ? displayName[0].toUpperCase() : 'А';

        return Column(
          children: [
            // Брендовая строка: знак Sapar + действия
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Row(
                  children: [
                    const SaparLogo(size: 30),
                    const SizedBox(width: 8),
                    Text(
                      'SAPAR',
                      style: AppText.sora(
                        size: 16,
                        weight: FontWeight.w800,
                        color: AppColors.ink,
                        letterSpacing: 1.2,
                      ),
                    ),
                  ],
                ),
                Row(
                  children: [
                    IconCircleButton(
                      svg: AppIcons.heart,
                      background: Colors.white,
                      border: AppColors.border,
                      iconColor: const Color(0xFFE53935),
                      onTap: () {
                        Navigator.of(context).push(
                          MaterialPageRoute(builder: (_) => const FavoritesScreen()),
                        );
                      },
                    ),
                    const SizedBox(width: 8),
                    IconCircleButton(
                      svg: AppIcons.bell,
                      background: Colors.white,
                      border: AppColors.border,
                      onTap: () {
                        ScaffoldMessenger.of(context).showSnackBar(
                          SnackBar(content: Text(LocaleService.tr('notifications_empty'))),
                        );
                      },
                    ),
                  ],
                ),
              ],
            ),
            const SizedBox(height: 14),
            // Приветствие пользователя
            Row(
              children: [
                CircleAvatar(
                  radius: 20,
                  backgroundColor: AppColors.teal,
                  child: Text(
                    initial,
                    style: const TextStyle(color: Colors.white, fontWeight: FontWeight.bold),
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text('${LocaleService.tr('hello')}, $displayName', style: AppText.work(size: 13, color: AppColors.muted)),
                      Text(LocaleService.tr('where_to_fly'), style: AppText.h4.copyWith(fontSize: 16)),
                    ],
                  ),
                ),
              ],
            ),
          ],
        );
      },
    );
  }
}

class _SearchBar extends StatelessWidget {
  const _SearchBar({
    required this.controller,
    required this.focusNode,
    required this.onChanged,
    required this.onSubmitted,
  });

  final TextEditingController controller;
  final FocusNode focusNode;
  final ValueChanged<String> onChanged;
  final ValueChanged<String> onSubmitted;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 4),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: AppColors.border, width: 1.4),
      ),
      child: Row(
        children: [
          const AppIcon(AppIcons.search, size: 18, color: AppColors.muted),
          const SizedBox(width: 10),
          Expanded(
            child: TextField(
              controller: controller,
              focusNode: focusNode,
              textInputAction: TextInputAction.search,
              onChanged: onChanged,
              onSubmitted: onSubmitted,
              decoration: InputDecoration(
                hintText: LocaleService.tr('search_hint'),
                hintStyle: AppText.work(size: 14.5, color: AppColors.mutedLight),
                border: InputBorder.none,
                isDense: true,
                contentPadding: const EdgeInsets.symmetric(vertical: 10),
              ),
              style: AppText.work(size: 14.5, color: AppColors.ink),
            ),
          ),
          if (controller.text.isNotEmpty)
            GestureDetector(
              onTap: () {
                controller.clear();
                onChanged('');
              },
              child: const Icon(Icons.close, size: 18, color: AppColors.muted),
            ),
        ],
      ),
    );
  }
}

class _PromoBanner extends StatelessWidget {
  const _PromoBanner();

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<Locale>(
      valueListenable: LocaleService.localeNotifier,
      builder: (context, _, __) => Container(
      padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 18),
      decoration: BoxDecoration(
        gradient: const LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [AppColors.teal, AppColors.tealDark],
        ),
        borderRadius: BorderRadius.circular(18),
      ),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                LocaleService.tr('promo_discount'),
                style: AppText.work(size: 12, weight: FontWeight.w600, color: const Color(0xFFBFEAE4)),
              ),
              const SizedBox(height: 4),
              Text(
                LocaleService.tr('promo_title'),
                style: AppText.sora(size: 17, color: Colors.white),
              ),
            ],
          ),
          const Icon(Icons.flight_takeoff_rounded, color: Color(0xFFFF9A85), size: 40),
        ],
      ),
      ),
    );
  }
}

class _BottomTabBar extends StatelessWidget {
  const _BottomTabBar({required this.index, required this.onChanged});

  final int index;
  final ValueChanged<int> onChanged;

  List<(String, String)> _getTabs() => [
    (AppIcons.home, LocaleService.tr('nav_home')),
    (AppIcons.flight, LocaleService.tr('nav_tickets')),
    (AppIcons.searchTab, LocaleService.tr('nav_search')),
    (AppIcons.ticket, LocaleService.tr('nav_bookings')),
    (AppIcons.user, LocaleService.tr('nav_profile')),
  ];

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<Locale>(
      valueListenable: LocaleService.localeNotifier,
      builder: (context, _, __) {
        final tabs = _getTabs();
        return Container(
          decoration: const BoxDecoration(
            color: Colors.white,
            border: Border(top: BorderSide(color: AppColors.border)),
          ),
          child: SafeArea(
            top: false,
            child: Padding(
              padding: const EdgeInsets.only(top: 12, bottom: 6),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.spaceEvenly,
                children: [
                  for (var i = 0; i < tabs.length; i++)
                    GestureDetector(
                      onTap: () => onChanged(i),
                      behavior: HitTestBehavior.opaque,
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          AppIcon(
                            tabs[i].$1,
                            size: 20,
                            color: i == index ? AppColors.teal : AppColors.mutedLight,
                          ),
                          const SizedBox(height: 4),
                          Text(
                            tabs[i].$2,
                            style: AppText.work(
                              size: 11,
                              weight: i == index ? FontWeight.w600 : FontWeight.w400,
                              color: i == index ? AppColors.teal : AppColors.mutedLight,
                            ),
                          ),
                        ],
                      ),
                    ),
                ],
              ),
            ),
          ),
        );
      },
    );
  }
}
