import 'package:flutter/material.dart';
import '../services/api_service.dart';
import '../services/notification_service.dart';
import '../theme/app_colors.dart';
import '../theme/app_text_styles.dart';
import '../widgets/primary_button.dart';
import '../widgets/sapar_logo.dart';
import 'auth_screen.dart';
import 'home_screen.dart';

class OnboardingScreen extends StatefulWidget {
  const OnboardingScreen({super.key});

  @override
  State<OnboardingScreen> createState() => _OnboardingScreenState();
}

class _OnboardingScreenState extends State<OnboardingScreen> {
  final _controller = PageController();
  int _page = 0;

  static const List<_SlideData> _slides = [
    _SlideData(
      title: 'Все туры —\nв одном приложении',
      subtitle:
          'Сравнивайте предложения турагентств и находите лучшее за пару '
          'минут — без звонков и очередей.',
    ),
    _SlideData(
      icon: Icons.sell_outlined,
      title: 'Честные цены\nи онлайн-бронь',
      subtitle:
          'Следите за ценами, сравнивайте варианты и бронируйте тур прямо '
          'с телефона в любое удобное время.',
    ),
    _SlideData(
      icon: Icons.verified_user_outlined,
      title: 'Безопасная оплата\nи электронные билеты',
      subtitle:
          'Оплата через Kaspi Pay, электронные ваучеры и поддержка на '
          'связи на всех этапах поездки.',
    ),
  ];

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  void _next() {
    if (_page < _slides.length - 1) {
      _controller.nextPage(
        duration: const Duration(milliseconds: 280),
        curve: Curves.easeOut,
      );
    } else {
      _finish();
    }
  }

  /// Завершение онбординга: переходим сразу к регистрации, чтобы не
  /// показывать каталог так, будто пользователь уже вошёл.
  void _finish() {
    ApiService.markOnboardingSeen();
    Navigator.of(context).pushReplacement(
      MaterialPageRoute(
        builder: (_) => AuthScreen(
          initialMode: AuthMode.register,
          onSuccess: () =>
              NotificationService.navigatorKey.currentState?.pushReplacement(
            MaterialPageRoute(builder: (_) => const HomeScreen()),
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final isLast = _page == _slides.length - 1;

    return Scaffold(
      backgroundColor: AppColors.tealDark,
      body: SafeArea(
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 24),
          child: Column(
            children: [
              const SizedBox(height: 12),
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Row(
                    children: [
                      const SaparLogo(size: 26),
                      const SizedBox(width: 8),
                      Text(
                        'SAPAR',
                        style: AppText.sora(
                          size: 15,
                          weight: FontWeight.w800,
                          color: Colors.white,
                          letterSpacing: 1.2,
                        ),
                      ),
                    ],
                  ),
                  TextButton(
                    onPressed: _finish,
                    child: Text(
                      'Пропустить',
                      style: AppText.work(
                        size: 14,
                        color: Colors.white.withValues(alpha: 0.75),
                      ),
                    ),
                  ),
                ],
              ),
              Expanded(
                child: PageView.builder(
                  controller: _controller,
                  itemCount: _slides.length,
                  onPageChanged: (i) => setState(() => _page = i),
                  itemBuilder: (_, i) =>
                      _SlideView(data: _slides[i], showLogo: i == 0),
                ),
              ),
              Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: List.generate(
                  _slides.length,
                  (i) => Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 3),
                    child: _dot(active: i == _page),
                  ),
                ),
              ),
              const SizedBox(height: 18),
              PrimaryButton(
                title: isLast ? 'Создать аккаунт' : 'Далее',
                variant: ButtonVariant.white,
                onTap: _next,
              ),
              const SizedBox(height: 24),
            ],
          ),
        ),
      ),
    );
  }

  Widget _dot({required bool active}) {
    return AnimatedContainer(
      duration: const Duration(milliseconds: 150),
      width: active ? 20 : 7,
      height: 7,
      decoration: BoxDecoration(
        color: active ? AppColors.coral : Colors.white.withValues(alpha: 0.3),
        borderRadius: BorderRadius.circular(999),
      ),
    );
  }
}

class _SlideData {
  const _SlideData({required this.title, required this.subtitle, this.icon});

  final String title;
  final String subtitle;
  final IconData? icon;
}

class _SlideView extends StatelessWidget {
  const _SlideView({required this.data, required this.showLogo});

  final _SlideData data;
  final bool showLogo;

  @override
  Widget build(BuildContext context) {
    return Column(
      mainAxisAlignment: MainAxisAlignment.center,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Center(
          child: showLogo
              ? const SaparLogo(size: 176, shape: SaparLogoShape.circle)
              : Container(
                  width: 150,
                  height: 150,
                  decoration: BoxDecoration(
                    color: Colors.white.withValues(alpha: 0.08),
                    shape: BoxShape.circle,
                    border:
                        Border.all(color: Colors.white.withValues(alpha: 0.15)),
                  ),
                  child: Icon(data.icon, size: 66, color: Colors.white),
                ),
        ),
        const SizedBox(height: 40),
        Text(
          data.title,
          style: AppText.h1.copyWith(color: Colors.white, height: 1.28),
        ),
        const SizedBox(height: 12),
        Text(
          data.subtitle,
          style: AppText.work(
            size: 15,
            color: Colors.white.withValues(alpha: 0.72),
          ),
        ),
      ],
    );
  }
}
