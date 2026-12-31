import 'dart:async';

import 'package:flutter/foundation.dart';

import '../../features/sync/data/sync_overview_repository.dart';
import 'sync_progress.dart';

enum SyncLogType { info, success, warning, error }

class SyncLogEntry {
  SyncLogEntry({required this.message, required this.type})
      : time = _formatTime(DateTime.now());

  final String message;
  final SyncLogType type;
  final String time;

  static String _formatTime(DateTime value) {
    final hour = value.hour.toString().padLeft(2, '0');
    final minute = value.minute.toString().padLeft(2, '0');
    final second = value.second.toString().padLeft(2, '0');
    return '$hour:$minute:$second';
  }

  String get prefix => switch (type) {
        SyncLogType.info => '•',
        SyncLogType.success => '✓',
        SyncLogType.warning => '!',
        SyncLogType.error => '✕',
      };
}

class SyncController extends ChangeNotifier {
  SyncController._();

  static final SyncController instance = SyncController._();

  final SyncOverviewRepository _repository = SyncOverviewRepository();

  bool _isSyncing = false;
  bool _cancelRequested = false;
  SyncProgress? _progress;
  String _statusMessage = 'Готово к синхронизации';
  String? _errorMessage;
  final List<SyncLogEntry> _logEntries = [];

  bool get isSyncing => _isSyncing;
  bool get cancelRequested => _cancelRequested;
  SyncProgress? get progress => _progress;
  String get statusMessage => _statusMessage;
  String? get errorMessage => _errorMessage;
  List<SyncLogEntry> get logEntries => List.unmodifiable(_logEntries);

  void _notify() {
    notifyListeners();
  }

  void _addLog(String message, SyncLogType type, {bool notify = true}) {
    _logEntries.add(SyncLogEntry(message: message, type: type));
    if (_logEntries.length > 200) _logEntries.removeAt(0);
    if (notify) _notify();
  }

  void requestCancel() {
    if (!_isSyncing || _cancelRequested) return;
    _cancelRequested = true;
    _statusMessage = 'Запрошена остановка...';
    _addLog('Запрошена остановка после текущего этапа', SyncLogType.warning);
  }

  Future<SyncRunResult?> syncAll({bool clearLog = true}) async {
    if (_isSyncing) return null;

    _isSyncing = true;
    _cancelRequested = false;
    _errorMessage = null;
    _progress = null;
    _statusMessage = 'Инициализация...';
    if (clearLog) _logEntries.clear();
    _addLog('Синхронизация началась', SyncLogType.success, notify: false);
    _notify();

    try {
      final result = await _repository.syncAll(
        isCancellationRequested: () => _cancelRequested,
        onProgress: (progress) {
          _progress = progress;
          _statusMessage = progress.message;
          _addLog(progress.message, SyncLogType.info);
        },
      );

      final summary = 'Готово: товары ${result.productsSynced}, '
          'поступления ${result.receiptsSynced}, чеки ${result.checksSynced}';
      _statusMessage = summary;
      _addLog(summary, SyncLogType.success, notify: false);
      _notify();
      return result;
    } on SyncCancelledException {
      _statusMessage = 'Синхронизация отменена';
      _addLog('Синхронизация отменена', SyncLogType.warning, notify: false);
      _notify();
      return null;
    } on TimeoutException {
      const message = 'Сервер MySQL не ответил вовремя. '
          'Проверьте интернет и повторите синхронизацию.';
      _errorMessage = message;
      _statusMessage = 'Синхронизация завершилась с ошибкой';
      _addLog('Ошибка: $message', SyncLogType.error, notify: false);
      _notify();
      return null;
    } catch (error) {
      _errorMessage = error.toString();
      _statusMessage = 'Синхронизация завершилась с ошибкой';
      _addLog('Ошибка: $error', SyncLogType.error, notify: false);
      _notify();
      return null;
    } finally {
      _isSyncing = false;
      _notify();
    }
  }
}
