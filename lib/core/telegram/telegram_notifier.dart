import 'dart:async';
import 'dart:convert';

import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';

class TelegramSettings {
  const TelegramSettings({
    required this.enabled,
    required this.botToken,
    required this.chatId,
    required this.sendOnCheck,
  });

  final bool enabled;
  final String botToken;
  final String chatId;
  final bool sendOnCheck;

  static const defaults = TelegramSettings(
    enabled: false,
    botToken: '',
    chatId: '',
    sendOnCheck: true,
  );

  TelegramSettings copyWith({
    bool? enabled,
    String? botToken,
    String? chatId,
    bool? sendOnCheck,
  }) {
    return TelegramSettings(
      enabled: enabled ?? this.enabled,
      botToken: botToken ?? this.botToken,
      chatId: chatId ?? this.chatId,
      sendOnCheck: sendOnCheck ?? this.sendOnCheck,
    );
  }

  Map<String, dynamic> toJson() => {
        'enabled': enabled,
        'bot_token': botToken,
        'chat_id': chatId,
        'send_on_check': sendOnCheck,
      };

  factory TelegramSettings.fromJson(Map<String, dynamic> json) {
    return TelegramSettings(
      enabled: json['enabled'] == true,
      botToken: (json['bot_token'] ?? '').toString(),
      chatId: (json['chat_id'] ?? '').toString(),
      sendOnCheck: json['send_on_check'] != false,
    );
  }
}

class TelegramNotifier {
  TelegramNotifier._();
  static final TelegramNotifier instance = TelegramNotifier._();

  static const _settingsKey = 'telegram_settings_v1';
  static const _queueKey = 'telegram_queue_v1';

  TelegramSettings _settings = TelegramSettings.defaults;
  TelegramSettings get settings => _settings;

  SharedPreferences? _prefs;
  Timer? _retryTimer;
  bool _flushing = false;

  Future<void> init() async {
    _prefs ??= await SharedPreferences.getInstance();
    _loadSettings();
    _startRetryTimer();
    unawaited(flushQueue());
  }

  void _loadSettings() {
    final raw = _prefs?.getString(_settingsKey);
    if (raw == null || raw.isEmpty) {
      _settings = TelegramSettings.defaults;
      return;
    }
    try {
      final decoded = jsonDecode(raw);
      if (decoded is Map<String, dynamic>) {
        _settings = TelegramSettings.fromJson(decoded);
        return;
      }
      if (decoded is Map) {
        _settings = TelegramSettings.fromJson(Map<String, dynamic>.from(decoded));
        return;
      }
    } catch (_) {}
    _settings = TelegramSettings.defaults;
  }

  Future<void> saveSettings(TelegramSettings value) async {
    _settings = value;
    _prefs ??= await SharedPreferences.getInstance();
    await _prefs!.setString(_settingsKey, jsonEncode(value.toJson()));
  }

  String _formatMoney(num value) {
    final negative = value < 0;
    var abs = value.abs();
    final isInt = abs == abs.truncateToDouble();
    final intText = abs.truncate().toString().replaceAllMapped(
          RegExp(r'\B(?=(\d{3})+(?!\d))'),
          (_) => ' ',
        );
    final sign = negative ? '-' : '';
    if (isInt) return '$sign$intText';
    final fixed = abs.toStringAsFixed(2);
    final trimmed = fixed
        .replaceFirst(RegExp(r'0+$'), '')
        .replaceFirst(RegExp(r'\.$'), '');
    final parts = trimmed.split('.');
    final groupedInt = parts[0].replaceAllMapped(
      RegExp(r'\B(?=(\d{3})+(?!\d))'),
      (_) => ' ',
    );
    return '$sign$groupedInt.${parts.length > 1 ? parts[1] : '0'}';
  }

