import 'package:flutter/material.dart';

import '../../../core/app_config.dart';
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
    final nameCtrl = TextEditingController();
    final codeCtrl = TextEditingController();
    final phoneCtrl = TextEditingController();
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Create New Shop'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            TextField(
              controller: nameCtrl,
              autofocus: true,
              decoration: const InputDecoration(labelText: 'Shop Name *'),
            ),
            const SizedBox(height: 10),
            TextField(
              controller: codeCtrl,
              textCapitalization: TextCapitalization.characters,
              decoration: const InputDecoration(
                labelText: 'Short Code * (e.g. MAIN, BR2)',
              ),
            ),
            const SizedBox(height: 10),
            TextField(
              controller: phoneCtrl,
              keyboardType: TextInputType.phone,
              decoration: const InputDecoration(labelText: 'Phone (optional)'),
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Create'),
          ),
        ],
      ),
    );
    final name = nameCtrl.text.trim();
    final code = codeCtrl.text.trim();
    final phone = phoneCtrl.text.trim();
    nameCtrl.dispose();
    codeCtrl.dispose();
    phoneCtrl.dispose();
    if (ok != true || name.isEmpty || code.isEmpty) return;

    try {
      await widget.appState.createShop(
        name: name,
        code: code,
        phone: phone.isEmpty ? null : phone,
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
    final emailCtrl = TextEditingController();
    var role = 'worker';
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setModal) => AlertDialog(
          title: Text('Add Member to ${shop.name}'),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              TextField(
                controller: emailCtrl,
                keyboardType: TextInputType.emailAddress,
                decoration: const InputDecoration(labelText: 'User Email *'),
              ),
              const SizedBox(height: 10),
              DropdownButtonFormField<String>(
                initialValue: role,
                decoration: const InputDecoration(labelText: 'Role'),
                items: const [
                  DropdownMenuItem(value: 'worker', child: Text('Worker')),
                  DropdownMenuItem(value: 'owner', child: Text('Owner')),
                ],
                onChanged: (v) => setModal(() => role = v ?? 'worker'),
              ),
            ],
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: const Text('Cancel'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(ctx, true),
              child: const Text('Add'),
            ),
          ],
        ),
      ),
    );
    final email = emailCtrl.text.trim();
    emailCtrl.dispose();
    if (ok != true || email.isEmpty) return;

    try {
      await widget.appState.apiClient.addMember(
        shopId: shop.id,
        email: email,
        role: role,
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
