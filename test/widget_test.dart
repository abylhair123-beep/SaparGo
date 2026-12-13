// Базовый smoke-тест: приложение запускается и показывает онбординг.

import 'package:flutter_test/flutter_test.dart';

import 'package:turfirm/main.dart';
import 'package:turfirm/screens/auth_screen.dart';
import 'package:turfirm/screens/home_screen.dart';

void main() {
  testWidgets('Приложение открывается на экране онбординга', (tester) async {
    await tester.pumpWidget(const SaparApp());
    await tester.pump();

    expect(find.text('Далее'), findsOneWidget);
    expect(find.text('Пропустить'), findsOneWidget);
    expect(find.textContaining('SAPAR'), findsOneWidget);
  });

  testWidgets('«Пропустить» ведёт в каталог без регистрации', (tester) async {
    await tester.pumpWidget(const SaparApp());
    await tester.pump();

    await tester.tap(find.text('Пропустить'));
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));

    // Гость сразу видит каталог, экран входа не навязывается.
    expect(find.byType(HomeScreen), findsOneWidget);
    expect(find.byType(AuthScreen), findsNothing);
    expect(find.text('Войти'), findsOneWidget);
  });
}
