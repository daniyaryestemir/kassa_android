import 'package:flutter/material.dart';

import '../../../core/utils/formatters.dart';
import '../../../widgets/error_view.dart';
import '../../../widgets/loading_view.dart';
import '../../nomenklatura/data/product_model.dart';
import '../data/quick_product_slot.dart';
import '../data/quick_products_repository.dart';

class QuickProductsEditorScreen extends StatefulWidget {
  const QuickProductsEditorScreen({super.key});

  @override
  State<QuickProductsEditorScreen> createState() =>
      _QuickProductsEditorScreenState();
}

class _QuickProductsEditorScreenState extends State<QuickProductsEditorScreen> {
  final _repository = QuickProductsRepository();

  QuickProductsData? _data;
  bool _isLoading = true;
  String? _errorMessage;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load({bool showLoading = true}) async {
    if (showLoading) {
      setState(() {
        _isLoading = true;
        _errorMessage = null;
      });
    }
    try {
      final data = await _repository.load();
      if (!mounted) return;
      setState(() {
        _data = data;
        _isLoading = false;
        _errorMessage = null;
      });
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _isLoading = false;
        _errorMessage = error.toString();
      });
    }
  }

  Future<void> _editSlot(int position) async {
    final data = _data;
    if (data == null) return;

    final result = await showModalBottomSheet<_SlotEditorResult>(
      context: context,
      isScrollControlled: true,
      builder: (context) => _SlotEditorSheet(
        position: position,
        slot: data.slots[position],
        products: data.products,
      ),
    );
    if (result == null || !mounted) return;

    String message;
    try {
      final swapWith = result.swapWith;
      if (swapWith != null) {
        await _repository.swapSlots(position, swapWith);
        message = 'Слоты ${quickProductsSlotLabel(position)} и '
            '${quickProductsSlotLabel(swapWith)} поменялись местами.';
      } else if (result.clear) {
        await _repository.clearSlot(position);
        message = 'Слот ${quickProductsSlotLabel(position)} очищен.';
      } else {
        final product = result.product;
        if (product == null) return;
        await _repository.saveSlot(
          position: position,
          product: product,
          buttonName: result.buttonName,
        );
        message = 'Слот ${quickProductsSlotLabel(position)} сохранён.';
      }
    } catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Не удалось сохранить: $error')),
        );
      }
      return;
    }

    await _load(showLoading: false);
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text(message)),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('Быстрые товары'),
        actions: [
          IconButton(
            onPressed: _isLoading ? null : () => _load(),
            tooltip: 'Обновить',
            icon: const Icon(Icons.refresh),
          ),
        ],
      ),
      body: SafeArea(
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 1100),
            child: _buildBody(context),
          ),
        ),
      ),
    );
  }

  Widget _buildBody(BuildContext context) {
    if (_isLoading) {
      return const LoadingView();
    }
    final data = _data;
    if (data == null) {
      return ErrorView(
        message: _errorMessage ?? 'Не удалось загрузить быстрые товары.',
        onRetry: () => _load(),
      );
    }

    final theme = Theme.of(context);
    return LayoutBuilder(
      builder: (context, constraints) {
        final columns = constraints.maxWidth >= 1000
            ? 10
            : constraints.maxWidth >= 760
                ? 8
                : constraints.maxWidth >= 520
                    ? 5
                    : 4;
        return CustomScrollView(
          slivers: [
            SliverToBoxAdapter(child: _buildIntro(theme, data)),
            SliverPadding(
              padding: const EdgeInsets.fromLTRB(16, 0, 16, 24),
              sliver: SliverGrid(
                gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
                  crossAxisCount: columns,
                  childAspectRatio: columns >= 8 ? 1.15 : 1.0,
                  crossAxisSpacing: 8,
                  mainAxisSpacing: 8,
                ),
                delegate: SliverChildBuilderDelegate(
                  (context, index) => _EditorSlotTile(
                    position: index,
                    slot: data.slots[index],
                    onTap: () => _editSlot(index),
                  ),
                  childCount: quickProductsSlotCount,
                ),
              ),
            ),
          ],
        );
      },
    );
  }

  Widget _buildIntro(ThemeData theme, QuickProductsData data) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 16, 16, 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Container(
            padding: const EdgeInsets.all(14),
            decoration: BoxDecoration(
              color: theme.colorScheme.primaryContainer.withValues(alpha: 0.5),
              borderRadius: BorderRadius.circular(14),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    const Icon(Icons.bolt_outlined, size: 20),
                    const SizedBox(width: 8),
                    Text(
                      'Настроено ${data.slots.length} из $quickProductsSlotCount',
                      style: const TextStyle(fontWeight: FontWeight.w700),
                    ),
                  ],
                ),
                const SizedBox(height: 8),
                const Text(
                  'Нажмите на слот, чтобы выбрать товар и подпись. '
                  'Порядок меняется стрелками в карточке слота.',
                ),
                const SizedBox(height: 4),
                Text(
                  'Кнопки синхронизируются с Windows-кассой через MySQL.',
                  style: TextStyle(
                    color: theme.colorScheme.onSurfaceVariant,
                    fontSize: 12,
                  ),
                ),
              ],
            ),
          ),
          if (data.products.isEmpty) ...[
            const SizedBox(height: 10),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
              decoration: BoxDecoration(
                color: const Color(0xFFFFF7ED),
                borderRadius: BorderRadius.circular(10),
                border: Border.all(color: const Color(0xFFFED7AA)),
              ),
              child: const Row(
                children: [
                  Icon(
                    Icons.info_outline,
                    size: 18,
                    color: Color(0xFFC2410C),
                  ),
                  SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      'В локальной базе нет товаров. Выполните синхронизацию.',
                      style: TextStyle(
                        color: Color(0xFF9A3412),
                        fontSize: 13,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ],
        ],
      ),
    );
  }
}

