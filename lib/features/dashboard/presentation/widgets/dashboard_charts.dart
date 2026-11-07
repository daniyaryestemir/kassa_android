import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../../data/dashboard_models.dart';

const dashboardSalesColor = Color(0xFF16A34A);
const dashboardProfitColor = Color(0xFF2563EB);

class DashboardLineChart extends StatelessWidget {
  const DashboardLineChart({
    required this.points,
    required this.repaintKey,
    this.height = 192,
    super.key,
  });

  final List<DashboardDailyPoint> points;
  final Object repaintKey;
  final double height;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      height: height,
      width: double.infinity,
      child: CustomPaint(
        painter: _LineChartPainter(points: points, repaintKey: repaintKey),
      ),
    );
  }
}

class _LineChartPainter extends CustomPainter {
  _LineChartPainter({required this.points, required this.repaintKey});

  final List<DashboardDailyPoint> points;
  final Object repaintKey;

  static const _gridColor = Color(0xFFE8EFEA);
  static const _zeroLineColor = Color(0xFFD3E0D7);
  static const _labelColor = Color(0xFF829087);

  @override
  void paint(Canvas canvas, Size size) {
    if (points.isEmpty) {
      return;
    }

    const leftGutter = 54.0;
    const rightPadding = 6.0;
    const topPadding = 8.0;
    const bottomPadding = 26.0;
    final plot = Rect.fromLTRB(
      leftGutter,
      topPadding,
      size.width - rightPadding,
      size.height - bottomPadding,
    );
    if (plot.width <= 0 || plot.height <= 0) {
      return;
    }

    var maxRaw = 0.0;
    var minRaw = 0.0;
    for (final point in points) {
      maxRaw = math.max(maxRaw, math.max(point.sales, point.profit));
      minRaw = math.min(minRaw, math.min(0.0, point.profit));
    }
    final maxValue = _niceCeiling(maxRaw <= 0 ? 1 : maxRaw);
    final minValue = minRaw < 0 ? -_niceCeiling(-minRaw) : 0.0;
    final range = math.max(maxValue - minValue, 1e-9);

    double xAt(int index) {
      if (points.length == 1) {
        return plot.center.dx;
      }
      return plot.left + plot.width * index / (points.length - 1);
    }

    double yAt(double value) =>
        plot.bottom - ((value - minValue) / range) * plot.height;

    final gridPaint = Paint()
      ..color = _gridColor
      ..strokeWidth = 1;
    const gridSteps = 4;
    for (var step = 0; step <= gridSteps; step++) {
      final value = minValue + range * step / gridSteps;
      final y = yAt(value);
      canvas.drawLine(Offset(plot.left, y), Offset(plot.right, y), gridPaint);
      _paintAxisLabel(canvas, _axisLabel(value), plot.left, y);
    }

    if (minValue < 0) {
      final zeroY = yAt(0);
      canvas.drawLine(
        Offset(plot.left, zeroY),
        Offset(plot.right, zeroY),
        Paint()
          ..color = _zeroLineColor
          ..strokeWidth = 1.2,
      );
    }

    Path lineFor(double Function(DashboardDailyPoint point) selector) {
      final path = Path();
      for (var index = 0; index < points.length; index++) {
        final x = xAt(index);
        final y = yAt(selector(points[index]));
        if (index == 0) {
          path.moveTo(x, y);
        } else {
          path.lineTo(x, y);
        }
      }
      return path;
    }

    final salesPath = lineFor((point) => point.sales);
    final profitPath = lineFor((point) => point.profit);
    final zeroY = yAt(0);

    final areaPath = Path.from(salesPath)
      ..lineTo(xAt(points.length - 1), zeroY)
      ..lineTo(xAt(0), zeroY)
      ..close();
    final areaPaint = Paint()
      ..shader = LinearGradient(
        begin: Alignment.topCenter,
        end: Alignment.bottomCenter,
        colors: [
          dashboardSalesColor.withValues(alpha: 0.24),
          dashboardSalesColor.withValues(alpha: 0.01),
        ],
      ).createShader(
        Rect.fromLTRB(plot.left, plot.top, plot.right, math.max(zeroY, plot.top)),
      );
    canvas.drawPath(areaPath, areaPaint);

    final profitPaint = Paint()
      ..color = dashboardProfitColor
      ..style = PaintingStyle.stroke
      ..strokeWidth = 2
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round;
    canvas.drawPath(profitPath, profitPaint);

    final salesPaint = Paint()
      ..color = dashboardSalesColor
      ..style = PaintingStyle.stroke
      ..strokeWidth = 2.6
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round;
    canvas.drawPath(salesPath, salesPaint);

    final showAllDots = points.length <= 8;
    for (var index = 0; index < points.length; index++) {
      final isLast = index == points.length - 1;
      if (!showAllDots && !isLast) {
        continue;
      }
      final point = points[index];
      if (isLast || point.profit != 0) {
        _paintDot(
          canvas,
          Offset(xAt(index), yAt(point.profit)),
          dashboardProfitColor,
          isLast ? 3.2 : 2.6,
        );
      }
      if (isLast || point.sales != 0) {
        _paintDot(
          canvas,
          Offset(xAt(index), yAt(point.sales)),
          dashboardSalesColor,
          isLast ? 3.6 : 2.8,
        );
      }
    }

    final labelIndices = points.length <= 7
        ? List<int>.generate(points.length, (index) => index)
        : <int>[0, 7, 14, 21, points.length - 1];
    for (final index in labelIndices) {
      if (index < 0 || index >= points.length) {
        continue;
      }
      _paintDateLabel(
        canvas,
        _dayLabel(points[index].date),
        xAt(index),
        plot.bottom + 8,
        size.width,
      );
    }
  }

