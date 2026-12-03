import 'dart:async';

import 'package:flutter/material.dart';

import '../../../core/utils/formatters.dart';
import '../data/product_model.dart';
import '../data/products_repository.dart';

class ProductLinksDialog extends StatefulWidget {
  const ProductLinksDialog({
    super.key,
    required this.productUuid,
    required this.productName,
    required this.repository,
  });

  final String productUuid;
  final String productName;
  final ProductsRepository repository;

  @override
  State<ProductLinksDialog> createState() => _ProductLinksDialogState();
}

class _ProductLinksDialogState extends State<ProductLinksDialog> {
  final _searchController = TextEditingController();
  Timer? _searchDebounce;

  List<ProductModel> _products = const [];
  Set<String> _selected = {};
  bool _isLoading = true;
  bool _isSaving = false;
  String _query = '';
  String? _loadError;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _searchDebounce?.cancel();
    _searchController.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    try {
      final products = await widget.repository.getLocalProducts();
      final links = await widget.repository.getProductLinks();
      if (!mounted) return;
      final available = products
          .where((product) => product.uuid != widget.productUuid)
          .toList(growable: false);
      final uuids = {for (final product in available) product.uuid};
      final linked = (links[widget.productUuid] ?? const [])
          .map((link) => link.linkedUuid)
          .where(uuids.contains)
          .toSet();
      setState(() {
        _products = available;
        _selected = linked;
        _isLoading = false;
      });
    } catch (error) {
      if (mounted) {
        setState(() {
          _isLoading = false;
          _loadError = error.toString();
        });
      }
    }
  }

  void _onSearchChanged(String value) {
    _searchDebounce?.cancel();
    _searchDebounce = Timer(const Duration(milliseconds: 150), () {
      if (mounted) setState(() => _query = value.trim().toLowerCase());
    });
  }

  List<ProductModel> get _visibleProducts {
    if (_query.isEmpty) return _products;
    return _products
        .where((product) =>
            product.name.toLowerCase().contains(_query) ||
            product.primaryBarcode.toLowerCase().contains(_query) ||
            product.barcodes
                .any((barcode) => barcode.toLowerCase().contains(_query)))
        .toList(growable: false);
  }

  String get _summary {
    final names = _selected
        .map((uuid) {
          for (final product in _products) {
            if (product.uuid == uuid) return product.name;
          }
          return '';
        })
        .where((name) => name.isNotEmpty)
        .toList(growable: false);
    if (names.isEmpty) return 'Привязано: пока ничего';
    return 'Привязано: ${names.join(', ')}';
  }

  Future<void> _save() async {
    if (_isSaving) return;
    setState(() => _isSaving = true);
    try {
      await widget.repository.saveProductLinks(widget.productUuid, _selected);
      if (mounted) Navigator.of(context).pop();
    } catch (error) {
      if (mounted) {
        setState(() => _isSaving = false);
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Не удалось сохранить связи: $error')),
        );
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final visible = _visibleProducts;
    final listHeight = (MediaQuery.sizeOf(context).height * 0.38)
        .clamp(160.0, 320.0)
        .toDouble();
    return AlertDialog(
      title: const Text('Привязка товара'),
      content: SizedBox(
        width: double.maxFinite,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              widget.productName,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(fontSize: 13, color: Colors.black54),
            ),
            const SizedBox(height: 8),
            TextField(
              controller: _searchController,
              onChanged: _onSearchChanged,
              decoration: const InputDecoration(
                hintText: 'Поиск товара',
                prefixIcon: Icon(Icons.search),
                isDense: true,
              ),
            ),
            const SizedBox(height: 8),
            Text(
              _summary,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                fontSize: 12,
                fontWeight: FontWeight.w600,
                color: _selected.isEmpty
                    ? const Color(0xFF6B7280)
                    : const Color(0xFF15803D),
              ),
            ),
            const SizedBox(height: 8),
            SizedBox(
              height: listHeight,
              child: _isLoading
                  ? const Center(child: CircularProgressIndicator())
                  : _loadError != null
                      ? Center(child: Text(_loadError!))
                      : visible.isEmpty
                          ? const Center(child: Text('Товары не найдены'))
                          : ListView.builder(
                              itemCount: visible.length,
                              itemBuilder: (context, index) {
                                final product = visible[index];
                                return CheckboxListTile(
                                  dense: true,
                                  controlAffinity:
                                      ListTileControlAffinity.leading,
                                  contentPadding: EdgeInsets.zero,
                                  value: _selected.contains(product.uuid),
                                  title: Text(
                                    product.name,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                  ),
                                  subtitle: Text(
                                    formatTenge(product.retailPrice),
                                    style: const TextStyle(fontSize: 12),
                                  ),
                                  onChanged: _isSaving
                                      ? null
                                      : (value) => setState(() {
                                            if (value == true) {
                                              _selected.add(product.uuid);
                                            } else {
                                              _selected.remove(product.uuid);
                                            }
                                          }),
                                );
                              },
                            ),
            ),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: _isSaving ? null : () => Navigator.of(context).pop(),
          child: const Text('Отмена'),
        ),
        FilledButton(
          onPressed: _isLoading || _isSaving ? null : _save,
          child: Text(_isSaving ? 'Сохранение...' : 'Сохранить связи'),
        ),
      ],
    );
  }
}
