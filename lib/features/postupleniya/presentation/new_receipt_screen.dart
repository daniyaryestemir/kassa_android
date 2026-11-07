import 'package:flutter/material.dart';
import 'package:permission_handler/permission_handler.dart';
import 'package:uuid/uuid.dart';

import '../../../core/utils/formatters.dart';
import '../../../widgets/error_view.dart';
import '../../../widgets/loading_view.dart';
import '../../nomenklatura/data/product_model.dart';
import '../../nomenklatura/data/products_repository.dart';
import '../../nomenklatura/presentation/barcode_scanner_screen.dart';
import '../../nomenklatura/presentation/new_product_screen.dart';
import '../data/receipt_models.dart';
import '../data/receipts_repository.dart';

class NewReceiptScreen extends StatefulWidget {
  const NewReceiptScreen({this.receiptUuid, super.key});

  final String? receiptUuid;

  bool get isEditing => receiptUuid != null;

  @override
  State<NewReceiptScreen> createState() => _NewReceiptScreenState();
}

class _NewReceiptScreenState extends State<NewReceiptScreen> {
  final _repository = ReceiptsRepository();
  final _productsRepository = ProductsRepository();
  final _uuid = const Uuid();
  final _scrollController = ScrollController();
  final List<_DraftItem> _items = [];
  late Future<List<String>> _suppliersFuture;
  String? _supplier;
  bool _isSaving = false;
  bool _isLoading = false;
  String? _loadError;

  @override
  void initState() {
    super.initState();
    _suppliersFuture = _repository.getLocalSuppliers();
    final receiptUuid = widget.receiptUuid;
    if (receiptUuid != null) {
      _isLoading = true;
      _loadExistingReceipt(receiptUuid, showLoading: false);
    }
  }

