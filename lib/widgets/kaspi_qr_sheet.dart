import 'dart:async';

import 'package:flutter/material.dart';
import 'package:qr_flutter/qr_flutter.dart';
import 'package:url_launcher/url_launcher.dart';
import '../services/api_service.dart';
import '../theme/app_colors.dart';
import '../theme/app_text_styles.dart';
import '../widgets/primary_button.dart';

class KaspiQrSheet extends StatefulWidget {
  const KaspiQrSheet({
    super.key,
    required this.payment,
    required this.onPaymentSuccess,
  });

  final PaymentResponseData payment;
  final VoidCallback onPaymentSuccess;

  static Future<void> show({
    required BuildContext context,
    required PaymentResponseData payment,
    required VoidCallback onPaymentSuccess,
  }) {
    return showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      // Закрыть можно только кнопкой «Отменить»: тогда платёж отменяется и в xPayment
      isDismissible: false,
      enableDrag: false,
      backgroundColor: Colors.transparent,
      builder: (_) => KaspiQrSheet(
        payment: payment,
        onPaymentSuccess: onPaymentSuccess,
      ),
    );
  }

  @override
  State<KaspiQrSheet> createState() => _KaspiQrSheetState();
}

class _KaspiQrSheetState extends State<KaspiQrSheet> {
  bool _isConfirming = false;
  bool _done = false;
  Timer? _pollTimer;

  @override
  void initState() {
    super.initState();
    // Пока окно открыто, раз в 4 секунды спрашиваем сервер, поступила ли оплата
    _pollTimer = Timer.periodic(const Duration(seconds: 4), (_) => _check(silent: true));
  }

  @override
  void dispose() {
    _pollTimer?.cancel();
    super.dispose();
  }

  String _fmt(int v) {
    final s = v.toString();
    final b = StringBuffer();
    for (var i = 0; i < s.length; i++) {
      if (i > 0 && (s.length - i) % 3 == 0) b.write(' ');
      b.write(s[i]);
    }
    return '${b.toString()} ₸';
  }