class _EditorSlotTile extends StatelessWidget {
  const _EditorSlotTile({
    required this.position,
    required this.slot,
    required this.onTap,
  });

  final int position;
  final QuickProductSlot? slot;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final slot = this.slot;
    final product = slot?.product;
    final isMissingProduct = slot != null && product == null;
    final background = slot == null
        ? theme.colorScheme.surfaceContainerHighest.withValues(alpha: 0.4)
        : isMissingProduct
            ? theme.colorScheme.errorContainer.withValues(alpha: 0.65)
            : theme.colorScheme.primaryContainer;
    final foreground = slot == null
        ? theme.colorScheme.onSurfaceVariant
        : isMissingProduct
            ? theme.colorScheme.onErrorContainer
            : theme.colorScheme.onPrimaryContainer;

    return Material(
      color: background,
      borderRadius: BorderRadius.circular(12),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(12),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(8, 6, 8, 8),
          child: Stack(
            children: [
              Positioned(
                top: 0,
                left: 0,
                child: Text(
                  quickProductsSlotLabel(position),
                  style: TextStyle(
                    fontSize: 10,
                    fontWeight: FontWeight.w600,
                    color: foreground.withValues(alpha: 0.65),
                  ),
                ),
              ),
              Positioned(
                top: 0,
                right: 0,
                child: Icon(
                  Icons.edit_outlined,
                  size: 13,
                  color: foreground.withValues(alpha: 0.6),
                ),
              ),
              Center(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      slot == null ? 'Пусто' : slot.displayName,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      textAlign: TextAlign.center,
                      style: TextStyle(
                        fontSize: 12,
                        fontWeight: slot == null
                            ? FontWeight.w500
                            : FontWeight.w700,
                        color: slot == null
                            ? foreground.withValues(alpha: 0.55)
                            : foreground,
                      ),
                    ),
                    if (isMissingProduct) ...[
                      const SizedBox(height: 2),
                      Text(
                        'Нет товара',
                        style: TextStyle(
                          fontSize: 9,
                          color: foreground.withValues(alpha: 0.85),
                        ),
                      ),
                    ] else if (product != null) ...[
                      const SizedBox(height: 2),
                      Text(
                        formatMoney(product.retailPrice),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 10,
                          color: foreground.withValues(alpha: 0.8),
                        ),
                      ),
                    ],
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _SlotEditorSheet extends StatefulWidget {
  const _SlotEditorSheet({
    required this.position,
    required this.slot,
    required this.products,
  });

  final int position;
  final QuickProductSlot? slot;
  final List<ProductModel> products;

  @override
  State<_SlotEditorSheet> createState() => _SlotEditorSheetState();
}

class _SlotEditorSheetState extends State<_SlotEditorSheet> {
  late final TextEditingController _labelController;
  late final TextEditingController _searchController;

  ProductModel? _selectedProduct;
  String _query = '';
  bool _showPicker = false;

  @override
  void initState() {
    super.initState();
    _selectedProduct = widget.slot?.product;
    _labelController = TextEditingController(
      text: widget.slot?.buttonName ?? '',
    );
    _searchController = TextEditingController();
    _showPicker = _selectedProduct == null;
  }

  @override
  void dispose() {
    _labelController.dispose();
    _searchController.dispose();
    super.dispose();
  }

  List<ProductModel> get _filteredProducts {
    final query = _query.trim().toLowerCase();
    if (query.isEmpty) return widget.products;
    return widget.products.where((product) {
      if (product.name.toLowerCase().contains(query)) return true;
      if (product.primaryBarcode.toLowerCase().contains(query)) return true;
      return product.barcodes.any(
        (barcode) => barcode.toLowerCase().contains(query),
      );
    }).toList(growable: false);
  }

  void _selectProduct(ProductModel product) {
    setState(() {
      _selectedProduct = product;
      _labelController.text = product.name;
      _showPicker = false;
      _query = '';
      _searchController.clear();
    });
  }

  void _save() {
    final product = _selectedProduct;
    if (product == null) return;
    final label = _labelController.text.trim();
    Navigator.of(context).pop(
      _SlotEditorResult.save(
        product: product,
        buttonName: label.isEmpty ? product.name : label,
      ),
    );
  }

  Future<void> _confirmClear() async {
    final shouldClear = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Очистить слот?'),
        content: Text(
          'Слот ${quickProductsSlotLabel(widget.position)} станет пустой.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(false),
            child: const Text('Отмена'),
          ),
          FilledButton(
            style: FilledButton.styleFrom(
              backgroundColor: Theme.of(context).colorScheme.error,
            ),
            onPressed: () => Navigator.of(context).pop(true),
            child: const Text('Очистить'),
          ),
        ],
      ),
    );
    if (shouldClear != true || !mounted) return;
    Navigator.of(context).pop(const _SlotEditorResult.clear());
  }

