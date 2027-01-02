import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:uuid/uuid.dart';

import '../../../core/app_constants.dart';
import '../../../core/formatters.dart';
import '../../../data/repositories/app_state.dart';
import '../../../data/repositories/shop_repository.dart';
import '../../../data/services/whatsapp_service.dart';
import '../../../domain/models/customer_models.dart';
import '../../../domain/models/item_models.dart';
import '../../../domain/models/shop_models.dart';
import '../../../domain/use_cases/pricing_engine.dart';
import '../../core/app_theme.dart';

typedef _ManualPriceResult = ({bool reset, bool perUnit, int amountPaise});

class _CartLine {
  _CartLine({
    required this.itemSummary,
    required this.uom,
    required this.conversionFactor,
    required this.enteredQty,
  });

  final ItemSummary itemSummary;
  Uom uom;
  int conversionFactor;
  int enteredQty;
  int? manualTotalPricePaise;
  int? manualUnitPricePaise;
  PriceCalculationResult calc = const PriceCalculationResult(
    matched: false,
    totalPaise: null,
    lines: [],
  );

  int get baseQty => enteredQty * conversionFactor;
  bool get isManualPrice =>
      manualUnitPricePaise != null || manualTotalPricePaise != null;
  int get lineTotalPaise {
    if (manualUnitPricePaise != null) return manualUnitPricePaise! * enteredQty;
    if (manualTotalPricePaise != null) return manualTotalPricePaise!;
    return calc.totalPaise ?? 0;
  }
  bool get needsManualPrice => !isManualPrice && !calc.matched;

  void clearManualPrice() {
    manualTotalPricePaise = null;
    manualUnitPricePaise = null;
  }
}

class CounterSaleScreen extends StatefulWidget {
  const CounterSaleScreen({super.key, required this.appState});

  final AppState appState;

  @override
  State<CounterSaleScreen> createState() => _CounterSaleScreenState();
}

class _CounterSaleScreenState extends State<CounterSaleScreen> {
  List<ItemSummary> _items = [];
  List<Uom> _uoms = [];
  List<CustomerSummary> _customers = [];
  final List<_CartLine> _cart = [];

  CustomerSummary? _selectedCustomer;
  String? _walkInCustomerName;
  final _discountCtrl = TextEditingController(text: '0');
  final _collectedCtrl = TextEditingController(text: '0');
  final _cashGivenCtrl = TextEditingController();
  bool _collectedManuallyEdited = false;
  bool _loading = true;
  bool _posting = false;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void didUpdateWidget(covariant CounterSaleScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    _load();
  }

  @override
  void dispose() {
    _discountCtrl.dispose();
    _collectedCtrl.dispose();
    _cashGivenCtrl.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    final shop = widget.appState.activeShop;
    if (shop == null) return;
    final items = await widget.appState.repository.getItemSummaries(shop.id);
    final uoms = await widget.appState.repository.getUoms(shop.id);
    final customers =
        await widget.appState.repository.getCustomerSummaries(shop.id);
    if (!mounted) return;
    setState(() {
      _items = items;
      _uoms = uoms;
      _customers = customers;
      _loading = false;
    });
  }

  int get _subtotalPaise => _cart.fold(0, (s, l) => s + l.lineTotalPaise);
  int get _discountPaise => parseRupeesToPaise(_discountCtrl.text) ?? 0;
  int get _finalTotalPaise =>
      (_subtotalPaise - _discountPaise).clamp(0, 1 << 60);
  int get _collectedPaise => parseRupeesToPaise(_collectedCtrl.text) ?? 0;

  void _syncCollectedDefault() {
    if (!_collectedManuallyEdited) {
      _collectedCtrl.text = paiseToInputString(_finalTotalPaise);
    }
  }

  void _recalcLine(_CartLine line) {
    final uomCodeById = {for (final u in _uoms) u.id: u.code};
    final packInputs = line.itemSummary.pricePacks
        .map(
          (p) => PricePackInput(
            id: p.id,
            label: '${p.packQty} ${uomCodeById[p.uomId] ?? ''}'.trim(),
            baseQty: p.baseQty,
            pricePaise: p.pricePaise,
          ),
        )
        .toList();
    line.calc = findBestPackCombination(line.baseQty, packInputs);
  }

  void _addItem(ItemSummary summary) {
    final existingIdx =
        _cart.indexWhere((c) => c.itemSummary.item.id == summary.item.id);
    if (existingIdx >= 0) {
      setState(() {
        _cart[existingIdx].enteredQty++;
        _recalcLine(_cart[existingIdx]);
        _syncCollectedDefault();
      });
      return;
    }

    final baseUom = _uoms.firstWhere(
      (u) => u.id == summary.item.baseUomId,
      orElse: () => Uom(
        id: summary.item.baseUomId,
        shopId: summary.item.shopId,
        code: summary.baseUomCode,
        name: summary.baseUomCode,
      ),
    );
    final line = _CartLine(
      itemSummary: summary,
      uom: baseUom,
      conversionFactor: 1,
      enteredQty: 1,
    );
    _recalcLine(line);
    setState(() {
      _cart.add(line);
      _syncCollectedDefault();
    });
  }

  static const _uuid = Uuid();

