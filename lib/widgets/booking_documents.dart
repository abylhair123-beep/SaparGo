import 'dart:typed_data';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';

import '../models/booking.dart';
import '../services/api_service.dart';
import '../services/locale_service.dart';
import '../theme/app_colors.dart';
import '../theme/app_text_styles.dart';
import 'primary_button.dart';

const List<String> kBookingDocumentKinds = [
  'air_ticket',
  'train_ticket',
  'voucher',
  'insurance',
  'visa',
  'other',
];

String bookingDocumentKindLabel(String kind) =>
    LocaleService.tr(kBookingDocumentKinds.contains(kind) ? 'doc_kind_$kind' : 'doc_kind_other');

IconData bookingDocumentKindIcon(String kind) {
  switch (kind) {
    case 'air_ticket':
      return Icons.flight_takeoff_rounded;
    case 'train_ticket':
      return Icons.train_rounded;
    case 'voucher':
      return Icons.hotel_rounded;
    case 'insurance':
      return Icons.health_and_safety_outlined;
    case 'visa':
      return Icons.badge_outlined;
    default:
      return Icons.description_outlined;
  }
}

Future<void> openBookingDocument(BuildContext context, BookingDocument doc) async {
  final messenger = ScaffoldMessenger.of(context);
  final uri = doc.hasFile ? Uri.tryParse(doc.fileUrl!) : null;
  if (uri != null && await launchUrl(uri, webOnlyWindowName: '_blank')) return;
  messenger.showSnackBar(SnackBar(
    content: Text(doc.ticketNumber != null
        ? '${LocaleService.tr('doc_ticket_number')}: ${doc.ticketNumber}'
        : bookingDocumentKindLabel(doc.kind)),
  ));
}

/// Строка документа: тип, описание, пассажир, номер; кнопка «Открыть» и (для турфирмы) «Удалить».
class BookingDocumentTile extends StatelessWidget {
  const BookingDocumentTile({super.key, required this.document, this.onDelete});

  final BookingDocument document;
  final VoidCallback? onDelete;

  @override
  Widget build(BuildContext context) {
    final d = document;
    final details = [
      if (d.title != null && d.title!.isNotEmpty) d.title!,
      if (d.passengerName != null && d.passengerName!.isNotEmpty) d.passengerName!,
      if (d.ticketNumber != null && d.ticketNumber!.isNotEmpty) '№ ${d.ticketNumber}',
    ].join(' · ');
    return Container(
      margin: const EdgeInsets.only(bottom: 8),
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
      decoration: BoxDecoration(
        color: const Color(0xFFF4FAF9),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: AppColors.border),
      ),
      child: Row(
        children: [
          Icon(bookingDocumentKindIcon(d.kind), size: 20, color: AppColors.teal),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(bookingDocumentKindLabel(d.kind), style: AppText.sora(size: 13, weight: FontWeight.w600)),
                if (details.isNotEmpty)
                  Text(details, style: AppText.work(size: 12, color: AppColors.muted)),
              ],
            ),
          ),
          TextButton(
            onPressed: () => openBookingDocument(context, d),
            child: Text(LocaleService.tr('doc_open'), style: const TextStyle(color: AppColors.teal, fontSize: 12.5)),
          ),
          if (onDelete != null)
            IconButton(
              tooltip: LocaleService.tr('doc_delete'),
              onPressed: onDelete,
              icon: const Icon(Icons.delete_outline_rounded, size: 20, color: Colors.redAccent),
            ),
        ],
      ),
    );
  }
}

/// Блок «Билеты и документы» в брони клиента.
class BookingDocumentsSection extends StatelessWidget {
  const BookingDocumentsSection({super.key, required this.booking});

  final Booking booking;

