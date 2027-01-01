import 'dart:io';
import 'dart:math' as math;
import 'dart:ui' as ui;
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';
import '../models/survey_models.dart';
import '../services/crosshair_renderer.dart';
import '../services/internal_geometry.dart';
import '../services/plan_edge_detector.dart';
import 'photo_preview_modal.dart';
import 'plan_trace_modal.dart';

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
  final void Function(
    List<RoomSketchVertex> verts,
    List<DetectedWallOpening> detectedOpenings, {
    double? zoom,
    double? panX,
    double? panY,
    String? summary,
  })? onApplyPlanTrace;
  final ValueChanged<Size>? onCanvasSizeChanged;
  final ValueChanged<Size?>? onPhotoImageSizeChanged;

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
    this.onApplyPlanTrace,
    this.onCanvasSizeChanged,
    this.onPhotoImageSizeChanged,
  });

  @override
  State<RoomSketchCanvas> createState() => _RoomSketchCanvasState();
}

class _RoomSketchCanvasState extends State<RoomSketchCanvas> {
  static const double _minZoom = 0.5;
  static const double _maxZoom = 6.0;

  int? _draggingVertexIdx;
  Offset? _dragFingerLocal;
  Offset? _dragStartPos;
  List<Offset>? _liveDragPts;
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
  PlanSnapIndex? _snapIndex;
  bool _magnetEnabled = true;
  PlanSnapResult? _activeSnap;
  Size _lastCanvasSize = Size.zero;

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
      if (mounted && (_decodedPhoto != null || _snapIndex != null)) {
        setState(() {
          _decodedPhoto = null;
          _decodedPhotoPath = null;
          _snapIndex = null;
          _activeSnap = null;
        });
        widget.onPhotoImageSizeChanged?.call(null);
      }
      return;
    }
    if (path == _decodedPhotoPath && _decodedPhoto != null) return;
    final img = await decodeFileUiImage(path);
    if (mounted && widget.room.sketchPhotoPath == path) {
      setState(() {
        _decodedPhoto = img;
        _decodedPhotoPath = path;
        _snapIndex = null;
        _activeSnap = null;
      });
      widget.onPhotoImageSizeChanged?.call(
        img != null
            ? Size(img.width.toDouble(), img.height.toDouble())
            : null,
      );
      if (img != null) {
        final idx = await PlanSnapIndex.buildFromUiImage(img);
        if (mounted && widget.room.sketchPhotoPath == path) {
          setState(() => _snapIndex = idx);
        }
      }
    } else {
      img?.dispose();
    }
  }

  Future<void> _openFullscreenTraceModal({
    bool triggerAutoDetect = false,
  }) async {
    final path = widget.room.sketchPhotoPath;
    if (path == null || path.isEmpty || !File(path).existsSync()) return;
    final srcSize = (_lastCanvasSize.width > 20 && _lastCanvasSize.height > 20)
        ? _lastCanvasSize
        : const Size(360, 295);

    final result = await showPlanTraceFullscreenModal(
      context,
      room: widget.room,
      decodedPhoto: _decodedPhoto,
      snapIndex: _snapIndex,
      sourceCanvasSize: srcSize,
      sourceZoom: _liveZoom,
      sourcePanX: _livePanX,
      sourcePanY: _livePanY,
      isDarkTheme: widget.isDarkTheme,
      initialMagnetEnabled: _magnetEnabled,
      triggerAutoDetectOnOpen: triggerAutoDetect,
    );
    if (!mounted || result == null) return;

    setState(() {
      _magnetEnabled = result.magnetEnabled;
      _liveZoom = result.photoZoom.clamp(_minZoom, _maxZoom).toDouble();
      _livePanX = result.photoPanX;
      _livePanY = result.photoPanY;
      _photoLocked = true;
      _panPhotoToolActive = false;
    });

    if (widget.onApplyPlanTrace != null) {
      widget.onApplyPlanTrace!(
        result.vertices,
        result.applyDetectedOpenings ? result.detectedOpenings : const [],
        zoom: _liveZoom,
        panX: _livePanX,
        panY: _livePanY,
        summary: result.summary,
      );
    } else {
      widget.onUpdatePhotoTransform((
        zoom: _liveZoom,
        panX: _livePanX,
        panY: _livePanY,
      ));
      widget.onChangeVertices(result.vertices);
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
    final midImgU = (a.hasImgCoords && b.hasImgCoords)
        ? (a.imgU! + b.imgU!) / 2.0
        : null;
    final midImgV = (a.hasImgCoords && b.hasImgCoords)
        ? (a.imgV! + b.imgV!) / 2.0
        : null;
    next.insert(
      insertAfter + 1,
      RoomSketchVertex(
        id: makeInternalId('vx'),
        label: 'X',
        xPct: ((a.xPct + b.xPct) / 2.0).clamp(2.0, 98.0).toDouble(),
        yPct: ((a.yPct + b.yPct) / 2.0).clamp(2.0, 98.0).toDouble(),
        imgU: midImgU,
        imgV: midImgV,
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
    if (isPhotoMode &&
        hasPhoto &&
        !_photoLocked &&
        !widget.isClosed &&
        details.pointerCount >= 2) {
      setState(() {
        _draggingVertexIdx = null;
        _dragFingerLocal = null;
        _isFreehandDrawing = false;
        _isPinchingOrPanningPhoto = true;
      });
      return;
    }

    final displayData = _computeSketchDisplayData(
      widget.room,
      size,
      decodedPhoto: isPhotoMode ? _decodedPhoto : null,
      photoZoom: _liveZoom,
      photoPanX: _livePanX,
      photoPanY: _livePanY,
    );
    final displayPts = displayData.pts;

    if (!(isPhotoMode && _panPhotoToolActive && !_photoLocked) &&
        !widget.isClosed) {
      int? hitIdx;
      double bestDist = 32.0;
      for (int i = 0; i < displayPts.length && i < verts.length; i++) {
        final dx = pos.dx - displayPts[i].dx;
        final dy = pos.dy - displayPts[i].dy;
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
          _dragStartPos = pos;
          _liveDragPts = [...displayPts];
          _isFreehandDrawing = false;
          _isPinchingOrPanningPhoto = false;
        });
        return;
      }
    }

    if (isPhotoMode && hasPhoto && !_photoLocked && !widget.isClosed) {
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
        !widget.isClosed &&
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
      final isPhoto = widget.room.sketchMode == 'PHOTO';
      if (isPhoto) {
        Offset targetPx = pos;
        PlanSnapResult? snap;
        final PlanCoordinateMapper? mapper = _decodedPhoto != null
            ? PlanCoordinateMapper(
                canvasSize: size,
                imgWidth: _decodedPhoto!.width.toDouble(),
                imgHeight: _decodedPhoto!.height.toDouble(),
                zoom: _liveZoom,
                panX: _livePanX,
                panY: _livePanY,
              )
            : null;
        final currentPts = _computeSketchDisplayData(
          widget.room,
          size,
          decodedPhoto: _decodedPhoto,
          photoZoom: _liveZoom,
          photoPanX: _livePanX,
          photoPanY: _livePanY,
        ).pts;
        if (_magnetEnabled && _snapIndex != null && mapper != null) {
          final others = <Offset>[];
          for (int i = 0; i < currentPts.length; i++) {
            if (i == idx) continue;
            others.add(currentPts[i]);
          }
          snap = _snapIndex!.snapCanvasPoint(
            pos,
            mapper,
            otherCanvasVerts: others,
          );
          targetPx = snap.canvasPos;
        }
        final xPct =
            ((targetPx.dx / size.width) * 100.0).clamp(1.0, 99.0).toDouble();
        final yPct =
            ((targetPx.dy / size.height) * 100.0).clamp(1.0, 99.0).toDouble();
        final next = [...widget.room.sketchVertices];
        if (mapper != null) {
          for (int i = 0; i < next.length; i++) {
            if (i == idx) {
              final imgPt = mapper.canvasToImg(targetPx);
              next[i] = next[i].copyWith(
                xPct: xPct,
                yPct: yPct,
                imgU: imgPt.x,
                imgV: imgPt.y,
              );
            } else if (!next[i].hasImgCoords && i < currentPts.length) {
              final fallbackPt = mapper.canvasToImg(currentPts[i]);
              next[i] = next[i].copyWith(
                imgU: fallbackPt.x,
                imgV: fallbackPt.y,
              );
            }
          }
        } else {
          next[idx] = next[idx].copyWith(xPct: xPct, yPct: yPct);
        }
        setState(() {
          _dragFingerLocal = targetPx;
          _activeSnap = snap;
        });
        widget.onChangeVertices(next);
      } else {
        final clamped = Offset(
          pos.dx.clamp(12.0, math.max(12.0, size.width - 12.0)).toDouble(),
          pos.dy.clamp(12.0, math.max(12.0, size.height - 12.0)).toDouble(),
        );
        final nextPts = _liveDragPts != null
            ? [..._liveDragPts!]
            : _computeSketchDisplayData(widget.room, size).pts;
        if (idx < nextPts.length) {
          nextPts[idx] = clamped;
        }
        setState(() {
          _dragFingerLocal = clamped;
          _liveDragPts = nextPts;
        });
      }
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
    final draggedIdx = _draggingVertexIdx;
    final draggedPts = _liveDragPts;
    final dragStart = _dragStartPos;
    final dragEnd = _dragFingerLocal;

    if (draggedIdx != null &&
        widget.room.sketchMode != 'PHOTO' &&
        draggedPts != null &&
        draggedPts.length == widget.room.sketchVertices.length &&
        dragStart != null &&
        dragEnd != null) {
      final moved = (dragEnd - dragStart).distance;
      if (moved > 4.0) {
        double minX = double.infinity, maxX = double.negativeInfinity;
        double minY = double.infinity, maxY = double.negativeInfinity;
        for (final p in draggedPts) {
          if (p.dx < minX) minX = p.dx;
          if (p.dx > maxX) maxX = p.dx;
          if (p.dy < minY) minY = p.dy;
          if (p.dy > maxY) maxY = p.dy;
        }
        final span = math.max(10.0, math.max(maxX - minX, maxY - minY));
        final cx = (minX + maxX) / 2.0;
        final cy = (minY + maxY) / 2.0;
        const targetSpan = 72.0;
        final normScale = targetSpan / span;
        final next = List.generate(draggedPts.length, (i) {
          final p = draggedPts[i];
          final xPct = (50.0 + (p.dx - cx) * normScale)
              .clamp(6.0, 94.0)
              .toDouble();
          final yPct = (50.0 + (p.dy - cy) * normScale)
              .clamp(6.0, 94.0)
              .toDouble();
          return widget.room.sketchVertices[i].copyWith(xPct: xPct, yPct: yPct);
        });
        widget.onChangeVertices(next);
      }
    } else if (_isFreehandDrawing && _freehandStroke.length >= 8) {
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
      _dragStartPos = null;
      _liveDragPts = null;
      _activeSnap = null;
      _isFreehandDrawing = false;
      _isPinchingOrPanningPhoto = false;
      _freehandStroke = [];
    });
    if (wasPhotoGesture) {
      _commitTransform();
    }
  }

  void _onDoubleTapPhoto(Size size) {
    if (widget.room.sketchMode != 'PHOTO' || _photoLocked || widget.isClosed) {
      return;
    }
    if ((_liveZoom - 1.0).abs() > 0.15) {
      _commitTransform(zoom: 1.0, panX: 0.0, panY: 0.0);
    } else {
      _commitTransform(zoom: 2.2, panX: _livePanX, panY: _livePanY);
    }
  }

  void _handleTapDown(TapDownDetails details, Size size) {
    final pos = details.localPosition;
    final pts = _computeSketchDisplayData(
      widget.room,
      size,
      decodedPhoto: widget.room.sketchMode == 'PHOTO' ? _decodedPhoto : null,
      photoZoom: _liveZoom,
      photoPanX: _livePanX,
      photoPanY: _livePanY,
    ).pts;
    final walls = widget.room.walls;
    for (int i = 0; i < pts.length && i < walls.length; i++) {
      final a = Point2D(pts[i].dx, pts[i].dy);
      final b = Point2D(pts[(i + 1) % pts.length].dx, pts[(i + 1) % pts.length].dy);
      final proj = projectPointOntoSegment(Point2D(pos.dx, pos.dy), a, b);
      if (proj.dist < 20.0) {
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
                  onTap: (_photoLocked || widget.isClosed)
                      ? null
                      : () => setState(
                          () => _panPhotoToolActive = !_panPhotoToolActive),
                ),
                _SmallToolBtn(
                  icon: Icons.grid_goldenratio,
                  label: 'Calamita',
                  accent: _magnetEnabled,
                  onTap: widget.isClosed
                      ? null
                      : () => setState(() => _magnetEnabled = !_magnetEnabled),
                ),
                _SmallToolBtn(
                  icon: Icons.auto_fix_high,
                  label: 'Rileva stanza',
                  onTap: widget.isClosed
                      ? null
                      : () => _openFullscreenTraceModal(triggerAutoDetect: true),
                ),
                _SmallToolBtn(
                  icon: _photoLocked ? Icons.lock : Icons.lock_open,
                  label: _photoLocked ? 'Sblocca' : 'Blocca',
                  accent: !_photoLocked,
                  onTap: widget.isClosed
                      ? null
                      : () {
                          final locking = !_photoLocked;
                          setState(() {
                            _photoLocked = locking;
                            if (_photoLocked) _panPhotoToolActive = false;
                          });
                          if (locking) {
                            _openFullscreenTraceModal();
                          }
                        },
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
                  label: 'Disegna grande',
                  accent: true,
                  onTap: widget.isClosed
                      ? () => showPhotoPreviewModal(
                            context,
                            imagePath: widget.room.sketchPhotoPath!,
                            title: 'Foto ${widget.room.name}',
                          )
                      : () => _openFullscreenTraceModal(),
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
                  onPressed: (_photoLocked || widget.isClosed)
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
                      onChanged: (_photoLocked || widget.isClosed)
                          ? null
                          : (v) => setState(() => _liveZoom = v),
                      onChangeEnd: (_photoLocked || widget.isClosed)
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
                  onPressed: (_photoLocked || widget.isClosed)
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
                    onPressed: (_photoLocked || widget.isClosed)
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
            if (_lastCanvasSize != size) {
              _lastCanvasSize = size;
              final cb = widget.onCanvasSizeChanged;
              if (cb != null && size.width > 20 && size.height > 20) {
                WidgetsBinding.instance.addPostFrameCallback((_) {
                  if (mounted) cb(size);
                });
              }
            }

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
              child: Listener(
                onPointerSignal: (event) {
                  if (event is PointerScrollEvent &&
                      isPhotoMode &&
                      hasPhoto &&
                      !_photoLocked &&
                      !widget.isClosed) {
                    GestureBinding.instance.pointerSignalResolver.register(
                      event,
                      (e) {
                        final scroll = e as PointerScrollEvent;
                        final factor = scroll.scrollDelta.dy < 0 ? 1.15 : 0.87;
                        _commitTransform(zoom: _liveZoom * factor);
                      },
                    );
                  }
                },
                child: GestureDetector(
                  onTapDown: (d) => _handleTapDown(d, size),
                  onDoubleTap: isPhotoMode && hasPhoto
                      ? () => _onDoubleTapPhoto(size)
                      : null,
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
                          liveDragPts: _liveDragPts,
                          freehandStroke: _freehandStroke,
                          isDarkTheme: isDark,
                          decodedPhoto: isPhotoMode ? _decodedPhoto : null,
                          photoZoom: _liveZoom,
                          photoPanX: _livePanX,
                          photoPanY: _livePanY,
                          activeSnap: _activeSnap,
                          snapCornersImg:
                              (isPhotoMode && _magnetEnabled && _snapIndex != null)
                                  ? _snapIndex!.cornersImg
                                  : const [],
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
              ),
            );
          },
        ),
      ],
    );
  }
}

