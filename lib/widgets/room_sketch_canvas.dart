import 'dart:io';
import 'dart:math' as math;
import 'dart:ui' as ui;
import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';
import '../models/survey_models.dart';
import '../services/crosshair_renderer.dart';
import '../services/internal_geometry.dart';
import 'photo_preview_modal.dart';

class RoomSketchCanvas extends StatefulWidget {
  final InternalRoom room;
  final String? activeWallId;
  final bool isDarkTheme;
  final bool isClosed;
  final ValueChanged<List<RoomSketchVertex>> onChangeVertices;
  final ValueChanged<String> onSelectWall;
  final VoidCallback onPickPhoto;
  final ValueChanged<ImageSource>? onPickPhotoWithSource;
  final ValueChanged<({double zoom, double panX, double panY})>
      onUpdatePhotoTransform;
  final VoidCallback onClearPhoto;

  const RoomSketchCanvas({
    super.key,
    required this.room,
    required this.activeWallId,
    required this.isDarkTheme,
    this.isClosed = false,
    required this.onChangeVertices,
    required this.onSelectWall,
    required this.onPickPhoto,
    this.onPickPhotoWithSource,
    required this.onUpdatePhotoTransform,
    required this.onClearPhoto,
  });

  @override
  State<RoomSketchCanvas> createState() => _RoomSketchCanvasState();
}

class _RoomSketchCanvasState extends State<RoomSketchCanvas> {
  static const double _minZoom = 0.5;
  static const double _maxZoom = 6.0;

  int? _draggingVertexIdx;
  Offset? _dragFingerLocal;
  bool _isFreehandDrawing = false;
  bool _isPinchingOrPanningPhoto = false;
  bool _photoLocked = false;
  bool _panPhotoToolActive = false;
  bool _canvasExpanded = false;

  // Live transform state kept local during gestures for 60fps smoothness
  double _liveZoom = 1.0;
  double _livePanX = 0.0;
  double _livePanY = 0.0;
  bool _isGestureActive = false;

  // Gesture baseline
  double _startZoom = 1.0;
  double _startPanX = 0.0;
  double _startPanY = 0.0;
  Offset _startFocalLocal = Offset.zero;

  List<Offset> _freehandStroke = [];
  ui.Image? _decodedPhoto;
  String? _decodedPhotoPath;

  @override
  void initState() {
    super.initState();
    _syncTransformFromRoom();
    _syncPhotoImage();
  }

  void _syncTransformFromRoom() {
    _liveZoom = widget.room.photoZoom.clamp(_minZoom, _maxZoom).toDouble();
    _livePanX = widget.room.photoPanX;
    _livePanY = widget.room.photoPanY;
  }

  void _commitTransform({double? zoom, double? panX, double? panY}) {
    final z = (zoom ?? _liveZoom).clamp(_minZoom, _maxZoom).toDouble();
    final px = panX ?? _livePanX;
    final py = panY ?? _livePanY;
    setState(() {
      _liveZoom = z;
      _livePanX = px;
      _livePanY = py;
    });
    widget.onUpdatePhotoTransform((zoom: z, panX: px, panY: py));
  }

  @override
  void didUpdateWidget(covariant RoomSketchCanvas oldWidget) {
    super.didUpdateWidget(oldWidget);
    final photoChanged =
        oldWidget.room.sketchPhotoPath != widget.room.sketchPhotoPath;
    if (photoChanged) {
      _photoLocked = false;
      _syncPhotoImage();
    }
    if (!_isGestureActive &&
        (oldWidget.room.id != widget.room.id ||
            photoChanged ||
            oldWidget.room.photoZoom != widget.room.photoZoom ||
            oldWidget.room.photoPanX != widget.room.photoPanX ||
            oldWidget.room.photoPanY != widget.room.photoPanY)) {
      _syncTransformFromRoom();
    }
  }

  Future<void> _syncPhotoImage() async {
    final path = widget.room.sketchPhotoPath;
    if (path == null || path.isEmpty || !File(path).existsSync()) {
      if (mounted && _decodedPhoto != null) {
        setState(() {
          _decodedPhoto = null;
          _decodedPhotoPath = null;
        });
      }
      return;
    }
    if (path == _decodedPhotoPath && _decodedPhoto != null) return;
    final img = await decodeFileUiImage(path);
    if (mounted && widget.room.sketchPhotoPath == path) {
      setState(() {
        _decodedPhoto = img;
        _decodedPhotoPath = path;
      });
    } else {
      img?.dispose();
    }
  }

  List<RoomSketchVertex> _relabeled(List<RoomSketchVertex> raw) {
    return List.generate(raw.length, (i) {
      final code = 65 + (i % 26);
      return raw[i].copyWith(label: String.fromCharCode(code));
    });
  }

  void _addVertex() {
    if (widget.isClosed) return;
    final verts = widget.room.sketchVertices;
    if (verts.length >= 12) return;
    int insertAfter = 0;
    if (widget.activeWallId != null) {
      final idx =
          widget.room.walls.indexWhere((w) => w.id == widget.activeWallId);
      if (idx >= 0 && idx < verts.length) insertAfter = idx;
    }
    final a = verts[insertAfter];
    final b = verts[(insertAfter + 1) % verts.length];
    final next = [...verts];
    next.insert(
      insertAfter + 1,
      RoomSketchVertex(
        id: makeInternalId('vx'),
        label: 'X',
        xPct: ((a.xPct + b.xPct) / 2.0).clamp(6.0, 94.0).toDouble(),
        yPct: ((a.yPct + b.yPct) / 2.0).clamp(6.0, 94.0).toDouble(),
      ),
    );
    widget.onChangeVertices(_relabeled(next));
  }

