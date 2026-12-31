import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

class AppDisplaySettings extends ChangeNotifier {
  AppDisplaySettings._();
  static final AppDisplaySettings instance = AppDisplaySettings._();

  static const _kShowSum = 'cart_show_sum';
  static const _kShowNameSeparator = 'cart_show_name_separator';
  static const _kSpaceAroundX = 'cart_space_around_x';
  static const _kSpaceAroundEquals = 'cart_space_around_equals';

  bool _loaded = false;
  bool showSum = true;
  bool showNameSeparator = true;
  bool spaceAroundX = true;
  bool spaceAroundEquals = true;

  Future<void> load() async {
    if (_loaded) return;
    final prefs = await SharedPreferences.getInstance();
    showSum = prefs.getBool(_kShowSum) ?? true;
    showNameSeparator = prefs.getBool(_kShowNameSeparator) ?? true;
    spaceAroundX = prefs.getBool(_kSpaceAroundX) ?? true;
    spaceAroundEquals = prefs.getBool(_kSpaceAroundEquals) ?? true;
    _loaded = true;
    notifyListeners();
  }

  Future<void> _save() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool(_kShowSum, showSum);
    await prefs.setBool(_kShowNameSeparator, showNameSeparator);
    await prefs.setBool(_kSpaceAroundX, spaceAroundX);
    await prefs.setBool(_kSpaceAroundEquals, spaceAroundEquals);
  }

  Future<void> setShowSum(bool value) async {
    showSum = value;
    notifyListeners();
    await _save();
  }

  Future<void> setShowNameSeparator(bool value) async {
    showNameSeparator = value;
    notifyListeners();
    await _save();
  }

  Future<void> setSpaceAroundX(bool value) async {
    spaceAroundX = value;
    notifyListeners();
    await _save();
  }

  Future<void> setSpaceAroundEquals(bool value) async {
    spaceAroundEquals = value;
    notifyListeners();
    await _save();
  }
}
