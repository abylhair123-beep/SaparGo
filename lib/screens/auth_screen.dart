import 'package:flutter/material.dart';
import '../models/user.dart';
import '../services/api_service.dart';
import '../services/locale_service.dart';
import '../theme/app_colors.dart';
import '../theme/app_text_styles.dart';
import '../widgets/primary_button.dart';
import 'agency_dashboard_screen.dart';
import 'legal_docs_screen.dart';

/// Проверка email до отправки на сервер. Возвращает текст ошибки или null.
/// Сервер на неверный адрес отвечает 422, и человек не понимал, что не так.
String? validateEmailInput(String raw) {
  final email = raw.trim();
  if (email.isEmpty) return LocaleService.tr('val_email_required');
  if (!email.contains('@')) {
    final digits = email.replaceAll(RegExp(r'\D'), '');
    if (digits.length >= 7) {
      return LocaleService.tr('val_email_is_phone');
    }
  }
  final ok = RegExp(r'^[^\s@]+@[^\s@]+\.[^\s@.]{2,}$').hasMatch(email);
  if (!ok) return LocaleService.tr('val_email_invalid');
  return null;
}

enum AuthMode {
  login,
  register,
  forgotPassword,
  resetPassword,
  verifyEmail,
}

class AuthScreen extends StatefulWidget {
  const AuthScreen({super.key, this.onSuccess, this.initialMode = AuthMode.login});

  final VoidCallback? onSuccess;
  final AuthMode initialMode;

  @override
  State<AuthScreen> createState() => _AuthScreenState();
}

class _AuthScreenState extends State<AuthScreen> {
  AuthMode _mode = AuthMode.login;
  bool _isLoading = false;
  String? _errorMessage;
  String? _infoMessage;

  // Контроллеры
  final _emailController = TextEditingController();
  final _passwordController = TextEditingController();
  final _nameController = TextEditingController();
  final _phoneController = TextEditingController();
  final _agencyNameController = TextEditingController();
  final _resetIdentController = TextEditingController();
  final _resetCodeController = TextEditingController();
  final _newPasswordController = TextEditingController();
  final _emailVerifyCodeController = TextEditingController();

  String _selectedRole = 'client';
  String _activeResetIdentifier = '';

  // Согласие на оферту и обработку ПД при регистрации. По умолчанию НЕ отмечено:
  // человек ставит галочку сам (ст. 7–8 Закона РК № 94-V «О персональных данных»).
  bool _termsAccepted = false;

  @override
  void initState() {
    super.initState();
    _mode = widget.initialMode;
  }

  @override
  void dispose() {
    _emailController.dispose();
    _passwordController.dispose();
    _nameController.dispose();
    _phoneController.dispose();
    _agencyNameController.dispose();
    _resetIdentController.dispose();
    _resetCodeController.dispose();
    _newPasswordController.dispose();
    _emailVerifyCodeController.dispose();
    super.dispose();
  }

