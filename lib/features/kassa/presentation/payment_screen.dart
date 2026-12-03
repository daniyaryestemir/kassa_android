import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../../core/utils/formatters.dart';
import '../data/payment_local_data_source.dart';
import '../data/payment_models.dart';

/// Port of the Windows `Oplata2` dialog adapted for a touch screen: tendered
/// amount and change, cash/card/mixed, client bonus points and selling the
/// unpaid rest on credit.
class PaymentScreen extends StatefulWidget {
  const PaymentScreen({
    super.key,
    required this.total,
    this.dataSource,
  });

  final double total;
  final PaymentLocalDataSource? dataSource;

  @override
  State<PaymentScreen> createState() => _PaymentScreenState();
}

class _PaymentScreenState extends State<PaymentScreen> {
  static const _cashColor = Color(0xFF15803D);
  static const _bonusColor = Color(0xFF7C3AED);
  static const _debtColor = Color(0xFFD97706);
  static const _dangerColor = Color(0xFFBE123C);

  final _amountController = TextEditingController();
  final _mixedCashController = TextEditingController();
  final _mixedCardController = TextEditingController();
  final _percentController = TextEditingController(text: '3');
  final _spendController = TextEditingController();

  late final PaymentLocalDataSource _dataSource =
      widget.dataSource ?? PaymentLocalDataSource();

  String _method = 'cash';
  String _bonusAction = 'accumulate';
  BonusClient? _client;
  DebtClient? _debtClient;
  List<BonusClient>? _clients;
  bool _clientsLoading = true;
  String? _clientsError;

  @override
  void initState() {
    super.initState();
    _amountController.text = _formatAmount(widget.total);
    _selectAll(_amountController);
    _mixedCardController.text = '0';
    _loadClients();
  }

  @override
  void dispose() {
    _amountController.dispose();
    _mixedCashController.dispose();
    _mixedCardController.dispose();
    _percentController.dispose();
    _spendController.dispose();
    super.dispose();
  }

  Future<void> _loadClients() async {
    setState(() {
      _clientsLoading = true;
      _clientsError = null;
    });
    try {
      final clients = await _dataSource.loadBonusClients();
      if (!mounted) return;
      setState(() => _clients = clients);
    } catch (error) {
      if (!mounted) return;
      setState(() => _clientsError = error.toString());
    } finally {
      if (mounted) setState(() => _clientsLoading = false);
    }
  }

  int get _maxSpendable =>
      _client == null ? 0 : math.min(_client!.points, widget.total.floor());

  int get _pointsSpent {
    if (_client == null || _bonusAction != 'spend') return 0;
    final value = _parseAmount(_spendController.text).toInt();
    return value.clamp(0, _maxSpendable).toInt();
  }

  int get _pointsEarned {
    if (_client == null || _bonusAction != 'accumulate') return 0;
    final percent = _parseAmount(_percentController.text);
    return math.max(0, (widget.total * percent / 100).floor());
  }

  double get _finalTotal => math.max(widget.total - _pointsSpent, 0);

  double get _cashAmount => switch (_method) {
        'cash' => _parseAmount(_amountController.text),
        'mixed' => _parseAmount(_mixedCashController.text),
        _ => 0,
      };

  double get _cardAmount => switch (_method) {
        'card' => _parseAmount(_amountController.text),
        'mixed' => _parseAmount(_mixedCardController.text),
        _ => 0,
      };

  double get _paidAmount => _cashAmount + _cardAmount;

  double get _change => math.max(_paidAmount - _finalTotal, 0);

  double get _missing => math.max(_finalTotal - _paidAmount, 0);

  void _setMethod(String method) {
    if (method == _method) return;
    setState(() {
      if (method == 'mixed') {
        _mixedCashController.text = _formatAmount(
          _parseAmount(_amountController.text),
        );
        _mixedCardController.text = '0';
      } else if (_method == 'mixed') {
        _amountController.text = _formatAmount(_finalTotal);
      }
      _method = method;
    });
  }

