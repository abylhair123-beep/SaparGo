import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:url_launcher/url_launcher.dart';
import '../services/locale_service.dart';
import '../theme/app_colors.dart';
import '../theme/app_text_styles.dart';
import '../config/company_info.dart';

class _ChatMessage {
  const _ChatMessage({
    required this.text,
    required this.isUser,
    required this.time,
  });

  final String text;
  final bool isUser;
  final String time;
}

class SupportCareScreen extends StatefulWidget {
  const SupportCareScreen({super.key});

  @override
  State<SupportCareScreen> createState() => _SupportCareScreenState();
}

class _SupportCareScreenState extends State<SupportCareScreen> with SingleTickerProviderStateMixin {
  late final TabController _tabCtrl;
  final TextEditingController _chatInputCtrl = TextEditingController();
  final ScrollController _chatScrollCtrl = ScrollController();

  final List<_ChatMessage> _messages = [];

  @override
  void initState() {
    super.initState();
    _tabCtrl = TabController(length: 2, vsync: this);
    _messages.add(_ChatMessage(
      text: LocaleService.tr('sup_greeting'),
      isUser: false,
      time: '12:00',
    ));
  }

  @override
  void dispose() {
    _tabCtrl.dispose();
    _chatInputCtrl.dispose();
    _chatScrollCtrl.dispose();
    super.dispose();
  }

