import 'package:flutter/material.dart';

import '../../../core/utils/formatters.dart';
import '../../../widgets/empty_view.dart';
import '../../../widgets/error_view.dart';
import '../../../widgets/loading_view.dart';
import '../data/otchety_local_data_source.dart';
import '../data/otchety_models.dart';

class OtchetyScreen extends StatefulWidget {
  const OtchetyScreen({super.key});

  @override
  State<OtchetyScreen> createState() => _OtchetyScreenState();
}

class _OtchetyScreenState extends State<OtchetyScreen> {
  final _dataSource = OtchetyLocalDataSource();
  final _searchController = TextEditingController();

  late DateTime _dateFrom;
  late DateTime _dateTo;
  late Future<OtchetyReport> _future;

  String _query = '';
  int _sortColumnIndex = 0;
  bool _sortAscending = true;

  @override
  void initState() {
    super.initState();
    final today = DateTime.now();
    _dateFrom = DateTime(today.year, today.month, today.day);
    _dateTo = _dateFrom;
    _future = _loadReport();
    _searchController.addListener(_onSearchChanged);
  }

  @override
  void dispose() {
    _searchController
      ..removeListener(_onSearchChanged)
      ..dispose();
    super.dispose();
  }

  Future<OtchetyReport> _loadReport() {
    return _dataSource.buildReport(dateFrom: _dateFrom, dateTo: _dateTo);
  }

  void _reload() {
    setState(() {
      _future = _loadReport();
    });
  }

  void _onSearchChanged() {
    final query = _searchController.text;
    if (query == _query) {
      return;
    }
    setState(() => _query = query);
  }

  Future<void> _pickDate({required bool from}) async {
    final picked = await showDatePicker(
      context: context,
      initialDate: from ? _dateFrom : _dateTo,
      firstDate: DateTime(2000),
      lastDate: DateTime(2100),
    );
    if (picked == null || !mounted) {
      return;
    }
    setState(() {
      if (from) {
        _dateFrom = picked;
        if (_dateTo.isBefore(picked)) {
          _dateTo = picked;
        }
      } else {
        _dateTo = picked;
        if (_dateFrom.isAfter(picked)) {
          _dateFrom = picked;
        }
      }
      _future = _loadReport();
    });
  }

  void _onSort(int columnIndex, bool ascending) {
    setState(() {
      _sortColumnIndex = columnIndex;
      _sortAscending = ascending;
    });
  }

  int _compareRows(OtchetyRow a, OtchetyRow b) {
    final result = switch (_sortColumnIndex) {
      0 => a.name.toLowerCase().compareTo(b.name.toLowerCase()),
      1 => a.quantity.compareTo(b.quantity),
      2 => a.avgCost.compareTo(b.avgCost),
      3 => a.totalCost.compareTo(b.totalCost),
      4 => a.avgSale.compareTo(b.avgSale),
      5 => a.totalSale.compareTo(b.totalSale),
      6 => a.avgProfit.compareTo(b.avgProfit),
      7 => a.totalProfit.compareTo(b.totalProfit),
      _ => 0,
    };
    if (result == 0) {
      return a.name.toLowerCase().compareTo(b.name.toLowerCase());
    }
    return _sortAscending ? result : -result;
  }

