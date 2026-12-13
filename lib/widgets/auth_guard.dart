import 'package:flutter/material.dart';

import '../screens/auth_screen.dart';
import '../services/api_service.dart';
import '../services/locale_service.dart';
import '../theme/app_colors.dart';
import '../theme/app_text_styles.dart';
import 'primary_button.dart';

/// Для чего просим войти — от этого зависит текст в окне.
enum LoginReason { booking, review }

/// Смотреть каталог, искать и открывать туры можно без аккаунта.
/// Вход нужен только для брони/оплаты и отзыва: тогда показываем окно
/// «зачем входить», открываем вход или регистрацию и возвращаем
/// пользователя на тот же экран. Возвращает `true`, если можно продолжать
/// (вошёл клиент). Турагентство/админ после входа уходят в свой кабинет —
/// тогда `false`.
Future<bool> requireLogin(BuildContext context, LoginReason reason) async {
  if (ApiService.isLoggedIn) return true;

  final mode = await showModalBottomSheet<AuthMode>(
    context: context,
    backgroundColor: Colors.white,
    isScrollControlled: true,
    shape: const RoundedRectangleBorder(
      borderRadius: BorderRadius.vertical(top: Radius.circular(22)),
    ),
    builder: (ctx) => LoginPromptSheet(reason: reason),
  );
  if (mode == null || !context.mounted) return false;

  await Navigator.of(context).push(
    MaterialPageRoute<void>(builder: (_) => AuthScreen(initialMode: mode)),
  );
  final user = ApiService.currentUser;
  return ApiService.isLoggedIn &&
      user != null &&
      !user.isAgency &&
      !user.isAdmin;
}

/// Совместимость: покупка тура.
Future<bool> ensureLoggedInForPurchase(BuildContext context) =>
    requireLogin(context, LoginReason.booking);

/// Окно «Войдите, чтобы …» с выбором: войти, создать аккаунт, не сейчас.
class LoginPromptSheet extends StatelessWidget {
  const LoginPromptSheet({super.key, required this.reason});

  final LoginReason reason;

  @override
  Widget build(BuildContext context) {
    final (title, desc, icon) = switch (reason) {
      LoginReason.booking => (
          LocaleService.tr('gate_booking_title'),
          LocaleService.tr('gate_booking_desc'),
          Icons.confirmation_number_outlined,
        ),
      LoginReason.review => (
          LocaleService.tr('gate_review_title'),
          LocaleService.tr('gate_review_desc'),
          Icons.rate_review_outlined,
        ),
    };
    return SafeArea(
      child: Center(
        heightFactor: 1,
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 480),
          child: Padding(
            padding: const EdgeInsets.fromLTRB(24, 14, 24, 20),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Container(
                  width: 40,
                  height: 4,
                  decoration: BoxDecoration(
                    color: AppColors.border,
                    borderRadius: BorderRadius.circular(2),
                  ),
                ),
                const SizedBox(height: 20),
                Container(
                  width: 64,
                  height: 64,
                  decoration: BoxDecoration(
                    color: AppColors.teal.withValues(alpha: 0.12),
                    shape: BoxShape.circle,
                  ),
                  child: Icon(icon, size: 32, color: AppColors.teal),
                ),
                const SizedBox(height: 16),
                Text(title,
                    textAlign: TextAlign.center,
                    style: AppText.h3.copyWith(fontSize: 19)),
                const SizedBox(height: 8),
                Text(
                  desc,
                  textAlign: TextAlign.center,
                  style: AppText.work(size: 14, color: AppColors.muted),
                ),
                const SizedBox(height: 22),
                PrimaryButton(
                  title: LocaleService.tr('gate_register'),
                  onTap: () => Navigator.of(context).pop(AuthMode.register),
                ),
                const SizedBox(height: 10),
                SizedBox(
                  width: double.infinity,
                  child: OutlinedButton(
                    onPressed: () => Navigator.of(context).pop(AuthMode.login),
                    style: OutlinedButton.styleFrom(
                      padding: const EdgeInsets.symmetric(vertical: 14),
                      side: const BorderSide(color: AppColors.border),
                      shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(14)),
                    ),
                    child: Text(LocaleService.tr('gate_login'),
                        style: AppText.work(
                            size: 15,
                            weight: FontWeight.w600,
                            color: AppColors.ink)),
                  ),
                ),
                const SizedBox(height: 4),
                TextButton(
                  onPressed: () => Navigator.of(context).pop(),
                  child: Text(LocaleService.tr('gate_later'),
                      style: AppText.work(size: 14, color: AppColors.muted)),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// Блок для раздела, который без аккаунта пуст (например «Мои брони»).
class GuestGateView extends StatelessWidget {
  const GuestGateView({
    super.key,
    required this.title,
    required this.description,
    this.icon = Icons.lock_outline_rounded,
  });

  final String title;
  final String description;
  final IconData icon;

  @override
  Widget build(BuildContext context) {
    return Center(
      child: SingleChildScrollView(
        padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 32),
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 420),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Container(
                width: 80,
                height: 80,
                decoration: BoxDecoration(
                  color: AppColors.teal.withValues(alpha: 0.1),
                  shape: BoxShape.circle,
                ),
                child: Icon(icon, size: 40, color: AppColors.teal),
              ),
              const SizedBox(height: 16),
              Text(title,
                  textAlign: TextAlign.center,
                  style: AppText.h3.copyWith(fontSize: 17)),
              const SizedBox(height: 6),
              Text(
                description,
                textAlign: TextAlign.center,
                style: AppText.work(size: 13.5, color: AppColors.muted),
              ),
              const SizedBox(height: 22),
              PrimaryButton(
                title: LocaleService.tr('gate_login'),
                onTap: () => Navigator.of(context).push(
                  MaterialPageRoute<void>(builder: (_) => const AuthScreen()),
                ),
              ),
              const SizedBox(height: 6),
              TextButton(
                onPressed: () => Navigator.of(context).push(
                  MaterialPageRoute<void>(
                    builder: (_) =>
                        const AuthScreen(initialMode: AuthMode.register),
                  ),
                ),
                child: Text(LocaleService.tr('gate_register'),
                    style: AppText.work(
                        size: 14,
                        weight: FontWeight.w600,
                        color: AppColors.teal)),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