class _SketchDisplayData {
  final List<Offset> pts;
  final List<OutwardWallFrame> frames;
  final bool isScaled;
  final bool hasMeasuredWalls;
  final double scale;
  final double offsetX;
  final double offsetY;

  const _SketchDisplayData({
    required this.pts,
    required this.frames,
    required this.isScaled,
    required this.hasMeasuredWalls,
    required this.scale,
    required this.offsetX,
    required this.offsetY,
  });

  Offset worldToPx(Point2D p) => Offset(p.x * scale + offsetX, p.y * scale + offsetY);
}

_SketchDisplayData _computeSketchDisplayData(
  InternalRoom room,
  Size size, {
  ui.Image? decodedPhoto,
  double photoZoom = 1.0,
  double photoPanX = 0.0,
  double photoPanY = 0.0,
}) {
  final verts = room.sketchVertices;
  if (verts.length < 3) {
    return const _SketchDisplayData(
      pts: [],
      frames: [],
      isScaled: false,
      hasMeasuredWalls: false,
      scale: 1.0,
      offsetX: 0.0,
      offsetY: 0.0,
    );
  }

  if (room.sketchMode == 'PHOTO') {
    final PlanCoordinateMapper? mapper = decodedPhoto != null
        ? PlanCoordinateMapper(
            canvasSize: size,
            imgWidth: decodedPhoto.width.toDouble(),
            imgHeight: decodedPhoto.height.toDouble(),
            zoom: photoZoom,
            panX: photoPanX,
            panY: photoPanY,
          )
        : null;
    final pts = verts.map((v) {
      if (mapper != null && v.hasImgCoords) {
        return mapper.imgToCanvas(Point2D(v.imgU!, v.imgV!));
      }
      return Offset(
        (v.xPct / 100.0) * size.width,
        (v.yPct / 100.0) * size.height,
      );
    }).toList();
    return _SketchDisplayData(
      pts: pts,
      frames: const [],
      isScaled: false,
      hasMeasuredWalls: room.walls.any((w) => evaluateWallChain(w).effectiveLengthM != null),
      scale: 1.0,
      offsetX: 0.0,
      offsetY: 0.0,
    );
  }

  final solved = solveRoomPolygon(room);
  final poly = solved.vertices;
  if (poly.length < 3) {
    final pts = verts
        .map((v) => Offset(
            (v.xPct / 100.0) * size.width, (v.yPct / 100.0) * size.height))
        .toList();
    return _SketchDisplayData(
      pts: pts,
      frames: const [],
      isScaled: false,
      hasMeasuredWalls: false,
      scale: 1.0,
      offsetX: 0.0,
      offsetY: 0.0,
    );
  }

  final hasMeasured =
      room.walls.any((w) => evaluateWallChain(w).effectiveLengthM != null);
  final thickLists = extractRoomWallThicknesses(room);
  final frames = hasMeasured
      ? computeOutwardEdgeFrames(
          poly,
          thickLists.startM,
          wallEndThicknessesM: thickLists.endM,
        )
      : const <OutwardWallFrame>[];

  double minX = double.infinity, maxX = double.negativeInfinity;
  double minY = double.infinity, maxY = double.negativeInfinity;
  if (frames.isNotEmpty) {
    for (final f in frames) {
      for (final p in [f.innerA, f.innerB, f.outerA, f.outerB]) {
        if (p.x < minX) minX = p.x;
        if (p.x > maxX) maxX = p.x;
        if (p.y < minY) minY = p.y;
        if (p.y > maxY) maxY = p.y;
      }
    }
  } else {
    for (final p in poly) {
      if (p.x < minX) minX = p.x;
      if (p.x > maxX) maxX = p.x;
      if (p.y < minY) minY = p.y;
      if (p.y > maxY) maxY = p.y;
    }
  }

  final spanX = math.max(0.5, maxX - minX);
  final spanY = math.max(0.5, maxY - minY);
  const padX = 48.0;
  const padTop = 36.0;
  const padBottom = 44.0;
  final availW = math.max(40.0, size.width - padX * 2);
  final availH = math.max(40.0, size.height - padTop - padBottom);
  final scale = math.min(availW / spanX, availH / spanY);
  final offsetX = (size.width - spanX * scale) / 2.0 - minX * scale;
  final offsetY =
      padTop + (availH - spanY * scale) / 2.0 - minY * scale;

  final pts = poly
      .map((p) => Offset(p.x * scale + offsetX, p.y * scale + offsetY))
      .toList();

  return _SketchDisplayData(
    pts: pts,
    frames: frames,
    isScaled: true,
    hasMeasuredWalls: hasMeasured,
    scale: scale,
    offsetX: offsetX,
    offsetY: offsetY,
  );
}

