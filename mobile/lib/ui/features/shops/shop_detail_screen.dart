import 'package:flutter/material.dart';

import '../../../core/app_config.dart';
import '../../../core/app_constants.dart';
import '../../../core/country_codes.dart';
import '../../../data/repositories/app_state.dart';
import '../../../domain/models/shop_models.dart';
import '../../core/app_theme.dart';
import '../../core/phone_input_field.dart';

class ShopDetailScreen extends StatefulWidget {
  const ShopDetailScreen({
    super.key,
    required this.appState,
    required this.shop,
  });

  final AppState appState;
  final Shop shop;

  @override
  State<ShopDetailScreen> createState() => _ShopDetailScreenState();
}

class _ShopDetailScreenState extends State<ShopDetailScreen> {
  final _formKey = GlobalKey<FormState>();
  late Shop _shop;
  late final TextEditingController _nameCtrl;
  late final TextEditingController _phoneCtrl;
  late final TextEditingController _addrCtrl;

  bool _saving = false;
  bool _deleting = false;
  List<ShopMember> _members = [];
  String? _memberError;
  bool _loadingMembers = false;

  @override
  void initState() {
    super.initState();
    _shop = widget.shop;
    _nameCtrl = TextEditingController(text: _shop.name);
    _phoneCtrl = TextEditingController(
      text: extractNationalPhoneDigits(_shop.phone),
    );
    _addrCtrl = TextEditingController(text: _shop.address ?? '');
    _loadMembers();
  }

  @override
  void dispose() {
    _nameCtrl.dispose();
    _phoneCtrl.dispose();
    _addrCtrl.dispose();
    super.dispose();
  }