  void _removeVertex() {
    if (widget.isClosed) return;
    final verts = widget.room.sketchVertices;
    if (verts.length <= 3) return;
    int removeIdx = verts.length - 1;
    if (widget.activeWallId != null) {
      final wIdx =
          widget.room.walls.indexWhere((w) => w.id == widget.activeWallId);
      if (wIdx >= 0 && wIdx < verts.length) {
        removeIdx = (wIdx + 1) % verts.length;
      }
    }
    final next = [...verts]..removeAt(removeIdx);
    widget.onChangeVertices(_relabeled(next));
  }

  void _forceNormalizeClose() {
    if (widget.isClosed) return;
    final rawPts = widget.room.sketchVertices
        .map((v) => Point2D(v.xPct, v.yPct))
        .toList();
    if (_freehandStroke.length >= 8) {
      final normalized = normalizeFreehandStrokeToVertices(
        _freehandStroke.map((o) => Point2D(o.dx, o.dy)).toList(),
        360,
        280,
      );
      widget.onChangeVertices(_relabeled(normalized));
      return;
    }
    final simplified = simplifyPointsRDP(rawPts, 2.2);
    if (simplified.length >= 3) {
      final next = List.generate(
        simplified.length,
        (i) => RoomSketchVertex(
          id: i < widget.room.sketchVertices.length
              ? widget.room.sketchVertices[i].id
              : makeInternalId('vx'),
          label: String.fromCharCode(65 + (i % 26)),
          xPct: simplified[i].x.clamp(6.0, 94.0).toDouble(),
          yPct: simplified[i].y.clamp(6.0, 94.0).toDouble(),
        ),
      );
      widget.onChangeVertices(_relabeled(next));
    }
  }

  void _onScaleStart(ScaleStartDetails details, Size size) {
    final pos = details.localFocalPoint;
    final verts = widget.room.sketchVertices;
    final isPhotoMode = widget.room.sketchMode == 'PHOTO';
    final hasPhoto = widget.room.sketchPhotoPath != null &&
        widget.room.sketchPhotoPath!.isNotEmpty &&
        File(widget.room.sketchPhotoPath!).existsSync();

    _isGestureActive = true;
    _startZoom = _liveZoom;
    _startPanX = _livePanX;
    _startPanY = _livePanY;
    _startFocalLocal = pos;

    // Two-finger pinch-zoom & pan always moves the photo when unlocked
    if (isPhotoMode && hasPhoto && !_photoLocked && details.pointerCount >= 2) {
      setState(() {
        _draggingVertexIdx = null;
        _dragFingerLocal = null;
        _isFreehandDrawing = false;
        _isPinchingOrPanningPhoto = true;
      });
      return;
    }

    if (!(isPhotoMode && _panPhotoToolActive && !_photoLocked) &&
        !widget.isClosed) {
      int? hitIdx;
      double bestDist = 32.0;
      for (int i = 0; i < verts.length; i++) {
        final vx = (verts[i].xPct / 100.0) * size.width;
        final vy = (verts[i].yPct / 100.0) * size.height;
        final dx = pos.dx - vx;
        final dy = pos.dy - vy;
        final d = math.sqrt(dx * dx + dy * dy);
        if (d < bestDist) {
          bestDist = d;
          hitIdx = i;
        }
      }

      if (hitIdx != null) {
        setState(() {
          _draggingVertexIdx = hitIdx;
          _dragFingerLocal = pos;
          _isFreehandDrawing = false;
          _isPinchingOrPanningPhoto = false;
        });
        return;
      }
    }

    if (isPhotoMode && hasPhoto && !_photoLocked) {
      setState(() {
        _isPinchingOrPanningPhoto = true;
      });
      return;
    }

    if (widget.room.sketchMode == 'DRAW' && !widget.isClosed) {
      setState(() {
        _isFreehandDrawing = true;
        _freehandStroke = [pos];
      });
    }
  }

  void _onScaleUpdate(ScaleUpdateDetails details, Size size) {
    final pos = details.localFocalPoint;
    final isPhotoMode = widget.room.sketchMode == 'PHOTO';
    final hasPhoto = widget.room.sketchPhotoPath != null &&
        widget.room.sketchPhotoPath!.isNotEmpty &&
        File(widget.room.sketchPhotoPath!).existsSync();

    // Seamlessly switch to two-finger photo pinch if a second finger lands
    if (isPhotoMode &&
        hasPhoto &&
        !_photoLocked &&
        details.pointerCount >= 2 &&
        !_isPinchingOrPanningPhoto) {
      setState(() {
        _draggingVertexIdx = null;
        _dragFingerLocal = null;
        _isFreehandDrawing = false;
        _isPinchingOrPanningPhoto = true;
        _startZoom = _liveZoom;
        _startPanX = _livePanX;
        _startPanY = _livePanY;
        _startFocalLocal = pos;
      });
    }

    if (_draggingVertexIdx != null) {
      final idx = _draggingVertexIdx!;
      final xPct =
          ((pos.dx / size.width) * 100.0).clamp(4.0, 96.0).toDouble();
      final yPct =
          ((pos.dy / size.height) * 100.0).clamp(4.0, 96.0).toDouble();
      final next = [...widget.room.sketchVertices];
      next[idx] = next[idx].copyWith(xPct: xPct, yPct: yPct);
      setState(() => _dragFingerLocal = pos);
      widget.onChangeVertices(next);
      return;
    }

    if (_isPinchingOrPanningPhoto) {
      final center = Offset(size.width / 2.0, size.height / 2.0);
      final nextZoom =
          (_startZoom * details.scale).clamp(_minZoom, _maxZoom).toDouble();
      final ratio = _startZoom > 0 ? nextZoom / _startZoom : 1.0;
      // Keep the image point under _startFocalLocal pinned to current focal point
      final nextPanX = (pos.dx - center.dx) -
          ratio * ((_startFocalLocal.dx - center.dx) - _startPanX);
      final nextPanY = (pos.dy - center.dy) -
          ratio * ((_startFocalLocal.dy - center.dy) - _startPanY);
      setState(() {
        _liveZoom = nextZoom;
        _livePanX = nextPanX;
        _livePanY = nextPanY;
      });
      return;
    }

    if (_isFreehandDrawing) {
      setState(() => _freehandStroke = [..._freehandStroke, pos]);
    }
  }

