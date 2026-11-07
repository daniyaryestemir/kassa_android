import 'package:flutter/material.dart';

import '../../../widgets/error_view.dart';
import '../../../widgets/loading_view.dart';
import '../data/dashboard_models.dart';
import '../data/dashboard_repository.dart';
import 'widgets/dashboard_charts.dart';

const _darkText = Color(0xFF122019);
const _secondaryText = Color(0xFF6B7A71);
const _mutedText = Color(0xFF8A978F);
const _cardBorder = Color(0xFFE3EBE5);
const _dangerColor = Color(0xFFDC2626);
const _debtColor = Color(0xFFF59E0B);
const _bonusColor = Color(0xFF8B5CF6);
const _cashColor = dashboardSalesColor;
const _cardColor = dashboardProfitColor;

const _months = [
  'января',
  'февраля',
  'марта',
  'апреля',
  'мая',
  'июня',
  'июля',
  'августа',
  'сентября',
  'октября',
  'ноября',
  'декабря',
];

class DashboardScreen extends StatefulWidget {
  const DashboardScreen({super.key});

  @override
  State<DashboardScreen> createState() => _DashboardScreenState();
}

class _DashboardScreenState extends State<DashboardScreen> {
  final _repository = DashboardRepository();
  DashboardDataModel? _data;
  bool _isLoading = true;
  bool _isRefreshing = false;
  String? _errorMessage;
  DateTime? _lastSyncedAt;

  @override
  void initState() {
    super.initState();
    _loadDashboard();
  }

