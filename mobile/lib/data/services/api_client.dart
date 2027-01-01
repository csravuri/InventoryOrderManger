import 'dart:convert';

import 'package:http/http.dart' as http;

import '../../core/app_config.dart';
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
        .get(Uri.parse('$_base/v1/me'), headers: _headers())
        .timeout(const Duration(seconds: 65));
    final body = await _handle(res);
    final raw = (body['shops'] as List<dynamic>? ?? []);
    return raw.map((e) => Shop.fromJson(e as Map<String, dynamic>)).toList();
  }

  Future<Shop> createShop({
    required String name,
    required String code,
    String? orgName,
    String? phone,
    String? address,
  }) async {
    final res = await _client
        .post(
          Uri.parse('$_base/v1/shops'),
          headers: _headers(),
          body: jsonEncode({
            'name': name,
            'code': code,
            if (orgName != null && orgName.isNotEmpty) 'orgName': orgName,
            if (phone != null && phone.isNotEmpty) 'phone': phone,
            if (address != null && address.isNotEmpty) 'address': address,
          }),
        )
        .timeout(const Duration(seconds: 65));
    final body = await _handle(res);
    return Shop.fromJson(body['shop'] as Map<String, dynamic>);
  }

  Future<List<ShopMember>> fetchMembers(String shopId) async {
    final res = await _client
        .get(
          Uri.parse('$_base/v1/shops/$shopId/members'),
          headers: _headers(),
        )
        .timeout(const Duration(seconds: 45));
    final body = await _handle(res);
    final raw = (body['members'] as List<dynamic>? ?? []);
    return raw
        .map((e) => ShopMember.fromJson(e as Map<String, dynamic>))
        .toList();
  }

  Future<ShopMember> addMember({
    required String shopId,
    required String email,
    required String role,
    String? displayName,
  }) async {
    final res = await _client
        .post(
          Uri.parse('$_base/v1/shops/$shopId/members'),
          headers: _headers(),
          body: jsonEncode({
            'email': email,
            'role': role,
            if (displayName != null && displayName.isNotEmpty)
              'displayName': displayName,
          }),
        )
        .timeout(const Duration(seconds: 45));
    final body = await _handle(res);
    return ShopMember.fromJson(body['member'] as Map<String, dynamic>);
  }

  Future<Map<String, dynamic>> pushEvents({
    required String shopId,
    required String deviceId,
    required List<Map<String, dynamic>> events,
  }) async {
    final res = await _client
        .post(
          Uri.parse('$_base/v1/shops/$shopId/sync/push'),
          headers: _headers(),
          body: jsonEncode({
            'deviceId': deviceId,
            'events': events,
          }),
        )
        .timeout(const Duration(seconds: 75));
    return _handle(res);
  }

  Future<Map<String, dynamic>> pullChanges({
    required String shopId,
    String? sinceIso,
  }) async {
    final uri = Uri.parse('$_base/v1/shops/$shopId/sync/pull').replace(
      queryParameters: sinceIso != null ? {'since': sinceIso} : null,
    );
    final res = await _client
        .get(uri, headers: _headers())
        .timeout(const Duration(seconds: 75));
    return _handle(res);
  }

  Future<({String uploadUrl, String publicUrl})> requestItemImageUploadUrl({
    required String shopId,
    required String itemId,
    String contentType = 'image/jpeg',
  }) async {
    final res = await _client
        .post(
          Uri.parse('$_base/v1/shops/$shopId/images/upload-url'),
          headers: _headers(),
          body: jsonEncode({
            'itemId': itemId,
            'contentType': contentType,
          }),
        )
        .timeout(const Duration(seconds: 30));
    final body = await _handle(res);
    return (
      uploadUrl: body['uploadUrl'] as String,
      publicUrl: body['publicUrl'] as String,
    );
  }
}