  Future<void> _pickClient() async {
    if (_clientsLoading) return;
    final clients = _clients;
    if (clients == null) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(_clientsError ?? 'Клиенты не загружены')),
      );
      await _loadClients();
      return;
    }
    final selected = await showModalBottomSheet<BonusClient>(
      context: context,
      isScrollControlled: true,
      builder: (_) => _ClientPickerSheet(clients: clients),
    );
    if (!mounted || selected == null) return;
    setState(() {
      _client = selected;
      _bonusAction = 'accumulate';
      _percentController.text = '3';
      _spendController.clear();
      if (_method != 'mixed') {
        _amountController.text = _formatAmount(widget.total);
      }
    });
  }

  void _clearClient() {
    setState(() {
      _client = null;
      _bonusAction = 'accumulate';
      _spendController.clear();
      if (_method != 'mixed') {
        _amountController.text = _formatAmount(widget.total);
      }
    });
  }

  void _setBonusAction(String action) {
    if (action == _bonusAction) return;
    setState(() {
      _bonusAction = action;
      if (action == 'spend') {
        _spendController.text = '$_maxSpendable';
      } else {
        _spendController.clear();
      }
      if (_method != 'mixed') {
        _amountController.text = _formatAmount(_finalTotal);
      }
    });
  }

  void _onSpendChanged(String value) {
    final max = _maxSpendable;
    if (_parseAmount(value).toInt() > max) {
      _spendController.text = '$max';
    }
    setState(() {
      if (_method != 'mixed') {
        _amountController.text = _formatAmount(_finalTotal);
      }
    });
  }

  Future<void> _pickDebtClient() async {
    final selected = await showModalBottomSheet<DebtClient>(
      context: context,
      isScrollControlled: true,
      builder: (_) => _DebtClientPickerSheet(dataSource: _dataSource),
    );
    if (!mounted || selected == null) return;
    setState(() => _debtClient = selected);
  }

  void _accept() {
    final missing = _missing;
    if (missing > 0 && _debtClient == null) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Не хватает денег. Выберите клиента для долга.'),
        ),
      );
      _pickDebtClient();
      return;
    }

    final details = PaymentDetails(
      method: _method,
      cashAmount: _cashAmount,
      cardAmount: _cardAmount,
      bonusAmount: _pointsSpent.toDouble(),
      debtAmount: missing,
      paidAmount: _paidAmount,
      changeAmount: _change,
      totalAmount: _finalTotal,
      pointsEarned: _pointsEarned,
      pointsSpent: _pointsSpent,
      client: _client,
      debtClient: missing > 0 ? _debtClient : null,
    );
    Navigator.of(context).pop(details);
  }

  @override
  Widget build(BuildContext context) {
    final missing = _missing;
    final client = _client;

    return Scaffold(
      appBar: AppBar(title: const Text('Оплата')),
      body: SafeArea(
        top: false,
        child: ListView(
          padding: const EdgeInsets.fromLTRB(16, 16, 16, 24),
          children: [
            _buildTotalCard(),
            const SizedBox(height: 18),
            const _SectionTitle('Способ оплаты'),
            SegmentedButton<String>(
              showSelectedIcon: false,
              segments: const [
                ButtonSegment(value: 'cash', label: Text('Наличные')),
                ButtonSegment(value: 'card', label: Text('Карта')),
                ButtonSegment(value: 'mixed', label: Text('Смешанный')),
              ],
              selected: {_method},
              onSelectionChanged: (selection) => _setMethod(selection.first),
            ),
            const SizedBox(height: 16),
            if (_method == 'mixed') ...[
              _AmountField(
                label: 'Наличные',
                controller: _mixedCashController,
                autofocus: true,
                onChanged: (_) => setState(() {}),
              ),
              const SizedBox(height: 12),
              _AmountField(
                label: 'Карта',
                controller: _mixedCardController,
                onChanged: (_) => setState(() {}),
              ),
            ] else
              _AmountField(
                label: 'Внесённая сумма',
                controller: _amountController,
                autofocus: true,
                onChanged: (_) => setState(() {}),
              ),
            const SizedBox(height: 14),
            _buildChangeBox(missing),
            if (missing > 0) ...[
              const SizedBox(height: 10),
              _buildDebtCard(missing),
            ],
            const SizedBox(height: 12),
            _buildAcceptButton(missing),
            const SizedBox(height: 22),
            const _SectionTitle('Клиент и бонусы'),
            _buildClientCard(),
            if (client != null) ...[
              const SizedBox(height: 12),
              Row(
                children: [
                  Expanded(
                    child: _BonusActionButton(
                      label: 'Накопить',
                      color: _cashColor,
                      selected: _bonusAction == 'accumulate',
                      onTap: () => _setBonusAction('accumulate'),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: _BonusActionButton(
                      label: 'Потратить',
                      color: _dangerColor,
                      selected: _bonusAction == 'spend',
                      onTap: () => _setBonusAction('spend'),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 12),
              if (_bonusAction == 'accumulate')
                Row(
                  children: [
                    SizedBox(
                      width: 120,
                      child: TextField(
                        controller: _percentController,
                        textAlign: TextAlign.right,
                        keyboardType: const TextInputType.numberWithOptions(
                          decimal: true,
                        ),
                        inputFormatters: [
                          FilteringTextInputFormatter.allow(RegExp(r'[0-9.,]')),
                        ],
                        onTap: () => _selectAll(_percentController),
                        onChanged: (_) => setState(() {}),
                        decoration: const InputDecoration(
                          labelText: 'Процент',
                          suffixText: '%',
                          isDense: true,
                          border: OutlineInputBorder(),
                        ),
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Text(
                        'Бонус +$_pointsEarned',
                        textAlign: TextAlign.right,
                        style: const TextStyle(
                          color: _cashColor,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ),
                  ],
                )
              else
                Row(
                  children: [
                    SizedBox(
                      width: 140,
                      child: TextField(
                        controller: _spendController,
                        textAlign: TextAlign.right,
                        keyboardType: TextInputType.number,
                        inputFormatters: [
                          FilteringTextInputFormatter.digitsOnly,
                        ],
                        onTap: () => _selectAll(_spendController),
                        onChanged: _onSpendChanged,
                        decoration: const InputDecoration(
                          labelText: 'Списать',
                          isDense: true,
                          border: OutlineInputBorder(),
                        ),
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Text(
                        'Доступно: ${client.points}',
                        textAlign: TextAlign.right,
                        style: const TextStyle(color: Colors.black54),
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

  Widget _buildAcceptButton(double missing) {
    return FilledButton(
      style: FilledButton.styleFrom(
        minimumSize: const Size.fromHeight(52),
        backgroundColor: missing > 0 ? _debtColor : _cashColor,
      ),
      onPressed: _accept,
      child: Text(
        missing > 0
            ? 'Принять в долг · ${formatTenge(_finalTotal)}'
            : 'Принять · ${formatTenge(_finalTotal)}',
        style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w700),
      ),
    );
  }

  Widget _buildTotalCard() {
    return Container(
      padding: const EdgeInsets.all(18),
      decoration: BoxDecoration(
        color: const Color(0xFFF0FDF4),
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: const Color(0xFFBBF7D0)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text(
            'Сумма к оплате',
            style: TextStyle(fontSize: 13, color: Colors.black54),
          ),
          const SizedBox(height: 8),
          Row(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              if (_pointsSpent > 0) ...[
                Padding(
                  padding: const EdgeInsets.only(bottom: 5, right: 10),
                  child: Text(
                    formatTenge(widget.total),
                    style: const TextStyle(
                      fontSize: 16,
                      color: Colors.black45,
                      decoration: TextDecoration.lineThrough,
                    ),
                  ),
                ),
              ],
              Text(
                formatTenge(_finalTotal),
                style: const TextStyle(
                  fontSize: 30,
                  fontWeight: FontWeight.w800,
                  color: _cashColor,
                ),
              ),
            ],
          ),
          if (_pointsSpent > 0)
            Padding(
              padding: const EdgeInsets.only(top: 6),
              child: Text(
                'Списано бонусов: $_pointsSpent',
                style: const TextStyle(
                  color: _bonusColor,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
        ],
      ),
    );
  }

  Widget _buildChangeBox(double missing) {
    final color = missing > 0 ? _dangerColor : _cashColor;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
      decoration: BoxDecoration(
        color: color.withValues(alpha: .08),
        borderRadius: BorderRadius.circular(12),
      ),
      child: Row(
        children: [
          Icon(
            missing > 0 ? Icons.error_outline : Icons.check_circle_outline,
            color: color,
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Text(
              missing > 0
                  ? 'Не хватает: ${formatTenge(missing)}'
                  : 'Сдача: ${formatTenge(_change)}',
              style: TextStyle(color: color, fontWeight: FontWeight.w700),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildDebtCard(double missing) {
    final debtor = _debtClient;
    return Card(
      margin: EdgeInsets.zero,
      child: ListTile(
        onTap: _pickDebtClient,
        leading: const Icon(Icons.handshake_outlined, color: _debtColor),
        title: Text(
          debtor == null ? 'Продать в долг' : 'В долг: ${formatTenge(missing)}',
          style: const TextStyle(fontWeight: FontWeight.w600),
        ),
        subtitle: Text(
          debtor == null
              ? 'Выберите клиента-должника'
              : [
                  debtor.name,
                  if (debtor.phone.isNotEmpty) debtor.phone,
                ].join(' · '),
        ),
        trailing: debtor == null
            ? const Icon(Icons.chevron_right)
            : IconButton(
                tooltip: 'Сбросить должника',
                icon: const Icon(Icons.close),
                onPressed: () => setState(() => _debtClient = null),
              ),
      ),
    );
  }

  Widget _buildClientCard() {
    final client = _client;
    final String subtitle;
    if (_clientsLoading) {
      subtitle = 'Загрузка клиентов…';
    } else if (_clientsError != null) {
      subtitle = 'Клиенты не загрузились: $_clientsError';
    } else if (client == null) {
      subtitle = 'Нажмите, чтобы выбрать клиента';
    } else {
      subtitle = 'Бонусов: ${client.points}';
    }

    return Card(
      margin: EdgeInsets.zero,
      child: ListTile(
        onTap: _clientsLoading ? null : _pickClient,
        leading: CircleAvatar(
          backgroundColor: _bonusColor.withValues(alpha: .12),
          child: const Icon(Icons.stars_outlined, color: _bonusColor),
        ),
        title: Text(
          client?.name ?? 'Не выбран',
          style: const TextStyle(fontWeight: FontWeight.w600),
        ),
        subtitle: Text(subtitle),
        trailing: client != null
            ? IconButton(
                tooltip: 'Убрать клиента',
                icon: const Icon(Icons.close),
                onPressed: _clearClient,
              )
            : _clientsError != null
                ? IconButton(
                    tooltip: 'Повторить',
                    icon: const Icon(Icons.refresh),
                    onPressed: _loadClients,
                  )
                : const Icon(Icons.chevron_right),
      ),
    );
  }

  static void _selectAll(TextEditingController controller) {
    controller.selection = TextSelection(
      baseOffset: 0,
      extentOffset: controller.text.length,
    );
  }
}

class _SectionTitle extends StatelessWidget {
  const _SectionTitle(this.text);

  final String text;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: Text(
        text,
        style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w700),
      ),
    );
  }
}

class _AmountField extends StatelessWidget {
  const _AmountField({
    required this.label,
    required this.controller,
    required this.onChanged,
    this.autofocus = false,
  });

  final String label;
  final TextEditingController controller;
  final ValueChanged<String> onChanged;
  final bool autofocus;

  @override
  Widget build(BuildContext context) {
    return TextField(
      controller: controller,
      autofocus: autofocus,
      textAlign: TextAlign.right,
      keyboardType: const TextInputType.numberWithOptions(decimal: true),
      inputFormatters: [
        FilteringTextInputFormatter.allow(RegExp(r'[0-9.,]')),
      ],
      onTap: () => _PaymentScreenState._selectAll(controller),
      onChanged: onChanged,
      style: const TextStyle(fontSize: 22, fontWeight: FontWeight.w700),
      decoration: InputDecoration(
        labelText: label,
        border: const OutlineInputBorder(),
        isDense: true,
      ),
    );
  }
}

class _BonusActionButton extends StatelessWidget {
  const _BonusActionButton({
    required this.label,
    required this.color,
    required this.selected,
    required this.onTap,
  });

  final String label;
  final Color color;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: selected ? color : color.withValues(alpha: .08),
      borderRadius: BorderRadius.circular(10),
      child: InkWell(
        borderRadius: BorderRadius.circular(10),
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 12),
          child: Text(
            label,
            textAlign: TextAlign.center,
            style: TextStyle(
              color: selected ? Colors.white : color,
              fontWeight: FontWeight.w700,
            ),
          ),
        ),
      ),
    );
  }
}

class _ClientPickerSheet extends StatefulWidget {
  const _ClientPickerSheet({required this.clients});

  final List<BonusClient> clients;

  @override
  State<_ClientPickerSheet> createState() => _ClientPickerSheetState();
}

class _ClientPickerSheetState extends State<_ClientPickerSheet> {
  final _searchController = TextEditingController();
  String _query = '';

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final query = _query.trim().toLowerCase();
    final filtered = query.isEmpty
        ? widget.clients
        : widget.clients
            .where(
              (client) =>
                  client.name.toLowerCase().contains(query) ||
                  client.phone.toLowerCase().contains(query),
            )
            .toList(growable: false);

    final insets = MediaQuery.viewInsetsOf(context).bottom;
    final screenHeight = MediaQuery.sizeOf(context).height;
    return Padding(
      padding: EdgeInsets.only(bottom: insets),
      child: SizedBox(
        height: math.min(screenHeight * .7, screenHeight - insets - 40),
        child: Column(
          children: [
            const Padding(
              padding: EdgeInsets.fromLTRB(20, 18, 20, 8),
              child: Align(
                alignment: Alignment.centerLeft,
                child: Text(
                  'Выбор клиента',
                  style: TextStyle(fontSize: 18, fontWeight: FontWeight.w700),
                ),
              ),
            ),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16),
              child: TextField(
                controller: _searchController,
                autofocus: false,
                onChanged: (value) => setState(() => _query = value),
                decoration: const InputDecoration(
                  hintText: 'Поиск по имени или телефону',
                  prefixIcon: Icon(Icons.search),
                  border: OutlineInputBorder(),
                  isDense: true,
                ),
              ),
            ),
            const SizedBox(height: 8),
            Expanded(
              child: filtered.isEmpty
                  ? const Center(
                      child: Text(
                        'Клиенты не найдены.\nСписок пополняется синхронизацией.',
                        textAlign: TextAlign.center,
                        style: TextStyle(color: Colors.black54),
                      ),
                    )
                  : ListView.separated(
                      itemCount: filtered.length,
                      separatorBuilder: (_, __) => const Divider(height: 1),
                      itemBuilder: (_, index) {
                        final client = filtered[index];
                        return ListTile(
                          title: Text(client.name),
                          subtitle:
                              client.phone.isEmpty ? null : Text(client.phone),
                          trailing: Text(
                            '${client.points} б.',
                            style: const TextStyle(
                              color: Color(0xFF7C3AED),
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                          onTap: () => Navigator.of(context).pop(client),
                        );
                      },
                    ),
            ),
          ],
        ),
      ),
    );
  }
}

class _DebtClientPickerSheet extends StatefulWidget {
  const _DebtClientPickerSheet({required this.dataSource});

  final PaymentLocalDataSource dataSource;

  @override
  State<_DebtClientPickerSheet> createState() => _DebtClientPickerSheetState();
}

class _DebtClientPickerSheetState extends State<_DebtClientPickerSheet> {
  final _searchController = TextEditingController();
  List<DebtClient>? _clients;
  String _query = '';
  bool _loading = true;
  String? _error;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final clients = await widget.dataSource.loadDebtClients();
      if (!mounted) return;
      setState(() => _clients = clients);
    } catch (error) {
      if (!mounted) return;
      setState(() => _error = error.toString());
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<void> _addClient() async {
    final created = await showDialog<DebtClient>(
      context: context,
      builder: (_) => _NewDebtClientDialog(dataSource: widget.dataSource),
    );
    if (!mounted || created == null) return;
    Navigator.of(context).pop(created);
  }

  @override
  Widget build(BuildContext context) {
    final clients = _clients ?? const <DebtClient>[];
    final query = _query.trim().toLowerCase();
    final filtered = query.isEmpty
        ? clients
        : clients
            .where(
              (client) =>
                  client.name.toLowerCase().contains(query) ||
                  client.phone.toLowerCase().contains(query) ||
                  client.comment.toLowerCase().contains(query),
            )
            .toList(growable: false);

    final insets = MediaQuery.viewInsetsOf(context).bottom;
    final screenHeight = MediaQuery.sizeOf(context).height;
    return Padding(
      padding: EdgeInsets.only(bottom: insets),
      child: SizedBox(
        height: math.min(screenHeight * .75, screenHeight - insets - 40),
        child: Column(
          children: [
            const Padding(
              padding: EdgeInsets.fromLTRB(20, 18, 20, 8),
              child: Align(
                alignment: Alignment.centerLeft,
                child: Text(
                  'Клиенты в долг',
                  style: TextStyle(fontSize: 18, fontWeight: FontWeight.w700),
                ),
              ),
            ),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16),
              child: TextField(
                controller: _searchController,
                onChanged: (value) => setState(() => _query = value),
                decoration: const InputDecoration(
                  hintText: 'Поиск по имени, телефону или комментарию',
                  prefixIcon: Icon(Icons.search),
                  border: OutlineInputBorder(),
                  isDense: true,
                ),
              ),
            ),
            const SizedBox(height: 8),
            Expanded(
              child: _loading
                  ? const Center(child: CircularProgressIndicator())
                  : _error != null
                      ? Center(
                          child: Padding(
                            padding: const EdgeInsets.all(24),
                            child: Column(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Text(
                                  _error!,
                                  textAlign: TextAlign.center,
                                  style: const TextStyle(color: Colors.black54),
                                ),
                                const SizedBox(height: 12),
                                OutlinedButton(
                                  onPressed: _load,
                                  child: const Text('Повторить'),
                                ),
                              ],
                            ),
                          ),
                        )
                      : filtered.isEmpty
                          ? const Center(
                              child: Text(
                                'Нет клиентов в долг',
                                style: TextStyle(color: Colors.black54),
                              ),
                            )
                          : ListView.separated(
                              itemCount: filtered.length,
                              separatorBuilder: (_, __) =>
                                  const Divider(height: 1),
                              itemBuilder: (_, index) {
                                final client = filtered[index];
                                return ListTile(
                                  title: Text(client.name),
                                  subtitle: Text(
                                    [
                                      if (client.phone.isNotEmpty) client.phone,
                                      if (client.comment.isNotEmpty)
                                        client.comment,
                                    ].join(' · '),
                                  ),
                                  onTap: () =>
                                      Navigator.of(context).pop(client),
                                );
                              },
                            ),
            ),
            SafeArea(
              top: false,
              child: Padding(
                padding: const EdgeInsets.fromLTRB(16, 8, 16, 12),
                child: OutlinedButton.icon(
                  onPressed: _addClient,
                  icon: const Icon(Icons.person_add_alt_1_outlined),
                  label: const Text('Добавить клиента'),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _NewDebtClientDialog extends StatefulWidget {
  const _NewDebtClientDialog({required this.dataSource});

  final PaymentLocalDataSource dataSource;

  @override
  State<_NewDebtClientDialog> createState() => _NewDebtClientDialogState();
}

class _NewDebtClientDialogState extends State<_NewDebtClientDialog> {
  final _nameController = TextEditingController();
  final _phoneController = TextEditingController();
  final _commentController = TextEditingController();
  bool _saving = false;
  String? _error;

  @override
  void dispose() {
    _nameController.dispose();
    _phoneController.dispose();
    _commentController.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    final name = _nameController.text.trim();
    if (name.isEmpty || _saving) return;

    setState(() {
      _saving = true;
      _error = null;
    });
    try {
      final client = await widget.dataSource.addDebtClient(
        name: name,
        phone: _phoneController.text,
        comment: _commentController.text,
      );
      if (!mounted) return;
      Navigator.of(context).pop(client);
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _saving = false;
        _error = error.toString();
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: const Text('Новый клиент в долг'),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          TextField(
            controller: _nameController,
            autofocus: true,
            onChanged: (_) => setState(() {}),
            decoration: const InputDecoration(labelText: 'ФИО'),
          ),
          const SizedBox(height: 10),
          TextField(
            controller: _phoneController,
            keyboardType: TextInputType.phone,
            decoration: const InputDecoration(labelText: 'Телефон'),
          ),
          const SizedBox(height: 10),
          TextField(
            controller: _commentController,
            decoration: const InputDecoration(labelText: 'Комментарий'),
          ),
          if (_error != null)
            Padding(
              padding: const EdgeInsets.only(top: 12),
              child: Text(
                _error!,
                style: const TextStyle(color: Color(0xFFBE123C)),
              ),
            ),
        ],
      ),
      actions: [
        TextButton(
          onPressed: _saving ? null : () => Navigator.of(context).pop(),
          child: const Text('Отмена'),
        ),
        FilledButton(
          onPressed:
              _saving || _nameController.text.trim().isEmpty ? null : _save,
          child: Text(_saving ? 'Сохранение...' : 'Добавить'),
        ),
      ],
    );
  }
}

String _formatAmount(double value) {
  if (value == value.truncateToDouble()) return value.toInt().toString();
  return value.toStringAsFixed(2);
}

double _parseAmount(String raw) {
  final normalized = raw.trim().replaceAll(' ', '').replaceAll(',', '.');
  return double.tryParse(normalized) ?? 0;
}