  String buildCheckMessage({
    required double checkSum,
    required double profit,
    required double cash,
    required double card,
    required double bonus,
    required double debt,
    required double todaySales,
    required double todayProfit,
  }) {
    final lines = <String>[
      '🛒 Сумма: ${_formatMoney(checkSum)} ₸',
      '📈 Прибыль: ${_formatMoney(profit)} ₸',
    ];

    if (cash > 0) lines.add('💵 Наличные: ${_formatMoney(cash)} ₸');
    if (card > 0) lines.add('💳 Карта: ${_formatMoney(card)} ₸');
    if (bonus > 0) lines.add('💰 Бонусы: ${_formatMoney(bonus)} ₸');
    if (debt > 0) lines.add('⏳ В долг: ${_formatMoney(debt)} ₸');

    lines.add('');
    lines.add('🧾 Продаж за день: ${_formatMoney(todaySales)} ₸');
    lines.add('📊 Прибыль за день: ${_formatMoney(todayProfit)} ₸');
    return lines.join('\n');
  }

  Future<List<Map<String, dynamic>>> _loadQueue() async {
    _prefs ??= await SharedPreferences.getInstance();
    final raw = _prefs!.getString(_queueKey);
    if (raw == null || raw.isEmpty) return <Map<String, dynamic>>[];
    try {
      final decoded = jsonDecode(raw);
      if (decoded is List) {
        return decoded
            .whereType<Map>()
            .map((e) => Map<String, dynamic>.from(e))
            .toList();
      }
    } catch (_) {}
    return <Map<String, dynamic>>[];
  }

  Future<void> _saveQueue(List<Map<String, dynamic>> queue) async {
    _prefs ??= await SharedPreferences.getInstance();
    await _prefs!.setString(_queueKey, jsonEncode(queue));
  }

  Future<void> _enqueue(String text) async {
    final queue = await _loadQueue();
    queue.add({
      'text': text,
      'created_at': DateTime.now().toIso8601String(),
    });
    await _saveQueue(queue);
  }

  Future<(bool, String)> sendMessageDirect(String text) async {
    final token = _settings.botToken.trim();
    final chatId = _settings.chatId.trim();
    if (token.isEmpty || chatId.isEmpty) {
      return (false, 'Не указан bot_token или chat_id');
    }
    final uri = Uri.parse('https://api.telegram.org/bot$token/sendMessage');
    try {
      final response = await http.post(
        uri,
        body: {
          'chat_id': chatId,
          'text': text,
          'disable_web_page_preview': 'true',
        },
      ).timeout(const Duration(seconds: 5));
      if (response.statusCode >= 200 && response.statusCode < 300) {
        final body = response.body.toLowerCase().replaceAll(' ', '');
        if (body.contains('"ok":true')) return (true, 'OK');
      }
      return (false, response.body);
    } catch (e) {
      return (false, e.toString());
    }
  }

  Future<void> notifyCheck({
    required double checkSum,
    required double profit,
    required double cash,
    required double card,
    required double bonus,
    required double debt,
    required double todaySales,
    required double todayProfit,
  }) async {
    if (!_settings.enabled || !_settings.sendOnCheck) return;
    final text = buildCheckMessage(
      checkSum: checkSum,
      profit: profit,
      cash: cash,
      card: card,
      bonus: bonus,
      debt: debt,
      todaySales: todaySales,
      todayProfit: todayProfit,
    );
    await _enqueue(text);
    unawaited(flushQueue());
  }

  Future<(bool, String)> flushQueue() async {
    if (!_settings.enabled) return (false, 'Telegram выключен');
    if (_settings.botToken.trim().isEmpty || _settings.chatId.trim().isEmpty) {
      return (false, 'Не указан bot_token или chat_id');
    }
    if (_flushing) return (false, 'Отправка уже выполняется');
    _flushing = true;
    try {
      while (true) {
        final queue = await _loadQueue();
        if (queue.isEmpty) return (true, 'Очередь пуста');
        final item = queue.first;
        final text = (item['text'] ?? '').toString();
        final (ok, err) = await sendMessageDirect(text);
        if (!ok) {
          // ignore: avoid_print
          print('[telegram] Не удалось отправить сообщение из очереди: $err');
          return (false, err);
        }
        final fresh = await _loadQueue();
        if (fresh.isNotEmpty) {
          fresh.removeAt(0);
          await _saveQueue(fresh);
        }
      }
    } finally {
      _flushing = false;
    }
  }

  void _startRetryTimer() {
    _retryTimer?.cancel();
    _retryTimer = Timer.periodic(const Duration(seconds: 30), (_) async {
      if (!_settings.enabled) return;
      final queue = await _loadQueue();
      if (queue.isNotEmpty) {
        await flushQueue();
      }
    });
  }
}
