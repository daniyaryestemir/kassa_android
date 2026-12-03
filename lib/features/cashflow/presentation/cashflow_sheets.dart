import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../../core/utils/formatters.dart';
import '../data/cashflow_local_data_source.dart';
import '../data/cashflow_models.dart';

const _expenseColors = <String, Color>{
  'Закупка': Color(0xFFF4511E),
  'Аренда': Color(0xFF1E88E5),
  'Зарплата': Color(0xFF8E24AA),
  'Расходы': Color(0xFF00897B),
};

const _transferOperations = [
  'Наличные → Карта',
  'Карта → Наличные',
  'Изъять из наличных',
  'Изъять с карты',
  'Положить в наличные',
  'Положить в карту',
];

Future<bool> showExpenseSheet(
  BuildContext context,
  CashflowLocalDataSource source,
  String category,
) async {
  final result = await showModalBottomSheet<bool>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    builder: (_) => _ExpenseSheet(source: source, category: category),
  );
  return result ?? false;
}

Future<bool> showTransferSheet(
  BuildContext context,
  CashflowLocalDataSource source,
) async {
  final result = await showModalBottomSheet<bool>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    builder: (_) => _TransferSheet(source: source),
  );
  return result ?? false;
}

Future<bool> showDebtOperationDialog(
  BuildContext context,
  CashflowLocalDataSource source,
  DebtBalance client, {
  required bool give,
}) async {
  final result = await showDialog<bool>(
    context: context,
    builder: (_) =>
        _DebtOperationDialog(source: source, client: client, give: give),
  );
  return result ?? false;
}

Future<bool> showNewDebtClientDialog(
  BuildContext context,
  CashflowLocalDataSource source,
) async {
  final result = await showDialog<bool>(
    context: context,
    builder: (_) => _NewDebtClientDialog(source: source),
  );
  return result ?? false;
}

class _SheetFrame extends StatelessWidget {
  const _SheetFrame({required this.children});

  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: EdgeInsets.fromLTRB(
        20,
        16,
        20,
        20 + MediaQuery.viewInsetsOf(context).bottom,
      ),
      child: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: children,
        ),
      ),
    );
  }
}

class _ExpenseSheet extends StatefulWidget {
  const _ExpenseSheet({required this.source, required this.category});

  final CashflowLocalDataSource source;
  final String category;

  @override
  State<_ExpenseSheet> createState() => _ExpenseSheetState();
}

class _ExpenseSheetState extends State<_ExpenseSheet> {
  final _cashController = TextEditingController();
  final _cardController = TextEditingController();
  final _commentController = TextEditingController();
  bool _saving = false;
  String? _error;

  @override
  void dispose() {
    _cashController.dispose();
    _cardController.dispose();
    _commentController.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    final cash = parseCashflowAmount(_cashController.text) ?? 0.0;
    final card = parseCashflowAmount(_cardController.text) ?? 0.0;
    if (cash <= 0 && card <= 0) {
      setState(() => _error = 'Введите сумму наличными или на карту.');
      return;
    }
    setState(() {
      _saving = true;
      _error = null;
    });
    try {
      await widget.source.saveExpense(
        category: widget.category,
        cash: cash,
        card: card,
        comment: _commentController.text.trim(),
      );
      if (!mounted) return;
      Navigator.of(context).pop(true);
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
    final color = _expenseColors[widget.category] ?? Colors.blueGrey;
    return _SheetFrame(
      children: [
        Text(
          widget.category,
          style: TextStyle(
              fontSize: 20, fontWeight: FontWeight.w900, color: color),
        ),
        const SizedBox(height: 12),
        _AmountField(controller: _cashController, label: 'Наличные, ₸'),
        const SizedBox(height: 10),
        _AmountField(controller: _cardController, label: 'Карта, ₸'),
        const SizedBox(height: 10),
        TextField(
          controller: _commentController,
          maxLines: 2,
          decoration: const InputDecoration(
            labelText: 'Комментарий',
            border: OutlineInputBorder(),
            isDense: true,
          ),
        ),
        if (_error != null) _ErrorText(_error!),
        const SizedBox(height: 14),
        FilledButton(
          onPressed: _saving ? null : _save,
          style: FilledButton.styleFrom(
            backgroundColor: color,
            minimumSize: const Size.fromHeight(46),
          ),
          child: Text(
            _saving
                ? 'Сохранение...'
                : expenseCategoryActions[widget.category]!,
            style: const TextStyle(fontWeight: FontWeight.w800),
          ),
        ),
      ],
    );
  }
}

class _TransferSheet extends StatefulWidget {
  const _TransferSheet({required this.source});

