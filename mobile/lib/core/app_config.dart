/// Build-time configuration passed via `--dart-define`.
/// Never put the Supabase secret key in this app.
class AppConfig {
  const AppConfig._();

  static const supabaseUrl = String.fromEnvironment('SUPABASE_URL');
  static const supabasePublishableKey =
      String.fromEnvironment('SUPABASE_PUBLISHABLE_KEY');
  static const apiBaseUrl = String.fromEnvironment('API_BASE_URL');

  static bool get isSupabaseConfigured =>
      supabaseUrl.isNotEmpty && supabasePublishableKey.isNotEmpty;

  static String normalizeApiUrl(String rawInput) {
    final raw = rawInput.trim().replaceAll(RegExp(r'/+$'), '');
    if (raw.isEmpty) return '';
    if (raw.startsWith('http://') || raw.startsWith('https://')) {
      return raw;
    }
    final isLocal = raw.startsWith('localhost') ||
        raw.startsWith('10.0.2.2') ||
        raw.startsWith('127.0.0.1') ||
        raw.startsWith('192.168.');
    return '${isLocal ? 'http' : 'https'}://$raw';
  }

  static bool isValidApiUrl(String rawInput) {
    final normalized = normalizeApiUrl(rawInput);
    if (normalized.isEmpty || normalized.contains(RegExp(r'\s'))) {
      return false;
    }
    final uri = Uri.tryParse(normalized);
    if (uri == null) return false;
    if (uri.scheme != 'http' && uri.scheme != 'https') return false;
    if (uri.host.isEmpty) return false;
    return uri.host == 'localhost' || uri.host.contains('.');
  }

  static String get normalizedApiBaseUrl => normalizeApiUrl(apiBaseUrl);

  static bool get isApiConfigured => isValidApiUrl(apiBaseUrl);
}
