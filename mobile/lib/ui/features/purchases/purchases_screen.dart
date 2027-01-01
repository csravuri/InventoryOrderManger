import 'package:flutter/material.dart';

import '../../../core/formatters.dart';
import '../../../data/repositories/app_state.dart';
import '../../../data/repositories/shop_repository.dart';
import '../../../domain/models/item_models.dart';
import '../../../domain/models/shop_models.dart';
import '../../../domain/models/transaction_models.dart';
import '../../core/app_theme.dart';

class PurchasesScreen extends StatefulWidget {
  const PurchasesScreen({super.key, required this.appState});

  final AppState appState;

  @override
  State<PurchasesScreen> createState() => _PurchasesScreenState();
}

class _PurchasesScreenState extends State<PurchasesScreen> {
  final _supplierCtrl = TextEditingController();
  final _refCtrl = TextEditingController();
  final _qtyCtrl = TextEditingController(text: '1');
  final _costCtrl = TextEditingController();

  List<ItemSummary> _items = [];
  List<Uom> _uoms = [];
  List<PurchaseRecord> _history = [];
  ItemSummary? _selectedItem;
  Uom? _selectedUom;
  bool _saving = false;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void didUpdateWidget(covariant PurchasesScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    _selectedItem = null;
    _selectedUom = null;
    _load();
  }

  @override
  void dispose() {
    _supplierCtrl.dispose();
    _refCtrl.dispose();
    _qtyCtrl.dispose();
    _costCtrl.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    final shop = widget.appState.activeShop;
    if (shop == null) return;
    final items = await widget.appState.repository.getItemSummaries(shop.id);
    final uoms = await widget.appState.repository.getUoms(shop.id);
    final history = await widget.appState.repository.getPurchases(shop.id);
    if (!mounted) return;
    setState(() {
      _items = items;
      _uoms = uoms;
      _history = history;
      if (_selectedItem == null && items.isNotEmpty) {
        _selectedItem = items.first;
        _selectedUom = uoms.firstWhere(
          (u) => u.id == items.first.item.baseUomId,
          orElse: () => uoms.first,
        );
      }
    });
  }

  List<Uom> get _allowedUoms {
    final item = _selectedItem;
    if (item == null) return const [];
    final ids = <String>{
      item.item.baseUomId,
      ...item.conversions.map((c) => c.uomId),
    };
    return _uoms.where((u) => ids.contains(u.id)).toList();
  }

  int _factor() {
    final item = _selectedItem;
    final uom = _selectedUom;
    if (item == null || uom == null) return 1;
    if (uom.id == item.item.baseUomId) return 1;
    final m = item.conversions.where((c) => c.uomId == uom.id);
    return m.isEmpty ? 1 : m.first.factorToBase;
  }

