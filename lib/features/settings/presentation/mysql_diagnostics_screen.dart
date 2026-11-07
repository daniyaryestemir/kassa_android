import 'dart:async';
import 'dart:developer' as developer;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../../core/config/mysql_config.dart';
import '../../../core/mysql/mysql_client.dart';
import '../../../core/mysql/mysql_diagnostics.dart';

/// Read-only connection checks: raw protocol stages plus simple queries
/// through the same driver the app uses, with a copyable step log.
class MySqlDiagnosticsScreen extends StatefulWidget {
  const MySqlDiagnosticsScreen({super.key});

  @override
  State<MySqlDiagnosticsScreen> createState() => _MySqlDiagnosticsScreenState();
}

class _MySqlDiagnosticsScreenState extends State<MySqlDiagnosticsScreen> {
  final List<String> _lines = [];
  final ScrollController _scroll = ScrollController();
  bool _isRunning = false;

  void _log(String text) {
    developer.log(text, name: 'mysql-diag');
    if (!mounted) return;
    setState(() {
      _lines.add(text);
    });
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (_scroll.hasClients) {
        _scroll.jumpTo(_scroll.position.maxScrollExtent);
      }
    });
  }

  Future<void> _run() async {
    if (_isRunning) return;
    setState(() {
      _isRunning = true;
      _lines.clear();
    });
    final stopwatch = Stopwatch()..start();
    try {
      await _driverChecks();
    } finally {
      stopwatch.stop();
      _log('--- Финал: ${stopwatch.elapsedMilliseconds} мс ---');
      if (mounted) setState(() => _isRunning = false);
    }
  }

  Future<void> _rawProbe() async {
    _log('=== Блок 1. Сырой протокол (свой клиент) ===');
    final settings = MySqlConfig.settings;
    if (!settings.isComplete) {
      _log('Параметры MySQL не заполнены — проверьте «Настройки MySQL».');
      return;
    }
    final report = await MySqlDiagnostics(settings).run(
      acceptAnyCertificate: true,
      onStepChanged: (current) {
        for (final step in current.steps) {
          if (step.status == DiagStatus.pending ||
              step.status == DiagStatus.running) {
            continue;
          }
          _log('[${DiagReport.statusLabel(step.status)}] ${step.title}'
              '${step.elapsedMs == null ? '' : ' (${step.elapsedMs} мс)'}');
          for (final line in step.lines) {
            _log('    $line');
          }
        }
      },
    );
    _log(report.hasFailures
        ? 'Сырой протокол: есть ошибки — см. этапы выше.'
        : 'Сырой протокол: все этапы прошли.');
  }

  Future<void> _driverChecks() async {
    _log('');
    _log('=== Блок 2. Проверки через драйвер mysql1 (как в приложении) ===');
    await _check('1. Подключение (MySqlConnection.connect)',
        (connection) async {
      final result = await connection.query(
          'SELECT CURRENT_USER() AS cu, VERSION() AS ver, DATABASE() AS db');
      final row = result.first;
      return 'user=${row[0]} | версия=${row[1]} | база=${row[2]}';
    });
    await _check('2. SELECT 1', (connection) async {
      final result = await connection.query('SELECT 1 AS one');
      return 'значение: ${result.first[0]}';
    });
    await _check('3. SHOW TABLES', (connection) async {
      final result = await connection.query('SHOW TABLES');
      final names = result.map((row) => row[0].toString()).toList()..sort();
      return 'таблиц: ${names.length}: ${names.join(', ')}';
    });
    await _check('4. Чтение из таблиц (LIMIT 1)', (connection) async {
      final tables = await connection.query('SHOW TABLES');
      final parts = <String>[];
      for (final row in tables.take(12)) {
        final table = row[0].toString();
        try {
          final sample =
              await connection.query('SELECT * FROM `$table` LIMIT 1');
          parts.add(
              '$table: ${sample.isEmpty ? 'пусто' : '${sample.length} строк прочитано'}');
        } catch (error) {
          parts.add('$table: ОШИБКА $error');
        }
      }
      return parts.join('\n  ');
    });
    await _check('5. SET NAMES utf8mb4 (используется перед синхронизацией)',
        (connection) async {
      await connection.query('SET NAMES utf8mb4');
      return 'готово';
    });
    await _check('6. Взаимодействие: session variable (без записи в таблицы)',
        (connection) async {
      await connection.query("SET @kassa_android_probe = 'ok'");
      final result = await connection.query(
          'SELECT @kassa_android_probe AS probe, CONNECTION_ID() AS connection_id');
      return 'probe=${result.first[0]} | connection=${result.first[1]}';
    });
  }

  Future<void> _check(
      String title, Future<String> Function(TiDbConnection) body) async {
    _log('--- $title');
    final stopwatch = Stopwatch()..start();
    try {
      final detail = await MySqlClient()
          .withConnection(body)
          .timeout(const Duration(seconds: 45));
      _log('    ОК (${stopwatch.elapsedMilliseconds} мс): $detail');
    } on TimeoutException {
      _log(
          '    ОШИБКА (${stopwatch.elapsedMilliseconds} мс): нет ответа за 45 с');
    } catch (error, stack) {
      _log('    ОШИБКА (${stopwatch.elapsedMilliseconds} мс): $error');
      _log('    ${_shortStack(stack)}');
    }
  }

  String _shortStack(StackTrace stack) {
    final frames = stack
        .toString()
        .split('\n')
        .where((line) => line.trim().startsWith('#'))
        .take(6)
        .join('\n    ');
    return frames.isEmpty ? '(стек недоступен)' : frames;
  }

  Future<void> _copy() async {
    await Clipboard.setData(ClipboardData(text: _lines.join('\n')));
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(content: Text('Лог диагностики скопирован')),
    );
  }

  @override
  void dispose() {
    _scroll.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('Диагностика MySQL'),
        actions: [
          IconButton(
            onPressed: _lines.isEmpty ? null : _copy,
            icon: const Icon(Icons.copy),
            tooltip: 'Скопировать лог',
          ),
        ],
      ),
      body: Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 12, 16, 8),
            child: Row(
              children: [
                Expanded(
                  child: FilledButton.icon(
                    onPressed: _isRunning ? null : _run,
                    icon: _isRunning
                        ? const SizedBox(
                            width: 18,
                            height: 18,
                            child: CircularProgressIndicator(strokeWidth: 2),
                          )
                        : const Icon(Icons.play_arrow),
                    label: Text(
                        _isRunning ? 'Идёт проверка...' : 'Запустить проверки'),
                  ),
                ),
              ],
            ),
          ),
          const Padding(
            padding: EdgeInsets.symmetric(horizontal: 16),
            child: Align(
              alignment: Alignment.centerLeft,
              child: Text(
                'Только чтение: таблицы не меняются. Блок 1 говорит про сеть, TLS и '
                'аутентификацию; блок 2 — про то, как видит сервер драйвер mysql1.',
                style: TextStyle(fontSize: 12, color: Colors.grey),
              ),
            ),
          ),
          const SizedBox(height: 8),
          Expanded(
            child: SafeArea(
              child: SelectionArea(
                child: ListView(
                  controller: _scroll,
                  padding: const EdgeInsets.all(12),
                  children: [
                    if (_lines.isEmpty)
                      const Text('Нажмите «Запустить проверки».')
                    else
                      Text(
                        _lines.join('\n'),
                        style: const TextStyle(
                          fontFamily: 'monospace',
                          fontFamilyFallback: ['Courier New', 'Consolas'],
                          fontSize: 12,
                          height: 1.35,
                        ),
                      ),
                  ],
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}
