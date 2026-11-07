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

  void _addFromSlot(QuickProductSlot slot) {
    final product = slot.product;
    if (product == null) {
      setState(() {
        _notice = 'Товар для кнопки «${slot.displayName}» не найден. '
            'Настройте кнопку заново.';
      });
      return;
    }
    widget.onProductSelected(product);
    Navigator.of(context).pop();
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
      padding: const EdgeInsets.fromLTRB(20, 10, 8, 8),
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
      margin: const EdgeInsets.fromLTRB(16, 0, 16, 10),
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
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
        final columns = constraints.maxWidth >= 1000
            ? 10
            : constraints.maxWidth >= 700
                ? 6
                : 4;
        return GridView.builder(
          padding: const EdgeInsets.fromLTRB(16, 4, 16, 16),
          gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
            crossAxisCount: columns,
            childAspectRatio: columns >= 6 ? 1.15 : 1.05,
            crossAxisSpacing: 8,
            mainAxisSpacing: 8,
          ),
          itemCount: quickProductsSlotCount,
          itemBuilder: (context, index) {
            final slot = data.slots[index];
            if (slot == null) {
              return _QuickProductTile(
                position: index,
                slot: null,
                onTap: null,
              );
            }
            final configuredSlot = slot;
            return _QuickProductTile(
              position: index,
              slot: configuredSlot,
              onTap: () => _addFromSlot(configuredSlot),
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
  });

  final int position;
  final QuickProductSlot? slot;
  final VoidCallback? onTap;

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
        child: Padding(
          padding: const EdgeInsets.fromLTRB(8, 6, 8, 6),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  Expanded(
                    child: Text(
                      quickProductsSlotLabel(position),
                      maxLines: 1,
                      overflow: TextOverflow.clip,
                      style: TextStyle(
                        fontSize: 10,
                        fontWeight: FontWeight.w600,
                        color: foreground.withValues(alpha: 0.65),
                      ),
                    ),
                  ),
                  Icon(
                    slot == null
                        ? Icons.add
                        : isMissingProduct
                            ? Icons.error_outline
                            : Icons.add_circle_outline,
                    size: 14,
                    color:
                        foreground.withValues(alpha: slot == null ? 0.3 : 0.7),
                  ),
                ],
              ),
              Expanded(
                child: Center(
                  child: Text(
                    slot == null ? 'Пусто' : slot.displayName,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    textAlign: TextAlign.center,
                    style: TextStyle(
                      fontSize: 12,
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
      ),
    );
  }
}
