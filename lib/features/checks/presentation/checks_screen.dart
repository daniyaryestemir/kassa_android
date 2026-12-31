import 'package:flutter/material.dart';

import '../../../core/utils/formatters.dart';
import '../../../widgets/empty_view.dart';
import '../../../widgets/error_view.dart';
import '../../../widgets/loading_view.dart';
import '../data/check_history_local_data_source.dart';
import '../data/check_history_models.dart';

/// Sales history with the same columns and colours as the Windows
/// `istoria_prodazh.py`: date, debtor, debt, bonuses, cash, card, total,
/// change and a profit column that is unlocked with the desktop password.
class ChecksScreen extends StatefulWidget {
  const ChecksScreen({super.key});

  @override
  State<ChecksScreen> createState() => _ChecksScreenState();
}

class _ChecksScreenState extends State<ChecksScreen> {
  static const _profitPassword = '7777';

  final _dataSource = CheckHistoryLocalDataSource();
  final _searchController = TextEditingController();

  late DateTime _dateFrom;
  late DateTime _dateTo;
  late Future<List<CheckHistoryEntry>> _future;

  String _query = '';
  int _sortColumnIndex = 0;
  bool _sortAscending = false;
  bool _profitVisible = false;
  int? _checksCount;

  @override
  void initState() {
    super.initState();
    final today = DateTime.now();
    _dateFrom = DateTime(today.year, today.month, today.day);
    _dateTo = _dateFrom;
    _future = _loadChecks();
    _searchController.addListener(_onSearchChanged);
  }

  @override
  void dispose() {
    _searchController
      ..removeListener(_onSearchChanged)
      ..dispose();
    super.dispose();
  }

  Future<List<CheckHistoryEntry>> _loadChecks() async {
    final entries = await _dataSource.loadChecks(dateFrom: _dateFrom, dateTo: _dateTo);
    if (mounted) {
      setState(() => _checksCount = entries.length);
    }
    return entries;
  }

  void _reload() {
    setState(() {
      _future = _loadChecks();
    });
  }

  Future<void> _refresh() async {
    final future = _loadChecks();
    setState(() => _future = future);
    try {
      await future;
    } catch (_) {
      // The FutureBuilder shows the error.
    }
  }

  void _onSearchChanged() {
    if (_searchController.text == _query) return;
    setState(() => _query = _searchController.text);
  }

