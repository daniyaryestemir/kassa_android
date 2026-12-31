import 'package:flutter/material.dart';
import 'package:mobile_scanner/mobile_scanner.dart';

import '../../../core/utils/scan_sound.dart';

/// Возвращает название добавленного товара или null, если код не найден.
typedef ScanHandler = String? Function(String barcode);

class BarcodeScannerScreen extends StatefulWidget {
  const BarcodeScannerScreen({
    super.key,
    this.continuous = false,
    this.onScan,
  });

  /// Камера остаётся открытой, а каждый новый штрихкод уходит в [onScan].
  final bool continuous;
  final ScanHandler? onScan;

  @override
  State<BarcodeScannerScreen> createState() => _BarcodeScannerScreenState();
}

class _BarcodeScannerScreenState extends State<BarcodeScannerScreen>
    with SingleTickerProviderStateMixin {
  /// Код принимается, только если пришёл в двух кадрах подряд: при быстром
  /// наведении первый кадр часто читается частично.
  static const _confirmWindow = Duration(milliseconds: 900);

  /// Пока принятый код не пропадал из кадра дольше этого времени, повторно
  /// он не добавляется — иначе удержание камеры на товаре удваивало бы его.
  static const _rearmGap = Duration(milliseconds: 900);

  final _controller = MobileScannerController(
    facing: CameraFacing.back,
    autoStart: false,
    // normal вместо noDuplicates: код приходит повторно, и его можно
    // перепроверить, прежде чем добавлять товар.
    detectionSpeed: DetectionSpeed.normal,
    detectionTimeoutMs: 250,
    cameraResolution: const Size(1920, 1080),
    formats: const [
      BarcodeFormat.ean13,
      BarcodeFormat.ean8,
      BarcodeFormat.code128,
      BarcodeFormat.code39,
      BarcodeFormat.upcA,
      BarcodeFormat.upcE,
      BarcodeFormat.itf14,
      BarcodeFormat.qrCode,
    ],
  );
  var _zoomApplied = false;
  var _hasScanned = false;
  var _scannedCount = 0;

  String? _pendingValue;
  DateTime? _pendingAt;
  var _pendingHits = 0;

  String? _acceptedValue;
  DateTime? _acceptedSeenAt;

  String? _lastAddedName;
  String? _lastErrorCode;

  late final AnimationController _scanLineController;

  @override
  void initState() {
    super.initState();
    _scanLineController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 2200),
    )..repeat(reverse: true);
    _startScanner();
  }

  Future<void> _startScanner() async {
    try {
      await _controller.start();
      await _applyDefaultZoom();
    } catch (_) {
      // Ошибка старта отобразится в errorBuilder.
    }
  }

  @override
  void dispose() {
    _scanLineController.dispose();
    _controller.dispose();
    super.dispose();
  }

  Future<void> _applyDefaultZoom() async {
    if (_zoomApplied) return;
    _zoomApplied = true;
    try {
      // Аналог веб-сканера: небольшой зум по умолчанию (примерно 2.3x на большинстве камер).
      // mobile_scanner использует шкалу 0.0..1.0, поэтому берём умеренное значение.
      await _controller.setZoomScale(0.33);
    } catch (_) {
      // На части устройств зум недоступен.
    }
  }

  void _onDetect(BarcodeCapture capture) {
    final value = _pickValue(capture);
    if (value == null) {
      return;
    }

    final now = DateTime.now();

    if (_acceptedValue == value &&
        _acceptedSeenAt != null &&
        now.difference(_acceptedSeenAt!) < _rearmGap) {
      _acceptedSeenAt = now;
      return;
    }
    _acceptedValue = null;

    final isSamePending = _pendingValue == value &&
        _pendingAt != null &&
        now.difference(_pendingAt!) <= _confirmWindow;
    _pendingHits = isSamePending ? _pendingHits + 1 : 1;
    _pendingValue = value;
    _pendingAt = now;

    if (_pendingHits < 2) {
      return;
    }

    _acceptedValue = value;
    _acceptedSeenAt = now;
    _pendingHits = 0;

    if (!widget.continuous) {
      if (_hasScanned) {
        return;
      }
      _hasScanned = true;
      ScanSound.playBeep();
      Navigator.of(context).pop(value);
      return;
    }

    final name = widget.onScan?.call(value);
    if (!mounted) {
      return;
    }
    if (name != null) {
      ScanSound.playBeep();
    }
    setState(() {
      if (name != null) {
        _scannedCount++;
        _lastAddedName = name;
        _lastErrorCode = null;
      } else {
        _lastAddedName = null;
        _lastErrorCode = value;
      }
    });
  }

  /// Если в кадре несколько кодов, предпочитаем тот, что уже видели в прошлом
  /// кадре, — так стабильный код перепроверяется, а случайный обрывок нет.
  String? _pickValue(BarcodeCapture capture) {
    String? fallback;
    for (final barcode in capture.barcodes) {
      final rawValue = barcode.rawValue?.trim();
      if (rawValue == null || rawValue.isEmpty) {
        continue;
      }
      if (rawValue == _pendingValue) {
        return rawValue;
      }
      fallback ??= rawValue;
    }
    return fallback;
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Colors.black,
      appBar: AppBar(
        title: Text(widget.continuous
            ? 'Серийное сканирование'
            : 'Сканирование штрихкода'),
        backgroundColor: Colors.black,
        foregroundColor: Colors.white,
        actions: [
          IconButton(
            onPressed: _controller.toggleTorch,
            icon: const Icon(Icons.flashlight_on_outlined),
            tooltip: 'Включить или выключить вспышку',
          ),
          IconButton(
            onPressed: _controller.switchCamera,
            icon: const Icon(Icons.cameraswitch_outlined),
            tooltip: 'Сменить камеру',
          ),
        ],
      ),
      body: Stack(
        fit: StackFit.expand,
        children: [
          MobileScanner(
            controller: _controller,
            onDetect: _onDetect,
            errorBuilder: (context, error) => Center(
              child: Padding(
                padding: const EdgeInsets.all(24),
                child: Text(
                  error.errorCode == MobileScannerErrorCode.permissionDenied
                      ? 'Разрешите доступ к камере в настройках телефона, чтобы сканировать штрихкоды.'
                      : 'Не удалось открыть камеру. Попробуйте ещё раз.',
                  textAlign: TextAlign.center,
                  style: const TextStyle(color: Colors.white, fontSize: 16),
                ),
              ),
            ),
          ),
          IgnorePointer(
            child: Center(
              child: Container(
                width: 300,
                height: 180,
                decoration: BoxDecoration(
                  border: Border.all(color: const Color(0xFF16A34A), width: 2.5),
                  borderRadius: BorderRadius.circular(16),
                ),
                child: ClipRRect(
                  borderRadius: BorderRadius.circular(13),
                  child: AnimatedBuilder(
                    animation: _scanLineController,
                    builder: (context, _) {
                      const topPad = 14.0;
                      const bottomPad = 14.0;
                      const travel = 180 - topPad - bottomPad - 2;
                      final top = topPad + (_scanLineController.value * travel);
                      return Stack(
                        children: [
                          Positioned(
                            left: 14,
                            right: 14,
                            top: top,
                            child: Container(
                              height: 2,
                              decoration: BoxDecoration(
                                boxShadow: const [
                                  BoxShadow(
                                    color: Color(0x99FF5252),
                                    blurRadius: 8,
                                  ),
                                ],
                                gradient: const LinearGradient(
                                  colors: [
                                    Colors.transparent,
                                    Color(0xFFFF5252),
                                    Colors.transparent,
                                  ],
                                ),
                              ),
                            ),
                          ),
                        ],
                      );
                    },
                  ),
                ),
              ),
            ),
          ),
          Align(
            alignment: const Alignment(0, 0.72),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 24),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  if (widget.continuous && _lastAddedName != null) ...[
                    _ScanFeedback(
                      icon: Icons.check_circle_outline,
                      color: const Color(0xFF16A34A),
                      text: 'Добавлен: $_lastAddedName',
                    ),
                    const SizedBox(height: 8),
                  ] else if (widget.continuous && _lastErrorCode != null) ...[
                    _ScanFeedback(
                      icon: Icons.error_outline,
                      color: const Color(0xFFDC2626),
                      text: 'Не найден: $_lastErrorCode',
                    ),
                    const SizedBox(height: 8),
                  ],
                  Text(
                    widget.continuous
                        ? 'Товары добавляются в чек. Закройте сканер, когда закончите.'
                        : 'Наведите камеру на штрихкод товара',
                    textAlign: TextAlign.center,
                    style: const TextStyle(color: Colors.white, fontSize: 16),
                  ),
                ],
              ),
            ),
          ),
          if (widget.continuous)
            Align(
              alignment: AlignmentDirectional.topStart,
              child: Padding(
                padding: const EdgeInsets.fromLTRB(16, 12, 16, 0),
                child: Container(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
                  decoration: BoxDecoration(
                    color: Colors.black.withValues(alpha: 0.6),
                    borderRadius: BorderRadius.circular(999),
                  ),
                  child: Text(
                    'Отсканировано: $_scannedCount',
                    style: const TextStyle(
                        color: Colors.white, fontWeight: FontWeight.w700),
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }
}

class _ScanFeedback extends StatelessWidget {
  const _ScanFeedback({
    required this.icon,
    required this.color,
    required this.text,
  });

  final IconData icon;
  final Color color;
  final String text;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
      decoration: BoxDecoration(
        color: Colors.black.withValues(alpha: 0.75),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: color, width: 1.5),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, color: color, size: 20),
          const SizedBox(width: 8),
          Flexible(
            child: Text(
              text,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                color: color,
                fontSize: 15,
                fontWeight: FontWeight.w700,
              ),
            ),
          ),
        ],
      ),
    );
  }
}
