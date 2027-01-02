import 'dart:io';

import 'package:flutter/material.dart';

/// Full-screen pinch-to-zoom preview for an item photo (network URL or local file).
class ItemImagePreviewScreen extends StatelessWidget {
  const ItemImagePreviewScreen({
    super.key,
    required this.title,
    required this.imagePath,
  });

  final String title;
  final String imagePath;

  static Future<void> open(
    BuildContext context, {
    required String title,
    required String imagePath,
  }) {
    return Navigator.push<void>(
      context,
      MaterialPageRoute(
        builder: (_) => ItemImagePreviewScreen(
          title: title,
          imagePath: imagePath,
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final isNetwork = imagePath.startsWith('http');
    final Widget imageWidget = isNetwork
        ? Image.network(
            imagePath,
            fit: BoxFit.contain,
            loadingBuilder: (context, child, progress) {
              if (progress == null) return child;
              return const Center(
                child: CircularProgressIndicator(color: Colors.white),
              );
            },
            errorBuilder: (_, __, ___) => const _PreviewError(
              message: 'Could not load image.',
            ),
          )
        : (File(imagePath).existsSync()
            ? Image.file(
                File(imagePath),
                fit: BoxFit.contain,
                errorBuilder: (_, __, ___) => const _PreviewError(
                  message: 'Could not open local image.',
                ),
              )
            : const _PreviewError(message: 'Image file not found on device.'));

    return Scaffold(
      backgroundColor: Colors.black,
      appBar: AppBar(
        backgroundColor: Colors.black,
        foregroundColor: Colors.white,
        title: Text(
          title,
          overflow: TextOverflow.ellipsis,
        ),
      ),
      body: SafeArea(
        child: Column(
          children: [
            Expanded(
              child: InteractiveViewer(
                minScale: 1.0,
                maxScale: 5.0,
                child: Center(child: imageWidget),
              ),
            ),
            const Padding(
              padding: EdgeInsets.symmetric(vertical: 12),
              child: Text(
                'Pinch to zoom and read product details',
                style: TextStyle(color: Colors.white60, fontSize: 12),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _PreviewError extends StatelessWidget {
  const _PreviewError({required this.message});

  final String message;

  @override
  Widget build(BuildContext context) {
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        const Icon(Icons.broken_image_outlined, color: Colors.white54, size: 52),
        const SizedBox(height: 8),
        Text(message, style: const TextStyle(color: Colors.white70)),
      ],
    );
  }
}
