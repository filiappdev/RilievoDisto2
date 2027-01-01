import 'dart:async';
import 'dart:ui' as ui;
import 'package:camera/camera.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';
import '../models/survey_models.dart';
import '../services/crosshair_renderer.dart';
import '../services/platform_capabilities.dart';
import 'crosshair_editor_modal.dart';

class CameraCrosshairResult {
  final String rawImgPath;
  final String burnedImgPath;
  final CrosshairParams params;
  final bool hasPinBurned;

  const CameraCrosshairResult({
    required this.rawImgPath,
    required this.burnedImgPath,
    required this.params,
    this.hasPinBurned = true,
  });
}

Future<CameraCrosshairResult?> showLiveCameraCrosshairModal(
  BuildContext context, {
  required CrosshairParams initialParams,
  required bool isDa,
  String? toPointLabel,
  String? pointLabel,
  String? measureLabel,
}) {
  return showDialog<CameraCrosshairResult>(
    context: context,
    barrierColor: Colors.black,
    useSafeArea: false,
    builder: (_) => CameraCrosshairModal(
      initialParams: initialParams,
      isDa: isDa,
      toPointLabel: toPointLabel,
      pointLabel: pointLabel,
      measureLabel: measureLabel,
    ),
  );
}

class CameraCrosshairModal extends StatefulWidget {
  final CrosshairParams initialParams;
  final bool isDa;
  final String? toPointLabel;
  final String? pointLabel;
  final String? measureLabel;

  const CameraCrosshairModal({
    super.key,
    required this.initialParams,
    required this.isDa,
    this.toPointLabel,
    this.pointLabel,
    this.measureLabel,
  });

  @override
  State<CameraCrosshairModal> createState() => _CameraCrosshairModalState();
}

