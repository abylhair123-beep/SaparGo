import 'package:flutter/material.dart';
import '../services/api_service.dart';
import '../theme/app_colors.dart';
import '../theme/app_text_styles.dart';
import 'legal_docs_screen.dart';

/// Способы оплаты. Оплата принимается только через Kaspi Pay (xPayment):
/// при бронировании клиент получает QR-код / ссылку на оплату в приложении Kaspi.
/// Сохранённые карты и другие шлюзы убраны — это были демо-заглушки.
class PaymentMethodsScreen extends StatefulWidget {
  const PaymentMethodsScreen({super.key});

  @override
  State<PaymentMethodsScreen> createState() => _PaymentMethodsScreenState();
}

class _PaymentMethodsScreenState extends State<PaymentMethodsScreen> {
  Map<String, dynamic>? _xpayment;
  bool _isLoading = true;

  @override
  void initState() {
    super.initState();
    _loadStatus();
  }

  Future<void> _loadStatus() async {
    final status = await ApiService.getPaymentConfigStatus();
    if (!mounted) return;
    setState(() {
      _xpayment = status?['xpayment'] as Map<String, dynamic>?;
      _isLoading = false;
    });
  }

  @override
  Widget build(BuildContext context) {
    final available = _xpayment != null &&
        _xpayment!['isConfigured'] == true &&
        _xpayment!['configProblem'] == null;
    return Scaffold(
      backgroundColor: AppColors.bg,
      appBar: AppBar(
        backgroundColor: Colors.white,
        elevation: 0,
        surfaceTintColor: Colors.transparent,
        title: Text('Способы оплаты', style: AppText.sora(size: 18, weight: FontWeight.w700, color: AppColors.ink)),
        leading: IconButton(
          icon: const Icon(Icons.arrow_back_ios_new_rounded, color: AppColors.ink, size: 20),
          onPressed: () => Navigator.of(context).pop(),
        ),
      ),
      body: _isLoading
          ? const Center(child: CircularProgressIndicator(color: AppColors.teal))
          : ListView(
              padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 20),
              children: [
                Container(
                  padding: const EdgeInsets.all(16),
                  decoration: BoxDecoration(
                    color: Colors.white,
                    borderRadius: BorderRadius.circular(16),
                    border: Border.all(color: AppColors.teal, width: 1.5),
                  ),
                  child: Row(
                    children: [
                      Container(
                        width: 44,
                        height: 44,
                        alignment: Alignment.center,
                        decoration: BoxDecoration(
                          color: const Color(0xFFF14635),
                          borderRadius: BorderRadius.circular(12),
                        ),
                        child: const Text(
                          'K',
                          style: TextStyle(color: Colors.white, fontSize: 20, fontWeight: FontWeight.bold),
                        ),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text('Kaspi Pay', style: AppText.sora(size: 15, weight: FontWeight.w700)),
                            const SizedBox(height: 4),
                            Text(
                              'При бронировании вы получите QR-код или ссылку и оплатите тур в приложении Kaspi.kz.',
                              style: AppText.work(size: 12, color: AppColors.muted).copyWith(height: 1.4),
                            ),
                            const SizedBox(height: 6),
                            Text(
                              available ? 'Доступно' : 'Временно недоступно',
                              style: AppText.work(
                                size: 12,
                                weight: FontWeight.w600,
                                color: available ? AppColors.teal : const Color(0xFFDC2626),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 24),

                // Юридическая информация и комплаенс
                Text('Юридическая информация для банков и клиентов', style: AppText.sora(size: 14, weight: FontWeight.w700)),
                const SizedBox(height: 10),
                _legalButton(
                  title: 'Публичная оферта и договор туруслуг',
                  subtitle: 'Соответствие Закону РК № 211-II «О туристской деятельности»',
                  icon: Icons.description_outlined,
                  onTap: () => Navigator.of(context).push(
                    MaterialPageRoute(builder: (_) => const LegalDocsScreen(initialDoc: LegalDocType.offer)),
                  ),
                ),
                const SizedBox(height: 8),
                _legalButton(
                  title: 'Политика возврата и аннуляции броней',
                  subtitle: 'Регламент возврата средств на Kaspi',
                  icon: Icons.assignment_return_outlined,
                  onTap: () => Navigator.of(context).push(
                    MaterialPageRoute(builder: (_) => const LegalDocsScreen(initialDoc: LegalDocType.refund)),
                  ),
                ),
                const SizedBox(height: 8),
                _legalButton(
                  title: 'Политика конфиденциальности и защита ПДН',
                  subtitle: 'Закон РК № 94-V «О персональных данных и их защите»',
                  icon: Icons.privacy_tip_outlined,
                  onTap: () => Navigator.of(context).push(
                    MaterialPageRoute(builder: (_) => const LegalDocsScreen(initialDoc: LegalDocType.privacy)),
                  ),
                ),
                const SizedBox(height: 8),
                _legalButton(
                  title: 'Правила авиаперевозок, багаж & Туркод',
                  subtitle: 'Приказ МИИР РК № 540 и Система гарантирования прав «Туристік Қамқор»',
                  icon: Icons.flight_takeoff_rounded,
                  onTap: () => Navigator.of(context).push(
                    MaterialPageRoute(builder: (_) => const LegalDocsScreen(initialDoc: LegalDocType.aviation)),
                  ),
                ),
                const SizedBox(height: 24),
              ],
            ),
    );
  }

  Widget _legalButton({
    required String title,
    required String subtitle,
    required IconData icon,
    required VoidCallback onTap,
  }) {
    return Container(
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: AppColors.border),
      ),
      child: Material(
        color: Colors.white,
        borderRadius: BorderRadius.circular(14),
        child: ListTile(
          onTap: onTap,
          contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 2),
          leading: Container(
            width: 38,
            height: 38,
            decoration: BoxDecoration(
              color: AppColors.teal.withValues(alpha: 0.1),
              borderRadius: BorderRadius.circular(10),
            ),
            child: Icon(icon, color: AppColors.teal, size: 20),
          ),
          title: Text(title, style: AppText.sora(size: 13, weight: FontWeight.w600)),
          subtitle: Text(subtitle, style: AppText.work(size: 11, color: AppColors.muted)),
          trailing: const Icon(Icons.arrow_forward_ios_rounded, color: AppColors.muted, size: 14),
        ),
      ),
    );
   }
}