  Future<void> _pickDate({required bool from}) async {
    final picked = await showDatePicker(
      context: context,
      initialDate: from ? _dateFrom : _dateTo,
      firstDate: DateTime(2000),
      lastDate: DateTime(2100),
    );
    if (picked == null || !mounted) return;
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
      _future = _loadChecks();
    });
  }

  Future<void> _toggleProfit() async {
    if (_profitVisible) {
      setState(() {
        final field = _sortField(_sortColumnIndex);
        _profitVisible = false;
        if (field == _SortField.profit) {
          _sortColumnIndex = 0;
          _sortAscending = false;
        } else if (_sortColumnIndex > 5) {
          _sortColumnIndex -= 1;
        }
      });
      return;
    }

    final password = await _askProfitPassword();
    if (!mounted || password == null) return;
    if (password == _profitPassword) {
      setState(() {
        if (_sortColumnIndex > 4) {
          _sortColumnIndex += 1;
        }
        _profitVisible = true;
      });
    } else {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Неверный пароль')),
      );
    }
  }

  Future<String?> _askProfitPassword() => showDialog<String>(
        context: context,
        builder: (_) => const _ProfitPasswordDialog(),
      );

  void _onSort(int columnIndex, bool ascending) {
    setState(() {
      _sortColumnIndex = columnIndex;
      _sortAscending = ascending;
    });
  }

  int _compareEntries(CheckHistoryEntry a, CheckHistoryEntry b) {
    final field = _sortField(_sortColumnIndex);
    final result = switch (field) {
      _SortField.date =>
        (a.dateTime ?? DateTime(0)).compareTo(b.dateTime ?? DateTime(0)),
      _SortField.cash => a.cash.compareTo(b.cash),
      _SortField.card => a.card.compareTo(b.card),
      _SortField.total => a.total.compareTo(b.total),
      _SortField.change => a.change.compareTo(b.change),
      _SortField.profit => a.profit.compareTo(b.profit),
      _SortField.debtor =>
        a.debtorName.toLowerCase().compareTo(b.debtorName.toLowerCase()),
      _SortField.debt => a.debt.compareTo(b.debt),
      _SortField.bonuses => a.bonuses.compareTo(b.bonuses),
    };
    return _sortAscending ? result : -result;
  }

  _SortField _sortField(int columnIndex) {
    final fields = <_SortField>[
      _SortField.date,
      _SortField.cash,
      _SortField.card,
      _SortField.total,
      _SortField.change,
      if (_profitVisible) _SortField.profit,
      _SortField.debtor,
      _SortField.debt,
      _SortField.bonuses,
    ];
    if (columnIndex < 0 || columnIndex >= fields.length) {
      return _SortField.date;
    }
    return fields[columnIndex];
  }

  List<CheckHistoryEntry> _visibleEntries(List<CheckHistoryEntry> entries) {
    final query = _query.trim().toLowerCase();
    final visible = query.isEmpty
        ? List<CheckHistoryEntry>.of(entries)
        : entries.where((entry) => _searchText(entry).contains(query)).toList();
    visible.sort(_compareEntries);
    return visible;
  }

  static String _searchText(CheckHistoryEntry entry) {
    final parts = <String>[
      entry.date,
      formatDateTimeRu(entry.date),
      entry.debtorName,
      '${entry.total}',
      '${entry.cash}',
      '${entry.card}',
      '${entry.change}',
      '${entry.bonuses}',
      '${entry.debt}',
      '${entry.profit}',
      for (final item in entry.items) item.name,
    ];
    return parts.join(' ').toLowerCase();
  }

  void _openDetails(CheckHistoryEntry entry) {
    showCheckDetailSheet(
      context,
      entry: entry,
      profitVisible: _profitVisible,
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: Text(_checksCount == null ? 'Чеки' : 'Чеки ($_checksCount)'),
        actions: [
          IconButton(
            tooltip: _profitVisible ? 'Скрыть прибыль' : 'Показать прибыль',
            onPressed: _toggleProfit,
            icon: Icon(
              _profitVisible ? Icons.lock_open : Icons.lock_outline,
            ),
          ),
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
              onShow: _reload,
            ),
          ),
          Expanded(
            child: FutureBuilder<List<CheckHistoryEntry>>(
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

                final entries = snapshot.data ?? const <CheckHistoryEntry>[];
                final visible = _visibleEntries(entries);

                return RefreshIndicator(
                  onRefresh: _refresh,
                  child: ListView(
                    physics: const AlwaysScrollableScrollPhysics(),
                    padding: const EdgeInsets.fromLTRB(16, 6, 16, 24),
                    children: [
                      _SummaryWrap(
                        entries: entries,
                        profitVisible: _profitVisible,
                      ),
                      const SizedBox(height: 14),
                      TextField(
                        controller: _searchController,
                        textInputAction: TextInputAction.search,
                        decoration: InputDecoration(
                          hintText: 'Поиск по дате, сумме, должнику...',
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
                      if (entries.isEmpty)
                        const Padding(
                          padding: EdgeInsets.only(top: 24),
                          child: EmptyView('За выбранный период чеков нет'),
                        )
                      else if (visible.isEmpty)
                        const Padding(
                          padding: EdgeInsets.only(top: 24),
                          child: EmptyView('Ничего не найдено'),
                        )
                      else
                        _ChecksTable(
                          entries: visible,
                          profitVisible: _profitVisible,
                          sortColumnIndex: _sortColumnIndex,
                          sortAscending: _sortAscending,
                          onSort: _onSort,
                          onTap: _openDetails,
                        ),
                    ],
                  ),
                );
              },
            ),
          ),
        ],
      ),
    );
  }
}

enum _SortField {
  date,
  cash,
  card,
  total,
  change,
  profit,
  debtor,
  debt,
  bonuses,
}

