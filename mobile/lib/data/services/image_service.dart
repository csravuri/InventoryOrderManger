import 'dart:io';

import 'package:image_picker/image_picker.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../core/app_config.dart';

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

  /// Uploads to Supabase Storage bucket `item-images/{shopId}/{itemId}.jpg`
  /// when Supabase is configured and signed in; returns local file path otherwise.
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
      await client.storage.from('item-images').upload(
            storagePath,
            file,
            fileOptions: const FileOptions(upsert: true, contentType: 'image/jpeg'),
          );
      return client.storage.from('item-images').getPublicUrl(storagePath);
    } catch (_) {
      // Offline fallback — keep local file path so item save never fails.
      return file.path;
    }
  }
}
