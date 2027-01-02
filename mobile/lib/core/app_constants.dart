/// Shared constants, preference keys, limits, and timeouts for IO Manager.
class AppPrefsKeys {
  const AppPrefsKeys._();

  static const deviceId = 'device_id';
  static const demoMode = 'demo_mode';
  static const activeShopId = 'active_shop_id';
  static const _lastSyncPrefix = 'last_sync_';

  static String lastSyncFor(String shopId) => '$_lastSyncPrefix$shopId';
}

class AppLimits {
  const AppLimits._();

  static const otpLength = 6;
  static const otpResendSeconds = 30;
  static const shopNameMin = 2;
  static const shopNameMax = 100;
  static const shopCodeMax = 16;
  static const displayNameMax = 80;
  static const customerNameMax = 120;
  static const addressMax = 300;
  static const notesMax = 500;
}

class AppStorage {
  const AppStorage._();

  static const itemImagesBucket = 'item-images';
}

class AppTimeouts {
  const AppTimeouts._();

  static const shortApi = Duration(seconds: 45);
  static const authApi = Duration(seconds: 65);
  static const syncApi = Duration(seconds: 75);
}

class AppStrings {
  const AppStrings._();

  static const demoModeLabel = 'Demo Mode';
  static const appTagline =
      'Track stock, pack prices, fast counter sales, and customer dues — even offline.';
  static const createShopFirstHint =
      'Create a shop to unlock sales, items, stock, and reports.';
  static const missingApiUrlError =
      'API_BASE_URL is missing or invalid. Pass --dart-define=API_BASE_URL=https://YOUR_API_HOST';
  static const moreCountriesNote =
      'Currently available for India (+91) only. More countries coming soon.';
}