  /// Маршрутизация пользователя в зависимости от его роли:
  /// - agency: перенаправление в B2B кабинет агентства (AgencyDashboardScreen)
  /// - admin: системный доступ и управление платформой
  /// - client: возврат в клиентский интерфейс каталога туров
  void _routeByRole(AppUser user) {
    if (!mounted) return;

    if (user.isAgency) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('${LocaleService.tr('welcome_b2b')}, ${user.fullName}!'),
          backgroundColor: AppColors.teal,
          duration: const Duration(seconds: 3),
        ),
      );
      Navigator.of(context).pushReplacement(
        MaterialPageRoute(builder: (_) => const AgencyDashboardScreen()),
      );
    } else if (user.isAdmin) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(LocaleService.tr('welcome_admin')),
          backgroundColor: AppColors.teal,
          duration: const Duration(seconds: 3),
        ),
      );
      Navigator.of(context).pushReplacement(
        MaterialPageRoute(builder: (_) => const AgencyDashboardScreen()),
      );
    } else {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('${LocaleService.tr('welcome_client')}, ${user.fullName}!'),
          backgroundColor: AppColors.teal,
          duration: const Duration(seconds: 3),
        ),
      );
      if (widget.onSuccess != null) {
        widget.onSuccess!();
      } else if (Navigator.of(context).canPop()) {
        Navigator.of(context).pop();
      } else {
        Navigator.of(context).pushReplacementNamed('/');
      }
    }
  }

  // ==================== ОБРАБОТЧИКИ ====================

  Future<void> _handleLogin() async {
    // Пароль обязателен: без него нельзя войти ни в один аккаунт.
    final emailError = validateEmailInput(_emailController.text);
    if (emailError != null) {
      setState(() => _errorMessage = emailError);
      return;
    }
    if (_passwordController.text.isEmpty) {
      setState(() => _errorMessage = LocaleService.tr('val_password_enter'));
      return;
    }

    setState(() {
      _isLoading = true;
      _errorMessage = null;
      _infoMessage = null;
    });

    try {
      final user = await ApiService.login(
        _emailController.text,
        _passwordController.text,
      );
      if (user != null) {
        _routeByRole(user);
      } else {
        setState(() => _errorMessage = ApiService.lastAuthError ?? LocaleService.tr('err_wrong_credentials'));
      }
    } finally {
      if (mounted) setState(() => _isLoading = false);
    }
  }

  Future<void> _handleRegister() async {
    if (_nameController.text.trim().isEmpty) {
      setState(() => _errorMessage = LocaleService.tr('val_name_required'));
      return;
    }
    final emailError = validateEmailInput(_emailController.text);
    if (emailError != null) {
      setState(() => _errorMessage = emailError);
      return;
    }
    if (_passwordController.text.isEmpty) {
      setState(() => _errorMessage = LocaleService.tr('val_password_required'));
      return;
    }
    // Без согласия на оферту и обработку ПД регистрацию не продолжаем.
    if (!_termsAccepted) {
      setState(() => _errorMessage = LocaleService.tr('err_terms_register'));
      return;
    }

    setState(() {
      _isLoading = true;
      _errorMessage = null;
      _infoMessage = null;
    });

    try {
      final user = await ApiService.register(
        email: _emailController.text,
        password: _passwordController.text,
        fullName: _nameController.text,
        phone: _phoneController.text.isNotEmpty ? _phoneController.text : null,
        role: _selectedRole,
        agencyName: _selectedRole == 'agency' ? _agencyNameController.text : null,
      );

      if (user != null) {
        _routeByRole(user);
      } else {
        setState(() => _errorMessage = ApiService.lastAuthError ?? LocaleService.tr('err_register_failed'));
      }
    } finally {
      if (mounted) setState(() => _isLoading = false);
    }
  }

  Future<void> _handleForgotPassword() async {
    final ident = _resetIdentController.text.trim();
    if (ident.isEmpty) {
      setState(() => _errorMessage = LocaleService.tr('val_ident_required'));
      return;
    }

    setState(() {
      _isLoading = true;
      _errorMessage = null;
      _infoMessage = null;
    });

    try {
      final res = await ApiService.forgotPassword(ident);
      if (res['success'] == true) {
        setState(() {
          _activeResetIdentifier = ident;
          _mode = AuthMode.resetPassword;
          final devCode = res['devCode'] != null ? ' (${LocaleService.tr('test_code_label')}: ${res['devCode']})' : '';
          _infoMessage = '${res['message']}$devCode';
        });
      } else {
        setState(() => _errorMessage = res['message']);
      }
    } finally {
      if (mounted) setState(() => _isLoading = false);
    }
  }

  Future<void> _handleResetPassword() async {
    final code = _resetCodeController.text.trim();
    final newPass = _newPasswordController.text;

    if (code.isEmpty) {
      setState(() => _errorMessage = LocaleService.tr('val_code_required'));
      return;
    }
    if (newPass.length < 6) {
      setState(() => _errorMessage = LocaleService.tr('val_password_min'));
      return;
    }

    setState(() {
      _isLoading = true;
      _errorMessage = null;
      _infoMessage = null;
    });

    try {
      final user = await ApiService.resetPassword(
        identifier: _activeResetIdentifier,
        code: code,
        newPassword: newPass,
      );

      if (user != null) {
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
              content: Text(LocaleService.tr('password_updated')),
              backgroundColor: AppColors.teal,
            ),
          );
        }
        _routeByRole(user);
      } else {
        setState(() => _errorMessage = LocaleService.tr('err_reset_code'));
      }
    } finally {
      if (mounted) setState(() => _isLoading = false);
    }
  }

  Future<void> _handleVerifyEmail() async {
    final code = _emailVerifyCodeController.text.trim();
    if (code.isEmpty) {
      setState(() => _errorMessage = LocaleService.tr('val_code_required'));
      return;
    }

    setState(() {
      _isLoading = true;
      _errorMessage = null;
    });

    try {
      final ok = await ApiService.verifyEmailCode(
        ApiService.currentUser?.email ?? _emailController.text,
        code,
      );
      if (ok) {
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
              content: Text(LocaleService.tr('email_verified_ok')),
              backgroundColor: AppColors.teal,
            ),
          );
        }
        if (ApiService.currentUser != null) {
          _routeByRole(ApiService.currentUser!);
        } else {
          setState(() => _mode = AuthMode.login);
        }
      } else {
        setState(() => _errorMessage = LocaleService.tr('err_verify_code'));
      }
    } finally {
      if (mounted) setState(() => _isLoading = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    String titleText = LocaleService.tr('title_login');
    if (_mode == AuthMode.register) titleText = LocaleService.tr('register_word');
    if (_mode == AuthMode.forgotPassword) titleText = LocaleService.tr('title_forgot');
    if (_mode == AuthMode.resetPassword) titleText = LocaleService.tr('title_reset_new');
    if (_mode == AuthMode.verifyEmail) titleText = LocaleService.tr('title_verify');

    return Scaffold(
      backgroundColor: AppColors.bg,
      appBar: AppBar(
        backgroundColor: Colors.transparent,
        elevation: 0,
        title: Text(titleText, style: AppText.h3.copyWith(fontSize: 18)),
        centerTitle: true,
        leading: _mode != AuthMode.login
            ? IconButton(
                icon: const Icon(Icons.arrow_back_rounded, color: AppColors.ink),
                onPressed: () {
                  setState(() {
                    _errorMessage = null;
                    _infoMessage = null;
                    _mode = AuthMode.login;
                  });
                },
              )
            : null,
      ),
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 12),
          children: [
            // Информационные и предупреждающие баннеры
            if (_infoMessage != null) ...[
              Container(
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: const Color(0xFFE8F5E9),
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(color: const Color(0xFFA5D6A7)),
                ),
                child: Row(
                  children: [
                    const Icon(Icons.info_outline_rounded, color: Color(0xFF2E7D32), size: 20),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Text(
                        _infoMessage!,
                        style: AppText.work(size: 13, color: const Color(0xFF1B5E20)),
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 16),
            ],

            if (_errorMessage != null) ...[
              Container(
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: const Color(0xFFFEE8E6),
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(color: const Color(0xFFFFCDD2)),
                ),
                child: Row(
                  children: [
                    const Icon(Icons.error_outline_rounded, color: Color(0xFFD32F2F), size: 20),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Text(
                        _errorMessage!,
                        style: AppText.work(size: 13, color: const Color(0xFFD32F2F)),
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 16),
            ],

            // Отображение формы согласно текущему режиму
            if (_mode == AuthMode.login || _mode == AuthMode.register)
              _buildLoginRegisterForm()
            else if (_mode == AuthMode.forgotPassword)
              _buildForgotPasswordForm()
            else if (_mode == AuthMode.resetPassword)
              _buildResetPasswordForm()
            else if (_mode == AuthMode.verifyEmail)
              _buildVerifyEmailForm(),
          ],
        ),
      ),
    );
  }

  // ==================== UI СЕКЦИИ ====================

  Widget _buildLoginRegisterForm() {
    final isLogin = _mode == AuthMode.login;

    return Column(
      children: [
        // Табы переключения Вход / Регистрация
        Container(
          padding: const EdgeInsets.all(4),
          decoration: BoxDecoration(
            color: Colors.white,
            borderRadius: BorderRadius.circular(14),
            border: Border.all(color: AppColors.border),
          ),
          child: Row(
            children: [
              Expanded(
                child: GestureDetector(
                  onTap: () => setState(() {
                    _errorMessage = null;
                    _infoMessage = null;
                    _mode = AuthMode.login;
                  }),
                  child: Container(
                    padding: const EdgeInsets.symmetric(vertical: 10),
                    decoration: BoxDecoration(
                      color: isLogin ? AppColors.teal : Colors.transparent,
                      borderRadius: BorderRadius.circular(10),
                    ),
                    child: Text(
                      LocaleService.tr('login_word'),
                      textAlign: TextAlign.center,
                      style: AppText.work(
                        size: 14,
                        weight: FontWeight.w600,
                        color: isLogin ? Colors.white : AppColors.muted,
                      ),
                    ),
                  ),
                ),
              ),
              Expanded(
                child: GestureDetector(
                  onTap: () => setState(() {
                    _errorMessage = null;
                    _infoMessage = null;
                    _mode = AuthMode.register;
                  }),
                  child: Container(
                    padding: const EdgeInsets.symmetric(vertical: 10),
                    decoration: BoxDecoration(
                      color: !isLogin ? AppColors.teal : Colors.transparent,
                      borderRadius: BorderRadius.circular(10),
                    ),
                    child: Text(
                      LocaleService.tr('register_word'),
                      textAlign: TextAlign.center,
                      style: AppText.work(
                        size: 14,
                        weight: FontWeight.w600,
                        color: !isLogin ? Colors.white : AppColors.muted,
                      ),
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 20),

        if (!isLogin) ...[
          // Выбор роли (Турист или Турагентство)
          Row(
            children: [
              Expanded(
                child: _roleOption(
                  title: LocaleService.tr('role_tourist'),
                  icon: Icons.person_rounded,
                  selected: _selectedRole == 'client',
                  onTap: () => setState(() => _selectedRole = 'client'),
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: _roleOption(
                  title: LocaleService.tr('role_agency'),
                  icon: Icons.business_rounded,
                  selected: _selectedRole == 'agency',
                  onTap: () => setState(() => _selectedRole = 'agency'),
                ),
              ),
            ],
          ),
          const SizedBox(height: 16),
          _inputField(
            controller: _nameController,
            label: LocaleService.tr('auth_fullname'),
            hint: LocaleService.tr('hint_fullname'),
            icon: Icons.badge_outlined,
          ),
          const SizedBox(height: 14),
          _inputField(
            controller: _phoneController,
            label: LocaleService.tr('phone_number'),
            hint: LocaleService.tr('hint_phone_reg'),
            icon: Icons.phone_outlined,
            keyboardType: TextInputType.phone,
          ),
          const SizedBox(height: 14),
          if (_selectedRole == 'agency') ...[
            _inputField(
              controller: _agencyNameController,
              label: LocaleService.tr('agency_name'),
              hint: LocaleService.tr('hint_agency'),
              icon: Icons.domain_rounded,
            ),
            const SizedBox(height: 14),
          ],
        ],

        _inputField(
          controller: _emailController,
          label: LocaleService.tr('auth_email'),
          hint: LocaleService.tr('hint_email_user'),
          icon: Icons.email_outlined,
          keyboardType: TextInputType.emailAddress,
        ),
        const SizedBox(height: 14),
        _inputField(
          controller: _passwordController,
          label: LocaleService.tr('password'),
          hint: '••••••••',
          icon: Icons.lock_outline_rounded,
          isPassword: true,
        ),

        // Ссылка «Забыли пароль?»
        if (isLogin) ...[
          Align(
            alignment: Alignment.centerRight,
            child: TextButton(
              onPressed: () {
                setState(() {
                  _errorMessage = null;
                  _infoMessage = null;
                  _resetIdentController.text = _emailController.text;
                  _mode = AuthMode.forgotPassword;
                });
              },
              child: Text(
                LocaleService.tr('forgot_password'),
                style: const TextStyle(
                  color: AppColors.teal,
                  fontWeight: FontWeight.w600,
                  fontSize: 13,
                ),
              ),
            ),
          ),
        ] else ...[
          const SizedBox(height: 16),
          _buildRegisterConsent(),
          const SizedBox(height: 16),
        ],

        PrimaryButton(
          title: isLogin ? LocaleService.tr('login_btn_sapar') : LocaleService.tr('register_btn'),
          isLoading: _isLoading,
          onTap: isLogin ? _handleLogin : _handleRegister,
        ),
      ],
    );
  }

  Widget _buildForgotPasswordForm() {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const SizedBox(height: 12),
        Text(
          LocaleService.tr('forgot_password'),
          style: AppText.sora(size: 20, weight: FontWeight.w700),
        ),
        const SizedBox(height: 8),
        Text(
          LocaleService.tr('forgot_desc'),
          style: AppText.work(size: 13.5, color: AppColors.muted),
        ),
        const SizedBox(height: 24),
        _inputField(
          controller: _resetIdentController,
          label: LocaleService.tr('ident_label'),
          hint: LocaleService.tr('hint_ident'),
          icon: Icons.contact_mail_outlined,
          keyboardType: TextInputType.emailAddress,
        ),
        const SizedBox(height: 24),
        PrimaryButton(
          title: LocaleService.tr('send_code_btn'),
          isLoading: _isLoading,
          onTap: _handleForgotPassword,
        ),
        const SizedBox(height: 16),
        Center(
          child: TextButton(
            onPressed: () => setState(() => _mode = AuthMode.login),
            child: Text(LocaleService.tr('back_to_login'), style: const TextStyle(color: AppColors.muted)),
          ),
        ),
      ],
    );
  }

  Widget _buildResetPasswordForm() {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const SizedBox(height: 12),
        Text(
          LocaleService.tr('reset_title'),
          style: AppText.sora(size: 20, weight: FontWeight.w700),
        ),
        const SizedBox(height: 8),
        Text(
          '${LocaleService.tr('reset_desc_pre')} $_activeResetIdentifier${LocaleService.tr('reset_desc_post')}',
          style: AppText.work(size: 13.5, color: AppColors.muted),
        ),
        const SizedBox(height: 24),
        _inputField(
          controller: _resetCodeController,
          label: LocaleService.tr('code_label'),
          hint: LocaleService.tr('hint_code'),
          icon: Icons.password_rounded,
          keyboardType: TextInputType.number,
        ),
        const SizedBox(height: 16),
        _inputField(
          controller: _newPasswordController,
          label: LocaleService.tr('new_password'),
          hint: LocaleService.tr('hint_min6'),
          icon: Icons.lock_reset_rounded,
          isPassword: true,
        ),
        const SizedBox(height: 24),
        PrimaryButton(
          title: LocaleService.tr('save_login_btn'),
          isLoading: _isLoading,
          onTap: _handleResetPassword,
        ),
        const SizedBox(height: 16),
        Center(
          child: TextButton(
            onPressed: () => setState(() => _mode = AuthMode.login),
            child: Text(LocaleService.tr('cancel'), style: const TextStyle(color: AppColors.muted)),
          ),
        ),
      ],
    );
  }

  Widget _buildVerifyEmailForm() {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const SizedBox(height: 12),
        Center(
          child: Container(
            width: 72,
            height: 72,
            decoration: BoxDecoration(
              color: AppColors.teal.withValues(alpha: 0.12),
              shape: BoxShape.circle,
            ),
            child: const Icon(Icons.mark_email_read_outlined, size: 38, color: AppColors.teal),
          ),
        ),
        const SizedBox(height: 20),
        Text(
          LocaleService.tr('verify_title'),
          textAlign: TextAlign.center,
          style: AppText.sora(size: 20, weight: FontWeight.w700),
        ),
        const SizedBox(height: 8),
        Text(
          '${LocaleService.tr('verify_desc_pre')} ${_emailController.text}${LocaleService.tr('verify_desc_post')}',
          textAlign: TextAlign.center,
          style: AppText.work(size: 13.5, color: AppColors.muted),
        ),
        const SizedBox(height: 24),
        _inputField(
          controller: _emailVerifyCodeController,
          label: LocaleService.tr('code_from_email'),
          hint: LocaleService.tr('hint_code'),
          icon: Icons.key_rounded,
          keyboardType: TextInputType.number,
        ),
        const SizedBox(height: 24),
        PrimaryButton(
          title: LocaleService.tr('verify_btn'),
          isLoading: _isLoading,
          onTap: _handleVerifyEmail,
        ),
        const SizedBox(height: 12),
        Center(
          child: TextButton(
            onPressed: () {
              // Пропустить верификацию прямо сейчас
              if (ApiService.currentUser != null) {
                _routeByRole(ApiService.currentUser!);
              } else {
                setState(() => _mode = AuthMode.login);
              }
            },
            child: Text(LocaleService.tr('verify_later'), style: const TextStyle(color: AppColors.muted)),
          ),
        ),
      ],
    );
  }

  void _openLegalDoc(LegalDocType doc) {
    Navigator.of(context).push(
      MaterialPageRoute(builder: (_) => LegalDocsScreen(initialDoc: doc)),
    );
  }

  /// Блок согласия на оферту и обработку ПД в форме регистрации.
  /// Галочка по умолчанию не отмечена; без неё регистрация не продолжается.
  Widget _buildRegisterConsent() {
    const linkStyle = TextStyle(
      color: AppColors.teal,
      fontWeight: FontWeight.bold,
      decoration: TextDecoration.underline,
      fontSize: 12.5,
    );
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: _termsAccepted ? const Color(0xFFF8FAFC) : const Color(0xFFFFFBEB),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(
          color: _termsAccepted ? AppColors.border : const Color(0xFFFDE68A),
          width: _termsAccepted ? 1 : 1.5,
        ),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(
            width: 22,
            height: 22,
            child: Checkbox(
              value: _termsAccepted,
              activeColor: AppColors.teal,
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(4)),
              onChanged: (val) => setState(() => _termsAccepted = val ?? false),
            ),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: GestureDetector(
              onTap: () => setState(() => _termsAccepted = !_termsAccepted),
              child: RichText(
                text: TextSpan(
                  style: AppText.work(size: 12.5, color: AppColors.ink).copyWith(height: 1.45),
                  children: [
                    TextSpan(text: LocaleService.tr('reg_consent_pre')),
                    WidgetSpan(
                      alignment: PlaceholderAlignment.baseline,
                      baseline: TextBaseline.alphabetic,
                      child: GestureDetector(
                        onTap: () => _openLegalDoc(LegalDocType.offer),
                        child: Text(LocaleService.tr('reg_consent_offer'), style: linkStyle),
                      ),
                    ),
                    TextSpan(text: LocaleService.tr('reg_consent_mid')),
                    WidgetSpan(
                      alignment: PlaceholderAlignment.baseline,
                      baseline: TextBaseline.alphabetic,
                      child: GestureDetector(
                        onTap: () => _openLegalDoc(LegalDocType.privacy),
                        child: Text(LocaleService.tr('reg_consent_pdn'), style: linkStyle),
                      ),
                    ),
                    TextSpan(text: LocaleService.tr('reg_consent_post')),
                  ],
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _roleOption({
    required String title,
    required IconData icon,
    required bool selected,
    required VoidCallback onTap,
  }) {
    return GestureDetector(
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.symmetric(vertical: 14),
        decoration: BoxDecoration(
          color: selected ? AppColors.teal.withValues(alpha: 0.08) : Colors.white,
          borderRadius: BorderRadius.circular(14),
          border: Border.all(
            color: selected ? AppColors.teal : AppColors.border,
            width: selected ? 1.8 : 1,
          ),
        ),
        child: Column(
          children: [
            Icon(icon, color: selected ? AppColors.teal : AppColors.muted, size: 24),
            const SizedBox(height: 6),
            Text(
              title,
              style: AppText.work(
                size: 13,
                weight: selected ? FontWeight.w600 : FontWeight.w500,
                color: selected ? AppColors.teal : AppColors.ink,
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _inputField({
    required TextEditingController controller,
    required String label,
    required String hint,
    required IconData icon,
    bool isPassword = false,
    TextInputType keyboardType = TextInputType.text,
  }) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          label,
          style: AppText.work(size: 13, weight: FontWeight.w500, color: AppColors.ink),
        ),
        const SizedBox(height: 6),
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 14),
          decoration: BoxDecoration(
            color: Colors.white,
            borderRadius: BorderRadius.circular(14),
            border: Border.all(color: AppColors.border),
          ),
          child: Row(
            children: [
              Icon(icon, color: AppColors.muted, size: 20),
              const SizedBox(width: 10),
              Expanded(
                child: TextField(
                  controller: controller,
                  obscureText: isPassword,
                  keyboardType: keyboardType,
                  decoration: InputDecoration(
                    hintText: hint,
                    hintStyle: AppText.work(size: 14, color: AppColors.mutedLight),
                    border: InputBorder.none,
                    isDense: true,
                    contentPadding: const EdgeInsets.symmetric(vertical: 12),
                  ),
                  style: AppText.work(size: 14.5, color: AppColors.ink),
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }

}