  @override
  Widget build(BuildContext context) {
    if (booking.documents.isEmpty && !booking.isPaid) return const SizedBox.shrink();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const SizedBox(height: 12),
        Text(LocaleService.tr('doc_my_tickets'), style: AppText.sora(size: 13.5, weight: FontWeight.w700)),
        const SizedBox(height: 8),
        if (booking.documents.isEmpty)
          Text(LocaleService.tr('doc_waiting'), style: AppText.work(size: 12.5, color: AppColors.muted))
        else
          for (final d in booking.documents) BookingDocumentTile(document: d),
      ],
    );
  }
}

/// Окно турфирмы: выдать клиенту билеты по оплаченной брони и посмотреть уже выданные.
Future<void> showIssueTicketsSheet(
  BuildContext context,
  Booking booking, {
  required ValueChanged<Booking> onChanged,
}) {
  return showModalBottomSheet(
    context: context,
    isScrollControlled: true,
    backgroundColor: Colors.transparent,
    builder: (_) => _IssueTicketsSheet(booking: booking, onChanged: onChanged),
  );
}

class _IssueTicketsSheet extends StatefulWidget {
  const _IssueTicketsSheet({required this.booking, required this.onChanged});

  final Booking booking;
  final ValueChanged<Booking> onChanged;

  @override
  State<_IssueTicketsSheet> createState() => _IssueTicketsSheetState();
}

class _IssueTicketsSheetState extends State<_IssueTicketsSheet> {
  late Booking _booking = widget.booking;
  String _kind = 'air_ticket';
  final _titleCtrl = TextEditingController();
  final _numberCtrl = TextEditingController();
  late final TextEditingController _passengerCtrl = TextEditingController(text: widget.booking.customerName);
  final _linkCtrl = TextEditingController();
  String? _fileName;
  Uint8List? _fileBytes;
  bool _notify = true;
  bool _busy = false;

  @override
  void dispose() {
    _titleCtrl.dispose();
    _numberCtrl.dispose();
    _passengerCtrl.dispose();
    _linkCtrl.dispose();
    super.dispose();
  }

