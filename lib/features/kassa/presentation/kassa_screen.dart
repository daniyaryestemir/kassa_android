import 'package:flutter/material.dart';
import 'package:permission_handler/permission_handler.dart';

import '../../../core/config/app_display_settings.dart';
import '../../../core/sync/sync_controller.dart';
import '../../../core/utils/formatters.dart';
import '../../../widgets/empty_view.dart';
import '../../../widgets/error_view.dart';
import '../../../widgets/loading_view.dart';
import '../../checks/presentation/checks_screen.dart';
import '../../sync/presentation/sync_screen.dart';
import '../../nomenklatura/data/product_link.dart';
import '../../nomenklatura/data/product_model.dart';
import '../../nomenklatura/presentation/barcode_scanner_screen.dart';
import '../../quick_products/presentation/quick_products_sheet.dart';
import '../data/kassa_repository.dart';
import '../../../core/telegram/telegram_notifier.dart';
import '../data/payment_models.dart';
import 'cart_controller.dart';
import 'payment_screen.dart';

class KassaScreen extends StatefulWidget {
  const KassaScreen({super.key});

  @override
  State<KassaScreen> createState() => _KassaScreenState();
}

class _KassaScreenState extends State<KassaScreen> {
  final _repository = KassaRepository();
  final _searchController = TextEditingController();
  final _searchFocusNode = FocusNode();
  final _cart = CartController();
  final _cartScrollController = ScrollController();

  List<ProductModel> _products = const [];
  Map<String, List<ProductLink>> _productLinks = const {};
  String _saleMode = 'retail';
  bool _isLoading = true;
  bool _isRefreshing = false;
  bool _isSubmitting = false;
  int _searchSession = 0;
  String? _lastScannedUuid;
  DateTime? _lastScannedAt;
  String? _errorMessage;

  @override
  void initState() {
    super.initState();
    _loadData();
  }

  @override
  void dispose() {
    _searchController.dispose();
    _searchFocusNode.dispose();
    _cartScrollController.dispose();
    _cart.dispose();
    super.dispose();
  }

  Future<void> _loadData({bool showLoading = true}) async {
    setState(() {
      if (showLoading) _isLoading = true;
      _isRefreshing = !showLoading;
      _errorMessage = null;
    });
    try {
      final result = await _repository.load();
      final links = await _repository.getProductLinks();
      if (!mounted) return;
      setState(() {
        _products = result.products;
        _productLinks = links;
      });
    } catch (error) {
      if (mounted) {
        setState(() => _errorMessage = error.toString());
      }
    } finally {
      if (mounted) {
        setState(() {
          _isLoading = false;
          _isRefreshing = false;
        });
      }
    }
  }

  Future<void> _reload() => _loadData(showLoading: false);

  void _addProduct(ProductModel product) {
    _cart.addProduct({
      'uuid': product.uuid,
      'nazvanie': product.name,
      'kolichestvo': product.stock,
      'tsena_zakupki': product.costPrice,
      'tsena_prodazhi': product.retailPrice,
      'tsena_optom': product.wholesalePrice,
    });
    _addLinkedProducts(product);
    _searchController.clear();
    _searchFocusNode.unfocus();
    // RawAutocomplete keeps its own selected option. Recreating it prevents
    // a stale selection from blocking subsequent additions of the same item.
    setState(() => _searchSession++);
    _scrollCartToBottom();
  }

  /// Комплект добавляется один раз на каждое добавление основного товара.
  /// Связанные товары сами комплектов не раскрывают — рекурсии нет.
  void _addLinkedProducts(ProductModel product) {
    final links = _productLinks[product.uuid];
    if (links == null || links.isEmpty) return;
    final productsByUuid = {for (final item in _products) item.uuid: item};
    final added = <String>{product.uuid};
    for (final link in links) {
      if (!added.add(link.linkedUuid)) continue;
      final linked = productsByUuid[link.linkedUuid];
      if (linked == null) continue;
      _cart.addProduct(
        {
          'uuid': linked.uuid,
          'nazvanie': linked.name,
          'kolichestvo': linked.stock,
          'tsena_zakupki': linked.costPrice,
          'tsena_prodazhi': linked.retailPrice,
          'tsena_optom': linked.wholesalePrice,
        },
        isBundle: true,
        quantity: link.quantity,
      );
    }
  }

