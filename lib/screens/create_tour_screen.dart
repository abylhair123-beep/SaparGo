import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';
import '../services/api_service.dart';
import '../services/locale_service.dart';
import '../theme/app_colors.dart';
import '../theme/app_text_styles.dart';
import '../widgets/primary_button.dart';

/// Экран создания тура для турагентства.
///
/// Полный путь: вход агентства → выбор фото → загрузка файла на бэкенд →
/// создание тура с полученным photoUrl. После успеха возвращает true, чтобы
/// каталог обновился и показал новый тур с фото.
class CreateTourScreen extends StatefulWidget {
  const CreateTourScreen({super.key});

  @override
  State<CreateTourScreen> createState() => _CreateTourScreenState();
}

class _CreateTourScreenState extends State<CreateTourScreen> {
  final _formKey = GlobalKey<FormState>();

  // Данные агентства (в отладке предзаполнены демо-агентством из сидов)
  final _emailCtrl = TextEditingController(text: kReleaseMode ? '' : 'turan@sapar.kz');
  final _passwordCtrl = TextEditingController(text: kReleaseMode ? '' : 'Agency123!');

  // Поля тура
  final _titleCtrl = TextEditingController();
  final _destinationCtrl = TextEditingController();
  final _nightsCtrl = TextEditingController(text: '7 ночей');
  final _datesCtrl = TextEditingController(text: 'вылет 15 нояб');
  final _mealCtrl = TextEditingController(text: 'завтраки');
  final _priceCtrl = TextEditingController();
  final _descriptionCtrl = TextEditingController();

  String _category = 'Пляжный отдых';
  static const _categories = [
    'Пляжный отдых',
    'Горы',
    'Визовые туры',
    'Санатории',
    'Круизы',
  ];

  Uint8List? _photoBytes;
  String? _photoName;
  bool _submitting = false;

  @override
  void dispose() {
    for (final c in [
      _emailCtrl,
      _passwordCtrl,
      _titleCtrl,
      _destinationCtrl,
      _nightsCtrl,
      _datesCtrl,
      _mealCtrl,
      _priceCtrl,
      _descriptionCtrl,
    ]) {
      c.dispose();
    }
    super.dispose();
  }

  Future<void> _pickPhoto() async {
    try {
      final picked = await ImagePicker().pickImage(
        source: ImageSource.gallery,
        maxWidth: 1600,
        imageQuality: 85,
      );
      if (picked == null) return;
      final bytes = await picked.readAsBytes();
      setState(() {
        _photoBytes = bytes;
        _photoName = picked.name;
      });
    } catch (e) {
      _showSnack('${LocaleService.tr('ct_pick_failed')}: $e');
    }
  }

