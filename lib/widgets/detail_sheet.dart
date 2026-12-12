import 'package:flutter/material.dart';

import '../theme/app_colors.dart';
import '../theme/app_text_styles.dart';
import 'photo_gallery_viewer.dart';
import 'tour_photo.dart';

/// Универсальное всплывающее окно «Подробнее».
///
/// Показывает заголовок, (опционально) карусель фото и произвольное
/// содержимое. Используется для деталей квадратиков-инфо и секций отеля.
class DetailSheet {
  static Future<void> show(
    BuildContext context, {
    required String title,
    String? subtitle,
    List<String> photos = const [],
    Color fallbackColor = AppColors.teal,
    Widget? child,
  }) {
    return showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (ctx) {
        return DraggableScrollableSheet(
          initialChildSize: 0.6,
          minChildSize: 0.35,
          maxChildSize: 0.92,
          expand: false,
          builder: (ctx, scrollController) {
            return Container(
              decoration: const BoxDecoration(
                color: AppColors.bg,
                borderRadius: BorderRadius.vertical(top: Radius.circular(22)),
              ),
              child: Column(
                children: [
                  const SizedBox(height: 10),
                  Container(
                    width: 42,
                    height: 4,
                    decoration: BoxDecoration(
                      color: AppColors.border,
                      borderRadius: BorderRadius.circular(999),
                    ),
                  ),
                  Padding(
                    padding: const EdgeInsets.fromLTRB(20, 14, 12, 6),
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(title, style: AppText.h3.copyWith(fontSize: 18)),
                              if (subtitle != null && subtitle.isNotEmpty) ...[
                                const SizedBox(height: 4),
                                Text(subtitle,
                                    style: AppText.work(size: 13, color: AppColors.muted)),
                              ],
                            ],
                          ),
                        ),
                        IconButton(
                          onPressed: () => Navigator.of(ctx).pop(),
                          icon: const Icon(Icons.close_rounded, color: AppColors.muted),
                        ),
                      ],
                    ),
                  ),
                  Expanded(
                    child: ListView(
                      controller: scrollController,
                      padding: const EdgeInsets.fromLTRB(20, 4, 20, 28),
                      children: [
                        if (photos.isNotEmpty) ...[
                          photoStrip(ctx, photos, fallbackColor, title),
                          const SizedBox(height: 16),
                        ],
                        if (child != null) child,
                      ],
                    ),
                  ),
                ],
              ),
            );
          },
        );
      },
    );
  }

  /// Горизонтальная лента фото; тап открывает полноэкранный просмотр.
  static Widget photoStrip(
    BuildContext context,
    List<String> photos,
    Color fallbackColor,
    String title,
  ) {
    return SizedBox(
      height: 150,
      child: ListView.separated(
        scrollDirection: Axis.horizontal,
        itemCount: photos.length,
        separatorBuilder: (_, __) => const SizedBox(width: 10),
        itemBuilder: (_, i) => GestureDetector(
          onTap: () => PhotoGalleryViewer.show(
            context,
            photoUrls: photos,
            initialIndex: i,
            title: title,
            fallbackColor: fallbackColor,
          ),
          child: ClipRRect(
            borderRadius: BorderRadius.circular(14),
            child: SizedBox(
              width: 220,
              height: 150,
              child: TourPhoto(photoUrl: photos[i], fallbackColor: fallbackColor),
            ),
          ),
        ),
      ),
    );
  }

  /// Абзац описания.
  static Widget paragraph(String text) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: Text(
        text,
        style: AppText.work(size: 14, color: AppColors.inkSoft).copyWith(height: 1.55),
      ),
    );
  }

  /// Строка «ключ — значение».
  static Widget factRow(IconData icon, String label, String value) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 7),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(icon, size: 18, color: AppColors.teal),
          const SizedBox(width: 10),
          Text('$label: ', style: AppText.work(size: 14, weight: FontWeight.w700)),
          Expanded(child: Text(value, style: AppText.work(size: 14, color: AppColors.inkSoft))),
        ],
      ),
    );
  }

  /// Чипы (список особенностей).
  static Widget chips(List<String> items) {
    if (items.isEmpty) return const SizedBox.shrink();
    return Padding(
      padding: const EdgeInsets.only(top: 4, bottom: 8),
      child: Wrap(
        spacing: 8,
        runSpacing: 8,
        children: [
          for (final item in items)
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 7),
              decoration: BoxDecoration(
                color: AppColors.teal.withValues(alpha: 0.07),
                borderRadius: BorderRadius.circular(999),
                border: Border.all(color: AppColors.teal.withValues(alpha: 0.18)),
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  const Icon(Icons.check_rounded, size: 14, color: AppColors.teal),
                  const SizedBox(width: 6),
                  Text(item, style: AppText.work(size: 13, color: AppColors.ink)),
                ],
              ),
            ),
        ],
      ),
    );
  }

  /// Подзаголовок секции внутри окна.
  static Widget sectionLabel(String text) {
    return Padding(
      padding: const EdgeInsets.only(top: 8, bottom: 8),
      child: Text(text,
          style: AppText.work(size: 13, weight: FontWeight.w700, color: AppColors.teal)),
    );
  }
}
