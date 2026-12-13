import 'package:flutter/material.dart';
import '../config/legal_content.dart';
import '../services/locale_service.dart';
import '../theme/app_colors.dart';
import '../theme/app_text_styles.dart';

export '../config/legal_content.dart' show LegalDocType;

/// Экран юридических документов (оферта, возврат, ПДН, авиаправила).
/// Тексты и их переводы живут в [LegalContent]; здесь только отображение.
/// Официальная версия — русская; у KZ/EN сверху показывается оговорка.
class LegalDocsScreen extends StatefulWidget {
  final LegalDocType initialDoc;

  const LegalDocsScreen({
    super.key,
    this.initialDoc = LegalDocType.offer,
  });

  @override
  State<LegalDocsScreen> createState() => _LegalDocsScreenState();
}

const List<LegalDocType> _docOrder = [
  LegalDocType.offer,
  LegalDocType.refund,
  LegalDocType.privacy,
  LegalDocType.aviation,
];

/// Иконка и цвет «шапки» для каждого документа.
({IconData icon, Color color}) _docStyle(LegalDocType type) => switch (type) {
      LegalDocType.offer => (icon: Icons.gavel_rounded, color: AppColors.teal),
      LegalDocType.refund => (
          icon: Icons.currency_exchange_rounded,
          color: const Color(0xFF0284C7)
        ),
      LegalDocType.privacy => (
          icon: Icons.shield_rounded,
          color: const Color(0xFF10B981)
        ),
      LegalDocType.aviation => (
          icon: Icons.flight_takeoff_rounded,
          color: const Color(0xFF6366F1)
        ),
    };

String _tabLabel(LegalDocType type) => switch (type) {
      LegalDocType.offer => LocaleService.tr('legal_tab_offer'),
      LegalDocType.refund => LocaleService.tr('legal_tab_refund'),
      LegalDocType.privacy => LocaleService.tr('legal_tab_privacy'),
      LegalDocType.aviation => LocaleService.tr('legal_tab_aviation'),
    };

class _LegalDocsScreenState extends State<LegalDocsScreen>
    with SingleTickerProviderStateMixin {
  late TabController _tabController;

  @override
  void initState() {
    super.initState();
    _tabController = TabController(
      length: _docOrder.length,
      vsync: this,
      initialIndex: _docOrder.indexOf(widget.initialDoc),
    );
  }

  @override
  void dispose() {
    _tabController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    // Пересобираем при смене языка.
    return ValueListenableBuilder(
      valueListenable: LocaleService.localeNotifier,
      builder: (context, locale, _) {
        final docs = LegalContent.forLang(locale.languageCode);
        return Scaffold(
          backgroundColor: AppColors.bg,
          appBar: AppBar(
            backgroundColor: Colors.white,
            elevation: 0,
            surfaceTintColor: Colors.transparent,
            leading: IconButton(
              icon: const Icon(Icons.arrow_back_ios_new_rounded,
                  color: AppColors.ink, size: 20),
              onPressed: () => Navigator.of(context).pop(),
            ),
            title: Text(
              LocaleService.tr('legal_title'),
              style: AppText.sora(
                  size: 16, weight: FontWeight.w700, color: AppColors.ink),
            ),
            bottom: TabBar(
              controller: _tabController,
              isScrollable: true,
              tabAlignment: TabAlignment.start,
              labelColor: AppColors.teal,
              unselectedLabelColor: AppColors.muted,
              indicatorColor: AppColors.teal,
              indicatorWeight: 3,
              labelStyle: AppText.work(size: 12.5, weight: FontWeight.w700),
              unselectedLabelStyle:
                  AppText.work(size: 12.5, weight: FontWeight.w500),
              tabs: [
                for (final type in _docOrder) Tab(text: _tabLabel(type)),
              ],
            ),
          ),
          body: TabBarView(
            controller: _tabController,
            children: [
              for (final type in _docOrder)
                _LegalDocView(type: type, doc: docs[type]!),
            ],
          ),
        );
      },
    );
  }
}

/// Отрисовка одного документа: оговорка (если есть) + «шапка» + разделы.
class _LegalDocView extends StatelessWidget {
  const _LegalDocView({required this.type, required this.doc});

  final LegalDocType type;
  final LegalDoc doc;

  @override
  Widget build(BuildContext context) {
    final style = _docStyle(type);
    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        if (doc.disclaimer != null) ...[
          _buildDisclaimer(doc.disclaimer!),
          const SizedBox(height: 12),
        ],
        _buildComplianceBadge(
          title: doc.badgeTitle,
          subtitle: doc.badgeSubtitle,
          icon: style.icon,
          color: style.color,
        ),
        const SizedBox(height: 16),
        for (var i = 0; i < doc.sections.length; i++) ...[
          _buildSectionCard(
            title: doc.sections[i].title,
            paragraphs: doc.sections[i].paragraphs,
          ),
          SizedBox(height: i == doc.sections.length - 1 ? 24 : 14),
        ],
      ],
    );
  }
}

// Вспомогательные виджеты

/// Оговорка для переводов: юридическую силу имеет русская версия.
Widget _buildDisclaimer(String text) {
  return Container(
    padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
    decoration: BoxDecoration(
      color: const Color(0xFFFEF3C7),
      borderRadius: BorderRadius.circular(12),
      border: Border.all(color: const Color(0xFFFCD34D)),
    ),
    child: Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const Icon(Icons.info_outline_rounded,
            size: 18, color: Color(0xFF92400E)),
        const SizedBox(width: 8),
        Expanded(
          child: Text(
            text,
            style: const TextStyle(
                color: Color(0xFF92400E), fontSize: 11.5, height: 1.35),
          ),
        ),
      ],
    ),
  );
}

Widget _buildComplianceBadge({
  required String title,
  required String subtitle,
  required IconData icon,
  required Color color,
}) {
  return Container(
    padding: const EdgeInsets.all(16),
    decoration: BoxDecoration(
      color: color.withValues(alpha: 0.08),
      borderRadius: BorderRadius.circular(16),
      border: Border.all(color: color.withValues(alpha: 0.25)),
    ),
    child: Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Container(
          padding: const EdgeInsets.all(10),
          decoration:
              BoxDecoration(color: color, borderRadius: BorderRadius.circular(12)),
          child: Icon(icon, color: Colors.white, size: 22),
        ),
        const SizedBox(width: 14),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                title,
                style: TextStyle(
                    color: color,
                    fontWeight: FontWeight.bold,
                    fontSize: 14,
                    height: 1.25),
              ),
              const SizedBox(height: 5),
              Text(
                subtitle,
                style: const TextStyle(
                    color: AppColors.ink, fontSize: 11.5, height: 1.35),
              ),
            ],
          ),
        ),
      ],
    ),
  );
}

Widget _buildSectionCard({
  required String title,
  required List<String> paragraphs,
}) {
  return Container(
    padding: const EdgeInsets.all(16),
    decoration: BoxDecoration(
      color: Colors.white,
      borderRadius: BorderRadius.circular(16),
      border: Border.all(color: AppColors.border),
      boxShadow: [
        BoxShadow(
            color: Colors.black.withValues(alpha: 0.02),
            blurRadius: 8,
            offset: const Offset(0, 2)),
      ],
    ),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(title,
            style: AppText.sora(
                size: 14.5, weight: FontWeight.w700, color: AppColors.ink)),
        const SizedBox(height: 10),
        for (final p in paragraphs) ...[
          Text(p,
              style: AppText.work(size: 12.5, color: const Color(0xFF334155))
                  .copyWith(height: 1.55)),
          const SizedBox(height: 6),
        ],
      ],
    ),
  );
}
