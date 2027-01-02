import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../../core/app_config.dart';
import '../../../core/country_codes.dart';
import '../../../data/repositories/app_state.dart';
import '../../../domain/models/shop_models.dart';
import '../../core/app_theme.dart';

class ShopsScreen extends StatefulWidget {
  const ShopsScreen({super.key, required this.appState});

  final AppState appState;

  @override
  State<ShopsScreen> createState() => _ShopsScreenState();
}

class _ShopsScreenState extends State<ShopsScreen> {
  List<ShopMember> _members = [];
  String? _memberError;

  @override
  void initState() {
    super.initState();
    _loadMembers();
  }

  @override
  void didUpdateWidget(covariant ShopsScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    _loadMembers();
  }

  Future<void> _loadMembers() async {
    final shop = widget.appState.activeShop;
    if (shop == null ||
        widget.appState.isDemoMode ||
        !AppConfig.isApiConfigured ||
        !widget.appState.isOnline) {
      setState(() {
        _members = [];
        _memberError = null;
      });
      return;
    }
    try {
      final list = await widget.appState.apiClient.fetchMembers(shop.id);
      if (!mounted) return;
      setState(() {
        _members = list;
        _memberError = null;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() => _memberError = e.toString());
    }
  }

  Future<void> _createShop() async {
    final res = await showDialog<({String name, String code, String? phone, String? address})>(
      context: context,
      builder: (_) => const _CreateShopDialog(),
    );
    if (res == null || !mounted) return;

    try {
      await widget.appState.createShop(
        name: res.name,
        code: res.code,
        phone: res.phone,
        address: res.address,
      );
      await _loadMembers();
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Failed to create shop: $e')),
        );
      }
    }
  }

  Future<void> _addMember() async {
    final shop = widget.appState.activeShop;
    if (shop == null) return;
    final res = await showDialog<({String phone, String role, String? displayName})>(
      context: context,
      builder: (_) => _AddMemberDialog(shopName: shop.name),
    );
    if (res == null || res.phone.isEmpty || !mounted) return;

    try {
      await widget.appState.apiClient.addMember(
        shopId: shop.id,
        phone: res.phone,
        role: res.role,
        displayName: res.displayName,
      );
      await _loadMembers();
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Failed to add member: $e')),
        );
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final active = widget.appState.activeShop;
    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        Row(
          children: [
            const Text(
              'Your Shops',
              style: TextStyle(fontSize: 16, fontWeight: FontWeight.w700),
            ),
            const Spacer(),
            FilledButton.icon(
              style: FilledButton.styleFrom(minimumSize: const Size(140, 40)),
              icon: const Icon(Icons.add_business_outlined, size: 18),
              label: const Text('New Shop'),
              onPressed: _createShop,
            ),
          ],
        ),
        const SizedBox(height: 10),
        ...widget.appState.shops.map((shop) {
          final isCurrent = shop.id == active?.id;
          return Padding(
            padding: const EdgeInsets.only(bottom: 8),
            child: Card(
              child: ListTile(
                leading: CircleAvatar(
                  backgroundColor:
                      isCurrent ? AppTheme.primary : Colors.grey.shade200,
                  foregroundColor: isCurrent ? Colors.white : Colors.black87,
                  child: const Icon(Icons.storefront, size: 20),
                ),
                title: Text(shop.name,
                    style: const TextStyle(fontWeight: FontWeight.w700)),
                subtitle: Text('${shop.code} · ${shop.role.toUpperCase()}'),
                trailing: isCurrent
                    ? const Chip(label: Text('Active'))
                    : TextButton(
                        onPressed: () => widget.appState.switchShop(shop),
                        child: const Text('Switch'),
                      ),
              ),
            ),
          );
        }),
        const Divider(height: 28),
        Row(
          children: [
            const Text(
              'Active Shop Members',
              style: TextStyle(fontSize: 16, fontWeight: FontWeight.w700),
            ),
            const Spacer(),
            if (!widget.appState.isDemoMode &&
                active?.isOwner == true &&
                AppConfig.isApiConfigured)
              TextButton.icon(
                icon: const Icon(Icons.person_add_alt_1),
                label: const Text('Add'),
                onPressed: _addMember,
              ),
          ],
        ),
        const SizedBox(height: 6),
        if (widget.appState.isDemoMode)
          Text(
            'Demo mode uses local sample shops. Sign in with Supabase + Render API to manage real worker accounts.',
            style: TextStyle(color: Colors.grey.shade700, fontSize: 13),
          )
        else if (_memberError != null)
          Text(_memberError!, style: const TextStyle(color: AppTheme.danger))
        else if (_members.isEmpty)
          Text(
            'Connect online to view shop members.',
            style: TextStyle(color: Colors.grey.shade600),
          )
        else
          ..._members.map(
            (m) => Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: Card(
                child: ListTile(
                  title: Text(m.displayName ?? m.email ?? m.userId),
                  subtitle: Text(m.email ?? ''),
                  trailing: Chip(label: Text(m.role.toUpperCase())),
                ),
              ),
            ),
          ),
      ],
    );
  }
}

