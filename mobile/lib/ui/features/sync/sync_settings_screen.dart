import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../../core/app_config.dart';
import '../../../core/error_log_service.dart';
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

  Future<void> _openErrorReportDialog() async {
    final state = widget.appState;
    final failedSummaries = _queue
        .where((q) => q.status == 'error')
        .map((q) => '${q.createdAt} | ${q.eventType} | retries=${q.retryCount} | ${q.lastError ?? 'error'}')
        .toList();

    final reportText = ErrorLogService.instance.buildReport(
      deviceId: state.deviceId,
      isOnline: state.isOnline,
      pendingSyncCount: state.pendingSyncCount,
      failedSyncSummaries: failedSummaries,
      activeShopId: state.activeShop?.id,
      activeShopCode: state.activeShop?.code,
      lastSyncTime: state.lastSyncTime,
      lastSyncMessage: state.lastSyncMessage,
    );

    await showDialog<void>(
      context: context,
      builder: (_) => _ErrorReportDialog(
        appState: state,
        reportText: reportText,
      ),
    );
    if (mounted) {
      setState(() {});
    }
  }

  @override
  Widget build(BuildContext context) {
    final state = widget.appState;
    final activeShop = state.activeShop;
    final syncLabel = activeShop == null ? 'Check for Shops' : 'Sync Now';
    final savedLogCount = ErrorLogService.instance.entries.length;
    final failedCount = _queue.where((q) => q.status == 'error').length;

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
        const SizedBox(height: 14),
        Card(
          child: Padding(
            padding: const EdgeInsets.all(14),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Row(
                  children: [
                    Icon(Icons.bug_report_outlined, color: AppTheme.primary),
                    SizedBox(width: 8),
                    Text(
                      'Send Error Report',
                      style: TextStyle(fontSize: 15, fontWeight: FontWeight.w700),
                    ),
                  ],
                ),
                const SizedBox(height: 6),
                Text(
                  'Logs stay on this phone and are never sent automatically. '
                  'Review and confirm before sharing ($savedLogCount log(s), $failedCount sync error(s)).',
                  style: TextStyle(fontSize: 12, color: Colors.grey.shade700),
                ),
                const SizedBox(height: 10),
                Row(
                  children: [
                    Expanded(
                      child: OutlinedButton.icon(
                        icon: const Icon(Icons.send_outlined, size: 18),
                        label: const Text('Review & Send'),
                        onPressed: _openErrorReportDialog,
                      ),
                    ),
                    if (savedLogCount > 0) ...[
                      const SizedBox(width: 8),
                      TextButton(
                        onPressed: () async {
                          await ErrorLogService.instance.clear();
                          if (mounted) setState(() {});
                        },
                        child: const Text('Clear'),
                      ),
                    ],
                  ],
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

class _ErrorReportDialog extends StatefulWidget {
  const _ErrorReportDialog({
    required this.appState,
    required this.reportText,
  });

  final AppState appState;
  final String reportText;

  @override
  State<_ErrorReportDialog> createState() => _ErrorReportDialogState();
}

class _ErrorReportDialogState extends State<_ErrorReportDialog> {
  final _noteCtrl = TextEditingController();
  bool _consent = false;
  bool _sending = false;
  String? _error;

  @override
  void dispose() {
    _noteCtrl.dispose();
    super.dispose();
  }

  Future<void> _copy() async {
    final note = _noteCtrl.text.trim();
    final full = note.isEmpty
        ? widget.reportText
        : 'User note: $note\n\n${widget.reportText}';
    await Clipboard.setData(ClipboardData(text: full));
    if (mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Error report copied to clipboard.')),
      );
    }
  }

  Future<void> _send() async {
    final state = widget.appState;
    if (state.isDemoMode || !AppConfig.isApiConfigured || !state.isOnline) {
      setState(() {
        _error = 'Connect online to send directly, or tap Copy to share manually.';
      });
      return;
    }

    setState(() {
      _sending = true;
      _error = null;
    });
    try {
      final reportId = await state.apiClient.submitErrorReport(
        shopId: state.activeShop?.id,
        deviceId: state.deviceId,
        appVersion: ErrorLogService.appVersion,
        platform: Platform.operatingSystem,
        note: _noteCtrl.text.trim().isEmpty ? null : _noteCtrl.text.trim(),
        reportText: widget.reportText,
      );
      if (!mounted) return;
      Navigator.pop(context);
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Error report sent (ref: ${reportId.substring(0, 8)}).')),
      );
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _error = 'Could not send report: $e';
      });
    } finally {
      if (mounted) setState(() => _sending = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: const Text('Send Error Report'),
      content: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text(
              'This shares app version, device ID, shop code, and sanitized sync/crash logs. Passwords, tokens, and phone numbers are removed.',
              style: TextStyle(fontSize: 12),
            ),
            const SizedBox(height: 10),
            TextField(
              controller: _noteCtrl,
              maxLines: 2,
              decoration: const InputDecoration(
                labelText: 'What were you doing? (optional)',
              ),
            ),
            const SizedBox(height: 10),
            ExpansionTile(
              tilePadding: EdgeInsets.zero,
              title: const Text(
                'Preview report',
                style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600),
              ),
              children: [
                Container(
                  width: double.infinity,
                  constraints: const BoxConstraints(maxHeight: 180),
                  padding: const EdgeInsets.all(8),
                  decoration: BoxDecoration(
                    color: Colors.grey.shade100,
                    borderRadius: BorderRadius.circular(8),
                  ),
                  child: SingleChildScrollView(
                    child: SelectableText(
                      widget.reportText,
                      style: const TextStyle(fontSize: 10, fontFamily: 'monospace'),
                    ),
                  ),
                ),
              ],
            ),
            CheckboxListTile(
              contentPadding: EdgeInsets.zero,
              controlAffinity: ListTileControlAffinity.leading,
              value: _consent,
              onChanged: (v) => setState(() => _consent = v ?? false),
              title: const Text(
                'I agree to send these diagnostic logs to help fix issues.',
                style: TextStyle(fontSize: 12),
              ),
            ),
            if (_error != null)
              Padding(
                padding: const EdgeInsets.only(top: 6),
                child: Text(
                  _error!,
                  style: const TextStyle(fontSize: 12, color: AppTheme.danger),
                ),
              ),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: _sending ? null : () => Navigator.pop(context),
          child: const Text('Cancel'),
        ),
        TextButton.icon(
          onPressed: _sending ? null : _copy,
          icon: const Icon(Icons.copy, size: 16),
          label: const Text('Copy'),
        ),
        FilledButton(
          onPressed: (!_consent || _sending) ? null : _send,
          child: Text(_sending ? 'Sending...' : 'Send Report'),
        ),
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