class _RoomSketchPainter extends CustomPainter {
  final InternalRoom room;
  final String? activeWallId;
  final int? draggingIdx;
  final Offset? dragFingerLocal;
  final List<Offset>? liveDragPts;
  final List<Offset> freehandStroke;
  final bool isDarkTheme;
  final ui.Image? decodedPhoto;
  final double photoZoom;
  final double photoPanX;
  final double photoPanY;
  final PlanSnapResult? activeSnap;
  final List<Point2D> snapCornersImg;

  _RoomSketchPainter({
    required this.room,
    required this.activeWallId,
    required this.draggingIdx,
    required this.dragFingerLocal,
    required this.liveDragPts,
    required this.freehandStroke,
    required this.isDarkTheme,
    required this.decodedPhoto,
    required this.photoZoom,
    required this.photoPanX,
    required this.photoPanY,
    this.activeSnap,
    this.snapCornersImg = const [],
  });

  @override
  void paint(Canvas canvas, Size size) {
    final verts = room.sketchVertices;
    final data = _computeSketchDisplayData(
      room,
      size,
      decodedPhoto: decodedPhoto,
      photoZoom: photoZoom,
      photoPanX: photoPanX,
      photoPanY: photoPanY,
    );
    final isDraggingScaled =
        data.isScaled && draggingIdx != null && liveDragPts != null;
    final pts = isDraggingScaled ? liveDragPts! : data.pts;

    double? metricStep;
    if (data.isScaled && data.hasMeasuredWalls && data.scale > 0) {
      metricStep = data.scale >= 72
          ? 0.5
          : (data.scale >= 30 ? 1.0 : 2.0);
      _drawMetricGrid(canvas, size, data, metricStep, 1.0);
    } else {
      _drawGrid(canvas, size, 1.0);
    }

    if (verts.length < 3 || pts.length < 3) return;

    _drawSceneGeometry(
      canvas,
      size,
      pts,
      verts,
      displayData: isDraggingScaled ? null : data,
      zoomCompensation: 1.0,
    );

    // Subtle scale indicator badge in DRAW mode once measures are entered
    if (data.isScaled && data.hasMeasuredWalls && metricStep != null) {
      final stepLbl = metricStep == 0.5
          ? '0.5 m'
          : (metricStep == 1.0 ? '1 m' : '2 m');
      final tp = TextPainter(
        text: TextSpan(
          text: 'SCALA 1:1 · griglia $stepLbl',
          style: TextStyle(
            color: isDarkTheme ? const Color(0xFF94A3B8) : const Color(0xFF475569),
            fontSize: 9.5,
            fontWeight: FontWeight.w700,
          ),
        ),
        textDirection: TextDirection.ltr,
      )..layout();
      final bg = RRect.fromRectAndRadius(
        Rect.fromLTWH(8, 8, tp.width + 12, tp.height + 6),
        const Radius.circular(6),
      );
      canvas.drawRRect(
        bg,
        Paint()
          ..color = (isDarkTheme ? const Color(0xFF1E293B) : Colors.white)
              .withAlpha(220),
      );
      tp.paint(canvas, const Offset(14, 11));
    }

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

    // Snap guide line and active snap ring when magnetic snap engages
    if (activeSnap != null && activeSnap!.isSnapped) {
      const snapCol = Color(0xFF0891B2);
      if (activeSnap!.guideFrom != null && activeSnap!.guideTo != null) {
        _drawDashedLine(
          canvas,
          activeSnap!.guideFrom!,
          activeSnap!.guideTo!,
          Paint()
            ..color = snapCol.withAlpha(200)
            ..strokeWidth = 1.5,
        );
      }
      canvas.drawCircle(
        activeSnap!.canvasPos,
        14.0,
        Paint()
          ..color = snapCol.withAlpha(210)
          ..style = PaintingStyle.stroke
          ..strokeWidth = 2.0,
      );
    }

    // Technical surveyor crosshair vertices with 45-degree leader tags
    for (int i = 0; i < pts.length && i < verts.length; i++) {
      final p = pts[i];
      final isDrag = draggingIdx == i;
      _drawSurveyorPin(canvas, p, verts[i].label, isDrag);
    }

    // Precision Loupe Magnifier HUD (2.8x) while dragging a vertex
    if (draggingIdx != null &&
        draggingIdx! >= 0 &&
        draggingIdx! < pts.length &&
        draggingIdx! < verts.length) {
      final dragPt = pts[draggingIdx!];
      final label = verts[draggingIdx!].label;
      _drawMagnifyingLoupe(
        canvas,
        size,
        dragPt,
        label,
        pts,
        verts,
        isDraggingScaled ? null : data,
      );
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

  void _drawMetricGrid(
    Canvas canvas,
    Size size,
    _SketchDisplayData data,
    double stepM,
    double zoomComp,
  ) {
    final minor = Paint()
      ..color = (isDarkTheme ? Colors.white : Colors.black).withAlpha(14)
      ..strokeWidth = 0.8 / zoomComp;
    final major = Paint()
      ..color = (isDarkTheme ? Colors.white : Colors.black).withAlpha(26)
      ..strokeWidth = 1.1 / zoomComp;

    final leftW = (-data.offsetX / data.scale / stepM).floorToDouble() * stepM;
    final rightW =
        ((size.width - data.offsetX) / data.scale / stepM).ceilToDouble() * stepM;
    for (double x = leftW; x <= rightW; x += stepM) {
      final isMajor = stepM >= 1.0 || ((x * 2).round() % 2 == 0);
      final px = x * data.scale + data.offsetX;
      canvas.drawLine(
          Offset(px, 0), Offset(px, size.height), isMajor ? major : minor);
    }
    final topW = (-data.offsetY / data.scale / stepM).floorToDouble() * stepM;
    final bottomW =
        ((size.height - data.offsetY) / data.scale / stepM).ceilToDouble() * stepM;
    for (double y = topW; y <= bottomW; y += stepM) {
      final isMajor = stepM >= 1.0 || ((y * 2).round() % 2 == 0);
      final py = y * data.scale + data.offsetY;
      canvas.drawLine(
          Offset(0, py), Offset(size.width, py), isMajor ? major : minor);
    }
  }

  void _drawSceneGeometry(
    Canvas canvas,
    Size size,
    List<Offset> pts,
    List<RoomSketchVertex> verts, {
    _SketchDisplayData? displayData,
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
      Paint()
        ..color = isDarkTheme
            ? const Color(0xFF8B6F52).withAlpha(42)
            : const Color(0xFFEBDCCB).withAlpha(135),
    );

    final cx = pts.fold<double>(0, (s, p) => s + p.dx) / pts.length;
    final cy = pts.fold<double>(0, (s, p) => s + p.dy) / pts.length;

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
          final dLen = parseNumericMeasureM(d.lengthM);
          final dText = dLen != null ? '${d.code}: ${dLen.toStringAsFixed(2)}m' : d.code;
          _drawBadge(canvas, mid, dText, const Color(0xFF0284C7));
        }
      }
    }