  void _scrollCartToBottom() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || !_cartScrollController.hasClients) return;
      _cartScrollController.animateTo(
        _cartScrollController.position.maxScrollExtent,
        duration: const Duration(milliseconds: 200),
        curve: Curves.easeOut,
      );
    });
  }

  void _addProductFromSearch(String value) {
    final query = value.trim().toLowerCase();
    if (query.isEmpty) return;

    ProductModel? product;
    for (final item in _products) {
      final isExactMatch = item.name.toLowerCase() == query ||
          item.primaryBarcode.toLowerCase() == query ||
          item.barcodes.any((barcode) => barcode.toLowerCase() == query);
      if (isExactMatch) {
        product = item;
        break;
      }
    }
    product ??= _products.cast<ProductModel?>().firstWhere(
          (item) =>
              item!.name.toLowerCase().contains(query) ||
              item.primaryBarcode.toLowerCase().contains(query) ||
              item.barcodes.any(
                (barcode) => barcode.toLowerCase().contains(query),
              ),
          orElse: () => null,
        );
    if (product != null) _addProduct(product);
  }

  Future<bool> _ensureCameraAccess() async {
    final permission = await Permission.camera.request();
    if (permission.isGranted) {
      return true;
    }
    if (mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Разрешите доступ к камере в настройках телефона.'),
        ),
      );
    }
    return false;
  }

  String? _addByBarcode(String barcode, {bool fromSeries = false}) {
    final normalized = _normalizeBarcode(barcode);
    ProductModel? product;
    if (normalized.isNotEmpty) {
      for (final item in _products) {
        final matches = _normalizeBarcode(item.primaryBarcode) == normalized ||
            item.barcodes.any(
              (code) => _normalizeBarcode(code) == normalized,
            );
        if (matches) {
          product = item;
          break;
        }
      }
    }
    if (product == null) {
      // В серийном режиме ошибку показывает сам сканер внизу экрана: SnackBar
      // под камерой всё равно не виден и только мешает наводить.
      if (mounted && !fromSeries) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Товар со штрихкодом $barcode не найден.')),
        );
      }
      return null;
    }

    // Камера отдаёт один и тот же код то как UPC-A, то как EAN-13: второй
    // дубль не должен добавлять товар и не должен жаловаться на «не найдено».
    if (fromSeries && _isRepeatedScan(product.uuid)) {
      return product.name;
    }

    _addProduct(product);
    return product.name;
  }

  bool _isRepeatedScan(String uuid) {
    final now = DateTime.now();
    final isRepeat = _lastScannedUuid == uuid &&
        _lastScannedAt != null &&
        now.difference(_lastScannedAt!) < const Duration(milliseconds: 1200);
    _lastScannedUuid = uuid;
    _lastScannedAt = now;
    return isRepeat;
  }

  // ignore: unused_element
  Future<void> _scanAndAddProduct() async {
    if (!await _ensureCameraAccess() || !mounted) {
      return;
    }

    final barcode = await Navigator.of(context).push<String>(
      MaterialPageRoute(builder: (_) => const BarcodeScannerScreen()),
    );
    if (!mounted || barcode == null || barcode.isEmpty) {
      return;
    }

    _addByBarcode(barcode);
  }

  /// Сканер не закрывается после каждого кода: можно набрать несколько товаров
  /// подряд и выйти вручную.
  // ignore: unused_element
  Future<void> _scanContinuous() async {
    if (!await _ensureCameraAccess() || !mounted) {
      return;
    }

    await Navigator.of(context).push<void>(
      MaterialPageRoute(
        builder: (_) => BarcodeScannerScreen(
          continuous: true,
          onScan: (barcode) => _addByBarcode(barcode, fromSeries: true),
        ),
      ),
    );
  }

  Future<void> _showQuickProducts() async {
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      builder: (context) => QuickProductsSheet(
        onProductSelected: _addProduct,
        cartListenable: _cart,
        cartSummaryBuilder: () => _cart.isEmpty
            ? 'Корзина пуста'
            : 'В чеке: ${formatPieces(_cart.totalItems)} · '
                '${formatTenge(_cart.totalAmount(_saleMode))}',
      ),
    );
  }

  Future<void> _openPayment() async {
    if (_cart.isEmpty || _isSubmitting) return;
    final payment = await Navigator.of(context).push<PaymentDetails>(
      MaterialPageRoute(
        fullscreenDialog: true,
        builder: (_) => PaymentScreen(total: _cart.totalAmount(_saleMode)),
      ),
    );
    if (!mounted || payment == null) return;
    await _checkout(payment);
  }

  Future<void> _checkout(PaymentDetails payment) async {
    if (_cart.isEmpty || _isSubmitting) return;
    setState(() => _isSubmitting = true);
    final cartItems = _cart.items.toList(growable: false);
    final saleMode = _saleMode;
    try {
      await _repository.checkout(
        payload: _cart.toCheckoutPayload(
          saleMode: _saleMode,
          payment: payment,
        ),
        saleMode: _saleMode,
        payment: payment,
      );
      if (!mounted) return;
      _cart.clear();
      _searchController.clear();
      _searchFocusNode.unfocus();
      setState(() {
        _saleMode = 'retail';
        _searchSession++;
      });
      await _loadData(showLoading: false);
      // Telegram уведомление (в фоне, ошибки не ломают кассу)
      // ignore: unawaited_futures
      _notifyTelegramCheckout(
        payment: payment,
        saleMode: saleMode,
        cartItems: cartItems,
      );
    } catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(error.toString())),
        );
      }
    } finally {
      if (mounted) {
        setState(() => _isSubmitting = false);
      }
    }
  }

  Future<void> _notifyTelegramCheckout({
    required PaymentDetails payment,
    required String saleMode,
    required List<CartItem> cartItems,
  }) async {
    try {
      var profit = 0.0;
      for (final item in cartItems) {
        final salePrice =
            saleMode == 'wholesale' ? item.wholesalePrice : item.retailPrice;
        profit += (salePrice - item.costPrice) * item.quantity;
      }

      final today = await _repository.getTodayTotals();
      await TelegramNotifier.instance.notifyCheck(
        checkSum: payment.totalAmount,
        profit: profit,
        cash: payment.cashAmount,
        card: payment.cardAmount,
        bonus: payment.bonusAmount,
        debt: payment.debtAmount,
        todaySales: today.sales,
        todayProfit: today.profit,
      );
    } catch (e) {
      // ignore: avoid_print
      print('[telegram] Ошибка уведомления: $e');
    }
  }

  Future<void> _editCartItem(CartItem item, {String focusField = 'quantity'}) async {
    final result = await showDialog<({int quantity, double price})>(
      context: context,
      builder: (_) => _CartItemEditDialog(
        name: item.name,
        initialQuantity: '${item.quantity}',
        initialPrice: _formatEditablePrice(item.priceForMode(_saleMode)),
        focusField: focusField,
      ),
    );
    if (result == null) return;
    _cart.updateItem(
      uuid: item.uuid,
      quantity: result.quantity,
      price: result.price,
      saleMode: _saleMode,
    );
  }

  void _removeCartItem(CartItem item) {
    final removed = _cart.remove(item.uuid);
    if (removed == null) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text('Убран из чека: ${removed.name}'),
        action: SnackBarAction(
          label: 'Вернуть',
          onPressed: () => _cart.restore(removed),
        ),
        duration: const Duration(seconds: 1),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final isWholesale = _saleMode == 'wholesale';
    final accentColor =
        isWholesale ? const Color(0xFF1D4ED8) : const Color(0xFF15803D);
    final backgroundColor =
        isWholesale ? const Color(0xFFEFF6FF) : const Color(0xFFF0FDF4);

    return Scaffold(
      backgroundColor: backgroundColor,
      appBar: AppBar(
        backgroundColor: accentColor,
        foregroundColor: Colors.white,
        titleSpacing: 8,
        title: TextButton.icon(
          style: TextButton.styleFrom(
            foregroundColor: isWholesale ? Colors.white : accentColor,
            backgroundColor:
                isWholesale ? const Color(0xFF2563EB) : Colors.white,
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
          ),
          onPressed: () => setState(() =>
              _saleMode = _saleMode == 'retail' ? 'wholesale' : 'retail'),
          icon: Icon(_saleMode == 'retail'
              ? Icons.storefront_outlined
              : Icons.inventory_2_outlined),
          label: Text(_saleMode == 'retail' ? '\u0420\u043e\u0437\u043d\u0438\u0446\u0430' : '\u041e\u043f\u0442\u043e\u043c'),
        ),
        actions: [
          AnimatedBuilder(
            animation: SyncController.instance,
            builder: (context, _) {
              final syncing = SyncController.instance.isSyncing;
              if (syncing) {
                return Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 4),
                  child: IconButton.filled(
                    onPressed: () => Navigator.of(context).push(
                      MaterialPageRoute(builder: (_) => const SyncScreen()),
                    ),
                    tooltip: 'Синхронизация идёт...',
                    style: IconButton.styleFrom(
                      backgroundColor: const Color(0xFFF59E0B),
                      foregroundColor: Colors.white,
                    ),
                    icon: const SizedBox(
                      width: 20,
                      height: 20,
                      child: CircularProgressIndicator(
                        strokeWidth: 2,
                        color: Colors.white,
                      ),
                    ),
                  ),
                );
              }
              return Padding(
                padding: const EdgeInsets.symmetric(horizontal: 4),
                child: IconButton.filled(
                  onPressed: () => SyncController.instance.syncAll(),
                  tooltip: 'Синхронизировать',
                  style: IconButton.styleFrom(
                    backgroundColor: const Color(0xFF0EA5E9),
                    foregroundColor: Colors.white,
                  ),
                  icon: const Icon(Icons.cloud_sync_rounded),
                ),
              );
            },
          ),
          if (_isRefreshing)
            const Padding(
              padding: EdgeInsets.symmetric(horizontal: 12),
              child: Center(
                child: SizedBox(
                  width: 18,
                  height: 18,
                  child: CircularProgressIndicator(
                    strokeWidth: 2,
                    color: Colors.white,
                  ),
                ),
              ),
            )
          else
            IconButton(
              onPressed: _reload,
              tooltip: '\u041e\u0431\u043d\u043e\u0432\u0438\u0442\u044c',
              icon: const Icon(Icons.refresh_rounded),
            ),
          TextButton.icon(
            style: TextButton.styleFrom(
              foregroundColor: Colors.white,
              padding: const EdgeInsets.symmetric(horizontal: 8),
            ),
            onPressed: () => Navigator.of(context).push(
              MaterialPageRoute(builder: (_) => const ChecksScreen()),
            ),
            icon: const Icon(Icons.receipt_long_outlined),
            label: const Text('\u0427\u0435\u043a\u0438'),
          ),
          const SizedBox(width: 4),
        ],
      ),
      body: Column(children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 16, 16, 10),
          child: Row(
            children: [
              Expanded(
                child: RawAutocomplete<ProductModel>(
                  key: ValueKey(_searchSession),
                  textEditingController: _searchController,
                  focusNode: _searchFocusNode,
                  displayStringForOption: (product) => product.name,
                  optionsBuilder: (value) {
                    final query = value.text.trim().toLowerCase();
                    if (query.isEmpty) {
                      return const Iterable<ProductModel>.empty();
                    }
                    return _products.where((product) =>
                        product.name.toLowerCase().contains(query) ||
                        product.primaryBarcode.toLowerCase().contains(query) ||
                        product.barcodes.any(
                          (barcode) => barcode.toLowerCase().contains(query),
                        ));
                  },
                  onSelected: _addProduct,
                  fieldViewBuilder:
                      (context, controller, focusNode, onSubmitted) =>
                          TextField(
                    controller: controller,
                    focusNode: focusNode,
                    onSubmitted: _addProductFromSearch,
                    decoration: const InputDecoration(
                        hintText: 'Поиск по названию или штрихкоду',
                        prefixIcon: Icon(Icons.search)),
                  ),
                  optionsViewBuilder: (context, onSelected, options) => Align(
                    alignment: Alignment.topLeft,
                    child: Material(
                      elevation: 4,
                      borderRadius: BorderRadius.circular(12),
                      child: ConstrainedBox(
                        constraints: const BoxConstraints(maxHeight: 240),
                        child: ListView(
                          padding: EdgeInsets.zero,
                          shrinkWrap: true,
                          children: [
                            for (final product in options)
                              ListTile(
                                title: Text(product.name),
                                subtitle: product.primaryBarcode.isEmpty
                                    ? null
                                    : Text(product.primaryBarcode),
                                trailing: Text(
                                    formatTenge(_saleMode == 'wholesale'
                                        ? product.wholesalePrice
                                        : product.retailPrice),
                                    style: const TextStyle(
                                        fontWeight: FontWeight.w700)),
                                onTap: () => onSelected(product),
                              ),
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
        Expanded(
          child: Stack(
            fit: StackFit.expand,
            children: [
              _buildCart(),
              Positioned(
                right: 14,
                bottom: 14,
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    _ScanTile(
                      onTap: _isSubmitting || _cart.isEmpty
                          ? null
                          : () {
                              _cart.clear();
                              setState(() {});
                            },
                      color: const Color(0xFFB91C1C),
                      icon: Icons.delete_sweep_outlined,
                      tooltip: '\u041e\u0447\u0438\u0441\u0442\u0438\u0442\u044c \u0447\u0435\u043a',
                    ),
                    const SizedBox(width: 10),
                    _ScanTile(
                      onTap: _isSubmitting ? null : _scanAndAddProduct,
                      color: const Color(0xFF2563EB),
                      icon: Icons.barcode_reader,
                      tooltip: 'Сканировать штрихкод',
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
        Container(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 16),
          decoration: BoxDecoration(
              color: backgroundColor,
              border: Border(top: BorderSide(color: Color(0xFFE5E7EB)))),
          child: AnimatedBuilder(
            animation: _cart,
            builder: (context, _) => Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Row(
                  children: [
                    Text('Корзина: ${_cart.items.length}',
                        style: const TextStyle(
                            fontSize: 15, fontWeight: FontWeight.w700)),
                    const Spacer(),
                    Text('Итого: ${formatTenge(_cart.totalAmount(_saleMode))}',
                        style: const TextStyle(
                            fontSize: 15, fontWeight: FontWeight.w700)),
                  ],
                ),
                const SizedBox(height: 6),
                Row(
                  children: [
                    Expanded(
                      child: OutlinedButton.icon(
                        onPressed: _isSubmitting ? null : _showQuickProducts,
                        icon: const Icon(Icons.flash_on_outlined),
                        label: const FittedBox(
                          fit: BoxFit.scaleDown,
                          child: Text('Быстрые товары', maxLines: 1),
                        ),
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: FilledButton(
                        style: FilledButton.styleFrom(
                            backgroundColor: accentColor),
                        onPressed: _cart.isEmpty || _isSubmitting
                            ? null
                            : _openPayment,
                        child: Text(_isSubmitting ? 'Сохранение...' : 'Оплата'),
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
      ]),
    );
  }

  Widget _buildCart() {
    if (_isLoading) {
      return const LoadingView();
    }
    if (_errorMessage != null && _products.isEmpty) {
      return ErrorView(message: _errorMessage!, onRetry: _loadData);
    }
    return AnimatedBuilder(
      animation: _cart,
      builder: (context, _) {
        if (_cart.isEmpty) {
          return RefreshIndicator(
            onRefresh: _reload,
            child: ListView(padding: const EdgeInsets.all(16), children: const [
              SizedBox(height: 72),
              EmptyView('Корзина пуста')
            ]),
          );
        }
        return RefreshIndicator(
          onRefresh: _reload,
          child: ListView.separated(
            controller: _cartScrollController,
            padding: const EdgeInsets.fromLTRB(16, 6, 16, 72),
            itemCount: _cart.items.length,
            separatorBuilder: (_, __) => const SizedBox(height: 8),
            itemBuilder: (context, index) {
              final item = _cart.items[index];
              final lineSum = item.priceForMode(_saleMode) * item.quantity;
              return Dismissible(
                key: ValueKey(item.uuid),
                direction: DismissDirection.endToStart,
                background: Container(
                  alignment: Alignment.centerRight,
                  padding: const EdgeInsets.symmetric(horizontal: 20),
                  decoration: BoxDecoration(
                    color: const Color(0xFFB91C1C),
                    borderRadius: BorderRadius.circular(18),
                  ),
                  child: const Icon(Icons.delete_outline, color: Colors.white),
                ),
                onDismissed: (_) => _removeCartItem(item),
                child: Card(
                  color: item.isBundle ? const Color(0xFFFFF3CD) : null,
                  child: Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 10),
                    child: AnimatedBuilder(
                      animation: AppDisplaySettings.instance,
                      builder: (context, _) {
                        final ds = AppDisplaySettings.instance;
                        final qtyText = '${item.quantity}\u0448\u0442';
                        final priceText = '${formatMoneyShort(item.priceForMode(_saleMode))}\u20B8';
                        final sumText = '${formatMoneyShort(lineSum)}\u20B8';
                        final xSep = ds.spaceAroundX ? ' x ' : 'x';
                        final eqSep = ds.spaceAroundEquals ? ' = ' : '=';
                        return Row(
                          children: [
                            Expanded(
                              child: InkWell(
                                borderRadius: BorderRadius.circular(6),
                                onTap: () =>
                                    _editCartItem(item, focusField: 'quantity'),
                                child: Padding(
                                  padding:
                                      const EdgeInsets.symmetric(vertical: 4),
                                  child: Text(
                                    item.name,
                                    maxLines: 3,
                                    overflow: TextOverflow.ellipsis,
                                    style: const TextStyle(
                                      fontSize: 14,
                                      fontWeight: FontWeight.w600,
                                      color: Colors.black,
                                    ),
                                  ),
                                ),
                              ),
                            ),
                            if (ds.showNameSeparator) ...[
                              const SizedBox(width: 8),
                              Container(
                                width: 1,
                                height: 28,
                                color: const Color(0xFFE5E7EB),
                              ),
                              const SizedBox(width: 8),
                            ] else
                              const SizedBox(width: 8),
                            Expanded(
                              child: Wrap(
                                alignment: WrapAlignment.end,
                                crossAxisAlignment: WrapCrossAlignment.center,
                                children: [
                                  InkWell(
                                    borderRadius: BorderRadius.circular(6),
                                    onTap: () => _editCartItem(
                                      item,
                                      focusField: 'quantity',
                                    ),
                                    child: Padding(
                                      padding: const EdgeInsets.symmetric(
                                        vertical: 4,
                                      ),
                                      child: Text(
                                        qtyText,
                                        style: const TextStyle(
                                          fontSize: 14,
                                          fontWeight: FontWeight.w700,
                                          color: Colors.black,
                                        ),
                                      ),
                                    ),
                                  ),
                                  Padding(
                                    padding: const EdgeInsets.symmetric(
                                      horizontal: 2,
                                      vertical: 4,
                                    ),
                                    child: Text(
                                      xSep,
                                      style: const TextStyle(
                                        fontSize: 14,
                                        fontWeight: FontWeight.w600,
                                        color: Colors.black54,
                                      ),
                                    ),
                                  ),
                                  InkWell(
                                    borderRadius: BorderRadius.circular(6),
                                    onTap: () => _editCartItem(
                                      item,
                                      focusField: 'price',
                                    ),
                                    child: Padding(
                                      padding: const EdgeInsets.symmetric(
                                        vertical: 4,
                                      ),
                                      child: Text(
                                        priceText,
                                        style: const TextStyle(
                                          fontSize: 14,
                                          fontWeight: FontWeight.w700,
                                          color: Colors.black,
                                        ),
                                      ),
                                    ),
                                  ),
                                  if (ds.showSum) ...[
                                    Padding(
                                      padding: const EdgeInsets.symmetric(
                                        vertical: 4,
                                      ),
                                      child: Text(
                                        eqSep,
                                        style: const TextStyle(
                                          fontSize: 14,
                                          fontWeight: FontWeight.w600,
                                          color: Colors.black54,
                                        ),
                                      ),
                                    ),
                                    Padding(
                                      padding: const EdgeInsets.symmetric(
                                        vertical: 4,
                                      ),
                                      child: Text(
                                        sumText,
                                        softWrap: true,
                                        style: const TextStyle(
                                          fontSize: 14,
                                          fontWeight: FontWeight.w800,
                                          color: Colors.black,
                                        ),
                                      ),
                                    ),
                                  ],
                                ],
                              ),
                            ),
                          ],
                        );
                      },
                    ),
                  ),
                ),
              );
            },
          ),
        );
      },
    );
  }
}

class _ScanTile extends StatelessWidget {
  const _ScanTile({
    required this.onTap,
    required this.color,
    required this.icon,
    required this.tooltip,
  });

  final VoidCallback? onTap;
  final Color color;
  final IconData icon;
  final String tooltip;

  @override
  Widget build(BuildContext context) {
    final isEnabled = onTap != null;
    return Tooltip(
      message: tooltip,
      child: Material(
        color: isEnabled ? color : color.withValues(alpha: 0.35),
        borderRadius: BorderRadius.circular(12),
        elevation: isEnabled ? 3 : 0,
        shadowColor: color.withValues(alpha: 0.45),
        child: InkWell(
          borderRadius: BorderRadius.circular(12),
          onTap: onTap,
          child: SizedBox(
            width: 44,
            height: 44,
            child: Center(
              child: Icon(icon, size: 24, color: Colors.white),
            ),
          ),
        ),
      ),
    );
  }
}

class _CartItemEditDialog extends StatefulWidget {
  const _CartItemEditDialog({
    required this.name,
    required this.initialQuantity,
    required this.initialPrice,
    this.focusField = 'quantity',
  });

  final String name;
  final String initialQuantity;
  final String initialPrice;
  final String focusField;

  @override
  State<_CartItemEditDialog> createState() => _CartItemEditDialogState();
}

class _CartItemEditDialogState extends State<_CartItemEditDialog> {
  late final TextEditingController _quantityController;
  late final TextEditingController _priceController;
  late final FocusNode _quantityFocusNode;
  late final FocusNode _priceFocusNode;

  @override
  void initState() {
    super.initState();
    _quantityController = TextEditingController(text: widget.initialQuantity);
    _priceController = TextEditingController(text: widget.initialPrice);
    _quantityFocusNode = FocusNode();
    _priceFocusNode = FocusNode();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      if (widget.focusField == 'price') {
        _priceFocusNode.requestFocus();
        _selectAll(_priceController);
      } else {
        _quantityFocusNode.requestFocus();
        _selectAll(_quantityController);
      }
    });
  }

  @override
  void dispose() {
    _quantityController.dispose();
    _priceController.dispose();
    _quantityFocusNode.dispose();
    _priceFocusNode.dispose();
    super.dispose();
  }

  void _selectAll(TextEditingController controller) {
    controller.selection = TextSelection(
      baseOffset: 0,
      extentOffset: controller.text.length,
    );
  }

  void _submit() {
    final quantity = int.tryParse(_quantityController.text.trim());
    final price = double.tryParse(
      _priceController.text.trim().replaceAll(',', '.'),
    );
    if (quantity == null || quantity < 0 || price == null || price < 0) return;
    Navigator.pop(context, (quantity: quantity, price: price));
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
        title: Text(widget.name),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            TextField(
              controller: _quantityController,
              focusNode: _quantityFocusNode,
              onTap: () => _selectAll(_quantityController),
              keyboardType: TextInputType.number,
              decoration: InputDecoration(
                  labelText: 'Количество', suffixText: 'шт'),
              onSubmitted: (_) => _submit(),
            ),
            const SizedBox(height: 12),
            TextField(
              controller: _priceController,
              focusNode: _priceFocusNode,
              onTap: () => _selectAll(_priceController),
              keyboardType:
                  const TextInputType.numberWithOptions(decimal: true),
              decoration:
                  InputDecoration(labelText: 'Цена', suffixText: '₸'),
              onSubmitted: (_) => _submit(),
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('Отмена'),
          ),
          FilledButton(
            onPressed: _submit,
            child: const Text('Сохранить'),
          ),
        ],
      );
}


String _formatEditablePrice(double value) =>
    value == value.truncateToDouble() ? value.toInt().toString() : '$value';

/// Камера может отдать тот же товар как UPC-A и как EAN-13: сравнение идёт по
/// коду без ведущих нулей.
String _normalizeBarcode(String value) {
  var normalized = value.trim();
  while (normalized.length > 1 && normalized.startsWith('0')) {
    normalized = normalized.substring(1);
  }
  return normalized;
}
