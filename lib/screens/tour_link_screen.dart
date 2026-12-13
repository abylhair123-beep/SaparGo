import 'package:flutter/material.dart';

import '../models/tour.dart';
import '../services/api_service.dart';
import '../services/locale_service.dart';
import '../theme/app_colors.dart';
import '../theme/app_text_styles.dart';
import '../widgets/primary_button.dart';
import 'home_screen.dart';
import 'tour_detail_screen.dart';

/// Открытие тура по ссылке `/tour/<id>`: загружает тур и показывает карточку.
/// Работает без входа в аккаунт.
class TourLinkScreen extends StatefulWidget {
  const TourLinkScreen({super.key, required this.tourId});

  final String tourId;

  @override
  State<TourLinkScreen> createState() => _TourLinkScreenState();
}

enum _LinkState { loading, found, notFound, error }

class _TourLinkScreenState extends State<TourLinkScreen> {
  _LinkState _state = _LinkState.loading;
  Tour? _tour;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() => _state = _LinkState.loading);
    final result = await ApiService.getTourById(widget.tourId);
    if (!mounted) return;
    setState(() {
      _tour = result.tour;
      _state = result.tour != null
          ? _LinkState.found
          : (result.notFound ? _LinkState.notFound : _LinkState.error);
    });
  }

  void _openCatalog() {
    final navigator = Navigator.of(context);
    if (navigator.canPop()) {
      navigator.popUntil((route) => route.isFirst);
    } else {
      navigator.pushReplacement(MaterialPageRoute(
        settings: const RouteSettings(name: '/'),
        builder: (_) => const HomeScreen(),
      ));
    }
  }

  @override
  Widget build(BuildContext context) {
    if (_state == _LinkState.found && _tour != null) {
      return TourDetailScreen(tour: _tour!);
    }
    return Scaffold(
      backgroundColor: AppColors.bg,
      appBar: AppBar(
        backgroundColor: Colors.transparent,
        elevation: 0,
        leading: IconButton(
          icon: const Icon(Icons.arrow_back_rounded, color: AppColors.ink),
          onPressed: _openCatalog,
        ),
      ),
      body: SafeArea(
        child: Center(
          child: _state == _LinkState.loading
              ? const CircularProgressIndicator(color: AppColors.teal)
              : ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 420),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 24),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(
                          _state == _LinkState.notFound
                              ? Icons.travel_explore_rounded
                              : Icons.wifi_off_rounded,
                          size: 56,
                          color: AppColors.mutedLight,
                        ),
                        const SizedBox(height: 16),
                        Text(
                          _state == _LinkState.notFound
                              ? LocaleService.tr('tour_not_found')
                              : LocaleService.tr('tour_link_error'),
                          textAlign: TextAlign.center,
                          style: AppText.h3.copyWith(fontSize: 18),
                        ),
                        if (_state == _LinkState.notFound) ...[
                          const SizedBox(height: 8),
                          Text(
                            LocaleService.tr('tour_not_found_desc'),
                            textAlign: TextAlign.center,
                            style:
                                AppText.work(size: 14, color: AppColors.muted),
                          ),
                        ],
                        const SizedBox(height: 24),
                        PrimaryButton(
                          title: LocaleService.tr('back_to_catalog'),
                          onTap: _openCatalog,
                        ),
                        if (_state == _LinkState.error) ...[
                          const SizedBox(height: 10),
                          TextButton(
                            onPressed: _load,
                            child: Text(LocaleService.tr('retry'),
                                style: AppText.work(
                                    size: 14, color: AppColors.teal)),
                          ),
                        ],
                      ],
                    ),
                  ),
                ),
        ),
      ),
    );
  }
}