    // Walls (double-line scaled thickness when in DRAW mode with measures)
    final frames = displayData?.frames ?? const <OutwardWallFrame>[];
    final scaledData =
        (displayData != null && displayData.isScaled && frames.length == pts.length)
            ? displayData
            : null;

    for (int i = 0; i < pts.length; i++) {
      final a = pts[i];
      final b = pts[(i + 1) % pts.length];
      final wall = i < room.walls.length ? room.walls[i] : null;
      final isActive = wall != null && wall.id == activeWallId;
      final ev = wall != null ? evaluateWallChain(wall) : null;
      final hasLen = ev?.effectiveLengthM != null;

      if (scaledData != null && wall != null) {
        final f = frames[i];
        final quad = Path()
          ..moveTo(scaledData.worldToPx(f.innerA).dx,
              scaledData.worldToPx(f.innerA).dy)
          ..lineTo(scaledData.worldToPx(f.innerB).dx,
              scaledData.worldToPx(f.innerB).dy)
          ..lineTo(scaledData.worldToPx(f.outerB).dx,
              scaledData.worldToPx(f.outerB).dy)
          ..lineTo(scaledData.worldToPx(f.outerA).dx,
              scaledData.worldToPx(f.outerA).dy)
          ..close();
        canvas.drawPath(
          quad,
          Paint()
            ..color = isActive
                ? const Color(0xFFE2CBB0).withAlpha(210)
                : (hasLen
                    ? const Color(0xFFBBF7D0).withAlpha(185)
                    : const Color(0xFFCBD5E1).withAlpha(165)),
        );
        final lineColor = isActive
            ? const Color(0xFFE30613)
            : (hasLen ? const Color(0xFF15803D) : const Color(0xFF334155));
        final linePaint = Paint()
          ..color = lineColor
          ..strokeWidth = (isActive ? 2.2 : 1.5) / zoomCompensation;
        canvas.drawLine(
            scaledData.worldToPx(f.innerA),
            scaledData.worldToPx(f.innerB),
            linePaint);
        canvas.drawLine(
            scaledData.worldToPx(f.outerA),
            scaledData.worldToPx(f.outerB),
            linePaint);

        // Draw proportional doors & windows inside true wall thickness
        final resolvedOps = resolveWallOpeningsForRender(wall, f.lengthM);
        for (final op in resolvedOps) {
          _drawScaledFrameOpening(
            canvas,
            scaledData,
            f,
            op,
            zoomCompensation: zoomCompensation,
            drawLabel: drawWallBadges,
          );
        }
      } else {
        final wallPaint = Paint()
          ..color = isActive
              ? const Color(0xFFE30613)
              : (hasLen ? const Color(0xFF16A34A) : const Color(0xFF334155))
          ..strokeWidth = (isActive ? 4.2 : 2.8) / zoomCompensation
          ..strokeCap = StrokeCap.round;
        canvas.drawLine(a, b, wallPaint);

        // Draw proportional doors & windows along PHOTO/unscaled edge using measured wall length
        if (wall != null && ev?.effectiveLengthM != null) {
          final wLenM = ev!.effectiveLengthM!;
          final resolvedOps = resolveWallOpeningsForRender(wall, wLenM);
          if (resolvedOps.isNotEmpty) {
            _drawEdgeNormalizedOpenings(
              canvas,
              a,
              b,
              Offset(cx, cy),
              wLenM,
              resolvedOps,
              zoomCompensation: zoomCompensation,
            );
          }
        }
      }

      if (drawWallBadges && wall != null) {
        final mid = Offset((a.dx + b.dx) / 2, (a.dy + b.dy) / 2);
        var badgePos = mid;
        if (scaledData != null) {
          final f = frames[i];
          final edgeOut = f.averageThicknessM * scaledData.scale + 16.0;
          badgePos = Offset(
            mid.dx + f.outX * edgeOut,
            mid.dy + f.outY * edgeOut,
          );
        } else {
          final ox = mid.dx - cx;
          final oy = mid.dy - cy;
          final om = math.sqrt(ox * ox + oy * oy);
          if (om > 1.0) {
            badgePos = Offset(mid.dx + (ox / om) * 14.0, mid.dy + (oy / om) * 14.0);
          }
        }
        final label = hasLen
            ? '${wall.code}: ${ev!.effectiveLengthM!.toStringAsFixed(2)}m'
            : wall.code;
        _drawBadge(
          canvas,
          badgePos,
          label,
          isActive
              ? const Color(0xFFE30613)
              : (hasLen ? const Color(0xFF15803D) : const Color(0xFF1E293B)),
        );
      }
    }

