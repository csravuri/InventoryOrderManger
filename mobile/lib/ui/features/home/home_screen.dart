import 'package:flutter/material.dart';

import '../../../core/formatters.dart';
import '../../../data/repositories/app_state.dart';
import '../../../domain/models/transaction_models.dart';
import '../../core/app_drawer.dart';
import '../../core/app_theme.dart';

class HomeScreen extends StatefulWidget {
  const HomeScreen({
    super.key,
    required this.appState,
    required this.onNavigate,
  });

  final AppState appState;
  final ValueChanged<AppSection> onNavigate;

  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> {
  ReportSummary? _today;
  int _itemCount = 0;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void didUpdateWidget(covariant HomeScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    _load();
  }

  Future<void> _load() async {
    final shop = widget.appState.activeShop;
    if (shop == null) return;
    final now = DateTime.now();
    final startOfDay = DateTime(now.year, now.month, now.day);
    final summary = await widget.appState.repository.getReportSummary(
      shopId: shop.id,
      from: startOfDay,
      to: now,
    );
    final items = await widget.appState.repository.getItemSummaries(shop.id);
    if (!mounted) return;
    setState(() {
      _today = summary;
      _itemCount = items.length;
    });
  }

  @override
  Widget build(BuildContext context) {
    final shop = widget.appState.activeShop;
    final summary = _today;

    return RefreshIndicator(
      onRefresh: () async {
        await widget.appState.syncNow();
        await _load();
      },
      child: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          if (shop != null) ...[
            Card(
              color: AppTheme.primary.withValues(alpha: 0.08),
              child: Padding(
                padding: const EdgeInsets.all(14),
                child: Row(
                  children: [
                    const Icon(Icons.storefront, color: AppTheme.primary, size: 28),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            shop.name,
                            style: const TextStyle(
                              fontWeight: FontWeight.w800,
                              fontSize: 16,
                            ),
                          ),
                          Text(
                            '$_itemCount active items · ${shop.role.toUpperCase()}',
                            style: TextStyle(color: Colors.grey.shade700, fontSize: 12),
                          ),
                        ],
                      ),
                    ),
                    TextButton(
                      onPressed: () => Scaffold.of(context).openDrawer(),
                      child: const Text('Switch'),
                    ),
                  ],
                ),
              ),
            ),
            const SizedBox(height: 16),
          ],
          const Text(
            "Today's Snapshot",
            style: TextStyle(fontSize: 15, fontWeight: FontWeight.w700),
          ),
          const SizedBox(height: 10),
          GridView.count(
            crossAxisCount: 2,
            shrinkWrap: true,
            physics: const NeverScrollableScrollPhysics(),
            mainAxisSpacing: 10,
            crossAxisSpacing: 10,
            childAspectRatio: 1.55,
            children: [
              _StatCard(
                label: 'Net Sales Today',
                value: formatInr(summary?.netSalesPaise ?? 0),
                sub: '${summary?.salesCount ?? 0} bill(s)',
                color: AppTheme.primary,
              ),
              _StatCard(
                label: 'Collected Today',
                value: formatInr(summary?.totalCollectedPaise ?? 0),
                sub: 'Cash & payments',
                color: AppTheme.success,
              ),
              _StatCard(
                label: 'Customer Due',
                value: formatInr(summary?.totalOutstandingPaise ?? 0),
                sub: 'Advance: ${formatInr(summary?.totalAdvancePaise ?? 0)}',
                color: AppTheme.warning,
              ),
              _StatCard(
                label: 'Negative Stock',
                value: '${summary?.negativeStockCount ?? 0}',
                sub: widget.appState.pendingSyncCount > 0
                    ? '${widget.appState.pendingSyncCount} unsynced'
                    : 'All synced',
                color: (summary?.negativeStockCount ?? 0) > 0
                    ? AppTheme.danger
                    : Colors.grey.shade700,
              ),
            ],
          ),
          const SizedBox(height: 20),
          const Text(
            'Quick Actions',
            style: TextStyle(fontSize: 15, fontWeight: FontWeight.w700),
          ),
          const SizedBox(height: 10),
          FilledButton.icon(
            icon: const Icon(Icons.point_of_sale),
            label: const Text('New Counter Sale'),
            onPressed: () => widget.onNavigate(AppSection.sale),
          ),
          const SizedBox(height: 10),
          Row(
            children: [
              Expanded(
                child: OutlinedButton.icon(
                  icon: const Icon(Icons.inventory_2_outlined),
                  label: const Text('Items & Prices'),
                  style: OutlinedButton.styleFrom(minimumSize: const Size.fromHeight(48)),
                  onPressed: () => widget.onNavigate(AppSection.items),
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: OutlinedButton.icon(
                  icon: const Icon(Icons.add_shopping_cart_outlined),
                  label: const Text('Receive Stock'),
                  style: OutlinedButton.styleFrom(minimumSize: const Size.fromHeight(48)),
                  onPressed: () => widget.onNavigate(AppSection.purchases),
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          Row(
            children: [
              Expanded(
                child: OutlinedButton.icon(
                  icon: const Icon(Icons.people_outline),
                  label: const Text('Customers'),
                  style: OutlinedButton.styleFrom(minimumSize: const Size.fromHeight(48)),
                  onPressed: () => widget.onNavigate(AppSection.customers),
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: OutlinedButton.icon(
                  icon: const Icon(Icons.fact_check_outlined),
                  label: const Text('Stock Audit'),
                  style: OutlinedButton.styleFrom(minimumSize: const Size.fromHeight(48)),
                  onPressed: () => widget.onNavigate(AppSection.audit),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _StatCard extends StatelessWidget {
  const _StatCard({
    required this.label,
    required this.value,
    required this.sub,
    required this.color,
  });

  final String label;
  final String value;
  final String sub;
  final Color color;

  @override
  Widget build(BuildContext context) {
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Text(
              label,
              style: TextStyle(fontSize: 12, color: Colors.grey.shade700),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
            const SizedBox(height: 4),
            Text(
              value,
              style: TextStyle(
                fontSize: 20,
                fontWeight: FontWeight.w800,
                color: color,
              ),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
            const SizedBox(height: 2),
            Text(
              sub,
              style: TextStyle(fontSize: 11, color: Colors.grey.shade600),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
          ],
        ),
      ),
    );
  }
}