  final CashflowLocalDataSource source;

  @override
  State<_TransferSheet> createState() => _TransferSheetState();
}

class _TransferSheetState extends State<_TransferSheet> {
  final _amountController = TextEditingController();
  final _commentController = TextEditingController();
  String _operation = _transferOperations.first;
  bool _saving = false;
  String? _error;

  @override
  void dispose() {
    _amountController.dispose();
    _commentController.dispose();
    super.dispose();
  }

  String get _actionLabel {
    if (_operation.startsWith('Положить')) return 'Положить';
    if (_operation.startsWith('Изъять')) return 'Изъять';
    return 'Выполнить перевод';
  }

  Future<void> _save() async {
    final amount = parseCashflowAmount(_amountController.text) ?? 0.0;
    if (amount <= 0) {
      setState(() => _error = 'Введите корректную сумму.');
      return;
    }
    setState(() {
      _saving = true;
      _error = null;
    });
    final comment = _commentController.text.trim();
    try {
      if (_operation.contains('→')) {
        final parts = _operation.split('→');
        await widget.source.transfer(
          from: parts[0].trim(),
          to: parts[1].trim(),
          amount: amount,
          comment: comment,
        );
      } else {
        final deposit = _operation.startsWith('Положить');
        await widget.source.withdraw(
          method: _operation.contains('налич') ? 'Наличные' : 'Карта',
          deposit: deposit,
          amount: amount,
          comment: comment,
        );
      }
      if (!mounted) return;
      Navigator.of(context).pop(true);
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
    return _SheetFrame(
      children: [
        const Text(
          'Перевод / Изъятие',
          style: TextStyle(fontSize: 20, fontWeight: FontWeight.w900),
        ),
        const SizedBox(height: 12),
        DropdownButtonFormField<String>(
          initialValue: _operation,
          isExpanded: true,
          decoration: const InputDecoration(
            labelText: 'Действие',
            border: OutlineInputBorder(),
            isDense: true,
          ),
          items: [
            for (final operation in _transferOperations)
              DropdownMenuItem(value: operation, child: Text(operation)),
          ],
          onChanged: (value) {
            if (value != null) setState(() => _operation = value);
          },
        ),
        const SizedBox(height: 10),
        _AmountField(controller: _amountController, label: 'Сумма, ₸'),
        const SizedBox(height: 10),
        TextField(
          controller: _commentController,
          maxLines: 2,
          decoration: const InputDecoration(
            labelText: 'Комментарий',
            border: OutlineInputBorder(),
            isDense: true,
          ),
        ),
        if (_error != null) _ErrorText(_error!),
        const SizedBox(height: 14),
        FilledButton(
          onPressed: _saving ? null : _save,
          style: FilledButton.styleFrom(
            backgroundColor: const Color(0xFF43A047),
            minimumSize: const Size.fromHeight(46),
          ),
          child: Text(
            _saving ? 'Сохранение...' : _actionLabel,
            style: const TextStyle(fontWeight: FontWeight.w800),
          ),
        ),
      ],
    );
  }
}

class _DebtOperationDialog extends StatefulWidget {
  const _DebtOperationDialog({
    required this.source,
    required this.client,
    required this.give,
  });

  final CashflowLocalDataSource source;
  final DebtBalance client;
  final bool give;

  @override
  State<_DebtOperationDialog> createState() => _DebtOperationDialogState();
}

class _DebtOperationDialogState extends State<_DebtOperationDialog> {
  final _amountController = TextEditingController();
  final _commentController = TextEditingController();
  DateTime _date = DateTime.now();
  bool _saving = false;
  String? _error;

  @override
  void dispose() {
    _amountController.dispose();
    _commentController.dispose();
    super.dispose();
  }

  Future<void> _pickDate() async {
    final picked = await showDatePicker(
      context: context,
      initialDate: _date,
      firstDate: DateTime(2020),
      lastDate: DateTime.now().add(const Duration(days: 365)),
    );
    if (picked != null) setState(() => _date = picked);
  }

