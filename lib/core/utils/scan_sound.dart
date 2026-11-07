import 'package:flutter/services.dart';

/// Звук успешного сканирования: короткий «бип» через Android-канал MainActivity.
class ScanSound {
  static const _channel = MethodChannel('kassa/sound');

  static Future<void> playBeep() async {
    try {
      await _channel.invokeMethod<void>('playBeep');
    } on MissingPluginException {
      // Платформы без нативного канала (тесты, desktop) остаются без звука.
    }
  }
}