  Future<void> _loadExistingReceipt(
    String receiptUuid, {
    bool showLoading = true,
  }) async {
    if (showLoading) {
      setState(() {
        _isLoading = true;
        _loadError = null;
      });
    }
    try {
      final detail = await _repository.getLocalReceiptDetail(receiptUuid);
      if (detail == null) {
        throw StateError('Накладная не найдена.');
      }
      final products = await _productsRepository.getLocalProducts();
      final productsByName = <String, ProductModel>{};
      for (final product in products) {
        final key = _normalizeName(product.name);
        if (key.isEmpty) continue;
        productsByName.putIfAbsent(key, () => product);
      }

      final loadedItems = <_DraftItem>[];
      for (final item in detail.items) {
        final product =
            productsByName[_normalizeName(item.name)] ?? _productFromItem(item);
        loadedItems.add(_DraftItem(product, receiptItem: item));
      }

      if (!mounted) {
        for (final item in loadedItems) {
          item.dispose();
        }
        return;
      }

      setState(() {
        for (final item in _items) {
          item.dispose();
        }
        _items
          ..clear()
          ..addAll(loadedItems);
        final supplier = detail.receipt.kontragent.trim();
        _supplier = supplier.isEmpty ? null : supplier;
        _isLoading = false;
        _loadError = null;
      });
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _isLoading = false;
        _loadError = error.toString();
      });
    }
  }

  ProductModel _productFromItem(ReceiptItemModel item) {
    return ProductModel(
      uuid: '',
      name: item.name,
      stock: 0,
      costPrice: item.costPrice,
      retailPrice: item.retailPrice,
      wholesalePrice: item.wholesalePrice,
      category: '',
      primaryBarcode: '',
      barcodes: const [],
      lastModified: item.lastModified,
      syncStatus: 'synced',
      isDeleted: false,
    );
  }

  @override
  void dispose() {
    _scrollController.dispose();
    for (final item in _items) {
      item.dispose();
    }
    super.dispose();
  }

  Future<void> _pickProduct() async {
    final products = await _productsRepository.getLocalProducts();
    if (!mounted) {
      return;
    }
    final product = await showModalBottomSheet<ProductModel>(
      context: context,
      isScrollControlled: true,
      builder: (context) => _ProductPicker(products: products),
    );
    if (product == null ||
        _items.any((item) =>
            item.product.uuid.isNotEmpty &&
            item.product.uuid == product.uuid)) {
      return;
    }
    setState(() => _items.add(_DraftItem(product)));
    _focusNewItem(_items.length - 1);
  }

  Future<void> _scanProduct() async {
    final permission = await Permission.camera.request();
    if (!permission.isGranted) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Разрешите доступ к камере в настройках телефона.'),
        ),
      );
      return;
    }
    if (!mounted) return;

    final barcode = await Navigator.of(context).push<String>(
      MaterialPageRoute(builder: (_) => const BarcodeScannerScreen()),
    );
    if (!mounted || barcode == null || barcode.isEmpty) return;

    final products = await _productsRepository.getLocalProducts();
    if (!mounted) return;

    ProductModel? product;
    for (final item in products) {
      if (item.primaryBarcode == barcode || item.barcodes.contains(barcode)) {
        product = item;
        break;
      }
    }
    if (product == null) {
      final created = await _createProductWithBarcode(barcode);
      if (!mounted || created == null) return;
      _addScannedProduct(created);
      return;
    }

    _addScannedProduct(product);
  }

  Future<ProductModel?> _createProductWithBarcode(String barcode) async {
    final name = await showDialog<String>(
      context: context,
      builder: (_) => _ProductNameDialog(barcode: barcode),
    );
    if (!mounted || name == null || name.isEmpty) return null;

    final product = ProductModel(
      uuid: _uuid.v4(),
      name: name,
      stock: 0,
      costPrice: 0,
      retailPrice: 0,
      wholesalePrice: 0,
      category: '',
      primaryBarcode: barcode,
      barcodes: [barcode],
      lastModified: DateTime.now().toIso8601String(),
      syncStatus: 'pending',
      isDeleted: false,
    );
    try {
      await _productsRepository.saveLocalProduct(product);
    } catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Не удалось создать товар: $error')),
        );
      }
      return null;
    }
    return product;
  }

  void _addScannedProduct(ProductModel product) {
    final name = _normalizeName(product.name);
    final existing =
        _items.indexWhere((item) => _normalizeName(item.product.name) == name);
    if (existing >= 0) {
      final item = _items[existing];
      item.quantityController.text = _formatEditableNumber(item.quantity + 1);
      setState(() {});
      _focusField(existing, 0);
      return;
    }
    setState(() => _items.add(_DraftItem(product)));
    _focusNewItem(_items.length - 1);
  }

  Future<void> _addSupplier(List<String> suppliers) async {
    final supplier = await showDialog<String>(
      context: context,
      builder: (_) => const _SupplierNameDialog(),
    );

    if (!mounted || supplier == null || supplier.isEmpty) return;
    final updatedSuppliers = [...suppliers];
    if (!updatedSuppliers
        .any((item) => item.toLowerCase() == supplier.toLowerCase())) {
      updatedSuppliers.add(supplier);
      updatedSuppliers
          .sort((a, b) => a.toLowerCase().compareTo(b.toLowerCase()));
    }
    setState(() {
      _supplier = updatedSuppliers.firstWhere(
        (item) => item.toLowerCase() == supplier.toLowerCase(),
      );
      _suppliersFuture = Future.value(updatedSuppliers);
    });
  }

  Future<void> _save() async {
    final supplier = _supplier;
    if (supplier == null || _items.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
            content: Text('Укажите поставщика и добавьте хотя бы один товар.')),
      );
      return;
    }
    final invalid = _items.any((item) => item.quantity <= 0);
    if (invalid) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
            content:
                Text('Количество каждого товара должно быть больше нуля.')),
      );
      return;
    }
    setState(() => _isSaving = true);
    final receiptUuid = widget.receiptUuid ?? _uuid.v4();
    final now = DateTime.now().toIso8601String();
    try {
      final items = [
        for (final item in _items) item.toModel(receiptUuid, now),
      ];
      if (widget.isEditing) {
        await _repository.updateReceipt(
          uuid: receiptUuid,
          supplier: supplier,
          items: items,
        );
      } else {
        await _repository.saveNewReceipt(
          uuid: receiptUuid,
          supplier: supplier,
          products: _items.map((item) => item.product).toList(),
          items: items,
        );
      }
      if (mounted) Navigator.of(context).pop(true);
    } catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Не удалось сохранить: $error')),
        );
      }
    } finally {
      if (mounted) setState(() => _isSaving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final isEditing = widget.isEditing;
    final title = isEditing ? 'Редактирование накладной' : 'Новая накладная';

    if (_isLoading) {
      return Scaffold(
        appBar: AppBar(title: Text(title)),
        body: const LoadingView(),
      );
    }

    final loadError = _loadError;
    if (loadError != null) {
      return Scaffold(
        appBar: AppBar(title: Text(title)),
        body: ErrorView(
          message: loadError,
          onRetry: () => _loadExistingReceipt(widget.receiptUuid!),
        ),
      );
    }

    final total =
        _items.fold<double>(0, (sum, item) => sum + item.purchaseTotal);
    return Scaffold(
      appBar: AppBar(title: Text(title)),
      floatingActionButton: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.end,
        children: [
          FloatingActionButton.extended(
            heroTag: 'receipt-scan',
            tooltip: 'Добавить по штрихкоду',
            onPressed: _isSaving ? null : _scanProduct,
            icon: const Icon(Icons.barcode_reader),
            label: const Text('Сканер'),
          ),
          const SizedBox(height: 12),
          FloatingActionButton.extended(
            heroTag: 'receipt-add',
            onPressed: _isSaving ? null : _pickProduct,
            icon: const Icon(Icons.add),
            label: const Text('Из базы'),
          ),
        ],
      ),
      body: ListView(
        controller: _scrollController,
        padding: const EdgeInsets.fromLTRB(16, 16, 16, 160),
        children: [
          FutureBuilder<List<String>>(
            future: _suppliersFuture,
            builder: (context, snapshot) {
              final suppliers = snapshot.data ?? const <String>[];
              final supplier = _supplier;
              final options = supplier != null && !suppliers.contains(supplier)
                  ? [supplier, ...suppliers]
                  : suppliers;
              return Row(
                children: [
                  Expanded(
                    child: DropdownButtonFormField<String>(
                      key: ValueKey(_supplier),
                      initialValue: supplier,
                      isExpanded: true,
                      decoration: const InputDecoration(
                        labelText: 'Поставщик / контрагент',
                      ),
                      hint: const Text('Выберите контрагента'),
                      items: options
                          .map((supplier) => DropdownMenuItem(
                                value: supplier,
                                child: Text(supplier,
                                    overflow: TextOverflow.ellipsis),
                              ))
                          .toList(growable: false),
                      onChanged: _isSaving
                          ? null
                          : (supplier) => setState(() => _supplier = supplier),
                    ),
                  ),
                  const SizedBox(width: 8),
                  IconButton.filledTonal(
                    tooltip: 'Добавить контрагента',
                    onPressed: _isSaving ? null : () => _addSupplier(suppliers),
                    icon: const Icon(Icons.person_add_alt_1_outlined),
                  ),
                ],
              );
            },
          ),
          const SizedBox(height: 20),
          for (var index = 0; index < _items.length; index++)
            _DraftItemCard(
              item: _items[index],
              isLastItem: index == _items.length - 1,
              onChanged: () => setState(() {}),
              onSubmitted: (fieldIndex) => _focusNextField(index, fieldIndex),
              onDelete: () => setState(() {
                _items[index].dispose();
                _items.removeAt(index);
              }),
            ),
          const SizedBox(height: 20),
          Card(
            child: ListTile(
              title: const Text('Итого закупка'),
              trailing: Text(formatMoney(total),
                  style: const TextStyle(fontWeight: FontWeight.w700)),
            ),
          ),
          const SizedBox(height: 12),
          FilledButton.icon(
            onPressed: _isSaving ? null : _save,
            icon: const Icon(Icons.save_outlined),
            label: Text(
              _isSaving
                  ? 'Сохранение...'
                  : isEditing
                      ? 'Сохранить изменения'
                      : 'Сохранить накладную',
            ),
          ),
        ],
      ),
    );
  }

  void _focusNextField(int itemIndex, int fieldIndex) {
    if (fieldIndex + 1 < _DraftItem.fieldCount) {
      _focusField(itemIndex, fieldIndex + 1);
      return;
    }
    if (itemIndex + 1 >= _items.length) {
      FocusManager.instance.primaryFocus?.unfocus();
      return;
    }
    _focusField(itemIndex + 1, 0);
  }

  void _focusField(int itemIndex, int fieldIndex, {bool scrolled = false}) {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || itemIndex < 0 || itemIndex >= _items.length) return;
      final node = _items[itemIndex].focusNodes[fieldIndex];
      var nodeContext = node.context;
      if (nodeContext == null && !scrolled && _scrollController.hasClients) {
        // Строка ещё не собрана ListView: сначала прокручиваем к концу списка.
        _scrollController.jumpTo(_scrollController.position.maxScrollExtent);
        _focusField(itemIndex, fieldIndex, scrolled: true);
        return;
      }
      node.requestFocus();
      nodeContext = node.context;
      if (nodeContext != null) {
        Scrollable.ensureVisible(nodeContext,
            alignment: 0.1, duration: const Duration(milliseconds: 180));
      }
    });
  }

  /// Наводит фокус на «Количество» новой строки: ждём, пока закроются
  /// нижний лист выбора товара или экран сканера, иначе они вернут фокус себе.
  Future<void> _focusNewItem(int itemIndex) async {
    await Future<void>.delayed(const Duration(milliseconds: 250));
    if (!mounted) return;
    _focusField(itemIndex, 0);
  }
}

