import 'package:flutter/material.dart';

import '../../../core/utils/formatters.dart';
import '../data/cashflow_local_data_source.dart';
import '../data/cashflow_models.dart';
import 'cashflow_sheets.dart';

const _categoryButtonColors = <String, Color>{
  'Закупка': Color(0xFFF4511E),
  'Аренда': Color(0xFF1E88E5),
  'Зарплата': Color(0xFF8E24AA),
  'Расходы': Color(0xFF00897B),
};

class CashflowScreen extends StatefulWidget {
  const CashflowScreen({super.key});

  @override
  State<CashflowScreen> createState() => _CashflowScreenState();
}

class _CashflowScreenState extends State<CashflowScreen> {
  static const _types = ['Все', 'Приход', 'Расход'];
  static const _methods = ['Все', 'Наличные', 'Карта'];

  final _source = CashflowLocalDataSource();

  String _type = 'Все';
  String _method = 'Все';
  List<MoneyMovement> _movements = const [];
  List<DebtBalance> _debts = const [];
  bool _loading = true;
  String? _error;
  int _requestId = 0;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final requestId = ++_requestId;
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      var movements = const <MoneyMovement>[];
      var debts = const <DebtBalance>[];
      await Future.wait([
        _source
            .loadMovements(type: _type, method: _method)
            .then((value) => movements = value),
        _source.loadDebts().then((value) => debts = value),
      ]);
      if (!mounted || requestId != _requestId) return;
      setState(() {
        _movements = movements;
        _debts = debts;
        _loading = false;
      });
    } catch (error) {
      if (!mounted || requestId != _requestId) return;
      setState(() {
        _error = error.toString();
        _loading = false;
      });
    }
  }

  void _showMessage(String message) {
    final messenger = ScaffoldMessenger.of(context);
    messenger.clearSnackBars();
    messenger.showSnackBar(SnackBar(content: Text(message)));
  }

  Future<void> _runExpense(String category) async {
    final done = await showExpenseSheet(context, _source, category);
    if (!mounted || !done) return;
    await _load();
    if (!mounted) return;
    _showMessage('${expenseCategoryActions[category]} — готово.');
  }

  Future<void> _runTransfer() async {
    final done = await showTransferSheet(context, _source);
    if (!mounted || !done) return;
    await _load();
    if (!mounted) return;
    _showMessage('Операция выполнена.');
  }

  Future<void> _runOperation(DebtBalance client, bool give) async {
    final done =
        await showDebtOperationDialog(context, _source, client, give: give);
    if (!mounted || !done) return;
    await _load();
    if (!mounted) return;
    _showMessage('Операция сохранена.');
  }

  Future<void> _runNewClient() async {
    final done = await showNewDebtClientDialog(context, _source);
    if (!mounted || !done) return;
    await _load();
    if (!mounted) return;
    _showMessage('Клиент и долг добавлены.');
  }

  Future<void> _runDebtFlow({required bool give}) async {
    if (_debts.isEmpty) {
      _showMessage('Сначала создайте клиента в разделе «Долги».');
      return;
    }
    final client = await _pickDebtClient();
    if (!mounted || client == null) return;
    await _runOperation(client, give);
  }

  Future<DebtBalance?> _pickDebtClient() {
    return showModalBottomSheet<DebtBalance>(
      context: context,
      useSafeArea: true,
      builder: (sheetContext) {
        return ConstrainedBox(
          constraints: BoxConstraints(
            maxHeight: MediaQuery.sizeOf(sheetContext).height * .6,
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Padding(
                padding: EdgeInsets.fromLTRB(20, 16, 20, 8),
                child: Align(
                  alignment: Alignment.centerLeft,
                  child: Text(
                    'Выберите клиента',
                    style: TextStyle(fontSize: 17, fontWeight: FontWeight.w700),
                  ),
                ),
              ),
              Flexible(
                child: ListView.separated(
                  shrinkWrap: true,
                  itemCount: _debts.length,
                  separatorBuilder: (_, __) => const Divider(height: 1),
                  itemBuilder: (_, index) {
                    final client = _debts[index];
                    return ListTile(
                      dense: true,
                      title: Text(client.name),
                      subtitle: client.phone.isEmpty
                          ? null
                          : Text(client.phone, maxLines: 1),
                      trailing: _debtAmount(client),
                      onTap: () => Navigator.of(sheetContext).pop(client),
                    );
                  },
                ),
              ),
              const SizedBox(height: 8),
            ],
          ),
        );
      },
    );
  }

  void _showClientActions(DebtBalance client) {
    showModalBottomSheet<void>(
      context: context,
      useSafeArea: true,
      builder: (sheetContext) {
        return Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            ListTile(
              title: Text(
                client.name,
                style: const TextStyle(fontWeight: FontWeight.w700),
              ),
              subtitle: Text('Долг: ${formatTenge(client.balance)}'),
            ),
            const Divider(height: 1),
            ListTile(
              leading: const Icon(Icons.handshake_outlined),
              title: const Text('Дать в долг'),
              onTap: () {
                Navigator.of(sheetContext).pop();
                _runOperation(client, true);
              },
            ),
            ListTile(
              leading: const Icon(Icons.assignment_turned_in_outlined),
              title: const Text('Вернуть долг'),
              onTap: () {
                Navigator.of(sheetContext).pop();
                _runOperation(client, false);
              },
            ),
            const SizedBox(height: 8),
          ],
        );
      },
    );
  }

  void _showDebtsMenu() {
    showModalBottomSheet<void>(
      context: context,
      useSafeArea: true,
      builder: (sheetContext) {
        void closeAndRun(VoidCallback action) {
          Navigator.of(sheetContext).pop();
          action();
        }

        return Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            ListTile(
              leading: const Icon(Icons.person_add_alt_1_outlined),
              title: const Text('Новый клиент'),
              subtitle: const Text('Создать клиента и сохранить операцию'),
              onTap: () => closeAndRun(_runNewClient),
            ),
            ListTile(
              leading: const Icon(Icons.handshake_outlined),
              title: const Text('Дать в долг'),
              onTap: () => closeAndRun(() => _runDebtFlow(give: true)),
            ),
            ListTile(
              leading: const Icon(Icons.assignment_turned_in_outlined),
              title: const Text('Вернуть долг'),
              onTap: () => closeAndRun(() => _runDebtFlow(give: false)),
            ),
            const SizedBox(height: 8),
          ],
        );
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    final summary = CashflowSummary.fromMovements(_movements);
    return DefaultTabController(
      length: 2,
      child: Scaffold(
        appBar: AppBar(title: const Text('Движение денежных средств')),
        body: Column(
          children: [
            _buildFilters(),
            _buildSummary(summary),
            const SizedBox(height: 8),
            SizedBox(height: 42, child: _buildActions()),
            const SizedBox(height: 4),
            TabBar(
              labelColor: Theme.of(context).colorScheme.primary,
              unselectedLabelColor: const Color(0xFF607D8B),
              indicatorColor: Theme.of(context).colorScheme.primary,
              tabs: [
                Tab(text: 'Движения (${_movements.length})'),
                Tab(text: 'Долги (${_debts.length})'),
              ],
            ),
            const Divider(height: 1),
            Expanded(child: _buildBody()),
          ],
        ),
      ),
    );
  }

  Widget _buildFilters() {
    return Padding(
      padding: const EdgeInsets.fromLTRB(12, 10, 12, 0),
      child: Row(
        children: [
          Expanded(
            child: _filterDropdown(
              'Тип',
              _types,
              _type,
              (value) {
                setState(() => _type = value);
                _load();
              },
            ),
          ),
          const SizedBox(width: 8),
          Expanded(
            child: _filterDropdown(
              'Способ',
              _methods,
              _method,
              (value) {
                setState(() => _method = value);
                _load();
              },
            ),
          ),
        ],
      ),
    );
  }

  Widget _filterDropdown(
    String label,
    List<String> options,
    String value,
    ValueChanged<String> onChanged,
  ) {
    return DropdownButtonFormField<String>(
      key: ValueKey('$label-$value'),
      initialValue: value,
      isExpanded: true,
      decoration: InputDecoration(
        labelText: label,
        isDense: true,
        contentPadding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(10),
          borderSide: const BorderSide(color: Color(0xFFDDE5EC)),
        ),
      ),
      items: [
        for (final option in options)
          DropdownMenuItem(value: option, child: Text(option)),
      ],
      onChanged: (selected) {
        if (selected != null) onChanged(selected);
      },
    );
  }

  Widget _buildSummary(CashflowSummary summary) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(12, 8, 12, 0),
      child: Row(
        children: [
          _summaryChip(
            'Наличные',
            summary.cash,
            const Color(0xFF2E7D32),
            const Color(0xFFE8F5E9),
            const Color(0xFFA5D6A7),
          ),
          const SizedBox(width: 6),
          _summaryChip(
            'Карта',
            summary.card,
            const Color(0xFF1565C0),
            const Color(0xFFE3F2FD),
            const Color(0xFF90CAF9),
          ),
          const SizedBox(width: 6),
          _summaryChip(
            'Всего',
            summary.total,
            const Color(0xFF6A1B9A),
            const Color(0xFFF3E5F5),
            const Color(0xFFCE93D8),
          ),
        ],
      ),
    );
  }

  Widget _summaryChip(
    String label,
    double value,
    Color textColor,
    Color background,
    Color border,
  ) {
    return Expanded(
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 7),
        decoration: BoxDecoration(
          color: background,
          border: Border.all(color: border),
          borderRadius: BorderRadius.circular(10),
        ),
        child: FittedBox(
          fit: BoxFit.scaleDown,
          alignment: Alignment.centerLeft,
          child: Text(
            '$label: ${formatMoneyShort(value)}₸',
            maxLines: 1,
            style: TextStyle(
              color: textColor,
              fontSize: 12.5,
              fontWeight: FontWeight.w800,
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildActions() {
    return ListView(
      scrollDirection: Axis.horizontal,
      padding: const EdgeInsets.symmetric(horizontal: 12),
      children: [
        for (final category in expenseCategories) ...[
          _actionButton(
            category,
            _categoryButtonColors[category]!,
            () => _runExpense(category),
          ),
          const SizedBox(width: 8),
        ],
        _actionButton('Долги', const Color(0xFF455A64), _showDebtsMenu),
        const SizedBox(width: 8),
        _actionButton(
          'Перевод / Изъятие',
          const Color(0xFF43A047),
          _runTransfer,
        ),
      ],
    );
  }

  Widget _actionButton(String label, Color color, VoidCallback onTap) {
    return FilledButton(
      onPressed: onTap,
      style: FilledButton.styleFrom(
        backgroundColor: color,
        foregroundColor: Colors.white,
        padding: const EdgeInsets.symmetric(horizontal: 14),
        minimumSize: const Size(0, 42),
        tapTargetSize: MaterialTapTargetSize.shrinkWrap,
        visualDensity: VisualDensity.compact,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
        textStyle: const TextStyle(fontSize: 12.5, fontWeight: FontWeight.w800),
      ),
      child: Text(label),
    );
  }

  Widget _buildBody() {
    if (_loading) {
      return const Center(child: CircularProgressIndicator());
    }
    if (_error != null) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                _error!,
                textAlign: TextAlign.center,
                style: const TextStyle(color: Color(0xFF455A64)),
              ),
              const SizedBox(height: 12),
              OutlinedButton(onPressed: _load, child: const Text('Повторить')),
            ],
          ),
        ),
      );
    }
    return TabBarView(
      children: [
        _buildMovementsTab(),
        _buildDebtsTab(),
      ],
    );
  }

  Widget _buildMovementsTab() {
    if (_movements.isEmpty) {
      return _emptyTab('Нет движений за выбранный период');
    }
    return RefreshIndicator(
      onRefresh: _load,
      child: ListView.separated(
        physics: const AlwaysScrollableScrollPhysics(),
        padding: const EdgeInsets.only(bottom: 16),
        itemCount: _movements.length,
        separatorBuilder: (_, __) => const Divider(height: 1),
        itemBuilder: (_, index) => _movementTile(_movements[index]),
      ),
    );
  }

  Widget _movementTile(MoneyMovement movement) {
    final income = movement.isIncome;
    final color = income ? const Color(0xFF15803D) : const Color(0xFFB91C1C);
    final title = movement.source.isNotEmpty ? movement.source : movement.kind;
    final details = [
      formatDateTimeRu(movement.date),
      movement.method,
      movement.comment,
    ].where((value) => value.isNotEmpty).join(' · ');

    return ListTile(
      dense: true,
      leading: CircleAvatar(
        radius: 15,
        backgroundColor: color.withValues(alpha: .12),
        child: Icon(
          income ? Icons.south_west : Icons.north_east,
          size: 16,
          color: color,
        ),
      ),
      title: Row(
        children: [
          Expanded(
            child: Text(
              title,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(fontWeight: FontWeight.w600),
            ),
          ),
          Text(
            '${income ? '+' : '−'}${formatMoneyShort(movement.amount)}₸',
            style: TextStyle(color: color, fontWeight: FontWeight.w800),
          ),
        ],
      ),
      subtitle: Text(
        details,
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
      ),
    );
  }

  Widget _buildDebtsTab() {
    final owed = _debts
        .where((client) => client.balance > 0)
        .fold<double>(0, (sum, client) => sum + client.balance);
    final ours = _debts
        .where((client) => client.balance < 0)
        .fold<double>(0, (sum, client) => sum + client.balance.abs());

    return Column(
      children: [
        Container(
          padding: const EdgeInsets.fromLTRB(14, 8, 14, 8),
          child: Row(
            children: [
              Expanded(
                child: FittedBox(
                  fit: BoxFit.scaleDown,
                  alignment: Alignment.centerLeft,
                  child: Text(
                    'Должны: ${formatTenge(owed)}',
                    style: const TextStyle(
                      color: Color(0xFFB91C1C),
                      fontWeight: FontWeight.w700,
                      fontSize: 12.5,
                    ),
                  ),
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: FittedBox(
                  fit: BoxFit.scaleDown,
                  alignment: Alignment.centerLeft,
                  child: Text(
                    'Магазин: ${formatTenge(ours)}',
                    style: const TextStyle(
                      color: Color(0xFF15803D),
                      fontWeight: FontWeight.w700,
                      fontSize: 12.5,
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
        const Divider(height: 1),
        Expanded(
          child: _debts.isEmpty
              ? _emptyTab('Долгов нет')
              : RefreshIndicator(
                  onRefresh: _load,
                  child: ListView.separated(
                    physics: const AlwaysScrollableScrollPhysics(),
                    padding: const EdgeInsets.only(bottom: 16),
                    itemCount: _debts.length,
                    separatorBuilder: (_, __) => const Divider(height: 1),
                    itemBuilder: (_, index) => _debtTile(_debts[index]),
                  ),
                ),
        ),
      ],
    );
  }

  Widget _debtTile(DebtBalance client) {
    final color =
        client.balance >= 0 ? const Color(0xFFB91C1C) : const Color(0xFF15803D);
    final details = [
      client.phone,
      client.comment,
      if (client.lastDate.isNotEmpty) formatDateTimeRu(client.lastDate),
    ].where((value) => value.isNotEmpty).join(' · ');

    return ListTile(
      dense: true,
      title: Row(
        children: [
          Expanded(
            child: Text(
              client.name,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(fontWeight: FontWeight.w700),
            ),
          ),
          Text(
            '${client.balance >= 0 ? '+' : '−'}'
            '${formatMoneyShort(client.balance.abs())}₸',
            style: TextStyle(color: color, fontWeight: FontWeight.w800),
          ),
        ],
      ),
      subtitle: details.isEmpty
          ? null
          : Text(details, maxLines: 1, overflow: TextOverflow.ellipsis),
      trailing: const Icon(Icons.chevron_right, size: 18),
      onTap: () => _showClientActions(client),
    );
  }

  Widget _debtAmount(DebtBalance client) {
    final color =
        client.balance >= 0 ? const Color(0xFFB91C1C) : const Color(0xFF15803D);
    return Text(
      '${client.balance >= 0 ? '+' : '−'}'
      '${formatMoneyShort(client.balance.abs())}₸',
      style: TextStyle(color: color, fontWeight: FontWeight.w700),
    );
  }

  Widget _emptyTab(String message) {
    return RefreshIndicator(
      onRefresh: _load,
      child: ListView(
        physics: const AlwaysScrollableScrollPhysics(),
        children: [
          SizedBox(
            height: 180,
            child: Center(
              child: Text(
                message,
                style: const TextStyle(color: Color(0xFF78909C)),
              ),
            ),
          ),
        ],
      ),
    );
  }
}
