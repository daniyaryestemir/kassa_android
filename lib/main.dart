import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';

import 'app/app.dart';
import 'core/access/app_access_control.dart';
import 'core/auth/user_session.dart';
import 'core/config/api_config.dart';
import 'core/config/app_display_settings.dart';
import 'core/config/mysql_config.dart';
import 'core/telegram/telegram_notifier.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await ApiConfig.init();
  await MySqlConfig.init();
  await AppDisplaySettings.instance.load();
  await UserSession.instance.init();
  await TelegramNotifier.instance.init();

  // Быстрая проверка по кэшу (без ожидания сети), MySQL обновляем в фоне.
  final access = await AppAccessControl.instance.checkAccessCacheOnly();
  unawaited(AppAccessControl.instance.refreshAccessFromMysql());
  if (!access.isAllowed) {
    runApp(AccessBlockedApp(message: access.blockMessage));
    return;
  }

  runApp(const KassaApp());
}

class AccessBlockedApp extends StatefulWidget {
  const AccessBlockedApp({super.key, required this.message});

  final String message;

  @override
  State<AccessBlockedApp> createState() => _AccessBlockedAppState();
}

class _AccessBlockedAppState extends State<AccessBlockedApp> {
  late String _message = widget.message;
  bool _checking = false;

  Future<bool> _hasInternet() async {
    for (final target in const [('8.8.8.8', 53), ('1.1.1.1', 53)]) {
      try {
        final socket = await Socket.connect(
          target.$1,
          target.$2,
          timeout: const Duration(seconds: 2),
        );
        socket.destroy();
        return true;
      } catch (_) {}
    }
    return false;
  }

  Future<void> _checkServer() async {
    if (_checking) return;
    setState(() => _checking = true);
    try {
      final hasInternet = await _hasInternet();
      if (!mounted) return;
      if (!hasInternet) {
        setState(() {
          _message = 'Подключите интернет';
        });
        return;
      }

      final status = await AppAccessControl.instance.refreshAccessFromMysql();
      if (!mounted) return;

      if (status != null && status.isAllowed) {
        runApp(const KassaApp());
        return;
      }

      setState(() {
        _message = 'Обратитесь к техподдержке';
      });
    } finally {
      if (mounted) {
        setState(() => _checking = false);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      debugShowCheckedModeBanner: false,
      home: Scaffold(
        body: Center(
          child: Padding(
            padding: const EdgeInsets.all(24),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 420),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  const Icon(Icons.lock_outline, size: 64, color: Colors.redAccent),
                  const SizedBox(height: 16),
                  const Text(
                    'Доступ ограничен',
                    style: TextStyle(fontSize: 24, fontWeight: FontWeight.w700),
                    textAlign: TextAlign.center,
                  ),
                  const SizedBox(height: 12),
                  Text(
                    _message,
                    style: const TextStyle(fontSize: 16),
                    textAlign: TextAlign.center,
                  ),
                  const SizedBox(height: 20),
                  SizedBox(
                    width: double.infinity,
                    child: ElevatedButton(
                      onPressed: _checking ? null : _checkServer,
                      child: Text(_checking ? 'Проверка...' : 'Проверить сервер'),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