  List<OtchetyRow> _visibleRows(OtchetyReport report) {
    final query = _query.trim().toLowerCase();
    final rows = query.isEmpty
        ? List<OtchetyRow>.of(report.rows)
        : report.rows
            .where((row) => row.name.toLowerCase().contains(query))
            .toList();
    rows.sort(_compareRows);
    return rows;
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('Отчет по продажам'),
        actions: [
          IconButton(
            onPressed: _reload,
            icon: const Icon(Icons.refresh),
          ),
        ],
      ),
      body: Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 14, 16, 6),
            child: _PeriodCard(
              dateFrom: _dateFrom,
              dateTo: _dateTo,
              onPickFrom: () => _pickDate(from: true),
              onPickTo: () => _pickDate(from: false),
              onGenerate: _reload,
            ),
          ),
          Expanded(
            child: FutureBuilder<OtchetyReport>(
              future: _future,
              builder: (context, snapshot) {
                if (snapshot.connectionState != ConnectionState.done) {
                  return const LoadingView();
                }
                if (snapshot.hasError) {
                  return ErrorView(
                    message: snapshot.error.toString(),
                    onRetry: _reload,
                  );
                }

                final report = snapshot.data!;
                final rows = _visibleRows(report);

                return ListView(
                  padding: const EdgeInsets.fromLTRB(16, 6, 16, 24),
                  children: [
                    _TotalsWrap(report: report),
                    const SizedBox(height: 14),
                    TextField(
                      controller: _searchController,
                      textInputAction: TextInputAction.search,
                      decoration: InputDecoration(
                        hintText: 'Поиск по названию товара',
                        prefixIcon: const Icon(Icons.search),
                        suffixIcon: _query.isEmpty
                            ? null
                            : IconButton(
                                tooltip: 'Очистить',
                                onPressed: _searchController.clear,
                                icon: const Icon(Icons.close),
                              ),
                      ),
                    ),
                    const SizedBox(height: 10),
                    Row(
                      children: [
                        Text(
                          'Товаров: ${rows.length}',
                          style: const TextStyle(
                            color: Colors.black54,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                        const Spacer(),
                        Text(
                          'Чеков: ${report.checksCount}',
                          style: const TextStyle(
                            color: Colors.black54,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 8),
                    if (report.rows.isEmpty)
                      const Padding(
                        padding: EdgeInsets.only(top: 24),
                        child: EmptyView('За выбранный период данных нет'),
                      )
                    else if (rows.isEmpty)
                      const Padding(
                        padding: EdgeInsets.only(top: 24),
                        child: EmptyView('Товар не найден'),
                      )
                    else
                      _ReportTable(
                        rows: rows,
                        sortColumnIndex: _sortColumnIndex,
                        sortAscending: _sortAscending,
                        onSort: _onSort,
                      ),
                  ],
                );
              },
            ),
          ),
        ],
      ),
    );
  }
}

class _PeriodCard extends StatelessWidget {
  const _PeriodCard({
    required this.dateFrom,
    required this.dateTo,
    required this.onPickFrom,
    required this.onPickTo,
    required this.onGenerate,
  });

  final DateTime dateFrom;
  final DateTime dateTo;
  final VoidCallback onPickFrom;
  final VoidCallback onPickTo;
  final VoidCallback onGenerate;

  @override
  Widget build(BuildContext context) {
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Row(
          children: [
            Expanded(
              child: _DateButton(
                label: 'С',
                date: dateFrom,
                onTap: onPickFrom,
              ),
            ),
            const SizedBox(width: 8),
            Expanded(
              child: _DateButton(
                label: 'По',
                date: dateTo,
                onTap: onPickTo,
              ),
            ),
            const SizedBox(width: 8),
            FilledButton(
              onPressed: onGenerate,
              style: FilledButton.styleFrom(
                padding: const EdgeInsets.symmetric(
                  horizontal: 12,
                  vertical: 14,
                ),
                textStyle: const TextStyle(
                  fontSize: 13,
                  fontWeight: FontWeight.w600,
                ),
              ),
              child: const Text('Сформировать'),
            ),
          ],
        ),
      ),
    );
  }
}

class _DateButton extends StatelessWidget {
  const _DateButton({
    required this.label,
    required this.date,
    required this.onTap,
  });

