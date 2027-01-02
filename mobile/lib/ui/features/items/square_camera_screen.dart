import 'dart:io';

import 'package:camera/camera.dart';
import 'package:flutter/material.dart';

/// In-app live camera screen framed strictly as a 1:1 square so the worker can
/// keep the product centered inside the box for crisp, tight auto-cropping.
class SquareCameraScreen extends StatefulWidget {
  const SquareCameraScreen({super.key});

  /// Returns the raw captured image file, or null if cancelled/failed.
  static Future<File?> capture(BuildContext context) {
    return Navigator.push<File?>(
      context,
      MaterialPageRoute(builder: (_) => const SquareCameraScreen()),
    );
  }

  @override
  State<SquareCameraScreen> createState() => _SquareCameraScreenState();
}

class _SquareCameraScreenState extends State<SquareCameraScreen>
    with WidgetsBindingObserver {
  CameraController? _controller;
  bool _initializing = true;
  bool _capturing = false;
  String? _error;
  FlashMode _flashMode = FlashMode.auto;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _initCamera();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _controller?.dispose();
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    final controller = _controller;
    if (controller == null || !controller.value.isInitialized) return;
    if (state == AppLifecycleState.inactive) {
      controller.dispose();
      _controller = null;
    } else if (state == AppLifecycleState.resumed) {
      _initCamera();
    }
  }

  Future<void> _initCamera() async {
    setState(() {
      _initializing = true;
      _error = null;
    });
    try {
      final cameras = await availableCameras();
      if (cameras.isEmpty) {
        if (!mounted) return;
        setState(() {
          _initializing = false;
          _error = 'No camera found on this device.';
        });
        return;
      }
      final backCam = cameras.firstWhere(
        (c) => c.lensDirection == CameraLensDirection.back,
        orElse: () => cameras.first,
      );
      final controller = CameraController(
        backCam,
        ResolutionPreset.high,
        enableAudio: false,
        imageFormatGroup: ImageFormatGroup.jpeg,
      );
      await controller.initialize();
      try {
        await controller.setFlashMode(_flashMode);
      } catch (_) {
        // Some emulators/devices ignore flash mode settings.
      }
      if (!mounted) {
        await controller.dispose();
        return;
      }
      setState(() {
        _controller = controller;
        _initializing = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _initializing = false;
        _error = 'Could not open camera: $e';
      });
    }
  }

  Future<void> _cycleFlash() async {
    final controller = _controller;
    if (controller == null || !controller.value.isInitialized) return;
    final next = switch (_flashMode) {
      FlashMode.auto => FlashMode.torch,
      FlashMode.torch => FlashMode.off,
      _ => FlashMode.auto,
    };
    try {
      await controller.setFlashMode(next);
      if (mounted) setState(() => _flashMode = next);
    } catch (_) {
      // Ignore unsupported flash modes.
    }
  }

  Future<void> _handleFocus(TapDownDetails details, BoxConstraints box) async {
    final controller = _controller;
    if (controller == null || !controller.value.isInitialized) return;
    final dx = (details.localPosition.dx / box.maxWidth).clamp(0.0, 1.0);
    final dy = (details.localPosition.dy / box.maxHeight).clamp(0.0, 1.0);
    try {
      await controller.setFocusPoint(Offset(dx, dy));
      await controller.setExposurePoint(Offset(dx, dy));
    } catch (_) {
      // Ignore if device doesn't support manual focus point.
    }
  }

  Future<void> _takePhoto() async {
    final controller = _controller;
    if (controller == null || !controller.value.isInitialized || _capturing) {
      return;
    }
    setState(() => _capturing = true);
    try {
      final shot = await controller.takePicture();
      if (!mounted) return;
      Navigator.pop(context, File(shot.path));
    } catch (e) {
      if (!mounted) return;
      setState(() => _capturing = false);
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Capture failed: $e')),
      );
    }
  }

  IconData get _flashIcon => switch (_flashMode) {
        FlashMode.torch => Icons.flash_on,
        FlashMode.off => Icons.flash_off,
        _ => Icons.flash_auto,
      };

  @override
  Widget build(BuildContext context) {
    final controller = _controller;
    return Scaffold(
      backgroundColor: Colors.black,
      appBar: AppBar(
        backgroundColor: Colors.black,
        foregroundColor: Colors.white,
        title: const Text('Product Photo'),
        actions: [
          if (controller != null && controller.value.isInitialized)
            IconButton(
              tooltip: 'Flash',
              icon: Icon(_flashIcon),
              onPressed: _cycleFlash,
            ),
        ],
      ),
      body: SafeArea(
        child: _initializing
            ? const Center(
                child: CircularProgressIndicator(color: Colors.white),
              )
            : (_error != null || controller == null)
                ? Center(
                    child: Padding(
                      padding: const EdgeInsets.all(24),
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          const Icon(Icons.videocam_off,
                              color: Colors.white54, size: 48),
                          const SizedBox(height: 12),
                          Text(
                            _error ?? 'Camera unavailable.',
                            textAlign: TextAlign.center,
                            style: const TextStyle(color: Colors.white70),
                          ),
                          const SizedBox(height: 16),
                          OutlinedButton(
                            onPressed: _initCamera,
                            child: const Text('Retry'),
                          ),
                        ],
                      ),
                    ),
                  )
                : Column(
                    children: [
                      const Padding(
                        padding: EdgeInsets.fromLTRB(20, 16, 20, 14),
                        child: Text(
                          'Keep product inside the square\nso the name is clear and readable',
                          textAlign: TextAlign.center,
                          style: TextStyle(
                            color: Colors.white,
                            fontSize: 15,
                            fontWeight: FontWeight.w600,
                            height: 1.35,
                          ),
                        ),
                      ),
                      Expanded(
                        child: Center(
                          child: Padding(
                            padding: const EdgeInsets.symmetric(horizontal: 16),
                            child: AspectRatio(
                              aspectRatio: 1,
                              child: LayoutBuilder(
                                builder: (context, constraints) {
                                  // CameraPreview aspectRatio is landscape (w/h); invert for portrait fit.
                                  final rawRatio = controller.value.aspectRatio;
                                  final previewAspect =
                                      rawRatio > 1 ? 1 / rawRatio : rawRatio;
                                  return GestureDetector(
                                    onTapDown: (d) =>
                                        _handleFocus(d, constraints),
                                    child: ClipRRect(
                                      borderRadius: BorderRadius.circular(12),
                                      child: Stack(
                                        fit: StackFit.expand,
                                        children: [
                                          FittedBox(
                                            fit: BoxFit.cover,
                                            child: SizedBox(
                                              width: constraints.maxWidth,
                                              height: constraints.maxWidth /
                                                  previewAspect,
                                              child: CameraPreview(controller),
                                            ),
                                          ),
                                          CustomPaint(
                                            painter: _SquareGuidePainter(),
                                          ),
                                        ],
                                      ),
                                    ),
                                  );
                                },
                              ),
                            ),
                          ),
                        ),
                      ),
                      const Padding(
                        padding: EdgeInsets.only(top: 10),
                        child: Text(
                          'Tap inside the square to focus',
                          style: TextStyle(color: Colors.white60, fontSize: 12),
                        ),
                      ),
                      Padding(
                        padding: const EdgeInsets.symmetric(vertical: 20),
                        child: GestureDetector(
                          onTap: _capturing ? null : _takePhoto,
                          child: Container(
                            width: 74,
                            height: 74,
                            decoration: BoxDecoration(
                              shape: BoxShape.circle,
                              border: Border.all(color: Colors.white, width: 4),
                            ),
                            padding: const EdgeInsets.all(5),
                            child: DecoratedBox(
                              decoration: BoxDecoration(
                                shape: BoxShape.circle,
                                color: _capturing
                                    ? Colors.white54
                                    : Colors.white,
                              ),
                              child: _capturing
                                  ? const Padding(
                                      padding: EdgeInsets.all(14),
                                      child: CircularProgressIndicator(
                                        strokeWidth: 2.5,
                                        color: Colors.black87,
                                      ),
                                    )
                                  : null,
                            ),
                          ),
                        ),
                      ),
                    ],
                  ),
      ),
    );
  }
}