  Future<void> _loadDashboard({bool showLoading = true}) async {
    setState(() {
      _isLoading = showLoading;
      _isRefreshing = !showLoading;
      _errorMessage = null;
    });
    try {
      final result = await _repository.loadLocal();
      if (!mounted) {
        return;
      }
      setState(() {
        _data = result.data;
        _lastSyncedAt = result.lastSyncedAt;
      });
    } catch (error) {
      if (!mounted) {
        return;
      }
      setState(() => _errorMessage = error.toString());
      if (!showLoading && _data != null) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Не удалось обновить данные: $error')),
        );
      }
    } finally {
      if (mounted) {
        setState(() {
          _isLoading = false;
          _isRefreshing = false;
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final data = _data;
    return Scaffold(
      appBar: AppBar(
        title: const Text('Главная'),
        elevation: 0,
        backgroundColor: const Color(0xFF0F6B32),
        flexibleSpace: const DecoratedBox(
          decoration: BoxDecoration(
            gradient: LinearGradient(
              colors: [Color(0xFF0B5E2B), Color(0xFF15803D)],
              begin: Alignment.topLeft,
              end: Alignment.bottomRight,
            ),
          ),
        ),
        actions: [
          if (_isRefreshing)
            const Padding(
              padding: EdgeInsets.only(right: 16),
              child: Center(
                child: SizedBox(
                  width: 18,
                  height: 18,
                  child: CircularProgressIndicator(
                    strokeWidth: 2,
                    color: Colors.white,
                  ),
                ),
              ),
            )
          else
            IconButton(
              tooltip: 'Обновить',
              onPressed: () => _loadDashboard(showLoading: false),
              icon: const Icon(Icons.refresh_rounded),
            ),
          const SizedBox(width: 4),
        ],
      ),
      body: _isLoading
          ? const LoadingView()
          : data == null
              ? ErrorView(
                  message: _errorMessage ?? 'Нет данных для отображения',
                  onRetry: _loadDashboard,
                )
              : RefreshIndicator(
                  onRefresh: () => _loadDashboard(showLoading: false),
                  child: ListView(
                    physics: const AlwaysScrollableScrollPhysics(),
                    padding: const EdgeInsets.fromLTRB(16, 16, 16, 28),
                    children: [
                      Center(
                        child: ConstrainedBox(
                          constraints: const BoxConstraints(maxWidth: 1040),
                          child: _DashboardContent(
                            data: data,
                            lastSyncedAt: _lastSyncedAt,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
    );
  }
}

class _DashboardContent extends StatelessWidget {
  const _DashboardContent({required this.data, required this.lastSyncedAt});

  final DashboardDataModel data;
  final DateTime? lastSyncedAt;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _HeroCard(
          stats: data.stats,
          lastSyncedAt: lastSyncedAt,
        ),
        const SizedBox(height: 14),
        _MonthlyMetrics(stats: data.stats),
        const SizedBox(height: 14),
        _TrendCard(daily: data.daily, updatedAt: data.updatedAt),
        const SizedBox(height: 14),
        _ResponsiveRow(
          left: _PaymentsCard(stats: data.stats),
          right: _TopProductsCard(products: data.topProducts),
        ),
        const SizedBox(height: 14),
        _ResponsiveRow(
          left: _LowStockCard(
            stats: data.stats,
            products: data.lowStockProducts,
          ),
          right: _RecentChecksCard(checks: data.recentChecks),
        ),
      ],
    );
  }
}

class _HeroCard extends StatelessWidget {
  const _HeroCard({
    required this.stats,
    required this.lastSyncedAt,
  });

  final DashboardStatsModel stats;
  final DateTime? lastSyncedAt;

  @override
  Widget build(BuildContext context) {
    final now = DateTime.now();
    return Container(
      decoration: BoxDecoration(
        gradient: const LinearGradient(
          colors: [Color(0xFF0B5E2B), Color(0xFF15803D), Color(0xFF22A34F)],
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
        ),
        borderRadius: BorderRadius.circular(24),
        boxShadow: const [
          BoxShadow(
            color: Color(0x2E15803D),
            blurRadius: 24,
            offset: Offset(0, 10),
          ),
        ],
      ),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(24),
        child: Stack(
          children: [
            const Positioned(
              right: -50,
              top: -70,
              child: _Glow(size: 190, opacity: 0.08),
            ),
            const Positioned(
              right: 70,
              bottom: -85,
              child: _Glow(size: 160, opacity: 0.05),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(18, 18, 18, 16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      const Icon(
                        Icons.today_rounded,
                        size: 15,
                        color: Color(0xB3FFFFFF),
                      ),
                      const SizedBox(width: 6),
                      Expanded(
                        child: Text(
                          'Сегодня, ${_formatDayMonth(now)}',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            color: Color(0xCCFFFFFF),
                            fontSize: 12,
                            fontWeight: FontWeight.w500,
                          ),
                        ),
                      ),
                      _UpdatedChip(lastSyncedAt: lastSyncedAt),
                    ],
                  ),
                  const SizedBox(height: 20),
                  const Text(
                    'Продажи сегодня',
                    style: TextStyle(
                      color: Color(0xCCFFFFFF),
                      fontSize: 12.5,
                      fontWeight: FontWeight.w500,
                    ),
                  ),
                  const SizedBox(height: 4),
                  FittedBox(
                    fit: BoxFit.scaleDown,
                    alignment: Alignment.centerLeft,
                    child: Text.rich(
                      TextSpan(
                        children: [
                          TextSpan(
                            text: _formatAmount(stats.todaySalesTotal),
                            style: const TextStyle(
                              fontSize: 34,
                              fontWeight: FontWeight.w800,
                              color: Colors.white,
                              letterSpacing: -0.6,
                              height: 1.1,
                            ),
                          ),
                          const TextSpan(
                            text: ' ₸',
                            style: TextStyle(
                              fontSize: 20,
                              fontWeight: FontWeight.w600,
                              color: Color(0xCCFFFFFF),
                            ),
                          ),
                        ],
                      ),
                      maxLines: 1,
                    ),
                  ),
                  const SizedBox(height: 16),
                  Container(height: 1, color: const Color(0x2EFFFFFF)),
                  const SizedBox(height: 12),
                  Row(
                    children: [
                      Expanded(
                        child: _HeroStat(
                          label: 'Прибыль',
                          value: _formatMoney(stats.todayProfitTotal),
                        ),
                      ),
                      const _HeroDivider(),
                      Expanded(
                        child: _HeroStat(
                          label: 'Чеков',
                          value: '${stats.todayChecksCount}',
                        ),
                      ),
                      const _HeroDivider(),
                      Expanded(
                        child: _HeroStat(
                          label: 'Средний чек',
                          value: _formatMoney(stats.todayAverageCheck),
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _Glow extends StatelessWidget {
  const _Glow({required this.size, required this.opacity});

  final double size;
  final double opacity;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        color: Colors.white.withValues(alpha: opacity),
      ),
    );
  }
}

class _UpdatedChip extends StatelessWidget {
  const _UpdatedChip({required this.lastSyncedAt});

  final DateTime? lastSyncedAt;

  @override
  Widget build(BuildContext context) {
    final syncedAt = lastSyncedAt;
    return Tooltip(
      message: syncedAt == null
          ? 'Синхронизация ещё не выполнялась'
          : 'Последняя синхронизация: ${_formatFullDateTime(syncedAt)}',
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 5),
        decoration: BoxDecoration(
          color: const Color(0x1FFFFFFF),
          borderRadius: BorderRadius.circular(999),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Icon(
              Icons.sync_rounded,
              size: 12,
              color: Color(0xCCFFFFFF),
            ),
            const SizedBox(width: 4),
            Text(
              _formatSyncTime(syncedAt),
              style: const TextStyle(
                fontSize: 10.5,
                fontWeight: FontWeight.w600,
                color: Color(0xCCFFFFFF),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _HeroStat extends StatelessWidget {
  const _HeroStat({required this.label, required this.value});

  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          label,
          style: const TextStyle(
            fontSize: 10.5,
            fontWeight: FontWeight.w500,
            color: Color(0xB3FFFFFF),
          ),
        ),
        const SizedBox(height: 4),
        FittedBox(
          fit: BoxFit.scaleDown,
          alignment: Alignment.centerLeft,
          child: Text(
            value,
            maxLines: 1,
            style: const TextStyle(
              fontSize: 14,
              fontWeight: FontWeight.w700,
              color: Colors.white,
            ),
          ),
        ),
      ],
    );
  }
}

class _HeroDivider extends StatelessWidget {
  const _HeroDivider();

  @override
  Widget build(BuildContext context) {
    return Container(
      width: 1,
      height: 30,
      margin: const EdgeInsets.symmetric(horizontal: 10),
      color: const Color(0x2EFFFFFF),
    );
  }
}

class _MonthlyMetrics extends StatelessWidget {
  const _MonthlyMetrics({required this.stats});

  final DashboardStatsModel stats;

  @override
  Widget build(BuildContext context) {
    final checksLabel = stats.monthChecksCount == 0
        ? 'Чеков пока нет'
        : 'Чеков: ${stats.monthChecksCount}';
    final marginLabel = stats.monthSalesTotal <= 0
        ? 'Продаж пока нет'
        : 'Маржа ${_formatPercent(stats.monthMarginPercent)}';

    return LayoutBuilder(
      builder: (context, constraints) {
        final columns = constraints.maxWidth >= 760 ? 4 : 2;
        const gap = 12.0;
        final cardWidth =
            (constraints.maxWidth - gap * (columns - 1)) / columns;
        final cards = [
          _MetricCard(
            icon: Icons.calendar_month_rounded,
            color: dashboardSalesColor,
            title: 'Продажи за месяц',
            value: _formatMoney(stats.monthSalesTotal),
            subtitle: checksLabel,
          ),
          _MetricCard(
            icon: Icons.trending_up_rounded,
            color: dashboardProfitColor,
            title: 'Прибыль за месяц',
            value: _formatMoney(stats.monthProfitTotal),
            subtitle: marginLabel,
          ),
          _MetricCard(
            icon: Icons.inventory_2_rounded,
            color: _debtColor,
            title: 'Стоимость склада',
            value: _formatMoney(stats.stockCostTotal),
            subtitle: 'Позиций: ${stats.productsCount}',
          ),
          _MetricCard(
            icon: stats.lowStockCount > 0
                ? Icons.warning_amber_rounded
                : Icons.verified_rounded,
            color: stats.lowStockCount > 0 ? _dangerColor : dashboardSalesColor,
            title: 'Низкий остаток',
            value: '${stats.lowStockCount}',
            subtitle:
                stats.lowStockCount > 0 ? 'Нужно пополнить' : 'Всё в наличии',
          ),
        ];

        return Wrap(
          spacing: gap,
          runSpacing: gap,
          children: [
            for (final card in cards) SizedBox(width: cardWidth, child: card),
          ],
        );
      },
    );
  }
}

class _MetricCard extends StatelessWidget {
  const _MetricCard({
    required this.icon,
    required this.color,
    required this.title,
    required this.value,
    required this.subtitle,
  });

  final IconData icon;
  final Color color;
  final String title;
  final String value;
  final String subtitle;

  @override
  Widget build(BuildContext context) {
    return Container(
      height: 120,
      padding: const EdgeInsets.all(13),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: _cardBorder),
        boxShadow: const [
          BoxShadow(
            color: Color(0x080F172A),
            blurRadius: 14,
            offset: Offset(0, 5),
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Container(
            width: 30,
            height: 30,
            decoration: BoxDecoration(
              color: color.withValues(alpha: 0.12),
              borderRadius: BorderRadius.circular(9),
            ),
            child: Icon(icon, size: 17, color: color),
          ),
          const Spacer(),
          Text(
            title,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(
              fontSize: 10.5,
              fontWeight: FontWeight.w600,
              color: _secondaryText,
            ),
          ),
          const SizedBox(height: 3),
          FittedBox(
            fit: BoxFit.scaleDown,
            alignment: Alignment.centerLeft,
            child: Text(
              value,
              maxLines: 1,
              style: const TextStyle(
                fontSize: 18,
                fontWeight: FontWeight.w800,
                color: _darkText,
                height: 1.1,
              ),
            ),
          ),
          const SizedBox(height: 2),
          Text(
            subtitle,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              fontSize: 10,
              fontWeight: FontWeight.w500,
              color: color == _dangerColor ? _dangerColor : _mutedText,
            ),
          ),
        ],
      ),
    );
  }
}

class _TrendCard extends StatefulWidget {
  const _TrendCard({required this.daily, required this.updatedAt});

  final List<DashboardDailyPoint> daily;
  final DateTime updatedAt;

  @override
  State<_TrendCard> createState() => _TrendCardState();
}

class _TrendCardState extends State<_TrendCard> {
  int _days = 30;

  List<DashboardDailyPoint> _points() {
    if (_days >= widget.daily.length) {
      return widget.daily;
    }
    return widget.daily.sublist(widget.daily.length - _days);
  }

  @override
  Widget build(BuildContext context) {
    final points = _points();
    final salesTotal =
        points.fold<double>(0, (sum, point) => sum + point.sales);
    final profitTotal =
        points.fold<double>(0, (sum, point) => sum + point.profit);
    final hasData = points.any(
      (point) => point.sales != 0 || point.profit != 0,
    );

    return _SectionCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _CardHeading(
            title: 'Динамика продаж',
            subtitle: 'За последние $_days дней',
            trailing: _SegmentedToggle(
              items: const ['7 дней', '30 дней'],
              selectedIndex: _days == 7 ? 0 : 1,
              onChanged: (index) => setState(() => _days = index == 0 ? 7 : 30),
            ),
          ),
          const SizedBox(height: 14),
          Wrap(
            spacing: 16,
            runSpacing: 6,
            children: [
              _LegendItem(
                color: dashboardSalesColor,
                label: 'Продажи',
                value: _formatMoney(salesTotal),
              ),
              _LegendItem(
                color: dashboardProfitColor,
                label: 'Прибыль',
                value: _formatMoney(profitTotal),
              ),
            ],
          ),
          const SizedBox(height: 10),
          if (hasData)
            AnimatedSwitcher(
              duration: const Duration(milliseconds: 220),
              child: DashboardLineChart(
                key: ValueKey('chart-$_days'),
                points: points,
                repaintKey: '${widget.updatedAt.millisecondsSinceEpoch}-$_days',
              ),
            )
          else
            _EmptyBlock(
              icon: Icons.query_stats_rounded,
              message: 'За последние $_days дней продаж нет',
              height: 192,
            ),
        ],
      ),
    );
  }
}

class _LegendItem extends StatelessWidget {
  const _LegendItem({
    required this.color,
    required this.label,
    required this.value,
  });

  final Color color;
  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Container(
          width: 8,
          height: 8,
          decoration: BoxDecoration(color: color, shape: BoxShape.circle),
        ),
        const SizedBox(width: 6),
        Text(
          label,
          style: const TextStyle(
            fontSize: 11,
            fontWeight: FontWeight.w500,
            color: _secondaryText,
          ),
        ),
        const SizedBox(width: 5),
        Text(
          value,
          style: const TextStyle(
            fontSize: 11.5,
            fontWeight: FontWeight.w700,
            color: _darkText,
          ),
        ),
      ],
    );
  }
}

class _SegmentedToggle extends StatelessWidget {
  const _SegmentedToggle({
    required this.items,
    required this.selectedIndex,
    required this.onChanged,
    this.expanded = false,
  });

  final List<String> items;
  final int selectedIndex;
  final ValueChanged<int> onChanged;
  final bool expanded;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(3),
      decoration: BoxDecoration(
        color: const Color(0xFFF0F5F1),
        borderRadius: BorderRadius.circular(10),
      ),
      child: Row(
        mainAxisSize: expanded ? MainAxisSize.max : MainAxisSize.min,
        children: [
          for (var index = 0; index < items.length; index++) _segment(index),
        ],
      ),
    );
  }

  Widget _segment(int index) {
    final selected = index == selectedIndex;
    final segment = GestureDetector(
      onTap: () => onChanged(index),
      behavior: HitTestBehavior.opaque,
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 160),
        curve: Curves.easeOut,
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
        decoration: BoxDecoration(
          color: selected ? Colors.white : Colors.transparent,
          borderRadius: BorderRadius.circular(8),
          boxShadow: selected
              ? const [
                  BoxShadow(
                    color: Color(0x140F172A),
                    blurRadius: 6,
                    offset: Offset(0, 2),
                  ),
                ]
              : null,
        ),
        child: Text(
          items[index],
          textAlign: TextAlign.center,
          style: TextStyle(
            fontSize: 11,
            fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
            color: selected ? _darkText : const Color(0xFF7B8A80),
          ),
        ),
      ),
    );
    return expanded ? Expanded(child: segment) : segment;
  }
}