  final String label;
  final DateTime date;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return OutlinedButton(
      onPressed: onTap,
      style: OutlinedButton.styleFrom(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 8),
        alignment: Alignment.centerLeft,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(10),
        ),
        side: BorderSide(color: Theme.of(context).colorScheme.outlineVariant),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(
            label,
            style: const TextStyle(fontSize: 10, color: Colors.black54),
          ),
          const SizedBox(height: 2),
          FittedBox(
            fit: BoxFit.scaleDown,
            alignment: Alignment.centerLeft,
            child: Text(
              _formatDate(date),
              style: const TextStyle(
                fontSize: 13,
                fontWeight: FontWeight.w700,
                color: Colors.black87,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _TotalsWrap extends StatelessWidget {
  const _TotalsWrap({required this.report});

  final OtchetyReport report;

  @override
  Widget build(BuildContext context) {
    const green = Color(0xFF4CAF50);
    const blue = Color(0xFF007BFF);

    return Wrap(
      spacing: 8,
      runSpacing: 8,
      children: [
        _TotalBadge(
          label: 'Поступления',
          value: _money(report.totalCost),
          color: green,
        ),
        _TotalBadge(
          label: 'Продажа',
          value: _money(report.totalSale),
          color: green,
        ),
        _TotalBadge(
          label: 'Прибыль',
          value: _money(report.totalProfit),
          color: green,
        ),
        _TotalBadge(
          label: 'Переводом',
          value: _money(report.cardTotal),
          color: blue,
        ),
        _TotalBadge(
          label: 'Наличные',
          value: _money(report.cashTotal),
          color: blue,
        ),
        _TotalBadge(
          label: 'В долг',
          value: _money(report.debtTotal),
          color: blue,
        ),
      ],
    );
  }
}

class _TotalBadge extends StatelessWidget {
  const _TotalBadge({
    required this.label,
    required this.value,
    required this.color,
  });

  final String label;
  final String value;
  final Color color;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
      decoration: BoxDecoration(
        color: color,
        borderRadius: BorderRadius.circular(8),
      ),
      child: Text(
        '$label: $value',
        style: const TextStyle(
          color: Colors.white,
          fontSize: 13,
          fontWeight: FontWeight.w600,
        ),
      ),
    );
  }
}

class _ReportTable extends StatelessWidget {
  const _ReportTable({
    required this.rows,
    required this.sortColumnIndex,
    required this.sortAscending,
    required this.onSort,
  });

  final List<OtchetyRow> rows;
  final int sortColumnIndex;
  final bool sortAscending;
  final void Function(int, bool) onSort;

  @override
  Widget build(BuildContext context) {
    return Card(
      clipBehavior: Clip.antiAlias,
      child: SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        child: DataTable(
          sortColumnIndex: sortColumnIndex,
          sortAscending: sortAscending,
          columnSpacing: 18,
          horizontalMargin: 14,
          dataRowMinHeight: 40,
          dataRowMaxHeight: 56,
          headingRowColor:
              const WidgetStatePropertyAll(Color(0xFFE8F5E9)),
          columns: [
            _column('Название', numeric: false),
            _column('Кол-во'),
            _column('Себестоимость'),
            _column('Общая себестоимость'),
            _column('Цена продажи средн.'),
            _column('Общая цена продажи'),
            _column('Прибыль средн.'),
            _column('Прибыль'),
          ],
          rows: [
            for (final row in rows)
              DataRow(
                cells: [
                  DataCell(Text(row.name)),
                  _numberCell('${_formatQuantity(row.quantity)} шт'),
                  _numberCell(_money(row.avgCost)),
                  _numberCell(_money(row.totalCost)),
                  _numberCell(_money(row.avgSale)),
                  _numberCell(_money(row.totalSale)),
                  _numberCell(_money(row.avgProfit)),
                  _numberCell(_money(row.totalProfit)),
                ],
              ),
          ],
        ),
      ),
    );
  }

  DataColumn _column(String label, {bool numeric = true}) {
    return DataColumn(
      label: Text(
        label,
        style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 12),
      ),
      numeric: numeric,
      onSort: onSort,
    );
  }

  DataCell _numberCell(String text) {
    return DataCell(
      Text(
        text,
        style: const TextStyle(fontSize: 12),
      ),
    );
  }
}

String _money(num value) => '${formatMoney(value)} ₸';

String _formatQuantity(double value) {
  if (value == value.roundToDouble()) {
    return value.toStringAsFixed(0);
  }
  return value.toStringAsFixed(2);
}

String _formatDate(DateTime value) {
  final day = value.day.toString().padLeft(2, '0');
  final month = value.month.toString().padLeft(2, '0');
  return '$day.$month.${value.year}';
}
