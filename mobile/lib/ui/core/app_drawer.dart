import 'package:flutter/material.dart';

import '../../data/repositories/app_state.dart';
import 'app_theme.dart';

enum AppSection {
  home('Home', Icons.home_outlined),
  sale('Counter Sale', Icons.point_of_sale_outlined),
  items('Items & Prices', Icons.inventory_2_outlined),
  orders('Orders / History', Icons.receipt_long_outlined),
  purchases('Purchases (Stock In)', Icons.add_shopping_cart_outlined),
  audit('Stock Audit', Icons.fact_check_outlined),
  customers('Customers & Ledger', Icons.people_outline),
  reports('Reports', Icons.bar_chart_outlined),
  shops('Shops & Users', Icons.storefront_outlined),
  sync('Sync & Settings', Icons.sync_outlined);

  const AppSection(this.label, this.icon);
  final String label;
  final IconData icon;
}

class AppDrawer extends StatelessWidget {
  const AppDrawer({
    super.key,
    required this.appState,
    required this.current,
    required this.onSelect,
  });

  final AppState appState;
  final AppSection current;
  final ValueChanged<AppSection> onSelect;

  void _openShopSwitcher(BuildContext context) {
    showModalBottomSheet<void>(
      context: context,
      showDragHandle: true,
      builder: (ctx) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 4, 16, 16),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text(
                'Switch Shop',
                style: TextStyle(fontSize: 18, fontWeight: FontWeight.w700),
              ),
              const SizedBox(height: 12),
              ...appState.shops.map((shop) {
                final selected = shop.id == appState.activeShop?.id;
                return ListTile(
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(12),
                  ),
                  selected: selected,
                  selectedTileColor: AppTheme.primary.withValues(alpha: 0.08),
                  leading: CircleAvatar(
                    backgroundColor: selected
                        ? AppTheme.primary
                        : Colors.grey.shade200,
                    foregroundColor: selected ? Colors.white : Colors.black87,
                    child: Text(
                      shop.code.isEmpty
                          ? 'S'
                          : shop.code.substring(0, shop.code.length.clamp(0, 2)),
                      style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 12),
                    ),
                  ),
                  title: Text(
                    shop.name,
                    style: const TextStyle(fontWeight: FontWeight.w600),
                  ),
                  subtitle: Text('${shop.code} · ${shop.role.toUpperCase()}'),
                  trailing: selected
                      ? const Icon(Icons.check_circle, color: AppTheme.primary)
                      : null,
                  onTap: () async {
                    await appState.switchShop(shop);
                    if (ctx.mounted) Navigator.pop(ctx);
                    if (context.mounted) Navigator.pop(context);
                  },
                );
              }),
              const Divider(height: 20),
              SizedBox(
                width: double.infinity,
                child: OutlinedButton.icon(
                  icon: const Icon(Icons.add_business_outlined),
                  label: const Text('Manage / Create Shops'),
                  onPressed: () {
                    Navigator.pop(ctx);
                    Navigator.pop(context);
                    onSelect(AppSection.shops);
                  },
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final shop = appState.activeShop;
    final onlineColor = appState.isDemoMode
        ? AppTheme.warning
        : (appState.isOnline ? Colors.lightGreenAccent : Colors.orangeAccent);
    final statusLabel = appState.isDemoMode
        ? 'Demo Offline'
        : (appState.isOnline ? 'Online' : 'Offline');

    return Drawer(
      child: Column(
        children: [
          Container(
            width: double.infinity,
            padding: EdgeInsets.fromLTRB(
              16,
              MediaQuery.of(context).padding.top + 16,
              16,
              16,
            ),
            color: AppTheme.primary,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Container(
                      width: 8,
                      height: 8,
                      decoration: BoxDecoration(
                        color: onlineColor,
                        shape: BoxShape.circle,
                      ),
                    ),
                    const SizedBox(width: 6),
                    Text(
                      statusLabel,
                      style: const TextStyle(color: Colors.white70, fontSize: 12),
                    ),
                    const Spacer(),
                    if (appState.pendingSyncCount > 0)
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 8,
                          vertical: 2,
                        ),
                        decoration: BoxDecoration(
                          color: Colors.amber.shade700,
                          borderRadius: BorderRadius.circular(12),
                        ),
                        child: Text(
                          '${appState.pendingSyncCount} pending',
                          style: const TextStyle(
                            color: Colors.white,
                            fontSize: 11,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ),
                  ],
                ),
                const SizedBox(height: 12),
                InkWell(
                  onTap: () => _openShopSwitcher(context),
                  borderRadius: BorderRadius.circular(10),
                  child: Container(
                    padding: const EdgeInsets.all(10),
                    decoration: BoxDecoration(
                      color: Colors.white.withValues(alpha: 0.14),
                      borderRadius: BorderRadius.circular(10),
                    ),
                    child: Row(
                      children: [
                        const Icon(Icons.storefront, color: Colors.white),
                        const SizedBox(width: 10),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                shop?.name ?? 'Select Shop',
                                style: const TextStyle(
                                  color: Colors.white,
                                  fontSize: 15,
                                  fontWeight: FontWeight.w700,
                                ),
                                overflow: TextOverflow.ellipsis,
                              ),
                              Text(
                                shop != null
                                    ? '${shop.code} · ${shop.role.toUpperCase()} · Tap to switch'
                                    : 'No shop selected',
                                style: const TextStyle(
                                  color: Colors.white70,
                                  fontSize: 11,
                                ),
                              ),
                            ],
                          ),
                        ),
                        const Icon(Icons.unfold_more, color: Colors.white),
                      ],
                    ),
                  ),
                ),
              ],
            ),
          ),
          Expanded(
            child: ListView(
              padding: const EdgeInsets.symmetric(vertical: 8),
              children: AppSection.values.map((section) {
                final selected = section == current;
                return Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 1),
                  child: ListTile(
                    dense: true,
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(10),
                    ),
                    selected: selected,
                    selectedTileColor: AppTheme.primary.withValues(alpha: 0.1),
                    leading: Icon(
                      section.icon,
                      color: selected ? AppTheme.primary : Colors.black87,
                    ),
                    title: Text(
                      section.label,
                      style: TextStyle(
                        fontWeight:
                            selected ? FontWeight.w700 : FontWeight.w500,
                        color: selected ? AppTheme.primary : Colors.black87,
                      ),
                    ),
                    onTap: () {
                      Navigator.pop(context);
                      onSelect(section);
                    },
                  ),
                );
              }).toList(),
            ),
          ),
          const Divider(height: 1),
          ListTile(
            dense: true,
            leading: const Icon(Icons.logout, color: AppTheme.danger),
            title: Text(
              appState.isDemoMode ? 'Exit Demo Mode' : 'Sign Out',
              style: const TextStyle(color: AppTheme.danger),
            ),
            subtitle: appState.userEmail != null
                ? Text(
                    appState.userEmail!,
                    style: const TextStyle(fontSize: 11),
                    overflow: TextOverflow.ellipsis,
                  )
                : null,
            onTap: () async {
              Navigator.pop(context);
              await appState.signOut();
            },
          ),
        ],
      ),
    );
  }
}
