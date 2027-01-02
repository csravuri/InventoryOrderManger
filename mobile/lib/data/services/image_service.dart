import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_image_compress/flutter_image_compress.dart';
import 'package:image/image.dart' as img;
import 'package:image_cropper/image_cropper.dart';
import 'package:image_picker/image_picker.dart';
import 'package:path/path.dart' as p;
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../core/app_config.dart';
import '../../core/app_constants.dart';
import '../../ui/core/app_theme.dart';

class ImageService {
  final _picker = ImagePicker();

  static const int targetMaxBytes = 90 * 1024; // Keep well under 100 KB

  /// Picks an image from the gallery, lets the worker crop it to a 1:1 square,
  /// and compresses it to a sharp WebP under 100 KB.
  Future<File?> pickAndCropGalleryPhoto() async {
    final picked = await _picker.pickImage(source: ImageSource.gallery);
    if (picked == null) return null;

    final cropped = await ImageCropper().cropImage(
      sourcePath: picked.path,
      aspectRatio: const CropAspectRatio(ratioX: 1, ratioY: 1),
      uiSettings: [
        AndroidUiSettings(
          toolbarTitle: 'Crop Square',
          toolbarColor: AppTheme.primary,
          toolbarWidgetColor: Colors.white,
          activeControlsWidgetColor: AppTheme.primary,
          initAspectRatio: CropAspectRatioPreset.square,
          lockAspectRatio: true,
          hideBottomControls: false,
        ),
      ],
    );
    if (cropped == null) return null;
    return cropCenterSquareAndCompressToWebp(File(cropped.path));
  }

  /// Auto-orients the raw image natively, takes the exact centered 1:1 square
  /// (matching [SquareCameraScreen]'s preview), and step-down encodes WebP
  /// until it fits within [maxBytes] (default 90 KB) while keeping text sharp.
  Future<File> cropCenterSquareAndCompressToWebp(
    File rawFile, {
    int maxBytes = targetMaxBytes,
  }) async {
    // 1. Native decode + EXIF auto-rotation down to <=1280px (fast, low RAM).
    final orientedBytes = await FlutterImageCompress.compressWithFile(
      rawFile.absolute.path,
      minWidth: 1280,
      minHeight: 1280,
      quality: 92,
      format: CompressFormat.jpeg,
      autoCorrectionAngle: true,
    );

    final sourceBytes = orientedBytes ?? await rawFile.readAsBytes();
    final squareJpg = _cropCenterSquareJpeg(sourceBytes);

    // 2. Step-down WebP loop prioritizing crisp text at 640px before trying 512px.
    const steps = <(int dim, int quality)>[
      (640, 82),
      (640, 72),
      (640, 62),
      (640, 52),
      (640, 44),
      (512, 68),
      (512, 54),
      (512, 42),
    ];

    Uint8List bestBytes = squareJpg;
    for (final (dim, quality) in steps) {
      final candidate = await FlutterImageCompress.compressWithList(
        squareJpg,
        minWidth: dim,
        minHeight: dim,
        quality: quality,
        format: CompressFormat.webp,
      );
      if (candidate.isEmpty) continue;
      bestBytes = candidate;
      if (candidate.length <= maxBytes) {
        break;
      }
    }

    final outPath = p.join(
      Directory.systemTemp.path,
      'item_${DateTime.now().microsecondsSinceEpoch}.webp',
    );
    final outFile = File(outPath);
    await outFile.writeAsBytes(bestBytes, flush: true);
    return outFile;
  }

  static Uint8List _cropCenterSquareJpeg(Uint8List sourceBytes) {
    final decoded = img.decodeImage(sourceBytes);
    if (decoded == null) return sourceBytes;

    final side = math.min(decoded.width, decoded.height);
    final x = (decoded.width - side) ~/ 2;
    final y = (decoded.height - side) ~/ 2;
    final squared = (decoded.width == decoded.height)
        ? decoded
        : img.copyCrop(decoded, x: x, y: y, width: side, height: side);
    final resized =
        side > 640 ? img.copyResize(squared, width: 640, height: 640) : squared;
    return Uint8List.fromList(img.encodeJpg(resized, quality: 92));
  }

  /// Uploads compressed WebP to Supabase Storage bucket `item-images`
  /// at `{shopId}/{itemId}.webp` with a cache-busting `?v=` query parameter
  /// so replaced photos update immediately on devices. Falls back to the local
  /// file path when offline, in Demo Mode, or when Supabase is not configured.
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
      final storagePath = '$shopId/$itemId.webp';
      final client = Supabase.instance.client;
      await client.storage.from(AppStorage.itemImagesBucket).upload(
            storagePath,
            file,
            fileOptions: const FileOptions(
              upsert: true,
              contentType: 'image/webp',
            ),
          );
      final publicUrl =
          client.storage.from(AppStorage.itemImagesBucket).getPublicUrl(storagePath);
      return '$publicUrl?v=${DateTime.now().millisecondsSinceEpoch}';
    } catch (_) {
      // Offline fallback — keep local file path so item save never fails.
      return file.path;
    }
  }
}
