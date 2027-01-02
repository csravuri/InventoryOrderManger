import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../../core/app_config.dart';
import '../../../core/app_constants.dart';
import '../../../core/country_codes.dart';
import '../../../data/repositories/app_state.dart';
import '../../../domain/models/shop_models.dart';
import '../../core/app_theme.dart';
import '../../core/phone_input_field.dart';

class ShopsScreen extends StatefulWidget {
  const ShopsScreen({super.key, required this.appState});

  final AppState appState;

  @override
  State<ShopsScreen> createState() => _ShopsScreenState();
}

class _ShopsScreenState extends State<ShopsScreen> {
  List<ShopMember> _members = [];
  String? _memberError;
  bool _loadingMembers = false;
  String? _lastLoadedShopId;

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

  Future<void> _loadMembers({bool force = false}) async {
    final shop = widget.appState.activeShop;
    if (shop == null ||
        widget.appState.isDemoMode ||
        !AppConfig.isApiConfigured ||
        !widget.appState.isOnline) {
      if (_members.isNotEmpty ||
          _memberError != null ||
          _loadingMembers ||
          _lastLoadedShopId != null) {
        setState(() {
          _members = [];
          _memberError = null;
          _loadingMembers = false;
          _lastLoadedShopId = null;
        });
      }
      return;
    }
    if (!force &&
        _lastLoadedShopId == shop.id &&
        (_loadingMembers || _members.isNotEmpty || _memberError != null)) {
      return;
    }
    setState(() {
      _loadingMembers = true;
      _memberError = null;
      _lastLoadedShopId = shop.id;
    });
    try {
      final list = await widget.appState.apiClient.fetchMembers(shop.id);
      if (!mounted) return;
      setState(() {
        _members = list;
        _memberError = null;
        _loadingMembers = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _memberError = e.toString();
        _loadingMembers = false;
      });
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
      await _loadMembers(force: true);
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
      await _loadMembers(force: true);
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
    final shops = widget.appState.shops;
    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        if (active != null) ...[
          Container(
            padding: const EdgeInsets.all(16),
            decoration: BoxDecoration(
              color: AppTheme.primary,
              borderRadius: BorderRadius.circular(16),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 8,
                        vertical: 3,
                      ),
                      decoration: BoxDecoration(
                        color: Colors.white.withValues(alpha: 0.2),
                        borderRadius: BorderRadius.circular(20),
                      ),
                      child: const Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(
                            Icons.check_circle,
                            size: 14,
                            color: Colors.white,
                          ),
                          SizedBox(width: 4),
                          Text(
                            'ACTIVE SHOP',
                            style: TextStyle(
                              color: Colors.white,
                              fontSize: 10,
                              fontWeight: FontWeight.w700,
                              letterSpacing: 0.6,
                            ),
                          ),
                        ],
                      ),
                    ),
                    const Spacer(),
                    Text(
                      active.role.toUpperCase(),
                      style: const TextStyle(
                        color: Colors.white70,
                        fontSize: 11,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 10),
                Text(
                  active.name,
                  style: const TextStyle(
                    color: Colors.white,
                    fontSize: 20,
                    fontWeight: FontWeight.w800,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  active.code,
                  style: const TextStyle(color: Colors.white70, fontSize: 13),
                ),
                if (shops.length > 1) ...[
                  const SizedBox(height: 12),
                  const Text(
                    'Switch active shop',
                    style: TextStyle(
                      color: Colors.white70,
                      fontSize: 12,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  const SizedBox(height: 6),
                  DropdownButtonFormField<String>(
                    key: ValueKey('shop_dropdown_${active.id}'),
                    initialValue: active.id,
                    dropdownColor: Colors.white,
                    isExpanded: true,
                    decoration: InputDecoration(
                      filled: true,
                      fillColor: Colors.white,
                      isDense: true,
                      contentPadding: const EdgeInsets.symmetric(
                        horizontal: 12,
                        vertical: 10,
                      ),
                      border: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(12),
                        borderSide: BorderSide.none,
                      ),
                    ),
                    items: shops
                        .map(
                          (s) => DropdownMenuItem(
                            value: s.id,
                            child: Text(
                              '${s.name} (${s.code})',
                              overflow: TextOverflow.ellipsis,
                            ),
                          ),
                        )
                        .toList(),
                    onChanged: (shopId) {
                      if (shopId == null || shopId == active.id) return;
                      final target = shops.firstWhere((s) => s.id == shopId);
                      widget.appState.switchShop(target);
                    },
                  ),
                ],
              ],
            ),
          ),
          const SizedBox(height: 18),
        ],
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
        ...shops.map((shop) {
          final isCurrent = shop.id == active?.id;
          return Padding(
            padding: const EdgeInsets.only(bottom: 10),
            child: Material(
              color: isCurrent
                  ? AppTheme.primary.withValues(alpha: 0.12)
                  : Colors.white,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(14),
                side: BorderSide(
                  color: isCurrent ? AppTheme.primary : Colors.grey.shade300,
                  width: isCurrent ? 1.8 : 1,
                ),
              ),
              child: ListTile(
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(14),
                ),
                onTap: isCurrent
                    ? null
                    : () => widget.appState.switchShop(shop),
                leading: CircleAvatar(
                  backgroundColor:
                      isCurrent ? AppTheme.primary : Colors.grey.shade200,
                  foregroundColor: isCurrent ? Colors.white : Colors.black87,
                  child: Icon(
                    isCurrent ? Icons.check_rounded : Icons.storefront,
                    size: 20,
                  ),
                ),
                title: Text(
                  shop.name,
                  style: TextStyle(
                    fontWeight: isCurrent ? FontWeight.w800 : FontWeight.w600,
                    color: isCurrent ? AppTheme.primary : Colors.black87,
                  ),
                ),
                subtitle: Text('${shop.code} · ${shop.role.toUpperCase()}'),
                trailing: isCurrent
                    ? Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 10,
                          vertical: 5,
                        ),
                        decoration: BoxDecoration(
                          color: AppTheme.primary,
                          borderRadius: BorderRadius.circular(20),
                        ),
                        child: const Text(
                          'ACTIVE',
                          style: TextStyle(
                            color: Colors.white,
                            fontSize: 11,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      )
                    : OutlinedButton(
                        style: OutlinedButton.styleFrom(
                          minimumSize: const Size(76, 34),
                          padding: const EdgeInsets.symmetric(horizontal: 12),
                        ),
                        onPressed: () => widget.appState.switchShop(shop),
                        child: const Text('Use'),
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
        if (active == null)
          Text(
            'Create or select a shop to view and manage members.',
            style: TextStyle(color: Colors.grey.shade600),
          )
        else if (widget.appState.isDemoMode)
          Text(
            'Demo mode uses local sample shops. Sign in with your mobile number to manage real members.',
            style: TextStyle(color: Colors.grey.shade700, fontSize: 13),
          )
        else if (!AppConfig.isApiConfigured)
          Text(
            AppStrings.missingApiUrlError,
            style: TextStyle(color: Colors.grey.shade700, fontSize: 13),
          )
        else if (!widget.appState.isOnline)
          Text(
            'Connect online to view shop members.',
            style: TextStyle(color: Colors.grey.shade600),
          )
        else if (_loadingMembers)
          const Padding(
            padding: EdgeInsets.symmetric(vertical: 12),
            child: Center(child: CircularProgressIndicator()),
          )
        else if (_memberError != null)
          Text(_memberError!, style: const TextStyle(color: AppTheme.danger))
        else if (_members.isEmpty)
          Text(
            'No members found for this shop yet.',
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

class _AddMemberDialog extends StatefulWidget {
  const _AddMemberDialog({required this.shopName});
  final String shopName;

  @override
  State<_AddMemberDialog> createState() => _AddMemberDialogState();
}

class _AddMemberDialogState extends State<_AddMemberDialog> {
  final _formKey = GlobalKey<FormState>();
  final _phoneCtrl = TextEditingController();
  final _nameCtrl = TextEditingController();
  String _role = 'worker';

  @override
  void dispose() {
    _phoneCtrl.dispose();
    _nameCtrl.dispose();
    super.dispose();
  }

  void _submit() {
    if (!(_formKey.currentState?.validate() ?? false)) return;
    final normalized = normalizePhoneToE164(_phoneCtrl.text);
    if (normalized == null) return;
    Navigator.pop(context, (
      phone: normalized,
      role: _role,
      displayName: _nameCtrl.text.trim().isEmpty ? null : _nameCtrl.text.trim(),
    ));
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: Text('Add Member to ${widget.shopName}'),
      content: Form(
        key: _formKey,
        autovalidateMode: AutovalidateMode.onUserInteraction,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const LockedCountryField(isDense: true),
              const SizedBox(height: 10),
              PhoneInputField(
                controller: _phoneCtrl,
                required: true,
                autofocus: true,
              ),
              const SizedBox(height: 10),
              TextFormField(
                controller: _nameCtrl,
                maxLength: AppLimits.displayNameMax,
                textInputAction: TextInputAction.done,
                onFieldSubmitted: (_) => _submit(),
                decoration: const InputDecoration(
                  labelText: 'Name (optional)',
                  counterText: '',
                ),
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
          child: const Text('Add'),
        ),
      ],
    );
  }
}