class _ResponsiveRow extends StatelessWidget {
  const _ResponsiveRow({required this.left, required this.right});

  final Widget left;
  final Widget right;

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        if (constraints.maxWidth < 760) {
          return Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              left,
              const SizedBox(height: 14),
              right,
            ],
          );
        }
        return Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Expanded(child: left),
            const SizedBox(width: 14),
            Expanded(child: right),
          ],
        );
      },
    );
  }
}

class _SectionCard extends StatelessWidget {
  const _SectionCard({required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: _cardBorder),
        boxShadow: const [
          BoxShadow(
            color: Color(0x0A0F172A),
            blurRadius: 18,
            offset: Offset(0, 6),
          ),
        ],
      ),
      child: child,
    );
  }
}

class _CardHeading extends StatelessWidget {
  const _CardHeading({
    required this.title,
    this.subtitle,
    this.icon,
    this.iconColor,
    this.trailing,
  });

  final String title;
  final String? subtitle;
  final IconData? icon;
  final Color? iconColor;
  final Widget? trailing;

  @override
  Widget build(BuildContext context) {
    return Row(
      crossAxisAlignment: CrossAxisAlignment.center,
      children: [
        if (icon != null) ...[
          Container(
            width: 36,
            height: 36,
            decoration: BoxDecoration(
              color: (iconColor ?? _secondaryText).withValues(alpha: 0.12),
              borderRadius: BorderRadius.circular(11),
            ),
            child: Icon(icon, size: 19, color: iconColor ?? _secondaryText),
          ),
          const SizedBox(width: 10),
        ],
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                title,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(
                  fontSize: 15,
                  fontWeight: FontWeight.w700,
                  color: _darkText,
                ),
              ),
              if (subtitle != null) ...[
                const SizedBox(height: 2),
                Text(
                  subtitle!,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    fontSize: 11,
                    fontWeight: FontWeight.w500,
                    color: _secondaryText,
                  ),
                ),
              ],
            ],
          ),
        ),
        if (trailing != null) ...[
          const SizedBox(width: 8),
          trailing!,
        ],
      ],
    );
  }
}