class _DraftItem {
  _DraftItem(this.product, {ReceiptItemModel? receiptItem})
      : uuid = receiptItem?.uuid ?? const Uuid().v4(),
        quantityController = TextEditingController(
            text: receiptItem == null
                ? '1'
                : _formatEditableNumber(receiptItem.quantity)),
        costController = TextEditingController(
            text: _formatEditableNumber(
                receiptItem?.costPrice ?? product.costPrice)),
        wholesaleController = TextEditingController(
            text: _formatEditableNumber(
                receiptItem?.wholesalePrice ?? product.wholesalePrice)),
        retailController = TextEditingController(
            text: _formatEditableNumber(
                receiptItem?.retailPrice ?? product.retailPrice)),
        focusNodes = List.generate(fieldCount, (_) => FocusNode());
  static const int fieldCount = 4;
  final String uuid;
  final ProductModel product;
  final TextEditingController quantityController;
  final TextEditingController costController;
  final TextEditingController wholesaleController;
  final TextEditingController retailController;
  final List<FocusNode> focusNodes;
  double get quantity =>
      double.tryParse(quantityController.text.replaceAll(',', '.')) ?? 0;
  double get cost =>
      double.tryParse(costController.text.replaceAll(',', '.')) ?? 0;
  double get wholesale =>
      double.tryParse(wholesaleController.text.replaceAll(',', '.')) ?? 0;
  double get retail =>
      double.tryParse(retailController.text.replaceAll(',', '.')) ?? 0;
  double get purchaseTotal => quantity * cost;
  double get wholesaleTotal => quantity * wholesale;
  double get retailTotal => quantity * retail;