class _CreateShopDialog extends StatefulWidget {
  const _CreateShopDialog();

  @override
  State<_CreateShopDialog> createState() => _CreateShopDialogState();
}

class _CreateShopDialogState extends State<_CreateShopDialog> {
  final _formKey = GlobalKey<FormState>();
  final _nameCtrl = TextEditingController();
  final _codeCtrl = TextEditingController();
  final _phoneCtrl = TextEditingController();
  final _addrCtrl = TextEditingController();

  @override
  void dispose() {
    _nameCtrl.dispose();
    _codeCtrl.dispose();
    _phoneCtrl.dispose();
    _addrCtrl.dispose();
    super.dispose();
  }

  void _submit() {
    if (!(_formKey.currentState?.validate() ?? false)) return;
    final rawPhone = _phoneCtrl.text.trim();
    Navigator.pop(context, (
      name: _nameCtrl.text.trim(),
      code: _codeCtrl.text.trim().toUpperCase(),
      phone: rawPhone.isEmpty ? null : normalizePhoneToE164(rawPhone),
      address: _addrCtrl.text.trim().isEmpty ? null : _addrCtrl.text.trim(),
    ));
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: const Text('Create New Shop'),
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
                maxLength: 100,
                textInputAction: TextInputAction.next,
                decoration: const InputDecoration(
                  labelText: 'Shop Name *',
                  hintText: 'e.g. Sri Sai Traders',
                  counterText: '',
                ),
                validator: (v) {
                  final val = v?.trim() ?? '';
                  if (val.isEmpty) return 'Shop name is required.';
                  if (val.length < 2) return 'Enter at least 2 characters.';
                  return null;
                },
              ),
              const SizedBox(height: 10),
              TextFormField(
                controller: _codeCtrl,
                maxLength: 16,
                textCapitalization: TextCapitalization.characters,
                textInputAction: TextInputAction.next,
                inputFormatters: [
                  FilteringTextInputFormatter.allow(RegExp(r'[A-Za-z0-9_-]')),
                ],
                decoration: const InputDecoration(
                  labelText: 'Short Code *',
                  hintText: 'e.g. MAIN, BR2',
                  helperText: 'Letters, numbers, - or _ (unique per shop)',
                  counterText: '',
                ),
                validator: (v) {
                  final val = v?.trim() ?? '';
                  if (val.isEmpty) return 'Short code is required.';
                  if (val.length > 16) return 'Max 16 characters.';
                  return null;
                },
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
          child: const Text('Create'),
        ),
      ],
    );
  }
}

class _AddMemberDialog extends StatefulWidget {
  const _AddMemberDialog({required this.shopName});
  final String shopName;

  @override
  State<_AddMemberDialog> createState() => _AddMemberDialogState();
}

class _AddMemberDialogState extends State<_AddMemberDialog> {
  final _phoneCtrl = TextEditingController();
  final _nameCtrl = TextEditingController();
  String _role = 'worker';
  String? _error;

  @override
  void dispose() {
    _phoneCtrl.dispose();
    _nameCtrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: Text('Add Member to ${widget.shopName}'),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          InputDecorator(
            decoration: const InputDecoration(
              labelText: 'Country',
              isDense: true,
              suffixIcon: Icon(Icons.lock_outline, size: 16),
            ),
            child: const Text(
              '🇮🇳  India (+91)',
              style: TextStyle(fontWeight: FontWeight.w600),
            ),
          ),
          const SizedBox(height: 10),
          TextField(
            controller: _phoneCtrl,
            keyboardType: TextInputType.phone,
            inputFormatters: [
              FilteringTextInputFormatter.digitsOnly,
              LengthLimitingTextInputFormatter(CountryOption.india.nationalLength),
            ],
            decoration: const InputDecoration(
              labelText: 'Mobile Number *',
              prefixText: '+91  ',
              hintText: '9876543210',
            ),
          ),
          const SizedBox(height: 10),
          TextField(
            controller: _nameCtrl,
            decoration: const InputDecoration(labelText: 'Name (optional)'),
          ),
          const SizedBox(height: 10),
          DropdownButtonFormField<String>(
            initialValue: _role,
            decoration: const InputDecoration(labelText: 'Role'),
            items: const [
              DropdownMenuItem(value: 'worker', child: Text('Worker')),
              DropdownMenuItem(value: 'owner', child: Text('Owner')),
            ],
            onChanged: (v) => setState(() => _role = v ?? 'worker'),
          ),
          if (_error != null) ...[
            const SizedBox(height: 8),
            Text(_error!, style: const TextStyle(color: AppTheme.danger, fontSize: 12)),
          ],
        ],
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('Cancel'),
        ),
        FilledButton(
          onPressed: () {
            final normalized = normalizePhoneToE164(_phoneCtrl.text);
            if (normalized == null) {
              setState(() => _error = 'Enter a valid 10-digit Indian mobile number.');
              return;
            }
            Navigator.pop(context, (
              phone: normalized,
              role: _role,
              displayName: _nameCtrl.text.trim().isEmpty ? null : _nameCtrl.text.trim(),
            ));
          },
          child: const Text('Add'),
        ),
      ],
    );
  }
}