class _PeriodCard extends StatelessWidget {
  const _PeriodCard({
    required this.dateFrom,
    required this.dateTo,
    required this.onPickFrom,
    required this.onPickTo,
    required this.onShow,
  });

  final DateTime dateFrom;
  final DateTime dateTo;
  final VoidCallback onPickFrom;
  final VoidCallback onPickTo;
  final VoidCallback onShow;

  @override
  Widget build(BuildContext context) {
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Row(
          children: [
            Expanded(
              child: _DateButton(label: 'С', date: dateFrom, onTap: onPickFrom),
            ),
            const SizedBox(width: 8),
            Expanded(
              child: _DateButton(label: 'По', date: dateTo, onTap: onPickTo),
            ),
            const SizedBox(width: 8),
            FilledButton(
              onPressed: onShow,
              style: FilledButton.styleFrom(
                padding: const EdgeInsets.symmetric(
                  horizontal: 14,
                  vertical: 14,
                ),
                textStyle: const TextStyle(
                  fontSize: 13,
                  fontWeight: FontWeight.w600,
                ),
              ),
              child: const Text('Показать'),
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

class _SummaryWrap extends StatelessWidget {
  const _SummaryWrap({
    required this.entries,
    required this.profitVisible,
  });

  final List<CheckHistoryEntry> entries;
  final bool profitVisible;

  @override
  Widget build(BuildContext context) {
    var total = 0.0;
    var cash = 0.0;
    var card = 0.0;
    var change = 0.0;
    var debt = 0.0;
    var bonuses = 0.0;
    var profit = 0.0;
    for (final entry in entries) {
      total += entry.total;
      cash += entry.cash;
      card += entry.card;
      change += entry.change;
      debt += entry.debt;
      bonuses += entry.bonuses;
      profit += entry.profit;
    }

    return Container(
      width: double.infinity,
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
      decoration: BoxDecoration(
        color: const Color(0xFFF8FAFC),
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: const Color(0xFFE2E8F0)),
      ),
      child: Column(
        children: [
          Row(
            children: [
              Expanded(
                child: _MiniStat(
                  label: 'Сумма',
                  value: _money(total),
                  color: const Color(0xFFD97706),
                ),
              ),
              Expanded(
                child: _MiniStat(
                  label: 'Наличные',
                  value: _money(cash),
                  color: const Color(0xFF15803D),
                ),
              ),
              Expanded(
                child: _MiniStat(
                  label: 'Карта',
                  value: _money(card),
                  color: const Color(0xFF1D4ED8),
                ),
              ),
            ],
          ),
          const SizedBox(height: 6),
          Row(
            children: [
              Expanded(
                child: _MiniStat(
                  label: 'Сдача',
                  value: _money(change),
                  color: const Color(0xFFEA580C),
                ),
              ),
              Expanded(
                child: _MiniStat(
                  label: 'В долг',
                  value: _money(debt),
                  color: const Color(0xFFB91C1C),
                ),
              ),
              Expanded(
                child: _MiniStat(
                  label: 'Бонусы',
                  value: _formatNumber(bonuses),
                  color: const Color(0xFF7C3AED),
                ),
              ),
            ],
          ),
          if (profitVisible) ...[
            const SizedBox(height: 6),
            Row(
              children: [
                Expanded(
                  child: _MiniStat(
                    label: 'Прибыль',
                    value: _signedMoney(profit),
                    color: profit < 0
                        ? const Color(0xFFB91C1C)
                        : const Color(0xFF15803D),
                  ),
                ),
                const Expanded(child: SizedBox.shrink()),
                const Expanded(child: SizedBox.shrink()),
              ],
            ),
          ],
        ],
      ),
    );
  }
}

class _MiniStat extends StatelessWidget {
  const _MiniStat({
    required this.label,
    required this.value,
    required this.color,
  });

  final String label;
  final String value;
  final Color color;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 2),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            label,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(
              fontSize: 10,
              color: Colors.black54,
              fontWeight: FontWeight.w500,
            ),
          ),
          const SizedBox(height: 2),
          Text(
            value,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              fontSize: 12,
              fontWeight: FontWeight.w700,
              color: color,
            ),
          ),
        ],
      ),
    );
  }
}

