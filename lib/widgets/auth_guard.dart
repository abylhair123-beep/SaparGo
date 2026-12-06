import 'package:flutter/material.dart';

import '../screens/auth_screen.dart';
import '../services/api_service.dart';

/// Покупать туры и билеты могут только зарегистрированные пользователи.
/// Если пользователь не вошёл — открываем экран входа/регистрации и после
/// успешного входа возвращаем `true`, чтобы продолжить покупку.
Future<bool> ensureLoggedInForPurchase(BuildContext context) async {
  if (ApiService.isLoggedIn) return true;
  ScaffoldMessenger.of(context).showSnackBar(
    const SnackBar(content: Text('Чтобы купить тур или билет, войдите или зарегистрируйтесь')),
  );
  await Navigator.of(context).push(
    MaterialPageRoute(builder: (_) => const AuthScreen()),
  );
  return ApiService.isLoggedIn;
}
