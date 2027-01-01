import 'package:flutter/material.dart';

import '../../../core/formatters.dart';
import '../../../data/repositories/app_state.dart';
import '../../../data/services/whatsapp_service.dart';
import '../../../domain/models/transaction_models.dart';
import '../../core/app_theme.dart';

class OrdersHistoryScreen extends StatefulWidget {
  const OrdersHistoryScreen({super.key, required this.appState});

  final AppState appState;

  @override
  State<OrdersHistoryScreen> createState() => _OrdersHistoryScreenState();
}

class _OrdersHistoryScreenState extends State<OrdersHistoryScreen> {
  final _searchCtrl = TextEditingController();
  List<SaleRecord> _sales = [];
  bool _loading = true;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void didUpdateWidget(covariant OrdersHistoryScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    _load();
  }

  @override
  void dispose() {
    _searchCtrl.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    final shop = widget.appState.activeShop;
    if (shop == null) return;
    final sales = await widget.appState.repository.getSales(
      shop.id,
      query: _searchCtrl.text,
    );
    if (!mounted) return;
    setState(() {
      _sales = sales;
      _loading = false;
    });
  }

  Future<void> _confirmReverse(SaleRecord sale) async {
    final res = await showDialog<({bool confirmed, String reason})>(
      context: context,
      builder: (_) => _ReverseSaleDialog(orderNo: sale.orderNo),
    );
    if (res == null || !res.confirmed || !mounted) return;

    await widget.appState.repository.reverseSale(
      shopId: widget.appState.activeShop!.id,
      saleId: sale.id,
      deviceId: widget.appState.deviceId,
      reason: res.reason.isEmpty ? null : res.reason,
      queue: !widget.appState.isDemoMode,
    );
    await widget.appState.markDataChanged();
    await _load();
  }

  @override
  Widget build(BuildContext context) {
    final shop = widget.appState.activeShop;
    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.all(12),
          child: TextField(
            controller: _searchCtrl,
            decoration: const InputDecoration(
              hintText: 'Search bill no or customer...',
              prefixIcon: Icon(Icons.search),
            ),
            onChanged: (_) => _load(),
          ),
        ),
        Expanded(
          child: _loading
              ? const Center(child: CircularProgressIndicator())
              : _sales.isEmpty
                  ? Center(
                      child: Text(
                        'No orders yet.',
                        style: TextStyle(color: Colors.grey.shade600),
                      ),
                    )
                  : ListView.separated(
                      padding: const EdgeInsets.fromLTRB(12, 0, 12, 16),
                      itemCount: _sales.length,
                      separatorBuilder: (_, __) => const SizedBox(height: 8),
                      itemBuilder: (_, idx) {
                        final sale = _sales[idx];
                        return Card(
                          child: ExpansionTile(
                            title: Row(
                              children: [
                                Expanded(
                                  child: Text(
                                    sale.customerNameSnapshot ?? 'Walk-in',
                                    style: const TextStyle(
                                      fontWeight: FontWeight.w700,
                                    ),
                                  ),
                                ),
                                Text(
                                  formatInr(sale.finalTotalPaise),
                                  style: TextStyle(
                                    fontWeight: FontWeight.w800,
                                    decoration: sale.isReversed
                                        ? TextDecoration.lineThrough
                                        : null,
                                    color: sale.isReversed
                                        ? Colors.grey
                                        : AppTheme.primary,
                                  ),
                                ),
                              ],
                            ),
                            subtitle: Text(
                              '${sale.orderNo} · ${formatDateTime(sale.saleTime)}${sale.isReversed ? ' · REVERSED' : ''}',
                              style: const TextStyle(fontSize: 12),
                            ),
                            childrenPadding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
                            children: [
                              ...sale.lines.map(
                                (line) => Padding(
                                  padding: const EdgeInsets.symmetric(vertical: 3),
                                  child: Column(
                                    crossAxisAlignment: CrossAxisAlignment.start,
                                    children: [
                                      Row(
                                        children: [
                                          Expanded(
                                            child: Text(
                                              '${line.itemNameSnapshot} (${line.enteredQty} ${line.uomCodeSnapshot})',
                                              style: const TextStyle(fontWeight: FontWeight.w600),
                                            ),
                                          ),
                                          Text(formatInr(line.finalLinePaise)),
                                        ],
                                      ),
                                      if (line.breakdown.isNotEmpty)
                                        Text(
                                          line.breakdown
                                              .map((b) =>
                                                  '${b.count}× ${b.label} @ ${formatInr(b.unitPackPricePaise)}')
                                              .join(' + '),
                                          style: TextStyle(
                                            fontSize: 11,
                                            color: Colors.grey.shade600,
                                          ),
                                        ),
                                    ],
                                  ),
                                ),
                              ),
                              const Divider(),
                              Row(
                                children: [
                                  Text('Collected: ${formatInr(sale.collectedPaise)}'),
                                  const Spacer(),
                                  if (sale.discountPaise > 0)
                                    Text('Discount: ${formatInr(sale.discountPaise)}'),
                                ],
                              ),
                              const SizedBox(height: 8),
                              Row(
                                children: [
                                  if (shop != null)
                                    OutlinedButton.icon(
                                      icon: const Icon(Icons.share, size: 18),
                                      label: const Text('WhatsApp'),
                                      onPressed: () {
                                        final text = WhatsAppService.buildBillText(
                                          shop: shop,
                                          sale: sale,
                                        );
                                        WhatsAppService.openWhatsAppShare(message: text);
                                      },
                                    ),
                                  const Spacer(),
                                  if (!sale.isReversed)
                                    TextButton.icon(
                                      icon: const Icon(Icons.undo,
                                          size: 18, color: AppTheme.danger),
                                      label: const Text(
                                        'Reverse',
                                        style: TextStyle(color: AppTheme.danger),
                                      ),
                                      onPressed: () => _confirmReverse(sale),
                                    ),
                                ],
                              ),
                            ],
                          ),
                        );
                      },
                    ),
        ),
      ],
    );
  }
}

class _ReverseSaleDialog extends StatefulWidget {
  const _ReverseSaleDialog({required this.orderNo});
  final String orderNo;

  @override
  State<_ReverseSaleDialog> createState() => _ReverseSaleDialogState();
}

class _ReverseSaleDialogState extends State<_ReverseSaleDialog> {
  final _reasonCtrl = TextEditingController();

  @override
  void dispose() {
    _reasonCtrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: const Text('Reverse Sale?'),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            'Posted bills are never deleted. This keeps ${widget.orderNo} as REVERSED and writes compensating stock & ledger entries.',
          ),
          const SizedBox(height: 12),
          TextField(
            controller: _reasonCtrl,
            decoration: const InputDecoration(labelText: 'Reason (optional)'),
          ),
        ],
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('Cancel'),
        ),
        FilledButton(
          style: FilledButton.styleFrom(backgroundColor: AppTheme.danger),
          onPressed: () => Navigator.pop(context, (
            confirmed: true,
            reason: _reasonCtrl.text.trim(),
          )),
          child: const Text('Reverse'),
        ),
      ],
    );
  }
}