  /// Наценка к закупке, как в десктопной накладной: `(цена - закупка) / закупка * 100`.
  double? markupFor(double price) =>
      cost <= 0 ? null : (price - cost) / cost * 100;
  ReceiptItemModel toModel(String receiptUuid, String now) => ReceiptItemModel(
        uuid: uuid,
        receiptUuid: receiptUuid,
        name: product.name,
        quantity: quantity,
        costPrice: cost,
        wholesalePrice: wholesale,
        retailPrice: retail,
        purchaseSum: purchaseTotal,
        retailTotalSum: quantity * retail,
        lastModified: now,
        syncStatus: 'pending',
        isDeleted: false,
      );
  void dispose() {
    quantityController.dispose();
    costController.dispose();
    wholesaleController.dispose();
    retailController.dispose();
    for (final focusNode in focusNodes) {
      focusNode.dispose();
    }
  }
}

String _formatEditableNumber(num value) =>
    value == value.truncateToDouble() ? value.toInt().toString() : '$value';

InlineSpan _sumSpan(String label, double value) => TextSpan(
      children: [
        TextSpan(text: '$label '),
        TextSpan(
          text: formatMoney(value),
          style: const TextStyle(
              color: Color(0xFF122019), fontWeight: FontWeight.w700),
        ),
      ],
    );

String _formatMarkup(double? percent) {
  if (percent == null) return '';
  final rounded = (percent * 10).roundToDouble() / 10;
  final digits = rounded == rounded.truncateToDouble() ? 0 : 1;
  final value = rounded.abs().toStringAsFixed(digits);
  return '${rounded >= 0 ? '+' : '-'}$value%';
}

String _normalizeName(String value) =>
    value.trim().toLowerCase().replaceAll(RegExp(r'\s+'), ' ');

class _DraftItemCard extends StatelessWidget {
  const _DraftItemCard(
      {required this.item,
      required this.isLastItem,
      required this.onChanged,
      required this.onSubmitted,
      required this.onDelete});
  final _DraftItem item;
  final bool isLastItem;
  final VoidCallback onChanged;
  final ValueChanged<int> onSubmitted;
  final VoidCallback onDelete;

  static const double _spacing = 6;
  static const double _minFieldWidth = 96;