class _PaymentsCard extends StatelessWidget {
  const _PaymentsCard({required this.stats});

  final DashboardStatsModel stats;

  @override
  Widget build(BuildContext context) {
    final slices = [
      _PaymentSlice('Наличные', stats.todayCashTotal, _cashColor),
      _PaymentSlice('Карта', stats.todayCardTotal, _cardColor),
      _PaymentSlice('В долг', stats.todayDebtTotal, _debtColor),
      _PaymentSlice('Бонусы', stats.todayBonusTotal, _bonusColor),
    ];
    final total = slices.fold<double>(
      0,
      (sum, slice) => sum + (slice.value > 0 ? slice.value : 0),
    );
    final subtitle = stats.todayItemsQuantity > 0
        ? 'Продано ${_formatQuantity(stats.todayItemsQuantity)} ед.'
        : 'За сегодня';

    return _SectionCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _CardHeading(
            title: 'Оплаты сегодня',
            subtitle: subtitle,
            icon: Icons.account_balance_wallet_rounded,
            iconColor: _cardColor,
          ),
          const SizedBox(height: 16),
          if (total <= 0)
            _EmptyBlock(
              icon: Icons.payments_outlined,
              message: 'Сегодня ещё нет оплат',
              height: 172,
            )
          else
            LayoutBuilder(
              builder: (context, constraints) {
                final wide = constraints.maxWidth >= 380;
                final donut = DashboardDonutChart(
                  slices: [
                    for (final slice in slices)
                      DashboardDonutSlice(
                        value: slice.value,
                        color: slice.color,
                      ),
                  ],
                  centerLabel: 'Всего',
                  centerValue: _formatMoney(total),
                );
                final legend = Column(
                  children: [
                    for (var index = 0; index < slices.length; index++) ...[
                      if (index > 0) const SizedBox(height: 9),
                      _PaymentLegendRow(slice: slices[index], total: total),
                    ],
                  ],
                );
                if (wide) {
                  return Row(
                    children: [
                      donut,
                      const SizedBox(width: 18),
                      Expanded(child: legend),
                    ],
                  );
                }
                return Column(
                  children: [
                    Center(child: donut),
                    const SizedBox(height: 16),
                    legend,
                  ],
                );
              },
            ),
        ],
      ),
    );
  }
}

