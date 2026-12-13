import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:image_picker/image_picker.dart';
import 'package:share_plus/share_plus.dart';
import '../models/hotel_details.dart';
import '../models/review.dart';
import '../models/tour.dart';
import '../navigation/app_routes.dart';
import '../services/api_service.dart';
import '../services/locale_service.dart';
import '../theme/app_colors.dart';
import '../theme/app_text_styles.dart';
import '../widgets/app_icon.dart';
import '../widgets/auth_guard.dart';
import '../widgets/detail_sheet.dart';
import '../widgets/icon_circle_button.dart';
import '../widgets/photo_gallery_viewer.dart';
import '../widgets/primary_button.dart';
import '../widgets/tour_card.dart';
import '../widgets/tour_photo.dart';
import 'booking_screen.dart';

class TourDetailScreen extends StatefulWidget {
  const TourDetailScreen({super.key, required this.tour});

  final Tour tour;

  @override
  State<TourDetailScreen> createState() => _TourDetailScreenState();
}

class _TourDetailScreenState extends State<TourDetailScreen> {
  List<TourReview> _reviews = [];
  bool _isLoadingReviews = true;
  bool _showAllReviews = false;

  List<Tour> _recommended = [];
  bool _loadingRecommended = true;

  static const int _reviewsPreview = 5;

  @override
  void initState() {
    super.initState();
    _loadReviews();
    _loadRecommended();
  }

  Future<void> _loadReviews() async {
    final list = await ApiService.getReviews(widget.tour.id);
    // Сначала самые хорошие: по рейтингу (убыв.), затем по дате (новые выше).
    list.sort((a, b) {
      final byRating = b.rating.compareTo(a.rating);
      if (byRating != 0) return byRating;
      return b.createdAt.compareTo(a.createdAt);
    });
    if (mounted) {
      setState(() {
        _reviews = list;
        _isLoadingReviews = false;
      });
    }
  }

  Future<void> _loadRecommended() async {
    final list = await ApiService.getTours(category: widget.tour.category);
    final filtered = list.where((t) => t.id != widget.tour.id).take(8).toList();
    if (mounted) {
      setState(() {
        _recommended = filtered;
        _loadingRecommended = false;
      });
    }
  }