class _CameraCrosshairModalState extends State<CameraCrosshairModal>
    with WidgetsBindingObserver {
  CameraController? _controller;
  List<CameraDescription> _cameras = const [];
  int _selectedCameraIdx = 0;

  bool _isInitializing = true;
  bool _isCapturing = false;
  bool _showTuningSliders = false;
  bool _showBadge = true;
  String? _errorMsg;

  FlashMode _flashMode = FlashMode.off;
  double _minZoom = 1.0;
  double _maxZoom = 1.0;
  double _currentZoom = 1.0;

  late CrosshairParams _params;
  ui.Image? _reticleImg;
  final ImagePicker _fallbackPicker = ImagePicker();

  String get _effectivePointLabel {
    final explicit = (widget.pointLabel ?? '').trim();
    if (explicit.isNotEmpty) {
      return widget.isDa ? 'DA: $explicit' : 'A: $explicit';
    }
    if (widget.isDa) return 'DA';
    final fallbackTo = (widget.toPointLabel ?? '').trim();
    return fallbackTo.isNotEmpty ? 'A: $fallbackTo' : 'A';
  }

  String get _effectiveMeasureLabel => (widget.measureLabel ?? '').trim();

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _params = widget.initialParams;
    _loadReticle();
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
    final ctrl = _controller;
    if (ctrl == null || !ctrl.value.isInitialized) return;
    if (state == AppLifecycleState.inactive ||
        state == AppLifecycleState.paused) {
      _controller = null;
      ctrl.dispose();
    } else if (state == AppLifecycleState.resumed) {
      _openCameraAt(_selectedCameraIdx);
    }
  }

  Future<void> _loadReticle() async {
    final reticle = await loadTransparentReticleImage();
    if (mounted) {
      setState(() => _reticleImg = reticle);
    }
  }

  Future<void> _initCamera() async {
    if (!supportsLiveCamera) {
      if (mounted) {
        setState(() {
          _isInitializing = false;
          _errorMsg =
              'Anteprima fotocamera dal vivo disponibile su app Android/iOS. Su PC puoi importare una foto da disco e posizionare il pin.';
        });
      }
      return;
    }

    setState(() {
      _isInitializing = true;
      _errorMsg = null;
    });

    try {
      final cams = await availableCameras();
      if (!mounted) return;
      if (cams.isEmpty) {
        setState(() {
          _isInitializing = false;
          _errorMsg = 'Nessuna fotocamera rilevata sul dispositivo.';
        });
        return;
      }
      _cameras = cams;
      int backIdx = cams.indexWhere(
        (c) => c.lensDirection == CameraLensDirection.back,
      );
      _selectedCameraIdx = backIdx >= 0 ? backIdx : 0;
      await _openCameraAt(_selectedCameraIdx);
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _isInitializing = false;
        _errorMsg =
            'Impossibile avviare la fotocamera. Verifica i permessi e riprova.';
      });
    }
  }

  Future<void> _openCameraAt(int index) async {
    if (_cameras.isEmpty || index < 0 || index >= _cameras.length) return;
    final prev = _controller;
    _controller = null;
    if (prev != null) {
      await prev.dispose();
    }

    final nextCtrl = CameraController(
      _cameras[index],
      ResolutionPreset.high,
      enableAudio: false,
      imageFormatGroup: ImageFormatGroup.jpeg,
    );

    try {
      await nextCtrl.initialize();
      await nextCtrl.setFlashMode(_flashMode);
      final minZ = await nextCtrl.getMinZoomLevel();
      final maxZ = await nextCtrl.getMaxZoomLevel();
      if (!mounted) {
        await nextCtrl.dispose();
        return;
      }
      setState(() {
        _controller = nextCtrl;
        _minZoom = minZ;
        _maxZoom = maxZ > 8.0 ? 8.0 : maxZ;
        _currentZoom = minZ;
        _isInitializing = false;
        _errorMsg = null;
      });
    } catch (_) {
      await nextCtrl.dispose();
      if (!mounted) return;
      setState(() {
        _isInitializing = false;
        _errorMsg =
            'Permesso fotocamera negato o fotocamera occupata da un\'altra app.';
      });
    }
  }

  Future<void> _switchCamera() async {
    if (_cameras.length < 2 || _isCapturing) return;
    final nextIdx = (_selectedCameraIdx + 1) % _cameras.length;
    setState(() {
      _selectedCameraIdx = nextIdx;
      _isInitializing = true;
    });
    await _openCameraAt(nextIdx);
  }

  Future<void> _cycleFlash() async {
    final ctrl = _controller;
    if (ctrl == null || !ctrl.value.isInitialized) return;
    final next = switch (_flashMode) {
      FlashMode.off => FlashMode.auto,
      FlashMode.auto => FlashMode.torch,
      FlashMode.torch => FlashMode.off,
      _ => FlashMode.off,
    };
    try {
      await ctrl.setFlashMode(next);
      if (mounted) setState(() => _flashMode = next);
    } catch (_) {
      // Some devices do not support torch/auto flash.
    }
  }

  Future<void> _setZoom(double value) async {
    final ctrl = _controller;
    if (ctrl == null || !ctrl.value.isInitialized) return;
    final clamped = value.clamp(_minZoom, _maxZoom).toDouble();
    try {
      await ctrl.setZoomLevel(clamped);
      if (mounted) setState(() => _currentZoom = clamped);
    } catch (_) {}
  }

  void _updateCrosshairFromLocalPos(Offset pos, Size size) {
    if (size.width <= 0 || size.height <= 0) return;
    final xPct = ((pos.dx / size.width) * 100.0).clamp(2.0, 98.0).toDouble();
    final yPct = ((pos.dy / size.height) * 100.0).clamp(2.0, 98.0).toDouble();
    setState(() {
      _params = _params.copyWith(xPct: xPct, yPct: yPct);
    });
    final ctrl = _controller;
    if (ctrl != null && ctrl.value.isInitialized) {
      final norm = Offset(xPct / 100.0, yPct / 100.0);
      unawaited(
        ctrl.setFocusPoint(norm).catchError((_) {}),
      );
      unawaited(
        ctrl.setExposurePoint(norm).catchError((_) {}),
      );
    }
  }

  Future<void> _capturePhoto() async {
    final ctrl = _controller;
    if (ctrl == null || !ctrl.value.isInitialized || _isCapturing) return;
    setState(() => _isCapturing = true);
    try {
      final xFile = await ctrl.takePicture();
      if (!mounted) return;
      final burned = kIsWeb
          ? null
          : await saveBurnedCrosshairFile(
              xFile.path,
              _params,
              widget.isDa ? 'ref_da' : 'ref_a',
              toPointLabel: _effectivePointLabel,
              measureLabel: _effectiveMeasureLabel,
              isDa: widget.isDa,
              showBadge: _showBadge,
            );
      if (!mounted) return;
      Navigator.of(context).pop(
        CameraCrosshairResult(
          rawImgPath: xFile.path,
          burnedImgPath: burned ?? xFile.path,
          params: _params,
          hasPinBurned: true,
        ),
      );
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('Errore durante lo scatto. Riprova.'),
            duration: Duration(seconds: 2),
          ),
        );
      }
    } finally {
      if (mounted) setState(() => _isCapturing = false);
    }
  }

  Future<void> _fallbackSystemCamera() async {
    final picked = await pickSurveyImage(
      _fallbackPicker,
      preferredSource: ImageSource.camera,
      imageQuality: 90,
    );
    if (picked == null || !mounted) return;
    final editRes = await showCrosshairEditorModal(
      context,
      rawImgPath: picked.path,
      initialParams: _params,
      isDa: widget.isDa,
      toPointLabel: widget.toPointLabel,
      pointLabel: widget.pointLabel,
      measureLabel: widget.measureLabel,
    );
    if (!mounted) return;
    if (editRes != null) {
      Navigator.of(context).pop(
        CameraCrosshairResult(
          rawImgPath: picked.path,
          burnedImgPath: editRes.burnedImgPath ?? picked.path,
          params: editRes.params,
          hasPinBurned: true,
        ),
      );
    } else {
      final burned = kIsWeb
          ? null
          : await saveBurnedCrosshairFile(
              picked.path,
              _params,
              widget.isDa ? 'ref_da' : 'ref_a',
              toPointLabel: _effectivePointLabel,
              measureLabel: _effectiveMeasureLabel,
              isDa: widget.isDa,
              showBadge: _showBadge,
            );
      if (!mounted) return;
      Navigator.of(context).pop(
        CameraCrosshairResult(
          rawImgPath: picked.path,
          burnedImgPath: burned ?? picked.path,
          params: _params,
          hasPinBurned: true,
        ),
      );
    }
  }

  Future<void> _pickGalleryDeferred() async {
    final picked = await pickSurveyImage(
      _fallbackPicker,
      preferredSource: ImageSource.gallery,
      imageQuality: 90,
    );
    if (picked == null || !mounted) return;
    Navigator.of(context).pop(
      CameraCrosshairResult(
        rawImgPath: picked.path,
        burnedImgPath: picked.path,
        params: _params,
        hasPinBurned: false,
      ),
    );
  }

  double _previewAspectRatio(CameraController ctrl) {
    final rawRatio = ctrl.value.aspectRatio;
    if (rawRatio <= 0) return 3 / 4;
    // CameraController returns landscape ratio; invert in portrait orientation.
    final isPortrait =
        MediaQuery.of(context).orientation == Orientation.portrait;
    if (isPortrait) {
      return rawRatio > 1.0 ? (1.0 / rawRatio) : rawRatio;
    }
    return rawRatio < 1.0 ? (1.0 / rawRatio) : rawRatio;
  }

  @override
  Widget build(BuildContext context) {
    final headerPoint = widget.isDa
        ? ((widget.pointLabel ?? '').trim().isNotEmpty
            ? widget.pointLabel!.trim()
            : 'DAL PUNTO')
        : (((widget.pointLabel ?? widget.toPointLabel ?? '').trim().isNotEmpty)
            ? (widget.pointLabel ?? widget.toPointLabel)!.trim()
            : 'AL PUNTO');
    final titleText = widget.isDa
        ? '5. Scatta · $headerPoint'
        : '6. Scatta · $headerPoint';
    final flashIcon = switch (_flashMode) {
      FlashMode.auto => Icons.flash_auto,
      FlashMode.torch => Icons.flash_on,
      _ => Icons.flash_off,
    };
    final angleSign = _params.angleDeg >= 0 ? '+' : '';
    final ctrl = _controller;

    return Dialog.fullscreen(
      backgroundColor: Colors.black,
      child: Scaffold(
        backgroundColor: Colors.black,
        appBar: AppBar(
          backgroundColor: Colors.black,
          foregroundColor: Colors.white,
          surfaceTintColor: Colors.transparent,
          leading: IconButton(
            icon: const Icon(Icons.close),
            onPressed: _isCapturing ? null : () => Navigator.of(context).pop(),
            tooltip: 'Chiudi fotocamera',
          ),
          title: Text(
            titleText,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w700),
          ),
          actions: [
            IconButton(
              icon: Icon(
                flashIcon,
                color: _flashMode == FlashMode.off
                    ? Colors.white70
                    : const Color(0xFFFBBF24),
              ),
              tooltip: 'Flash',
              onPressed: (ctrl != null && ctrl.value.isInitialized)
                  ? _cycleFlash
                  : null,
            ),
            if (_cameras.length > 1)
              IconButton(
                icon: const Icon(Icons.cameraswitch_outlined),
                tooltip: 'Cambia camera',
                onPressed: _isCapturing ? null : _switchCamera,
              ),
            Padding(
              padding: const EdgeInsets.only(right: 8),
              child: FilterChip(
                selected: _showBadge,
                onSelected: (v) => setState(() => _showBadge = v),
                visualDensity: VisualDensity.compact,
                backgroundColor: const Color(0xFF292524),
                selectedColor: const Color(0xFF6E8B6B),
                checkmarkColor: Colors.white,
                labelStyle: const TextStyle(
                  color: Colors.white,
                  fontSize: 11,
                  fontWeight: FontWeight.w700,
                ),
                label: const Text('Quota'),
              ),
            ),
          ],
        ),
        body: SafeArea(
          top: false,
          child: Column(
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(12, 0, 12, 6),
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    const Flexible(
                      child: Text(
                        'Inquadra il punto sul reticolo (tocca/trascina per spostarlo)',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style:
                            TextStyle(color: Color(0xFFD6D3D1), fontSize: 11.5),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Container(
                      padding: const EdgeInsets.symmetric(
                          horizontal: 7, vertical: 2),
                      decoration: BoxDecoration(
                        color: const Color(0xFF292524),
                        borderRadius: BorderRadius.circular(6),
                      ),
                      child: Text(
                        '${_params.xPct.toStringAsFixed(0)}% · ${_params.yPct.toStringAsFixed(0)}%',
                        style: const TextStyle(
                          fontFamily: 'monospace',
                          fontSize: 10.5,
                          fontWeight: FontWeight.w700,
                          color: Color(0xFFACB9A6),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
              Expanded(
                child: Center(
                  child: _isInitializing
                      ? const CircularProgressIndicator(
                          color: Color(0xFFEA580C),
                        )
                      : (_errorMsg != null ||
                              ctrl == null ||
                              !ctrl.value.isInitialized)
                          ? Padding(
                              padding: const EdgeInsets.all(24),
                              child: Column(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  const Icon(
                                    Icons.videocam_off_outlined,
                                    size: 48,
                                    color: Colors.white54,
                                  ),
                                  const SizedBox(height: 12),
                                  Text(
                                    _errorMsg ??
                                        'Fotocamera non disponibile in questo momento.',
                                    textAlign: TextAlign.center,
                                    style: const TextStyle(
                                      color: Colors.white70,
                                      fontSize: 13.5,
                                    ),
                                  ),
                                  const SizedBox(height: 18),
                                  FilledButton.icon(
                                    style: FilledButton.styleFrom(
                                      backgroundColor: const Color(0xFFEA580C),
                                    ),
                                    onPressed: _fallbackSystemCamera,
                                    icon: const Icon(Icons.camera_alt_outlined),
                                    label: const Text(
                                      'Apri fotocamera di sistema',
                                    ),
                                  ),
                                  const SizedBox(height: 10),
                                  OutlinedButton.icon(
                                    style: OutlinedButton.styleFrom(
                                      foregroundColor: Colors.white,
                                      side: const BorderSide(
                                          color: Colors.white38),
                                    ),
                                    onPressed: _pickGalleryDeferred,
                                    icon: const Icon(
                                        Icons.photo_library_outlined),
                                    label: const Text(
                                      'Scegli da galleria (reticolo dopo)',
                                    ),
                                  ),
                                ],
                              ),
                            )
                          : Padding(
                              padding: const EdgeInsets.all(6),
                              child: AspectRatio(
                                aspectRatio: _previewAspectRatio(ctrl),
                                child: LayoutBuilder(
                                  builder: (context, constraints) {
                                    final size = Size(
                                      constraints.maxWidth,
                                      constraints.maxHeight,
                                    );
                                    return Container(
                                      decoration: BoxDecoration(
                                        borderRadius: BorderRadius.circular(14),
                                        border: Border.all(
                                          color: widget.isDa
                                              ? const Color(0xFF2563EB)
                                              : const Color(0xFFDC2626),
                                          width: 2,
                                        ),
                                      ),
                                      clipBehavior: Clip.antiAlias,
                                      child: GestureDetector(
                                        behavior: HitTestBehavior.opaque,
                                        onTapDown: (d) =>
                                            _updateCrosshairFromLocalPos(
                                                d.localPosition, size),
                                        onPanStart: (d) =>
                                            _updateCrosshairFromLocalPos(
                                                d.localPosition, size),
                                        onPanUpdate: (d) =>
                                            _updateCrosshairFromLocalPos(
                                                d.localPosition, size),
                                        child: Stack(
                                          fit: StackFit.expand,
                                          children: [
                                            CameraPreview(ctrl),
                                            IgnorePointer(
                                              child: CustomPaint(
                                                painter: _LiveCrosshairPainter(
                                                  params: _params,
                                                  reticle: _reticleImg,
                                                  pointLabel:
                                                      _effectivePointLabel,
                                                  measureLabel:
                                                      _effectiveMeasureLabel,
                                                  isDa: widget.isDa,
                                                  showBadge: _showBadge,
                                                ),
                                              ),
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
              if (ctrl != null && ctrl.value.isInitialized)
                Container(
                  decoration: const BoxDecoration(
                    color: Color(0xFF1C1917),
                    borderRadius:
                        BorderRadius.vertical(top: Radius.circular(20)),
                  ),
                  padding: const EdgeInsets.fromLTRB(16, 10, 16, 14),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      if (_showTuningSliders) ...[
                        Row(
                          children: [
                            Expanded(
                              child: _CompactSlider(
                                label: 'Scala',
                                valueText:
                                    '${_params.scale.toStringAsFixed(1)}x',
                                value: _params.scale.clamp(0.4, 2.2),
                                min: 0.4,
                                max: 2.2,
                                onChanged: (v) => setState(
                                    () => _params = _params.copyWith(scale: v)),
                              ),
                            ),
                            const SizedBox(width: 12),
                            Expanded(
                              child: _CompactSlider(
                                label: 'Angolo',
                                valueText:
                                    '$angleSign${_params.angleDeg.toStringAsFixed(0)}°',
                                value: _params.angleDeg.clamp(-45.0, 45.0),
                                min: -45.0,
                                max: 45.0,
                                onChanged: (v) => setState(() =>
                                    _params = _params.copyWith(angleDeg: v)),
                              ),
                            ),
                          ],
                        ),
                        if (_maxZoom > _minZoom + 0.05) ...[
                          const SizedBox(height: 2),
                          _CompactSlider(
                            label: 'Zoom',
                            valueText: '${_currentZoom.toStringAsFixed(1)}x',
                            value: _currentZoom.clamp(_minZoom, _maxZoom),
                            min: _minZoom,
                            max: _maxZoom,
                            onChanged: _setZoom,
                          ),
                        ],
                        const SizedBox(height: 8),
                      ],
                      Row(
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: [
                          IconButton.filledTonal(
                            style: IconButton.styleFrom(
                              backgroundColor: const Color(0xFF292524),
                              foregroundColor: Colors.white,
                            ),
                            tooltip: 'Reticolo e Zoom',
                            onPressed: () => setState(() =>
                                _showTuningSliders = !_showTuningSliders),
                            icon: Icon(
                              _showTuningSliders
                                  ? Icons.tune
                                  : Icons.tune_outlined,
                              color: _showTuningSliders
                                  ? const Color(0xFFFB923C)
                                  : Colors.white,
                            ),
                          ),
                          IconButton.filledTonal(
                            style: IconButton.styleFrom(
                              backgroundColor: const Color(0xFF292524),
                              foregroundColor: Colors.white,
                            ),
                            tooltip: 'Centra reticolo',
                            onPressed: () => setState(
                              () => _params = defaultCrosshairParams,
                            ),
                            icon: const Icon(Icons.gps_fixed),
                          ),
                          // Big Shutter button
                          GestureDetector(
                            onTap: _isCapturing ? null : _capturePhoto,
                            child: Container(
                              width: 72,
                              height: 72,
                              padding: const EdgeInsets.all(4),
                              decoration: BoxDecoration(
                                shape: BoxShape.circle,
                                border: Border.all(
                                  color: Colors.white,
                                  width: 3.5,
                                ),
                              ),
                              child: Container(
                                decoration: BoxDecoration(
                                  shape: BoxShape.circle,
                                  color: _isCapturing
                                      ? Colors.grey
                                      : const Color(0xFFEA580C),
                                ),
                                child: _isCapturing
                                    ? const Center(
                                        child: SizedBox(
                                          width: 24,
                                          height: 24,
                                          child: CircularProgressIndicator(
                                            strokeWidth: 2.5,
                                            color: Colors.white,
                                          ),
                                        ),
                                      )
                                    : const Icon(
                                        Icons.camera_alt,
                                        color: Colors.white,
                                        size: 28,
                                      ),
                              ),
                            ),
                          ),
                          IconButton.filledTonal(
                            style: IconButton.styleFrom(
                              backgroundColor: const Color(0xFF292524),
                              foregroundColor: Colors.white,
                            ),
                            tooltip: 'Galleria (metti reticolo dopo)',
                            onPressed:
                                _isCapturing ? null : _pickGalleryDeferred,
                            icon: const Icon(Icons.photo_library_outlined),
                          ),
                          IconButton.filledTonal(
                            style: IconButton.styleFrom(
                              backgroundColor: const Color(0xFF292524),
                              foregroundColor: Colors.white,
                            ),
                            tooltip: 'Annulla',
                            onPressed: _isCapturing
                                ? null
                                : () => Navigator.of(context).pop(),
                            icon: const Icon(Icons.close),
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}

class _LiveCrosshairPainter extends CustomPainter {
  final CrosshairParams params;
  final ui.Image? reticle;
  final String pointLabel;
  final String measureLabel;
  final bool isDa;
  final bool showBadge;

  const _LiveCrosshairPainter({
    required this.params,
    required this.reticle,
    required this.pointLabel,
    required this.measureLabel,
    required this.isDa,
    required this.showBadge,
  });

  @override
  void paint(Canvas canvas, Size size) {
    // Subtle center framing guides for aiming precision
    final guidePaint = Paint()
      ..color = Colors.white.withAlpha(65)
      ..strokeWidth = 0.8;
    canvas.drawLine(
      Offset(size.width / 2, 0),
      Offset(size.width / 2, size.height),
      guidePaint,
    );
    canvas.drawLine(
      Offset(0, size.height / 2),
      Offset(size.width, size.height / 2),
      guidePaint,
    );

    drawCrosshairOverlay(
      canvas,
      size,
      params,
      reticle,
      pointLabel: pointLabel,
      measureLabel: measureLabel,
      isDa: isDa,
      showBadge: showBadge,
    );
  }

  @override
  bool shouldRepaint(covariant _LiveCrosshairPainter oldDelegate) =>
      oldDelegate.params != params ||
      oldDelegate.reticle != reticle ||
      oldDelegate.pointLabel != pointLabel ||
      oldDelegate.measureLabel != measureLabel ||
      oldDelegate.isDa != isDa ||
      oldDelegate.showBadge != showBadge;
}

class _CompactSlider extends StatelessWidget {
  final String label;
  final String valueText;
  final double value;
  final double min;
  final double max;
  final ValueChanged<double> onChanged;

  const _CompactSlider({
    required this.label,
    required this.valueText,
    required this.value,
    required this.min,
    required this.max,
    required this.onChanged,
  });

  @override
  Widget build(BuildContext context) {
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            Text(
              label,
              style: const TextStyle(
                color: Color(0xFFD6D3D1),
                fontSize: 10.5,
                fontWeight: FontWeight.w700,
              ),
            ),
            Text(
              valueText,
              style: const TextStyle(
                color: Color(0xFFFB923C),
                fontFamily: 'monospace',
                fontSize: 10.5,
                fontWeight: FontWeight.w700,
              ),
            ),
          ],
        ),
        SliderTheme(
          data: SliderTheme.of(context).copyWith(
            activeTrackColor: const Color(0xFFEA580C),
            thumbColor: const Color(0xFFFB923C),
            inactiveTrackColor: const Color(0xFF44403C),
            trackHeight: 3.5,
            thumbShape: const RoundSliderThumbShape(enabledThumbRadius: 6.5),
            overlayShape: const RoundSliderOverlayShape(overlayRadius: 12),
          ),
          child: Slider(
            value: value,
            min: min,
            max: max,
            onChanged: onChanged,
          ),
        ),
      ],
    );
  }
}