  @override
  Widget build(BuildContext context) {
    final fields = <Widget>[
      _NumberField(
          label: 'Количество',
          controller: item.quantityController,
          focusNode: item.focusNodes[0],
          onSubmitted: () => onSubmitted(0),
          onChanged: onChanged),
      _NumberField(
          label: 'Закупка',
          controller: item.costController,
          focusNode: item.focusNodes[1],
          onSubmitted: () => onSubmitted(1),
          onChanged: onChanged),
      _NumberField(
          label: 'Опт',
          controller: item.wholesaleController,
          focusNode: item.focusNodes[2],
          suffixText: _formatMarkup(item.markupFor(item.wholesale)),
          onSubmitted: () => onSubmitted(2),
          onChanged: onChanged),
      _NumberField(
          label: 'Розница',
          controller: item.retailController,
          focusNode: item.focusNodes[3],
          suffixText: _formatMarkup(item.markupFor(item.retail)),
          textInputAction:
              isLastItem ? TextInputAction.done : TextInputAction.next,
          onSubmitted: () => onSubmitted(3),
          onChanged: onChanged),
    ];
    return Card(
      margin: const EdgeInsets.only(bottom: 10),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(12, 8, 8, 10),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Row(children: [
            Expanded(
                child: Text(item.product.name,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(fontWeight: FontWeight.w700))),
            IconButton(
                visualDensity: VisualDensity.compact,
                onPressed: onDelete,
                icon: const Icon(Icons.delete_outline))
          ]),
          LayoutBuilder(builder: (context, constraints) {
            final available = constraints.maxWidth;
            final columns = available >=
                    _DraftItem.fieldCount * _minFieldWidth +
                        _spacing * (_DraftItem.fieldCount - 1)
                ? _DraftItem.fieldCount
                : 2;
            final fieldWidth = (available - _spacing * (columns - 1)) / columns;
            return Wrap(spacing: _spacing, runSpacing: _spacing, children: [
              for (final field in fields)
                SizedBox(width: fieldWidth, child: field)
            ]);
          }),
          const SizedBox(height: 8),
          Text.rich(
            TextSpan(
                style: const TextStyle(fontSize: 12, color: Colors.black54),
                children: [
                  const TextSpan(text: 'Σ '),
                  _sumSpan('закупка', item.purchaseTotal),
                  const TextSpan(text: ' · '),
                  _sumSpan('опт', item.wholesaleTotal),
                  const TextSpan(text: ' · '),
                  _sumSpan('розн', item.retailTotal),
                ]),
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
          ),
        ]),
      ),
    );
  }
}

class _NumberField extends StatefulWidget {
  const _NumberField(
      {required this.label,
      required this.controller,
      required this.focusNode,
      required this.onChanged,
      required this.onSubmitted,
      this.textInputAction = TextInputAction.next,
      this.suffixText = ''});
  final String label;
  final TextEditingController controller;
  final FocusNode focusNode;
  final VoidCallback onChanged;
  final VoidCallback onSubmitted;
  final TextInputAction textInputAction;
  final String suffixText;

  @override
  State<_NumberField> createState() => _NumberFieldState();
}

class _NumberFieldState extends State<_NumberField> {
  @override
  void initState() {
    super.initState();
    widget.focusNode.addListener(_selectAllOnFocus);
  }

  @override
  void didUpdateWidget(covariant _NumberField oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.focusNode != widget.focusNode) {
      oldWidget.focusNode.removeListener(_selectAllOnFocus);
      widget.focusNode.addListener(_selectAllOnFocus);
    }
  }

  @override
  void dispose() {
    widget.focusNode.removeListener(_selectAllOnFocus);
    super.dispose();
  }

  /// При переходе по Enter значение сразу выделено: его можно заменить,
  /// не стирая старое.
  void _selectAll() {
    widget.controller.selection = TextSelection(
      baseOffset: 0,
      extentOffset: widget.controller.text.length,
    );
  }

  void _selectAllOnFocus() {
    if (widget.focusNode.hasFocus) _selectAll();
  }

  @override
  Widget build(BuildContext context) => TextField(
        controller: widget.controller,
        focusNode: widget.focusNode,
        onTap: _selectAll,
        keyboardType: const TextInputType.numberWithOptions(decimal: true),
        textInputAction: widget.textInputAction,
        // Обработчик сам переводит фокус, иначе IME снимает фокус и
        // закрывает клавиатуру.
        onEditingComplete: widget.onSubmitted,
        onChanged: (_) => widget.onChanged(),
        decoration: InputDecoration(
            labelText: widget.label,
            isDense: true,
            suffixText: widget.suffixText.isEmpty ? null : widget.suffixText,
            suffixStyle: TextStyle(
                fontSize: 11,
                fontWeight: FontWeight.w700,
                color: widget.suffixText.startsWith('-')
                    ? const Color(0xFFBE123C)
                    : const Color(0xFF15803D)),
            contentPadding: const EdgeInsets.fromLTRB(8, 15, 8, 8)),
      );
}

