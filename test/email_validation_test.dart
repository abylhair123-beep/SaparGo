import 'package:flutter_test/flutter_test.dart';
import 'package:turfirm/screens/auth_screen.dart';

void main() {
  test('корректные адреса проходят', () {
    expect(validateEmailInput('user@mail.kz'), isNull);
    expect(validateEmailInput(' Name.Surname@Gmail.com '), isNull);
  });

  test('ошибки в email дают понятный текст', () {
    expect(validateEmailInput(''), 'Укажите email');
    expect(validateEmailInput('+7 701 234 56 78'), contains('номер телефона'));
    expect(validateEmailInput('user@gmail'), contains('Проверьте email'));
    expect(validateEmailInput('user gmail.com'), contains('Проверьте email'));
  });
}
