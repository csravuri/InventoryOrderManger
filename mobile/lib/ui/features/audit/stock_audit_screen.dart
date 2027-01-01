import 'package:flutter/material.dart';

import '../../../core/formatters.dart';
import '../../../data/repositories/app_state.dart';
import '../../../domain/models/item_models.dart';
import '../../../domain/models/transaction_models.dart';
import '../../core/app_theme.dart';

class StockAuditScreen extends StatefulWidget {
  const StockAuditScreen({super.key, required this.appState});

  final AppState appState;

  @override
  State<StockAuditScreen> createState() => _StockAuditScreenState();
}

class _StockAuditScreenState extends State<StockAuditScreen> {
  final _countedCtrl = TextEditingController();
  final _reasonCtrl = TextEditingController();

  List<ItemSummary> _items = [];
  List<StockAuditRecord> _history = [];
  ItemSummary? _selectedItem;
  bool _saving = false;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void didUpdateWidget(covariant StockAuditScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    _selectedItem = null;
    _load();
  }

  @override
  void dispose() {
    _countedCtrl.dispose();
    _reasonCtrl.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    final shop = widget.appState.activeShop;
    if (shop == null) return;
    final items = await widget.appState.repository.getItemSummaries(shop.id);
    final history = await widget.appState.repository.getStockAudits(shop.id);
    if (!mounted) return;
    setState(() {
      _items = items;
      _history = history;
      if (_selectedItem == null && items.isNotEmpty) {
        _selectedItem = items.first;
      } else if (_selectedItem != null) {
        _selectedItem = items.firstWhere(
          (i) => i.item.id == _selectedItem!.item.id,
          orElse: () => items.first,
        );
      }
    });
  }

  Future<void> _submit() async {
    final shop = widget.appState.activeShop;
    final item = _selectedItem;
    final counted = int.tryParse(_countedCtrl.text.trim());
    if (shop == null || item == null || counted == null) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Select an item and enter a valid physical count.')),
      );
      return;
    }

    setState(() => _saving = true);
    try {
      await widget.appState.repository.postStockAudit(
        shopId: shop.id,
        itemId: item.item.id,
        systemQtyBase: item.stockBase,
        countedQtyBase: counted,
        deviceId: widget.appState.deviceId,
        reason: _reasonCtrl.text.trim().isEmpty ? null : _reasonCtrl.text.trim(),
        queue: !widget.appState.isDemoMode,
      );
      await widget.appState.markDataChanged();
      _countedCtrl.clear();
      _reasonCtrl.clear();
      await _load();
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Stock adjustment recorded.')),
        );
      }
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final item = _selectedItem;
    final counted = int.tryParse(_countedCtrl.text.trim());
    final diff = item != null && counted != null ? counted - item.stockBase : null;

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
                  'Physical Stock Count',
                  style: TextStyle(fontSize: 16, fontWeight: FontWeight.w700),
                ),
                const SizedBox(height: 12),
                DropdownButtonFormField<String>(
                  initialValue: item?.item.id,
                  decoration: const InputDecoration(labelText: 'Item'),
                  items: _items
                      .map((s) => DropdownMenuItem(
                            value: s.item.id,
                            child: Text('${s.item.name} (${s.stockBase} ${s.baseUomCode})'),
                          ))
                      .toList(),
                  onChanged: (id) {
                    setState(() {
                      _selectedItem = _items.firstWhere((i) => i.item.id == id);
                    });
                  },
                ),
                if (item != null) ...[
                  const SizedBox(height: 8),
                  Text(
                    'System stock (local): ${item.stockBase} ${item.baseUomCode}',
                    style: const TextStyle(fontWeight: FontWeight.w600),
                  ),
                ],
                const SizedBox(height: 10),
                TextField(
                  controller: _countedCtrl,
                  keyboardType: const TextInputType.numberWithOptions(signed: true),
                  decoration: const InputDecoration(labelText: 'Physical Count'),
                  onChanged: (_) => setState(() {}),
                ),
                if (diff != null)
                  Padding(
                    padding: const EdgeInsets.only(top: 6),
                    child: Text(
                      'Difference: ${diff >= 0 ? '+' : ''}$diff ${item!.baseUomCode}',
                      style: TextStyle(
                        fontWeight: FontWeight.w700,
                        color: diff == 0
                            ? Colors.grey.shade700
                            : (diff > 0 ? AppTheme.success : AppTheme.danger),
                      ),
                    ),
                  ),
                const SizedBox(height: 10),
                TextField(
                  controller: _reasonCtrl,
                  decoration: const InputDecoration(labelText: 'Reason (optional)'),
                ),
                const SizedBox(height: 14),
                FilledButton(
                  onPressed: _saving || item == null ? null : _submit,
                  child: Text(_saving ? 'Saving...' : 'Submit Adjustment'),
                ),
              ],
            ),
          ),
        ),
        const SizedBox(height: 18),
        const Text(
          'Recent Audits',
          style: TextStyle(fontSize: 15, fontWeight: FontWeight.w700),
        ),
        const SizedBox(height: 8),
        if (_history.isEmpty)
          Text('No audits yet.', style: TextStyle(color: Colors.grey.shade600))
        else
          ..._history.map(
            (a) => Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: Card(
                child: ListTile(
                  title: Text(a.itemName,
                      style: const TextStyle(fontWeight: FontWeight.w600)),
                  subtitle: Text(
                    'Sys ${a.systemQtyBase} -> Count ${a.countedQtyBase} · ${formatDateTime(a.auditTime)}${a.reason != null ? '\n${a.reason}' : ''}',
                    style: const TextStyle(fontSize: 12),
                  ),
                  trailing: Text(
                    '${a.diffQtyBase >= 0 ? '+' : ''}${a.diffQtyBase}',
                    style: TextStyle(
                      fontWeight: FontWeight.w800,
                      color: a.diffQtyBase >= 0 ? AppTheme.success : AppTheme.danger,
                    ),
                  ),
                ),
              ),
            ),
          ),
      ],
    );
  }
}
