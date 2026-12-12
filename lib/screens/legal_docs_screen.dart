import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';

import '../config/company_info.dart';
import '../navigation/app_routes.dart';
import '../services/locale_service.dart';
import '../theme/app_colors.dart';
import '../theme/app_text_styles.dart';

/// Правовые документы сервиса.
///
/// Тексты живут в одном месте — статичных страницах сайта
/// `sapargo.kz/legal/<документ>/`, которые собираются из `legal/templates`
/// скриптом `legal/build.py` (реквизиты — в `legal/company.json`).
/// Страницы открываются без входа и без загрузки приложения, их можно
/// давать банку, Kaspi и сторам. Приложение лишь открывает эти ссылки.
enum LegalDocType {
  offer,
  refund,
  privacy,
  company,
}

class LegalDocs {
  LegalDocs._();

  static String path(LegalDocType doc) => switch (doc) {
        LegalDocType.offer => '/legal/offer/',
        LegalDocType.refund => '/legal/refund/',
        LegalDocType.privacy => '/legal/privacy/',
        LegalDocType.company => '/legal/company/',
      };

  static Uri url(LegalDocType doc) => Uri.parse('${AppRoutes.siteUrl}${path(doc)}');

  static String title(LegalDocType doc) => LocaleService.tr(switch (doc) {
        LegalDocType.offer => 'legal_tab_offer',
        LegalDocType.refund => 'legal_tab_refund',
        LegalDocType.privacy => 'legal_tab_privacy',
        LegalDocType.company => 'legal_tab_company',
      });

  static String subtitle(LegalDocType doc) => LocaleService.tr(switch (doc) {
        LegalDocType.offer => 'pay_offer_sub',
        LegalDocType.refund => 'pay_refund_sub',
        LegalDocType.privacy => 'pay_privacy_sub',
        LegalDocType.company => 'legal_company_sub',
      });

  static IconData icon(LegalDocType doc) => switch (doc) {
        LegalDocType.offer => Icons.gavel_rounded,
        LegalDocType.refund => Icons.currency_exchange_rounded,
        LegalDocType.privacy => Icons.shield_rounded,
        LegalDocType.company => Icons.business_rounded,
      };

  /// Открывает документ: на сайте — в новой вкладке (чтобы не потерять
  /// заполненную бронь), в приложении — во встроенном браузере.
  static Future<void> open(BuildContext context, LegalDocType doc) async {
    final messenger = ScaffoldMessenger.maybeOf(context);
    var ok = false;
    try {
      ok = await launchUrl(
        url(doc),
        mode: LaunchMode.inAppBrowserView,
        webOnlyWindowName: '_blank',
      );
    } catch (_) {
      try {
        ok = await launchUrl(url(doc), mode: LaunchMode.externalApplication);
      } catch (_) {}
    }
    if (!ok) {
      messenger?.showSnackBar(SnackBar(content: Text(url(doc).toString())));
    }
  }
}

/// Список правовых документов (Профиль → «Правовая информация»).
class LegalDocsScreen extends StatelessWidget {
  const LegalDocsScreen({super.key});

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppColors.bg,
      appBar: AppBar(
        backgroundColor: Colors.white,
        elevation: 0,
        surfaceTintColor: Colors.transparent,
        leading: IconButton(
          icon: const Icon(Icons.arrow_back_ios_new_rounded, color: AppColors.ink, size: 20),
          onPressed: () => Navigator.of(context).pop(),
        ),
        title: Text(
          LocaleService.tr('legal_title'),
          style: AppText.sora(size: 16, weight: FontWeight.w700, color: AppColors.ink),
        ),
      ),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          for (final doc in LegalDocType.values) ...[
            _DocTile(doc: doc),
            const SizedBox(height: 10),
          ],
          const SizedBox(height: 8),
          Text(
            '${CompanyInfo.legalNameWithIin}\n${CompanyInfo.phoneDisplay} · sapargo.kz/legal',
            textAlign: TextAlign.center,
            style: AppText.work(size: 12, color: AppColors.muted).copyWith(height: 1.5),
          ),
        ],
      ),
    );
  }
}

class _DocTile extends StatelessWidget {
  const _DocTile({required this.doc});

  final LegalDocType doc;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: Colors.white,
      borderRadius: BorderRadius.circular(16),
      child: InkWell(
        borderRadius: BorderRadius.circular(16),
        onTap: () => LegalDocs.open(context, doc),
        child: Container(
          padding: const EdgeInsets.all(14),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(16),
            border: Border.all(color: AppColors.border),
          ),
          child: Row(
            children: [
              Container(
                padding: const EdgeInsets.all(10),
                decoration: BoxDecoration(
                  color: AppColors.teal.withValues(alpha: 0.1),
                  borderRadius: BorderRadius.circular(12),
                ),
                child: Icon(LegalDocs.icon(doc), color: AppColors.teal, size: 22),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(LegalDocs.title(doc),
                        style: AppText.sora(size: 14, weight: FontWeight.w700, color: AppColors.ink)),
                    const SizedBox(height: 3),
                    Text(LegalDocs.subtitle(doc), style: AppText.work(size: 12, color: AppColors.muted)),
                  ],
                ),
              ),
              const Icon(Icons.open_in_new_rounded, color: AppColors.muted, size: 18),
            ],
          ),
        ),
      ),
    );
  }
}

/// Подвал каталога: ссылки на оферту, возврат, конфиденциальность и реквизиты.
/// Банки и Kaspi проверяют, что эти документы видны на главной.
class LegalFooter extends StatelessWidget {
  const LegalFooter({super.key});

  @override
  Widget build(BuildContext context) {
    final linkStyle = AppText.work(size: 12, weight: FontWeight.w600, color: AppColors.teal);
    return Padding(
      padding: const EdgeInsets.only(top: 12, bottom: 24),
      child: Column(
        children: [
          const Divider(color: AppColors.border),
          const SizedBox(height: 8),
          Wrap(
            alignment: WrapAlignment.center,
            spacing: 14,
            runSpacing: 6,
            children: [
              for (final doc in LegalDocType.values)
                InkWell(
                  onTap: () => LegalDocs.open(context, doc),
                  child: Text(LegalDocs.title(doc), style: linkStyle),
                ),
            ],
          ),
          const SizedBox(height: 8),
          Text(
            '${CompanyInfo.legalNameWithIin} · ${CompanyInfo.phoneDisplay}',
            textAlign: TextAlign.center,
            style: AppText.work(size: 11.5, color: AppColors.muted),
          ),
        ],
      ),
    );
  }
}
