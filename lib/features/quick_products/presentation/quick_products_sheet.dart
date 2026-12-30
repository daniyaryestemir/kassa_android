import 'package:flutter/material.dart';

import '../../../widgets/error_view.dart';
import '../../../widgets/loading_view.dart';
import '../../nomenklatura/data/product_model.dart';
import '../data/quick_product_slot.dart';
import '../data/quick_products_repository.dart';
import 'quick_products_editor_screen.dart';

class QuickProductsSheet extends StatefulWidget {
  const QuickProductsSheet({
    super.key,
    required this.onProductSelected,
    required this.cartListenable,
    required this.cartSummaryBuilder,
  });

  final ValueChanged<ProductModel> onProductSelected;
  final Listenable cartListenable;
  final String Function() cartSummaryBuilder;

  @override
  State<QuickProductsSheet> createState() => _QuickProductsSheetState();
}

class _QuickProductsSheetState extends State<QuickProductsSheet> {
  final _repository = QuickProductsRepository();

  QuickProductsData? _data;
  bool _isLoading = true;
  String? _errorMessage;
  String? _notice;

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

  Future<void> _openEditor() async {
    await Navigator.of(context).push(
      MaterialPageRoute(builder: (_) => const QuickProductsEditorScreen()),
    );
    if (!mounted) return;
    setState(() => _notice = null);
    await _load(showLoading: false);
  }

  void _addFromSlot(QuickProductSlot slot, {bool closeSheet = true}) {
    final product = slot.product;
    if (product == null) {
      setState(() {
        _notice = 'Товар для кнопки «${slot.displayName}» не найден. '
            'Настройте кнопку заново.';
      });
      return;
    }
    widget.onProductSelected(product);
    if (closeSheet) {
      Navigator.of(context).pop();
    }
  }

