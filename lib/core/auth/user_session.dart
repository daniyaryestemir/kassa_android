import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

enum UserRole { admin, cashier }

/// Роль, под которой кассир работает в приложении: определяет доступные разделы.
class UserSession extends ChangeNotifier {
  UserSession._();

  static final UserSession instance = UserSession._();

  static const _roleKey = 'user_role';
  static const _adminPassword = '4780';

  UserRole _role = UserRole.admin;

  UserRole get role => _role;
  bool get isAdmin => _role == UserRole.admin;

  Future<void> init() async {
    final prefs = await SharedPreferences.getInstance();
    _role = prefs.getString(_roleKey) == UserRole.cashier.name
        ? UserRole.cashier
        : UserRole.admin;
    notifyListeners();
  }

  /// Вход администратором. Пароль пока локальный и временный.
  Future<bool> loginAsAdmin(String password) async {
    if (password != _adminPassword) {
      return false;
    }
    await _apply(UserRole.admin);
    return true;
  }

  Future<void> switchToCashier() => _apply(UserRole.cashier);

  Future<void> _apply(UserRole role) async {
    if (_role == role) {
      return;
    }
    _role = role;
    notifyListeners();
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_roleKey, role.name);
  }
}
