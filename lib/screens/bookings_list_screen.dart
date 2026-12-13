import 'package:flutter/material.dart';
import '../models/booking.dart';
import '../services/api_service.dart';
import '../services/locale_service.dart';
import '../theme/app_colors.dart';
import '../theme/app_text_styles.dart';
import '../widgets/auth_guard.dart';
import '../widgets/booking_documents.dart';
import '../widgets/kaspi_qr_sheet.dart';

class BookingsListScreen extends StatefulWidget {
  const BookingsListScreen({super.key});

  @override
  State<BookingsListScreen> createState() => _BookingsListScreenState();
}

class _BookingsListScreenState extends State<BookingsListScreen> {
  List<BookingResult> _bookings = [];
  bool _isLoading = true;

  @override
  void initState() {
    super.initState();
    // Вошёл/вышел, пока открыт раздел, — перезагружаем список.
    ApiService.userNotifier.addListener(_onUserChanged);
    _loadBookings();
  }

  @override
  void dispose() {
    ApiService.userNotifier.removeListener(_onUserChanged);
    super.dispose();
  }

  void _onUserChanged() {
    if (mounted) _loadBookings();
  }

  Future<void> _loadBookings() async {
    if (!ApiService.isLoggedIn) {
      // Гостю брони не запрашиваем — показываем приглашение войти.
      setState(() {
        _bookings = [];
        _isLoading = false;
      });
      return;
    }
    setState(() => _isLoading = true);
    try {
      final list = await ApiService.getMyBookings();
      if (mounted) {
        setState(() {
          _bookings = list;
          _isLoading = false;
        });
      }
    } catch (_) {
      if (mounted) setState(() => _isLoading = false);
    }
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

  bool _paying = false;

  /// Оплатить бронь, которая ждёт оплаты (например, окно Kaspi закрыли или оплата не прошла).
  Future<void> _payBooking(BookingResult b) async {
    if (_paying) return;
    setState(() => _paying = true);
    final messenger = ScaffoldMessenger.of(context);
    final payment = await ApiService.initiatePayment(
      bookingId: b.id,
      paymentMethod: b.paymentMethod,
      customerPhone: b.customerPhone,
      customerEmail: b.customerEmail,
      customerName: b.customerName,
    );
    if (!mounted) return;
    setState(() => _paying = false);
    if (payment == null) {
      messenger.showSnackBar(
        SnackBar(
            content: Text(ApiService.lastPaymentError ??
                LocaleService.tr('payment_failed_kaspi'))),
      );
      _loadBookings(); // бронь могла уже оплатиться
      return;
    }
    await KaspiQrSheet.show(
      context: context,
      payment: payment,
      onPaymentSuccess: () {
        messenger.showSnackBar(
            SnackBar(content: Text(LocaleService.tr('booking_paid_ok'))));
      },
    );
    if (mounted) _loadBookings();
  }

  void _showReviewDialog(String tourId) {
    double selectedRating = 5.0;
    final commentController = TextEditingController();

    showDialog(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDialogState) {
          return AlertDialog(
            shape:
                RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
            title: Text(LocaleService.tr('leave_review'),
                style: AppText.h3.copyWith(fontSize: 18)),
            content: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Row(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: List.generate(5, (index) {
                    final star = index + 1;
                    return IconButton(
                      icon: Icon(
                        star <= selectedRating
                            ? Icons.star_rounded
                            : Icons.star_border_rounded,
                        color: const Color(0xFFF39C12),
                        size: 32,
                      ),
                      onPressed: () {
                        setDialogState(() => selectedRating = star.toDouble());
                      },
                    );
                  }),
                ),
                const SizedBox(height: 12),
                TextField(
                  controller: commentController,
                  maxLines: 3,
                  decoration: InputDecoration(
                    hintText: LocaleService.tr('review_hint'),
                    hintStyle:
                        AppText.work(size: 13, color: AppColors.mutedLight),
                    border: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(12),
                      borderSide: const BorderSide(color: AppColors.border),
                    ),
                  ),
                ),
              ],
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.of(ctx).pop(),
                child: Text(LocaleService.tr('cancel'),
                    style: AppText.work(color: AppColors.muted)),
              ),
              ElevatedButton(
                style: ElevatedButton.styleFrom(
                  backgroundColor: AppColors.teal,
                  shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(10)),
                ),
                onPressed: () async {
                  final messenger = ScaffoldMessenger.of(context);
                  if (commentController.text.trim().isEmpty) {
                    messenger.showSnackBar(
                      const SnackBar(
                          content: Text('Напишите пару слов о туре')),
                    );
                    return;
                  }
                  final error = await ApiService.addReview(
                    tourId: tourId,
                    rating: selectedRating,
                    comment: commentController.text,
                  );
                  if (ctx.mounted) Navigator.of(ctx).pop();
                  messenger.showSnackBar(
                    SnackBar(
                      content: Text(error ?? LocaleService.tr('review_thanks')),
                      backgroundColor:
                          error == null ? null : Colors.red.shade700,
                    ),
                  );
                },
                child: Text(LocaleService.tr('send'),
                    style: const TextStyle(color: Colors.white)),
              ),
            ],
          );
        },
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppColors.bg,
      appBar: AppBar(
        backgroundColor: Colors.transparent,
        elevation: 0,
        title: Text(LocaleService.tr('bookings_title'),
            style: AppText.h3.copyWith(fontSize: 18)),
        centerTitle: true,
      ),
      body: SafeArea(
        child: !ApiService.isLoggedIn
            ? GuestGateView(
                title: LocaleService.tr('gate_bookings_title'),
                description: LocaleService.tr('gate_bookings_desc'),
                icon: Icons.luggage_outlined,
              )
            : RefreshIndicator(
                onRefresh: _loadBookings,
                color: AppColors.teal,
                child: _isLoading
                    ? const Center(
                        child: CircularProgressIndicator(color: AppColors.teal))
                    : _bookings.isEmpty
                        ? _emptyView()
                        : ListView.separated(
                            padding: const EdgeInsets.symmetric(
                                horizontal: 20, vertical: 12),
                            itemCount: _bookings.length,
                            separatorBuilder: (_, __) =>
                                const SizedBox(height: 14),
                            itemBuilder: (context, index) {
                              final b = _bookings[index];
                              return _bookingCard(b);
                            },
                          ),
              ),
      ),
    );
  }

  Widget _emptyView() {
    return ListView(
      children: [
        SizedBox(height: MediaQuery.of(context).size.height * 0.2),
        Center(
          child: Column(
            children: [
              Container(
                width: 80,
                height: 80,
                decoration: BoxDecoration(
                  color: AppColors.teal.withValues(alpha: 0.1),
                  shape: BoxShape.circle,
                ),
                child: const Icon(Icons.flight_outlined,
                    size: 40, color: AppColors.teal),
              ),
              const SizedBox(height: 16),
              Text(
                LocaleService.tr('bookings_empty_title'),
                style: AppText.h3.copyWith(fontSize: 17),
              ),
              const SizedBox(height: 6),
              Text(
                LocaleService.tr('bookings_empty_desc'),
                textAlign: TextAlign.center,
                style: AppText.work(size: 13, color: AppColors.muted),
              ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _bookingCard(BookingResult b) {
    final isPaid = b.isPaid;
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: AppColors.border),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Row(
                children: [
                  const Icon(Icons.receipt_long_rounded,
                      size: 18, color: AppColors.teal),
                  const SizedBox(width: 6),
                  Text(
                    b.id,
                    style: AppText.sora(
                        size: 14,
                        weight: FontWeight.w700,
                        color: AppColors.ink),
                  ),
                ],
              ),
              Container(
                padding:
                    const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                decoration: BoxDecoration(
                  color: isPaid
                      ? const Color(0xFFE8F5E9)
                      : (b.isCancelled
                          ? const Color(0xFFF1F5F9)
                          : const Color(0xFFFFF3E0)),
                  borderRadius: BorderRadius.circular(8),
                ),
                child: Text(
                  isPaid
                      ? LocaleService.tr('status_paid')
                      : (b.isCancelled
                          ? LocaleService.tr('status_cancelled_booking')
                          : LocaleService.tr('status_pending')),
                  style: AppText.work(
                    size: 11.5,
                    weight: FontWeight.w600,
                    color: isPaid
                        ? const Color(0xFF2E7D32)
                        : (b.isCancelled
                            ? AppColors.muted
                            : const Color(0xFFE65100)),
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          Text(
            b.tourTitle ?? b.tourId.replaceAll('-', ' ').toUpperCase(),
            style: AppText.sora(
                size: 15, weight: FontWeight.w600, color: AppColors.ink),
          ),
          if ((b.tourDates ?? '').isNotEmpty ||
              (b.agencyName ?? '').isNotEmpty) ...[
            const SizedBox(height: 2),
            Text(
              [b.tourDates, b.agencyName]
                  .where((v) => v != null && v.isNotEmpty)
                  .join(' · '),
              style: AppText.work(size: 12.5, color: AppColors.muted),
            ),
          ],
          const SizedBox(height: 6),
          Row(
            children: [
              const Icon(Icons.people_outline_rounded,
                  size: 16, color: AppColors.muted),
              const SizedBox(width: 4),
              Text(
                '${b.guestsCount} ${LocaleService.tr('guests_suffix')}',
                style: AppText.work(size: 13, color: AppColors.muted),
              ),
              const SizedBox(width: 14),
              const Icon(Icons.payment_rounded,
                  size: 16, color: AppColors.muted),
              const SizedBox(width: 4),
              Text(
                b.paymentMethod,
                style: AppText.work(size: 13, color: AppColors.muted),
              ),
            ],
          ),
          const Divider(height: 22, color: AppColors.border),
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(LocaleService.tr('total_sum'),
                      style: AppText.work(
                          size: 11.5, color: AppColors.mutedLight)),
                  Text(
                    _fmt(b.totalPrice),
                    style: AppText.sora(
                        size: 16,
                        weight: FontWeight.w700,
                        color: AppColors.teal),
                  ),
                ],
              ),
              if (b.awaitsPayment)
                ElevatedButton.icon(
                  onPressed: _paying ? null : () => _payBooking(b),
                  icon: const Icon(Icons.qr_code_2_rounded,
                      size: 16, color: Colors.white),
                  label: Text(LocaleService.tr('pay_now'),
                      style:
                          const TextStyle(color: Colors.white, fontSize: 12)),
                  style: ElevatedButton.styleFrom(
                    backgroundColor: AppColors.teal,
                    shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(10)),
                    padding:
                        const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                  ),
                ),
              if (isPaid)
                OutlinedButton.icon(
                  onPressed: () => _showReviewDialog(b.tourId),
                  icon: const Icon(Icons.star_outline_rounded,
                      size: 16, color: AppColors.teal),
                  label: Text(LocaleService.tr('leave_review'),
                      style:
                          const TextStyle(color: AppColors.teal, fontSize: 12)),
                  style: OutlinedButton.styleFrom(
                    side: const BorderSide(color: AppColors.teal),
                    shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(10)),
                    padding:
                        const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                  ),
                ),
            ],
          ),
          // Билеты, которые турфирма выдала после оплаты
          BookingDocumentsSection(booking: b),
        ],
      ),
    );
  }
}
