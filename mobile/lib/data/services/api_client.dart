import 'dart:convert';

import 'package:http/http.dart' as http;

import '../../core/app_config.dart';
import '../../core/app_constants.dart';
import '../../domain/models/shop_models.dart';

class ApiException implements Exception {
  ApiException(this.statusCode, this.message);
  final int statusCode;
  final String message;

  @override
  String toString() => 'ApiException($statusCode): $message';
}

class ApiClient {
  ApiClient({required this.accessTokenProvider, http.Client? client})
      : _client = client ?? http.Client();

  final String? Function() accessTokenProvider;
  final http.Client _client;

  String get _base => AppConfig.normalizedApiBaseUrl;

  Uri _uri(String path, [Map<String, String>? queryParameters]) {
    if (!AppConfig.isApiConfigured) {
      throw ApiException(0, AppStrings.missingApiUrlError);
    }
    final parsed = Uri.parse('$_base$path');
    return queryParameters != null
        ? parsed.replace(queryParameters: queryParameters)
        : parsed;
  }

  Map<String, String> _headers() {
    final token = accessTokenProvider();
    if (token == null || token.isEmpty) {
      throw ApiException(401, 'Not signed in');
    }
    return {
      'Content-Type': 'application/json',
      'Authorization': 'Bearer $token',
    };
  }

  Future<Map<String, dynamic>> _handle(http.Response res) async {
    Map<String, dynamic> body = {};
    if (res.body.isNotEmpty) {
      body = jsonDecode(res.body) as Map<String, dynamic>;
    }
    if (res.statusCode >= 200 && res.statusCode < 300) {
      return body;
    }
    throw ApiException(
      res.statusCode,
      (body['error'] as String?) ?? 'Request failed (${res.statusCode})',
    );
  }

  Future<List<Shop>> fetchMyShops() async {
    final res = await _client
        .get(_uri('/v1/me'), headers: _headers())
        .timeout(AppTimeouts.authApi);
    final body = await _handle(res);
    final raw = (body['shops'] as List<dynamic>? ?? []);
    return raw.map((e) => Shop.fromJson(e as Map<String, dynamic>)).toList();
  }

  Future<({Shop shop, List<Uom> uoms})> createShop({
    required String name,
    required String code,
    String? orgName,
    String? phone,
    String? address,
  }) async {
    final res = await _client
        .post(
          _uri('/v1/shops'),
          headers: _headers(),
          body: jsonEncode({
            'name': name,
            'code': code,
            if (orgName != null && orgName.isNotEmpty) 'orgName': orgName,
            if (phone != null && phone.isNotEmpty) 'phone': phone,
            if (address != null && address.isNotEmpty) 'address': address,
          }),
        )
        .timeout(AppTimeouts.authApi);
    final body = await _handle(res);
    final rawUoms = (body['uoms'] as List<dynamic>? ?? []);
    return (
      shop: Shop.fromJson(body['shop'] as Map<String, dynamic>),
      uoms: rawUoms
          .map((e) => Uom.fromJson(e as Map<String, dynamic>))
          .toList(),
    );
  }

  Future<Shop> updateShop({
    required String shopId,
    required String name,
    String? phone,
    String? address,
  }) async {
    final res = await _client
        .patch(
          _uri('/v1/shops/$shopId'),
          headers: _headers(),
          body: jsonEncode({
            'name': name,
            'phone': phone,
            'address': address,
          }),
        )
        .timeout(AppTimeouts.shortApi);
    final body = await _handle(res);
    return Shop.fromJson(body['shop'] as Map<String, dynamic>);
  }

  Future<void> deleteShop(String shopId) async {
    final res = await _client
        .delete(
          _uri('/v1/shops/$shopId'),
          headers: _headers(),
        )
        .timeout(AppTimeouts.shortApi);
    await _handle(res);
  }

  Future<List<ShopMember>> fetchMembers(String shopId) async {
    final res = await _client
        .get(
          _uri('/v1/shops/$shopId/members'),
          headers: _headers(),
        )
        .timeout(AppTimeouts.shortApi);
    final body = await _handle(res);
    final raw = (body['members'] as List<dynamic>? ?? []);
    return raw
        .map((e) => ShopMember.fromJson(e as Map<String, dynamic>))
        .toList();
  }

  Future<ShopMember> addMember({
    required String shopId,
    required String phone,
    String? displayName,
  }) async {
    final res = await _client
        .post(
          _uri('/v1/shops/$shopId/members'),
          headers: _headers(),
          body: jsonEncode({
            'phone': phone,
            if (displayName != null && displayName.isNotEmpty)
              'displayName': displayName,
          }),
        )
        .timeout(AppTimeouts.shortApi);
    final body = await _handle(res);
    return ShopMember.fromJson(body['member'] as Map<String, dynamic>);
  }

  Future<void> removeMember({
    required String shopId,
    required String memberId,
  }) async {
    final res = await _client
        .delete(
          _uri('/v1/shops/$shopId/members/$memberId'),
          headers: _headers(),
        )
        .timeout(AppTimeouts.shortApi);
    await _handle(res);
  }

  Future<Map<String, dynamic>> pushEvents({
    required String shopId,
    required String deviceId,
    required List<Map<String, dynamic>> events,
  }) async {
    final res = await _client
        .post(
          _uri('/v1/shops/$shopId/sync/push'),
          headers: _headers(),
          body: jsonEncode({
            'deviceId': deviceId,
            'events': events,
          }),
        )
        .timeout(AppTimeouts.syncApi);
    return _handle(res);
  }

  Future<Map<String, dynamic>> pullChanges({
    required String shopId,
    String? sinceIso,
    bool uomsOnly = false,
  }) async {
    final params = <String, String>{
      if (sinceIso != null) 'since': sinceIso,
      if (uomsOnly) 'uomsOnly': 'true',
    };
    final uri = _uri(
      '/v1/shops/$shopId/sync/pull',
      params.isEmpty ? null : params,
    );
    final res = await _client
        .get(uri, headers: _headers())
        .timeout(AppTimeouts.syncApi);
    return _handle(res);
  }

  Future<String> submitErrorReport({
    required String deviceId,
    required String appVersion,
    required String platform,
    required String reportText,
    String? shopId,
    String? note,
  }) async {
    final res = await _client
        .post(
          _uri('/v1/diagnostics/report'),
          headers: _headers(),
          body: jsonEncode({
            'shopId': shopId,
            'deviceId': deviceId,
            'appVersion': appVersion,
            'platform': platform,
            if (note != null && note.isNotEmpty) 'note': note,
            'reportText': reportText,
          }),
        )
        .timeout(AppTimeouts.shortApi);
    final body = await _handle(res);
    return body['id'] as String;
  }
}