class _SquareGuidePainter extends CustomPainter {
  @override
  void paint(Canvas canvas, Size size) {
    final borderPaint = Paint()
      ..color = Colors.white.withValues(alpha: 0.45)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.5;
    canvas.drawRect(Offset.zero & size, borderPaint);

    final cornerPaint = Paint()
      ..color = Colors.white
      ..style = PaintingStyle.stroke
      ..strokeWidth = 4
      ..strokeCap = StrokeCap.round;

    const len = 30.0;
    const inset = 2.0;
    final r = size.width - inset;
    final b = size.height - inset;

    // Top-left
    canvas.drawLine(const Offset(inset, inset), const Offset(inset + len, inset), cornerPaint);
    canvas.drawLine(const Offset(inset, inset), const Offset(inset, inset + len), cornerPaint);
    // Top-right
    canvas.drawLine(Offset(r, inset), Offset(r - len, inset), cornerPaint);
    canvas.drawLine(Offset(r, inset), Offset(r, inset + len), cornerPaint);
    // Bottom-left
    canvas.drawLine(Offset(inset, b), Offset(inset + len, b), cornerPaint);
    canvas.drawLine(Offset(inset, b), Offset(inset, b - len), cornerPaint);
    // Bottom-right
    canvas.drawLine(Offset(r, b), Offset(r - len, b), cornerPaint);
    canvas.drawLine(Offset(r, b), Offset(r, b - len), cornerPaint);
  }

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => false;
}
