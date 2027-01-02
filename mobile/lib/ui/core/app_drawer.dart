import 'package:flutter/material.dart';

import '../../core/app_constants.dart';
import '../../data/repositories/app_state.dart';
import 'app_theme.dart';

enum AppSection {
  home('Home', Icons.home_outlined, requiresShop: false),
  sale('Counter Sale', Icons.point_of_sale_outlined),
  items('Items & Prices', Icons.inventory_2_outlined),
  orders('Orders / History', Icons.receipt_long_outlined),
  purchases('Purchases (Stock In)', Icons.add_shopping_cart_outlined),
  audit('Stock Audit', Icons.fact_check_outlined),
  customers('Customers & Ledger', Icons.people_outline),
  reports('Reports', Icons.bar_chart_outlined),
  shops('Shops & Users', Icons.storefront_outlined, requiresShop: false),
  sync('Sync & Settings', Icons.sync_outlined, requiresShop: false);

  const AppSection(this.label, this.icon, {this.requiresShop = true});
  final String label;
  final IconData icon;
  final bool requiresShop;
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
              if (appState.shops.isEmpty)
                Padding(
                  padding: const EdgeInsets.only(bottom: 8),
                  child: Text(
                    'No shops yet. Create your first shop to get started.',
                    style: TextStyle(color: Colors.grey.shade700, fontSize: 13),
                  ),
                ),
              ...appState.shops.map((shop) {
                final selected = shop.id == appState.activeShop?.id;
                return Padding(
                  padding: const EdgeInsets.only(bottom: 6),
                  child: Material(
                    color: selected
                        ? AppTheme.primary.withValues(alpha: 0.14)
                        : Colors.white,
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(12),
                      side: BorderSide(
                        color: selected
                            ? AppTheme.primary
                            : Colors.grey.shade300,
                        width: selected ? 1.5 : 1,
                      ),
                    ),
                    child: ListTile(
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(12),
                      ),
                      leading: CircleAvatar(
                        backgroundColor: selected
                            ? AppTheme.primary
                            : Colors.grey.shade200,
                        foregroundColor:
                            selected ? Colors.white : Colors.black87,
                        child: Text(
                          shop.code.isEmpty
                              ? 'S'
                              : shop.code
                                  .substring(0, shop.code.length.clamp(0, 2)),
                          style: const TextStyle(
                            fontWeight: FontWeight.bold,
                            fontSize: 12,
                          ),
                        ),
                      ),
                      title: Text(
                        shop.name,
                        style: TextStyle(
                          fontWeight:
                              selected ? FontWeight.w800 : FontWeight.w600,
                          color: selected ? AppTheme.primary : Colors.black87,
                        ),
                      ),
                      subtitle: Text('${shop.code} · ${shop.role.toUpperCase()}'),
                      trailing: selected
                          ? const Icon(
                              Icons.check_circle,
                              color: AppTheme.primary,
                            )
                          : null,
                      onTap: () {
                        Navigator.pop(ctx);
                        Navigator.pop(context);
                        Future.microtask(() => appState.switchShop(shop));
                      },
                    ),
                  ),
                );
              }),
              const Divider(height: 20),
              SizedBox(
                width: double.infinity,
                child: OutlinedButton.icon(
                  icon: const Icon(Icons.add_business_outlined),
                  label: Text(
                    appState.shops.isEmpty
                        ? 'Create First Shop'
                        : 'Manage / Create Shops',
                  ),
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
                                shop?.name ?? 'No Shop Yet',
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
                                    : 'Tap to create your first shop',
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
              children: [
                if (shop == null)
                  Padding(
                    padding: const EdgeInsets.fromLTRB(16, 4, 16, 8),
                    child: Text(
                      AppStrings.createShopFirstHint,
                      style: TextStyle(
                        fontSize: 12,
                        color: Colors.grey.shade700,
                      ),
                    ),
                  ),
                ...AppSection.values.map((section) {
                  final selected = section == current;
                  final locked = shop == null && section.requiresShop;
                  final itemColor = locked
                      ? Colors.grey.shade400
                      : (selected ? AppTheme.primary : Colors.black87);
                  return Padding(
                    padding:
                        const EdgeInsets.symmetric(horizontal: 8, vertical: 1),
                    child: ListTile(
                      dense: true,
                      enabled: !locked,
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(10),
                      ),
                      selected: selected,
                      selectedTileColor:
                          AppTheme.primary.withValues(alpha: 0.1),
                      leading: Icon(section.icon, color: itemColor),
                      title: Text(
                        section.label,
                        style: TextStyle(
                          fontWeight:
                              selected ? FontWeight.w700 : FontWeight.w500,
                          color: itemColor,
                        ),
                      ),
                      onTap: locked
                          ? null
                          : () {
                              Navigator.pop(context);
                              onSelect(section);
                            },
                    ),
                  );
                }),
              ],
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
            subtitle: appState.userPhone != null
                ? Text(
                    appState.userPhone!,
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