class _ChecksTable extends StatelessWidget {
  const _ChecksTable({
    required this.entries,
    required this.profitVisible,
    required this.sortColumnIndex,
    required this.sortAscending,
    required this.onSort,
    required this.onTap,
  });

  final List<CheckHistoryEntry> entries;
  final bool profitVisible;
  final int sortColumnIndex;
  final bool sortAscending;
  final void Function(int, bool) onSort;
  final void Function(CheckHistoryEntry) onTap;

  @override
  Widget build(BuildContext context) {
    return Card(
      clipBehavior: Clip.antiAlias,
      child: SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        child: DataTable(
          showCheckboxColumn: false,
          sortColumnIndex: sortColumnIndex,
          sortAscending: sortAscending,
          columnSpacing: 6,
          horizontalMargin: 12,
          dataRowMinHeight: 36,
          dataRowMaxHeight: 44,
          headingRowHeight: 40,
          headingRowColor: const WidgetStatePropertyAll(Color(0xFFE0E0E0)),
          columns: [
            _column('Дата', numeric: false),
            _column('Наличные'),
            _column('Карта'),
            _column('Сумма'),
            _column('Сдача'),
            if (profitVisible) _column('Прибыль'),
            _column('Долг', numeric: false),
            _column('В долг'),
            _column('Бонусы'),
          ],
          rows: [
            for (final entry in entries)
              DataRow(
                onSelectChanged: (_) => onTap(entry),
                cells: [
                  DataCell(_dateCell(entry)),
                  DataCell(_moneyCell(
                    entry.cash,
                    background: const Color(0xFFE6FFE6),
                  )),
                  DataCell(_moneyCell(
                    entry.card,
                    background: const Color(0xFFE6F0FF),
                  )),
                  DataCell(_moneyCell(
                    entry.total,
                    background: const Color(0xFFFFFFE6),
                    bold: true,
                  )),
                  DataCell(_moneyCell(
                    entry.change,
                    background: const Color(0xFFFFF0E6),
                  )),
                  if (profitVisible)
                    DataCell(_moneyCell(
                      entry.profit,
                      showPlus: true,
                      background: entry.profit > 0
                          ? const Color(0xFFC8FFC8)
                          : entry.profit < 0
                              ? const Color(0xFFFFC8C8)
                              : null,
                    )),
                  DataCell(_textCell(entry.debtorName,
                      color: entry.debtorName.isEmpty
                          ? Colors.black54
                          : const Color(0xFF8B0000))),
                  DataCell(_moneyCell(
                    entry.debt,
                    background: entry.debt > 0 ? const Color(0xFFFFE6E6) : null,
                    color: entry.debt > 0 ? const Color(0xFF8B0000) : null,
                  )),
                  DataCell(_textCell(
                    entry.bonuses == 0 ? '' : _formatNumber(entry.bonuses),
                    color: entry.bonuses > 0
                        ? const Color(0xFFB8860B)
                        : Colors.black87,
                    center: true,
                  )),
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

  Widget _dateCell(CheckHistoryEntry entry) {
    return Container(
      alignment: Alignment.centerLeft,
      constraints: const BoxConstraints(minWidth: 108),
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (entry.pendingSync)
            const Padding(
              padding: EdgeInsets.only(right: 4),
              child: Icon(
                Icons.cloud_off,
                size: 13,
                color: Color(0xFFD97706),
              ),
            ),
          Text(
            formatDateTimeRu(entry.date),
            style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w600),
          ),
        ],
      ),
    );
  }

  Widget _textCell(String text, {Color? color, bool center = false}) {
    return Container(
      alignment: center ? Alignment.center : Alignment.centerLeft,
      constraints: const BoxConstraints(minWidth: 52),
      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 4),
      child: Text(
        text,
        style: TextStyle(
          fontSize: 12,
          fontWeight: FontWeight.w500,
          color: color ?? Colors.black87,
        ),
      ),
    );
  }

  Widget _moneyCell(
    double value, {
    Color? background,
    Color? color,
    bool bold = false,
    bool showPlus = false,
  }) {
    final text = value == 0
        ? ''
        : showPlus
            ? _signedMoney(value)
            : _money(value);
    return Container(
      alignment: Alignment.centerRight,
      constraints: const BoxConstraints(minWidth: 58),
      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 5),
      decoration: background == null
          ? null
          : BoxDecoration(
              color: background,
              borderRadius: BorderRadius.circular(4),
            ),
      child: Text(
        text,
        style: TextStyle(
          fontSize: 12,
          fontWeight: bold ? FontWeight.w700 : FontWeight.w500,
          color: color ?? Colors.black87,
        ),
      ),
    );
  }
}

/// Opens the check window used by the history table and the dashboard.
void showCheckDetailSheet(
  BuildContext context, {
  required CheckHistoryEntry entry,
  bool profitVisible = false,
}) {
  showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    builder: (_) => _CheckDetailSheet(
      entry: entry,
      profitVisible: profitVisible,
    ),
  );
}

