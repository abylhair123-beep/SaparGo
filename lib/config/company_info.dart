/// Реквизиты и контакты владельца сервиса SAPAR.
/// Используются в юридических документах и на экране поддержки —
/// меняйте здесь, а не в текстах.
class CompanyInfo {
  CompanyInfo._();

  /// Владелец сервиса (индивидуальный предприниматель).
  static const String legalName = 'ИП ЖОЛДЫБАЙ';

  /// ИИН индивидуального предпринимателя.
  static const String iin = '071104550476';

  /// Телефон и WhatsApp поддержки.
  static const String phoneDisplay = '+7 747 495 32 50';
  static const String phoneE164 = '+77474953250';
  static const String whatsAppNumber = '77474953250';

  /// E-mail для обращений. ПРОВЕРЬТЕ, что ящик существует и читается,
  /// либо замените на реальный адрес.
  static const String email = 'info@sapargo.kz';

  /// Физический адрес / место нахождения ИП — требуется Законом РК
  /// «О защите прав потребителей». ЗАПОЛНИТЕ реальным адресом;
  /// пока пусто — строка адреса в контактах не показывается.
  static const String address = '';

  /// Часы работы поддержки. Скорректируйте под реальный график.
  static const String workHours = '09:00–21:00';

  /// Строка «ИП ЖОЛДЫБАЙ (ИИН …)» для документов.
  static const String legalNameWithIin = '$legalName (ИИН $iin)';
}
