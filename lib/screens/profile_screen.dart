import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import '../services/api_service.dart';
import '../services/locale_service.dart';
import '../services/notification_service.dart';
import '../theme/app_colors.dart';
import '../theme/app_text_styles.dart';
import '../widgets/primary_button.dart';
import 'admin_finance_screen.dart';
import 'agency_dashboard_screen.dart';
import 'agency_desktop_portal_screen.dart';
import 'auth_screen.dart';
import 'bookings_list_screen.dart';
import 'create_tour_screen.dart';
import 'crm_calls_screen.dart';
import 'favorites_screen.dart';
import 'legal_docs_screen.dart';
import 'notification_settings_screen.dart';
import 'partner_dashboard_screen.dart';
import 'payment_methods_screen.dart';
import 'support_care_screen.dart';
import 'tickets_screen.dart';

class ProfileScreen extends StatelessWidget {
  const ProfileScreen({super.key});

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder(
      valueListenable: ApiService.userNotifier,
      builder: (context, user, _) {
        return Scaffold(
          backgroundColor: AppColors.bg,
          body: SafeArea(
            child: user == null ? const _UnauthenticatedView() : _AuthenticatedView(user: user),
          ),
        );
      },
    );
  }
}

void _showLanguageSelector(BuildContext context) {
  showModalBottomSheet(
    context: context,
    backgroundColor: Colors.transparent,
    builder: (context) {
      return Container(
        padding: const EdgeInsets.fromLTRB(24, 20, 24, 32),
        decoration: const BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Center(
              child: Container(
                width: 40,
                height: 4,
                decoration: BoxDecoration(
                  color: AppColors.border,
                  borderRadius: BorderRadius.circular(2),
                ),
              ),
            ),
            const SizedBox(height: 18),
            Text(
              LocaleService.tr('select_language'),
              style: AppText.sora(size: 17, weight: FontWeight.w700, color: AppColors.ink),
            ),
            const SizedBox(height: 16),
            for (final lang in AppLanguage.values)
              ListTile(
                contentPadding: EdgeInsets.zero,
                leading: Text(lang.flag, style: const TextStyle(fontSize: 26)),
                title: Text(lang.name, style: AppText.work(size: 15, weight: FontWeight.w600)),
                trailing: LocaleService.currentLanguage == lang
                    ? const Icon(Icons.check_circle_rounded, color: AppColors.teal, size: 22)
                    : null,
                onTap: () {
                  LocaleService.setLanguage(lang);
                  Navigator.of(context).pop();
                },
              ),
          ],
        ),
      );
    },
  );
}

void _confirmDeleteAccount(BuildContext context) {
  showDialog(
    context: context,
    builder: (ctx) => AlertDialog(
      title: Text(LocaleService.tr('delete_account_title')),
      content: Text(LocaleService.tr('delete_account_desc')),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(ctx).pop(),
          child: Text(LocaleService.tr('cancel')),
        ),
        TextButton(
          onPressed: () async {
            Navigator.of(ctx).pop();
            final ok = await ApiService.deleteAccount();
            if (context.mounted) {
              ScaffoldMessenger.of(context).showSnackBar(
                SnackBar(
                  content: Text(ok
                      ? LocaleService.tr('account_deleted_ok')
                      : LocaleService.tr('account_deleted_fail')),
                ),
              );
            }
          },
          child: Text(LocaleService.tr('delete'), style: const TextStyle(color: Colors.red)),
        ),
      ],
    ),
  );
}

