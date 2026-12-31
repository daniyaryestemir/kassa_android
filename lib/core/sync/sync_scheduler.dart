import 'dart:async';

import 'sync_controller.dart';

/// Runs one shared sync at a time while the application is open.
///
/// The UI always reads from SQLite; this service only refreshes that local
/// cache in the background. Android background execution after the app is
/// closed will be added separately with WorkManager.
class SyncScheduler {
  SyncScheduler({SyncController? controller})
      : _controller = controller ?? SyncController.instance;

  static const interval = Duration(minutes: 15);

  final SyncController _controller;
  Timer? _timer;

  void start() {
    _timer ??= Timer.periodic(interval, (_) => syncNow());
  }

  Future<void> syncNow() async {
    await _controller.syncAll(clearLog: false);
  }

  void dispose() {
    _timer?.cancel();
    _timer = null;
  }
}
