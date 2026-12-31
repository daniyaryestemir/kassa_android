import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../../core/config/app_display_settings.dart';
import '../../../core/config/mysql_config.dart';
import '../../../core/mysql/mysql_client.dart';
import '../../../core/telegram/telegram_notifier.dart';

class SettingsScreen extends StatefulWidget {
  const SettingsScreen({super.key});

  @override
  State<SettingsScreen> createState() => _SettingsScreenState();
}

class _SettingsScreenState extends State<SettingsScreen> {
  late final TextEditingController _host;
  late final TextEditingController _port;
  late final TextEditingController _user;
  late final TextEditingController _password;
  late final TextEditingController _database;
  late final TextEditingController _charset;
  late final TextEditingController _telegramToken;
  late final TextEditingController _telegramChatId;
  bool _isSaving = false;
  bool _useSSL = false;
  bool _telegramEnabled = false;
  bool _telegramSaving = false;

  @override
  void initState() {
    super.initState();
    final settings = MySqlConfig.settings;
    _host = TextEditingController(text: settings.host);
    _port = TextEditingController(text: '${settings.port}');
    _user = TextEditingController(text: settings.user);
    _password = TextEditingController(text: settings.password);
    _database = TextEditingController(text: settings.database);
    _charset = TextEditingController(text: settings.charset);
    _useSSL = settings.useSSL;

    final tg = TelegramNotifier.instance.settings;
    _telegramToken = TextEditingController(text: tg.botToken);
    _telegramChatId = TextEditingController(text: tg.chatId);
    _telegramEnabled = tg.enabled;
  }

  @override
  void dispose() {
    for (final controller in [
      _host,
      _port,
      _user,
      _password,
      _database,
      _charset,
      _telegramToken,
      _telegramChatId,
    ]) {
      controller.dispose();
    }
    super.dispose();
  }

  Future<void> _save({bool test = false}) async {
    final port = int.tryParse(_port.text.trim());
    if (_host.text.trim().isEmpty ||
        _user.text.trim().isEmpty ||
        _password.text.isEmpty ||
        _database.text.trim().isEmpty ||
        port == null ||
        port < 1 ||
        port > 65535) {
      _message('Заполните все параметры MySQL и корректный порт.');
      return;
    }
    setState(() => _isSaving = true);
    try {
      await MySqlConfig.save(MySqlSettings(
        host: _host.text,
        port: port,
        user: _user.text,
        password: _password.text,
        database: _database.text,
        charset: _charset.text,
        useSSL: _useSSL,
      ));
      if (test) {
        await MySqlClient().testConnection();
      }
      if (mounted) {
        _message(test
            ? 'Подключение к MySQL успешно.'
            : 'Настройки MySQL сохранены.');
      }
    } catch (error, stack) {
      if (mounted) {
        await _showConnectionError(error, stack);
      }
    } finally {
      if (mounted) {
        setState(() => _isSaving = false);
      }
    }
  }