class _ProductNameDialog extends StatefulWidget {
  const _ProductNameDialog({required this.barcode});
  final String barcode;
  @override
  State<_ProductNameDialog> createState() => _ProductNameDialogState();
}

class _ProductNameDialogState extends State<_ProductNameDialog> {
  final _controller = TextEditingController();

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  void _submit() {
    final name = _controller.text.trim();
    if (name.isEmpty) return;
    Navigator.of(context).pop(name);
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
        title: const Text('Новый товар'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('Штрихкод ${widget.barcode} не найден.'),
            const SizedBox(height: 12),
            TextField(
              controller: _controller,
              autofocus: true,
              textCapitalization: TextCapitalization.sentences,
              decoration: const InputDecoration(labelText: 'Название товара'),
              onChanged: (_) => setState(() {}),
              onSubmitted: (_) => _submit(),
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(),
            child: const Text('Отмена'),
          ),
          FilledButton(
            onPressed: _controller.text.trim().isEmpty ? null : _submit,
            child: const Text('Создать'),
          ),
        ],
      );
}

class _SupplierNameDialog extends StatefulWidget {
  const _SupplierNameDialog();
  @override
  State<_SupplierNameDialog> createState() => _SupplierNameDialogState();
}

class _SupplierNameDialogState extends State<_SupplierNameDialog> {
  final _controller = TextEditingController();

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  void _submit() {
    final name = _controller.text.trim();
    if (name.isEmpty) return;
    Navigator.pop(context, name);
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
        title: const Text('Добавить контрагента'),
        content: TextField(
          controller: _controller,
          autofocus: true,
          textCapitalization: TextCapitalization.words,
          decoration: const InputDecoration(labelText: 'Название контрагента'),
          onChanged: (_) => setState(() {}),
          onSubmitted: (_) => _submit(),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('Отмена'),
          ),
          FilledButton(
            onPressed: _controller.text.trim().isEmpty ? null : _submit,
            child: const Text('Добавить'),
          ),
        ],
      );
}

class _ProductPicker extends StatefulWidget {
  const _ProductPicker({required this.products});
  final List<ProductModel> products;
  @override
  State<_ProductPicker> createState() => _ProductPickerState();
}

class _ProductPickerState extends State<_ProductPicker> {
  String _query = '';

  Future<void> _addNewProduct() async {
    final product = await Navigator.of(context).push<ProductModel>(
      MaterialPageRoute(builder: (_) => const NewProductScreen()),
    );
    if (!mounted || product == null) return;
    Navigator.of(context).pop(product);
  }

  @override
  Widget build(BuildContext context) {
    final result = widget.products
        .where((product) =>
            product.name.toLowerCase().contains(_query.toLowerCase()))
        .toList();
    return SafeArea(
        child: Padding(
            padding: EdgeInsets.only(
                bottom: MediaQuery.viewInsetsOf(context).bottom),
            child: SizedBox(
                height: 560,
                child: Column(children: [
                  Padding(
                      padding: const EdgeInsets.all(16),
                      child: TextField(
                          autofocus: true,
                          onChanged: (value) => setState(() => _query = value),
                          decoration: const InputDecoration(
                              prefixIcon: Icon(Icons.search),
                              hintText: 'Поиск товара'))),
                  Expanded(
                      child: ListView.builder(
                          itemCount: result.length,
                          itemBuilder: (_, index) {
                            final product = result[index];
                            return ListTile(
                                title: Text(product.name),
                                subtitle: Text(
                                    'Остаток: ${_formatEditableNumber(product.stock)}'),
                                trailing: Text(formatMoney(product.costPrice)),
                                onTap: () => Navigator.pop(context, product));
                          })),
                  Padding(
                    padding: const EdgeInsets.fromLTRB(16, 8, 16, 16),
                    child: FilledButton.icon(
                      onPressed: _addNewProduct,
                      icon: const Icon(Icons.add_box_outlined),
                      label: const Text('Добавить новый товар'),
                    ),
                  ),
                ]))));
  }
}