  Future<void> _openUrl(String urlString, {required String fallbackText}) async {
    try {
      final uri = Uri.parse(urlString);
      bool launched = false;
      if (kIsWeb) {
        launched = await launchUrl(uri, webOnlyWindowName: '_blank');
      } else {
        launched = await launchUrl(uri, mode: LaunchMode.externalApplication);
      }
      if (!launched) {
        await Clipboard.setData(ClipboardData(text: fallbackText));
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
              content: Text('${LocaleService.tr('sup_contact_copied')}: $fallbackText'),
              backgroundColor: AppColors.teal,
              behavior: SnackBarBehavior.floating,
            ),
          );
        }
      }
    } catch (_) {
      await Clipboard.setData(ClipboardData(text: fallbackText));
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('${LocaleService.tr('sup_contact_copied')}: $fallbackText'),
            backgroundColor: AppColors.teal,
            behavior: SnackBarBehavior.floating,
          ),
        );
      }
    }
  }

  void _sendMessage([String? presetText]) {
    final text = presetText ?? _chatInputCtrl.text.trim();
    if (text.isEmpty) return;

    final now = DateTime.now();
    final timeStr = '${now.hour.toString().padLeft(2, '0')}:${now.minute.toString().padLeft(2, '0')}';

    setState(() {
      _messages.add(_ChatMessage(text: text, isUser: true, time: timeStr));
      if (presetText == null) _chatInputCtrl.clear();
    });

    // Честная передача в WhatsApp: сообщение уходит живому специалисту,
    // а не теряется во внутреннем чате. Показываем это пользователю.
    setState(() {
      _messages.add(_ChatMessage(text: LocaleService.tr('sup_handoff'), isUser: false, time: timeStr));
    });
    _scrollChatToBottom();

    _openUrl(
      'https://wa.me/${CompanyInfo.whatsAppNumber}?text=${Uri.encodeComponent(text)}',
      fallbackText: CompanyInfo.phoneDisplay,
    );
  }

  void _scrollChatToBottom() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (_chatScrollCtrl.hasClients) {
        _chatScrollCtrl.animateTo(
          _chatScrollCtrl.position.maxScrollExtent + 60,
          duration: const Duration(milliseconds: 300),
          curve: Curves.easeOut,
        );
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppColors.bg,
      appBar: AppBar(
        backgroundColor: Colors.white,
        elevation: 0,
        surfaceTintColor: Colors.transparent,
        title: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(LocaleService.tr('sup_title'), style: AppText.sora(size: 17, weight: FontWeight.w700, color: AppColors.ink)),
            Row(
              children: [
                const Icon(Icons.chat_rounded, size: 11, color: Color(0xFF25D366)),
                const SizedBox(width: 6),
                Text(LocaleService.tr('sup_online'), style: AppText.work(size: 11, color: AppColors.muted)),
              ],
            ),
          ],
        ),
        leading: IconButton(
          icon: const Icon(Icons.arrow_back_ios_new_rounded, color: AppColors.ink, size: 20),
          onPressed: () => Navigator.of(context).pop(),
        ),
        bottom: TabBar(
          controller: _tabCtrl,
          indicatorColor: AppColors.teal,
          labelColor: AppColors.teal,
          unselectedLabelColor: AppColors.muted,
          labelStyle: AppText.sora(size: 13.5, weight: FontWeight.w700),
          tabs: [
            Tab(text: LocaleService.tr('sup_tab_chat')),
            Tab(text: LocaleService.tr('sup_tab_contacts')),
          ],
        ),
      ),
      body: TabBarView(
        controller: _tabCtrl,
        children: [
          // Вкладка 1: Онлайн-чат
          _buildChatTab(),

          // Вкладка 2: Контакты и FAQ
          _buildContactsAndFaqTab(),
        ],
      ),
    );
  }

  Widget _buildChatTab() {
    return Column(
      children: [
        // Быстрые подсказки-вопросы
        Container(
          color: Colors.white,
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
          child: SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: Row(
              children: [
                _quickChip(LocaleService.tr('sup_chip_ticket'), () => _sendMessage(LocaleService.tr('sup_msg_ticket'))),
                const SizedBox(width: 8),
                _quickChip(LocaleService.tr('sup_chip_flight'), () => _sendMessage(LocaleService.tr('sup_msg_flight'))),
                const SizedBox(width: 8),
                _quickChip(LocaleService.tr('sup_chip_refund'), () => _sendMessage(LocaleService.tr('sup_msg_refund'))),
                const SizedBox(width: 8),
                _quickChip(LocaleService.tr('sup_chip_operator'), () => _sendMessage(LocaleService.tr('sup_msg_operator'))),
              ],
            ),
          ),
        ),
        const Divider(height: 1, color: AppColors.border),

        // Сообщения чата
        Expanded(
          child: ListView.builder(
            controller: _chatScrollCtrl,
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 16),
            itemCount: _messages.length,
            itemBuilder: (context, index) {
              final msg = _messages[index];
              return _buildChatBubble(msg);
            },
          ),
        ),

        // Поле ввода сообщения
        Container(
          padding: EdgeInsets.fromLTRB(16, 10, 16, MediaQuery.of(context).viewInsets.bottom + 12),
          decoration: const BoxDecoration(
            color: Colors.white,
            border: Border(top: BorderSide(color: AppColors.border)),
          ),
          child: Row(
            children: [
              Expanded(
                child: TextField(
                  controller: _chatInputCtrl,
                  decoration: InputDecoration(
                    hintText: LocaleService.tr('sup_input_hint'),
                    hintStyle: AppText.work(size: 13, color: AppColors.muted),
                    filled: true,
                    fillColor: AppColors.bg,
                    contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
                    border: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(24),
                      borderSide: BorderSide.none,
                    ),
                  ),
                  onSubmitted: (_) => _sendMessage(),
                ),
              ),
              const SizedBox(width: 8),
              Container(
                decoration: const BoxDecoration(
                  color: AppColors.teal,
                  shape: BoxShape.circle,
                ),
                child: IconButton(
                  icon: const Icon(Icons.send_rounded, color: Colors.white, size: 20),
                  onPressed: () => _sendMessage(),
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _quickChip(String label, VoidCallback onTap) {
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(20),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
        decoration: BoxDecoration(
          color: AppColors.teal.withValues(alpha: 0.1),
          borderRadius: BorderRadius.circular(20),
          border: Border.all(color: AppColors.teal.withValues(alpha: 0.2)),
        ),
        child: Text(
          label,
          style: const TextStyle(color: AppColors.teal, fontSize: 12, fontWeight: FontWeight.w600),
        ),
      ),
    );
  }

  Widget _buildChatBubble(_ChatMessage msg) {
    return Align(
      alignment: msg.isUser ? Alignment.centerRight : Alignment.centerLeft,
      child: Container(
        margin: const EdgeInsets.only(bottom: 12),
        constraints: BoxConstraints(maxWidth: MediaQuery.of(context).size.width * 0.78),
        padding: const EdgeInsets.all(14),
        decoration: BoxDecoration(
          color: msg.isUser ? AppColors.teal : Colors.white,
          borderRadius: BorderRadius.only(
            topLeft: const Radius.circular(16),
            topRight: const Radius.circular(16),
            bottomLeft: Radius.circular(msg.isUser ? 16 : 4),
            bottomRight: Radius.circular(msg.isUser ? 4 : 16),
          ),
          border: msg.isUser ? null : Border.all(color: AppColors.border),
          boxShadow: [
            BoxShadow(
              color: Colors.black.withValues(alpha: 0.04),
              blurRadius: 6,
              offset: const Offset(0, 2),
            ),
          ],
        ),
        child: Column(
          crossAxisAlignment: msg.isUser ? CrossAxisAlignment.end : CrossAxisAlignment.start,
          children: [
            Text(
              msg.text,
              style: AppText.work(
                size: 13.5,
                color: msg.isUser ? Colors.white : AppColors.ink,
              ),
            ),
            const SizedBox(height: 4),
            Text(
              msg.time,
              style: TextStyle(
                fontSize: 10.5,
                color: msg.isUser ? Colors.white70 : AppColors.muted,
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildContactsAndFaqTab() {
    return ListView(
      padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 20),
      children: [
        Text(LocaleService.tr('sup_contacts_title'), style: AppText.sora(size: 15, weight: FontWeight.w700)),
        const SizedBox(height: 12),

        _contactCard(
          icon: Icons.chat_rounded,
          iconColor: const Color(0xFF25D366),
          title: LocaleService.tr('sup_whatsapp_title'),
          subtitle: CompanyInfo.phoneDisplay,
          actionLabel: LocaleService.tr('sup_open_chat'),
          onTap: () => _openUrl(
            'https://wa.me/${CompanyInfo.whatsAppNumber}?text=${Uri.encodeComponent(LocaleService.tr('sup_whatsapp_text'))}',
            fallbackText: CompanyInfo.phoneDisplay,
          ),
        ),
        const SizedBox(height: 10),

        _contactCard(
          icon: Icons.phone_in_talk_rounded,
          iconColor: AppColors.teal,
          title: LocaleService.tr('sup_call_title'),
          subtitle: CompanyInfo.phoneDisplay,
          actionLabel: LocaleService.tr('sup_call_action'),
          onTap: () => _openUrl(
            'tel:${CompanyInfo.phoneE164}',
            fallbackText: CompanyInfo.phoneDisplay,
          ),
        ),

        const SizedBox(height: 20),
        _requisitesCard(),

        const SizedBox(height: 28),

        // Частые вопросы
        Text(LocaleService.tr('sup_faq_title'), style: AppText.sora(size: 15, weight: FontWeight.w700)),
        const SizedBox(height: 12),

        _faqAccordion(
          question: LocaleService.tr('sup_faq_q1'),
          answer: LocaleService.tr('sup_faq_a1'),
        ),
        _faqAccordion(
          question: LocaleService.tr('sup_faq_q2'),
          answer: LocaleService.tr('sup_faq_a2'),
        ),
        _faqAccordion(
          question: LocaleService.tr('sup_faq_q3'),
          answer: LocaleService.tr('sup_faq_a3'),
        ),
        _faqAccordion(
          question: LocaleService.tr('sup_faq_q4'),
          answer: '${LocaleService.tr('sup_faq_a4_pre')} ${CompanyInfo.phoneDisplay}${LocaleService.tr('sup_faq_a4_post')}',
        ),

        const SizedBox(height: 24),
      ],
    );
  }

  Widget _contactCard({
    required IconData icon,
    required Color iconColor,
    required String title,
    required String subtitle,
    required String actionLabel,
    required VoidCallback onTap,
  }) {
    return Container(
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: AppColors.border),
      ),
      child: Material(
        color: Colors.transparent,
        borderRadius: BorderRadius.circular(16),
        child: ListTile(
          onTap: onTap,
          contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 6),
          leading: Container(
            width: 42,
            height: 42,
            decoration: BoxDecoration(
              color: iconColor.withValues(alpha: 0.12),
              borderRadius: BorderRadius.circular(12),
            ),
            child: Icon(icon, color: iconColor, size: 22),
          ),
          title: Text(title, style: AppText.sora(size: 14, weight: FontWeight.w700)),
          subtitle: Text(subtitle, style: AppText.work(size: 12, color: AppColors.muted)),
          trailing: Container(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
            decoration: BoxDecoration(
              color: AppColors.teal.withValues(alpha: 0.1),
              borderRadius: BorderRadius.circular(8),
            ),
            child: Text(
              actionLabel,
              style: const TextStyle(color: AppColors.teal, fontSize: 11.5, fontWeight: FontWeight.bold),
            ),
          ),
        ),
      ),
    );
  }

  /// Реквизиты продавца и часы работы (Закон РК «О защите прав потребителей»).
  Widget _requisitesCard() {
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: AppColors.border),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(LocaleService.tr('sup_requisites_title'),
              style: AppText.sora(size: 14, weight: FontWeight.w700)),
          const SizedBox(height: 12),
          _requisiteRow(Icons.business_rounded, CompanyInfo.legalNameWithIin),
          const SizedBox(height: 8),
          _requisiteRow(
            Icons.schedule_rounded,
            '${LocaleService.tr('sup_hours_title')}: ${CompanyInfo.workHours}',
          ),
          if (CompanyInfo.email.isNotEmpty) ...[
            const SizedBox(height: 8),
            _requisiteRow(
              Icons.email_outlined,
              '${LocaleService.tr('sup_email_title')}: ${CompanyInfo.email}',
              onTap: () => _openUrl('mailto:${CompanyInfo.email}', fallbackText: CompanyInfo.email),
            ),
          ],
          if (CompanyInfo.address.isNotEmpty) ...[
            const SizedBox(height: 8),
            _requisiteRow(
              Icons.location_on_outlined,
              '${LocaleService.tr('sup_address_title')}: ${CompanyInfo.address}',
            ),
          ],
        ],
      ),
    );
  }

  Widget _requisiteRow(IconData icon, String text, {VoidCallback? onTap}) {
    final row = Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Icon(icon, size: 18, color: AppColors.muted),
        const SizedBox(width: 10),
        Expanded(
          child: Text(
            text,
            style: AppText.work(
              size: 12.5,
              color: onTap != null ? AppColors.teal : AppColors.ink,
            ),
          ),
        ),
      ],
    );
    if (onTap == null) return row;
    return InkWell(onTap: onTap, borderRadius: BorderRadius.circular(8), child: row);
  }

  Widget _faqAccordion({required String question, required String answer}) {
    return Container(
      margin: const EdgeInsets.only(bottom: 10),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: AppColors.border),
      ),
      child: ExpansionTile(
        title: Text(question, style: AppText.sora(size: 13, weight: FontWeight.w600)),
        leading: const Icon(Icons.help_outline_rounded, color: AppColors.teal, size: 20),
        childrenPadding: const EdgeInsets.fromLTRB(16, 0, 16, 14),
        expandedCrossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(answer, style: AppText.work(size: 12.5, color: AppColors.muted)),
        ],
      ),
    );
  }
}