class _PaymentSlice {
  const _PaymentSlice(this.label, this.value, this.color);

  final String label;
  final double value;
  final Color color;
}

class _PaymentLegendRow extends StatelessWidget {
  const _PaymentLegendRow({required this.slice, required this.total});

  final _PaymentSlice slice;
  final double total;

  @override
  Widget build(BuildContext context) {
    final percent = total <= 0 || slice.value <= 0
        ? 0
        : (slice.value / total * 100).round();
    return Row(
      children: [
        Container(
          width: 8,
          height: 8,
          decoration: BoxDecoration(color: slice.color, shape: BoxShape.circle),
        ),
        const SizedBox(width: 7),
        Expanded(
          child: Text(
            slice.label,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(
              fontSize: 11.5,
              fontWeight: FontWeight.w500,
              color: _secondaryText,
            ),
          ),
        ),
        const SizedBox(width: 6),
        ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 116),
          child: FittedBox(
            fit: BoxFit.scaleDown,
            alignment: Alignment.centerRight,
            child: Text(
              _formatMoney(slice.value),
              style: const TextStyle(
                fontSize: 11.5,
                fontWeight: FontWeight.w700,
                color: _darkText,
              ),
            ),
          ),
        ),
        const SizedBox(width: 8),
        SizedBox(
          width: 32,
          child: Text(
            '$percent%',
            textAlign: TextAlign.right,
            style: const TextStyle(
              fontSize: 10,
              fontWeight: FontWeight.w500,
              color: _mutedText,
            ),
          ),
        ),
      ],
    );
  }
}

