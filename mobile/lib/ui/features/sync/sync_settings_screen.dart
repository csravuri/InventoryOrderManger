import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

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
    if (shop == null) {
      if (_queue.isNotEmpty) {
        setState(() => _queue = []);
      }
      return;
    }
    final items = await widget.appState.repository.getQueueItems(shop.id);
    if (!mounted) return;
    setState(() => _queue = items);
  }

  @override
  Widget build(BuildContext context) {
    final state = widget.appState;
    final activeShop = state.activeShop;
    final syncLabel = activeShop == null ? 'Check for Shops' : 'Sync Now';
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
                if (state.userPhone != null)
                  Text('Account: ${state.userPhone}'),
                Text('Shop: ${activeShop?.name ?? 'None yet'}'),
                Text('Pending changes: ${state.pendingSyncCount}'),
                Text('Last synced: ${state.lastSyncTime ?? 'Never'}'),
                if (activeShop == null) ...[
                  const SizedBox(height: 8),
                  Text(
                    'No shop is active yet. Create a shop or check for shops shared with your number.',
                    style: TextStyle(fontSize: 12, color: Colors.grey.shade700),
                  ),
                ],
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
                  label: Text(state.isSyncing ? 'Syncing...' : syncLabel),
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
        if (activeShop == null)
          Text(
            'Create or select a shop to view its sync queue.',
            style: TextStyle(color: Colors.grey.shade600),
          )
        else if (_queue.isEmpty)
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
        if (kDebugMode) ...[
          const SizedBox(height: 18),
          _DebugDiagnosticsCard(appState: state),
        ],
      ],
    );
  }
}

class _DebugDiagnosticsCard extends StatelessWidget {
  const _DebugDiagnosticsCard({required this.appState});

  final AppState appState;

  String get _apiHost {
    if (!AppConfig.isApiConfigured) return 'Not set';
    final host = Uri.tryParse(AppConfig.normalizedApiBaseUrl)?.host;
    return (host == null || host.isEmpty) ? 'Invalid' : host;
  }

  List<MapEntry<String, String>> get _entries => [
        MapEntry('Device ID', appState.deviceId.isEmpty ? 'Not assigned' : appState.deviceId),
        MapEntry('Active shop ID', appState.activeShop?.id ?? 'None'),
        MapEntry('Supabase configured', AppConfig.isSupabaseConfigured ? 'Yes' : 'No'),
        MapEntry('API configured', AppConfig.isApiConfigured ? 'Yes' : 'No'),
        MapEntry('API host', _apiHost),
      ];

  Future<void> _copyDiagnostics(BuildContext context) async {
    final text = _entries.map((e) => '${e.key}: ${e.value}').join('\n');
    await Clipboard.setData(ClipboardData(text: text));
    if (context.mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Diagnostics copied.')),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    return Card(
      child: ExpansionTile(
        leading: const Icon(Icons.bug_report_outlined),
        title: const Text(
          'Troubleshooting (Debug)',
          style: TextStyle(fontSize: 14, fontWeight: FontWeight.w700),
        ),
        childrenPadding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
        expandedCrossAxisAlignment: CrossAxisAlignment.start,
        children: [
          ..._entries.map(
            (e) => Padding(
              padding: const EdgeInsets.only(bottom: 4),
              child: SelectableText(
                '${e.key}: ${e.value}',
                style: TextStyle(fontSize: 12, color: Colors.grey.shade800),
              ),
            ),
          ),
          const SizedBox(height: 8),
          OutlinedButton.icon(
            icon: const Icon(Icons.copy, size: 16),
            label: const Text('Copy Details'),
            onPressed: () => _copyDiagnostics(context),
          ),
        ],
      ),
    );
  }
}