  Future<void> _openItemPicker() async {
    final quickAddSeed = await showModalBottomSheet<String>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (_) => _ItemPickerSheet(
        items: _items,
        onSelect: _addItem,
      ),
    );
    if (quickAddSeed == null || !mounted) return;
    await _quickAddItem(initialName: quickAddSeed);
  }

  Future<void> _quickAddItem({String initialName = ''}) async {
    final shop = widget.appState.activeShop;
    if (shop == null) return;
    await widget.appState.repository.seedDefaultUomsIfEmpty(
      shop.id,
      queue: !widget.appState.isDemoMode,
    );
    final uoms = await widget.appState.repository.getUoms(shop.id);
    if (!mounted || uoms.isEmpty) return;

    final result = await showDialog<({String name, int pricePaise, String uomId})>(
      context: context,
      builder: (_) => _QuickAddItemDialog(
        uoms: uoms,
        initialName: initialName,
      ),
    );
    if (result == null || !mounted) return;

    try {
      final itemId = _uuid.v4();
      final sku = await widget.appState.repository.generateNextSkuCode(shop.id);
      final item = Item(
        id: itemId,
        shopId: shop.id,
        skuCode: sku,
        name: result.name,
        baseUomId: result.uomId,
      );
      final pack = PricePack(
        id: _uuid.v4(),
        shopId: shop.id,
        itemId: itemId,
        uomId: result.uomId,
        packQty: 1,
        baseQty: 1,
        pricePaise: result.pricePaise,
      );
      await widget.appState.repository.saveItemWithConfig(
        item: item,
        conversions: const [],
        pricePacks: [pack],
        initialStockOverride: 0,
        previousStockBase: 0,
        deviceId: widget.appState.deviceId,
        queue: !widget.appState.isDemoMode,
      );
      await widget.appState.markDataChanged();
      await _load();
      if (!mounted) return;
      final created = _items.where((s) => s.item.id == itemId);
      if (created.isNotEmpty) {
        _addItem(created.first);
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Failed to add item: $e')),
        );
      }
    }
  }

  void _openCustomerPicker() {
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (_) => _CustomerPickerSheet(
        customers: _customers,
        initialWalkInName: _walkInCustomerName,
        onSelectWalkIn: (name) {
          final cleaned = name?.trim();
          setState(() {
            _selectedCustomer = null;
            _walkInCustomerName =
                (cleaned == null || cleaned.isEmpty) ? null : cleaned;
          });
        },
        onSelectCustomer: (customer) {
          setState(() {
            _selectedCustomer = customer;
            _walkInCustomerName = null;
          });
        },
      ),
    );
  }

  Future<void> _editQty(int idx) async {
    final line = _cart[idx];
    final nextQty = await showDialog<int>(
      context: context,
      builder: (_) => _QtyInputDialog(
        itemName: line.itemSummary.item.name,
        uomCode: line.uom.code,
        initialQty: line.enteredQty,
      ),
    );
    if (nextQty == null || !mounted) return;
    setState(() {
      if (nextQty <= 0) {
        _cart.removeAt(idx);
      } else {
        line.enteredQty = nextQty;
        _recalcLine(line);
      }
      _syncCollectedDefault();
    });
  }

  Future<void> _setManualPrice(_CartLine line) async {
    final breakdown = line.calc.matched
        ? line.calc.lines
            .map((b) => '${b.count}× ${b.label} @ ${formatInr(b.unitPackPricePaise)}')
            .join(' + ')
        : null;
    final res = await showDialog<_ManualPriceResult>(
      context: context,
      builder: (_) => _ManualPriceDialog(
        itemName: line.itemSummary.item.name,
        qty: line.enteredQty,
        uomCode: line.uom.code,
        originalPaise: line.calc.totalPaise,
        originalBreakdown: breakdown,
        initialUnitPaise: line.manualUnitPricePaise,
        initialTotalPaise: line.manualTotalPricePaise,
      ),
    );
    if (res == null || !mounted) return;
    setState(() {
      if (res.reset) {
        line.clearManualPrice();
      } else if (res.perUnit) {
        line.manualUnitPricePaise = res.amountPaise;
        line.manualTotalPricePaise = null;
      } else {
        line.manualTotalPricePaise = res.amountPaise;
        line.manualUnitPricePaise = null;
      }
      _syncCollectedDefault();
    });
  }

  Future<void> _completeSale() async {
    final shop = widget.appState.activeShop;
    if (shop == null || _cart.isEmpty) return;

    if (_cart.any((l) => l.needsManualPrice)) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('One or more items have no exact price pack match. Enter a manual price.'),
        ),
      );
      return;
    }

    if (_discountPaise > _subtotalPaise) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Discount cannot exceed subtotal.')),
      );
      return;
    }

    if (_selectedCustomer == null && _collectedPaise != _finalTotalPaise) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Walk-in sales must match Final Total. Pick a customer for credit or advance.'),
        ),
      );
      return;
    }

    setState(() => _posting = true);
    try {
      final draftLines = _cart
          .map(
            (l) => SaleDraftLineInput(
              itemSummary: l.itemSummary,
              uom: l.uom,
              conversionFactor: l.conversionFactor,
              enteredQty: l.enteredQty,
              calculatedPaise: l.calc.totalPaise ?? l.lineTotalPaise,
              finalLinePaise: l.lineTotalPaise,
              isManualPrice: l.isManualPrice,
              breakdown: l.isManualPrice ? const [] : l.calc.lines,
            ),
          )
          .toList();

      final sale = await widget.appState.repository.postSale(
        shop: shop,
        deviceId: widget.appState.deviceId,
        lines: draftLines,
        discountPaise: _discountPaise,
        collectedPaise: _collectedPaise,
        customer: _selectedCustomer?.customer,
        customerNameOverride: _walkInCustomerName,
        queue: !widget.appState.isDemoMode,
      );
      await widget.appState.markDataChanged();

      if (!mounted) return;
      final phone = _selectedCustomer?.customer.phone;
      setState(() {
        _cart.clear();
        _selectedCustomer = null;
        _walkInCustomerName = null;
        _discountCtrl.text = '0';
        _collectedCtrl.text = '0';
        _cashGivenCtrl.clear();
        _collectedManuallyEdited = false;
      });
      await _load();

      if (!mounted) return;
      await showDialog<void>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: const Text('Sale Completed'),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text('Bill: ${sale.orderNo}',
                  style: const TextStyle(fontWeight: FontWeight.w700)),
              const SizedBox(height: 6),
              Text('Total: ${formatInr(sale.finalTotalPaise)}'),
              Text('Collected: ${formatInr(sale.collectedPaise)}'),
              if (sale.balanceDeltaPaise > 0)
                Text('Balance Due: ${formatInr(sale.balanceDeltaPaise)}',
                    style: const TextStyle(color: AppTheme.danger)),
              if (sale.balanceDeltaPaise < 0)
                Text('Advance Added: ${formatInr(-sale.balanceDeltaPaise)}',
                    style: const TextStyle(color: AppTheme.success)),
            ],
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx),
              child: const Text('Done'),
            ),
            FilledButton.icon(
              icon: const Icon(Icons.share),
              label: const Text('WhatsApp Bill'),
              onPressed: () async {
                final text = WhatsAppService.buildBillText(shop: shop, sale: sale);
                await WhatsAppService.openWhatsAppShare(
                  message: text,
                  phone: phone,
                );
                if (ctx.mounted) Navigator.pop(ctx);
              },
            ),
          ],
        ),
      );
    } finally {
      if (mounted) setState(() => _posting = false);
    }
  }

  List<Uom> _allowedUomsFor(ItemSummary summary) {
    final ids = <String>{
      summary.item.baseUomId,
      ...summary.conversions.map((c) => c.uomId),
    };
    return _uoms.where((u) => ids.contains(u.id)).toList();
  }

  int _factorFor(ItemSummary summary, String uomId) {
    if (uomId == summary.item.baseUomId) return 1;
    final conv = summary.conversions.where((c) => c.uomId == uomId);
    return conv.isEmpty ? 1 : conv.first.factorToBase;
  }

  @override
  Widget build(BuildContext context) {
    if (_loading) {
      return const Center(child: CircularProgressIndicator());
    }

    final cashGiven = parseRupeesToPaise(_cashGivenCtrl.text);
    final changeToReturn =
        cashGiven != null && cashGiven > _finalTotalPaise
            ? cashGiven - _finalTotalPaise
            : 0;

    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(12, 12, 12, 6),
          child: Row(
            children: [
              Expanded(
                child: OutlinedButton.icon(
                  icon: const Icon(Icons.person_outline),
                  label: Text(
                    _selectedCustomer?.customer.name ??
                        (_walkInCustomerName != null
                            ? '$_walkInCustomerName (Walk-in)'
                            : 'Walk-in Customer'),
                    overflow: TextOverflow.ellipsis,
                  ),
                  style: OutlinedButton.styleFrom(
                    minimumSize: const Size.fromHeight(44),
                  ),
                  onPressed: _openCustomerPicker,
                ),
              ),
              const SizedBox(width: 8),
              FilledButton.icon(
                icon: const Icon(Icons.add),
                label: const Text('Add Item'),
                style: FilledButton.styleFrom(
                  minimumSize: const Size(120, 44),
                ),
                onPressed: _openItemPicker,
              ),
            ],
          ),
        ),
        Expanded(
          child: _cart.isEmpty
              ? Center(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(Icons.point_of_sale_outlined,
                          size: 52, color: Colors.grey.shade400),
                      const SizedBox(height: 8),
                      Text(
                        'Tap "+ Add Item" to start a bill',
                        style: TextStyle(color: Colors.grey.shade600),
                      ),
                    ],
                  ),
                )
              : ListView.separated(
                  padding: const EdgeInsets.fromLTRB(12, 4, 12, 12),
                  itemCount: _cart.length,
                  separatorBuilder: (_, __) => const SizedBox(height: 8),
                  itemBuilder: (_, idx) {
                    final line = _cart[idx];
                    final allowedUoms = _allowedUomsFor(line.itemSummary);
                    final projectedStock =
                        line.itemSummary.stockBase - line.baseQty;
                    return Card(
                      child: Padding(
                        padding: const EdgeInsets.all(12),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Row(
                              children: [
                                Expanded(
                                  child: Text(
                                    line.itemSummary.item.name,
                                    style: const TextStyle(
                                      fontWeight: FontWeight.w700,
                                      fontSize: 15,
                                    ),
                                  ),
                                ),
                                Text(
                                  formatInr(line.lineTotalPaise),
                                  style: const TextStyle(
                                    fontWeight: FontWeight.w800,
                                    fontSize: 16,
                                    color: AppTheme.primary,
                                  ),
                                ),
                                IconButton(
                                  tooltip: 'Remove item',
                                  visualDensity: VisualDensity.compact,
                                  icon: const Icon(
                                    Icons.delete_outline,
                                    color: AppTheme.danger,
                                    size: 20,
                                  ),
                                  onPressed: () {
                                    setState(() {
                                      _cart.removeAt(idx);
                                      _syncCollectedDefault();
                                    });
                                  },
                                ),
                              ],
                            ),
                            const SizedBox(height: 8),
                            Row(
                              children: [
                                IconButton.outlined(
                                  visualDensity: VisualDensity.compact,
                                  icon: const Icon(Icons.remove),
                                  onPressed: () {
                                    setState(() {
                                      if (line.enteredQty <= 1) {
                                        _cart.removeAt(idx);
                                      } else {
                                        line.enteredQty--;
                                        _recalcLine(line);
                                      }
                                      _syncCollectedDefault();
                                    });
                                  },
                                ),
                                InkWell(
                                  onTap: () => _editQty(idx),
                                  borderRadius: BorderRadius.circular(8),
                                  child: Container(
                                    constraints:
                                        const BoxConstraints(minWidth: 44),
                                    padding: const EdgeInsets.symmetric(
                                      horizontal: 10,
                                      vertical: 6,
                                    ),
                                    decoration: BoxDecoration(
                                      border: Border.all(
                                        color: Colors.grey.shade300,
                                      ),
                                      borderRadius: BorderRadius.circular(8),
                                    ),
                                    child: Text(
                                      '${line.enteredQty}',
                                      textAlign: TextAlign.center,
                                      style: const TextStyle(
                                        fontSize: 16,
                                        fontWeight: FontWeight.w700,
                                      ),
                                    ),
                                  ),
                                ),
                                IconButton.outlined(
                                  visualDensity: VisualDensity.compact,
                                  icon: const Icon(Icons.add),
                                  onPressed: () {
                                    setState(() {
                                      line.enteredQty++;
                                      _recalcLine(line);
                                      _syncCollectedDefault();
                                    });
                                  },
                                ),
                                const SizedBox(width: 8),
                                if (allowedUoms.length > 1)
                                  DropdownButton<String>(
                                    value: line.uom.id,
                                    items: allowedUoms
                                        .map((u) => DropdownMenuItem(
                                              value: u.id,
                                              child: Text(u.code),
                                            ))
                                        .toList(),
                                    onChanged: (uomId) {
                                      if (uomId == null) return;
                                      setState(() {
                                        line.uom = allowedUoms
                                            .firstWhere((u) => u.id == uomId);
                                        line.conversionFactor = _factorFor(
                                            line.itemSummary, uomId);
                                        line.clearManualPrice();
                                        _recalcLine(line);
                                        _syncCollectedDefault();
                                      });
                                    },
                                  )
                                else
                                  Text(line.uom.code,
                                      style: const TextStyle(
                                          fontWeight: FontWeight.w600)),
                                const Spacer(),
                                TextButton(
                                  onPressed: () => _setManualPrice(line),
                                  child: Text(
                                    line.isManualPrice
                                        ? 'Manual'
                                        : 'Override',
                                  ),
                                ),
                              ],
                            ),
                            if (line.manualUnitPricePaise != null)
                              Padding(
                                padding: const EdgeInsets.only(top: 4),
                                child: Text(
                                  '${line.enteredQty}× 1 ${line.uom.code} @ ${formatInr(line.manualUnitPricePaise!)} (manual) = ${formatInr(line.lineTotalPaise)}',
                                  style: const TextStyle(
                                    fontSize: 12,
                                    color: AppTheme.warning,
                                    fontWeight: FontWeight.w600,
                                  ),
                                ),
                              )
                            else if (line.manualTotalPricePaise != null)
                              Padding(
                                padding: const EdgeInsets.only(top: 4),
                                child: Text(
                                  'Fixed manual: ${formatInr(line.manualTotalPricePaise!)}'
                                  '${line.enteredQty > 1 ? '  (${formatInr((line.manualTotalPricePaise! / line.enteredQty).round())}/${line.uom.code})' : ''}',
                                  style: const TextStyle(
                                    fontSize: 12,
                                    color: AppTheme.warning,
                                    fontWeight: FontWeight.w600,
                                  ),
                                ),
                              )
                            else if (line.calc.matched)
                              Padding(
                                padding: const EdgeInsets.only(top: 4),
                                child: Text(
                                  line.calc.lines
                                      .map((b) =>
                                          '${b.count}× ${b.label} @ ${formatInr(b.unitPackPricePaise)} = ${formatInr(b.lineTotalPaise)}')
                                      .join('  +  '),
                                  style: TextStyle(
                                    fontSize: 12,
                                    color: Colors.grey.shade700,
                                  ),
                                ),
                              )
                            else if (line.needsManualPrice)
                              const Padding(
                                padding: EdgeInsets.only(top: 4),
                                child: Text(
                                  'No exact pack match — tap Override to enter price.',
                                  style: TextStyle(
                                    fontSize: 12,
                                    color: AppTheme.danger,
                                    fontWeight: FontWeight.w600,
                                  ),
                                ),
                              ),
                            if (projectedStock < 0)
                              Padding(
                                padding: const EdgeInsets.only(top: 4),
                                child: Text(
                                  'Warning: local stock becomes $projectedStock ${line.itemSummary.baseUomCode}',
                                  style: const TextStyle(
                                    fontSize: 11,
                                    color: AppTheme.danger,
                                    fontWeight: FontWeight.w600,
                                  ),
                                ),
                              ),
                          ],
                        ),
                      ),
                    );
                  },
                ),
        ),
        if (_cart.isNotEmpty)
          Container(
            padding: const EdgeInsets.fromLTRB(12, 10, 12, 12),
            decoration: BoxDecoration(
              color: Colors.white,
              border: Border(top: BorderSide(color: Colors.grey.shade300)),
            ),
            child: SafeArea(
              top: false,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Row(
                    children: [
                      Expanded(
                        child: TextField(
                          controller: _discountCtrl,
                          keyboardType:
                              const TextInputType.numberWithOptions(decimal: true),
                          decoration: const InputDecoration(
                            labelText: 'Discount ₹',
                            isDense: true,
                          ),
                          onChanged: (_) => setState(_syncCollectedDefault),
                        ),
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: TextField(
                          controller: _collectedCtrl,
                          keyboardType:
                              const TextInputType.numberWithOptions(decimal: true),
                          decoration: const InputDecoration(
                            labelText: 'Collected ₹',
                            isDense: true,
                          ),
                          onChanged: (_) => setState(() {
                            _collectedManuallyEdited = true;
                          }),
                        ),
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: TextField(
                          controller: _cashGivenCtrl,
                          keyboardType:
                              const TextInputType.numberWithOptions(decimal: true),
                          decoration: const InputDecoration(
                            labelText: 'Cash Given',
                            isDense: true,
                          ),
                          onChanged: (_) => setState(() {}),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 8),
                  Row(
                    children: [
                      Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            'Total: ${formatInr(_finalTotalPaise)}',
                            style: const TextStyle(
                              fontSize: 18,
                              fontWeight: FontWeight.w800,
                            ),
                          ),
                          if (changeToReturn > 0)
                            Text(
                              'Return change: ${formatInr(changeToReturn)}',
                              style: const TextStyle(
                                fontSize: 12,
                                color: AppTheme.success,
                                fontWeight: FontWeight.w600,
                              ),
                            )
                          else if (_selectedCustomer != null &&
                              _collectedPaise != _finalTotalPaise)
                            Text(
                              _collectedPaise < _finalTotalPaise
                                  ? 'Due: ${formatInr(_finalTotalPaise - _collectedPaise)}'
                                  : 'Advance: ${formatInr(_collectedPaise - _finalTotalPaise)}',
                              style: TextStyle(
                                fontSize: 12,
                                color: _collectedPaise < _finalTotalPaise
                                    ? AppTheme.danger
                                    : AppTheme.success,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                        ],
                      ),
                      const Spacer(),
                      FilledButton(
                        style: FilledButton.styleFrom(
                          minimumSize: const Size(148, 48),
                        ),
                        onPressed: _posting ? null : _completeSale,
                        child: Text(_posting ? 'Saving...' : 'Complete Sale'),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ),
      ],
    );
  }
}

class _CustomerPickerSheet extends StatefulWidget {
  const _CustomerPickerSheet({
    required this.customers,
    required this.initialWalkInName,
    required this.onSelectWalkIn,
    required this.onSelectCustomer,
  });

  final List<CustomerSummary> customers;
  final String? initialWalkInName;
  final ValueChanged<String?> onSelectWalkIn;
  final ValueChanged<CustomerSummary> onSelectCustomer;

  @override
  State<_CustomerPickerSheet> createState() => _CustomerPickerSheetState();
}

class _CustomerPickerSheetState extends State<_CustomerPickerSheet> {
  late final TextEditingController _walkInCtrl;

  @override
  void initState() {
    super.initState();
    _walkInCtrl = TextEditingController(text: widget.initialWalkInName ?? '');
  }

  @override
  void dispose() {
    _walkInCtrl.dispose();
    super.dispose();
  }

  void _applyWalkInName() {
    widget.onSelectWalkIn(_walkInCtrl.text);
    Navigator.pop(context);
  }

  @override
  Widget build(BuildContext context) {
    final bottomInset = MediaQuery.of(context).viewInsets.bottom;
    return SafeArea(
      child: Padding(
        padding: EdgeInsets.fromLTRB(12, 0, 12, 16 + bottomInset),
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              const Padding(
                padding: EdgeInsets.symmetric(horizontal: 4, vertical: 4),
                child: Text(
                  'Customer for This Bill',
                  style: TextStyle(fontSize: 16, fontWeight: FontWeight.w700),
                ),
              ),
              const SizedBox(height: 8),
              Row(
                children: [
                  Expanded(
                    child: TextField(
                      controller: _walkInCtrl,
                      maxLength: AppLimits.customerNameMax,
                      textCapitalization: TextCapitalization.words,
                      textInputAction: TextInputAction.done,
                      onSubmitted: (_) => _applyWalkInName(),
                      decoration: const InputDecoration(
                        labelText: 'Walk-in Customer Name',
                        hintText: 'Enter name (optional)',
                        prefixIcon: Icon(Icons.person_outline),
                        counterText: '',
                        isDense: true,
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                  FilledButton(
                    style: FilledButton.styleFrom(
                      minimumSize: const Size(84, 46),
                    ),
                    onPressed: _applyWalkInName,
                    child: const Text('Use'),
                  ),
                ],
              ),
              const SizedBox(height: 6),
              ListTile(
                dense: true,
                leading: const Icon(Icons.person_off_outlined),
                title: const Text('Walk-in (no name / no credit)'),
                onTap: () {
                  widget.onSelectWalkIn(null);
                  Navigator.pop(context);
                },
              ),
              if (widget.customers.isNotEmpty) ...[
                const Divider(),
                const Padding(
                  padding: EdgeInsets.fromLTRB(12, 4, 12, 4),
                  child: Text(
                    'Saved Customers',
                    style: TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.w700,
                      color: Colors.black54,
                    ),
                  ),
                ),
                ...widget.customers.map(
                  (c) => ListTile(
                    title: Text(c.customer.name),
                    subtitle: Text(c.customer.phone ?? 'No phone'),
                    trailing: c.netBalancePaise == 0
                        ? null
                        : Text(
                            c.outstandingPaise > 0
                                ? 'Due ${formatInr(c.outstandingPaise)}'
                                : 'Adv ${formatInr(c.advancePaise)}',
                            style: TextStyle(
                              color: c.outstandingPaise > 0
                                  ? AppTheme.danger
                                  : AppTheme.success,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                    onTap: () {
                      widget.onSelectCustomer(c);
                      Navigator.pop(context);
                    },
                  ),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

class _ItemPickerSheet extends StatefulWidget {
  const _ItemPickerSheet({
    required this.items,
    required this.onSelect,
  });

  final List<ItemSummary> items;
  final ValueChanged<ItemSummary> onSelect;

  @override
  State<_ItemPickerSheet> createState() => _ItemPickerSheetState();
}

class _ItemPickerSheetState extends State<_ItemPickerSheet> {
  final _searchCtrl = TextEditingController();

  @override
  void dispose() {
    _searchCtrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final q = _searchCtrl.text.trim();
    final lower = q.toLowerCase();
    final matches = widget.items.where((s) {
      if (lower.isEmpty) return true;
      return s.item.name.toLowerCase().contains(lower) ||
          s.item.skuCode.toLowerCase().contains(lower);
    }).toList();

    return DraggableScrollableSheet(
      expand: false,
      initialChildSize: 0.78,
      maxChildSize: 0.94,
      builder: (_, ctrl) => Column(
        children: [
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                TextField(
                  controller: _searchCtrl,
                  autofocus: true,
                  decoration: const InputDecoration(
                    hintText: 'Search item name or SKU...',
                    prefixIcon: Icon(Icons.search),
                  ),
                  onChanged: (_) => setState(() {}),
                ),
                const SizedBox(height: 8),
                OutlinedButton.icon(
                  icon: const Icon(Icons.add_box_outlined),
                  label: Text(
                    q.isEmpty
                        ? 'New Item (Name & Selling Price)'
                        : 'Add "$q" as New Item',
                    overflow: TextOverflow.ellipsis,
                  ),
                  onPressed: () => Navigator.pop(context, q),
                ),
              ],
            ),
          ),
          const SizedBox(height: 8),
          Expanded(
            child: matches.isEmpty
                ? Center(
                    child: Padding(
                      padding: const EdgeInsets.all(24),
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Text(
                            widget.items.isEmpty
                                ? 'No items saved yet.'
                                : 'No matching active items.',
                            style: TextStyle(color: Colors.grey.shade700),
                          ),
                          const SizedBox(height: 12),
                          FilledButton.icon(
                            icon: const Icon(Icons.add),
                            label: Text(
                              q.isEmpty
                                  ? 'Enter Name & Price'
                                  : 'Add "$q" Now',
                            ),
                            onPressed: () => Navigator.pop(context, q),
                          ),
                        ],
                      ),
                    ),
                  )
                : ListView.builder(
                    controller: ctrl,
                    itemCount: matches.length,
                    itemBuilder: (_, idx) {
                      final s = matches[idx];
                      final firstPack = s.pricePacks.isNotEmpty
                          ? '${s.pricePacks.first.baseQty} ${s.baseUomCode} = ${formatInr(s.pricePacks.first.pricePaise)}'
                          : 'No price pack';
                      return ListTile(
                        title: Text(
                          s.item.name,
                          style: const TextStyle(fontWeight: FontWeight.w600),
                        ),
                        subtitle: Text(
                          '$firstPack · Stock: ${s.stockBase} ${s.baseUomCode}',
                        ),
                        trailing: s.isNegativeStock
                            ? const Icon(
                                Icons.warning_amber,
                                color: AppTheme.danger,
                              )
                            : const Icon(
                                Icons.add_circle_outline,
                                color: AppTheme.primary,
                              ),
                        onTap: () {
                          widget.onSelect(s);
                          Navigator.pop(context);
                        },
                      );
                    },
                  ),
          ),
        ],
      ),
    );
  }
}

class _QuickAddItemDialog extends StatefulWidget {
  const _QuickAddItemDialog({
    required this.uoms,
    this.initialName = '',
  });

  final List<Uom> uoms;
  final String initialName;

  @override
  State<_QuickAddItemDialog> createState() => _QuickAddItemDialogState();
}

class _QuickAddItemDialogState extends State<_QuickAddItemDialog> {
  final _formKey = GlobalKey<FormState>();
  late final TextEditingController _nameCtrl;
  final _priceCtrl = TextEditingController();
  late String _uomId;

  @override
  void initState() {
    super.initState();
    _nameCtrl = TextEditingController(text: widget.initialName);
    _uomId = widget.uoms
        .firstWhere((u) => u.code == 'PCS', orElse: () => widget.uoms.first)
        .id;
  }

  @override
  void dispose() {
    _nameCtrl.dispose();
    _priceCtrl.dispose();
    super.dispose();
  }

  String get _uomCode => widget.uoms
      .firstWhere((u) => u.id == _uomId, orElse: () => widget.uoms.first)
      .code;

  void _submit() {
    if (!(_formKey.currentState?.validate() ?? false)) return;
    final pricePaise = parseRupeesToPaise(_priceCtrl.text);
    if (pricePaise == null) return;
    Navigator.pop(context, (
      name: _nameCtrl.text.trim(),
      pricePaise: pricePaise,
      uomId: _uomId,
    ));
  }

  @override
  Widget build(BuildContext context) {
    final namePrefilled = widget.initialName.trim().isNotEmpty;
    return AlertDialog(
      title: const Text('Quick Add Item'),
      content: Form(
        key: _formKey,
        autovalidateMode: AutovalidateMode.onUserInteraction,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              TextFormField(
                controller: _nameCtrl,
                autofocus: !namePrefilled,
                maxLength: AppLimits.itemNameMax,
                textCapitalization: TextCapitalization.words,
                textInputAction: TextInputAction.next,
                decoration: const InputDecoration(
                  labelText: 'Item Name *',
                  hintText: 'e.g. Parle-G Biscuit',
                  counterText: '',
                ),
                validator: (v) {
                  if ((v?.trim() ?? '').isEmpty) {
                    return 'Item name is required.';
                  }
                  return null;
                },
              ),
              const SizedBox(height: 10),
              TextFormField(
                controller: _priceCtrl,
                autofocus: namePrefilled,
                keyboardType:
                    const TextInputType.numberWithOptions(decimal: true),
                textInputAction: TextInputAction.done,
                onFieldSubmitted: (_) => _submit(),
                decoration: InputDecoration(
                  labelText: 'Selling Price per 1 $_uomCode (₹) *',
                  prefixText: '₹',
                  hintText: 'e.g. 20',
                ),
                validator: (v) {
                  final raw = v?.trim() ?? '';
                  if (raw.isEmpty) return 'Selling price is required.';
                  if (parseRupeesToPaise(raw) == null) {
                    return 'Enter a valid selling price.';
                  }
                  return null;
                },
              ),
              const SizedBox(height: 10),
              DropdownButtonFormField<String>(
                initialValue: _uomId,
                decoration: const InputDecoration(labelText: 'Unit'),
                items: widget.uoms
                    .map(
                      (u) => DropdownMenuItem(
                        value: u.id,
                        child: Text('${u.code} (${u.name})'),
                      ),
                    )
                    .toList(),
                onChanged: (v) {
                  if (v != null) setState(() => _uomId = v);
                },
              ),
            ],
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('Cancel'),
        ),
        FilledButton(
          onPressed: _submit,
          child: const Text('Add to Bill'),
        ),
      ],
    );
  }
}

class _ManualPriceDialog extends StatefulWidget {
  const _ManualPriceDialog({
    required this.itemName,
    required this.qty,
    required this.uomCode,
    this.originalPaise,
    this.originalBreakdown,
    this.initialUnitPaise,
    this.initialTotalPaise,
  });

  final String itemName;
  final int qty;
  final String uomCode;
  final int? originalPaise;
  final String? originalBreakdown;
  final int? initialUnitPaise;
  final int? initialTotalPaise;

  @override
  State<_ManualPriceDialog> createState() => _ManualPriceDialogState();
}

class _ManualPriceDialogState extends State<_ManualPriceDialog> {
  final _formKey = GlobalKey<FormState>();
  late final TextEditingController _ctrl;
  late bool _perUnit;

  String get _qtyLabel => '${widget.qty} ${widget.uomCode}';
  bool get _isOverridden =>
      widget.initialUnitPaise != null || widget.initialTotalPaise != null;

  @override
  void initState() {
    super.initState();
    if (widget.initialUnitPaise != null) {
      _perUnit = true;
      _ctrl = TextEditingController(
        text: paiseToInputString(widget.initialUnitPaise!),
      );
    } else if (widget.initialTotalPaise != null) {
      _perUnit = false;
      _ctrl = TextEditingController(
        text: paiseToInputString(widget.initialTotalPaise!),
      );
    } else {
      // Default to per-unit for qty=1 so bumping qty scales naturally.
      _perUnit = widget.qty == 1;
      _ctrl = TextEditingController();
    }
  }

  @override
  void dispose() {
    _ctrl.dispose();
    super.dispose();
  }

  void _switchMode(bool perUnit) {
    if (_perUnit == perUnit) return;
    final currentPaise = parseRupeesToPaise(_ctrl.text);
    setState(() {
      _perUnit = perUnit;
      if (currentPaise != null) {
        final converted = perUnit
            ? (currentPaise / widget.qty).round()
            : currentPaise * widget.qty;
        _ctrl.text = paiseToInputString(converted);
        _ctrl.selection = TextSelection.collapsed(offset: _ctrl.text.length);
      }
    });
  }

  void _apply() {
    if (!(_formKey.currentState?.validate() ?? false)) return;
    final paise = parseRupeesToPaise(_ctrl.text);
    if (paise == null) return;
    Navigator.pop<_ManualPriceResult>(context, (
      reset: false,
      perUnit: _perUnit,
      amountPaise: paise,
    ));
  }

  @override
  Widget build(BuildContext context) {
    final hasOriginal = widget.originalPaise != null;
    final showToggle = widget.qty > 1;
    final originalUnitPaise =
        hasOriginal ? (widget.originalPaise! / widget.qty).round() : null;
    final enteredPaise = parseRupeesToPaise(_ctrl.text);
    final previewText = (!showToggle || enteredPaise == null)
        ? null
        : (_perUnit
            ? 'Total for $_qtyLabel: ${formatInr(enteredPaise * widget.qty)} (scales with qty)'
            : 'Per 1 ${widget.uomCode}: ${formatInr((enteredPaise / widget.qty).round())} (fixed total)');

    return AlertDialog(
      title: Text('Override price · ${widget.itemName}'),
      content: Form(
        key: _formKey,
        autovalidateMode: AutovalidateMode.onUserInteraction,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Container(
                padding: const EdgeInsets.all(10),
                decoration: BoxDecoration(
                  color: hasOriginal
                      ? AppTheme.primary.withValues(alpha: 0.08)
                      : Colors.grey.shade100,
                  borderRadius: BorderRadius.circular(10),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      hasOriginal
                          ? 'Original ($_qtyLabel): ${formatInr(widget.originalPaise!)}${showToggle && originalUnitPaise != null ? '  (${formatInr(originalUnitPaise)}/${widget.uomCode})' : ''}'
                          : 'No automatic pack price for $_qtyLabel.',
                      style: TextStyle(
                        fontSize: 13,
                        fontWeight: FontWeight.w700,
                        color: hasOriginal
                            ? AppTheme.primary
                            : Colors.grey.shade700,
                      ),
                    ),
                    if (widget.originalBreakdown != null) ...[
                      const SizedBox(height: 2),
                      Text(
                        widget.originalBreakdown!,
                        style: TextStyle(
                          fontSize: 11,
                          color: Colors.grey.shade700,
                        ),
                      ),
                    ],
                  ],
                ),
              ),
              if (showToggle) ...[
                const SizedBox(height: 12),
                SegmentedButton<bool>(
                  showSelectedIcon: false,
                  segments: [
                    ButtonSegment(
                      value: true,
                      label: Text('Per ${widget.uomCode}'),
                    ),
                    ButtonSegment(
                      value: false,
                      label: Text('Fixed ($_qtyLabel)'),
                    ),
                  ],
                  selected: {_perUnit},
                  onSelectionChanged: (sel) => _switchMode(sel.first),
                ),
              ],
              const SizedBox(height: 12),
              TextFormField(
                controller: _ctrl,
                autofocus: true,
                keyboardType:
                    const TextInputType.numberWithOptions(decimal: true),
                textInputAction: TextInputAction.done,
                onChanged: (_) => setState(() {}),
                onFieldSubmitted: (_) => _apply(),
                decoration: InputDecoration(
                  labelText: _perUnit
                      ? 'Price per 1 ${widget.uomCode} (₹)'
                      : 'Fixed total for $_qtyLabel (₹)',
                  prefixText: '₹',
                  hintText: hasOriginal
                      ? paiseToInputString(
                          _perUnit
                              ? originalUnitPaise!
                              : widget.originalPaise!,
                        )
                      : null,
                ),
                validator: (v) {
                  final raw = v?.trim() ?? '';
                  if (raw.isEmpty) return 'Enter a price.';
                  if (parseRupeesToPaise(raw) == null) {
                    return 'Enter a valid amount.';
                  }
                  return null;
                },
              ),
              if (previewText != null) ...[
                const SizedBox(height: 6),
                Text(
                  previewText,
                  style: TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w600,
                    color: Colors.grey.shade700,
                  ),
                ),
              ],
            ],
          ),
        ),
      ),
      actions: [
        if (_isOverridden && hasOriginal)
          TextButton(
            onPressed: () => Navigator.pop<_ManualPriceResult>(context, (
              reset: true,
              perUnit: false,
              amountPaise: 0,
            )),
            child: const Text('Reset to Original'),
          ),
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('Cancel'),
        ),
        FilledButton(
          onPressed: _apply,
          child: const Text('Apply'),
        ),
      ],
    );
  }
}