  void _swap(int target) {
    Navigator.of(context).pop(_SlotEditorResult.swap(target));
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;
    final product = _selectedProduct;

    return Padding(
      padding: EdgeInsets.only(
        bottom: MediaQuery.viewInsetsOf(context).bottom,
      ),
      child: SafeArea(
        top: false,
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(20, 12, 20, 20),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Center(
                child: Container(
                  width: 36,
                  height: 4,
                  decoration: BoxDecoration(
                    color: theme.dividerColor,
                    borderRadius: BorderRadius.circular(2),
                  ),
                ),
              ),
              const SizedBox(height: 16),
              Row(
                children: [
                  Expanded(
                    child: Text(
                      'Слот ${quickProductsSlotLabel(widget.position)}',
                      style: const TextStyle(
                        fontSize: 18,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 14),
              if (product == null)
                OutlinedButton.icon(
                  onPressed: () => setState(() => _showPicker = !_showPicker),
                  icon: const Icon(Icons.search),
                  label: const Text('Выбрать товар'),
                )
              else
                Card(
                  margin: EdgeInsets.zero,
                  child: ListTile(
                    contentPadding: const EdgeInsets.symmetric(horizontal: 12),
                    leading: const Icon(Icons.inventory_2_outlined),
                    title: Text(
                      product.name,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                    subtitle: Text(
                      'Остаток: ${_formatQuantity(product.stock)} · '
                      '${formatMoney(product.retailPrice)}',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                    trailing: TextButton(
                      onPressed: () =>
                          setState(() => _showPicker = !_showPicker),
                      child: Text(_showPicker ? 'Скрыть' : 'Заменить'),
                    ),
                  ),
                ),
              if (_showPicker) ...[
                const SizedBox(height: 12),
                TextField(
                  controller: _searchController,
                  onChanged: (value) => setState(() => _query = value),
                  decoration: const InputDecoration(
                    hintText: 'Поиск по названию или штрихкоду',
                    prefixIcon: Icon(Icons.search),
                    isDense: true,
                  ),
                ),
                const SizedBox(height: 8),
                SizedBox(height: 220, child: _buildProductList()),
              ],
              const SizedBox(height: 14),
              TextField(
                controller: _labelController,
                textCapitalization: TextCapitalization.sentences,
                decoration: const InputDecoration(
                  labelText: 'Название кнопки',
                  helperText: 'Пустое поле — будет название товара',
                ),
              ),
              const SizedBox(height: 18),
              Row(
                children: [
                  Expanded(
                    child: OutlinedButton.icon(
                      onPressed: widget.position > 0
                          ? () => _swap(widget.position - 1)
                          : null,
                      icon: const Icon(Icons.arrow_back, size: 18),
                      label: const Text('Пред. слот'),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: OutlinedButton.icon(
                      onPressed: widget.position < quickProductsSlotCount - 1
                          ? () => _swap(widget.position + 1)
                          : null,
                      icon: const Icon(Icons.arrow_forward, size: 18),
                      label: const Text('След. слот'),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 14),
              Row(
                children: [
                  if (widget.slot != null) ...[
                    OutlinedButton(
                      style: OutlinedButton.styleFrom(
                        foregroundColor: colorScheme.error,
                        side: BorderSide(color: colorScheme.error),
                      ),
                      onPressed: _confirmClear,
                      child: const Text('Очистить'),
                    ),
                    const SizedBox(width: 8),
                  ],
                  Expanded(
                    child: FilledButton.icon(
                      onPressed: product == null ? null : _save,
                      icon: const Icon(Icons.check),
                      label: const Text('Сохранить'),
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildProductList() {
    if (widget.products.isEmpty) {
      return const Center(
        child: Text(
          'Нет товаров. Синхронизируйте номенклатуру.',
          textAlign: TextAlign.center,
        ),
      );
    }
    final products = _filteredProducts;
    if (products.isEmpty) {
      return const Center(child: Text('Ничего не найдено'));
    }
    return ListView.separated(
      itemCount: products.length,
      separatorBuilder: (_, __) => const Divider(height: 1),
      itemBuilder: (context, index) {
        final product = products[index];
        return ListTile(
          dense: true,
          title: Text(
            product.name,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
          ),
          subtitle: Text(
            'Остаток: ${_formatQuantity(product.stock)} · '
            '${formatMoney(product.retailPrice)}',
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
          ),
          onTap: () => _selectProduct(product),
        );
      },
    );
  }
}

class _SlotEditorResult {
  const _SlotEditorResult.save({
    required this.product,
    required this.buttonName,
  })  : clear = false,
        swapWith = null;

  const _SlotEditorResult.clear()
      : product = null,
        buttonName = '',
        clear = true,
        swapWith = null;

  const _SlotEditorResult.swap(this.swapWith)
      : product = null,
        buttonName = '',
        clear = false;

  final ProductModel? product;
  final String buttonName;
  final bool clear;
  final int? swapWith;
}

String _formatQuantity(double value) =>
    value == value.truncateToDouble() ? value.toInt().toString() : '$value';