  void _snack(String text, {bool error = false}) {
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(
      content: Text(text),
      backgroundColor: error ? Colors.redAccent : AppColors.teal,
    ));
  }

  Future<void> _pickFile() async {
    final files = await FilePicker.pickFiles(
      type: FileType.custom,
      allowedExtensions: const ['pdf', 'jpg', 'jpeg', 'png', 'webp'],
    );
    if (files.isEmpty) return;
    final bytes = await files.first.readAsBytes();
    if (!mounted) return;
    setState(() {
      _fileName = files.first.name;
      _fileBytes = bytes;
    });
  }

  Future<void> _submit() async {
    if (_fileBytes == null && _linkCtrl.text.trim().isEmpty && _numberCtrl.text.trim().isEmpty) {
      _snack(LocaleService.tr('doc_need_something'), error: true);
      return;
    }
    setState(() => _busy = true);
    final updated = await ApiService.addBookingDocument(
      bookingId: _booking.id,
      kind: _kind,
      title: _titleCtrl.text,
      ticketNumber: _numberCtrl.text,
      passengerName: _passengerCtrl.text,
      url: _linkCtrl.text,
      fileBytes: _fileBytes,
      fileName: _fileName,
      notifyCustomer: _notify,
    );
    if (!mounted) return;
    setState(() => _busy = false);
    if (updated == null) {
      _snack(ApiService.lastDocumentError ?? LocaleService.tr('doc_failed'), error: true);
      return;
    }
    setState(() {
      _booking = updated;
      _fileName = null;
      _fileBytes = null;
      _titleCtrl.clear();
      _numberCtrl.clear();
      _linkCtrl.clear();
    });
    widget.onChanged(updated);
    _snack(LocaleService.tr('doc_added'));
  }

  Future<void> _delete(BookingDocument doc) async {
    setState(() => _busy = true);
    final updated = await ApiService.deleteBookingDocument(_booking.id, doc.id);
    if (!mounted) return;
    setState(() => _busy = false);
    if (updated == null) {
      _snack(ApiService.lastDocumentError ?? LocaleService.tr('doc_failed'), error: true);
      return;
    }
    setState(() => _booking = updated);
    widget.onChanged(updated);
  }

  InputDecoration _dec(String label) =>
      InputDecoration(labelText: label, border: const OutlineInputBorder(), isDense: true);

  @override
  Widget build(BuildContext context) {
    final canIssue = _booking.isPaid;
    return Container(
      decoration: const BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      padding: EdgeInsets.fromLTRB(20, 16, 20, MediaQuery.of(context).viewInsets.bottom + 24),
      child: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Center(
              child: Container(
                width: 40,
                height: 4,
                decoration: BoxDecoration(color: AppColors.border, borderRadius: BorderRadius.circular(2)),
              ),
            ),
            const SizedBox(height: 14),
            Text(LocaleService.tr('doc_sheet_title'), style: AppText.sora(size: 17, weight: FontWeight.w700)),
            const SizedBox(height: 2),
            Text('${_booking.id} · ${_booking.customerName} · ${_booking.customerEmail}',
                style: AppText.work(size: 12.5, color: AppColors.muted)),
            const SizedBox(height: 12),
            if (_booking.documents.isNotEmpty) ...[
              Text(LocaleService.tr('doc_issued_list'), style: AppText.sora(size: 13, weight: FontWeight.w600)),
              const SizedBox(height: 6),
              for (final d in _booking.documents)
                BookingDocumentTile(document: d, onDelete: _busy ? null : () => _delete(d)),
              const SizedBox(height: 8),
            ],
            if (!canIssue)
              Text(LocaleService.tr('doc_only_paid'), style: AppText.work(size: 13, color: AppColors.coralDeep))
            else ...[
              Text(LocaleService.tr('doc_sheet_hint'), style: AppText.work(size: 12.5, color: AppColors.muted)),
              const SizedBox(height: 12),
              DropdownButtonFormField<String>(
                initialValue: _kind,
                decoration: _dec(LocaleService.tr('doc_kind')),
                items: [
                  for (final k in kBookingDocumentKinds)
                    DropdownMenuItem(value: k, child: Text(bookingDocumentKindLabel(k))),
                ],
                onChanged: (v) => setState(() => _kind = v ?? 'air_ticket'),
              ),
              const SizedBox(height: 10),
              TextField(controller: _passengerCtrl, decoration: _dec(LocaleService.tr('doc_passenger'))),
              const SizedBox(height: 10),
              TextField(controller: _numberCtrl, decoration: _dec(LocaleService.tr('doc_ticket_number'))),
              const SizedBox(height: 10),
              TextField(controller: _titleCtrl, decoration: _dec(LocaleService.tr('doc_title'))),
              const SizedBox(height: 10),
              OutlinedButton.icon(
                onPressed: _busy ? null : _pickFile,
                icon: const Icon(Icons.attach_file_rounded, size: 18, color: AppColors.teal),
                label: Text(
                  _fileName ?? LocaleService.tr('doc_pick_file'),
                  style: const TextStyle(color: AppColors.teal),
                  overflow: TextOverflow.ellipsis,
                ),
              ),
              const SizedBox(height: 10),
              TextField(
                controller: _linkCtrl,
                keyboardType: TextInputType.url,
                decoration: _dec(LocaleService.tr('doc_link')),
              ),
              CheckboxListTile(
                value: _notify,
                contentPadding: EdgeInsets.zero,
                controlAffinity: ListTileControlAffinity.leading,
                activeColor: AppColors.teal,
                title: Text(LocaleService.tr('doc_notify'), style: AppText.work(size: 13)),
                onChanged: (v) => setState(() => _notify = v ?? true),
              ),
              SizedBox(
                width: double.infinity,
                child: PrimaryButton(
                  title: LocaleService.tr('doc_add'),
                  isLoading: _busy,
                  onTap: _busy ? null : _submit,
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}