class _QtyInputDialog extends StatefulWidget {
  const _QtyInputDialog({
    required this.itemName,
    required this.uomCode,
    required this.initialQty,
  });

  final String itemName;
  final String uomCode;
  final int initialQty;

  @override
  State<_QtyInputDialog> createState() => _QtyInputDialogState();
}

class _QtyInputDialogState extends State<_QtyInputDialog> {
  final _formKey = GlobalKey<FormState>();
  late final TextEditingController _ctrl;

  @override
  void initState() {
    super.initState();
    final text = '${widget.initialQty}';
    _ctrl = TextEditingController(text: text)
      ..selection = TextSelection(baseOffset: 0, extentOffset: text.length);
  }

  @override
  void dispose() {
    _ctrl.dispose();
    super.dispose();
  }

  void _apply() {
    if (!(_formKey.currentState?.validate() ?? false)) return;
    final qty = int.tryParse(_ctrl.text.trim());
    if (qty == null) return;
    Navigator.pop(context, qty);
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: Text('Quantity · ${widget.itemName}'),
      content: Form(
        key: _formKey,
        autovalidateMode: AutovalidateMode.onUserInteraction,
        child: TextFormField(
          controller: _ctrl,
          autofocus: true,
          keyboardType: TextInputType.number,
          textInputAction: TextInputAction.done,
          inputFormatters: [FilteringTextInputFormatter.digitsOnly],
          onFieldSubmitted: (_) => _apply(),
          decoration: InputDecoration(
            labelText: 'Quantity (${widget.uomCode})',
            helperText: 'Enter 0 to remove this item',
          ),
          validator: (v) {
            final qty = int.tryParse(v?.trim() ?? '');
            if (qty == null) return 'Enter a whole number.';
            return null;
          },
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context, 0),
          child: const Text(
            'Remove',
            style: TextStyle(color: AppTheme.danger),
          ),
        ),
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('Cancel'),
        ),
        FilledButton(
          onPressed: _apply,
          child: const Text('Update'),
        ),
      ],
    );
  }
}
