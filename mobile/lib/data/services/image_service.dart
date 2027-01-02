import 'dart:io';

import 'package:image_picker/image_picker.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../core/app_config.dart';
import '../../core/app_constants.dart';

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

  /// Uploads compressed JPEG to Supabase Storage bucket `item-images`
  /// at `{shopId}/{itemId}.jpg`. Falls back to local file path when offline,
  /// in Demo Mode, or when Supabase is not configured.
  Future<String> saveOrUploadItemPhoto({
    required File file,
    required String shopId,
    required String itemId,
    required bool isDemoMode,
  }) async {
    if (isDemoMode || !AppConfig.isSupabaseConfigured) {
      return file.path;
    }
    try {
      final storagePath = '$shopId/$itemId.jpg';
      final client = Supabase.instance.client;
      await client.storage.from(AppStorage.itemImagesBucket).upload(
            storagePath,
            file,
            fileOptions: const FileOptions(upsert: true, contentType: 'image/jpeg'),
          );
      return client.storage.from(AppStorage.itemImagesBucket).getPublicUrl(storagePath);
    } catch (_) {
      // Offline fallback — keep local file path so item save never fails.
      return file.path;
    }
  }
}
