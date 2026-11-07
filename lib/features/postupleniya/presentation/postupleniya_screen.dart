import 'package:flutter/material.dart';

import '../../../core/utils/formatters.dart';
import '../../../widgets/empty_view.dart';
import '../../../widgets/error_view.dart';
import '../../../widgets/loading_view.dart';
import '../data/receipt_models.dart';
import '../data/receipts_repository.dart';
import 'new_receipt_screen.dart';
import 'postuplenie_detail_screen.dart';

class PostupleniyaScreen extends StatefulWidget {
  const PostupleniyaScreen({super.key});

  @override
  State<PostupleniyaScreen> createState() => _PostupleniyaScreenState();
}

class _PostupleniyaScreenState extends State<PostupleniyaScreen> {
  final _repository = ReceiptsRepository();
  final _controller = TextEditingController();

  List<ReceiptSummaryModel> _receipts = const [];
  bool _isLoading = true;
  bool _isRefreshing = false;
  String? _errorMessage;
  String? _infoMessage;

  @override
  void initState() {
    super.initState();
    _loadReceipts();
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  Future<void> _loadReceipts() async {
    final query = _controller.text.trim();

    setState(() {
      _isLoading = true;
      _errorMessage = null;
      _infoMessage = null;
    });

    final localReceipts = await _repository.getLocalReceipts(query: query);

    if (!mounted) {
      return;
    }

    setState(() {
      _receipts = localReceipts;
      _isLoading = false;
    });
  }

  Future<void> _syncReceipts({bool showBlockingError = false}) async {
    if (_isRefreshing) {
      return;
    }

    setState(() {
      _isRefreshing = true;
      if (!showBlockingError) {
        _errorMessage = null;
      }
    });

    try {
      final syncedCount = await _repository.syncReceipts();
      final refreshed = await _repository.getLocalReceipts(
        query: _controller.text,
      );

      if (!mounted) {
        return;
      }

      setState(() {
        _receipts = refreshed;
        _errorMessage = null;
        _infoMessage = syncedCount == 0
            ? 'Синхронизация завершена, поступлений не найдено'
            : 'Синхронизировано поступлений: $syncedCount';
      });
    } catch (error) {
      if (!mounted) {
        return;
      }

      setState(() {
        if (showBlockingError) {
          _errorMessage = error.toString();
        } else {
          _infoMessage = 'Нет сети.';
        }
      });
    } finally {
      if (mounted) {
        setState(() {
          _isRefreshing = false;
        });
      }
    }
  }

  void _search() {
    _loadReceipts();
  }

  Future<void> _reload() async {
    await _syncReceipts(showBlockingError: _receipts.isEmpty);
  }

  Future<void> _createReceipt() async {
    final saved = await Navigator.of(context).push<bool>(
      MaterialPageRoute(builder: (_) => const NewReceiptScreen()),
    );
    if (saved == true && mounted) {
      await _loadReceipts();
    }
  }

  Future<void> _editReceipt(String receiptUuid) async {
    final saved = await Navigator.of(context).push<bool>(
      MaterialPageRoute(
        builder: (_) => NewReceiptScreen(receiptUuid: receiptUuid),
      ),
    );
    if (saved != true || !mounted) return;
    await _loadReceipts();
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(content: Text('Накладная обновлена.')),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        centerTitle: true,
        title: const FittedBox(
          fit: BoxFit.scaleDown,
          child: Text('Поступления'),
        ),
        actions: [
          IconButton(
            onPressed: _createReceipt,
            icon: const Icon(Icons.add),
            tooltip: 'Добавить накладную',
          ),
          if (_isRefreshing)
            const Padding(
              padding: EdgeInsets.only(right: 16),
              child: Center(
                child: SizedBox(
                  width: 18,
                  height: 18,
                  child: CircularProgressIndicator(strokeWidth: 2),
                ),
              ),
            )
          else
            IconButton(
              onPressed: _reload,
              icon: const Icon(Icons.refresh),
            ),
        ],
      ),
      body: Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 16, 16, 10),
            child: Row(
              children: [
                Expanded(
                  child: TextField(
                    controller: _controller,
                    onSubmitted: (_) => _search(),
                    decoration: const InputDecoration(
                      hintText: 'Поиск по контрагенту',
                      prefixIcon: Icon(Icons.search),
                    ),
                  ),
                ),
                const SizedBox(width: 12),
                FilledButton(
                  onPressed: _search,
                  child: const Text('Найти'),
                ),
              ],
            ),
          ),
          if (_infoMessage != null)
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 0, 16, 10),
              child: Container(
                width: double.infinity,
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: const Color(0xFFECFDF5),
                  borderRadius: BorderRadius.circular(12),
                ),
                child: Text(
                  _infoMessage!,
                  style: const TextStyle(
                    color: Color(0xFF15803D),
                    fontSize: 13,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
            ),
          Expanded(
            child: Builder(
              builder: (context) {
                if (_isLoading) {
                  return const LoadingView();
                }

                if (_errorMessage != null && _receipts.isEmpty) {
                  return ErrorView(
                    message: _errorMessage!,
                    onRetry: _reload,
                  );
                }

                if (_receipts.isEmpty) {
                  return const EmptyView('Поступления не найдены');
                }

                return RefreshIndicator(
                  onRefresh: _reload,
                  child: ListView.separated(
                    padding: const EdgeInsets.fromLTRB(16, 6, 16, 16),
                    itemCount: _receipts.length,
                    separatorBuilder: (_, __) => const Divider(
                      height: 1,
                      thickness: 1,
                      color: Color(0xFFEDF0EE),
                    ),
                    itemBuilder: (context, index) {
                      final receipt = _receipts[index];
                      return _ReceiptTile(
                        item: receipt,
                        onTap: () => Navigator.of(context).push(
                          MaterialPageRoute(
                            builder: (_) => PostuplenieDetailScreen(
                              receiptUuid: receipt.uuid,
                            ),
                          ),
                        ),
                        onEdit: () => _editReceipt(receipt.uuid),
                      );
                    },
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

class _ReceiptTile extends StatelessWidget {
  const _ReceiptTile({
    required this.item,
    required this.onTap,
    required this.onEdit,
  });

  final ReceiptSummaryModel item;
  final VoidCallback onTap;
  final VoidCallback onEdit;

  @override
  Widget build(BuildContext context) {
    return InkWell(
      onTap: onTap,
      onLongPress: onEdit,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 2, vertical: 9),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Expanded(
                  child: Text(
                    item.kontragent.isEmpty ? '-' : item.kontragent,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      fontSize: 14.5,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                Text(
                  _shortDateTime(item.date),
                  style: const TextStyle(
                    fontSize: 11.5,
                    color: Colors.black54,
                  ),
                ),
              ],
            ),
            const SizedBox(height: 6),
            Row(
              children: [
                _MetricCell(label: 'зак', value: item.purchaseSum),
                _MetricCell(label: 'опт', value: item.wholesaleSum),
                _MetricCell(label: 'розн', value: item.retailSum),
                _MetricCell(
                  label: 'приб опт',
                  value: item.wholesaleSum - item.purchaseSum,
                  signed: true,
                ),
                _MetricCell(
                  label: 'приб розн',
                  value: item.retailSum - item.purchaseSum,
                  signed: true,
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

class _MetricCell extends StatelessWidget {
  const _MetricCell({
    required this.label,
    required this.value,
    this.signed = false,
  });

  final String label;
  final double value;
  final bool signed;

  @override
  Widget build(BuildContext context) {
    final color = !signed
        ? const Color(0xFF122019)
        : value > 0
            ? const Color(0xFF15803D)
            : value < 0
                ? const Color(0xFFBE123C)
                : Colors.black54;
    final text = signed
        ? '${value > 0 ? '+' : value < 0 ? '-' : ''}${formatMoneyShort(value.abs())}'
        : formatMoneyShort(value);

    return Expanded(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            label,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(
              fontSize: 9,
              height: 1.1,
              color: Colors.black45,
            ),
          ),
          const SizedBox(height: 1),
          FittedBox(
            fit: BoxFit.scaleDown,
            alignment: Alignment.centerLeft,
            child: Text(
              text,
              maxLines: 1,
              style: TextStyle(
                fontSize: 12,
                height: 1.15,
                fontWeight: FontWeight.w700,
                color: color,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

String _shortDateTime(String raw) {
  final value = raw.trim();
  final date = DateTime.tryParse(value);
  if (date == null) {
    return value.isEmpty ? '-' : value;
  }
  return '${_pad(date.day)}.${_pad(date.month)}.${_pad(date.year % 100)}'
      ' ${_pad(date.hour)}:${_pad(date.minute)}';
}

String _pad(int value) => value.toString().padLeft(2, '0');
