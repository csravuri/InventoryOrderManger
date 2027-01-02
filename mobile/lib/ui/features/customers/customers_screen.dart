import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:uuid/uuid.dart';

import '../../../core/country_codes.dart';
import '../../../core/formatters.dart';
import '../../../data/repositories/app_state.dart';
import '../../../domain/models/customer_models.dart';
import '../../core/app_theme.dart';
import 'customer_detail_screen.dart';

class CustomersScreen extends StatefulWidget {
  const CustomersScreen({super.key, required this.appState});

  final AppState appState;

  @override
  State<CustomersScreen> createState() => _CustomersScreenState();
}

class _CustomersScreenState extends State<CustomersScreen> {
  final _searchCtrl = TextEditingController();
  List<CustomerSummary> _customers = [];
  bool _loading = true;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void didUpdateWidget(covariant CustomersScreen oldWidget) {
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
    final list = await widget.appState.repository.getCustomerSummaries(shop.id);
    if (!mounted) return;
    setState(() {
      _customers = list;
      _loading = false;
    });
  }

  Future<void> _addCustomer() async {
    final result = await showDialog<({String name, String? phone, String? address})>(
      context: context,
      builder: (_) => const _NewCustomerDialog(),
    );

    if (result == null || result.name.isEmpty || !mounted) return;
    await widget.appState.repository.upsertCustomer(
      Customer(
        id: const Uuid().v4(),
        shopId: widget.appState.activeShop!.id,
        name: result.name,
        phone: result.phone,
        address: result.address,
      ),
      queue: !widget.appState.isDemoMode,
    );
    await widget.appState.markDataChanged();
    await _load();
  }

  @override
  Widget build(BuildContext context) {
    final q = _searchCtrl.text.trim().toLowerCase();
    final filtered = _customers.where((c) {
      if (q.isEmpty) return true;
      return c.customer.name.toLowerCase().contains(q) ||
          (c.customer.phone?.toLowerCase().contains(q) ?? false);
    }).toList();

    return Scaffold(
      body: Column(
        children: [
          Padding(
            padding: const EdgeInsets.all(12),
            child: TextField(
              controller: _searchCtrl,
              decoration: const InputDecoration(
                hintText: 'Search customer name or phone...',
                prefixIcon: Icon(Icons.search),
              ),
              onChanged: (_) => setState(() {}),
            ),
          ),
          Expanded(
            child: _loading
                ? const Center(child: CircularProgressIndicator())
                : filtered.isEmpty
                    ? Center(
                        child: Text(
                          'No customers yet. Tap + Add Customer.',
                          style: TextStyle(color: Colors.grey.shade600),
                        ),
                      )
                    : ListView.separated(
                        padding: const EdgeInsets.fromLTRB(12, 0, 12, 88),
                        itemCount: filtered.length,
                        separatorBuilder: (_, __) => const SizedBox(height: 8),
                        itemBuilder: (_, idx) {
                          final cs = filtered[idx];
                          return Card(
                            child: ListTile(
                              title: Text(cs.customer.name,
                                  style: const TextStyle(fontWeight: FontWeight.w700)),
                              subtitle: Text(cs.customer.phone ?? 'No phone'),
                              trailing: cs.netBalancePaise == 0
                                  ? const Text('Settled',
                                      style: TextStyle(color: Colors.grey))
                                  : Text(
                                      cs.outstandingPaise > 0
                                          ? 'Due ${formatInr(cs.outstandingPaise)}'
                                          : 'Adv ${formatInr(cs.advancePaise)}',
                                      style: TextStyle(
                                        fontWeight: FontWeight.w800,
                                        color: cs.outstandingPaise > 0
                                            ? AppTheme.danger
                                            : AppTheme.success,
                                      ),
                                    ),
                              onTap: () async {
                                await Navigator.push<void>(
                                  context,
                                  MaterialPageRoute(
                                    builder: (_) => CustomerDetailScreen(
                                      appState: widget.appState,
                                      summary: cs,
                                    ),
                                  ),
                                );
                                await _load();
                              },
                            ),
                          );
                        },
                      ),
          ),
        ],
      ),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: _addCustomer,
        icon: const Icon(Icons.person_add_alt_1),
        label: const Text('Add Customer'),
      ),
    );
  }
}

class _NewCustomerDialog extends StatefulWidget {
  const _NewCustomerDialog();

  @override
  State<_NewCustomerDialog> createState() => _NewCustomerDialogState();
}

class _NewCustomerDialogState extends State<_NewCustomerDialog> {
  final _formKey = GlobalKey<FormState>();
  final _nameCtrl = TextEditingController();
  final _phoneCtrl = TextEditingController();
  final _addrCtrl = TextEditingController();

  @override
  void dispose() {
    _nameCtrl.dispose();
    _phoneCtrl.dispose();
    _addrCtrl.dispose();
    super.dispose();
  }

  void _submit() {
    if (!(_formKey.currentState?.validate() ?? false)) return;
    final rawPhone = _phoneCtrl.text.trim();
    Navigator.pop(context, (
      name: _nameCtrl.text.trim(),
      phone: rawPhone.isEmpty ? null : normalizePhoneToE164(rawPhone),
      address: _addrCtrl.text.trim().isEmpty ? null : _addrCtrl.text.trim(),
    ));
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: const Text('New Customer'),
      content: Form(
        key: _formKey,
        autovalidateMode: AutovalidateMode.onUserInteraction,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              TextFormField(
                controller: _nameCtrl,
                autofocus: true,
                maxLength: 120,
                textInputAction: TextInputAction.next,
                decoration: const InputDecoration(
                  labelText: 'Customer Name *',
                  counterText: '',
                ),
                validator: (v) =>
                    (v?.trim().isEmpty ?? true) ? 'Customer name is required.' : null,
              ),
              const SizedBox(height: 10),
              TextFormField(
                controller: _phoneCtrl,
                keyboardType: TextInputType.phone,
                textInputAction: TextInputAction.next,
                inputFormatters: [
                  FilteringTextInputFormatter.digitsOnly,
                  LengthLimitingTextInputFormatter(CountryOption.india.nationalLength),
                ],
                decoration: const InputDecoration(
                  labelText: 'Phone (optional)',
                  prefixText: '+91  ',
                  hintText: '9876543210',
                ),
                validator: (v) {
                  final val = v?.trim() ?? '';
                  if (val.isEmpty) return null;
                  if (normalizePhoneToE164(val) == null) {
                    return 'Enter a valid 10-digit number.';
                  }
                  return null;
                },
              ),
              const SizedBox(height: 10),
              TextFormField(
                controller: _addrCtrl,
                maxLength: 300,
                textInputAction: TextInputAction.done,
                onFieldSubmitted: (_) => _submit(),
                decoration: const InputDecoration(
                  labelText: 'Address (optional)',
                  counterText: '',
                ),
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
          child: const Text('Save'),
        ),
      ],
    );
  }
}