  void _onScaleEnd(ScaleEndDetails details, Size size) {
    final wasPhotoGesture = _isPinchingOrPanningPhoto;
    if (_isFreehandDrawing && _freehandStroke.length >= 8) {
      final normalized = normalizeFreehandStrokeToVertices(
        _freehandStroke.map((o) => Point2D(o.dx, o.dy)).toList(),
        size.width,
        size.height,
      );
      if (normalized.length >= 3) {
        widget.onChangeVertices(_relabeled(normalized));
      }
    }
    _isGestureActive = false;
    setState(() {
      _draggingVertexIdx = null;
      _dragFingerLocal = null;
      _isFreehandDrawing = false;
      _isPinchingOrPanningPhoto = false;
      _freehandStroke = [];
    });
    if (wasPhotoGesture) {
      _commitTransform();
    }
  }

  void _onDoubleTapPhoto(Size size) {
    if (widget.room.sketchMode != 'PHOTO' || _photoLocked) return;
    if ((_liveZoom - 1.0).abs() > 0.15) {
      _commitTransform(zoom: 1.0, panX: 0.0, panY: 0.0);
    } else {
      _commitTransform(zoom: 2.2, panX: _livePanX, panY: _livePanY);
    }
  }

  void _handleTapDown(TapDownDetails details, Size size) {
    final pos = details.localPosition;
    final verts = widget.room.sketchVertices;
    final walls = widget.room.walls;
    for (int i = 0; i < verts.length && i < walls.length; i++) {
      final a = Point2D((verts[i].xPct / 100.0) * size.width,
          (verts[i].yPct / 100.0) * size.height);
      final b = Point2D(
          (verts[(i + 1) % verts.length].xPct / 100.0) * size.width,
          (verts[(i + 1) % verts.length].yPct / 100.0) * size.height);
      final proj = projectPointOntoSegment(Point2D(pos.dx, pos.dy), a, b);
      if (proj.dist < 18.0) {
        widget.onSelectWall(walls[i].id);
        return;
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final isDark = widget.isDarkTheme;
    final isPhotoMode = widget.room.sketchMode == 'PHOTO';
    final hasPhoto = widget.room.sketchPhotoPath != null &&
        widget.room.sketchPhotoPath!.isNotEmpty &&
        File(widget.room.sketchPhotoPath!).existsSync();

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        // Toolbar
        Wrap(
          spacing: 6,
          runSpacing: 6,
          children: [
            if (!isPhotoMode) ...[
              _SmallToolBtn(
                icon: Icons.polyline,
                label: 'Chiudi stanza',
                accent: true,
                onTap: widget.isClosed ? null : _forceNormalizeClose,
              ),
              _SmallToolBtn(
                icon: Icons.crop_square,
                label: '4 Angoli',
                onTap: widget.isClosed
                    ? null
                    : () => widget
                        .onChangeVertices(getDefaultRectangularVertices()),
              ),
              _SmallToolBtn(
                icon: Icons.turn_right,
                label: 'A "L"',
                onTap: widget.isClosed
                    ? null
                    : () => widget.onChangeVertices(getDefaultLShapedVertices()),
              ),
            ],
            _SmallToolBtn(
              icon: Icons.add_circle_outline,
              label: '+ Vertice',
              onTap: (!widget.isClosed &&
                      widget.room.sketchVertices.length < 12)
                  ? _addVertex
                  : null,
            ),
            _SmallToolBtn(
              icon: Icons.remove_circle_outline,
              label: '- Vertice',
              onTap: (!widget.isClosed &&
                      widget.room.sketchVertices.length > 3)
                  ? _removeVertex
                  : null,
            ),
            if (isPhotoMode) ...[
              if (!hasPhoto) ...[
                _SmallToolBtn(
                  icon: Icons.camera_alt_outlined,
                  label: 'Fotocamera',
                  accent: true,
                  onTap: widget.isClosed
                      ? null
                      : () => widget.onPickPhotoWithSource != null
                          ? widget.onPickPhotoWithSource!(ImageSource.camera)
                          : widget.onPickPhoto(),
                ),
                _SmallToolBtn(
                  icon: Icons.photo_library_outlined,
                  label: 'Galleria',
                  accent: true,
                  onTap: widget.isClosed
                      ? null
                      : () => widget.onPickPhotoWithSource != null
                          ? widget.onPickPhotoWithSource!(ImageSource.gallery)
                          : widget.onPickPhoto(),
                ),
              ] else ...[
                _SmallToolBtn(
                  icon: _panPhotoToolActive
                      ? Icons.pan_tool_outlined
                      : Icons.gps_fixed,
                  label: _panPhotoToolActive ? 'Sposta foto' : 'Vertici',
                  accent: _panPhotoToolActive,
                  onTap: _photoLocked
                      ? null
                      : () => setState(
                          () => _panPhotoToolActive = !_panPhotoToolActive),
                ),
                _SmallToolBtn(
                  icon: _photoLocked ? Icons.lock : Icons.lock_open,
                  label: _photoLocked ? 'Sblocca' : 'Blocca',
                  onTap: () => setState(() {
                    _photoLocked = !_photoLocked;
                    if (_photoLocked) _panPhotoToolActive = false;
                  }),
                ),
                _SmallToolBtn(
                  icon: Icons.photo_camera_outlined,
                  label: 'Cambia',
                  onTap: widget.isClosed ? null : widget.onPickPhoto,
                ),
                _SmallToolBtn(
                  icon: _canvasExpanded
                      ? Icons.unfold_less
                      : Icons.unfold_more,
                  label: _canvasExpanded ? 'Riduci' : 'Espandi',
                  onTap: () =>
                      setState(() => _canvasExpanded = !_canvasExpanded),
                ),
                _SmallToolBtn(
                  icon: Icons.open_in_full,
                  label: 'Schermo intero',
                  onTap: () => showPhotoPreviewModal(
                    context,
                    imagePath: widget.room.sketchPhotoPath!,
                    title: 'Foto ${widget.room.name}',
                  ),
                ),
              ],
            ],
          ],
        ),
        if (isPhotoMode && hasPhoto) ...[
          const SizedBox(height: 6),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
            decoration: BoxDecoration(
              color: isDark ? const Color(0xFF28231E) : const Color(0xFFF1EFEA),
              borderRadius: BorderRadius.circular(10),
              border: Border.all(
                color: isDark
                    ? const Color(0xFF3A342E)
                    : const Color(0xFFD6D1C7),
              ),
            ),
            child: Row(
              children: [
                IconButton(
                  visualDensity: VisualDensity.compact,
                  padding: EdgeInsets.zero,
                  constraints:
                      const BoxConstraints(minWidth: 30, minHeight: 30),
                  tooltip: 'Riduci zoom',
                  onPressed: _photoLocked
                      ? null
                      : () => _commitTransform(zoom: _liveZoom - 0.25),
                  icon: const Icon(Icons.zoom_out, size: 18),
                ),
                Expanded(
                  child: SliderTheme(
                    data: SliderTheme.of(context).copyWith(
                      activeTrackColor: const Color(0xFFE30613),
                      thumbColor: const Color(0xFFE30613),
                      trackHeight: 3.5,
                      thumbShape:
                          const RoundSliderThumbShape(enabledThumbRadius: 7),
                      overlayShape:
                          const RoundSliderOverlayShape(overlayRadius: 14),
                    ),
                    child: Slider(
                      value: _liveZoom.clamp(_minZoom, _maxZoom),
                      min: _minZoom,
                      max: _maxZoom,
                      onChanged: _photoLocked
                          ? null
                          : (v) => setState(() => _liveZoom = v),
                      onChangeEnd: _photoLocked
                          ? null
                          : (v) => _commitTransform(zoom: v),
                    ),
                  ),
                ),
                IconButton(
                  visualDensity: VisualDensity.compact,
                  padding: EdgeInsets.zero,
                  constraints:
                      const BoxConstraints(minWidth: 30, minHeight: 30),
                  tooltip: 'Aumenta zoom',
                  onPressed: _photoLocked
                      ? null
                      : () => _commitTransform(zoom: _liveZoom + 0.25),
                  icon: const Icon(Icons.zoom_in, size: 18),
                ),
                const SizedBox(width: 2),
                Text(
                  '${_liveZoom.toStringAsFixed(1)}x',
                  style: const TextStyle(
                    fontFamily: 'monospace',
                    fontSize: 11,
                    fontWeight: FontWeight.w800,
                  ),
                ),
                if ((_liveZoom - 1.0).abs() > 0.01 ||
                    _livePanX.abs() > 0.5 ||
                    _livePanY.abs() > 0.5) ...[
                  const SizedBox(width: 4),
                  IconButton(
                    visualDensity: VisualDensity.compact,
                    padding: EdgeInsets.zero,
                    constraints:
                        const BoxConstraints(minWidth: 30, minHeight: 30),
                    tooltip: 'Centra e ripristina zoom',
                    onPressed: _photoLocked
                        ? null
                        : () => _commitTransform(
                              zoom: 1.0,
                              panX: 0.0,
                              panY: 0.0,
                            ),
                    icon: const Icon(Icons.center_focus_strong, size: 17),
                  ),
                ],
              ],
            ),
          ),
        ],
        const SizedBox(height: 8),

        // Interactive Canvas + Precision Magnifying Loupe
        LayoutBuilder(
          builder: (context, constraints) {
            final width = constraints.maxWidth;
            final height = _canvasExpanded ? 460.0 : 295.0;
            final size = Size(width, height);

            return AnimatedContainer(
              duration: const Duration(milliseconds: 180),
              height: height,
              decoration: BoxDecoration(
                color:
                    isDark ? const Color(0xFF141210) : const Color(0xFFFAF9F6),
                borderRadius: BorderRadius.circular(14),
                border: Border.all(
                  color: isDark
                      ? const Color(0xFF3A342E)
                      : const Color(0xFFD6D1C7),
                ),
              ),
              clipBehavior: Clip.antiAlias,
              child: GestureDetector(
                onTapDown: (d) => _handleTapDown(d, size),
                onDoubleTap:
                    isPhotoMode && hasPhoto ? () => _onDoubleTapPhoto(size) : null,
                onScaleStart: (d) => _onScaleStart(d, size),
                onScaleUpdate: (d) => _onScaleUpdate(d, size),
                onScaleEnd: (d) => _onScaleEnd(d, size),
                child: Stack(
                  fit: StackFit.expand,
                  children: [
                    if (isPhotoMode && hasPhoto)
                      Transform.translate(
                        offset: Offset(_livePanX, _livePanY),
                        child: Transform.scale(
                          scale: _liveZoom,
                          child: Image.file(
                            File(widget.room.sketchPhotoPath!),
                            fit: BoxFit.contain,
                          ),
                        ),
                      ),
                    if (isPhotoMode && !hasPhoto)
                      Center(
                        child: Padding(
                          padding: const EdgeInsets.symmetric(horizontal: 16),
                          child: Column(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              const Icon(
                                Icons.add_photo_alternate_outlined,
                                size: 34,
                                color: Color(0xFF64748B),
                              ),
                              const SizedBox(height: 8),
                              const Text(
                                'Carica planimetria o foto del vano',
                                textAlign: TextAlign.center,
                                style: TextStyle(
                                  fontSize: 12.5,
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                              const SizedBox(height: 10),
                              Wrap(
                                spacing: 8,
                                runSpacing: 8,
                                alignment: WrapAlignment.center,
                                children: [
                                  FilledButton.icon(
                                    style: FilledButton.styleFrom(
                                      backgroundColor: const Color(0xFFE30613),
                                    ),
                                    onPressed: widget.isClosed
                                        ? null
                                        : () => widget.onPickPhotoWithSource !=
                                                null
                                            ? widget.onPickPhotoWithSource!(
                                                ImageSource.camera)
                                            : widget.onPickPhoto(),
                                    icon: const Icon(Icons.camera_alt_outlined,
                                        size: 16),
                                    label: const Text('Fotocamera'),
                                  ),
                                  FilledButton.tonalIcon(
                                    onPressed: widget.isClosed
                                        ? null
                                        : () => widget.onPickPhotoWithSource !=
                                                null
                                            ? widget.onPickPhotoWithSource!(
                                                ImageSource.gallery)
                                            : widget.onPickPhoto(),
                                    icon: const Icon(
                                        Icons.photo_library_outlined,
                                        size: 16),
                                    label: const Text('Galleria'),
                                  ),
                                ],
                              ),
                            ],
                          ),
                        ),
                      ),
                    if (!isPhotoMode || hasPhoto)
                      CustomPaint(
                        painter: _RoomSketchPainter(
                          room: widget.room,
                          activeWallId: widget.activeWallId,
                          draggingIdx: _draggingVertexIdx,
                          dragFingerLocal: _dragFingerLocal,
                          freehandStroke: _freehandStroke,
                          isDarkTheme: isDark,
                          decodedPhoto: isPhotoMode ? _decodedPhoto : null,
                          photoZoom: _liveZoom,
                          photoPanX: _livePanX,
                          photoPanY: _livePanY,
                        ),
                      ),
                    // Bottom helper strip
                    Positioned(
                      left: 8,
                      right: 8,
                      bottom: 8,
                      child: IgnorePointer(
                        child: Container(
                          padding: const EdgeInsets.symmetric(
                              horizontal: 9, vertical: 5),
                          decoration: BoxDecoration(
                            color: (isDark
                                    ? const Color(0xFF0F172A)
                                    : Colors.white)
                                .withAlpha(235),
                            borderRadius: BorderRadius.circular(8),
                            border: Border.all(
                              color: isDark
                                  ? const Color(0xFF334155)
                                  : const Color(0xFFE2E8F0),
                            ),
                          ),
                          child: Text(
                            _isFreehandDrawing
                                ? 'Rilascia il dito per normalizzare la stanza'
                                : (isPhotoMode && !hasPhoto)
                                    ? 'Scegli Fotocamera o Galleria per iniziare'
                                    : (isPhotoMode && _photoLocked)
                                        ? 'Foto bloccata · Premi Sblocca per spostare/zoomare'
                                        : (isPhotoMode && _panPhotoToolActive)
                                            ? 'Trascina o pizzica con 2 dita per spostare/zoomare'
                                            : isPhotoMode
                                                ? 'Pizzica 2 dita per zoom · Trascina sfondo o vertici (lente 2.8x)'
                                                : 'Trascina un vertice: apparirà la lente millimetrica 2.8x',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontSize: 10.5,
                              fontWeight: FontWeight.w600,
                              color: isDark
                                  ? const Color(0xFFCBD5E1)
                                  : const Color(0xFF475569),
                            ),
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            );
          },
        ),
      ],
    );
  }
}

class _RoomSketchPainter extends CustomPainter {
  final InternalRoom room;
  final String? activeWallId;
  final int? draggingIdx;
  final Offset? dragFingerLocal;
  final List<Offset> freehandStroke;
  final bool isDarkTheme;
  final ui.Image? decodedPhoto;
  final double photoZoom;
  final double photoPanX;
  final double photoPanY;

  _RoomSketchPainter({
    required this.room,
    required this.activeWallId,
    required this.draggingIdx,
    required this.dragFingerLocal,
    required this.freehandStroke,
    required this.isDarkTheme,
    required this.decodedPhoto,
    required this.photoZoom,
    required this.photoPanX,
    required this.photoPanY,
  });

  @override
  void paint(Canvas canvas, Size size) {
    _drawGrid(canvas, size, 1.0);

    final verts = room.sketchVertices;
    if (verts.length < 3) return;
    final pts = verts
        .map((v) => Offset(
            (v.xPct / 100.0) * size.width, (v.yPct / 100.0) * size.height))
        .toList();

    _drawSceneGeometry(canvas, size, pts, verts, zoomCompensation: 1.0);

    // Freehand stroke
    if (freehandStroke.length > 1) {
      final strokePaint = Paint()
        ..color = const Color(0xFFE30613)
        ..strokeWidth = 3.5
        ..strokeCap = StrokeCap.round
        ..strokeJoin = StrokeJoin.round
        ..style = PaintingStyle.stroke;
      final path = Path()
        ..moveTo(freehandStroke.first.dx, freehandStroke.first.dy);
      for (final p in freehandStroke.skip(1)) {
        path.lineTo(p.dx, p.dy);
      }
      canvas.drawPath(path, strokePaint);
    }

    // Technical surveyor crosshair vertices with 45-degree leader tags
    for (int i = 0; i < pts.length; i++) {
      final p = pts[i];
      final isDrag = draggingIdx == i;
      _drawSurveyorPin(canvas, p, verts[i].label, isDrag);
    }

    // Precision Loupe Magnifier HUD (2.8x) while dragging a vertex
    if (draggingIdx != null &&
        draggingIdx! >= 0 &&
        draggingIdx! < pts.length) {
      final dragPt = pts[draggingIdx!];
      final label = verts[draggingIdx!].label;
      _drawMagnifyingLoupe(canvas, size, dragPt, label, pts, verts);
    }
  }

  void _drawGrid(Canvas canvas, Size size, double zoomComp) {
    final gridPaint = Paint()
      ..color = (isDarkTheme ? Colors.white : Colors.black).withAlpha(14)
      ..strokeWidth = 1.0 / zoomComp;
    for (double x = 24; x < size.width; x += 24) {
      canvas.drawLine(Offset(x, 0), Offset(x, size.height), gridPaint);
    }
    for (double y = 24; y < size.height; y += 24) {
      canvas.drawLine(Offset(0, y), Offset(size.width, y), gridPaint);
    }
  }

  void _drawSceneGeometry(
    Canvas canvas,
    Size size,
    List<Offset> pts,
    List<RoomSketchVertex> verts, {
    required double zoomCompensation,
    bool drawWallBadges = true,
  }) {
    final polyPath = Path()..moveTo(pts.first.dx, pts.first.dy);
    for (int i = 1; i < pts.length; i++) {
      polyPath.lineTo(pts[i].dx, pts[i].dy);
    }
    polyPath.close();
    canvas.drawPath(
      polyPath,
      Paint()..color = const Color(0xFFE30613).withAlpha(20),
    );

    // Diagonals
    final diagPaint = Paint()
      ..color = const Color(0xFF0284C7).withAlpha(175)
      ..strokeWidth = 1.6 / zoomCompensation;
    for (final d in room.diagonals) {
      if (d.fromVertexIndex < pts.length && d.toVertexIndex < pts.length) {
        final a = pts[d.fromVertexIndex];
        final b = pts[d.toVertexIndex];
        _drawDashedLine(canvas, a, b, diagPaint,
            dash: 6.0 / zoomCompensation, gap: 4.0 / zoomCompensation);
        if (drawWallBadges) {
          final mid = Offset((a.dx + b.dx) / 2, (a.dy + b.dy) / 2);
          _drawBadge(canvas, mid, d.code, const Color(0xFF0284C7));
        }
      }
    }

    // Walls
    for (int i = 0; i < pts.length; i++) {
      final a = pts[i];
      final b = pts[(i + 1) % pts.length];
      final wall = i < room.walls.length ? room.walls[i] : null;
      final isActive = wall != null && wall.id == activeWallId;
      final ev = wall != null ? evaluateWallChain(wall) : null;
      final hasLen = ev?.effectiveLengthM != null;

      final wallPaint = Paint()
        ..color = isActive
            ? const Color(0xFFE30613)
            : (hasLen ? const Color(0xFF16A34A) : const Color(0xFF334155))
        ..strokeWidth = (isActive ? 4.2 : 2.8) / zoomCompensation
        ..strokeCap = StrokeCap.round;
      canvas.drawLine(a, b, wallPaint);

      if (drawWallBadges && wall != null) {
        final mid = Offset((a.dx + b.dx) / 2, (a.dy + b.dy) / 2);
        final label = hasLen
            ? '${wall.code}: ${ev!.effectiveLengthM!.toStringAsFixed(2)}m'
            : wall.code;
        _drawBadge(
          canvas,
          mid,
          label,
          isActive
              ? const Color(0xFFE30613)
              : (hasLen ? const Color(0xFF15803D) : const Color(0xFF1E293B)),
        );
      }
    }
  }

  void _drawSurveyorPin(
      Canvas canvas, Offset p, String label, bool isDrag) {
    final tickPaint = Paint()
      ..color = isDrag ? const Color(0xFFE30613) : const Color(0xFF1E293B)
      ..strokeWidth = 1.6;
    canvas.drawLine(Offset(p.dx, p.dy - 14), Offset(p.dx, p.dy - 7), tickPaint);
    canvas.drawLine(Offset(p.dx, p.dy + 7), Offset(p.dx, p.dy + 14), tickPaint);
    canvas.drawLine(Offset(p.dx - 14, p.dy), Offset(p.dx - 7, p.dy), tickPaint);
    canvas.drawLine(Offset(p.dx + 7, p.dy), Offset(p.dx + 14, p.dy), tickPaint);

    canvas.drawCircle(
      p,
      isDrag ? 9.0 : 7.5,
      Paint()..color = Colors.white,
    );
    canvas.drawCircle(
      p,
      isDrag ? 9.0 : 7.5,
      Paint()
        ..color = isDrag ? const Color(0xFFE30613) : const Color(0xFF1E293B)
        ..style = PaintingStyle.stroke
        ..strokeWidth = isDrag ? 2.2 : 1.8,
    );
    canvas.drawCircle(
      p,
      2.3,
      Paint()..color = const Color(0xFFE30613),
    );

    // 45-degree leader flag so corner crosshair remains clear
    canvas.drawLine(
      Offset(p.dx + 5, p.dy - 5),
      Offset(p.dx + 11, p.dy - 11),
      Paint()
        ..color = const Color(0xFFE30613)
        ..strokeWidth = 1.2,
    );
    final flagRect = RRect.fromRectAndRadius(
      Rect.fromLTWH(p.dx + 10, p.dy - 21, 18, 15),
      const Radius.circular(3.5),
    );
    canvas.drawRRect(flagRect, Paint()..color = const Color(0xFF1E293B));
    canvas.drawRRect(
      flagRect,
      Paint()
        ..color = const Color(0xFFE30613)
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.0,
    );

    final tp = TextPainter(
      text: TextSpan(
        text: label,
        style: const TextStyle(
          color: Colors.white,
          fontSize: 9.5,
          fontWeight: FontWeight.w800,
        ),
      ),
      textDirection: TextDirection.ltr,
    )..layout();
    tp.paint(canvas, Offset(p.dx + 19 - tp.width / 2, p.dy - 13.5 - tp.height / 2));
  }

  void _drawMagnifyingLoupe(
    Canvas canvas,
    Size size,
    Offset dragPt,
    String label,
    List<Offset> pts,
    List<RoomSketchVertex> verts,
  ) {
    const loupeRadius = 56.0;
    const loupeZoom = 2.8;
    final placeBelow = dragPt.dy < 120;
    const minCx = loupeRadius + 8;
    final maxCx = size.width - loupeRadius - 8;
    final loupeCx = maxCx <= minCx
        ? size.width / 2
        : dragPt.dx.clamp(minCx, maxCx).toDouble();
    final loupeCy = placeBelow
        ? math.min(size.height - loupeRadius - 8, dragPt.dy + 86)
        : math.max(loupeRadius + 8, dragPt.dy - 86);
    final loupeCenter = Offset(loupeCx, loupeCy);

    // Dashed connecting leader
    _drawDashedLine(
      canvas,
      Offset(
        loupeCenter.dx,
        loupeCenter.dy + (placeBelow ? -loupeRadius : loupeRadius),
      ),
      dragPt,
      Paint()
        ..color = const Color(0xFFE30613).withAlpha(220)
        ..strokeWidth = 1.5,
      dash: 3.5,
      gap: 3.0,
    );

    // Loupe background
    canvas.drawCircle(
      loupeCenter,
      loupeRadius,
      Paint()
        ..color =
            isDarkTheme ? const Color(0xFF0F172A) : const Color(0xFFFAF9F6),
    );

    // Clipped magnified viewport
    canvas.save();
    canvas.clipPath(
      Path()
        ..addOval(Rect.fromCircle(center: loupeCenter, radius: loupeRadius)),
    );

    canvas.translate(loupeCenter.dx, loupeCenter.dy);
    canvas.scale(loupeZoom);
    canvas.translate(-dragPt.dx, -dragPt.dy);

    _drawGrid(canvas, size, loupeZoom);

    if (decodedPhoto != null) {
      // Draw BoxFit.contain matched image with photoPan/photoZoom
      final imgW = decodedPhoto!.width.toDouble();
      final imgH = decodedPhoto!.height.toDouble();
      final scale = math.min(size.width / imgW, size.height / imgH);
      final drawW = imgW * scale;
      final drawH = imgH * scale;
      final dx = (size.width - drawW) / 2.0;
      final dy = (size.height - drawH) / 2.0;

      canvas.save();
      canvas.translate(photoPanX, photoPanY);
      canvas.translate(size.width / 2, size.height / 2);
      canvas.scale(photoZoom);
      canvas.translate(-size.width / 2, -size.height / 2);
      canvas.drawImageRect(
        decodedPhoto!,
        Rect.fromLTWH(0, 0, imgW, imgH),
        Rect.fromLTWH(dx, dy, drawW, drawH),
        Paint()..filterQuality = FilterQuality.medium,
      );
      canvas.restore();
    }

    _drawSceneGeometry(
      canvas,
      size,
      pts,
      verts,
      zoomCompensation: loupeZoom,
      drawWallBadges: false,
    );

    for (int i = 0; i < pts.length; i++) {
      final vp = pts[i];
      final isActive = i == draggingIdx;
      canvas.drawCircle(
        vp,
        (isActive ? 7.5 : 5.5) / loupeZoom,
        Paint()..color = Colors.white.withAlpha(220),
      );
      canvas.drawCircle(
        vp,
        (isActive ? 7.5 : 5.5) / loupeZoom,
        Paint()
          ..color = isActive ? const Color(0xFFE30613) : const Color(0xFF1E293B)
          ..style = PaintingStyle.stroke
          ..strokeWidth = (isActive ? 2.0 : 1.4) / loupeZoom,
      );
    }

    canvas.restore();

    // Centered reticle crosshairs inside loupe
    final retPaint = Paint()
      ..color = const Color(0xFFE30613)
      ..strokeWidth = 1.2;
    canvas.drawLine(
      Offset(loupeCenter.dx - loupeRadius, loupeCenter.dy),
      Offset(loupeCenter.dx - 5, loupeCenter.dy),
      retPaint,
    );
    canvas.drawLine(
      Offset(loupeCenter.dx + 5, loupeCenter.dy),
      Offset(loupeCenter.dx + loupeRadius, loupeCenter.dy),
      retPaint,
    );
    canvas.drawLine(
      Offset(loupeCenter.dx, loupeCenter.dy - loupeRadius),
      Offset(loupeCenter.dx, loupeCenter.dy - 5),
      retPaint,
    );
    canvas.drawLine(
      Offset(loupeCenter.dx, loupeCenter.dy + 5),
      Offset(loupeCenter.dx, loupeCenter.dy + loupeRadius),
      retPaint,
    );
    canvas.drawCircle(loupeCenter, 2.2, Paint()..color = const Color(0xFFE30613));

    // Loupe bezel ring
    canvas.drawCircle(
      loupeCenter,
      loupeRadius,
      Paint()
        ..color = const Color(0xFF1E293B)
        ..style = PaintingStyle.stroke
        ..strokeWidth = 3.2,
    );
    canvas.drawCircle(
      loupeCenter,
      loupeRadius + 2,
      Paint()
        ..color = const Color(0xFFE30613)
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.5,
    );

    // Header badge inside loupe top
    final badgeRect = RRect.fromRectAndRadius(
      Rect.fromCenter(
        center: Offset(loupeCenter.dx, loupeCenter.dy - loupeRadius + 13),
        width: 82,
        height: 16,
      ),
      const Radius.circular(4),
    );
    canvas.drawRRect(badgeRect, Paint()..color = const Color(0xFF1E293B));
    final tp = TextPainter(
      text: TextSpan(
        text: 'LENTE $label (2.8x)',
        style: const TextStyle(
          color: Colors.white,
          fontSize: 9,
          fontWeight: FontWeight.w800,
        ),
      ),
      textDirection: TextDirection.ltr,
    )..layout();
    tp.paint(
      canvas,
      Offset(loupeCenter.dx - tp.width / 2,
          loupeCenter.dy - loupeRadius + 13 - tp.height / 2),
    );
  }

  void _drawDashedLine(
    Canvas canvas,
    Offset a,
    Offset b,
    Paint paint, {
    double dash = 6.0,
    double gap = 4.0,
  }) {
    final dx = b.dx - a.dx;
    final dy = b.dy - a.dy;
    final dist = math.sqrt(dx * dx + dy * dy);
    if (dist < 1) return;
    double progress = 0;
    while (progress < dist) {
      final t1 = progress / dist;
      final t2 = math.min(progress + dash, dist) / dist;
      canvas.drawLine(
        Offset(a.dx + dx * t1, a.dy + dy * t1),
        Offset(a.dx + dx * t2, a.dy + dy * t2),
        paint,
      );
      progress += dash + gap;
    }
  }

  void _drawBadge(Canvas canvas, Offset center, String text, Color bg) {
    final tp = TextPainter(
      text: TextSpan(
        text: text,
        style: const TextStyle(
          color: Colors.white,
          fontSize: 10,
          fontWeight: FontWeight.w700,
        ),
      ),
      textDirection: TextDirection.ltr,
    )..layout();
    final rect = RRect.fromRectAndRadius(
      Rect.fromCenter(
        center: center,
        width: tp.width + 10,
        height: tp.height + 4,
      ),
      const Radius.circular(6),
    );
    canvas.drawRRect(rect, Paint()..color = bg.withAlpha(225));
    tp.paint(canvas, Offset(center.dx - tp.width / 2, center.dy - tp.height / 2));
  }

  @override
  bool shouldRepaint(covariant _RoomSketchPainter oldDelegate) => true;
}

class _SmallToolBtn extends StatelessWidget {
  final IconData icon;
  final String label;
  final VoidCallback? onTap;
  final bool accent;

  const _SmallToolBtn({
    required this.icon,
    required this.label,
    required this.onTap,
    this.accent = false,
  });

  @override
  Widget build(BuildContext context) {
    final disabled = onTap == null;
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(8),
      child: Opacity(
        opacity: disabled ? 0.45 : 1.0,
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 6),
          decoration: BoxDecoration(
            color: accent
                ? const Color(0xFFE30613)
                : Theme.of(context).colorScheme.surface,
            borderRadius: BorderRadius.circular(8),
            border: Border.all(
              color: accent
                  ? const Color(0xFFE30613)
                  : Theme.of(context).dividerColor,
            ),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(
                icon,
                size: 14,
                color: accent ? Colors.white : null,
              ),
              const SizedBox(width: 4),
              Text(
                label,
                style: TextStyle(
                  fontSize: 11.5,
                  fontWeight: FontWeight.w600,
                  color: accent ? Colors.white : null,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