  Future<void> _save() async {
    final amount = parseCashflowAmount(_amountController.text) ?? 0.0;
    if (amount == 0) {
      setState(() => _error = 'Введите корректную сумму.');
      return;
    }
    if (!widget.give && amount <= 0) {
      setState(() => _error = 'Сумма возврата должна быть больше нуля.');
      return;
    }
    setState(() {
      _saving = true;
      _error = null;
    });
    try {
      await widget.source.saveDebtOperation(
        client: widget.client,
        give: widget.give,
        amount: amount,
        comment: _commentController.text.trim(),
        timestamp: cashflowTimestamp(_date),
      );
      if (!mounted) return;
      Navigator.of(context).pop(true);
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
    final color =
        widget.give ? const Color(0xFFEF6C00) : const Color(0xFF2E7D32);
    final title = widget.give ? 'Дать в долг' : 'Вернуть долг';
    return AlertDialog(
      title: Text(title,
          style: TextStyle(color: color, fontWeight: FontWeight.w900)),
      content: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              widget.client.name,
              style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w700),
            ),
            const SizedBox(height: 2),
            Text(
              'Текущий долг: ${formatTenge(widget.client.balance)}',
              style: const TextStyle(color: Color(0xFF455A64)),
            ),
            const SizedBox(height: 12),
            _AmountField(
              controller: _amountController,
              label: 'Сумма, ₸',
              hint: widget.give ? 'Можно с минусом' : null,
            ),
            const SizedBox(height: 10),
            _DateField(date: _date, onTap: _pickDate),
            const SizedBox(height: 10),
            TextField(
              controller: _commentController,
              maxLines: 2,
              decoration: const InputDecoration(
                labelText: 'Комментарий',
                border: OutlineInputBorder(),
                isDense: true,
              ),
            ),
            if (_error != null) _ErrorText(_error!),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: _saving ? null : () => Navigator.of(context).pop(false),
          child: const Text('Отмена'),
        ),
        FilledButton(
          onPressed: _saving ? null : _save,
          style: FilledButton.styleFrom(backgroundColor: color),
          child: Text(_saving ? 'Сохранение...' : title),
        ),
      ],
    );
  }
}

class _NewDebtClientDialog extends StatefulWidget {
  const _NewDebtClientDialog({required this.source});

  final CashflowLocalDataSource source;

  @override
  State<_NewDebtClientDialog> createState() => _NewDebtClientDialogState();
}

class _NewDebtClientDialogState extends State<_NewDebtClientDialog> {
  final _nameController = TextEditingController();
  final _phoneController = TextEditingController();
  final _commentController = TextEditingController();
  final _amountController = TextEditingController();
  String _kind = 'Дать в долг';
  DateTime _date = DateTime.now();
  bool _saving = false;
  String? _error;

  @override
  void dispose() {
    _nameController.dispose();
    _phoneController.dispose();
    _commentController.dispose();
    _amountController.dispose();
    super.dispose();
  }

  Future<void> _pickDate() async {
    final picked = await showDatePicker(
      context: context,
      initialDate: _date,
      firstDate: DateTime(2020),
      lastDate: DateTime.now().add(const Duration(days: 365)),
    );
    if (picked != null) setState(() => _date = picked);
  }

