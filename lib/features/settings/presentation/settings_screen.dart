import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../../core/config/mysql_config.dart';
import '../../../core/mysql/mysql_client.dart';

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
  bool _isSaving = false;
  bool _useSSL = false;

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
  }

  @override
  void dispose() {
    for (final controller in [
      _host,
      _port,
      _user,
      _password,
      _database,
      _charset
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