    // Draw room stairs inside scaled plan preview
    if (scaledData != null && room.stairs.isNotEmpty) {
      for (final st in room.stairs) {
        final geom = computeRoomStairGeometry(st);
        if (geom.outerPolygon.length < 3) continue;
        final stPath = Path()
          ..moveTo(scaledData.worldToPx(geom.outerPolygon.first).dx,
              scaledData.worldToPx(geom.outerPolygon.first).dy);
        for (final p in geom.outerPolygon.skip(1)) {
          final px = scaledData.worldToPx(p);
          stPath.lineTo(px.dx, px.dy);
        }
        stPath.close();
        canvas.drawPath(
          stPath,
          Paint()
            ..color = isDarkTheme
                ? const Color(0xFF0F766E).withAlpha(65)
                : const Color(0xFFEFE6D8).withAlpha(230),
        );
        final lineP = Paint()
          ..color = isDarkTheme
              ? const Color(0xFF5EEAD4).withAlpha(210)
              : const Color(0xFF0F766E).withAlpha(210)
          ..strokeWidth = 1.1 / zoomCompensation;
        for (final seg in geom.treadLines) {
          canvas.drawLine(
            scaledData.worldToPx(seg.$1),
            scaledData.worldToPx(seg.$2),
            lineP,
          );
        }
        canvas.drawPath(
          stPath,
          Paint()
            ..color = lineP.color
            ..style = PaintingStyle.stroke
            ..strokeWidth = 1.5 / zoomCompensation,
        );
        if (geom.walkLine.length >= 2) {
          final wp = Path()
            ..moveTo(scaledData.worldToPx(geom.walkLine.first).dx,
                scaledData.worldToPx(geom.walkLine.first).dy);
          for (final p in geom.walkLine.skip(1)) {
            final px = scaledData.worldToPx(p);
            wp.lineTo(px.dx, px.dy);
          }
          canvas.drawPath(
            wp,
            Paint()
              ..color = lineP.color
              ..style = PaintingStyle.stroke
              ..strokeWidth = 1.2 / zoomCompensation,
          );
          canvas.drawLine(
            scaledData.worldToPx(geom.arrowTip),
            scaledData.worldToPx(geom.arrowLeft),
            lineP,
          );
          canvas.drawLine(
            scaledData.worldToPx(geom.arrowTip),
            scaledData.worldToPx(geom.arrowRight),
            lineP,
          );
        }
      }
    }
  }

  void _drawScaledFrameOpening(
    Canvas canvas,
    _SketchDisplayData data,
    OutwardWallFrame f,
    ResolvedWallOpening op, {
    required double zoomCompensation,
    required bool drawLabel,
  }) {
    final dA = op.offsetM;
    final dB = op.offsetM + op.widthM;
    final iA = Point2D(
        f.innerA.x + f.ux * dA, f.innerA.y + f.uy * dA);
    final iB = Point2D(
        f.innerA.x + f.ux * dB, f.innerA.y + f.uy * dB);
    final oA = f.outerPointAtM(dA);
    final oB = f.outerPointAtM(dB);

    final clearQuad = Path()
      ..moveTo(data.worldToPx(iA).dx, data.worldToPx(iA).dy)
      ..lineTo(data.worldToPx(iB).dx, data.worldToPx(iB).dy)
      ..lineTo(data.worldToPx(oB).dx, data.worldToPx(oB).dy)
      ..lineTo(data.worldToPx(oA).dx, data.worldToPx(oA).dy)
      ..close();
    canvas.drawPath(
      clearQuad,
      Paint()
        ..color = isDarkTheme ? const Color(0xFF141210) : const Color(0xFFFAF9F6),
    );

    final opColor = op.kind == OpeningKind.porta
        ? const Color(0xFFD97706)
        : const Color(0xFF0284C7);
    final stroke = Paint()
      ..color = opColor
      ..strokeWidth = 1.6 / zoomCompensation;

    canvas.drawLine(data.worldToPx(iA), data.worldToPx(oA), stroke);
    canvas.drawLine(data.worldToPx(iB), data.worldToPx(oB), stroke);

    if (op.kind == OpeningKind.finestra || op.isPortafinestra) {
      canvas.drawLine(data.worldToPx(iA), data.worldToPx(iB), stroke);
      canvas.drawLine(data.worldToPx(oA), data.worldToPx(oB), stroke);
      final g1A = f.wallPointAtFraction(dA, 0.40);
      final g1B = f.wallPointAtFraction(dB, 0.40);
      final g2A = f.wallPointAtFraction(dA, 0.60);
      final g2B = f.wallPointAtFraction(dB, 0.60);
      canvas.drawLine(data.worldToPx(g1A), data.worldToPx(g1B), stroke);
      canvas.drawLine(data.worldToPx(g2A), data.worldToPx(g2B), stroke);
    }

    if (op.kind == OpeningKind.porta || op.isPortafinestra) {
      final swingVec = op.swingSide == OpeningSwingSide.inward
          ? Point2D(f.inX, f.inY)
          : Point2D(f.outX, f.outY);
      final hinge = op.hingeSide == OpeningHingeSide.left
          ? (op.swingSide == OpeningSwingSide.inward ? iA : oA)
          : (op.swingSide == OpeningSwingSide.inward ? iB : oB);
      final latch = op.hingeSide == OpeningHingeSide.left
          ? (op.swingSide == OpeningSwingSide.inward ? iB : oB)
          : (op.swingSide == OpeningSwingSide.inward ? iA : oA);
      final tip = Point2D(
          hinge.x + swingVec.x * op.widthM, hinge.y + swingVec.y * op.widthM);
      final hPx = data.worldToPx(hinge);
      final lPx = data.worldToPx(latch);
      final tPx = data.worldToPx(tip);
      canvas.drawLine(hPx, tPx, stroke);

      final rPx = op.widthM * data.scale;
      if (rPx.isFinite && rPx >= 2.0) {
        final a1 = math.atan2(lPx.dy - hPx.dy, lPx.dx - hPx.dx);
        final a2 = math.atan2(tPx.dy - hPx.dy, tPx.dx - hPx.dx);
        double sweep = a2 - a1;
        while (sweep > math.pi) {
          sweep -= 2 * math.pi;
        }
        while (sweep < -math.pi) {
          sweep += 2 * math.pi;
        }
        canvas.drawArc(
          Rect.fromCircle(center: hPx, radius: rPx),
          a1,
          sweep,
          false,
          Paint()
            ..color = opColor.withAlpha(175)
            ..style = PaintingStyle.stroke
            ..strokeWidth = 1.2 / zoomCompensation,
        );
      }
    }

    // Small compact width tag when wide enough on screen
    if (drawLabel && op.widthM * data.scale >= 28.0) {
      final mid = data.worldToPx(Point2D(
        (iA.x + iB.x) / 2.0 + f.inX * 0.24,
        (iA.y + iB.y) / 2.0 + f.inY * 0.24,
      ));
      final shortPrefix = op.kind == OpeningKind.porta
          ? 'P'
          : (op.isPortafinestra ? 'PF' : 'F');
      final tp = TextPainter(
        text: TextSpan(
          text: '$shortPrefix ${op.widthM.toStringAsFixed(2)}',
          style: TextStyle(
            color: opColor,
            fontSize: 8.5,
            fontWeight: FontWeight.w800,
          ),
        ),
        textDirection: TextDirection.ltr,
      )..layout();
      tp.paint(canvas, Offset(mid.dx - tp.width / 2, mid.dy - tp.height / 2));
    }
  }

  void _drawEdgeNormalizedOpenings(
    Canvas canvas,
    Offset a,
    Offset b,
    Offset centroid,
    double wallLenM,
    List<ResolvedWallOpening> ops, {
    required double zoomCompensation,
  }) {
    final dx = b.dx - a.dx;
    final dy = b.dy - a.dy;
    final edgePx = math.sqrt(dx * dx + dy * dy);
    if (edgePx < 6.0 || wallLenM <= 0.05) return;
    final ux = dx / edgePx;
    final uy = dy / edgePx;
    double nx = -uy;
    double ny = ux;
    final midX = (a.dx + b.dx) / 2.0;
    final midY = (a.dy + b.dy) / 2.0;
    if ((centroid.dx - midX) * nx + (centroid.dy - midY) * ny < 0) {
      nx = -nx;
      ny = -ny;
    }

    for (final op in ops) {
      final t1 = (op.offsetM / wallLenM).clamp(0.0, 1.0).toDouble();
      final t2 = ((op.offsetM + op.widthM) / wallLenM).clamp(t1, 1.0).toDouble();
      final p1 = Offset(a.dx + dx * t1, a.dy + dy * t1);
      final p2 = Offset(a.dx + dx * t2, a.dy + dy * t2);
      final opColor = op.kind == OpeningKind.porta
          ? const Color(0xFFD97706)
          : const Color(0xFF0284C7);
      final opPx = (t2 - t1) * edgePx;

      canvas.drawLine(
        p1,
        p2,
        Paint()
          ..color = opColor
          ..strokeWidth = 5.5 / zoomCompensation
          ..strokeCap = StrokeCap.butt,
      );
      if (op.kind == OpeningKind.porta || op.isPortafinestra) {
        final tip = Offset(p1.dx + nx * opPx, p1.dy + ny * opPx);
        final swingPaint = Paint()
          ..color = opColor.withAlpha(200)
          ..strokeWidth = 1.4 / zoomCompensation
          ..style = PaintingStyle.stroke;
        canvas.drawLine(p1, tip, swingPaint);
        if (opPx.isFinite && opPx >= 2.0) {
          final a1 = math.atan2(p2.dy - p1.dy, p2.dx - p1.dx);
          final a2 = math.atan2(tip.dy - p1.dy, tip.dx - p1.dx);
          double sweep = a2 - a1;
          while (sweep > math.pi) {
            sweep -= 2 * math.pi;
          }
          while (sweep < -math.pi) {
            sweep += 2 * math.pi;
          }
          canvas.drawArc(
            Rect.fromCircle(center: p1, radius: opPx),
            a1,
            sweep,
            false,
            swingPaint,
          );
        }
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
    _SketchDisplayData? displayData,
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

      if (snapCornersImg.isNotEmpty) {
        final mapper = PlanCoordinateMapper(
          canvasSize: size,
          imgWidth: imgW,
          imgHeight: imgH,
          zoom: photoZoom,
          panX: photoPanX,
          panY: photoPanY,
        );
        for (final c in snapCornersImg) {
          final cp = mapper.imgToCanvas(c);
          if ((cp - dragPt).distance > loupeRadius / loupeZoom + 8) continue;
          canvas.drawCircle(
            cp,
            2.8 / loupeZoom,
            Paint()..color = const Color(0xFF0891B2).withAlpha(210),
          );
        }
      }
    }

    _drawSceneGeometry(
      canvas,
      size,
      pts,
      verts,
      displayData: displayData,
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

    // Header badge inside loupe top (shows magnetic snap lock state)
    final isSnapped = activeSnap?.isSnapped ?? false;
    final badgeText = isSnapped
        ? '$label · ${activeSnap!.badgeLabel}'
        : 'LENTE $label (2.8x)';
    final badgeColor =
        isSnapped ? const Color(0xFF0891B2) : const Color(0xFF1E293B);
    final tp = TextPainter(
      text: TextSpan(
        text: badgeText,
        style: const TextStyle(
          color: Colors.white,
          fontSize: 9,
          fontWeight: FontWeight.w800,
        ),
      ),
      textDirection: TextDirection.ltr,
    )..layout();
    final badgeRect = RRect.fromRectAndRadius(
      Rect.fromCenter(
        center: Offset(loupeCenter.dx, loupeCenter.dy - loupeRadius + 13),
        width: math.max(82.0, tp.width + 14.0),
        height: 16,
      ),
      const Radius.circular(4),
    );
    canvas.drawRRect(badgeRect, Paint()..color = badgeColor);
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
