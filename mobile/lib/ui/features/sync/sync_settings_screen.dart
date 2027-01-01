import 'package:flutter/material.dart';

import '../../../core/app_config.dart';
import '../../../data/repositories/app_state.dart';
import '../../../data/repositories/shop_repository.dart';
import '../../core/app_theme.dart';

class SyncSettingsScreen extends StatefulWidget {
  const SyncSettingsScreen({super.key, required this.appState});

  final AppState appState;

  @override
  State<SyncSettingsScreen> createState() => _SyncSettingsScreenState();
}

class _SyncSettingsScreenState extends State<SyncSettingsScreen> {
  List<SyncQueueItem> _queue = [];

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void didUpdateWidget(covariant SyncSettingsScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    _load();
  }

  Future<void> _load() async {
    final shop = widget.appState.activeShop;
    if (shop == null) return;
    final items = await widget.appState.repository.getQueueItems(shop.id);
    if (!mounted) return;
    setState(() => _queue = items);
  }

  @override
  Widget build(BuildContext context) {
    final state = widget.appState;
    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        Card(
          child: Padding(
            padding: const EdgeInsets.all(14),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  state.isDemoMode
                      ? 'Offline Demo Mode'
                      : (state.isOnline ? 'Connected' : 'Offline'),
                  style: TextStyle(
                    fontSize: 16,
                    fontWeight: FontWeight.w800,
                    color: state.isDemoMode
                        ? AppTheme.warning
                        : (state.isOnline ? AppTheme.success : AppTheme.danger),
                  ),
                ),
                const SizedBox(height: 6),
                Text('Shop: ${state.activeShop?.name ?? 'None'}'),
                Text('Device ID: ${state.deviceId}'),
                Text('Pending events: ${state.pendingSyncCount}'),
                Text('Last sync: ${state.lastSyncTime ?? 'Never'}'),
                Text('Supabase configured: ${AppConfig.isSupabaseConfigured ? 'Yes' : 'No'}'),
                Text('API configured: ${AppConfig.isApiConfigured ? 'Yes' : 'No'}'),
                if (state.lastSyncMessage != null) ...[
                  const SizedBox(height: 8),
                  Text(
                    state.lastSyncMessage!,
                    style: const TextStyle(fontSize: 12, color: Colors.black87),
                  ),
                ],
                const SizedBox(height: 12),
                FilledButton.icon(
                  icon: state.isSyncing
                      ? const SizedBox(
                          height: 18,
                          width: 18,
                          child: CircularProgressIndicator(
                            strokeWidth: 2,
                            color: Colors.white,
                          ),
                        )
                      : const Icon(Icons.sync),
                  label: Text(state.isSyncing ? 'Syncing...' : 'Sync Now'),
                  onPressed: state.isSyncing
                      ? null
                      : () async {
                          await state.syncNow();
                          await _load();
                        },
                ),
              ],
            ),
          ),
        ),
        const SizedBox(height: 18),
        const Text(
          'Sync Queue (Active Shop)',
          style: TextStyle(fontSize: 15, fontWeight: FontWeight.w700),
        ),
        const SizedBox(height: 8),
        if (_queue.isEmpty)
          Text('Queue is empty.', style: TextStyle(color: Colors.grey.shade600))
        else
          ..._queue.map(
            (q) => Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: Card(
                child: ListTile(
                  leading: Icon(
                    q.status == 'synced'
                        ? Icons.check_circle_outline
                        : (q.status == 'error'
                            ? Icons.error_outline
                            : Icons.schedule),
                    color: q.status == 'synced'
                        ? AppTheme.success
                        : (q.status == 'error'
                            ? AppTheme.danger
                            : AppTheme.warning),
                  ),
                  title: Text(q.eventType,
                      style: const TextStyle(fontWeight: FontWeight.w600)),
                  subtitle: Text(
                    '${q.createdAt}${q.lastError != null ? '\n${q.lastError}' : ''}',
                    style: const TextStyle(fontSize: 11),
                  ),
                  trailing: Text(q.status.toUpperCase(),
                      style: const TextStyle(fontSize: 11)),
                ),
              ),
            ),
          ),
      ],
    );
  }
}