  Future<void> _save() async {
    final name = _nameController.text.trim();
    if (name.isEmpty) {
      setState(() => _error = 'Имя обязательно.');
      return;
    }
    final amount = parseCashflowAmount(_amountController.text) ?? 0.0;
    if (amount == 0) {
      setState(() => _error = 'Введите корректную сумму долга.');
      return;
    }
    final give = _kind == 'Дать в долг';
    if (!give && amount <= 0) {
      setState(() => _error = 'Сумма возврата должна быть больше нуля.');
      return;
    }
    setState(() {
      _saving = true;
      _error = null;
    });
    try {
      final client = await widget.source.createDebtClient(
        name: name,
        phone: _phoneController.text,
        comment: _commentController.text,
      );
      await widget.source.saveDebtOperation(
        client: client,
        give: give,
        amount: amount,
        comment: _commentController.text.trim(),
        timestamp: cashflowTimestamp(_date),
      );
      if (!mounted) return;
      Navigator.of(context).pop(true);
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
      title: const Text(
        'Новый клиент',
        style: TextStyle(color: Color(0xFF1565C0), fontWeight: FontWeight.w900),
      ),
      content: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            TextField(
              controller: _nameController,
              autofocus: true,
              decoration: const InputDecoration(
                labelText: 'Имя *',
                border: OutlineInputBorder(),
                isDense: true,
              ),
            ),
            const SizedBox(height: 10),
            TextField(
              controller: _phoneController,
              keyboardType: TextInputType.phone,
              decoration: const InputDecoration(
                labelText: 'Телефон',
                border: OutlineInputBorder(),
                isDense: true,
              ),
            ),
            const SizedBox(height: 10),
            TextField(
              controller: _commentController,
              decoration: const InputDecoration(
                labelText: 'Комментарий',
                border: OutlineInputBorder(),
                isDense: true,
              ),
            ),
            const SizedBox(height: 10),
            DropdownButtonFormField<String>(
              initialValue: _kind,
              decoration: const InputDecoration(
                labelText: 'Тип операции',
                border: OutlineInputBorder(),
                isDense: true,
              ),
              items: const [
                DropdownMenuItem(
                    value: 'Дать в долг', child: Text('Дать в долг')),
                DropdownMenuItem(
                  value: 'Вернуть долг',
                  child: Text('Вернуть долг'),
                ),
              ],
              onChanged: (value) {
                if (value != null) setState(() => _kind = value);
              },
            ),
            const SizedBox(height: 10),
            _AmountField(
              controller: _amountController,
              label: 'Сумма, ₸',
              hint: 'Минус — магазин должен клиенту',
            ),
            const SizedBox(height: 10),
            _DateField(date: _date, onTap: _pickDate),
            if (_error != null) _ErrorText(_error!),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: _saving ? null : () => Navigator.of(context).pop(false),
          child: const Text('Отмена'),
        ),
        FilledButton(
          onPressed: _saving ? null : _save,
          style:
              FilledButton.styleFrom(backgroundColor: const Color(0xFF1565C0)),
          child: Text(_saving ? 'Сохранение...' : 'Сохранить'),
        ),
      ],
    );
  }
}

class _AmountField extends StatelessWidget {
  const _AmountField(
      {required this.controller, required this.label, this.hint});

  final TextEditingController controller;
  final String label;
  final String? hint;

  @override
  Widget build(BuildContext context) {
    return TextField(
      controller: controller,
      keyboardType:
          const TextInputType.numberWithOptions(decimal: true, signed: true),
      inputFormatters: [
        FilteringTextInputFormatter.allow(RegExp(r'[0-9\-., ]')),
      ],
      decoration: InputDecoration(
        labelText: label,
        hintText: hint,
        border: const OutlineInputBorder(),
        isDense: true,
      ),
    );
  }
}

class _DateField extends StatelessWidget {
  const _DateField({required this.date, required this.onTap});

  final DateTime date;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(12),
      child: InputDecorator(
        decoration: const InputDecoration(
          labelText: 'Дата',
          border: OutlineInputBorder(),
          isDense: true,
        ),
        child: Row(
          children: [
            Expanded(child: Text(cashflowDateLabel(date))),
            const Icon(Icons.calendar_today_outlined, size: 18),
          ],
        ),
      ),
    );
  }
}

class _ErrorText extends StatelessWidget {
  const _ErrorText(this.text);

  final String text;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(top: 10),
      child: Text(text, style: const TextStyle(color: Color(0xFFBE123C))),
    );
  }
}

double? parseCashflowAmount(String raw) {
  final cleaned = raw
      .trim()
      .replaceAll(' ', '')
      .replaceAll('\u00a0', '')
      .replaceAll('₸', '')
      .replaceAll(',', '.');
  if (cleaned.isEmpty || cleaned == '-') return null;
  return double.tryParse(cleaned);
}

String cashflowDateLabel(DateTime date) {
  String two(int value) => value.toString().padLeft(2, '0');
  return '${two(date.day)}.${two(date.month)}.${date.year}';
}

String cashflowTimestamp(DateTime date) {
  String two(int value) => value.toString().padLeft(2, '0');
  final now = DateTime.now();
  return '${date.year}-${two(date.month)}-${two(date.day)} '
      '${two(now.hour)}:${two(now.minute)}:${two(now.second)}';
}