class _CheckDetailSheet extends StatelessWidget {
  const _CheckDetailSheet({
    required this.entry,
    required this.profitVisible,
  });

  final CheckHistoryEntry entry;
  final bool profitVisible;

  @override
  Widget build(BuildContext context) {
    final maxHeight = MediaQuery.sizeOf(context).height * 0.9;

    return SafeArea(
      child: ConstrainedBox(
        constraints: BoxConstraints(maxHeight: maxHeight),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const SizedBox(height: 10),
            Container(
              width: 42,
              height: 4,
              decoration: BoxDecoration(
                color: Colors.black26,
                borderRadius: BorderRadius.circular(2),
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 12, 8, 4),
              child: Row(
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        const Text(
                          'Чек',
                          style: TextStyle(
                            fontSize: 18,
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          formatDateTimeRu(entry.date),
                          style: const TextStyle(
                            fontSize: 13,
                            color: Colors.black54,
                          ),
                        ),
                      ],
                    ),
                  ),
                  IconButton(
                    onPressed: () => Navigator.of(context).pop(),
                    icon: const Icon(Icons.close),
                  ),
                ],
              ),
            ),
            Flexible(
              child: ListView(
                padding: const EdgeInsets.fromLTRB(16, 4, 16, 24),
                children: [
                  _paymentCard(),
                  if (entry.pendingSync) ...[
                    const SizedBox(height: 10),
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 12,
                        vertical: 10,
                      ),
                      decoration: BoxDecoration(
                        color: const Color(0xFFFFF7ED),
                        borderRadius: BorderRadius.circular(10),
                        border: Border.all(color: const Color(0xFFFED7AA)),
                      ),
                      child: const Row(
                        children: [
                          Icon(
                            Icons.cloud_off,
                            size: 18,
                            color: Color(0xFFD97706),
                          ),
                          SizedBox(width: 8),
                          Expanded(
                            child: Text(
                              'Чек ещё не отправлен в MySQL',
                              style: TextStyle(
                                fontSize: 12,
                                color: Color(0xFF9A3412),
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                  const SizedBox(height: 16),
                  const Text(
                    'Товары',
                    style: TextStyle(
                      fontSize: 15,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                  const SizedBox(height: 8),
                  if (entry.items.isEmpty)
                    const Text(
                      'Состав чека не сохранён',
                      style: TextStyle(color: Colors.black54),
                    )
                  else
                    _itemsTable(),
                  if (profitVisible) ...[
                    const SizedBox(height: 16),
                    _profitCard(),
                  ],
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _paymentCard() {
    return Card(
      margin: EdgeInsets.zero,
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(
          children: [
            Row(
              children: [
                Expanded(
                  child: _InfoBox(
                    label: 'Сумма чека',
                    value: _money(entry.total),
                    color: const Color(0xFFD97706),
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: _InfoBox(
                    label: 'Способ',
                    value: _paymentLabel(entry.paymentMethod),
                    color: const Color(0xFF0F766E),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 8),
            Row(
              children: [
                Expanded(
                  child: _InfoBox(
                    label: 'Наличные',
                    value: _money(entry.cash),
                    color: const Color(0xFF15803D),
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: _InfoBox(
                    label: 'Карта',
                    value: _money(entry.card),
                    color: const Color(0xFF1D4ED8),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 8),
            Row(
              children: [
                Expanded(
                  child: _InfoBox(
                    label: 'Сдача',
                    value: _money(entry.change),
                    color: const Color(0xFFEA580C),
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: _InfoBox(
                    label: 'Бонусы',
                    value: _formatNumber(entry.bonuses),
                    color: const Color(0xFF7C3AED),
                  ),
                ),
              ],
            ),
            if (entry.debt > 0 || entry.debtorName.isNotEmpty) ...[
              const SizedBox(height: 8),
              Row(
                children: [
                  Expanded(
                    child: _InfoBox(
                      label: 'Должник',
                      value: entry.debtorName.isEmpty ? '—' : entry.debtorName,
                      color: const Color(0xFF8B0000),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: _InfoBox(
                      label: 'Сумма в долг',
                      value: _money(entry.debt),
                      color: const Color(0xFFB91C1C),
                    ),
                  ),
                ],
              ),
            ],
          ],
        ),
      ),
    );
  }

  Widget _itemsTable() {
    return Card(
      margin: EdgeInsets.zero,
      clipBehavior: Clip.antiAlias,
      child: SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        child: DataTable(
          showCheckboxColumn: false,
          columnSpacing: 16,
          horizontalMargin: 12,
          dataRowMinHeight: 34,
          dataRowMaxHeight: 44,
          headingRowHeight: 38,
          headingRowColor: const WidgetStatePropertyAll(Color(0xFFE8E8E8)),
          columns: [
            const DataColumn(
              label: Text(
                '№',
                style: TextStyle(fontWeight: FontWeight.w700, fontSize: 12),
              ),
            ),
            const DataColumn(
              label: Text(
                'Товар',
                style: TextStyle(fontWeight: FontWeight.w700, fontSize: 12),
              ),
            ),
            const DataColumn(
              numeric: true,
              label: Text(
                'Кол-во',
                style: TextStyle(fontWeight: FontWeight.w700, fontSize: 12),
              ),
            ),
            const DataColumn(
              numeric: true,
              label: Text(
                'Цена',
                style: TextStyle(fontWeight: FontWeight.w700, fontSize: 12),
              ),
            ),
            const DataColumn(
              numeric: true,
              label: Text(
                'Сумма',
                style: TextStyle(fontWeight: FontWeight.w700, fontSize: 12),
              ),
            ),
            if (profitVisible) ...[
              const DataColumn(
                numeric: true,
                label: Text(
                  'Закуп',
                  style: TextStyle(fontWeight: FontWeight.w700, fontSize: 12),
                ),
              ),
              const DataColumn(
                numeric: true,
                label: Text(
                  'Прибыль',
                  style: TextStyle(fontWeight: FontWeight.w700, fontSize: 12),
                ),
              ),
            ],
          ],
          rows: [
            for (var index = 0; index < entry.items.length; index++)
              _itemsRow(index, entry.items[index]),
          ],
        ),
      ),
    );
  }

  DataRow _itemsRow(int index, CheckHistoryItem item) {
    final profit = item.profit;
    return DataRow(
      cells: [
        DataCell(Text('${index + 1}')),
        DataCell(Text(
          item.name,
          style: const TextStyle(fontSize: 12),
        )),
        DataCell(Text(
          _formatNumber(item.quantity),
          style: const TextStyle(fontSize: 12),
        )),
        DataCell(Text(
          _money(item.salePrice),
          style: const TextStyle(fontSize: 12),
        )),
        DataCell(Text(
          _money(item.total),
          style: const TextStyle(fontSize: 12),
        )),
        if (profitVisible) ...[
          DataCell(Container(
            color: item.costPrice == 0 ? const Color(0xFFFFFFC8) : null,
            padding: const EdgeInsets.symmetric(vertical: 4),
            child: Text(
              _money(item.costPrice),
              style: const TextStyle(fontSize: 12),
            ),
          )),
          DataCell(Container(
            color: profit > 0
                ? const Color(0xFFC8FFC8)
                : profit < 0
                    ? const Color(0xFFFFC8C8)
                    : null,
            padding: const EdgeInsets.symmetric(vertical: 4),
            child: Text(
              _signedMoney(profit),
              style: const TextStyle(fontSize: 12),
            ),
          )),
        ],
      ],
    );
  }

  Widget _profitCard() {
    final profit = entry.profit;
    final color =
        profit < 0 ? const Color(0xFFB91C1C) : const Color(0xFF15803D);
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: const Color(0xFFF8FAFC),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: const Color(0xFFE2E8F0)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text(
            'Прибыль по чеку',
            style: TextStyle(fontSize: 14, fontWeight: FontWeight.w800),
          ),
          const SizedBox(height: 10),
          _profitRow('Выручка', _money(entry.saleTotal)),
          _profitRow('Себестоимость', _money(entry.costTotal)),
          _profitRow('Прибыль', _signedMoney(profit), color: color),
          _profitRow(
            'Маржинальность',
            '${entry.margin.toStringAsFixed(1)}%',
            color: color,
          ),
        ],
      ),
    );
  }

  Widget _profitRow(String label, String value, {Color? color}) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 3),
      child: Row(
        children: [
          Text(
            label,
            style: const TextStyle(fontSize: 13, color: Colors.black54),
          ),
          const Spacer(),
          Text(
            value,
            style: TextStyle(
              fontSize: 13,
              fontWeight: FontWeight.w700,
              color: color ?? Colors.black87,
            ),
          ),
        ],
      ),
    );
  }
}

class _InfoBox extends StatelessWidget {
  const _InfoBox({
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
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
      decoration: BoxDecoration(
        color: color.withValues(alpha: .08),
        borderRadius: BorderRadius.circular(10),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            label,
            style: const TextStyle(fontSize: 11, color: Colors.black54),
          ),
          const SizedBox(height: 2),
          Text(
            value,
            style: TextStyle(
              fontSize: 13,
              fontWeight: FontWeight.w700,
              color: color,
            ),
          ),
        ],
      ),
    );
  }
}

String _paymentLabel(String raw) {
  switch (raw.trim().toLowerCase()) {
    case 'cash':
    case 'наличные':
      return 'Наличные';
    case 'card':
    case 'карта':
      return 'Карта';
    case 'mixed':
    case 'смешанный':
      return 'Смешанный';
    case 'debt':
    case 'в долг':
      return 'В долг';
    case 'bonus':
    case 'бонус':
      return 'Бонусы';
    default:
      return raw.trim().isEmpty ? '—' : raw;
  }
}

class _ProfitPasswordDialog extends StatefulWidget {
  const _ProfitPasswordDialog();
  @override
  State<_ProfitPasswordDialog> createState() => _ProfitPasswordDialogState();
}

class _ProfitPasswordDialogState extends State<_ProfitPasswordDialog> {
  final _controller = TextEditingController();

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  void _submit() => Navigator.of(context).pop(_controller.text);

  @override
  Widget build(BuildContext context) => AlertDialog(
        title: const Text('Прибыль'),
        content: TextField(
          controller: _controller,
          autofocus: true,
          obscureText: true,
          keyboardType: TextInputType.number,
          decoration: const InputDecoration(
            labelText: 'Пароль',
            border: OutlineInputBorder(),
          ),
          onSubmitted: (_) => _submit(),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(),
            child: const Text('Отмена'),
          ),
          FilledButton(
            onPressed: _submit,
            child: const Text('ОК'),
          ),
        ],
      );
}

String _money(num value) => '${formatMoney(value)} ₸';

String _signedMoney(num value) {
  final text = _money(value);
  return value > 0 ? '+$text' : text;
}

String _formatNumber(num value) {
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
