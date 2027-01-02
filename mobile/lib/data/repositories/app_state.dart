import 'dart:async';

import 'package:connectivity_plus/connectivity_plus.dart';
import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:uuid/uuid.dart';

import '../../core/app_config.dart';
import '../../core/app_constants.dart';
import '../../core/country_codes.dart';
import '../../core/error_log_service.dart';
import '../../domain/models/shop_models.dart';
import '../services/api_client.dart';
import 'shop_repository.dart';

class AppState extends ChangeNotifier {
  AppState({required this.repository}) {
    apiClient = ApiClient(accessTokenProvider: () {
      if (isDemoMode || !AppConfig.isSupabaseConfigured) return null;
      return Supabase.instance.client.auth.currentSession?.accessToken;
    });
  }

  final ShopRepository repository;
  late final ApiClient apiClient;

  bool initialized = false;
  bool isAuthenticated = false;
  bool isDemoMode = false;
  bool isOnline = false;
  bool isSyncing = false;
  String? userPhone;
  String deviceId = '';
  List<Shop> shops = [];
  Shop? activeShop;
  int pendingSyncCount = 0;
  String? lastSyncTime;
  String? lastSyncMessage;
  bool lastSyncFailed = false;
  int shopDataRevision = 0;

  final Set<String> _failedSyncShopIds = {};
  StreamSubscription<List<ConnectivityResult>>? _connSub;
  Timer? _autoSyncTimer;

  Future<void> init() async {
    final prefs = await SharedPreferences.getInstance();
    var savedDevice = prefs.getString(AppPrefsKeys.deviceId);
    if (savedDevice == null || savedDevice.isEmpty) {
      savedDevice = const Uuid().v4();
      await prefs.setString(AppPrefsKeys.deviceId, savedDevice);
    }
    deviceId = savedDevice;

    final conn = await Connectivity().checkConnectivity();
    isOnline = conn.any((c) => c != ConnectivityResult.none);
    _connSub = Connectivity().onConnectivityChanged.listen((results) {
      final nowOnline = results.any((c) => c != ConnectivityResult.none);
      if (nowOnline != isOnline) {
        isOnline = nowOnline;
        notifyListeners();
        if (nowOnline && (pendingSyncCount > 0 || lastSyncFailed)) {
          _scheduleAutoSync();
        }
      }
    });

    final demoSaved = prefs.getBool(AppPrefsKeys.demoMode) ?? false;
    if (demoSaved) {
      await _activateDemo(prefs);
    } else if (AppConfig.isSupabaseConfigured) {
      final session = Supabase.instance.client.auth.currentSession;
      if (session != null) {
        isAuthenticated = true;
        final rawPhone = session.user.phone;
        userPhone = (rawPhone != null && rawPhone.isNotEmpty)
            ? formatPhoneDisplay(rawPhone)
            : null;
        await _loadShopsFromCacheAndServer(prefs);
      }
    }

    initialized = true;
    notifyListeners();
    if (pendingSyncCount > 0 || (activeShop != null && lastSyncTime == null)) {
      _scheduleAutoSync(force: true);
    }
  }

  @override
  void dispose() {
    _autoSyncTimer?.cancel();
    _connSub?.cancel();
    super.dispose();
  }