  static void _paintAxisLabel(
    Canvas canvas,
    String text,
    double plotLeft,
    double y,
  ) {
    final painter = TextPainter(
      text: TextSpan(
        text: text,
        style: const TextStyle(
          fontSize: 10,
          fontWeight: FontWeight.w500,
          color: _labelColor,
        ),
      ),
      textDirection: TextDirection.ltr,
    )..layout();
    painter.paint(
      canvas,
      Offset(plotLeft - painter.width - 8, y - painter.height / 2),
    );
  }

  static void _paintDateLabel(
    Canvas canvas,
    String text,
    double centerX,
    double top,
    double chartWidth,
  ) {
    final painter = TextPainter(
      text: TextSpan(
        text: text,
        style: const TextStyle(
          fontSize: 10,
          fontWeight: FontWeight.w500,
          color: _labelColor,
        ),
      ),
      textDirection: TextDirection.ltr,
    )..layout();
    final maxLeft = math.max(0.0, chartWidth - painter.width);
    final left = (centerX - painter.width / 2).clamp(0.0, maxLeft);
    painter.paint(canvas, Offset(left, top));
  }

  static void _paintDot(Canvas canvas, Offset center, Color color, double radius) {
    canvas.drawCircle(center, radius, Paint()..color = Colors.white);
    canvas.drawCircle(
      center,
      radius,
      Paint()
        ..color = color
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.8,
    );
  }

  static String _dayLabel(DateTime date) {
    final day = date.day.toString().padLeft(2, '0');
    final month = date.month.toString().padLeft(2, '0');
    return '$day.$month';
  }

  static double _niceCeiling(double value) {
    if (value <= 0) {
      return 1;
    }
    final exponent = (math.log(value) / math.ln10).floor();
    final magnitude = math.pow(10, exponent).toDouble();
    final normalized = value / magnitude;
    final factor = normalized <= 1
        ? 1.0
        : normalized <= 2
            ? 2.0
            : normalized <= 5
                ? 5.0
                : 10.0;
    return factor * magnitude;
  }

  static String _axisLabel(double value) {
    final sign = value < 0 ? '-' : '';
    final absolute = value.abs();
    if (absolute >= 1000000) {
      return '$sign${_short(absolute / 1000000)} млн';
    }
    if (absolute >= 1000) {
      return '$sign${_short(absolute / 1000)} тыс.';
    }
    return '$sign${absolute.round()}';
  }

  static String _short(double value) {
    if (value >= 100) {
      return value.round().toString();
    }
    final text = value.toStringAsFixed(1).replaceAll('.', ',');
    return text.endsWith(',0') ? text.substring(0, text.length - 2) : text;
  }

  @override
  bool shouldRepaint(covariant _LineChartPainter oldDelegate) =>
      oldDelegate.repaintKey != repaintKey;
}

class DashboardDonutSlice {
  const DashboardDonutSlice({required this.value, required this.color});

  final double value;
  final Color color;
}

class DashboardDonutChart extends StatelessWidget {
  const DashboardDonutChart({
    required this.slices,
    required this.centerLabel,
    required this.centerValue,
    this.size = 136,
    this.strokeWidth = 19,
    super.key,
  });

  final List<DashboardDonutSlice> slices;
  final String centerLabel;
  final String centerValue;
  final double size;
  final double strokeWidth;

  @override
  Widget build(BuildContext context) {
    final activeCount = slices.where((slice) => slice.value > 0).length;
    return SizedBox(
      width: size,
      height: size,
      child: Stack(
        alignment: Alignment.center,
        children: [
          CustomPaint(
            size: Size.square(size),
            painter: _DonutPainter(
              slices: slices,
              activeCount: activeCount,
              strokeWidth: strokeWidth,
            ),
          ),
          SizedBox(
            width: size - strokeWidth * 2 - 24,
            child: FittedBox(
              fit: BoxFit.scaleDown,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    centerLabel,
                    style: const TextStyle(
                      fontSize: 10.5,
                      fontWeight: FontWeight.w500,
                      color: Color(0xFF7B8A80),
                    ),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    centerValue,
                    style: const TextStyle(
                      fontSize: 16,
                      fontWeight: FontWeight.w800,
                      color: Color(0xFF122019),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _DonutPainter extends CustomPainter {
  _DonutPainter({
    required this.slices,
    required this.activeCount,
    required this.strokeWidth,
  });

  final List<DashboardDonutSlice> slices;
  final int activeCount;
  final double strokeWidth;

  @override
  void paint(Canvas canvas, Size size) {
    final rect = Rect.fromCircle(
      center: size.center(Offset.zero),
      radius: (size.shortestSide - strokeWidth) / 2,
    );
    canvas.drawArc(
      rect,
      0,
      math.pi * 2,
      false,
      Paint()
        ..color = const Color(0xFFEEF3EF)
        ..style = PaintingStyle.stroke
        ..strokeWidth = strokeWidth,
    );

    final total =
        slices.fold<double>(0, (sum, slice) => sum + math.max(0, slice.value));
    if (total <= 0) {
      return;
    }

    final gap = activeCount > 1 ? 0.05 : 0.0;
    var start = -math.pi / 2;
    for (final slice in slices) {
      if (slice.value <= 0) {
        continue;
      }
      final sweep = math.pi * 2 * slice.value / total;
      canvas.drawArc(
        rect,
        start + gap / 2,
        math.max(0.0, sweep - gap),
        false,
        Paint()
          ..color = slice.color
          ..style = PaintingStyle.stroke
          ..strokeWidth = strokeWidth,
      );
      start += sweep;
    }
  }

  @override
  bool shouldRepaint(covariant _DonutPainter oldDelegate) => true;
}
