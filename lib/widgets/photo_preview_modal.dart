import 'dart:io';
import 'package:flutter/material.dart';

Future<void> showPhotoPreviewModal(
  BuildContext context, {
  required String imagePath,
  required String title,
}) {
  return showDialog<void>(
    context: context,
    barrierColor: Colors.black,
    useSafeArea: false,
    builder: (_) => PhotoPreviewModal(
      imagePath: imagePath,
      title: title,
    ),
  );
}

class PhotoPreviewModal extends StatefulWidget {
  final String imagePath;
  final String title;

  const PhotoPreviewModal({
    super.key,
    required this.imagePath,
    required this.title,
  });

  @override
  State<PhotoPreviewModal> createState() => _PhotoPreviewModalState();
}

class _PhotoPreviewModalState extends State<PhotoPreviewModal> {
  final TransformationController _transformController =
      TransformationController();
  double _currentScale = 1.0;

  @override
  void dispose() {
    _transformController.dispose();
    super.dispose();
  }

  void _setScale(double nextScale) {
    final clamped = nextScale.clamp(1.0, 5.0).toDouble();
    setState(() {
      _currentScale = clamped;
      _transformController.value = Matrix4.identity()..scale(clamped);
    });
  }

  Widget _buildImage() {
    final path = widget.imagePath;
    if (path.startsWith('assets/')) {
      return Image.asset(path, fit: BoxFit.contain);
    }
    final file = File(path);
    if (file.existsSync()) {
      return Image.file(file, fit: BoxFit.contain);
    }
    return const Center(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(Icons.broken_image_outlined, size: 48, color: Colors.white54),
          SizedBox(height: 8),
          Text(
            'Immagine non disponibile sul dispositivo',
            style: TextStyle(color: Colors.white70, fontSize: 13),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Dialog.fullscreen(
      backgroundColor: Colors.black,
      child: Scaffold(
        backgroundColor: Colors.black,
        appBar: AppBar(
          backgroundColor: Colors.black,
          foregroundColor: Colors.white,
          surfaceTintColor: Colors.transparent,
          automaticallyImplyLeading: false,
          title: Text(
            widget.title,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w700),
          ),
          actions: [
            IconButton(
              onPressed: () => _setScale(_currentScale - 0.5),
              tooltip: 'Riduci zoom',
              icon: const Icon(Icons.zoom_out),
            ),
            IconButton(
              onPressed: () => _setScale(_currentScale + 0.5),
              tooltip: 'Aumenta zoom',
              icon: const Icon(Icons.zoom_in),
            ),
            IconButton(
              onPressed: () => _setScale(1.0),
              tooltip: 'Ripristina zoom',
              icon: const Icon(Icons.fullscreen),
            ),
            IconButton(
              onPressed: () => Navigator.of(context).pop(),
              tooltip: 'Chiudi anteprima',
              icon: const Icon(Icons.close),
            ),
          ],
        ),
        body: SafeArea(
          top: false,
          child: InteractiveViewer(
            transformationController: _transformController,
            minScale: 1.0,
            maxScale: 5.0,
            onInteractionEnd: (_) {
              final s = _transformController.value.getMaxScaleOnAxis();
              if (mounted) setState(() => _currentScale = s);
            },
            child: Center(
              child: Padding(
                padding: const EdgeInsets.all(8),
                child: _buildImage(),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