  Future<void> enterDemoMode() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool(AppPrefsKeys.demoMode, true);
    await _activateDemo(prefs);
    notifyListeners();
  }

  Future<void> _activateDemo(SharedPreferences prefs) async {
    isDemoMode = true;
    isAuthenticated = true;
    userPhone = '${AppStrings.demoModeLabel} (${defaultCountry.dialCode})';
    shops = await repository.seedOfflineDemoShops();
    final savedShopId = prefs.getString(AppPrefsKeys.activeShopId);
    activeShop = shops.firstWhere(
      (s) => s.id == savedShopId,
      orElse: () => shops.first,
    );
    await _refreshShopSyncMeta();
    shopDataRevision++;
  }

  /// Sends an SMS OTP via Supabase Auth. Creates the user automatically if new.
  Future<void> sendPhoneOtp(String e164Phone) async {
    if (!AppConfig.isSupabaseConfigured) {
      throw Exception(AppStrings.missingAuthConfigError);
    }
    await Supabase.instance.client.auth.signInWithOtp(
      phone: e164Phone,
      shouldCreateUser: true,
    );
  }

  /// Verifies the SMS OTP and starts the authenticated session.
  Future<void> verifyPhoneOtp({
    required String e164Phone,
    required String otp,
  }) async {
    if (!AppConfig.isSupabaseConfigured) {
      throw Exception(AppStrings.missingAuthConfigError);
    }
    final res = await Supabase.instance.client.auth.verifyOTP(
      type: OtpType.sms,
      phone: e164Phone,
      token: otp.trim(),
    );
    if (res.session == null) {
      throw Exception('Invalid or expired OTP. Please try again.');
    }
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool(AppPrefsKeys.demoMode, false);
    isDemoMode = false;
    isAuthenticated = true;
    final rawPhone = res.user?.phone ?? e164Phone;
    userPhone = formatPhoneDisplay(rawPhone);
    await _loadShopsFromCacheAndServer(prefs);
    notifyListeners();
  }

  Future<void> _loadShopsFromCacheAndServer(SharedPreferences prefs) async {
    // Always purge demo shops before loading a real user's shops.
    await repository.clearDemoData();
    final savedShopId = prefs.getString(AppPrefsKeys.activeShopId);
    if (ShopRepository.isDemoShopId(savedShopId)) {
      await prefs.remove(AppPrefsKeys.activeShopId);
    }

    shops = await repository.getShops(includeDemo: false);
    if (isOnline && AppConfig.isApiConfigured) {
      try {
        final remoteShops = await apiClient.fetchMyShops();
        await repository.syncCachedShopList(remoteShops);
        shops = remoteShops;
      } catch (e) {
        lastSyncMessage = 'Using cached shops ($e)';
      }
    }
    if (shops.isNotEmpty) {
      await _selectActiveShop(prefs);
    } else {
      activeShop = null;
    }
    shopDataRevision++;
  }

  Future<void> _selectActiveShop(SharedPreferences prefs) async {
    final currentSavedId = prefs.getString(AppPrefsKeys.activeShopId);
    activeShop = shops.firstWhere(
      (s) => s.id == currentSavedId,
      orElse: () => shops.first,
    );
    await prefs.setString(AppPrefsKeys.activeShopId, activeShop!.id);
    if (isDemoMode || !AppConfig.isApiConfigured) {
      await repository.seedDefaultUomsIfEmpty(activeShop!.id, queue: false);
    }
    await _refreshShopSyncMeta();
  }

  Future<void> switchShop(Shop shop) async {
    if (activeShop?.id == shop.id) return;
    activeShop = shop;
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(AppPrefsKeys.activeShopId, shop.id);
    await _refreshShopSyncMeta();
    shopDataRevision++;
    notifyListeners();
    if (pendingSyncCount > 0 || lastSyncTime == null) {
      _scheduleAutoSync(force: true);
    }
  }

  Future<Shop> createShop({
    required String name,
    required String code,
    String? phone,
    String? address,
  }) async {
    Shop created;
    if (isDemoMode || !AppConfig.isApiConfigured) {
      created = Shop(
        id: const Uuid().v4(),
        name: name.trim(),
        code: code.trim().toUpperCase(),
        role: 'owner',
        phone: phone?.trim(),
        address: address?.trim(),
      );
      await repository.saveShops([created]);
      await repository.seedDefaultUomsIfEmpty(created.id, queue: false);
    } else {
      final res = await apiClient.createShop(
        name: name.trim(),
        code: code.trim().toUpperCase(),
        phone: phone?.trim(),
        address: address?.trim(),
      );
      created = res.shop;
      await repository.saveShops([created]);
      if (res.uoms.isNotEmpty) {
        await repository.saveUoms(res.uoms);
      } else if (isOnline) {
        // Older API builds don't return default UOMs from POST /v1/shops;
        // pull them immediately so local items never get random mismatched IDs.
        try {
          await repository.syncShop(
            apiClient: apiClient,
            shopId: created.id,
            deviceId: deviceId,
          );
        } catch (e) {
          lastSyncMessage = 'Shop created; pull UOMs failed: $e';
        }
      }
    }
    shops = await repository.getShops(includeDemo: isDemoMode);
    await switchShop(created);
    return created;
  }

  Future<Shop> updateShop({
    required Shop shop,
    required String name,
    String? phone,
    String? address,
  }) async {
    final trimmedName = name.trim();
    final cleanPhone =
        (phone == null || phone.trim().isEmpty) ? null : phone.trim();
    final cleanAddress =
        (address == null || address.trim().isEmpty) ? null : address.trim();

    Shop updated;
    if (isDemoMode || !AppConfig.isApiConfigured) {
      updated = Shop(
        id: shop.id,
        orgId: shop.orgId,
        name: trimmedName,
        code: shop.code,
        role: shop.role,
        currencyCode: shop.currencyCode,
        phone: cleanPhone,
        address: cleanAddress,
        isActive: shop.isActive,
      );
    } else {
      updated = await apiClient.updateShop(
        shopId: shop.id,
        name: trimmedName,
        phone: cleanPhone,
        address: cleanAddress,
      );
    }
    await repository.saveShops([updated]);
    shops = await repository.getShops(includeDemo: isDemoMode);
    if (activeShop?.id == updated.id) {
      activeShop = updated;
    }
    notifyListeners();
    return updated;
  }

  Future<void> deleteShop(String shopId) async {
    if (!isDemoMode && AppConfig.isApiConfigured) {
      await apiClient.deleteShop(shopId);
    }
    await repository.deleteLocalShops([shopId]);
    _failedSyncShopIds.remove(shopId);
    final prefs = await SharedPreferences.getInstance();
    await prefs.remove(AppPrefsKeys.lastSyncFor(shopId));
    shops = await repository.getShops(includeDemo: isDemoMode);
    if (activeShop?.id == shopId) {
      if (shops.isNotEmpty) {
        activeShop = shops.first;
        await prefs.setString(AppPrefsKeys.activeShopId, activeShop!.id);
        await _refreshShopSyncMeta();
      } else {
        activeShop = null;
        await prefs.remove(AppPrefsKeys.activeShopId);
        pendingSyncCount = 0;
        lastSyncTime = null;
        lastSyncFailed = _failedSyncShopIds.contains('__account__');
      }
      shopDataRevision++;
    }
    notifyListeners();
  }

  Future<void> markDataChanged() async {
    await _refreshShopSyncMeta();
    shopDataRevision++;
    notifyListeners();
    if (pendingSyncCount > 0 || (activeShop != null && lastSyncTime == null)) {
      _scheduleAutoSync(force: true);
    }
  }

  void _scheduleAutoSync({bool force = false}) {
    if (!isAuthenticated ||
        isDemoMode ||
        !isOnline ||
        !AppConfig.isApiConfigured ||
        activeShop == null) {
      return;
    }
    _autoSyncTimer?.cancel();
    _autoSyncTimer = Timer(AppTimeouts.autoSyncDebounce, () {
      if (!isSyncing &&
          (force || pendingSyncCount > 0) &&
          isOnline &&
          !isDemoMode) {
        unawaited(syncNow());
      }
    });
  }

  Future<void> _refreshShopSyncMeta() async {
    final shop = activeShop;
    if (shop == null) {
      pendingSyncCount = 0;
      lastSyncTime = null;
      lastSyncFailed = _failedSyncShopIds.contains('__account__');
      return;
    }
    pendingSyncCount = await repository.getPendingSyncCount(shop.id);
    final prefs = await SharedPreferences.getInstance();
    lastSyncTime = prefs.getString(AppPrefsKeys.lastSyncFor(shop.id));
    lastSyncFailed = _failedSyncShopIds.contains(shop.id);
  }

  Future<void> syncNow() async {
    if (isSyncing) return;
    if (isDemoMode) {
      lastSyncMessage = 'Offline Demo Mode — data stays on this phone.';
      notifyListeners();
      return;
    }
    if (!AppConfig.isApiConfigured) {
      lastSyncMessage = AppStrings.missingApiUrlError;
      notifyListeners();
      return;
    }
    if (!isOnline) {
      lastSyncMessage = 'Offline — changes stay queued safely.';
      notifyListeners();
      return;
    }

    isSyncing = true;
    notifyListeners();
    try {
      final shop = activeShop;
      if (shop == null) {
        final prefs = await SharedPreferences.getInstance();
        final remoteShops = await apiClient.fetchMyShops();
        await repository.syncCachedShopList(remoteShops);
        shops = remoteShops;
        _failedSyncShopIds.remove('__account__');
        if (shops.isNotEmpty) {
          await _selectActiveShop(prefs);
          lastSyncMessage = 'Loaded ${shops.length} shop(s).';
        } else {
          lastSyncFailed = false;
          lastSyncMessage = 'No shops found for your account yet.';
        }
        shopDataRevision++;
      } else {
        lastSyncMessage = await repository.syncShop(
          apiClient: apiClient,
          shopId: shop.id,
          deviceId: deviceId,
        );
        final failed =
            lastSyncMessage != null && lastSyncMessage!.contains('failed');
        if (failed) {
          _failedSyncShopIds.add(shop.id);
          unawaited(
            ErrorLogService.instance.record('SyncResult', lastSyncMessage!),
          );
        } else {
          _failedSyncShopIds.remove(shop.id);
        }
        await _refreshShopSyncMeta();
        shopDataRevision++;
      }
    } catch (e, stack) {
      _failedSyncShopIds.add(activeShop?.id ?? '__account__');
      lastSyncFailed = true;
      lastSyncMessage = 'Sync failed: $e';
      unawaited(ErrorLogService.instance.record('SyncException', e, stack));
    } finally {
      isSyncing = false;
      notifyListeners();
    }
  }

  Future<void> signOut() async {
    _autoSyncTimer?.cancel();
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool(AppPrefsKeys.demoMode, false);
    if (AppConfig.isSupabaseConfigured && !isDemoMode) {
      await Supabase.instance.client.auth.signOut();
    }
    await repository.clearDemoData();
    if (ShopRepository.isDemoShopId(prefs.getString(AppPrefsKeys.activeShopId))) {
      await prefs.remove(AppPrefsKeys.activeShopId);
    }
    isDemoMode = false;
    isAuthenticated = false;
    userPhone = null;
    shops = [];
    activeShop = null;
    pendingSyncCount = 0;
    lastSyncTime = null;
    lastSyncMessage = null;
    _failedSyncShopIds.clear();
    lastSyncFailed = false;
    notifyListeners();
  }
}