  Future<void> _showAddReviewDialog() async {
    // Отзыв — только от вошедшего пользователя; после входа сразу открываем форму.
    if (!await requireLogin(context, LoginReason.review)) return;
    if (!mounted) return;
    double selectedRating = 5.0;
    final commentController = TextEditingController();
    final photos = <ReviewPhotoDraft>[];

    Future<void> pickPhoto(void Function(void Function()) setDialogState) async {
      try {
        final picked = await ImagePicker().pickImage(
          source: ImageSource.gallery,
          maxWidth: 1600,
          imageQuality: 85,
        );
        if (picked == null) return;
        final bytes = await picked.readAsBytes();
        setDialogState(() {
          photos.add(ReviewPhotoDraft(bytes: bytes, filename: picked.name));
        });
      } catch (_) {
        // Молча игнорируем отмену/ошибку выбора.
      }
    }

    showDialog(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDialogState) {
          return AlertDialog(
            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
            title: Text(LocaleService.tr('review_tour_title'), style: AppText.h3.copyWith(fontSize: 18)),
            // Фиксированная ширина: AlertDialog меряет контент через IntrinsicWidth,
            // а скролл-вьюпорты intrinsic-размеры не поддерживают.
            content: SizedBox(
              width: 320,
              child: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Row(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: List.generate(5, (index) {
                      final star = index + 1;
                      return IconButton(
                        icon: Icon(
                          star <= selectedRating ? Icons.star_rounded : Icons.star_border_rounded,
                          color: const Color(0xFFF39C12),
                          size: 32,
                        ),
                        onPressed: () {
                          setDialogState(() => selectedRating = star.toDouble());
                        },
                      );
                    }),
                  ),
                  const SizedBox(height: 12),
                  TextField(
                    controller: commentController,
                    maxLines: 3,
                    decoration: InputDecoration(
                      hintText: LocaleService.tr('review_tour_hint'),
                      hintStyle: AppText.work(size: 13, color: AppColors.mutedLight),
                      border: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(12),
                        borderSide: const BorderSide(color: AppColors.border),
                      ),
                    ),
                  ),
                  const SizedBox(height: 12),
                  // Превью выбранных фото + кнопка «Добавить фото».
                  // Горизонтальный SingleChildScrollView + Row (не ListView):
                  // ListView ломает AlertDialog, т.к. не умеет intrinsic-размеры.
                  SizedBox(
                    height: 72,
                    width: double.maxFinite,
                    child: SingleChildScrollView(
                      scrollDirection: Axis.horizontal,
                      child: Row(
                        children: [
                          for (var i = 0; i < photos.length; i++)
                            Padding(
                              padding: const EdgeInsets.only(right: 8),
                              child: Stack(
                                children: [
                                  ClipRRect(
                                    borderRadius: BorderRadius.circular(10),
                                    child: Image.memory(photos[i].bytes,
                                        width: 72, height: 72, fit: BoxFit.cover),
                                  ),
                                  Positioned(
                                    top: 2,
                                    right: 2,
                                    child: GestureDetector(
                                      onTap: () => setDialogState(() => photos.removeAt(i)),
                                      child: Container(
                                        decoration: const BoxDecoration(
                                          color: Colors.black54,
                                          shape: BoxShape.circle,
                                        ),
                                        child: const Icon(Icons.close_rounded, size: 16, color: Colors.white),
                                      ),
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          GestureDetector(
                            onTap: () => pickPhoto(setDialogState),
                            child: Container(
                              width: 72,
                              height: 72,
                              decoration: BoxDecoration(
                                color: AppColors.teal.withValues(alpha: 0.07),
                                borderRadius: BorderRadius.circular(10),
                                border: Border.all(color: AppColors.teal.withValues(alpha: 0.3)),
                              ),
                              child: Column(
                                mainAxisAlignment: MainAxisAlignment.center,
                                children: [
                                  const Icon(Icons.add_a_photo_outlined, size: 20, color: AppColors.teal),
                                  const SizedBox(height: 4),
                                  Text(LocaleService.tr('photo_word'),
                                      style: const TextStyle(fontSize: 11, color: AppColors.teal)),
                                ],
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ],
              ),
            ),
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.of(ctx).pop(),
                child: Text(LocaleService.tr('cancel'), style: AppText.work(color: AppColors.muted)),
              ),
              ElevatedButton(
                style: ElevatedButton.styleFrom(
                  backgroundColor: AppColors.teal,
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                ),
                onPressed: () async {
                  final messenger = ScaffoldMessenger.of(context);
                  if (commentController.text.trim().isEmpty) {
                    messenger.showSnackBar(
                      SnackBar(content: Text(LocaleService.tr('review_empty_comment'))),
                    );
                    return;
                  }
                  final error = await ApiService.addReview(
                    tourId: widget.tour.id,
                    rating: selectedRating,
                    comment: commentController.text,
                    photos: List.of(photos),
                  );
                  _loadReviews();
                  if (ctx.mounted) Navigator.of(ctx).pop();
                  messenger.showSnackBar(
                    SnackBar(
                      content: Text(error ?? LocaleService.tr('review_added')),
                      backgroundColor: error == null ? null : Colors.red.shade700,
                    ),
                  );
                },
                child: Text(LocaleService.tr('send'), style: const TextStyle(color: Colors.white)),
              ),
            ],
          );
        },
      ),
    );
  }

  // ======================= Квадратики-инфо (кликабельные) =======================

  void _showInfoSheet(_InfoKind kind) {
    final tour = widget.tour;
    switch (kind) {
      case _InfoKind.dates:
        DetailSheet.show(
          context,
          title: LocaleService.tr('info_dates'),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              DetailSheet.factRow(Icons.calendar_today_rounded, LocaleService.tr('info_dates'), tour.dates),
              DetailSheet.factRow(Icons.nightlight_round, LocaleService.tr('info_duration'), tour.nights),
              const SizedBox(height: 8),
              DetailSheet.paragraph(LocaleService.tr('dates_note')),
            ],
          ),
        );
      case _InfoKind.duration:
        DetailSheet.show(
          context,
          title: LocaleService.tr('info_duration'),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              DetailSheet.factRow(Icons.nightlight_round, LocaleService.tr('info_duration'), tour.nights),
              const SizedBox(height: 8),
              DetailSheet.paragraph(LocaleService.tr('duration_note')),
            ],
          ),
        );
      case _InfoKind.meal:
        DetailSheet.show(
          context,
          title: LocaleService.tr('info_meal'),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              DetailSheet.factRow(Icons.restaurant_rounded, LocaleService.tr('info_meal'),
                  '${tour.meal}${tour.mealType.isNotEmpty ? ' (${tour.mealType})' : ''}'),
              const SizedBox(height: 8),
              DetailSheet.paragraph(_mealDescription(tour)),
            ],
          ),
        );
      case _InfoKind.departure:
        DetailSheet.show(
          context,
          title: LocaleService.tr('info_departure'),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              DetailSheet.factRow(Icons.flight_takeoff_rounded, LocaleService.tr('info_departure'), tour.departureCity),
              const SizedBox(height: 8),
              DetailSheet.paragraph(LocaleService.tr('departure_note')),
            ],
          ),
        );
    }
  }

  String _mealDescription(Tour tour) {
    switch (tour.mealType.toUpperCase()) {
      case 'UAI':
        return LocaleService.tr('meal_uai_desc');
      case 'AI':
        return LocaleService.tr('meal_ai_desc');
      case 'FB':
        return LocaleService.tr('meal_fb_desc');
      case 'HB':
        return LocaleService.tr('meal_hb_desc');
      case 'BB':
        return LocaleService.tr('meal_bb_desc');
      case 'RO':
      case 'OB':
        return LocaleService.tr('meal_ro_desc');
      default:
        return LocaleService.tr('meal_generic_desc');
    }
  }

  // ===== Чипы под рейтингом (линия пляжа, аэропорт, питание, категория) =====
  Widget _buildInfoChips(Tour tour) {
    final d = tour.hotelDetails;
    final chips = <Widget>[];
    void add(IconData icon, String text) {
      if (text.trim().isEmpty) return;
      chips.add(Container(
        padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 7),
        decoration: BoxDecoration(color: AppColors.sand, borderRadius: BorderRadius.circular(999)),
        child: Row(mainAxisSize: MainAxisSize.min, children: [
          Icon(icon, size: 14, color: AppColors.teal),
          const SizedBox(width: 6),
          Text(text, style: AppText.work(size: 12.5, weight: FontWeight.w600, color: AppColors.ink)),
        ]),
      ));
    }

    if (tour.beachLine > 0) {
      add(Icons.waves_rounded, '${tour.beachLine} ${LocaleService.tr('beach_line_word')}');
    }
    if (d.airportDistanceKm != null) {
      add(Icons.flight_rounded, '${d.airportDistanceKm} ${LocaleService.tr('km_short')} ${LocaleService.tr('to_airport')}');
    }
    if (tour.meal.isNotEmpty) add(Icons.restaurant_rounded, tour.meal);
    if (tour.category.isNotEmpty) add(Icons.landscape_rounded, tour.category);
    if (chips.isEmpty) return const SizedBox.shrink();
    return Wrap(spacing: 8, runSpacing: 8, children: chips);
  }

  // ===== Что входит в стоимость тура =====
  Widget _buildBenefitsSection(Tour tour) {
    final items = tour.included;
    if (items.isEmpty) return const SizedBox.shrink();
    const previewCount = 6;
    final preview = items.take(previewCount).toList();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            Expanded(child: Text(LocaleService.tr('whats_included'), style: AppText.h4)),
            if (items.length > previewCount)
              GestureDetector(
                onTap: () => _showBenefitsSheet(tour),
                child: Text(LocaleService.tr('details_more'),
                    style: AppText.work(size: 13, weight: FontWeight.w700, color: AppColors.teal)),
              ),
          ],
        ),
        const SizedBox(height: 6),
        for (final it in preview) _benefitRow(it),
      ],
    );
  }

  void _showBenefitsSheet(Tour tour) {
    DetailSheet.show(
      context,
      title: LocaleService.tr('whats_included'),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [for (final it in tour.included) _benefitRow(it)],
      ),
    );
  }

  Widget _benefitRow(String text) {
    final meta = _benefitMeta(text);
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 8),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Container(
            width: 36,
            height: 36,
            decoration: BoxDecoration(
              color: AppColors.teal.withValues(alpha: 0.09),
              borderRadius: BorderRadius.circular(10),
            ),
            child: Icon(meta.$1, size: 19, color: AppColors.teal),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(text, style: AppText.work(size: 14, weight: FontWeight.w600)),
                if (meta.$2 != null) ...[
                  const SizedBox(height: 2),
                  Text(meta.$2!,
                      style: AppText.work(size: 12.5, color: AppColors.muted).copyWith(height: 1.35)),
                ],
              ],
            ),
          ),
        ],
      ),
    );
  }

  // Иконка и подпись для пункта «что включено» по ключевым словам.
  (IconData, String?) _benefitMeta(String text) {
    final t = text.toLowerCase();
    bool has(List<String> kws) => kws.any((k) => t.contains(k));
    if (has(['перел', 'авиа', 'flight', 'ұша', 'ұшу'])) {
      return (Icons.flight_takeoff_rounded, LocaleService.tr('benefit_flight_sub'));
    }
    if (has(['трансфер', 'transfer', 'трансфері'])) {
      return (Icons.airport_shuttle_rounded, LocaleService.tr('benefit_transfer_sub'));
    }
    if (has(['страхов', 'insurance', 'сақтандыру'])) {
      return (Icons.health_and_safety_rounded, LocaleService.tr('benefit_insurance_sub'));
    }
    if (has(['отел', 'прожив', 'hotel', 'accommod', 'қонақ', 'тұру', 'шале'])) {
      return (Icons.hotel_rounded, LocaleService.tr('benefit_hotel_sub'));
    }
    if (has(['питан', 'включ', 'meal', 'inclusive', 'завтрак', 'тамақ', 'breakfast'])) {
      return (Icons.restaurant_rounded, LocaleService.tr('benefit_meal_sub'));
    }
    if (has(['виза', 'visa', 'документ', 'ски-пасс', 'ски пасс'])) {
      return (Icons.confirmation_number_rounded, null);
    }
    return (Icons.check_circle_rounded, null);
  }

  // ========================= Блок «Об отеле» =========================

  Widget _buildHotelBlock(Tour tour) {
    if (!tour.hasHotelInfo) return const SizedBox.shrink();
    final d = tour.hotelDetails;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(LocaleService.tr('about_hotel'), style: AppText.h4),
        const SizedBox(height: 10),
        // Шапка отеля: название, звёзды, описание, фото, удобства категориями
        if (_hasHotelHeader(tour))
          Container(
            padding: const EdgeInsets.all(14),
            decoration: BoxDecoration(
              color: Colors.white,
              borderRadius: BorderRadius.circular(16),
              border: Border.all(color: AppColors.border),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                if (tour.hotelName != null && tour.hotelName!.isNotEmpty)
                  Row(
                    children: [
                      Expanded(child: Text(tour.hotelName!, style: AppText.h4)),
                      if (tour.hotelStars > 0)
                        Row(
                          mainAxisSize: MainAxisSize.min,
                          children: List.generate(
                            tour.hotelStars,
                            (_) => const Icon(Icons.star_rounded, size: 16, color: Color(0xFFF39C12)),
                          ),
                        ),
                    ],
                  ),
                if (tour.hotelDescription != null && tour.hotelDescription!.isNotEmpty) ...[
                  const SizedBox(height: 8),
                  Text(
                    tour.hotelDescription!,
                    style: AppText.work(size: 13.5, color: AppColors.inkSoft).copyWith(height: 1.5),
                  ),
                ],
                if (tour.hotelPhotos.isNotEmpty) ...[
                  const SizedBox(height: 12),
                  SizedBox(
                    height: 92,
                    child: ListView.separated(
                      scrollDirection: Axis.horizontal,
                      itemCount: tour.hotelPhotos.length,
                      separatorBuilder: (_, __) => const SizedBox(width: 8),
                      itemBuilder: (_, i) => GestureDetector(
                        onTap: () => PhotoGalleryViewer.show(
                          context,
                          photoUrls: tour.hotelPhotos,
                          initialIndex: i,
                          title: tour.hotelName ?? tour.title,
                          fallbackColor: tour.photoColor,
                        ),
                        child: ClipRRect(
                          borderRadius: BorderRadius.circular(10),
                          child: SizedBox(
                            width: 132,
                            height: 92,
                            child: TourPhoto(photoUrl: tour.hotelPhotos[i], fallbackColor: tour.photoColor),
                          ),
                        ),
                      ),
                    ),
                  ),
                ],
                if (tour.hotelAmenities.isNotEmpty) ...[
                  const SizedBox(height: 14),
                  for (final entry in tour.hotelAmenities.entries) ...[
                    Text(entry.key, style: AppText.work(size: 13, weight: FontWeight.w700, color: AppColors.teal)),
                    const SizedBox(height: 8),
                    Wrap(
                      spacing: 8,
                      runSpacing: 8,
                      children: [for (final a in entry.value) _amenityPill(a)],
                    ),
                    const SizedBox(height: 14),
                  ],
                ],
              ],
            ),
          ),

        // Структурированные секции (пляж, бассейны, рестораны, дети...)
        if (d.hasOpening)
          _hotelCard(
            icon: Icons.event_available_rounded,
            title: _openingTitle(d),
            description: d.locationNote,
            onTap: () => _showOpeningSheet(d),
          ),
        if (d.hasBeach)
          _hotelCard(
            icon: Icons.beach_access_rounded,
            title: _beachTitle(d),
            description: d.beachDescription,
            photos: d.beachPhotos,
            fallbackColor: tour.photoColor,
            onTap: () => _showBeachSheet(d, tour.photoColor),
          ),
        if (d.hasPools)
          _hotelCard(
            icon: Icons.pool_rounded,
            title: _poolsTitle(d),
            description: d.poolsDescription,
            photos: d.poolsPhotos,
            fallbackColor: tour.photoColor,
            onTap: () => _showPoolsSheet(d, tour.photoColor),
          ),
        if (d.hasEntertainment)
          _hotelCard(
            icon: Icons.celebration_rounded,
            title: LocaleService.tr('hotel_entertainment'),
            chips: [...d.entertainment, ...d.sport],
            photos: d.entertainmentPhotos,
            fallbackColor: tour.photoColor,
            onTap: () => _showEntertainmentSheet(d, tour.photoColor),
          ),
        if (d.hasDining)
          _hotelCard(
            icon: Icons.restaurant_menu_rounded,
            title: _diningTitle(d),
            description: d.diningDescription,
            onTap: () => _showDiningSheet(d, tour.photoColor),
          ),
        // «Для детей» — всегда последним
        if (d.hasKids)
          _hotelCard(
            icon: Icons.child_friendly_rounded,
            title: LocaleService.tr('hotel_kids'),
            chips: d.kids,
            photos: d.kidsPhotos,
            fallbackColor: tour.photoColor,
            onTap: () => _showKidsSheet(d, tour.photoColor),
          ),
        const SizedBox(height: 24),
      ],
    );
  }

  bool _hasHotelHeader(Tour tour) =>
      (tour.hotelName != null && tour.hotelName!.isNotEmpty) ||
      (tour.hotelDescription != null && tour.hotelDescription!.isNotEmpty) ||
      tour.hotelPhotos.isNotEmpty ||
      tour.hotelAmenities.isNotEmpty;

  // --- Карточка секции отеля (стиль Kaspi: факт-заголовок, описание, превью) ---
  Widget _hotelCard({
    required IconData icon,
    required String title,
    required VoidCallback onTap,
    String? description,
    List<String> chips = const [],
    List<String> photos = const [],
    Color fallbackColor = AppColors.teal,
  }) {
    return Padding(
      padding: const EdgeInsets.only(top: 10),
      child: Material(
        color: Colors.white,
        borderRadius: BorderRadius.circular(16),
        child: InkWell(
          onTap: onTap,
          borderRadius: BorderRadius.circular(16),
          child: Container(
            padding: const EdgeInsets.all(14),
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(16),
              border: Border.all(color: AppColors.border),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Container(
                      width: 38,
                      height: 38,
                      decoration: BoxDecoration(
                        color: AppColors.teal.withValues(alpha: 0.09),
                        borderRadius: BorderRadius.circular(10),
                      ),
                      child: Icon(icon, size: 20, color: AppColors.teal),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(title, style: AppText.work(size: 14.5, weight: FontWeight.w700)),
                          if (description != null && description.isNotEmpty) ...[
                            const SizedBox(height: 3),
                            Text(description,
                                style: AppText.work(size: 12.5, color: AppColors.muted).copyWith(height: 1.4),
                                maxLines: 2,
                                overflow: TextOverflow.ellipsis),
                          ],
                        ],
                      ),
                    ),
                    if (photos.isNotEmpty) ...[
                      const SizedBox(width: 10),
                      _cardThumb(photos, fallbackColor),
                    ],
                  ],
                ),
                if (chips.isNotEmpty) ...[
                  const SizedBox(height: 10),
                  Wrap(
                    spacing: 6,
                    runSpacing: 6,
                    children: [for (final c in chips.take(6)) _miniChip(c)],
                  ),
                ],
                const SizedBox(height: 10),
                Row(
                  children: [
                    Text(LocaleService.tr('details_more'),
                        style: AppText.work(size: 12.5, weight: FontWeight.w700, color: AppColors.teal)),
                    const Icon(Icons.chevron_right_rounded, size: 18, color: AppColors.teal),
                  ],
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  // Превью справа на карточке: первое фото + бейдж «+N», если фото больше.
  Widget _cardThumb(List<String> photos, Color fallbackColor) {
    return ClipRRect(
      borderRadius: BorderRadius.circular(12),
      child: SizedBox(
        width: 64,
        height: 64,
        child: Stack(
          fit: StackFit.expand,
          children: [
            TourPhoto(photoUrl: photos.first, fallbackColor: fallbackColor),
            if (photos.length > 1)
              Positioned(
                right: 0,
                bottom: 0,
                child: Container(
                  padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                  decoration: BoxDecoration(
                    color: Colors.black.withValues(alpha: 0.55),
                    borderRadius: const BorderRadius.only(topLeft: Radius.circular(8)),
                  ),
                  child: Text('+${photos.length - 1}',
                      style: AppText.work(size: 11, weight: FontWeight.w700, color: Colors.white)),
                ),
              ),
          ],
        ),
      ),
    );
  }

  Widget _miniChip(String text) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
      decoration: BoxDecoration(
        color: AppColors.teal.withValues(alpha: 0.07),
        borderRadius: BorderRadius.circular(999),
      ),
      child: Text(text, style: AppText.work(size: 12, color: AppColors.ink)),
    );
  }

  // --- Заголовки-факты для карточек (стиль Kaspi) ---
  String _openingTitle(HotelDetails d) {
    if (d.openedYear != null) {
      final r = d.renovatedYear != null ? ', ${LocaleService.tr('renovated_label').toLowerCase()} ${d.renovatedYear}' : '';
      return '${LocaleService.tr('hotel_opened_in')} ${d.openedYear}$r';
    }
    return LocaleService.tr('about_hotel');
  }

  String _beachTitle(HotelDetails d) {
    final type = (d.beachType != null && d.beachType!.isNotEmpty) ? d.beachType! : LocaleService.tr('hotel_beach');
    if (d.beachLine != null) {
      return '$type, ${d.beachLine} ${LocaleService.tr('beach_line_word')}';
    }
    return type;
  }

  String _poolsTitle(HotelDetails d) {
    final parts = <String>[];
    if (d.poolsCount != null) parts.add('${d.poolsCount} ${LocaleService.tr('pools_word')}');
    if (d.aquaparksCount != null && d.aquaparksCount! > 0) {
      parts.add('${d.aquaparksCount} ${LocaleService.tr('aquaparks_word')}');
    }
    return parts.isEmpty ? LocaleService.tr('hotel_pools') : parts.join(' · ');
  }

  String _diningTitle(HotelDetails d) {
    final parts = <String>[];
    if (d.restaurants.isNotEmpty) parts.add('${d.restaurants.length} ${LocaleService.tr('restaurants_word')}');
    if (d.bars.isNotEmpty) parts.add('${d.bars.length} ${LocaleService.tr('bars_word')}');
    return parts.isEmpty ? LocaleService.tr('hotel_dining') : parts.join(' · ');
  }

  // --- Всплывающие окна секций ---
  void _showOpeningSheet(HotelDetails d) {
    DetailSheet.show(
      context,
      title: LocaleService.tr('hotel_description_title'),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (d.openedYear != null)
            DetailSheet.factRow(Icons.event_available_rounded, LocaleService.tr('opened_label'), '${d.openedYear}'),
          if (d.renovatedYear != null)
            DetailSheet.factRow(Icons.handyman_rounded, LocaleService.tr('renovated_label'), '${d.renovatedYear}'),
          if (d.locationNote != null && d.locationNote!.isNotEmpty)
            DetailSheet.factRow(Icons.place_rounded, LocaleService.tr('location_label'), d.locationNote!),
          if (d.airportDistanceKm != null)
            DetailSheet.factRow(Icons.flight_rounded, LocaleService.tr('airport_label'),
                '${d.airportDistanceKm} ${LocaleService.tr('km_short')}'),
          if (d.buildings != null)
            DetailSheet.factRow(Icons.apartment_rounded, LocaleService.tr('buildings_label'), '${d.buildings}'),
          if (d.floors != null)
            DetailSheet.factRow(Icons.stairs_rounded, LocaleService.tr('floors_label'), '${d.floors}'),
          if (d.rooms != null)
            DetailSheet.factRow(Icons.meeting_room_rounded, LocaleService.tr('rooms_label'), '${d.rooms}'),
        ],
      ),
    );
  }

  void _showBeachSheet(HotelDetails d, Color fallback) {
    DetailSheet.show(
      context,
      title: LocaleService.tr('hotel_beach'),
      photos: d.beachPhotos,
      fallbackColor: fallback,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (d.beachLine != null)
            DetailSheet.factRow(Icons.waves_rounded, LocaleService.tr('beach_line_label'),
                '${d.beachLine} ${LocaleService.tr('beach_line_word')}'),
          if (d.beachDistanceM != null)
            DetailSheet.factRow(Icons.straighten_rounded, LocaleService.tr('beach_distance_label'),
                '${d.beachDistanceM} ${LocaleService.tr('m_short')}'),
          if (d.beachType != null && d.beachType!.isNotEmpty)
            DetailSheet.factRow(Icons.beach_access_rounded, LocaleService.tr('beach_type_label'), d.beachType!),
          if (d.beachEntry != null && d.beachEntry!.isNotEmpty)
            DetailSheet.factRow(Icons.water_rounded, LocaleService.tr('beach_entry_label'), d.beachEntry!),
          if (d.beachDescription != null && d.beachDescription!.isNotEmpty) ...[
            const SizedBox(height: 8),
            DetailSheet.paragraph(d.beachDescription!),
          ],
          if (d.beachAmenities.isNotEmpty) ...[
            DetailSheet.sectionLabel(LocaleService.tr('amenities_word_cap')),
            DetailSheet.chips(d.beachAmenities),
          ],
        ],
      ),
    );
  }

  void _showPoolsSheet(HotelDetails d, Color fallback) {
    DetailSheet.show(
      context,
      title: LocaleService.tr('hotel_pools'),
      photos: d.poolsPhotos,
      fallbackColor: fallback,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (d.poolsCount != null)
            DetailSheet.factRow(Icons.pool_rounded, LocaleService.tr('pools_label'), '${d.poolsCount}'),
          if (d.aquaparksCount != null)
            DetailSheet.factRow(Icons.water_rounded, LocaleService.tr('aquaparks_label'), '${d.aquaparksCount}'),
          if (d.poolsDescription != null && d.poolsDescription!.isNotEmpty) ...[
            const SizedBox(height: 8),
            DetailSheet.paragraph(d.poolsDescription!),
          ],
        ],
      ),
    );
  }

  void _showEntertainmentSheet(HotelDetails d, Color fallback) {
    DetailSheet.show(
      context,
      title: LocaleService.tr('hotel_entertainment'),
      photos: d.entertainmentPhotos,
      fallbackColor: fallback,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (d.entertainment.isNotEmpty) ...[
            DetailSheet.sectionLabel(LocaleService.tr('entertainment_label')),
            DetailSheet.chips(d.entertainment),
          ],
          if (d.sport.isNotEmpty) ...[
            DetailSheet.sectionLabel(LocaleService.tr('sport_label')),
            DetailSheet.chips(d.sport),
          ],
          if (d.entertainmentDescription != null && d.entertainmentDescription!.isNotEmpty) ...[
            const SizedBox(height: 8),
            DetailSheet.paragraph(d.entertainmentDescription!),
          ],
        ],
      ),
    );
  }

  void _showDiningSheet(HotelDetails d, Color fallback) {
    DetailSheet.show(
      context,
      title: LocaleService.tr('hotel_dining'),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (d.mealTypeFull != null && d.mealTypeFull!.isNotEmpty)
            DetailSheet.factRow(Icons.restaurant_rounded, LocaleService.tr('info_meal'), d.mealTypeFull!),
          if (d.alcohol != null && d.alcohol!.isNotEmpty)
            DetailSheet.factRow(Icons.local_bar_rounded, LocaleService.tr('alcohol_label'), d.alcohol!),
          if (d.diningDescription != null && d.diningDescription!.isNotEmpty) ...[
            const SizedBox(height: 8),
            DetailSheet.paragraph(d.diningDescription!),
          ],
          if (d.restaurants.isNotEmpty) ...[
            DetailSheet.sectionLabel(LocaleService.tr('restaurants_label')),
            for (final v in d.restaurants) _venueTile(v, fallback),
          ],
          if (d.bars.isNotEmpty) ...[
            const SizedBox(height: 6),
            DetailSheet.sectionLabel(LocaleService.tr('bars_label')),
            for (final v in d.bars) _venueTile(v, fallback),
          ],
        ],
      ),
    );
  }

  void _showKidsSheet(HotelDetails d, Color fallback) {
    DetailSheet.show(
      context,
      title: LocaleService.tr('hotel_kids'),
      photos: d.kidsPhotos,
      fallbackColor: fallback,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          DetailSheet.chips(d.kids),
          if (d.kidsDescription != null && d.kidsDescription!.isNotEmpty) ...[
            const SizedBox(height: 8),
            DetailSheet.paragraph(d.kidsDescription!),
          ],
        ],
      ),
    );
  }

  Widget _venueTile(HotelVenue v, Color fallback) {
    return Container(
      margin: const EdgeInsets.only(bottom: 12),
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: AppColors.border),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(child: Text(v.name, style: AppText.work(size: 14, weight: FontWeight.w700))),
              if (v.type != null && v.type!.isNotEmpty)
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 4),
                  decoration: BoxDecoration(
                    color: AppColors.teal.withValues(alpha: 0.08),
                    borderRadius: BorderRadius.circular(999),
                  ),
                  child: Text(v.type!, style: AppText.work(size: 11.5, color: AppColors.teal, weight: FontWeight.w600)),
                ),
            ],
          ),
          if (v.photos.isNotEmpty) ...[
            const SizedBox(height: 10),
            DetailSheet.photoStrip(context, v.photos, fallback, v.name),
          ],
          if (v.description != null && v.description!.isNotEmpty) ...[
            const SizedBox(height: 8),
            Text(v.description!, style: AppText.work(size: 13, color: AppColors.inkSoft).copyWith(height: 1.5)),
          ],
        ],
      ),
    );
  }

  Widget _amenityPill(String text) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
      decoration: BoxDecoration(
        color: AppColors.teal.withValues(alpha: 0.07),
        borderRadius: BorderRadius.circular(999),
        border: Border.all(color: AppColors.teal.withValues(alpha: 0.18)),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          const Icon(Icons.check_rounded, size: 13, color: AppColors.teal),
          const SizedBox(width: 5),
          Text(text, style: AppText.work(size: 12, color: AppColors.ink)),
        ],
      ),
    );
  }

  // ========================= Отзывы =========================

  Widget _buildReviews() {
    if (_isLoadingReviews) {
      return const Center(child: CircularProgressIndicator(color: AppColors.teal));
    }
    if (_reviews.isEmpty) {
      return Text(LocaleService.tr('no_reviews_yet'), style: AppText.work(size: 13, color: AppColors.muted));
    }
    final visible = _showAllReviews ? _reviews : _reviews.take(_reviewsPreview).toList();
    final hidden = _reviews.length - _reviewsPreview;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _reviewsHeader(),
        for (final r in visible) _reviewCard(r),
        if (_reviews.length > _reviewsPreview) ...[
          const SizedBox(height: 4),
          GestureDetector(
            onTap: () => setState(() => _showAllReviews = !_showAllReviews),
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
              decoration: BoxDecoration(
                color: AppColors.teal.withValues(alpha: 0.08),
                borderRadius: BorderRadius.circular(10),
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(_showAllReviews ? Icons.expand_less_rounded : Icons.expand_more_rounded,
                      size: 18, color: AppColors.teal),
                  const SizedBox(width: 6),
                  Text(
                    _showAllReviews
                        ? LocaleService.tr('hide')
                        : '${LocaleService.tr('more_word')} $hidden ${LocaleService.tr('reviews_count_suffix')}',
                    style: AppText.work(size: 13, weight: FontWeight.w700, color: AppColors.teal),
                  ),
                ],
              ),
            ),
          ),
        ],
      ],
    );
  }

  // Шапка отзывов: средняя оценка + распределение по звёздам.
  Widget _reviewsHeader() {
    final n = _reviews.length;
    final avg = n == 0 ? 0.0 : _reviews.map((r) => r.rating).reduce((a, b) => a + b) / n;
    final counts = List<int>.filled(5, 0); // [0]=1★ ... [4]=5★
    for (final r in _reviews) {
      final b = r.rating.round().clamp(1, 5) - 1;
      counts[b]++;
    }
    return Container(
      margin: const EdgeInsets.only(bottom: 12),
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: AppColors.border),
      ),
      child: Row(
        children: [
          Column(
            children: [
              Text(avg.toStringAsFixed(1),
                  style: AppText.sora(size: 30, weight: FontWeight.w800, color: AppColors.ink)),
              Row(
                mainAxisSize: MainAxisSize.min,
                children: List.generate(
                  5,
                  (i) => Icon(i < avg.round() ? Icons.star_rounded : Icons.star_border_rounded,
                      size: 13, color: const Color(0xFFF39C12)),
                ),
              ),
              const SizedBox(height: 4),
              Text('$n ${LocaleService.tr('reviews_count_suffix')}',
                  style: AppText.work(size: 11.5, color: AppColors.muted)),
            ],
          ),
          const SizedBox(width: 18),
          Expanded(
            child: Column(
              children: [
                for (int star = 5; star >= 1; star--)
                  Padding(
                    padding: const EdgeInsets.symmetric(vertical: 2),
                    child: Row(
                      children: [
                        SizedBox(
                          width: 10,
                          child: Text('$star', style: AppText.work(size: 11.5, color: AppColors.muted)),
                        ),
                        const SizedBox(width: 6),
                        Expanded(
                          child: ClipRRect(
                            borderRadius: BorderRadius.circular(999),
                            child: LinearProgressIndicator(
                              value: n == 0 ? 0 : counts[star - 1] / n,
                              minHeight: 7,
                              backgroundColor: AppColors.border,
                              valueColor: const AlwaysStoppedAnimation(Color(0xFFF39C12)),
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _reviewCard(TourReview r) {
    return Container(
      margin: const EdgeInsets.only(bottom: 10),
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: AppColors.border),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Text(r.authorName,
                  style: AppText.work(size: 13.5, weight: FontWeight.w600, color: AppColors.ink)),
              Row(
                children: [
                  const Icon(Icons.star_rounded, size: 16, color: Color(0xFFF39C12)),
                  const SizedBox(width: 3),
                  Text(r.rating.toStringAsFixed(1), style: AppText.work(size: 13, weight: FontWeight.w600)),
                ],
              ),
            ],
          ),
          const SizedBox(height: 6),
          Text(r.comment, style: AppText.work(size: 13, color: AppColors.inkSoft)),
          if (r.photos.isNotEmpty) ...[
            const SizedBox(height: 10),
            SizedBox(
              height: 72,
              child: ListView.separated(
                scrollDirection: Axis.horizontal,
                itemCount: r.photos.length,
                separatorBuilder: (_, __) => const SizedBox(width: 8),
                itemBuilder: (_, i) => GestureDetector(
                  onTap: () => _openReviewPhoto(r, i),
                  child: ClipRRect(
                    borderRadius: BorderRadius.circular(10),
                    child: SizedBox(
                      width: 72,
                      height: 72,
                      child: _ReviewPhoto(ref: r.photos[i]),
                    ),
                  ),
                ),
              ),
            ),
          ],
        ],
      ),
    );
  }

  void _openReviewPhoto(TourReview r, int index) {
    // Полноэкранно показываем только сетевые фото; локальные (из памяти) — не зумим.
    final networkPhotos = r.photos.where((p) => !p.startsWith('local://')).toList();
    if (networkPhotos.isEmpty) return;
    final initial = networkPhotos.indexOf(r.photos[index]);
    PhotoGalleryViewer.show(
      context,
      photoUrls: networkPhotos,
      initialIndex: initial < 0 ? 0 : initial,
      title: r.authorName,
    );
  }

  // ========================= Build =========================

  @override
  Widget build(BuildContext context) {
    final tour = widget.tour;
    return Scaffold(
      backgroundColor: AppColors.bg,
      body: Column(
        children: [
          Expanded(
            child: ListView(
              padding: EdgeInsets.zero,
              children: [
                _Hero(tour: tour),
                Padding(
                  padding: const EdgeInsets.fromLTRB(20, 18, 20, 100),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text('${tour.title}, ${tour.nights}', style: AppText.h2.copyWith(fontSize: 20)),
                      const SizedBox(height: 6),
                      Row(
                        children: [
                          const AppIcon(AppIcons.star, size: 14, color: AppColors.coral),
                          const SizedBox(width: 6),
                          Text(tour.rating.toStringAsFixed(1),
                              style: AppText.work(size: 13.5, weight: FontWeight.w600)),
                          Text(' · ${_reviews.length} ${LocaleService.tr('reviews_count_suffix')}',
                              style: AppText.work(size: 13.5, color: AppColors.muted)),
                        ],
                      ),
                      const SizedBox(height: 14),
                      Row(
                        children: [
                          Container(
                            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
                            decoration: BoxDecoration(
                              color: AppColors.sand,
                              borderRadius: BorderRadius.circular(999),
                            ),
                            child: Row(
                              children: [
                                Text(tour.agency,
                                    style: AppText.work(size: 13, weight: FontWeight.w600, color: AppColors.ink)),
                                if (tour.agencyVerified) ...[
                                  const SizedBox(width: 6),
                                  const AppIcon(AppIcons.shieldCheck, size: 15, color: AppColors.teal),
                                ],
                              ],
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 14),
                      _buildInfoChips(tour),
                      const SizedBox(height: 18),
                      // 4 кликабельных квадратика
                      Row(
                        children: [
                          _InfoBox(
                            icon: AppIcons.calendar,
                            value: tour.dates,
                            label: LocaleService.tr('info_dates'),
                            onTap: () => _showInfoSheet(_InfoKind.dates),
                          ),
                          const SizedBox(width: 8),
                          _InfoBox(
                            icon: AppIcons.moon,
                            value: tour.nights,
                            label: LocaleService.tr('info_duration'),
                            onTap: () => _showInfoSheet(_InfoKind.duration),
                          ),
                          const SizedBox(width: 8),
                          _InfoBox(
                            icon: AppIcons.food,
                            value: tour.meal,
                            label: LocaleService.tr('info_meal'),
                            onTap: () => _showInfoSheet(_InfoKind.meal),
                          ),
                          const SizedBox(width: 8),
                          _InfoBox(
                            icon: AppIcons.plane,
                            value: tour.departureCity,
                            label: LocaleService.tr('info_departure'),
                            onTap: () => _showInfoSheet(_InfoKind.departure),
                          ),
                        ],
                      ),
                      const SizedBox(height: 20),
                      Text(LocaleService.tr('tour_about'), style: AppText.h4),
                      const SizedBox(height: 8),
                      _buildDescription(tour),
                      const SizedBox(height: 18),
                      _buildBenefitsSection(tour),
                      const SizedBox(height: 24),

                      // Об отеле
                      _buildHotelBlock(tour),

                      // Отзывы
                      Row(
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: [
                          Text(LocaleService.tr('reviews_title'), style: AppText.h4),
                          TextButton.icon(
                            onPressed: _showAddReviewDialog,
                            icon: const Icon(Icons.rate_review_outlined, size: 16, color: AppColors.teal),
                            label: Text(LocaleService.tr('write_short'),
                                style: const TextStyle(color: AppColors.teal, fontSize: 13)),
                          ),
                        ],
                      ),
                      const SizedBox(height: 8),
                      _buildReviews(),

                      // Вас могут заинтересовать
                      _buildRecommended(),
                    ],
                  ),
                ),
              ],
            ),
          ),
          _PriceBar(
            tour: tour,
            onBook: () async {
              if (!await ensureLoggedInForPurchase(context)) return;
              if (!context.mounted) return;
              Navigator.of(context).push(
                MaterialPageRoute(builder: (_) => BookingScreen(tour: tour)),
              );
            },
          ),
        ],
      ),
    );
  }

  // Описание тура с «Подробнее», если текст длинный.
  Widget _buildDescription(Tour tour) {
    const limit = 180;
    final text = tour.description;
    final isLong = text.length > limit;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          isLong ? '${text.substring(0, limit).trimRight()}…' : text,
          style: AppText.work(size: 13.5, color: AppColors.inkSoft, weight: FontWeight.w400).copyWith(height: 1.6),
        ),
        if (isLong)
          GestureDetector(
            onTap: () => DetailSheet.show(
              context,
              title: LocaleService.tr('tour_about'),
              child: DetailSheet.paragraph(text),
            ),
            child: Padding(
              padding: const EdgeInsets.only(top: 6),
              child: Text(LocaleService.tr('details_more'),
                  style: AppText.work(size: 13, weight: FontWeight.w700, color: AppColors.teal)),
            ),
          ),
      ],
    );
  }

  // Блок рекомендаций «Вас могут заинтересовать».
  Widget _buildRecommended() {
    if (_loadingRecommended || _recommended.isEmpty) return const SizedBox.shrink();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const SizedBox(height: 24),
        Text(LocaleService.tr('you_may_like'), style: AppText.h4),
        const SizedBox(height: 12),
        SizedBox(
          height: 340,
          child: ListView.separated(
            scrollDirection: Axis.horizontal,
            itemCount: _recommended.length,
            separatorBuilder: (_, __) => const SizedBox(width: 12),
            itemBuilder: (_, i) {
              final t = _recommended[i];
              return SizedBox(
                width: 250,
                child: TourCard(
                  tour: t,
                  onTap: () => Navigator.of(context).push(
                    AppRoutes.tourRoute(t),
                  ),
                ),
              );
            },
          ),
        ),
      ],
    );
  }
}

enum _InfoKind { dates, duration, meal, departure }

/// Фото отзыва: сетевое (URL) или локальное (`local://...`, из памяти сессии).
class _ReviewPhoto extends StatelessWidget {
  const _ReviewPhoto({required this.ref});

  final String ref;

  @override
  Widget build(BuildContext context) {
    if (ref.startsWith('local://')) {
      final Uint8List? bytes = ApiService.localReviewPhoto(ref);
      if (bytes != null) {
        return Image.memory(bytes, fit: BoxFit.cover);
      }
      return Container(color: AppColors.border);
    }
    return TourPhoto(photoUrl: ref, fallbackColor: AppColors.border);
  }
}

class _Hero extends StatefulWidget {
  const _Hero({required this.tour});

  final Tour tour;

  @override
  State<_Hero> createState() => _HeroState();
}

class _HeroState extends State<_Hero> {
  int _currentIndex = 0;
  late final PageController _pageController;

  @override
  void initState() {
    super.initState();
    _pageController = PageController();
  }

  @override
  void dispose() {
    _pageController.dispose();
    super.dispose();
  }

  /// «Поделиться туром»: открываем системную шторку (WhatsApp, Telegram,
  /// почта и т.д.). Где системного шаринга нет (десктоп-браузер без
  /// Web Share API) — копируем ссылку в буфер и показываем подсказку.
  Future<void> _share() async {
    final tour = widget.tour;
    final url = AppRoutes.tourShareUrl(tour.id);
    final messenger = ScaffoldMessenger.of(context);
    final box = context.findRenderObject() as RenderBox?;
    try {
      await SharePlus.instance.share(
        ShareParams(
          text: '${tour.title}\n$url',
          subject: tour.title,
          // iPad: точка привязки всплывающей шторки.
          sharePositionOrigin:
              box == null ? null : box.localToGlobal(Offset.zero) & box.size,
        ),
      );
    } catch (_) {
      await Clipboard.setData(ClipboardData(text: url));
      if (!mounted) return;
      messenger.showSnackBar(
        SnackBar(
          content: Row(
            children: [
              const Icon(Icons.share_rounded, color: Colors.white, size: 20),
              const SizedBox(width: 8),
              Expanded(child: Text('${LocaleService.tr('link_copied')} $url')),
            ],
          ),
          backgroundColor: AppColors.teal,
          behavior: SnackBarBehavior.floating,
        ),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final tour = widget.tour;
    final photos = tour.photoUrls;

    return SizedBox(
      height: 260,
      child: Stack(
        children: [
          // Слайдер фотографий
          Positioned.fill(
            child: photos.isNotEmpty
                ? PageView.builder(
                    controller: _pageController,
                    itemCount: photos.length,
                    onPageChanged: (i) => setState(() => _currentIndex = i),
                    itemBuilder: (context, i) {
                      return GestureDetector(
                        onTap: () {
                          PhotoGalleryViewer.show(
                            context,
                            photoUrls: photos,
                            initialIndex: _currentIndex,
                            title: tour.title,
                            fallbackColor: tour.photoColor,
                          );
                        },
                        child: TourPhoto(
                          photoUrl: photos[i],
                          fallbackColor: tour.photoColor,
                        ),
                      );
                    },
                  )
                : TourPhoto(
                    photoUrl: tour.photoUrl,
                    fallbackColor: tour.photoColor,
                  ),
          ),

          // Затемнение сверху для читаемости кнопок
          Positioned(
            top: 0,
            left: 0,
            right: 0,
            height: 70,
            child: Container(
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  begin: Alignment.topCenter,
                  end: Alignment.bottomCenter,
                  colors: [
                    Colors.black.withValues(alpha: 0.4),
                    Colors.transparent,
                  ],
                ),
              ),
            ),
          ),

          // Кнопка назад
          Positioned(
            top: 18,
            left: 18,
            child: IconCircleButton(
              svg: AppIcons.back,
              size: 34,
              background: AppColors.ink.withValues(alpha: 0.42),
              iconColor: Colors.white,
              onTap: () => Navigator.of(context).pop(),
            ),
          ),

          // Кнопка «Поделиться туром / Реферальная ссылка»
          Positioned(
            top: 18,
            right: 62,
            child: GestureDetector(
              onTap: _share,
              child: Container(
                width: 36,
                height: 36,
                decoration: BoxDecoration(
                  color: AppColors.ink.withValues(alpha: 0.42),
                  shape: BoxShape.circle,
                ),
                child: const Center(
                  child: Icon(
                    Icons.share_rounded,
                    size: 18,
                    color: Colors.white,
                  ),
                ),
              ),
            ),
          ),

          // Кнопка избранного
          Positioned(
            top: 18,
            right: 18,
            child: ValueListenableBuilder<Set<String>>(
              valueListenable: ApiService.favoritesNotifier,
              builder: (context, favs, _) {
                final isFav = favs.contains(tour.id);
                return GestureDetector(
                  onTap: () {
                    ApiService.toggleFavorite(tour.id);
                  },
                  child: Container(
                    width: 36,
                    height: 36,
                    decoration: BoxDecoration(
                      color: isFav ? Colors.white : AppColors.ink.withValues(alpha: 0.42),
                      shape: BoxShape.circle,
                    ),
                    child: Center(
                      child: Icon(
                        isFav ? Icons.favorite_rounded : Icons.favorite_border_rounded,
                        size: 20,
                        color: isFav ? const Color(0xFFE53935) : Colors.white,
                      ),
                    ),
                  ),
                );
              },
            ),
          ),

          // Локация тура (снизу слева)
          Positioned(
            left: 20,
            bottom: 16,
            child: Row(
              children: [
                if (tour.isPromoted) ...[
                  Container(
                    margin: const EdgeInsets.only(right: 8),
                    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                    decoration: BoxDecoration(
                      gradient: const LinearGradient(
                        colors: [Color(0xFFF59E0B), Color(0xFFD97706)],
                      ),
                      borderRadius: BorderRadius.circular(999),
                      boxShadow: [
                        BoxShadow(
                          color: Colors.black.withValues(alpha: 0.25),
                          blurRadius: 4,
                          offset: const Offset(0, 2),
                        ),
                      ],
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        const Icon(Icons.bolt_rounded, size: 14, color: Colors.white),
                        const SizedBox(width: 4),
                        Text(
                          LocaleService.tr('ad_top'),
                          style: const TextStyle(
                            color: Colors.white,
                            fontSize: 11,
                            fontWeight: FontWeight.bold,
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
                  decoration: BoxDecoration(
                    color: AppColors.ink.withValues(alpha: 0.55),
                    borderRadius: BorderRadius.circular(999),
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      const AppIcon(AppIcons.pin, size: 13, color: Colors.white),
                      const SizedBox(width: 6),
                      Text(
                        tour.destination,
                        style: AppText.work(size: 12.5, weight: FontWeight.w600, color: Colors.white),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),

          // Счетчик фото и кнопка полноэкранного зума (снизу справа)
          if (photos.isNotEmpty)
            Positioned(
              right: 20,
              bottom: 16,
              child: GestureDetector(
                onTap: () {
                  PhotoGalleryViewer.show(
                    context,
                    photoUrls: photos,
                    initialIndex: _currentIndex,
                    title: tour.title,
                    fallbackColor: tour.photoColor,
                  );
                },
                child: Container(
                  padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                  decoration: BoxDecoration(
                    color: AppColors.ink.withValues(alpha: 0.6),
                    borderRadius: BorderRadius.circular(999),
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      const Icon(Icons.fullscreen_rounded, color: Colors.white, size: 16),
                      const SizedBox(width: 4),
                      Text(
                        '${_currentIndex + 1}/${photos.length}',
                        style: AppText.work(size: 12, weight: FontWeight.w600, color: Colors.white),
                      ),
                    ],
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }
}

class _InfoBox extends StatelessWidget {
  const _InfoBox({required this.icon, required this.value, required this.label, this.onTap});

  final String icon;
  final String value;
  final String label;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    return Expanded(
      child: Material(
        color: Colors.white,
        borderRadius: BorderRadius.circular(14),
        child: InkWell(
          onTap: onTap,
          borderRadius: BorderRadius.circular(14),
          child: Container(
            padding: const EdgeInsets.symmetric(vertical: 12, horizontal: 4),
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(14),
              border: Border.all(color: AppColors.border),
            ),
            child: Column(
              children: [
                AppIcon(icon, size: 17, color: AppColors.teal),
                const SizedBox(height: 6),
                Text(value, style: AppText.work(size: 13, weight: FontWeight.w700), textAlign: TextAlign.center),
                const SizedBox(height: 2),
                Text(label, style: AppText.work(size: 11, color: AppColors.muted), textAlign: TextAlign.center),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _PriceBar extends StatelessWidget {
  const _PriceBar({required this.tour, required this.onBook});

  final Tour tour;
  final VoidCallback onBook;

  @override
  Widget build(BuildContext context) {
    return SafeArea(
      top: false,
      child: Container(
        padding: const EdgeInsets.fromLTRB(20, 14, 20, 14),
        decoration: const BoxDecoration(
          color: Colors.white,
          border: Border(top: BorderSide(color: AppColors.border)),
        ),
        child: Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                if (tour.hasDiscount)
                  Text(
                    tour.oldPriceFormatted!,
                    style: AppText.work(size: 12, color: AppColors.mutedLight)
                        .copyWith(decoration: TextDecoration.lineThrough),
                  )
                else
                  Text(LocaleService.tr('per_person'), style: AppText.work(size: 11.5, color: AppColors.muted)),
                Text('${LocaleService.tr('price_from')} ${tour.priceFormatted}',
                    style: AppText.sora(size: 20, weight: FontWeight.w800, color: AppColors.teal)),
                if (tour.installmentMonths > 0 && tour.monthlyFormatted != null) ...[
                  const SizedBox(height: 4),
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                    decoration: BoxDecoration(
                      color: const Color(0xFFFFC107),
                      borderRadius: BorderRadius.circular(6),
                    ),
                    child: Text(
                      '${tour.monthlyFormatted} × ${tour.installmentMonths} ${LocaleService.tr('months_short')}',
                      style: AppText.work(size: 11, weight: FontWeight.w700, color: const Color(0xFF5A4300)),
                    ),
                  ),
                ],
              ],
            ),
            SizedBox(
              width: 170,
              child: PrimaryButton(
                // Мест не осталось — бронировать нечего, сервер всё равно откажет
                title: tour.seatsLeft == 0 ? LocaleService.tr('sold_out') : LocaleService.tr('book_short'),
                onTap: tour.seatsLeft == 0 ? null : onBook,
              ),
            ),
          ],
        ),
      ),
    );
  }
}