enum _TopMetric { quantity, revenue, profit }

class _TopProductsCard extends StatefulWidget {
  const _TopProductsCard({required this.products});

  final List<DashboardTopProductModel> products;

  @override
  State<_TopProductsCard> createState() => _TopProductsCardState();
}

class _TopProductsCardState extends State<_TopProductsCard> {
  _TopMetric _metric = _TopMetric.quantity;

  double _valueFor(DashboardTopProductModel product) {
    switch (_metric) {
      case _TopMetric.quantity:
        return product.quantity;
      case _TopMetric.revenue:
        return product.revenue;
      case _TopMetric.profit:
        return product.profit;
    }
  }

  String _displayValue(double value) {
    if (_metric == _TopMetric.quantity) {
      return '${_formatQuantity(value)} шт.';
    }
    return _formatMoney(value);
  }

  @override
  Widget build(BuildContext context) {
    final sorted = List<DashboardTopProductModel>.from(widget.products)
      ..sort((a, b) {
        final byValue = _valueFor(b).compareTo(_valueFor(a));
        return byValue != 0
            ? byValue
            : a.name.toLowerCase().compareTo(b.name.toLowerCase());
      });
    final top = sorted.take(5).toList(growable: false);
    final maxValue = top.isEmpty ? 0.0 : _valueFor(top.first);

    return _SectionCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const _CardHeading(
            title: 'Топ товаров',
            subtitle: 'За последние 30 дней',
            icon: Icons.local_fire_department_rounded,
            iconColor: _debtColor,
          ),
          const SizedBox(height: 12),
          _SegmentedToggle(
            items: const ['Кол-во', 'Выручка', 'Прибыль'],
            selectedIndex: _metric.index,
            onChanged: (index) =>
                setState(() => _metric = _TopMetric.values[index]),
            expanded: true,
          ),
          const SizedBox(height: 14),
          if (top.isEmpty)
            _EmptyBlock(
              icon: Icons.local_mall_outlined,
              message: 'За последние 30 дней продаж нет',
              height: 172,
            )
          else
            ...List<Widget>.generate(top.length, (index) {
              final product = top[index];
              final value = _valueFor(product);
              return Padding(
                padding: EdgeInsets.only(top: index == 0 ? 0 : 12),
                child: _TopProductRow(
                  rank: index + 1,
                  name: product.name,
                  displayValue: _displayValue(value),
                  ratio: maxValue <= 0 || value <= 0
                      ? 0
                      : (value / maxValue).clamp(0.0, 1.0),
                  negative: value < 0,
                ),
              );
            }),
        ],
      ),
    );
  }
}

class _TopProductRow extends StatelessWidget {
  const _TopProductRow({
    required this.rank,
    required this.name,
    required this.displayValue,
    required this.ratio,
    required this.negative,
  });

  final int rank;
  final String name;
  final String displayValue;
  final double ratio;
  final bool negative;

  @override
  Widget build(BuildContext context) {
    final barColor = negative
        ? _dangerColor
        : dashboardSalesColor.withValues(
            alpha: 1.0 - (rank - 1) * 0.12,
          );
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Container(
          width: 24,
          height: 24,
          alignment: Alignment.center,
          decoration: BoxDecoration(
            color:
                rank == 1 ? const Color(0xFFE6F7EC) : const Color(0xFFF2F6F3),
            borderRadius: BorderRadius.circular(8),
          ),
          child: Text(
            '$rank',
            style: TextStyle(
              fontSize: 11,
              fontWeight: FontWeight.w800,
              color: rank == 1 ? dashboardSalesColor : _secondaryText,
            ),
          ),
        ),
        const SizedBox(width: 10),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  Expanded(
                    child: Text(
                      name,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        fontSize: 12.5,
                        fontWeight: FontWeight.w600,
                        color: _darkText,
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Text(
                    displayValue,
                    style: TextStyle(
                      fontSize: 12.5,
                      fontWeight: FontWeight.w700,
                      color: negative ? _dangerColor : _darkText,
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 6),
              ClipRRect(
                borderRadius: BorderRadius.circular(99),
                child: LinearProgressIndicator(
                  value: ratio,
                  minHeight: 6,
                  backgroundColor: const Color(0xFFEEF3EF),
                  valueColor: AlwaysStoppedAnimation<Color>(barColor),
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }
}

class _LowStockCard extends StatelessWidget {
  const _LowStockCard({required this.stats, required this.products});

  final DashboardStatsModel stats;
  final List<DashboardLowStockProductModel> products;

  @override
  Widget build(BuildContext context) {
    final hasLowStock = stats.lowStockCount > 0;
    final accent = hasLowStock ? _dangerColor : dashboardSalesColor;
    return _SectionCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _CardHeading(
            title: 'Низкие остатки',
            subtitle: 'Остаток 5 и меньше',
            icon: Icons.inventory_rounded,
            iconColor: accent,
            trailing: Container(
              padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 5),
              decoration: BoxDecoration(
                color: accent.withValues(alpha: 0.10),
                borderRadius: BorderRadius.circular(999),
              ),
              child: Text(
                '${stats.lowStockCount}',
                style: TextStyle(
                  fontSize: 11,
                  fontWeight: FontWeight.w800,
                  color: accent,
                ),
              ),
            ),
          ),
          const SizedBox(height: 8),
          if (products.isEmpty)
            _EmptyBlock(
              icon: Icons.verified_outlined,
              message: 'Все товары в наличии',
              height: 148,
            )
          else ...[
            for (var index = 0; index < products.length; index++)
              _LowStockRow(
                product: products[index],
                showDivider: index < products.length - 1,
              ),
            if (stats.lowStockCount > products.length)
              Padding(
                padding: const EdgeInsets.only(top: 6),
                child: Text(
                  'И ещё ${stats.lowStockCount - products.length}',
                  style: const TextStyle(
                    fontSize: 10.5,
                    fontWeight: FontWeight.w500,
                    color: _mutedText,
                  ),
                ),
              ),
          ],
        ],
      ),
    );
  }
}

class _LowStockRow extends StatelessWidget {
  const _LowStockRow({required this.product, required this.showDivider});