  void _showSnack(String message) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(message)));
  }

  Future<void> _submit() async {
    if (!_formKey.currentState!.validate()) return;
    if (_photoBytes == null) {
      _showSnack(LocaleService.tr('ct_add_photo_required'));
      return;
    }

    setState(() => _submitting = true);
    try {
      // 1. Вход агентства -> токен
      final user = await ApiService.login(_emailCtrl.text.trim(), _passwordCtrl.text);
      final token = ApiService.token;
      if (user == null || token == null) {
        _showSnack(LocaleService.tr('ct_login_failed'));
        return;
      }
      // Публиковать туры может только аккаунт турфирмы (или администратор)
      if (user.role != 'agency' && user.role != 'admin') {
        _showSnack(LocaleService.tr('ct_not_agency'));
        return;
      }

      // 2. Загрузка фото -> URL
      final photoUrl = await ApiService.uploadImage(
        bytes: _photoBytes!,
        filename: _photoName ?? 'photo.jpg',
        token: token,
        folder: 'tours',
      );
      if (photoUrl == null) {
        _showSnack(ApiService.lastUploadError ?? LocaleService.tr('ct_upload_failed'));
        return;
      }

      // 3. Создание тура
      final tour = await ApiService.createTour(
        token: token,
        data: {
          'title': _titleCtrl.text.trim(),
          'destination': _destinationCtrl.text.trim(),
          'category': _category,
          'nights': _nightsCtrl.text.trim(),
          'dates': _datesCtrl.text.trim(),
          'meal': _mealCtrl.text.trim(),
          'departureCity': 'Алматы',
          'priceFrom': int.tryParse(_priceCtrl.text.trim()) ?? 0,
          'photoUrl': photoUrl,
          'photoUrls': [photoUrl],
          'description': _descriptionCtrl.text.trim(),
          'included': <String>[],
        },
      );

      if (tour == null) {
        _showSnack(LocaleService.tr('ct_create_failed'));
        return;
      }

      if (mounted) {
        _showSnack('${LocaleService.tr('ct_created_pre')}${tour.title}${LocaleService.tr('ct_created_post')}');
        Navigator.of(context).pop(true);
      }
    } finally {
      if (mounted) setState(() => _submitting = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppColors.bg,
      appBar: AppBar(
        backgroundColor: Colors.white,
        elevation: 0,
        foregroundColor: AppColors.ink,
        title: Text(LocaleService.tr('ct_title'), style: AppText.h4),
      ),
      body: SafeArea(
        child: Form(
          key: _formKey,
          child: ListView(
            padding: const EdgeInsets.fromLTRB(20, 16, 20, 32),
            children: [
              // Фото
              _photoPicker(),
              const SizedBox(height: 20),

              _label(LocaleService.tr('ct_f_title')),
              _field(_titleCtrl, hint: LocaleService.tr('ct_hint_title')),
              _label(LocaleService.tr('ct_f_dest')),
              _field(_destinationCtrl, hint: LocaleService.tr('ct_hint_dest')),
              _label(LocaleService.tr('ct_f_category')),
              _categoryDropdown(),
              _label(LocaleService.tr('ct_f_nights')),
              _field(_nightsCtrl, hint: LocaleService.tr('ct_hint_nights')),
              _label(LocaleService.tr('ct_f_dates')),
              _field(_datesCtrl, hint: LocaleService.tr('ct_hint_dates')),
              _label(LocaleService.tr('ct_f_meal')),
              _field(_mealCtrl, hint: LocaleService.tr('ct_hint_meal')),
              _label(LocaleService.tr('ct_f_price')),
              _field(_priceCtrl, hint: LocaleService.tr('ct_hint_price'), keyboard: TextInputType.number),
              _label(LocaleService.tr('ct_f_desc')),
              _field(_descriptionCtrl, hint: LocaleService.tr('ct_hint_desc'), maxLines: 3),

              const SizedBox(height: 20),
              _agencySection(),
              const SizedBox(height: 24),

              _submitting
                  ? const Center(child: CircularProgressIndicator(color: AppColors.teal))
                  : PrimaryButton(
                      label: LocaleService.tr('ct_publish'),
                      variant: ButtonVariant.teal,
                      onPressed: _submit,
                    ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _photoPicker() {
    return GestureDetector(
      onTap: _submitting ? null : _pickPhoto,
      child: Container(
        height: 180,
        decoration: BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.circular(16),
          border: Border.all(color: AppColors.border, width: 1.4),
        ),
        clipBehavior: Clip.antiAlias,
        child: _photoBytes != null
            ? Stack(
                fit: StackFit.expand,
                children: [
                  Image.memory(_photoBytes!, fit: BoxFit.cover),
                  Positioned(
                    right: 10,
                    bottom: 10,
                    child: Container(
                      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
                      decoration: BoxDecoration(
                        color: AppColors.ink.withValues(alpha: 0.55),
                        borderRadius: BorderRadius.circular(999),
                      ),
                      child: Text(
                        LocaleService.tr('ct_change_photo'),
                        style: AppText.work(size: 12, weight: FontWeight.w600, color: Colors.white),
                      ),
                    ),
                  ),
                ],
              )
            : Column(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  const Icon(Icons.add_photo_alternate_outlined, size: 40, color: AppColors.teal),
                  const SizedBox(height: 8),
                  Text(LocaleService.tr('ct_add_photo'), style: AppText.work(size: 14, color: AppColors.muted)),
                ],
              ),
      ),
    );
  }

  Widget _agencySection() {
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: AppColors.border),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(LocaleService.tr('ct_agency_data'), style: AppText.work(size: 13, weight: FontWeight.w600)),
          const SizedBox(height: 4),
          Text(
            LocaleService.tr('ct_agency_hint'),
            style: AppText.caption,
          ),
          const SizedBox(height: 10),
          _field(_emailCtrl, hint: LocaleService.tr('ct_email_hint'), keyboard: TextInputType.emailAddress),
          const SizedBox(height: 8),
          _field(_passwordCtrl, hint: LocaleService.tr('ct_password_hint'), obscure: true),
        ],
      ),
    );
  }

  Widget _categoryDropdown() {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 14),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: AppColors.border, width: 1.4),
      ),
      child: DropdownButtonHideUnderline(
        child: DropdownButton<String>(
          value: _category,
          isExpanded: true,
          items: _categories
              .map((c) => DropdownMenuItem(value: c, child: Text(LocaleService.categoryLabel(c), style: AppText.work(size: 14.5))))
              .toList(),
          onChanged: _submitting ? null : (v) => setState(() => _category = v ?? _category),
        ),
      ),
    );
  }

  Widget _label(String text) => Padding(
        padding: const EdgeInsets.fromLTRB(2, 14, 0, 6),
        child: Text(text, style: AppText.work(size: 13, weight: FontWeight.w600, color: AppColors.ink)),
      );

  Widget _field(
    TextEditingController controller, {
    String? hint,
    TextInputType? keyboard,
    bool obscure = false,
    int maxLines = 1,
  }) {
    return TextFormField(
      controller: controller,
      keyboardType: keyboard,
      obscureText: obscure,
      maxLines: maxLines,
      style: AppText.work(size: 14.5, color: AppColors.ink),
      validator: (v) => (v == null || v.trim().isEmpty) ? LocaleService.tr('ct_fill_field') : null,
      decoration: InputDecoration(
        hintText: hint,
        hintStyle: AppText.work(size: 14, color: AppColors.mutedLight),
        filled: true,
        fillColor: Colors.white,
        contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(12),
          borderSide: const BorderSide(color: AppColors.border, width: 1.4),
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(12),
          borderSide: const BorderSide(color: AppColors.teal, width: 1.6),
        ),
        errorBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(12),
          borderSide: const BorderSide(color: AppColors.coral, width: 1.4),
        ),
      ),
    );
  }
}
