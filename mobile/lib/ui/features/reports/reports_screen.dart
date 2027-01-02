import 'package:flutter/material.dart';

import '../../../core/formatters.dart';
import '../../../data/repositories/app_state.dart';
import '../../../domain/models/item_models.dart';
import '../../../domain/models/transaction_models.dart';
import '../../core/app_theme.dart';

class ReportsScreen extends StatefulWidget {
  const ReportsScreen({super.key, required this.appState});

  final AppState appState;

  @override
  State<ReportsScreen> createState() => _ReportsScreenState();
}

class _ReportsScreenState extends State<ReportsScreen> {
  int _days = 1; // 1 = Today, 7 = 7 days, 30 = 30 days
  ReportSummary? _summary;
  List<ItemSummary> _negItems = [];
  bool _loading = true;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void didUpdateWidget(covariant ReportsScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    _load();
  }

  Future<void> _load() async {
    final shop = widget.appState.activeShop;
    if (shop == null) return;
    final now = DateTime.now();
    final startOfToday = DateTime(now.year, now.month, now.day);
    final endOfToday = startOfToday.add(const Duration(days: 1));
    final from = _days == 1
        ? startOfToday
        : startOfToday.subtract(Duration(days: _days - 1));

    final summary = await widget.appState.repository.getReportSummary(
      shopId: shop.id,
      from: from,
      to: endOfToday,
    );
    final items = await widget.appState.repository.getItemSummaries(
      shop.id,
      includeInactive: true,
    );
    if (!mounted) return;
    setState(() {
      _summary = summary;
      _negItems = items.where((i) => i.isNegativeStock).toList();
      _loading = false;
    });
  }

  @override
  Widget build(BuildContext context) {
    final s = _summary;
    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        SegmentedButton<int>(
          segments: const [
            ButtonSegment(value: 1, label: Text('Today')),
            ButtonSegment(value: 7, label: Text('7 Days')),
            ButtonSegment(value: 30, label: Text('30 Days')),
          ],
          selected: {_days},
          onSelectionChanged: (sel) {
            setState(() {
              _days = sel.first;
              _loading = true;
            });
            _load();
          },
        ),
        const SizedBox(height: 16),
        if (_loading || s == null)
          const Center(child: CircularProgressIndicator())
        else ...[
          Card(
            child: Column(
              children: [
                _Row('Completed Bills', '${s.salesCount}'),
                const Divider(height: 1),
                _Row('Gross Sales Value', formatInr(s.grossSalesPaise)),
                const Divider(height: 1),
                _Row('Discounts Given', '-${formatInr(s.discountPaise)}',
                    color: AppTheme.warning),
                const Divider(height: 1),
                _Row('Net Sales Value', formatInr(s.netSalesPaise),
                    bold: true, color: AppTheme.primary),
                const Divider(height: 1),
                _Row('Collected on Sales', formatInr(s.saleCollectedPaise)),
                const Divider(height: 1),
                _Row('Later Customer Payments',
                    formatInr(s.standaloneCollectedPaise)),
                const Divider(height: 1),
                _Row('Total Collected', formatInr(s.totalCollectedPaise),
                    bold: true, color: AppTheme.success),
              ],
            ),
          ),
          const SizedBox(height: 12),
          Card(
            child: Column(
              children: [
                _Row('Customer Outstanding',
                    formatInr(s.totalOutstandingPaise),
                    color: AppTheme.danger, bold: true),
                const Divider(height: 1),
                _Row('Customer Advances', formatInr(s.totalAdvancePaise),
                    color: AppTheme.success),
                const Divider(height: 1),
                _Row('Est. Stock Value (latest cost)',
                    formatInr(s.estimatedStockValuationPaise)),
              ],
            ),
          ),
          const SizedBox(height: 18),
          Text(
            'Negative Stock Items (${_negItems.length})',
            style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w700),
          ),
          const SizedBox(height: 8),
          if (_negItems.isEmpty)
            Text('No negative stock items.',
                style: TextStyle(color: Colors.grey.shade600))
          else
            ..._negItems.map(
              (item) => Padding(
                padding: const EdgeInsets.only(bottom: 8),
                child: Card(
                  child: ListTile(
                    leading:
                        const Icon(Icons.warning_amber, color: AppTheme.danger),
                    title: Text(item.item.name),
                    subtitle: Text(item.item.skuCode),
                    trailing: Text(
                      '${item.stockBase} ${item.baseUomCode}',
                      style: const TextStyle(
                        color: AppTheme.danger,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                  ),
                ),
              ),
            ),
        ],
      ],
    );
  }
}

class _Row extends StatelessWidget {
  const _Row(this.label, this.value, {this.bold = false, this.color});
  final String label;
  final String value;
  final bool bold;
  final Color? color;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
      child: Row(
        children: [
          Expanded(
            child: Text(
              label,
              style: TextStyle(
                fontWeight: bold ? FontWeight.w700 : FontWeight.w500,
              ),
            ),
          ),
          Text(
            value,
            style: TextStyle(
              fontWeight: bold ? FontWeight.w800 : FontWeight.w600,
              color: color,
              fontSize: bold ? 16 : 14,
            ),
          ),
        ],
      ),
    );
  }
}