  Future<void> _showConnectionError(Object error, StackTrace stack) async {
    final report = _connectionErrorReport(error, stack);
    final copied = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Не удалось подключиться'),
        content: SizedBox(
          width: double.maxFinite,
          child: SingleChildScrollView(
            child: SelectionArea(
              child: Text(
                report,
                style: const TextStyle(
                  fontFamily: 'monospace',
                  fontFamilyFallback: ['Courier New', 'Consolas'],
                  fontSize: 12,
                ),
              ),
            ),
          ),
        ),
        actions: [
          TextButton.icon(
            onPressed: () => Navigator.of(dialogContext).pop(true),
            icon: const Icon(Icons.copy),
            label: const Text('Скопировать'),
          ),
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(false),
            child: const Text('Закрыть'),
          ),
        ],
      ),
    );
    if (copied != true) return;
    await Clipboard.setData(ClipboardData(text: report));
    if (mounted) {
      _message('Текст ошибки скопирован в буфер обмена.');
    }
  }

  String _connectionErrorReport(Object error, StackTrace stack) {
    final settings = MySqlConfig.settings;
    final hint = _errorHint(error.toString());
    final buffer = StringBuffer()
      ..writeln('Время: ${DateTime.now()}')
      ..writeln('Тип: ${error.runtimeType}')
      ..writeln('Сообщение: $error')
      ..writeln()
      ..writeln('Параметры подключения:')
      ..writeln('  Host: ${settings.host}')
      ..writeln('  Port: ${settings.port}')
      ..writeln('  User: ${settings.user}')
      ..writeln('  Password: *** (${settings.password.length} симв.)')
      ..writeln('  Database: ${settings.database}')
      ..writeln('  Charset: ${settings.charset}')
      ..writeln('  SSL: ${settings.useSSL}')
      ..writeln();
    if (hint != null) {
      buffer
        ..writeln('Вероятная причина: $hint')
        ..writeln();
    }
    buffer
      ..writeln('Трассировка стека:')
      ..write(stack.toString().trimRight());
    return buffer.toString();
  }

  String? _errorHint(String message) {
    final lower = message.toLowerCase();
    if (lower.contains('failed host lookup') || lower.contains('errno = 7')) {
      return 'Хост не найден DNS. В поле Host должно быть только имя, '
          'без http:// и без порта.';
    }
    if (lower.contains('connection refused')) {
      return 'Порт закрыт. Проверьте Port (для TiDB Cloud — 4000) и адрес сервера.';
    }
    if (lower.contains('handshake') || lower.contains('certificate')) {
      return 'Ошибка TLS. Включите SSL (TiDB Cloud); если включен — '
          'драйвер не доверяет сертификату сервера.';
    }
    if (lower.contains('access denied')) {
      return 'Сервер отклонил User/Password или нет доступа к этой Database. '
          'Для TiDB Cloud User выглядит как <ключ>.root.';
    }
    if (lower.contains('unknown database')) {
      return 'Указанной базы нет на сервере — проверьте Database.';
    }
    if (lower.contains('timeout') || lower.contains('timed out')) {
      return 'Сервер не ответил за 60 с — проверьте интернет на устройстве и адрес хоста.';
    }
    if (lower.contains('authentication')) {
      return 'Драйвер mysql1 не поддерживает auth-плагин сервера.';
    }
    return null;
  }

  void _message(String text) =>
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(text)));

  Future<void> _saveTelegram() async {
    setState(() => _telegramSaving = true);
    try {
      await TelegramNotifier.instance.saveSettings(
        TelegramNotifier.instance.settings.copyWith(
          enabled: _telegramEnabled,
          botToken: _telegramToken.text.trim(),
          chatId: _telegramChatId.text.trim(),
          sendOnCheck: true,
        ),
      );
      if (mounted) _message('Настройки Telegram сохранены.');
    } finally {
      if (mounted) setState(() => _telegramSaving = false);
    }
  }

  Future<void> _testTelegram() async {
    await _saveTelegram();
    final (ok, err) = await TelegramNotifier.instance.sendMessageDirect(
      '🔔 Тестовое сообщение\n\n${TelegramNotifier.instance.buildCheckMessage(checkSum: 10000, profit: 2000, cash: 7000, card: 3000, bonus: 0, debt: 0, todaySales: 10000, todayProfit: 2000)}',
    );
    if (!mounted) return;
    _message(ok ? 'Тестовое сообщение отправлено.' : 'Ошибка Telegram: $err');
  }

  Future<void> _flushTelegramQueue() async {
    await _saveTelegram();
    final (ok, err) = await TelegramNotifier.instance.flushQueue();
    if (!mounted) return;
    _message(ok ? 'Очередь отправлена (или пуста).' : 'Ошибка отправки очереди: $err');
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Настройки MySQL')),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          const Text('Прямое подключение к общей базе кассы.',
              style: TextStyle(color: Colors.black54)),
          const SizedBox(height: 16),
          TextField(
              controller: _host,
              autocorrect: false,
              decoration: const InputDecoration(
                  labelText: 'Host',
                  hintText: 'gateway01…tidbcloud.com, без http://')),
          const SizedBox(height: 12),
          TextField(
              controller: _port,
              keyboardType: TextInputType.number,
              decoration:
                  const InputDecoration(labelText: 'Port', hintText: '3306')),
          const SizedBox(height: 12),
          TextField(
              controller: _user,
              decoration: const InputDecoration(labelText: 'User')),
          const SizedBox(height: 12),
          TextField(
              controller: _password,
              obscureText: true,
              enableSuggestions: false,
              autocorrect: false,
              decoration: const InputDecoration(labelText: 'Password')),
          const SizedBox(height: 12),
          TextField(
              controller: _database,
              decoration: const InputDecoration(labelText: 'Database')),
          const SizedBox(height: 12),
          TextField(
              controller: _charset,
              decoration: const InputDecoration(
                  labelText: 'Charset', hintText: 'utf8mb4')),
          SwitchListTile(
              contentPadding: EdgeInsets.zero,
              title: const Text('SSL (TiDB Cloud)'),
              subtitle:
                  const Text('Обязателен для публичного endpoint TiDB Cloud'),
              value: _useSSL,
              onChanged: (value) => setState(() => _useSSL = value)),
          const SizedBox(height: 20),
          FilledButton(
              onPressed: _isSaving ? null : _save,
              child: Text(_isSaving ? 'Сохранение...' : 'Сохранить')),
          const SizedBox(height: 12),
          OutlinedButton.icon(
              onPressed: _isSaving ? null : () => _save(test: true),
              icon: const Icon(Icons.wifi_tethering),
              label: const Text('Сохранить и проверить подключение')),
          const SizedBox(height: 12),
          OutlinedButton.icon(
              onPressed: _isSaving ? null : _saveAndDiagnose,
              icon: const Icon(Icons.monitor_heart_outlined),
              label: const Text('Сохранить и открыть диагностику')),
          const SizedBox(height: 24),
          const Divider(),
          const SizedBox(height: 8),
          const Text(
            '????????? ????? (??? ??????)',
            style: TextStyle(fontSize: 16, fontWeight: FontWeight.w700),
          ),
          const SizedBox(height: 4),
          const Text(
            '??????? ? ????? ?????????? ?? ?????.',
            style: TextStyle(color: Colors.black54),
          ),
          const SizedBox(height: 8),
          AnimatedBuilder(
            animation: AppDisplaySettings.instance,
            builder: (context, _) {
              final s = AppDisplaySettings.instance;
              return Column(
                children: [
                  SwitchListTile(
                    contentPadding: EdgeInsets.zero,
                    title: const Text('?????????? ?????'),
                    value: s.showSum,
                    onChanged: (v) => s.setShowSum(v),
                  ),
                  SwitchListTile(
                    contentPadding: EdgeInsets.zero,
                    title: const Text('??????????? ????? ????????'),
                    value: s.showNameSeparator,
                    onChanged: (v) => s.setShowNameSeparator(v),
                  ),
                  SwitchListTile(
                    contentPadding: EdgeInsets.zero,
                    title: const Text('??????? ?????? x'),
                    subtitle: const Text('??????: 2?? x 450?'),
                    value: s.spaceAroundX,
                    onChanged: (v) => s.setSpaceAroundX(v),
                  ),
                  SwitchListTile(
                    contentPadding: EdgeInsets.zero,
                    title: const Text('??????? ?????? ='),
                    subtitle: const Text('??????: 450? = 900?'),
                    value: s.spaceAroundEquals,
                    onChanged: (v) => s.setSpaceAroundEquals(v),
                  ),
                ],
              );
            },
          ),
          const SizedBox(height: 24),
          const Divider(),
          const SizedBox(height: 8),
          const Text(
            'Telegram',
            style: TextStyle(fontSize: 16, fontWeight: FontWeight.w700),
          ),
          const SizedBox(height: 4),
          const Text(
            'Отправка уведомлений после пробития чека.',
            style: TextStyle(color: Colors.black54),
          ),
          const SizedBox(height: 8),
          SwitchListTile(
            contentPadding: EdgeInsets.zero,
            title: const Text('Отправлять в Telegram'),
            value: _telegramEnabled,
            onChanged: (v) => setState(() => _telegramEnabled = v),
          ),
          TextField(
            controller: _telegramToken,
            decoration: const InputDecoration(
              labelText: 'Bot Token',
              hintText: 'Токен от @BotFather',
            ),
          ),
          const SizedBox(height: 12),
          TextField(
            controller: _telegramChatId,
            decoration: const InputDecoration(
              labelText: 'Chat ID',
              hintText: 'Например 123456789',
            ),
          ),
          const SizedBox(height: 12),
          FilledButton(
            onPressed: _telegramSaving ? null : _saveTelegram,
            child: Text(_telegramSaving ? 'Сохранение...' : 'Сохранить Telegram'),
          ),
          const SizedBox(height: 12),
          OutlinedButton.icon(
            onPressed: _telegramSaving ? null : _testTelegram,
            icon: const Icon(Icons.send),
            label: const Text('Проверить отправку'),
          ),
          const SizedBox(height: 12),
          OutlinedButton.icon(
            onPressed: _telegramSaving ? null : _flushTelegramQueue,
            icon: const Icon(Icons.sync),
            label: const Text('Отправить накопленные'),
          ),
        ],
      ),
    );
  }

  Future<void> _saveAndDiagnose() async {
    await _save();
    if (!mounted) return;
    Navigator.of(context).pushNamed('/mysql-diagnostics');
  }
}