  @override
  Widget build(BuildContext context) {
    final data = _data;
    return SafeArea(
      child: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 1100),
          child: SizedBox(
            height: MediaQuery.sizeOf(context).height * 0.82,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                _buildHeader(context),
                if (_notice != null) _buildNotice(_notice!),
                Expanded(child: _buildBody(context, data)),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildHeader(BuildContext context) {
    final theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.fromLTRB(10, 6, 4, 4),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(Icons.bolt_outlined, color: theme.colorScheme.primary),
              const SizedBox(width: 8),
              const Expanded(
                child: Text(
                  'Быстрые товары',
                  style: TextStyle(fontSize: 18, fontWeight: FontWeight.w700),
                ),
              ),
              IconButton(
                onPressed: _openEditor,
                tooltip: 'Настроить кнопки',
                icon: const Icon(Icons.tune),
              ),
              IconButton(
                onPressed: () => Navigator.of(context).pop(),
                tooltip: 'Закрыть',
                icon: const Icon(Icons.close),
              ),
            ],
          ),
          Padding(
            padding: const EdgeInsets.only(right: 12),
            child: AnimatedBuilder(
              animation: widget.cartListenable,
              builder: (context, _) => Text(
                widget.cartSummaryBuilder(),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: theme.textTheme.bodyMedium?.copyWith(
                  color: theme.colorScheme.onSurfaceVariant,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildNotice(String text) {
    return Container(
      margin: const EdgeInsets.fromLTRB(8, 0, 8, 6),
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 8),
      decoration: BoxDecoration(
        color: const Color(0xFFFFF7ED),
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: const Color(0xFFFED7AA)),
      ),
      child: Row(
        children: [
          const Icon(Icons.info_outline, size: 18, color: Color(0xFFC2410C)),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              text,
              style: const TextStyle(color: Color(0xFF9A3412), fontSize: 13),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildBody(BuildContext context, QuickProductsData? data) {
    if (_isLoading) {
      return const LoadingView();
    }
    if (data == null) {
      return ErrorView(
        message: _errorMessage ?? 'Не удалось загрузить быстрые товары.',
        onRetry: () => _load(),
      );
    }
    if (data.slots.isEmpty) {
      return _buildEmptyState(context);
    }

    return LayoutBuilder(
      builder: (context, constraints) {
        const columns = 10;
        return GridView.builder(
          padding: const EdgeInsets.fromLTRB(6, 2, 6, 6),
          gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
            crossAxisCount: columns,
            childAspectRatio: 0.82,
            crossAxisSpacing: 4,
            mainAxisSpacing: 4,
          ),
          itemCount: quickProductsSlotCount,
          itemBuilder: (context, index) {
            final slot = data.slots[index];
            if (slot == null) {
              return _QuickProductTile(
                position: index,
                slot: null,
                onTap: null,
                onAddTap: null,
              );
            }
            final configuredSlot = slot;
            final canAdd = configuredSlot.product != null;
            return _QuickProductTile(
              position: index,
              slot: configuredSlot,
              onTap: () => _addFromSlot(configuredSlot),
              onAddTap: canAdd
                  ? () => _addFromSlot(configuredSlot, closeSheet: false)
                  : null,
            );
          },
        );
      },
    );
  }

  Widget _buildEmptyState(BuildContext context) {
    final theme = Theme.of(context);
    return Center(
      child: SingleChildScrollView(
        padding: const EdgeInsets.all(24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(
              Icons.bolt_outlined,
              size: 56,
              color: theme.colorScheme.primary.withValues(alpha: 0.6),
            ),
            const SizedBox(height: 14),
            const Text(
              'Кнопки ещё не настроены',
              textAlign: TextAlign.center,
              style: TextStyle(fontSize: 18, fontWeight: FontWeight.w700),
            ),
            const SizedBox(height: 8),
            Text(
              'Настройте до 40 кнопок и выберите для них товары. '
              'Если кнопки уже настроены в Windows, выполните синхронизацию.',
              textAlign: TextAlign.center,
              style: TextStyle(color: theme.colorScheme.onSurfaceVariant),
            ),
            const SizedBox(height: 20),
            FilledButton.icon(
              onPressed: _openEditor,
              icon: const Icon(Icons.tune),
              label: const Text('Настроить кнопки'),
            ),
          ],
        ),
      ),
    );
  }
}

class _QuickProductTile extends StatelessWidget {
  const _QuickProductTile({
    required this.position,
    required this.slot,
    required this.onTap,
    required this.onAddTap,
  });

  final int position;
  final QuickProductSlot? slot;
  final VoidCallback? onTap;
  final VoidCallback? onAddTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final slot = this.slot;
    final isMissingProduct = slot != null && slot.product == null;
    final background = slot == null
        ? theme.colorScheme.surfaceContainerHighest.withValues(alpha: 0.45)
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
        child: Stack(
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(4, 2, 20, 2),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Text(
                    quickProductsSlotLabel(position),
                    maxLines: 1,
                    overflow: TextOverflow.clip,
                    style: TextStyle(
                      fontSize: 9,
                      fontWeight: FontWeight.w600,
                      color: foreground.withValues(alpha: 0.65),
                    ),
                  ),
                  Expanded(
                    child: Center(
                      child: Text(
                        slot == null ? 'Пусто' : slot.displayName,
                        maxLines: 3,
                        overflow: TextOverflow.ellipsis,
                        textAlign: TextAlign.center,
                        style: TextStyle(
                          fontSize: 10,
                          height: 1.15,
                          fontWeight:
                              slot == null ? FontWeight.w500 : FontWeight.w700,
                          color: slot == null
                              ? foreground.withValues(alpha: 0.5)
                              : foreground,
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ),
            Positioned(
              top: 0,
              right: 0,
              child: _buildCornerAction(
                foreground: foreground,
                isEmpty: slot == null,
                isMissingProduct: isMissingProduct,
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildCornerAction({
    required Color foreground,
    required bool isEmpty,
    required bool isMissingProduct,
  }) {
    if (isEmpty) {
      return Padding(
        padding: const EdgeInsets.all(3),
        child: Icon(
          Icons.add,
          size: 14,
          color: foreground.withValues(alpha: 0.3),
        ),
      );
    }

    if (isMissingProduct) {
      return Padding(
        padding: const EdgeInsets.all(3),
        child: Icon(
          Icons.error_outline,
          size: 15,
          color: foreground.withValues(alpha: 0.75),
        ),
      );
    }

    return Tooltip(
      message: 'Добавить, не закрывая',
      child: Material(
        color: Colors.transparent,
        child: InkWell(
          onTap: onAddTap,
          borderRadius: BorderRadius.circular(8),
          child: Padding(
            padding: const EdgeInsets.all(3),
            child: Icon(
              Icons.add_circle,
              size: 18,
              color: foreground.withValues(alpha: 0.9),
            ),
          ),
        ),
      ),
    );
  }
}
