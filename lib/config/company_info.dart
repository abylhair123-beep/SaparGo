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

  /// Строка «ИП ЖОЛДЫБАЙ (ИИН …)» для документов.
  static const String legalNameWithIin = '$legalName (ИИН $iin)';
}