  Future<void> _check({bool silent = false}) async {
    if (_done || (_isConfirming && silent)) return;
    if (!silent) setState(() => _isConfirming = true);
    try {
      final status = await ApiService.confirmPayment(widget.payment.paymentId);
      if (!mounted || _done) return;
      if (status == 'success') {
        _done = true;
        _pollTimer?.cancel();
        Navigator.of(context).pop();
        widget.onPaymentSuccess();
        return;
      }
      if (!silent) {
        final text = status == 'failed'
            ? 'Оплата отменена или не прошла. Попробуйте ещё раз.'
            : status == null
                ? 'Нет связи с сервером. Проверьте интернет и нажмите ещё раз.'
                : 'Оплата ещё не поступила. Если вы уже оплатили, подождите несколько секунд.';
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(text)));
      }
    } finally {
      if (mounted && !silent) {
        setState(() => _isConfirming = false);
      }
    }
  }

  Future<void> _handleConfirm() => _check();

  Future<void> _cancel() async {
    _pollTimer?.cancel();
    final navigator = Navigator.of(context);
    final status = await ApiService.cancelPayment(widget.payment.paymentId);
    if (!mounted || _done) return;
    // Если клиент всё-таки успел оплатить — засчитываем оплату
    if (status == 'success') {
      _done = true;
      navigator.pop();
      widget.onPaymentSuccess();
      return;
    }
    navigator.pop();
  }

  /// Счёт на номер телефона (без QR): клиент подтверждает его в приложении Kaspi.
  bool get _isInvoice => widget.payment.qrCodeData == null || widget.payment.qrCodeData!.isEmpty;

  Future<void> _openKaspi() async {
    final link = widget.payment.deeplinkUrl ?? widget.payment.paymentUrl;
    if (link == null || link.isEmpty) return;
    final uri = Uri.tryParse(link);
    if (uri == null) return;
    await launchUrl(uri, mode: LaunchMode.externalApplication);
  }

  @override
  Widget build(BuildContext context) {
    final qrData = widget.payment.qrCodeData ?? '';

    return Container(
      decoration: const BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.vertical(top: Radius.circular(28)),
      ),
      padding: EdgeInsets.fromLTRB(
        24,
        16,
        24,
        MediaQuery.of(context).viewInsets.bottom + 24,
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(
            width: 44,
            height: 4,
            decoration: BoxDecoration(
              color: AppColors.border,
              borderRadius: BorderRadius.circular(2),
            ),
          ),
          const SizedBox(height: 18),
          Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                decoration: BoxDecoration(
                  color: const Color(0xFFF14635),
                  borderRadius: BorderRadius.circular(8),
                ),
                child: const Text(
                  'Kaspi Pay',
                  style: TextStyle(
                    color: Colors.white,
                    fontWeight: FontWeight.bold,
                    fontSize: 14,
                  ),
                ),
              ),
              const SizedBox(width: 8),
              Text(
                _isInvoice ? 'Счёт отправлен в Kaspi' : 'Оплата по QR',
                style: AppText.h3.copyWith(fontSize: 18),
              ),
            ],
          ),
          const SizedBox(height: 8),
          Text(
            _isInvoice
                ? 'Откройте приложение Kaspi.kz: счёт придёт в уведомления\nи в раздел «Платежи». Подтвердите оплату там.'
                : 'Отсканируйте QR-код в приложении Kaspi.kz\nили откройте ссылку на этом телефоне',
            textAlign: TextAlign.center,
            style: AppText.work(size: 13, color: AppColors.muted),
          ),
          const SizedBox(height: 20),
          if (_isInvoice)
            const Icon(Icons.mark_email_unread_outlined, size: 72, color: Color(0xFFF14635))
          else
          Container(
            padding: const EdgeInsets.all(16),
            decoration: BoxDecoration(
              color: Colors.white,
              borderRadius: BorderRadius.circular(20),
              border: Border.all(color: const Color(0xFFF14635), width: 2),
              boxShadow: [
                BoxShadow(
                  color: const Color(0xFFF14635).withValues(alpha: 0.08),
                  blurRadius: 20,
                  offset: const Offset(0, 8),
                ),
              ],
            ),
            child: QrImageView(
              data: qrData,
              version: QrVersions.auto,
              size: 200.0,
              eyeStyle: const QrEyeStyle(
                eyeShape: QrEyeShape.square,
                color: Color(0xFFF14635),
              ),
              dataModuleStyle: const QrDataModuleStyle(
                dataModuleShape: QrDataModuleShape.square,
                color: AppColors.ink,
              ),
            ),
          ),
          const SizedBox(height: 16),
          Text(
            'К оплате',
            style: AppText.work(size: 13, color: AppColors.muted),
          ),
          const SizedBox(height: 4),
          Text(
            _fmt(widget.payment.amount),
            style: AppText.sora(size: 24, weight: FontWeight.w700, color: AppColors.ink),
          ),
          const SizedBox(height: 6),
          Text(
            'Заказ № ${widget.payment.bookingId}',
            style: AppText.work(size: 12, color: AppColors.mutedLight),
          ),
          const SizedBox(height: 16),
          if ((widget.payment.deeplinkUrl ?? widget.payment.paymentUrl) != null)
            TextButton(
              onPressed: _openKaspi,
              child: Text(
                'Открыть Kaspi.kz на этом телефоне',
                style: AppText.work(size: 14, color: const Color(0xFFF14635)),
              ),
            ),
          const SizedBox(height: 8),
          Text(
            'Ждём подтверждения оплаты от Kaspi. Окно закроется само, как только деньги поступят.',
            textAlign: TextAlign.center,
            style: AppText.work(size: 12, color: AppColors.muted),
          ),
          const SizedBox(height: 8),
          PrimaryButton(
            title: _isConfirming ? 'Проверка оплаты...' : 'Проверить оплату',
            isLoading: _isConfirming,
            onTap: _handleConfirm,
          ),
          const SizedBox(height: 8),
          TextButton(
            onPressed: _cancel,
            child: Text(
              'Отменить',
              style: AppText.work(size: 14, color: AppColors.muted),
            ),
          ),
        ],
      ),
    );
  }
}