  Future<void> _postPurchase() async {
    final shop = widget.appState.activeShop;
    final item = _selectedItem;
    final uom = _selectedUom;
    final qty = int.tryParse(_qtyCtrl.text.trim());
    final totalCost = parseRupeesToPaise(_costCtrl.text);

    if (shop == null || item == null || uom == null || qty == null || qty <= 0 || totalCost == null) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Select item, positive quantity, and valid total cost ₹.')),
      );
      return;
    }

    setState(() => _saving = true);
    try {
      await widget.appState.repository.postPurchase(
        shop: shop,
        deviceId: widget.appState.deviceId,
        supplierName: _supplierCtrl.text.trim().isEmpty ? null : _supplierCtrl.text.trim(),
        supplierRef: _refCtrl.text.trim().isEmpty ? null : _refCtrl.text.trim(),
        lines: [
          PurchaseDraftLineInput(
            itemSummary: item,
            uom: uom,
            conversionFactor: _factor(),
            enteredQty: qty,
            lineCostPaise: totalCost,
          ),
        ],
        queue: !widget.appState.isDemoMode,
      );
      await widget.appState.markDataChanged();
      _qtyCtrl.text = '1';
      _costCtrl.clear();
      _refCtrl.clear();
      await _load();
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Stock received and latest cost updated.')),
        );
      }
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final qty = int.tryParse(_qtyCtrl.text.trim()) ?? 0;
    final baseQty = qty * _factor();

    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        Card(
          child: Padding(
            padding: const EdgeInsets.all(14),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                const Text(
                  'Receive Stock',
                  style: TextStyle(fontSize: 16, fontWeight: FontWeight.w700),
                ),
                const SizedBox(height: 12),
                DropdownButtonFormField<String>(
                  initialValue: _selectedItem?.item.id,
                  decoration: const InputDecoration(labelText: 'Item'),
                  items: _items
                      .map((s) => DropdownMenuItem(
                            value: s.item.id,
                            child: Text('${s.item.name} (Stock: ${s.stockBase})'),
                          ))
                      .toList(),
                  onChanged: (id) {
                    final match = _items.firstWhere((s) => s.item.id == id);
                    setState(() {
                      _selectedItem = match;
                      _selectedUom = _uoms.firstWhere(
                        (u) => u.id == match.item.baseUomId,
                        orElse: () => _uoms.first,
                      );
                    });
                  },
                ),
                const SizedBox(height: 10),
                Row(
                  children: [
                    Expanded(
                      child: TextField(
                        controller: _qtyCtrl,
                        keyboardType: TextInputType.number,
                        decoration: const InputDecoration(labelText: 'Quantity'),
                        onChanged: (_) => setState(() {}),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: DropdownButtonFormField<String>(
                        initialValue: _selectedUom?.id,
                        decoration: const InputDecoration(labelText: 'UOM'),
                        items: _allowedUoms
                            .map((u) => DropdownMenuItem(
                                  value: u.id,
                                  child: Text(u.code),
                                ))
                            .toList(),
                        onChanged: (id) {
                          setState(() {
                            _selectedUom = _uoms.firstWhere((u) => u.id == id);
                          });
                        },
                      ),
                    ),
                  ],
                ),
                if (_selectedItem != null && baseQty > 0)
                  Padding(
                    padding: const EdgeInsets.only(top: 6),
                    child: Text(
                      'Adds $baseQty ${_selectedItem!.baseUomCode} to stock',
                      style: const TextStyle(
                        fontSize: 12,
                        color: AppTheme.success,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                const SizedBox(height: 10),
                TextField(
                  controller: _costCtrl,
                  keyboardType: const TextInputType.numberWithOptions(decimal: true),
                  decoration: const InputDecoration(
                    labelText: 'Total Purchase Cost (₹)',
                    prefixText: '₹',
                  ),
                ),
                const SizedBox(height: 10),
                Row(
                  children: [
                    Expanded(
                      child: TextField(
                        controller: _supplierCtrl,
                        decoration: const InputDecoration(
                          labelText: 'Supplier (optional)',
                        ),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: TextField(
                        controller: _refCtrl,
                        decoration: const InputDecoration(
                          labelText: 'Ref / Bill #',
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 14),
                FilledButton(
                  onPressed: _saving || _items.isEmpty ? null : _postPurchase,
                  child: Text(_saving ? 'Posting...' : 'Post Stock-In'),
                ),
              ],
            ),
          ),
        ),
        const SizedBox(height: 18),
        const Text(
          'Purchase History',
          style: TextStyle(fontSize: 15, fontWeight: FontWeight.w700),
        ),
        const SizedBox(height: 8),
        if (_history.isEmpty)
          Text('No purchases recorded yet.', style: TextStyle(color: Colors.grey.shade600))
        else
          ..._history.map(
            (p) => Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: Card(
                child: ListTile(
                  title: Text(
                    p.lines.map((l) => '${l.itemNameSnapshot} (+${l.baseQty})').join(', '),
                    style: const TextStyle(fontWeight: FontWeight.w600),
                  ),
                  subtitle: Text(
                    '${p.purchaseNo} · ${formatDateTime(p.purchaseTime)}${p.supplierName != null ? ' · ${p.supplierName}' : ''}',
                    style: const TextStyle(fontSize: 12),
                  ),
                  trailing: Text(
                    formatInr(p.totalCostPaise),
                    style: const TextStyle(fontWeight: FontWeight.w700),
                  ),
                ),
              ),
            ),
          ),
      ],
    );
  }
}
