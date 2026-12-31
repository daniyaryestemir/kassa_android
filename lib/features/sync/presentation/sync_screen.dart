import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../../core/sync/sync_controller.dart';

class SyncScreen extends StatefulWidget {
  const SyncScreen({super.key});

  @override
  State<SyncScreen> createState() => _SyncScreenState();
}

class _SyncScreenState extends State<SyncScreen> {
  final _controller = SyncController.instance;
  final _logController = ScrollController();
  int _lastLogCount = 0;

  @override
  void initState() {
    super.initState();
    _lastLogCount = _controller.logEntries.length;
    _controller.addListener(_onControllerChanged);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (_logController.hasClients && _controller.logEntries.isNotEmpty) {
        _logController.jumpTo(_logController.position.maxScrollExtent);
      }
    });
  }

  @override
  void dispose() {
    _controller.removeListener(_onControllerChanged);
    _logController.dispose();
    super.dispose();
  }

  void _onControllerChanged() {
    if (!mounted) return;
    setState(() {});
    final count = _controller.logEntries.length;
    if (count != _lastLogCount) {
      _lastLogCount = count;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (_logController.hasClients) {
          _logController.animateTo(
            _logController.position.maxScrollExtent,
            duration: const Duration(milliseconds: 180),
            curve: Curves.easeOut,
          );
        }
      });
    }
  }

  Future<void> _syncAll() async {
    await _controller.syncAll();
  }

  void _cancelSync() {
    _controller.requestCancel();
  }

  Future<void> _copyLog() async {
    final entries = _controller.logEntries;
    if (entries.isEmpty) return;
    final log = entries
        .map((entry) => '${entry.time} ${entry.prefix} ${entry.message}')
        .join('\n');
    await Clipboard.setData(ClipboardData(text: log));
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(content: Text('Журнал скопирован в буфер обмена')),
    );
  }

  @override
  Widget build(BuildContext context) {
    final progress = _controller.progress;
    final isSyncing = _controller.isSyncing;
    final cancelRequested = _controller.cancelRequested;
    final progressValue = progress == null || progress.totalSteps == 0
        ? 0.0
        : progress.step / progress.totalSteps;

    return Scaffold(
      appBar: AppBar(
        title: const Text('Синхронизация с сервером'),
      ),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          _SyncProgressCard(
            isSyncing: isSyncing,
            isCancellationRequested: cancelRequested,
            message: _controller.statusMessage,
            progress: progressValue,
            step: progress?.step,
            totalSteps: progress?.totalSteps,
          ),
          const SizedBox(height: 16),
          Row(
            children: [
              Expanded(
                child: FilledButton.icon(
                  onPressed: isSyncing ? null : _syncAll,
                  icon: const Icon(Icons.sync),
                  label: Text(
                    isSyncing ? 'Синхронизация...' : 'Синхронизировать',
                  ),
                ),
              ),
              const SizedBox(width: 12),
              OutlinedButton.icon(
                onPressed: isSyncing ? _cancelSync : null,
                icon: const Icon(Icons.stop_circle_outlined),
                label: const Text('Отмена'),
              ),
            ],
          ),
          const SizedBox(height: 20),
          Row(
            children: [
              const Expanded(
                child: Text(
                  'Журнал синхронизации',
                  style: TextStyle(
                    fontSize: 16,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
              TextButton.icon(
                onPressed: _controller.logEntries.isEmpty ? null : _copyLog,
                icon: const Icon(Icons.copy_outlined, size: 18),
                label: const Text('Копировать'),
              ),
            ],
          ),
          const SizedBox(height: 8),
          _SyncLogPanel(
            entries: _controller.logEntries,
            controller: _logController,
          ),
          if (_controller.errorMessage != null) ...[
            const SizedBox(height: 12),
            _MessageCard(
              message: _controller.errorMessage!,
              color: const Color(0xFFBE123C),
              icon: Icons.error_outline,
            ),
          ],
        ],
      ),
    );
  }
}

class _SyncProgressCard extends StatelessWidget {
  const _SyncProgressCard({
    required this.isSyncing,
    required this.isCancellationRequested,
    required this.message,
    required this.progress,
    required this.step,
    required this.totalSteps,
  });

  final bool isSyncing;
  final bool isCancellationRequested;
  final String message;
  final double progress;
  final int? step;
  final int? totalSteps;

  @override
  Widget build(BuildContext context) {
    final color = isCancellationRequested
        ? const Color(0xFFD97706)
        : isSyncing
            ? Theme.of(context).colorScheme.primary
            : const Color(0xFF15803D);
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Icon(
                  isSyncing ? Icons.sync : Icons.cloud_done_outlined,
                  color: color,
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Text(
                    message,
                    style: const TextStyle(fontWeight: FontWeight.w700),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 14),
            LinearProgressIndicator(
              value: isSyncing ? progress : (progress > 0 ? 1 : 0),
            ),
            if (step != null && totalSteps != null) ...[
              const SizedBox(height: 8),
              Text(
                '$step из $totalSteps',
                style: const TextStyle(color: Colors.black54, fontSize: 12),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

class _SyncLogPanel extends StatelessWidget {
  const _SyncLogPanel({required this.entries, required this.controller});

  final List<SyncLogEntry> entries;
  final ScrollController controller;

  @override
  Widget build(BuildContext context) {
    return Container(
      height: 230,
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: const Color(0xFF172033),
        borderRadius: BorderRadius.circular(12),
      ),
      child: entries.isEmpty
          ? const Align(
              alignment: Alignment.topLeft,
              child: Text(
                'Журнал появится после запуска синхронизации.',
                style: TextStyle(color: Color(0xFFCBD5E1)),
              ),
            )
          : ListView.separated(
              controller: controller,
              itemCount: entries.length,
              separatorBuilder: (_, __) => const SizedBox(height: 7),
              itemBuilder: (_, index) {
                final entry = entries[index];
                return Text(
                  '${entry.time}  ${entry.prefix} ${entry.message}',
                  style: TextStyle(
                    color: _logColor(entry.type),
                    fontFamily: 'monospace',
                    fontSize: 12,
                  ),
                );
              },
            ),
    );
  }

  static Color _logColor(SyncLogType type) => switch (type) {
        SyncLogType.info => const Color(0xFFE2E8F0),
        SyncLogType.success => const Color(0xFF86EFAC),
        SyncLogType.warning => const Color(0xFFFDE68A),
        SyncLogType.error => const Color(0xFFFDA4AF),
      };
}

class _MessageCard extends StatelessWidget {
  const _MessageCard({
    required this.message,
    required this.color,
    required this.icon,
  });

  final String message;
  final Color color;
  final IconData icon;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: color.withValues(alpha: .08),
        borderRadius: BorderRadius.circular(12),
      ),
      child: Row(
        children: [
          Icon(icon, color: color),
          const SizedBox(width: 10),
          Expanded(child: Text(message, style: TextStyle(color: color))),
        ],
      ),
    );
  }
}