class _UnauthenticatedView extends StatelessWidget {
  const _UnauthenticatedView();

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 32),
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          Container(
            width: 90,
            height: 90,
            decoration: BoxDecoration(
              color: AppColors.teal.withValues(alpha: 0.12),
              shape: BoxShape.circle,
            ),
            child: const Icon(Icons.person_outline_rounded, size: 48, color: AppColors.teal),
          ),
          const SizedBox(height: 20),
          Text(
            LocaleService.tr('login_title'),
            style: AppText.h2.copyWith(fontSize: 22),
          ),
          const SizedBox(height: 8),
          Text(
            LocaleService.tr('login_desc'),
            textAlign: TextAlign.center,
            style: AppText.work(size: 14, color: AppColors.muted),
          ),
          const SizedBox(height: 28),
          PrimaryButton(
            title: LocaleService.tr('login_btn'),
            onTap: () {
              Navigator.of(context).push(
                MaterialPageRoute(builder: (_) => const AuthScreen()),
              );
            },
          ),
          const SizedBox(height: 16),
          // Быстрая смена языка
          OutlinedButton.icon(
            onPressed: () => _showLanguageSelector(context),
            icon: Text(LocaleService.currentLanguage.flag, style: const TextStyle(fontSize: 18)),
            label: Text(
              '${LocaleService.tr('language_title')}: ${LocaleService.currentLanguage.name}',
              style: AppText.work(size: 13.5, color: AppColors.ink),
            ),
            style: OutlinedButton.styleFrom(
              padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 12),
              side: const BorderSide(color: AppColors.border),
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
            ),
          ),
          const SizedBox(height: 12),
          Row(
            children: [
              Expanded(
                child: OutlinedButton.icon(
                  onPressed: () {
                    Navigator.of(context).push(
                      MaterialPageRoute(builder: (_) => const PaymentMethodsScreen()),
                    );
                  },
                  icon: const Icon(Icons.credit_card_rounded, size: 16, color: AppColors.ink),
                  label: Text(LocaleService.tr('payment_short'), style: const TextStyle(color: AppColors.ink, fontSize: 13)),
                  style: OutlinedButton.styleFrom(
                    padding: const EdgeInsets.symmetric(vertical: 12),
                    side: const BorderSide(color: AppColors.border),
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                  ),
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: OutlinedButton.icon(
                  onPressed: () {
                    Navigator.of(context).push(
                      MaterialPageRoute(builder: (_) => const SupportCareScreen()),
                    );
                  },
                  icon: const Icon(Icons.support_agent_rounded, size: 16, color: AppColors.teal),
                  label: Text(LocaleService.tr('support_short'), style: const TextStyle(color: AppColors.teal, fontSize: 13)),
                  style: OutlinedButton.styleFrom(
                    padding: const EdgeInsets.symmetric(vertical: 12),
                    side: const BorderSide(color: AppColors.border),
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          TextButton.icon(
            onPressed: () {
              Navigator.of(context).push(
                MaterialPageRoute(builder: (_) => const LegalDocsScreen()),
              );
            },
            icon: const Icon(Icons.gavel_rounded, size: 15, color: AppColors.muted),
            label: Text(LocaleService.tr('offer_refund_link'), style: const TextStyle(color: AppColors.muted, fontSize: 12)),
          ),
        ],
      ),
    );
  }
}

class _AuthenticatedView extends StatelessWidget {
  const _AuthenticatedView({required this.user});

  final dynamic user;

  @override
  Widget build(BuildContext context) {
    return ListView(
      padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 16),
      children: [
        Text(LocaleService.tr('profile_header'), style: AppText.h3.copyWith(fontSize: 20)),
        const SizedBox(height: 18),

        // Карточка пользователя
        Container(
          padding: const EdgeInsets.all(18),
          decoration: BoxDecoration(
            color: Colors.white,
            borderRadius: BorderRadius.circular(20),
            border: Border.all(color: AppColors.border),
          ),
          child: Row(
            children: [
              CircleAvatar(
                radius: 28,
                backgroundColor: AppColors.teal,
                child: Text(
                  user.fullName.isNotEmpty ? user.fullName[0].toUpperCase() : 'U',
                  style: const TextStyle(color: Colors.white, fontSize: 22, fontWeight: FontWeight.bold),
                ),
              ),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(user.fullName, style: AppText.sora(size: 16, weight: FontWeight.w700)),
                    const SizedBox(height: 4),
                    Text(user.email, style: AppText.work(size: 13, color: AppColors.muted)),
                    const SizedBox(height: 6),
                    Wrap(
                      spacing: 6,
                      runSpacing: 4,
                      children: [
                        Container(
                          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                          decoration: BoxDecoration(
                            color: user.isAdmin == true
                                ? const Color(0xFF7B1FA2).withValues(alpha: 0.12)
                                : user.isAgency == true
                                    ? AppColors.coral.withValues(alpha: 0.12)
                                    : AppColors.teal.withValues(alpha: 0.12),
                            borderRadius: BorderRadius.circular(6),
                          ),
                          child: Text(
                            user.isAdmin == true
                                ? LocaleService.tr('role_admin')
                                : user.isAgency == true
                                    ? LocaleService.tr('role_agency')
                                    : LocaleService.tr('role_tourist'),
                            style: AppText.work(
                              size: 11,
                              weight: FontWeight.bold,
                              color: user.isAdmin == true
                                  ? const Color(0xFF7B1FA2)
                                  : user.isAgency == true
                                      ? AppColors.coral
                                      : AppColors.teal,
                            ),
                          ),
                        ),
                        Container(
                          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                          decoration: BoxDecoration(
                            color: user.isEmailVerified == true
                                ? const Color(0xFFE8F5E9)
                                : const Color(0xFFFFF3E0),
                            borderRadius: BorderRadius.circular(6),
                          ),
                          child: Text(
                            user.isEmailVerified == true
                                ? LocaleService.tr('email_verified')
                                : LocaleService.tr('email_not_verified'),
                            style: AppText.work(
                              size: 11,
                              weight: FontWeight.w600,
                              color: user.isEmailVerified == true
                                  ? const Color(0xFF2E7D32)
                                  : const Color(0xFFE65100),
                            ),
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 16),

        // Админ-панель: Финансовый баланс платформы
        if (user.isAdmin == true) ...[
          Container(
            margin: const EdgeInsets.only(bottom: 14),
            decoration: BoxDecoration(
              gradient: const LinearGradient(
                colors: [Color(0xFF4A148C), Color(0xFF7B1FA2)],
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
              ),
              borderRadius: BorderRadius.circular(18),
              boxShadow: [
                BoxShadow(
                  color: const Color(0xFF4A148C).withValues(alpha: 0.25),
                  blurRadius: 10,
                  offset: const Offset(0, 4),
                ),
              ],
            ),
            child: Material(
              color: Colors.transparent,
              child: InkWell(
                onTap: () {
                  Navigator.of(context).push(
                    MaterialPageRoute(builder: (_) => const AdminFinanceScreen()),
                  );
                },
                borderRadius: BorderRadius.circular(18),
                child: Padding(
                  padding: const EdgeInsets.all(16),
                  child: Row(
                    children: [
                      Container(
                        padding: const EdgeInsets.all(12),
                        decoration: BoxDecoration(
                          color: Colors.white.withValues(alpha: 0.2),
                          borderRadius: BorderRadius.circular(14),
                        ),
                        child: const Icon(Icons.account_balance_rounded, color: Colors.white, size: 26),
                      ),
                      const SizedBox(width: 14),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Row(
                              children: [
                                Text(
                                  LocaleService.tr('platform_balance'),
                                  style: AppText.sora(size: 15, weight: FontWeight.w700, color: Colors.white),
                                ),
                                const SizedBox(width: 6),
                                Container(
                                  padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                                  decoration: BoxDecoration(
                                    color: Colors.amberAccent,
                                    borderRadius: BorderRadius.circular(4),
                                  ),
                                  child: const Text('ADMIN', style: TextStyle(color: Color(0xFF4A148C), fontWeight: FontWeight.bold, fontSize: 10)),
                                ),
                              ],
                            ),
                            const SizedBox(height: 4),
                            Text(
                              LocaleService.tr('platform_balance_desc'),
                              style: AppText.work(size: 12, color: Colors.white70),
                            ),
                          ],
                        ),
                      ),
                      const Icon(Icons.arrow_forward_ios_rounded, color: Colors.white70, size: 16),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ],

        // Панель B2B и управления
        if (user.isAgency == true || user.isAdmin == true) ...[
          Container(
            padding: const EdgeInsets.all(16),
            decoration: BoxDecoration(
              gradient: const LinearGradient(
                colors: [AppColors.teal, AppColors.tealDark],
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
              ),
              borderRadius: BorderRadius.circular(18),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Row(
                      children: [
                        const Icon(Icons.business_center_rounded, color: Colors.white, size: 20),
                        const SizedBox(width: 8),
                        Text(
                          LocaleService.tr('agency_cabinet'),
                          style: AppText.sora(size: 15, weight: FontWeight.w700, color: Colors.white),
                        ),
                      ],
                    ),
                    Container(
                      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                      decoration: BoxDecoration(
                        color: Colors.white.withValues(alpha: 0.2),
                        borderRadius: BorderRadius.circular(6),
                      ),
                      child: const Text('B2B PRO', style: TextStyle(color: Colors.white, fontWeight: FontWeight.bold, fontSize: 10)),
                    ),
                  ],
                ),
                const SizedBox(height: 6),
                Text(
                  LocaleService.tr('agency_panel_desc'),
                  style: AppText.work(size: 12.5, color: const Color(0xFFBFEAE4)),
                ),
                const SizedBox(height: 14),
                Row(
                  children: [
                    Expanded(
                      child: ElevatedButton.icon(
                        onPressed: () {
                          Navigator.of(context).push(
                            MaterialPageRoute(builder: (_) => const AgencyDashboardScreen()),
                          );
                        },
                        icon: const Icon(Icons.dashboard_rounded, color: Color(0xFF0E7C77), size: 18),
                        label: Text(
                          LocaleService.tr('panel_b2b'),
                          style: const TextStyle(color: Color(0xFF0E7C77), fontWeight: FontWeight.bold),
                        ),
                        style: ElevatedButton.styleFrom(
                          backgroundColor: Colors.white,
                          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                          padding: const EdgeInsets.symmetric(vertical: 10),
                        ),
                      ),
                    ),
                    const SizedBox(width: 10),
                    ElevatedButton.icon(
                      onPressed: () {
                        Navigator.of(context).push(
                          MaterialPageRoute(builder: (_) => const CreateTourScreen()),
                        );
                      },
                      icon: const Icon(Icons.add_rounded, color: Colors.white, size: 18),
                      label: Text(
                        LocaleService.tr('add_new_tour'),
                        style: const TextStyle(color: Colors.white, fontWeight: FontWeight.bold),
                      ),
                      style: ElevatedButton.styleFrom(
                        backgroundColor: Colors.white.withValues(alpha: 0.2),
                        elevation: 0,
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(12),
                          side: const BorderSide(color: Colors.white54),
                        ),
                        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 10),
                SizedBox(
                  width: double.infinity,
                  child: ElevatedButton.icon(
                    onPressed: () {
                      Navigator.of(context).push(
                        MaterialPageRoute(builder: (_) => const CrmCallsScreen()),
                      );
                    },
                    icon: const Icon(Icons.headset_mic_rounded, color: Colors.white, size: 18),
                    label: Text(
                      LocaleService.tr('crm_calls_label'),
                      style: const TextStyle(color: Colors.white, fontWeight: FontWeight.bold),
                    ),
                    style: ElevatedButton.styleFrom(
                      backgroundColor: Colors.white.withValues(alpha: 0.22),
                      elevation: 0,
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(12),
                        side: const BorderSide(color: Colors.white54),
                      ),
                      padding: const EdgeInsets.symmetric(vertical: 11),
                    ),
                  ),
                ),
                const SizedBox(height: 10),
                SizedBox(
                  width: double.infinity,
                  child: ElevatedButton.icon(
                    onPressed: () {
                      Navigator.of(context).push(
                        MaterialPageRoute(builder: (_) => const AgencyDesktopPortalScreen()),
                      );
                    },
                    icon: const Icon(Icons.desktop_windows_rounded, color: Colors.white, size: 18),
                    label: Text(
                      LocaleService.tr('desktop_portal_label'),
                      style: const TextStyle(color: Colors.white, fontWeight: FontWeight.bold),
                    ),
                    style: ElevatedButton.styleFrom(
                      backgroundColor: Colors.white.withValues(alpha: 0.28),
                      elevation: 0,
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(12),
                        side: const BorderSide(color: Colors.white70),
                      ),
                      padding: const EdgeInsets.symmetric(vertical: 11),
                    ),
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 16),
        ],

        // Баннер партнёрской программы для блогеров
        Container(
          margin: const EdgeInsets.only(bottom: 14),
          decoration: BoxDecoration(
            gradient: const LinearGradient(
              colors: [Color(0xFF0F766E), Color(0xFF14B8A6)],
              begin: Alignment.topLeft,
              end: Alignment.bottomRight,
            ),
            borderRadius: BorderRadius.circular(18),
            boxShadow: [
              BoxShadow(
                color: const Color(0xFF0F766E).withValues(alpha: 0.18),
                blurRadius: 10,
                offset: const Offset(0, 4),
              ),
            ],
          ),
          child: Material(
            color: Colors.transparent,
            child: InkWell(
              onTap: () {
                Navigator.of(context).push(
                  MaterialPageRoute(builder: (_) => const PartnerDashboardScreen()),
                );
              },
              borderRadius: BorderRadius.circular(18),
              child: Padding(
                padding: const EdgeInsets.all(16),
                child: Row(
                  children: [
                    Container(
                      padding: const EdgeInsets.all(12),
                      decoration: BoxDecoration(
                        color: Colors.white.withValues(alpha: 0.2),
                        borderRadius: BorderRadius.circular(14),
                      ),
                      child: const Icon(Icons.campaign_rounded, color: Colors.white, size: 26),
                    ),
                    const SizedBox(width: 14),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            children: [
                              Text(
                                LocaleService.tr('blogger_cabinet'),
                                style: AppText.sora(size: 15, weight: FontWeight.w700, color: Colors.white),
                              ),
                              const SizedBox(width: 6),
                              Container(
                                padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                                decoration: BoxDecoration(
                                  color: Colors.amberAccent,
                                  borderRadius: BorderRadius.circular(4),
                                ),
                                child: const Text('3%', style: TextStyle(color: Color(0xFF0F766E), fontWeight: FontWeight.bold, fontSize: 10)),
                              ),
                            ],
                          ),
                          const SizedBox(height: 4),
                          Text(
                            LocaleService.tr('blogger_desc'),
                            style: AppText.work(size: 12, color: Colors.white70),
                          ),
                        ],
                      ),
                    ),
                    const Icon(Icons.arrow_forward_ios_rounded, color: Colors.white70, size: 16),
                  ],
                ),
              ),
            ),
          ),
        ),

        // Навигационные пункты
        _menuTile(
          icon: Icons.confirmation_number_outlined,
          title: LocaleService.tr('nav_bookings'),
          subtitle: LocaleService.tr('menu_bookings_sub'),
          onTap: () {
            Navigator.of(context).push(
              MaterialPageRoute(builder: (_) => const BookingsListScreen()),
            );
          },
        ),
        const SizedBox(height: 10),
        _menuTile(
          icon: Icons.airplane_ticket_outlined,
          title: LocaleService.tr('menu_tickets_title'),
          subtitle: LocaleService.tr('menu_tickets_sub'),
          onTap: () {
            Navigator.of(context).push(
              MaterialPageRoute(builder: (_) => const TicketsScreen()),
            );
          },
        ),
        const SizedBox(height: 10),
        _menuTile(
          icon: Icons.favorite_border_rounded,
          title: LocaleService.tr('my_favorites'),
          subtitle: LocaleService.tr('menu_fav_sub'),
          onTap: () {
            Navigator.of(context).push(
              MaterialPageRoute(builder: (_) => const FavoritesScreen()),
            );
          },
        ),
        const SizedBox(height: 10),
        // Переключатель языка
        _menuTile(
          icon: Icons.language_rounded,
          title: LocaleService.tr('language_title'),
          subtitle: '${LocaleService.currentLanguage.flag} ${LocaleService.currentLanguage.name}',
          trailing: const Icon(Icons.keyboard_arrow_right_rounded, color: AppColors.muted),
          onTap: () => _showLanguageSelector(context),
        ),
        const SizedBox(height: 10),
        // Уведомления в приложении (настройки и тест)
        _menuTile(
          icon: Icons.notifications_active_outlined,
          title: LocaleService.tr('notifications_title'),
          subtitle: kReleaseMode ? LocaleService.tr('notif_sub_release') : LocaleService.tr('test_notification'),
          trailing: kReleaseMode
              ? const Icon(Icons.keyboard_arrow_right_rounded, color: AppColors.muted)
              : IconButton(
            icon: const Icon(Icons.send_rounded, size: 18, color: AppColors.teal),
            tooltip: LocaleService.tr('send_test_tooltip'),
            onPressed: () {
              NotificationService.simulateBookingConfirmed(destination: 'Анталия, Турция 5★');
              ScaffoldMessenger.of(context).showSnackBar(
                SnackBar(
                  content: Row(
                    children: [
                      const Icon(Icons.check_circle_rounded, color: Colors.white, size: 20),
                      const SizedBox(width: 8),
                      Expanded(child: Text(LocaleService.tr('test_shown'))),
                    ],
                  ),
                  backgroundColor: AppColors.teal,
                  behavior: SnackBarBehavior.floating,
                  duration: const Duration(seconds: 3),
                ),
              );
            },
          ),
          onTap: () {
            Navigator.of(context).push(
              MaterialPageRoute(builder: (_) => const NotificationSettingsScreen()),
            );
          },
        ),
        const SizedBox(height: 10),
        _menuTile(
          icon: Icons.credit_card_rounded,
          title: LocaleService.tr('menu_payments_title'),
          subtitle: LocaleService.tr('menu_payments_sub'),
          onTap: () {
            Navigator.of(context).push(
              MaterialPageRoute(builder: (_) => const PaymentMethodsScreen()),
            );
          },
        ),
        const SizedBox(height: 10),
        _menuTile(
          icon: Icons.support_agent_rounded,
          title: LocaleService.tr('menu_support_title'),
          subtitle: LocaleService.tr('menu_support_sub'),
          onTap: () {
            Navigator.of(context).push(
              MaterialPageRoute(builder: (_) => const SupportCareScreen()),
            );
          },
        ),
        const SizedBox(height: 10),
        _menuTile(
          icon: Icons.gavel_rounded,
          title: LocaleService.tr('menu_legal_title'),
          subtitle: LocaleService.tr('menu_legal_sub'),
          onTap: () {
            Navigator.of(context).push(
              MaterialPageRoute(builder: (_) => const LegalDocsScreen()),
            );
          },
        ),
        const SizedBox(height: 28),

        // Выход
        OutlinedButton.icon(
          onPressed: () => ApiService.logout(),
          icon: const Icon(Icons.logout_rounded, color: Color(0xFFE53935), size: 18),
          label: Text(LocaleService.tr('logout_btn'), style: const TextStyle(color: Color(0xFFE53935))),
          style: OutlinedButton.styleFrom(
            padding: const EdgeInsets.symmetric(vertical: 14),
            side: const BorderSide(color: Color(0xFFFFCDD2)),
            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
          ),
        ),
        const SizedBox(height: 12),
        // Удаление аккаунта (Apple App Store Guideline 5.1.1(v))
        TextButton(
          onPressed: () => _confirmDeleteAccount(context),
          child: Text(
            LocaleService.tr('delete_account_btn'),
            style: const TextStyle(
              color: AppColors.muted,
              fontSize: 13,
              decoration: TextDecoration.underline,
            ),
          ),
        ),
        const SizedBox(height: 16),
      ],
    );
  }

  Widget _menuTile({
    required IconData icon,
    required String title,
    required String subtitle,
    Widget? trailing,
    required VoidCallback onTap,
  }) {
    return Container(
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: AppColors.border),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.02),
            blurRadius: 6,
            offset: const Offset(0, 2),
          ),
        ],
      ),
      child: Material(
        color: Colors.transparent,
        borderRadius: BorderRadius.circular(16),
        child: InkWell(
          onTap: onTap,
          borderRadius: BorderRadius.circular(16),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
            child: Row(
              children: [
                Container(
                  width: 40,
                  height: 40,
                  decoration: BoxDecoration(
                    color: AppColors.teal.withValues(alpha: 0.1),
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: Icon(icon, color: AppColors.teal, size: 20),
                ),
                const SizedBox(width: 14),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(title, style: AppText.sora(size: 14, weight: FontWeight.w600)),
                      const SizedBox(height: 2),
                      Text(subtitle, style: AppText.work(size: 12, color: AppColors.muted)),
                    ],
                  ),
                ),
                trailing ?? const Icon(Icons.chevron_right_rounded, color: AppColors.mutedLight),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
