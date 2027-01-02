import 'package:flutter/material.dart';

import '../../../core/app_constants.dart';
import '../../../core/formatters.dart';
import '../../../data/repositories/app_state.dart';
import '../../../domain/models/customer_models.dart';
import '../../core/app_theme.dart';

class CustomerDetailScreen extends StatefulWidget {
  const CustomerDetailScreen({
    super.key,
    required this.appState,
    required this.summary,
  });

  final AppState appState;
  final CustomerSummary summary;

  @override
  State<CustomerDetailScreen> createState() => _CustomerDetailScreenState();
}

class _CustomerDetailScreenState extends State<CustomerDetailScreen> {
  List<CustomerLedgerEntry> _entries = [];
  int _netBalance = 0;
  bool _loading = true;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final entries = await widget.appState.repository.getCustomerLedger(
      shopId: widget.appState.activeShop!.id,
      customerId: widget.summary.customer.id,
    );
    final bal = entries.fold<int>(0, (s, e) => s + e.amountPaise);
    if (!mounted) return;
    setState(() {
      _entries = entries;
      _netBalance = bal;
      _loading = false;
    });
  }

  Future<void> _recordPayment() async {
    final res = await showDialog<({int? amount, String notes})>(
      context: context,
      builder: (_) => _RecordPaymentDialog(
        customerName: widget.summary.customer.name,
      ),
    );
    if (res == null || res.amount == null || res.amount! <= 0 || !mounted) return;
    await widget.appState.repository.postCustomerPayment(
      shopId: widget.appState.activeShop!.id,
      customerId: widget.summary.customer.id,
      amountPaise: res.amount!,
      deviceId: widget.appState.deviceId,
      notes: res.notes.isEmpty ? null : res.notes,
      queue: !widget.appState.isDemoMode,
    );
    await widget.appState.markDataChanged();
    await _load();
  }

  @override
  Widget build(BuildContext context) {
    final outstanding = _netBalance > 0 ? _netBalance : 0;
    final advance = _netBalance < 0 ? -_netBalance : 0;

    return Scaffold(
      appBar: AppBar(title: Text(widget.summary.customer.name)),
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : ListView(
              padding: const EdgeInsets.all(16),
              children: [
                Row(
                  children: [
                    Expanded(
                      child: Card(
                        child: Padding(
                          padding: const EdgeInsets.all(14),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              const Text('Outstanding Due',
                                  style: TextStyle(fontSize: 12)),
                              const SizedBox(height: 4),
                              Text(
                                formatInr(outstanding),
                                style: const TextStyle(
                                  fontSize: 22,
                                  fontWeight: FontWeight.w800,
                                  color: AppTheme.danger,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Card(
                        child: Padding(
                          padding: const EdgeInsets.all(14),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              const Text('Advance Credit',
                                  style: TextStyle(fontSize: 12)),
                              const SizedBox(height: 4),
                              Text(
                                formatInr(advance),
                                style: const TextStyle(
                                  fontSize: 22,
                                  fontWeight: FontWeight.w800,
                                  color: AppTheme.success,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 12),
                FilledButton.icon(
                  icon: const Icon(Icons.payments_outlined),
                  label: const Text('Record Payment'),
                  onPressed: _recordPayment,
                ),
                const SizedBox(height: 18),
                const Text(
                  'Ledger History',
                  style: TextStyle(fontSize: 15, fontWeight: FontWeight.w700),
                ),
                const SizedBox(height: 8),
                if (_entries.isEmpty)
                  Text('No ledger entries yet.',
                      style: TextStyle(color: Colors.grey.shade600))
                else
                  ..._entries.map(
                    (e) => Padding(
                      padding: const EdgeInsets.only(bottom: 8),
                      child: Card(
                        child: ListTile(
                          title: Text(e.entryType,
                              style: const TextStyle(fontWeight: FontWeight.w700)),
                          subtitle: Text(
                            '${e.notes ?? e.refType}\n${formatDateTime(e.eventTime)}',
                            style: const TextStyle(fontSize: 12),
                          ),
                          trailing: Text(
                            e.amountPaise >= 0
                                ? '+${formatInr(e.amountPaise)}'
                                : '-${formatInr(-e.amountPaise)}',
                            style: TextStyle(
                              fontWeight: FontWeight.w800,
                              color: e.amountPaise >= 0
                                  ? AppTheme.danger
                                  : AppTheme.success,
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
              ],
            ),
    );
  }
}

class _RecordPaymentDialog extends StatefulWidget {
  const _RecordPaymentDialog({required this.customerName});

  final String customerName;

  @override
  State<_RecordPaymentDialog> createState() => _RecordPaymentDialogState();
}

class _RecordPaymentDialogState extends State<_RecordPaymentDialog> {
  final _formKey = GlobalKey<FormState>();
  final _amountCtrl = TextEditingController();
  final _noteCtrl = TextEditingController();

  @override
  void dispose() {
    _amountCtrl.dispose();
    _noteCtrl.dispose();
    super.dispose();
  }

  void _submit() {
    if (!(_formKey.currentState?.validate() ?? false)) return;
    Navigator.pop(context, (
      amount: parseRupeesToPaise(_amountCtrl.text),
      notes: _noteCtrl.text.trim(),
    ));
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: Text('Payment from ${widget.customerName}'),
      content: Form(
        key: _formKey,
        autovalidateMode: AutovalidateMode.onUserInteraction,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            TextFormField(
              controller: _amountCtrl,
              autofocus: true,
              keyboardType: const TextInputType.numberWithOptions(decimal: true),
              textInputAction: TextInputAction.next,
              decoration: const InputDecoration(
                labelText: 'Amount Received (₹) *',
                prefixText: '₹',
              ),
              validator: (v) {
                final paise = parseRupeesToPaise(v ?? '');
                if (paise == null || paise <= 0) {
                  return 'Enter an amount greater than ₹0.';
                }
                return null;
              },
            ),
            const SizedBox(height: 10),
            TextFormField(
              controller: _noteCtrl,
              maxLength: AppLimits.notesMax,
              textInputAction: TextInputAction.done,
              onFieldSubmitted: (_) => _submit(),
              decoration: const InputDecoration(
                labelText: 'Notes / Method (optional)',
                counterText: '',
              ),
            ),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('Cancel'),
        ),
        FilledButton(
          onPressed: _submit,
          child: const Text('Save Payment'),
        ),
      ],
    );
  }
}