  final DashboardLowStockProductModel product;
  final bool showDivider;

  @override
  Widget build(BuildContext context) {
    final low = product.stock <= 0;
    final accent = low ? _dangerColor : _debtColor;
    return Container(
      padding: const EdgeInsets.symmetric(vertical: 9),
      decoration: BoxDecoration(
        border: showDivider
            ? const Border(
                bottom: BorderSide(color: Color(0xFFF0F4F1)),
              )
            : null,
      ),
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  product.name,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    fontSize: 12.5,
                    fontWeight: FontWeight.w600,
                    color: _darkText,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  _formatMoney(product.retailPrice),
                  style: const TextStyle(
                    fontSize: 10.5,
                    fontWeight: FontWeight.w500,
                    color: _mutedText,
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(width: 10),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
            decoration: BoxDecoration(
              color: accent.withValues(alpha: 0.10),
              borderRadius: BorderRadius.circular(8),
            ),
            child: Text(
              '${_formatQuantity(product.stock)} шт.',
              style: TextStyle(
                fontSize: 10.5,
                fontWeight: FontWeight.w700,
                color: accent,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _RecentChecksCard extends StatelessWidget {
  const _RecentChecksCard({required this.checks});

  final List<DashboardRecentCheckModel> checks;

  @override
  Widget build(BuildContext context) {
    return _SectionCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const _CardHeading(
            title: 'Последние чеки',
            subtitle: 'За последние 30 дней',
            icon: Icons.receipt_long_rounded,
            iconColor: _cardColor,
          ),
          const SizedBox(height: 8),
          if (checks.isEmpty)
            _EmptyBlock(
              icon: Icons.receipt_outlined,
              message: 'Чеков пока нет',
              height: 148,
            )
          else
            for (var index = 0; index < checks.length; index++)
              _RecentCheckRow(
                check: checks[index],
                showDivider: index < checks.length - 1,
              ),
        ],
      ),
    );
  }
}

class _RecentCheckRow extends StatelessWidget {
  const _RecentCheckRow({required this.check, required this.showDivider});

  final DashboardRecentCheckModel check;
  final bool showDivider;

  @override
  Widget build(BuildContext context) {
    final color = _paymentColor(check.paymentMethod);
    final shortUuid = _shortUuid(check.uuid);
    return Container(
      padding: const EdgeInsets.symmetric(vertical: 9),
      decoration: BoxDecoration(
        border: showDivider
            ? const Border(
                bottom: BorderSide(color: Color(0xFFF0F4F1)),
              )
            : null,
      ),
      child: Row(
        children: [
          Container(
            width: 34,
            height: 34,
            decoration: BoxDecoration(
              color: color.withValues(alpha: 0.12),
              borderRadius: BorderRadius.circular(10),
            ),
            child: Icon(
              _paymentIcon(check.paymentMethod),
              size: 18,
              color: color,
            ),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  shortUuid.isEmpty ? 'Чек' : 'Чек $shortUuid',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    fontSize: 12.5,
                    fontWeight: FontWeight.w600,
                    color: _darkText,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  '${_formatCheckDate(check.createdAt)} · '
                  '${_paymentLabel(check.paymentMethod)}',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    fontSize: 10.5,
                    fontWeight: FontWeight.w500,
                    color: _mutedText,
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(width: 8),
          Column(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 108),
                child: FittedBox(
                  fit: BoxFit.scaleDown,
                  alignment: Alignment.centerRight,
                  child: Text(
                    _formatMoney(check.total),
                    style: const TextStyle(
                      fontSize: 12.5,
                      fontWeight: FontWeight.w700,
                      color: _darkText,
                    ),
                  ),
                ),
              ),
              const SizedBox(height: 2),
              Text(
                '${_formatQuantity(check.itemsCount)} шт.',
                style: const TextStyle(
                  fontSize: 10,
                  fontWeight: FontWeight.w500,
                  color: _mutedText,
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _EmptyBlock extends StatelessWidget {
  const _EmptyBlock({
    required this.icon,
    required this.message,
    this.height = 160,
  });

  final IconData icon;
  final String message;
  final double height;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      height: height,
      child: Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icon, size: 30, color: const Color(0xFFA3B3A9)),
            const SizedBox(height: 8),
            Text(
              message,
              textAlign: TextAlign.center,
              style: const TextStyle(
                fontSize: 12,
                fontWeight: FontWeight.w500,
                color: _secondaryText,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

String _formatAmount(num value) {
  final rounded = value.round();
  final digits = rounded.abs().toString();
  final grouped = digits.replaceAllMapped(
    RegExp(r'\B(?=(\d{3})+(?!\d))'),
    (match) => ' ',
  );
  return '${rounded < 0 ? '-' : ''}$grouped';
}

String _formatMoney(num value) => '${_formatAmount(value)} ₸';

String _formatQuantity(num value) {
  if ((value - value.round()).abs() < 0.005) {
    return value.round().toString();
  }
  final text = value.toStringAsFixed(2).replaceAll('.', ',');
  return text.replaceFirst(RegExp(r',?0+$'), '');
}

String _formatPercent(double value) {
  if (!value.isFinite || value <= 0) {
    return '0%';
  }
  final digits = value >= 10 ? 0 : 1;
  return '${value.toStringAsFixed(digits).replaceAll('.', ',')}%';
}

String _formatTime(DateTime value) {
  final hour = value.hour.toString().padLeft(2, '0');
  final minute = value.minute.toString().padLeft(2, '0');
  return '$hour:$minute';
}

String _formatSyncTime(DateTime? value) {
  if (value == null) return 'нет синхронизации';
  final now = DateTime.now();
  final days = DateTime(now.year, now.month, now.day)
      .difference(DateTime(value.year, value.month, value.day))
      .inDays;
  if (days <= 0) return _formatTime(value);
  if (days == 1) return 'вчера, ${_formatTime(value)}';
  return '${value.day}.${value.month}, ${_formatTime(value)}';
}

String _formatFullDateTime(DateTime value) =>
    '${value.day.toString().padLeft(2, '0')}.'
    '${value.month.toString().padLeft(2, '0')}.'
    '${value.year}, ${_formatTime(value)}';

String _formatDayMonth(DateTime value) =>
    '${value.day} ${_months[value.month - 1]}';

String _formatCheckDate(DateTime value) {
  final now = DateTime.now();
  final today = DateTime(now.year, now.month, now.day);
  final date = DateTime(value.year, value.month, value.day);
  final difference = today.difference(date).inDays;
  final time = _formatTime(value);
  if (difference == 0) {
    return 'Сегодня, $time';
  }
  if (difference == 1) {
    return 'Вчера, $time';
  }
  final day = value.day.toString().padLeft(2, '0');
  final month = value.month.toString().padLeft(2, '0');
  return '$day.$month, $time';
}

String _shortUuid(String uuid) {
  final value = uuid.trim();
  if (value.isEmpty) {
    return '';
  }
  return (value.length > 6 ? value.substring(0, 6) : value).toUpperCase();
}

String _paymentLabel(String method) {
  switch (method) {
    case 'cash':
      return 'Наличные';
    case 'card':
      return 'Карта';
    case 'mixed':
      return 'Смешанный';
    case 'debt':
      return 'В долг';
    case 'bonus':
      return 'Бонусы';
    default:
      return 'Чек';
  }
}

IconData _paymentIcon(String method) {
  switch (method) {
    case 'cash':
      return Icons.payments_rounded;
    case 'card':
      return Icons.credit_card_rounded;
    case 'mixed':
      return Icons.account_balance_wallet_rounded;
    case 'debt':
      return Icons.schedule_rounded;
    case 'bonus':
      return Icons.stars_rounded;
    default:
      return Icons.receipt_long_rounded;
  }
}

Color _paymentColor(String method) {
  switch (method) {
    case 'cash':
      return _cashColor;
    case 'card':
      return _cardColor;
    case 'mixed':
      return const Color(0xFF0F766E);
    case 'debt':
      return _debtColor;
    case 'bonus':
      return _bonusColor;
    default:
      return _mutedText;
  }
}