  Future<void> _loadMembers() async {
    if (widget.appState.isDemoMode ||
        !AppConfig.isApiConfigured ||
        !widget.appState.isOnline) {
      setState(() {
        _members = [];
        _memberError = null;
        _loadingMembers = false;
      });
      return;
    }
    setState(() {
      _loadingMembers = true;
      _memberError = null;
    });
    try {
      final list = await widget.appState.apiClient.fetchMembers(_shop.id);
      if (!mounted) return;
      setState(() {
        _members = list;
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

  Future<void> _saveShop() async {
    if (!_shop.isOwner || !(_formKey.currentState?.validate() ?? false)) return;
    final rawPhone = _phoneCtrl.text.trim();
    final phone = rawPhone.isEmpty ? null : normalizePhoneToE164(rawPhone);
    final address =
        _addrCtrl.text.trim().isEmpty ? null : _addrCtrl.text.trim();

    setState(() => _saving = true);
    try {
      final updated = await widget.appState.updateShop(
        shop: _shop,
        name: _nameCtrl.text.trim(),
        phone: phone,
        address: address,
      );
      if (!mounted) return;
      setState(() => _shop = updated);
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Shop updated.')),
      );
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Failed to update shop: $e')),
      );
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  Future<void> _addStaff() async {
    final res = await showDialog<({String phone, String? displayName})>(
      context: context,
      builder: (_) => _AddStaffDialog(shopName: _shop.name),
    );
    if (res == null || !mounted) return;

    try {
      await widget.appState.apiClient.addMember(
        shopId: _shop.id,
        phone: res.phone,
        displayName: res.displayName,
      );
      await _loadMembers();
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Staff member added as Worker.')),
        );
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Failed to add staff: $e')),
        );
      }
    }
  }

  Future<void> _removeStaff(ShopMember member) async {
    final label = member.displayName ?? member.email ?? member.userId;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Remove Staff?'),
        content: Text('Remove $label from ${_shop.name}?'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            style: FilledButton.styleFrom(backgroundColor: AppTheme.danger),
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Remove'),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;

    try {
      await widget.appState.apiClient.removeMember(
        shopId: _shop.id,
        memberId: member.id,
      );
      await _loadMembers();
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('$label removed.')),
        );
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Failed to remove staff: $e')),
        );
      }
    }
  }

  Future<void> _deleteShop() async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Delete Shop?'),
        content: Text(
          'Delete "${_shop.name}" (${_shop.code})? It will be removed from active shops while keeping past records safe.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            style: FilledButton.styleFrom(backgroundColor: AppTheme.danger),
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Delete Shop'),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;

    setState(() => _deleting = true);
    try {
      await widget.appState.deleteShop(_shop.id);
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('"${_shop.name}" deleted.')),
      );
      Navigator.pop(context);
    } catch (e) {
      if (!mounted) return;
      setState(() => _deleting = false);
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Failed to delete shop: $e')),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final isOwner = _shop.isOwner;
    final canManageRemote =
        isOwner && !widget.appState.isDemoMode && AppConfig.isApiConfigured;

    return Scaffold(
      appBar: AppBar(title: Text(_shop.name)),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          const Text(
            'Shop Details',
            style: TextStyle(fontSize: 16, fontWeight: FontWeight.w700),
          ),
          const SizedBox(height: 10),
          Form(
            key: _formKey,
            autovalidateMode: AutovalidateMode.onUserInteraction,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                TextFormField(
                  controller: _nameCtrl,
                  enabled: isOwner && !_saving,
                  maxLength: AppLimits.shopNameMax,
                  decoration: const InputDecoration(
                    labelText: 'Shop Name *',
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
                InputDecorator(
                  decoration: const InputDecoration(labelText: 'Short Code'),
                  child: Text(
                    _shop.code,
                    style: const TextStyle(fontWeight: FontWeight.w600),
                  ),
                ),
                const SizedBox(height: 10),
                if (isOwner)
                  PhoneInputField(
                    controller: _phoneCtrl,
                    labelText: 'Phone (optional)',
                  )
                else
                  InputDecorator(
                    decoration: const InputDecoration(labelText: 'Phone'),
                    child: Text(_shop.phone ?? 'Not set'),
                  ),
                const SizedBox(height: 10),
                TextFormField(
                  controller: _addrCtrl,
                  enabled: isOwner && !_saving,
                  maxLength: AppLimits.addressMax,
                  maxLines: 2,
                  decoration: const InputDecoration(
                    labelText: 'Address (optional)',
                    counterText: '',
                  ),
                ),
                if (isOwner) ...[
                  const SizedBox(height: 14),
                  FilledButton(
                    onPressed: _saving ? null : _saveShop,
                    child: Text(_saving ? 'Saving...' : 'Save Changes'),
                  ),
                ] else ...[
                  const SizedBox(height: 8),
                  Text(
                    'Only the shop owner can edit details, manage staff, or delete this shop.',
                    style: TextStyle(color: Colors.grey.shade700, fontSize: 12),
                  ),
                ],
              ],
            ),
          ),
          const Divider(height: 32),
          Row(
            children: [
              const Text(
                'Staff',
                style: TextStyle(fontSize: 16, fontWeight: FontWeight.w700),
              ),
              const Spacer(),
              if (canManageRemote)
                TextButton.icon(
                  icon: const Icon(Icons.person_add_alt_1),
                  label: const Text('Add Staff'),
                  onPressed: _addStaff,
                ),
            ],
          ),
          const SizedBox(height: 6),
          if (widget.appState.isDemoMode)
            Text(
              'Demo mode uses local sample shops. Sign in with your mobile number to manage real staff.',
              style: TextStyle(color: Colors.grey.shade700, fontSize: 13),
            )
          else if (!AppConfig.isApiConfigured)
            Text(
              AppStrings.missingApiUrlError,
              style: TextStyle(color: Colors.grey.shade700, fontSize: 13),
            )
          else if (!widget.appState.isOnline)
            Text(
              'Connect online to view and manage staff.',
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
              'No staff found yet.',
              style: TextStyle(color: Colors.grey.shade600),
            )
          else
            ..._members.map(
              (m) {
                final isMemberOwner = m.role == 'owner';
                return Padding(
                  padding: const EdgeInsets.only(bottom: 8),
                  child: Card(
                    child: ListTile(
                      leading: CircleAvatar(
                        backgroundColor: isMemberOwner
                            ? AppTheme.primary.withValues(alpha: 0.14)
                            : Colors.grey.shade200,
                        foregroundColor:
                            isMemberOwner ? AppTheme.primary : Colors.black87,
                        child: Icon(
                          isMemberOwner ? Icons.shield_outlined : Icons.person,
                          size: 20,
                        ),
                      ),
                      title: Text(
                        m.displayName ?? m.email ?? m.userId,
                        style: const TextStyle(fontWeight: FontWeight.w600),
                      ),
                      subtitle: Text(m.role.toUpperCase()),
                      trailing: (canManageRemote && !isMemberOwner)
                          ? IconButton(
                              tooltip: 'Remove staff',
                              icon: const Icon(
                                Icons.person_remove_outlined,
                                color: AppTheme.danger,
                              ),
                              onPressed: () => _removeStaff(m),
                            )
                          : Chip(label: Text(m.role.toUpperCase())),
                    ),
                  ),
                );
              },
            ),
          if (isOwner) ...[
            const Divider(height: 36),
            OutlinedButton.icon(
              style: OutlinedButton.styleFrom(
                foregroundColor: AppTheme.danger,
                side: const BorderSide(color: AppTheme.danger),
                minimumSize: const Size.fromHeight(48),
              ),
              icon: _deleting
                  ? const SizedBox(
                      height: 18,
                      width: 18,
                      child: CircularProgressIndicator(
                        strokeWidth: 2,
                        color: AppTheme.danger,
                      ),
                    )
                  : const Icon(Icons.delete_outline),
              label: Text(_deleting ? 'Deleting...' : 'Delete Shop'),
              onPressed: _deleting ? null : _deleteShop,
            ),
          ],
        ],
      ),
    );
  }
}

class _AddStaffDialog extends StatefulWidget {
  const _AddStaffDialog({required this.shopName});
  final String shopName;

  @override
  State<_AddStaffDialog> createState() => _AddStaffDialogState();
}

class _AddStaffDialogState extends State<_AddStaffDialog> {
  final _formKey = GlobalKey<FormState>();
  final _phoneCtrl = TextEditingController();
  final _nameCtrl = TextEditingController();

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
      displayName: _nameCtrl.text.trim().isEmpty ? null : _nameCtrl.text.trim(),
    ));
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: Text('Add Staff to ${widget.shopName}'),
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
                  helperText: 'Added staff are always assigned the Worker role.',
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
          child: const Text('Add Worker'),
        ),
      ],
    );
  }
}
