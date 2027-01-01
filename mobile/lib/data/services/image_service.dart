import 'dart:io';

import 'package:http/http.dart' as http;
import 'package:image_picker/image_picker.dart';

import '../../core/app_config.dart';
import 'api_client.dart';

class ImageService {
  final _picker = ImagePicker();

  Future<File?> pickCompressedPhoto({required bool fromCamera}) async {
    final picked = await _picker.pickImage(
      source: fromCamera ? ImageSource.camera : ImageSource.gallery,
      maxWidth: 800,
      maxHeight: 800,
      imageQuality: 70,
    );
    if (picked == null) return null;
    return File(picked.path);
  }

  /// Uploads compressed JPEG bytes directly to Cloudflare R2 via a presigned
  /// PUT URL issued by the Node.js API. Falls back to the local file path when
  /// offline, in Demo Mode, or before the API/R2 is configured.
  Future<String> saveOrUploadItemPhoto({
    required File file,
    required String shopId,
    required String itemId,
    required bool isDemoMode,
    required ApiClient apiClient,
  }) async {
    if (isDemoMode || !AppConfig.isApiConfigured) {
      return file.path;
    }
    try {
      final presigned = await apiClient.requestItemImageUploadUrl(
        shopId: shopId,
        itemId: itemId,
        contentType: 'image/jpeg',
      );
      final bytes = await file.readAsBytes();
      final putRes = await http
          .put(
            Uri.parse(presigned.uploadUrl),
            headers: const {'Content-Type': 'image/jpeg'},
            body: bytes,
          )
          .timeout(const Duration(seconds: 45));
      if (putRes.statusCode >= 200 && putRes.statusCode < 300) {
        return presigned.publicUrl;
      }
      return file.path;
    } catch (_) {
      // Offline / unconfigured R2 fallback — keep local file path so save never fails.
      return file.path;
    }
  }
}
