import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../../core/app_constants.dart';
import '../../../core/country_codes.dart';
import '../../../data/repositories/app_state.dart';
import '../../../domain/models/shop_models.dart';
import '../../core/app_theme.dart';
import '../../core/phone_input_field.dart';
import 'shop_detail_screen.dart';

class ShopsScreen extends StatefulWidget {
  const ShopsScreen({super.key, required this.appState});

  final AppState appState;

  @override
  State<ShopsScreen> createState() => _ShopsScreenState();
}

class _ShopsScreenState extends State<ShopsScreen> {
  Future<void> _createShop() async {
    final res = await showDialog<
        ({String name, String code, String? phone, String? address})>(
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
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Failed to create shop: $e')),
        );
      }
    }
  }

  void _openShopDetail(Shop shop) {
    Navigator.push<void>(
      context,
      MaterialPageRoute(
        builder: (_) => ShopDetailScreen(
          appState: widget.appState,
          shop: shop,
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final shops = widget.appState.shops;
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
        const SizedBox(height: 6),
        if (shops.isNotEmpty)
          Padding(
            padding: const EdgeInsets.only(bottom: 10),
            child: Text(
              'Tap a shop to edit details, manage staff, or delete it. Switch active shop from the menu.',
              style: TextStyle(color: Colors.grey.shade700, fontSize: 12),
            ),
          ),
        if (shops.isEmpty)
          Card(
            child: Padding(
              padding: const EdgeInsets.all(14),
              child: Text(
                'No shops yet. Tap "New Shop" to create your first shop.',
                style: TextStyle(color: Colors.grey.shade700, fontSize: 13),
              ),
            ),
          ),
        ...shops.map(
          (shop) => Padding(
            padding: const EdgeInsets.only(bottom: 10),
            child: Card(
              child: ListTile(
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(14),
                ),
                onTap: () => _openShopDetail(shop),
                leading: CircleAvatar(
                  backgroundColor: AppTheme.primary.withValues(alpha: 0.12),
                  foregroundColor: AppTheme.primary,
                  child: const Icon(Icons.storefront, size: 20),
                ),
                title: Text(
                  shop.name,
                  style: const TextStyle(fontWeight: FontWeight.w700),
                ),
                subtitle: Text('${shop.code} · ${shop.role.toUpperCase()}'),
                trailing: const Icon(Icons.chevron_right),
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
                maxLength: AppLimits.shopNameMax,
                textInputAction: TextInputAction.next,
                decoration: const InputDecoration(
                  labelText: 'Shop Name *',
                  hintText: 'e.g. Sri Sai Traders',
                  counterText: '',
                ),
                validator: (v) {
                  final val = v?.trim() ?? '';
                  if (val.isEmpty) return 'Shop name is required.';
                  if (val.length < AppLimits.shopNameMin) {
                    return 'Enter at least ${AppLimits.shopNameMin} characters.';
                  }
                  return null;
                },
              ),
              const SizedBox(height: 10),
              TextFormField(
                controller: _codeCtrl,
                maxLength: AppLimits.shopCodeMax,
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
                  if (val.length > AppLimits.shopCodeMax) {
                    return 'Max ${AppLimits.shopCodeMax} characters.';
                  }
                  return null;
                },
              ),
              const SizedBox(height: 10),
              PhoneInputField(controller: _phoneCtrl),
              const SizedBox(height: 10),
              TextFormField(
                controller: _addrCtrl,
                maxLength: AppLimits.addressMax,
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
