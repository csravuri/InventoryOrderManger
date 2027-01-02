import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:shared_preferences/shared_preferences.dart';

/// Stores a bounded, sanitized ring buffer of errors & crashes strictly on the
/// device. Nothing is ever uploaded unless the user explicitly consents in the
/// "Send Error Report" dialog.
class ErrorLogService {
  ErrorLogService._();
  static final ErrorLogService instance = ErrorLogService._();

  static const _prefsKey = 'local_error_logs_v1';
  static const _maxEntries = 80;
  static const _maxEntryLength = 1500;
  static const appVersion = '2.0.0+6';

  List<String> _entries = [];
  bool _loaded = false;

  Future<void> init() async {
    if (_loaded) return;
    final prefs = await SharedPreferences.getInstance();
    final raw = prefs.getString(_prefsKey);
    if (raw != null && raw.isNotEmpty) {
      try {
        final decoded = jsonDecode(raw) as List<dynamic>;
        _entries = decoded.map((e) => e.toString()).toList();
      } catch (_) {
        _entries = [];
      }
    }
    _loaded = true;
  }

  List<String> get entries => List.unmodifiable(_entries);

  static String sanitize(String input) {
    var out = input;
    // Strip Bearer tokens and JWT-like strings.
    out = out.replaceAll(RegExp(r'Bearer\s+[A-Za-z0-9\-._~+/]+=*'), 'Bearer [REDACTED]');
    out = out.replaceAll(RegExp(r'eyJ[A-Za-z0-9_-]{10,}\.[A-Za-z0-9_-]{10,}\.[A-Za-z0-9_-]{10,}'), '[JWT_REDACTED]');
    // Mask explicit password/secret/token key-value pairs.
    out = out.replaceAll(
      RegExp(r'(password|passwd|secret|apikey|api_key|token)\s*[:=]\s*\S+', caseSensitive: false),
      r'$1=[REDACTED]',
    );
    // Mask 10+ digit phone numbers (keeps shop IDs/UUIDs readable? only standalone digit runs).
    out = out.replaceAll(RegExp(r'\+?\d{10,15}'), '[PHONE]');
    if (out.length > _maxEntryLength) {
      out = '${out.substring(0, _maxEntryLength)}...';
    }
    return out;
  }

  Future<void> record(String source, Object error, [StackTrace? stackTrace]) async {
    if (!_loaded) {
      await init();
    }
    final ts = DateTime.now().toUtc().toIso8601String();
    final stackSnippet = stackTrace == null
        ? ''
        : '\n${stackTrace.toString().split('\n').take(8).join('\n')}';
    final entry = sanitize('[$ts] [$source] $error$stackSnippet');
    _entries.add(entry);
    if (_entries.length > _maxEntries) {
      _entries.removeRange(0, _entries.length - _maxEntries);
    }
    final prefs = await SharedPreferences.getInstance();
    unawaited(prefs.setString(_prefsKey, jsonEncode(_entries)));
  }

  Future<void> clear() async {
    _entries.clear();
    final prefs = await SharedPreferences.getInstance();
    await prefs.remove(_prefsKey);
  }

  String buildReport({
    required String deviceId,
    required bool isOnline,
    required int pendingSyncCount,
    required List<String> failedSyncSummaries,
    String? activeShopId,
    String? activeShopCode,
    String? lastSyncTime,
    String? lastSyncMessage,
  }) {
    final buf = StringBuffer()
      ..writeln('IO Manager Diagnostic Report')
      ..writeln('Generated: ${DateTime.now().toUtc().toIso8601String()}')
      ..writeln('App version: $appVersion')
      ..writeln('Platform: ${Platform.operatingSystem} (${Platform.operatingSystemVersion})')
      ..writeln('Device ID: $deviceId')
      ..writeln('Shop ID: ${activeShopId ?? 'None'} (${activeShopCode ?? '-'})')
      ..writeln('Online: $isOnline')
      ..writeln('Pending sync count: $pendingSyncCount')
      ..writeln('Last sync time: ${lastSyncTime ?? 'Never'}');

    if (lastSyncMessage != null && lastSyncMessage.isNotEmpty) {
      buf.writeln('Last sync status: ${sanitize(lastSyncMessage)}');
    }

    if (failedSyncSummaries.isNotEmpty) {
      buf.writeln('\n--- Failed Sync Events (${failedSyncSummaries.length}) ---');
      for (final s in failedSyncSummaries) {
        buf.writeln(sanitize(s));
      }
    }

    buf.writeln('\n--- Recent Error & Crash Logs (${_entries.length}) ---');
    if (_entries.isEmpty) {
      buf.writeln('(No local errors recorded)');
    } else {
      for (final e in _entries.reversed.take(40)) {
        buf.writeln(e);
        buf.writeln('---');
      }
    }
    return buf.toString();
  }
}
