import 'dart:io';
import 'dart:math' as math;
import 'dart:ui' as ui;
import 'package:flutter/material.dart';
import '../models/survey_models.dart';
import '../services/crosshair_renderer.dart';
import '../services/internal_geometry.dart';
import '../services/plan_edge_detector.dart';

class PlanTraceResult {
  final List<RoomSketchVertex> vertices;
  final List<DetectedWallOpening> detectedOpenings;
  final bool applyDetectedOpenings;
  final double photoZoom;
  final double photoPanX;
  final double photoPanY;
  final bool magnetEnabled;
  final String? summary;

  const PlanTraceResult({
    required this.vertices,
    required this.detectedOpenings,
    required this.applyDetectedOpenings,
    required this.photoZoom,
    required this.photoPanX,
    required this.photoPanY,
    required this.magnetEnabled,
    this.summary,
  });
}

enum _TraceToolMode {
  move,
  addPoint,
  detectRoom,
}

Future<PlanTraceResult?> showPlanTraceFullscreenModal(
  BuildContext context, {
  required InternalRoom room,
  required ui.Image? decodedPhoto,
  required PlanSnapIndex? snapIndex,
  required Size sourceCanvasSize,
  required double sourceZoom,
  required double sourcePanX,
  required double sourcePanY,
  required bool isDarkTheme,
  bool initialMagnetEnabled = true,
  bool triggerAutoDetectOnOpen = false,
}) {
  return Navigator.of(context).push<PlanTraceResult>(
    MaterialPageRoute(
      fullscreenDialog: true,
      builder: (_) => _PlanTraceFullscreenModal(
        room: room,
        decodedPhoto: decodedPhoto,
        snapIndex: snapIndex,
        sourceCanvasSize: sourceCanvasSize,
        sourceZoom: sourceZoom,
        sourcePanX: sourcePanX,
        sourcePanY: sourcePanY,
        isDarkTheme: isDarkTheme,
        initialMagnetEnabled: initialMagnetEnabled,
        triggerAutoDetectOnOpen: triggerAutoDetectOnOpen,
      ),
    ),
  );
}

class _PlanTraceFullscreenModal extends StatefulWidget {
  final InternalRoom room;
  final ui.Image? decodedPhoto;
  final PlanSnapIndex? snapIndex;
  final Size sourceCanvasSize;
  final double sourceZoom;
  final double sourcePanX;
  final double sourcePanY;
  final bool isDarkTheme;
  final bool initialMagnetEnabled;
  final bool triggerAutoDetectOnOpen;

  const _PlanTraceFullscreenModal({
    required this.room,
    required this.decodedPhoto,
    required this.snapIndex,
    required this.sourceCanvasSize,
    required this.sourceZoom,
    required this.sourcePanX,
    required this.sourcePanY,
    required this.isDarkTheme,
    required this.initialMagnetEnabled,
    required this.triggerAutoDetectOnOpen,
  });

  @override
  State<_PlanTraceFullscreenModal> createState() =>
      _PlanTraceFullscreenModalState();
}

class _PlanTraceFullscreenModalState extends State<_PlanTraceFullscreenModal> {
  static const double _minZoom = 0.5;
  static const double _maxZoom = 7.0;
  static const Color _snapColor = Color(0xFF0891B2);

  ui.Image? _photo;
  bool _ownsPhoto = false;
  PlanSnapIndex? _snapIndex;
  bool _analyzing = false;
  bool _detecting = false;

  late bool _magnetEnabled;
  bool _photoLocked = true; // Locked on open so drawing with a finger never shifts the plan
  _TraceToolMode _toolMode = _TraceToolMode.move;

  // Working vertices stored in NORMALIZED image coordinates [0..1]
  late List<({String id, String label, Point2D imgPt})> _vertsImg;
  List<DetectedWallOpening> _detectedOpenings = const [];
  bool _applyOpenings = true;
  String? _statusBanner;

  // Fullscreen viewport transform (remapped from sourceCanvasSize on first layout)
  bool _viewInitialized = false;
  double _zoom = 1.0;
  double _panX = 0.0;
  double _panY = 0.0;
  Size _lastCanvasSize = Size.zero;

  // Gesture state
  int? _dragIdx;
  bool _isPlacingPreview = false;
  Offset? _pointerCanvasPos;
  PlanSnapResult? _activeSnap;
  bool _panningBg = false;
  double _startZoom = 1.0;
  double _startPanX = 0.0;
  double _startPanY = 0.0;
  Offset _startFocal = Offset.zero;

  @override
  void initState() {
    super.initState();
    _photo = widget.decodedPhoto;
    _snapIndex = widget.snapIndex;
    _magnetEnabled = widget.initialMagnetEnabled;
    _vertsImg = [];
    _initPhotoAndIndex();
  }

  @override
  void dispose() {
    if (_ownsPhoto) {
      _photo?.dispose();
    }
    super.dispose();
  }

  Future<void> _initPhotoAndIndex() async {
    final path = widget.room.sketchPhotoPath;
    if (_photo == null && path != null && path.isNotEmpty && File(path).existsSync()) {
      final decoded = await decodeFileUiImage(path);
      if (!mounted) {
        decoded?.dispose();
        return;
      }
      _photo = decoded;
      _ownsPhoto = true;
    }

    if (_photo != null && _vertsImg.isEmpty) {
      final srcMapper = PlanCoordinateMapper(
        canvasSize: widget.sourceCanvasSize,
        imgWidth: _photo!.width.toDouble(),
        imgHeight: _photo!.height.toDouble(),
        zoom: widget.sourceZoom,
        panX: widget.sourcePanX,
        panY: widget.sourcePanY,
      );
      _vertsImg = widget.room.sketchVertices.map((v) {
        if (v.hasImgCoords) {
          return (
            id: v.id,
            label: v.label,
            imgPt: Point2D(v.imgU!, v.imgV!),
          );
        }
        final srcPx = Offset(
          (v.xPct / 100.0) * widget.sourceCanvasSize.width,
          (v.yPct / 100.0) * widget.sourceCanvasSize.height,
        );
        return (
          id: v.id,
          label: v.label,
          imgPt: srcMapper.canvasToImg(srcPx),
        );
      }).toList();
    }

    if (mounted) setState(() {});

    if (_photo != null && _snapIndex == null) {
      setState(() => _analyzing = true);
      final idx = await PlanSnapIndex.buildFromUiImage(_photo!);
      if (!mounted) return;
      setState(() {
        _snapIndex = idx;
        _analyzing = false;
      });
    }

    if (widget.triggerAutoDetectOnOpen && mounted && _snapIndex != null) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _runAutoDetect();
      });
    }
  }

  void _ensureViewportInitialized(Size canvasSize) {
    if (_viewInitialized || _photo == null || canvasSize.width < 20 || canvasSize.height < 20) {
      return;
    }
    final srcMapper = PlanCoordinateMapper(
      canvasSize: widget.sourceCanvasSize,
      imgWidth: _photo!.width.toDouble(),
      imgHeight: _photo!.height.toDouble(),
      zoom: widget.sourceZoom,
      panX: widget.sourcePanX,
      panY: widget.sourcePanY,
    );
    final remapped = srcMapper.remapTransformTo(
      targetSize: canvasSize,
      minZoom: _minZoom,
      maxZoom: _maxZoom,
      paddingFactor: 1.0,
    );
    _zoom = remapped.zoom;
    _panX = remapped.panX;
    _panY = remapped.panY;
    _viewInitialized = true;
    _lastCanvasSize = canvasSize;

    if (_vertsImg.isEmpty) {
      _vertsImg = widget.room.sketchVertices.map((v) {
        if (v.hasImgCoords) {
          return (
            id: v.id,
            label: v.label,
            imgPt: Point2D(v.imgU!, v.imgV!),
          );
        }
        final srcPx = Offset(
          (v.xPct / 100.0) * widget.sourceCanvasSize.width,
          (v.yPct / 100.0) * widget.sourceCanvasSize.height,
        );
        return (
          id: v.id,
          label: v.label,
          imgPt: srcMapper.canvasToImg(srcPx),
        );
      }).toList();
    }
  }

  PlanCoordinateMapper? _currentMapper(Size canvasSize) {
    if (_photo == null) return null;
    return PlanCoordinateMapper(
      canvasSize: canvasSize,
      imgWidth: _photo!.width.toDouble(),
      imgHeight: _photo!.height.toDouble(),
      zoom: _zoom,
      panX: _panX,
      panY: _panY,
    );
  }

  List<({String id, String label, Point2D imgPt})> _relabelImg(
    List<({String id, String label, Point2D imgPt})> raw,
  ) {
    return List.generate(raw.length, (i) {
      return (
        id: raw[i].id,
        label: String.fromCharCode(65 + (i % 26)),
        imgPt: raw[i].imgPt,
      );
    });
  }

  PlanSnapResult _applySnapIfEnabled(
    Offset rawCanvasPos,
    PlanCoordinateMapper mapper, {
    int? ignoreIdx,
  }) {
    if (!_magnetEnabled || _snapIndex == null) {
      return PlanSnapResult(
        canvasPos: rawCanvasPos,
        imgPos: mapper.canvasToImg(rawCanvasPos),
        kind: PlanSnapKind.none,
      );
    }
    final others = <Offset>[];
    for (int i = 0; i < _vertsImg.length; i++) {
      if (i == ignoreIdx) continue;
      others.add(mapper.imgToCanvas(_vertsImg[i].imgPt));
    }
    return _snapIndex!.snapCanvasPoint(
      rawCanvasPos,
      mapper,
      otherCanvasVerts: others,
    );
  }

  Future<void> _runAutoDetect({Point2D? seedOverride}) async {
    if (_photo == null || _detecting) return;
    if (_snapIndex == null) {
      setState(() => _analyzing = true);
      final idx = await PlanSnapIndex.buildFromUiImage(_photo!);
      if (!mounted) return;
      setState(() {
        _snapIndex = idx;
        _analyzing = false;
      });
      if (idx == null) {
        setState(() => _statusBanner = 'Impossibile analizzare la planimetria.');
        return;
      }
    }

    setState(() => _detecting = true);
    final mapper = _lastCanvasSize.width > 20 ? _currentMapper(_lastCanvasSize) : null;

    // Seed defaults to centroid of existing vertices inside the visible area, or view center
    Point2D seed = seedOverride ?? const Point2D(0.5, 0.5);
    double minU = 0.0, minV = 0.0, maxU = 1.0, maxV = 1.0;
    if (mapper != null) {
      final tl = mapper.canvasToImg(Offset.zero);
      final br = mapper.canvasToImg(Offset(_lastCanvasSize.width, _lastCanvasSize.height));
      minU = math.max(0.0, math.min(tl.x, br.x));
      maxU = math.min(1.0, math.max(tl.x, br.x));
      minV = math.max(0.0, math.min(tl.y, br.y));
      maxV = math.min(1.0, math.max(tl.y, br.y));
      if (seedOverride == null) {
        final viewCenter = mapper.canvasToImg(
          Offset(_lastCanvasSize.width * 0.5, _lastCanvasSize.height * 0.5),
        );
        if (_vertsImg.length >= 3) {
          double sx = 0, sy = 0;
          for (final v in _vertsImg) {
            sx += v.imgPt.x;
            sy += v.imgPt.y;
          }
          final cPt = Point2D(sx / _vertsImg.length, sy / _vertsImg.length);
          final insideView = cPt.x >= minU && cPt.x <= maxU && cPt.y >= minV && cPt.y <= maxV;
          seed = insideView ? cPt : viewCenter;
        } else {
          seed = viewCenter;
        }
      }
    }

    final result = _snapIndex!.detectRoomAndOpenings(
      seed,
      minU: minU,
      minV: minV,
      maxU: maxU,
      maxV: maxV,
    );

    if (!mounted) return;
    if (result.isSuccess) {
      final nextVerts = List.generate(result.verticesImg.length, (i) {
        return (
          id: i < _vertsImg.length ? _vertsImg[i].id : makeInternalId('vx'),
          label: String.fromCharCode(65 + (i % 26)),
          imgPt: result.verticesImg[i],
        );
      });
      setState(() {
        _vertsImg = nextVerts;
        _detectedOpenings = result.openings;
        _applyOpenings = result.openings.isNotEmpty;
        _detecting = false;
        _toolMode = _TraceToolMode.move;
        _statusBanner = 'Rilevato: ${result.summary}';
      });
    } else {
      setState(() {
        _detecting = false;
        _statusBanner = result.summary;
      });
    }
  }

  void _resetFourCorners(Size canvasSize) {
    final mapper = _currentMapper(canvasSize);
    if (mapper == null) return;
    final padX = canvasSize.width * 0.22;
    final padY = canvasSize.height * 0.22;
    final corners = [
      Offset(padX, padY),
      Offset(canvasSize.width - padX, padY),
      Offset(canvasSize.width - padX, canvasSize.height - padY),
      Offset(padX, canvasSize.height - padY),
    ];
    setState(() {
      _vertsImg = List.generate(4, (i) {
        final snapped = _applySnapIfEnabled(corners[i], mapper);
        return (
          id: i < _vertsImg.length ? _vertsImg[i].id : makeInternalId('vx'),
          label: String.fromCharCode(65 + i),
          imgPt: snapped.imgPos,
        );
      });
      _detectedOpenings = const [];
      _statusBanner = 'Riquadro 4 angoli pronto';
    });
  }

  void _deleteLastVertex() {
    if (_vertsImg.length <= 3) return;
    setState(() {
      _vertsImg = _relabelImg(_vertsImg.sublist(0, _vertsImg.length - 1));
      _detectedOpenings = const [];
    });
  }

  void _insertVertexInLongestEdge() {
    if (_vertsImg.length >= 12) return;
    int bestI = 0;
    double bestLen = -1;
    for (int i = 0; i < _vertsImg.length; i++) {
      final a = _vertsImg[i].imgPt;
      final b = _vertsImg[(i + 1) % _vertsImg.length].imgPt;
      final d = math.pow(b.x - a.x, 2) + math.pow(b.y - a.y, 2);
      if (d > bestLen) {
        bestLen = d.toDouble();
        bestI = i;
      }
    }
    final a = _vertsImg[bestI].imgPt;
    final b = _vertsImg[(bestI + 1) % _vertsImg.length].imgPt;
    final next = [..._vertsImg];
    next.insert(
      bestI + 1,
      (
        id: makeInternalId('vx'),
        label: 'X',
        imgPt: Point2D((a.x + b.x) * 0.5, (a.y + b.y) * 0.5),
      ),
    );
    setState(() {
      _vertsImg = _relabelImg(next);
      _detectedOpenings = const [];
    });
  }

  void _onScaleStart(ScaleStartDetails details, Size size) {
    final mapper = _currentMapper(size);
    if (mapper == null) return;
    final pos = details.localFocalPoint;

    _startZoom = _zoom;
    _startPanX = _panX;
    _startPanY = _panY;
    _startFocal = pos;

    if (!_photoLocked && details.pointerCount >= 2) {
      setState(() {
        _dragIdx = null;
        _isPlacingPreview = false;
        _activeSnap = null;
        _panningBg = true;
      });
      return;
    }

    if (_toolMode == _TraceToolMode.detectRoom) {
      final imgPt = mapper.canvasToImg(pos);
      _runAutoDetect(seedOverride: imgPt);
      return;
    }

    if (_toolMode == _TraceToolMode.addPoint) {
      if (_vertsImg.length >= 12) {
        setState(() => _statusBanner = 'Massimo 12 vertici raggiunti.');
        return;
      }
      final snap = _applySnapIfEnabled(pos, mapper);
      setState(() {
        _isPlacingPreview = true;
        _pointerCanvasPos = snap.canvasPos;
        _activeSnap = snap;
      });
      return;
    }

    // Move tool: check vertex hit with generous finger radius
    int? hit;
    double bestD = 38.0;
    for (int i = 0; i < _vertsImg.length; i++) {
      final p = mapper.imgToCanvas(_vertsImg[i].imgPt);
      final d = (p - pos).distance;
      if (d < bestD) {
        bestD = d;
        hit = i;
      }
    }
    if (hit != null) {
      final snap = _applySnapIfEnabled(pos, mapper, ignoreIdx: hit);
      setState(() {
        _dragIdx = hit;
        _pointerCanvasPos = snap.canvasPos;
        _activeSnap = snap;
        _panningBg = false;
      });
      return;
    }

    if (!_photoLocked) {
      setState(() => _panningBg = true);
    }
  }

  void _onScaleUpdate(ScaleUpdateDetails details, Size size) {
    final mapper = _currentMapper(size);
    if (mapper == null) return;
    final pos = details.localFocalPoint;

    if (!_photoLocked && details.pointerCount >= 2 && !_panningBg) {
      setState(() {
        _dragIdx = null;
        _isPlacingPreview = false;
        _activeSnap = null;
        _panningBg = true;
        _startZoom = _zoom;
        _startPanX = _panX;
        _startPanY = _panY;
        _startFocal = pos;
      });
    }

    if (_panningBg) {
      final center = Offset(size.width * 0.5, size.height * 0.5);
      final nextZoom =
          (_startZoom * details.scale).clamp(_minZoom, _maxZoom).toDouble();
      final ratio = _startZoom > 0 ? nextZoom / _startZoom : 1.0;
      setState(() {
        _zoom = nextZoom;
        _panX = (pos.dx - center.dx) -
            ratio * ((_startFocal.dx - center.dx) - _startPanX);
        _panY = (pos.dy - center.dy) -
            ratio * ((_startFocal.dy - center.dy) - _startPanY);
      });
      return;
    }

    if (_dragIdx != null) {
      final idx = _dragIdx!;
      final snap = _applySnapIfEnabled(pos, mapper, ignoreIdx: idx);
      final next = [..._vertsImg];
      next[idx] = (
        id: next[idx].id,
        label: next[idx].label,
        imgPt: snap.imgPos,
      );
      setState(() {
        _vertsImg = next;
        _pointerCanvasPos = snap.canvasPos;
        _activeSnap = snap;
      });
      return;
    }

    if (_isPlacingPreview) {
      final snap = _applySnapIfEnabled(pos, mapper);
      setState(() {
        _pointerCanvasPos = snap.canvasPos;
        _activeSnap = snap;
      });
    }
  }

  void _onScaleEnd(ScaleEndDetails details, Size size) {
    final mapper = _currentMapper(size);
    if (_isPlacingPreview && mapper != null && _activeSnap != null) {
      if (_vertsImg.length < 12) {
        final next = [
          ..._vertsImg,
          (
            id: makeInternalId('vx'),
            label: 'X',
            imgPt: _activeSnap!.imgPos,
          ),
        ];
        setState(() {
          _vertsImg = _relabelImg(next);
          _detectedOpenings = const [];
          _statusBanner =
              'Punto ${String.fromCharCode(65 + (next.length - 1) % 26)} aggiunto'
              '${_activeSnap!.isSnapped ? ' (${_activeSnap!.badgeLabel})' : ''}';
        });
      }
    }
    setState(() {
      _dragIdx = null;
      _isPlacingPreview = false;
      _pointerCanvasPos = null;
      _activeSnap = null;
      _panningBg = false;
    });
  }

  void _onLongPressVertex(LongPressStartDetails details, Size size) {
    if (_vertsImg.length <= 3) return;
    final mapper = _currentMapper(size);
    if (mapper == null) return;
    final pos = details.localPosition;
    int? hit;
    double bestD = 32.0;
    for (int i = 0; i < _vertsImg.length; i++) {
      final d = (mapper.imgToCanvas(_vertsImg[i].imgPt) - pos).distance;
      if (d < bestD) {
        bestD = d;
        hit = i;
      }
    }
    if (hit != null) {
      final removedLbl = _vertsImg[hit].label;
      final next = [..._vertsImg]..removeAt(hit);
      setState(() {
        _vertsImg = _relabelImg(next);
        _detectedOpenings = const [];
        _statusBanner = 'Vertice $removedLbl rimosso';
      });
    }
  }

  void _saveAndClose() {
    if (_photo == null) {
      Navigator.of(context).pop(null);
      return;
    }

    // Remap current fullscreen transform back into sourceCanvasSize
    final curMapper = PlanCoordinateMapper(
      canvasSize: _lastCanvasSize.width > 20
          ? _lastCanvasSize
          : widget.sourceCanvasSize,
      imgWidth: _photo!.width.toDouble(),
      imgHeight: _photo!.height.toDouble(),
      zoom: _zoom,
      panX: _panX,
      panY: _panY,
    );
    final backTf = curMapper.remapTransformTo(
      targetSize: widget.sourceCanvasSize,
      minZoom: 0.5,
      maxZoom: 6.0,
      paddingFactor: 1.0,
    );

    final outMapper = PlanCoordinateMapper(
      canvasSize: widget.sourceCanvasSize,
      imgWidth: _photo!.width.toDouble(),
      imgHeight: _photo!.height.toDouble(),
      zoom: backTf.zoom,
      panX: backTf.panX,
      panY: backTf.panY,
    );

    final outVerts = List.generate(_vertsImg.length, (i) {
      final imgPt = _vertsImg[i].imgPt;
      final px = outMapper.imgToCanvas(imgPt);
      return RoomSketchVertex(
        id: _vertsImg[i].id,
        label: String.fromCharCode(65 + (i % 26)),
        xPct: ((px.dx / widget.sourceCanvasSize.width) * 100.0)
            .clamp(0.5, 99.5)
            .toDouble(),
        yPct: ((px.dy / widget.sourceCanvasSize.height) * 100.0)
            .clamp(0.5, 99.5)
            .toDouble(),
        imgU: imgPt.x,
        imgV: imgPt.y,
      );
    });

    Navigator.of(context).pop(
      PlanTraceResult(
        vertices: outVerts,
        detectedOpenings: _detectedOpenings,
        applyDetectedOpenings: _applyOpenings && _detectedOpenings.isNotEmpty,
        photoZoom: backTf.zoom,
        photoPanX: backTf.panX,
        photoPanY: backTf.panY,
        magnetEnabled: _magnetEnabled,
        summary: _statusBanner,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final isDark = widget.isDarkTheme;
    final barBg = isDark ? const Color(0xFF1A1715) : const Color(0xFFF6F3EE);
    final doorCount =
        _detectedOpenings.where((o) => o.kind == OpeningKind.porta).length;
    final winCount =
        _detectedOpenings.where((o) => o.kind == OpeningKind.finestra).length;

    return Scaffold(
      backgroundColor: isDark ? const Color(0xFF12100E) : const Color(0xFFECE8E1),
      appBar: AppBar(
        backgroundColor: barBg,
        elevation: 0,
        leading: IconButton(
          icon: const Icon(Icons.close),
          tooltip: 'Chiudi senza salvare',
          onPressed: () => Navigator.of(context).pop(null),
        ),
        title: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              'Disegna punti · ${widget.room.name}',
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(fontSize: 15.5, fontWeight: FontWeight.w800),
            ),
            Text(
              _photoLocked
                  ? 'Planimetria bloccata · ${_vertsImg.length} vertici'
                  : 'Sfondo sbloccato · pizzica 2 dita per zoom',
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                fontSize: 11,
                fontWeight: FontWeight.w600,
                color: _photoLocked ? const Color(0xFF0F766E) : const Color(0xFFD97706),
              ),
            ),
          ],
        ),
        actions: [
          Padding(
            padding: const EdgeInsets.only(right: 10),
            child: FilledButton.icon(
              style: FilledButton.styleFrom(
                backgroundColor: const Color(0xFFE30613),
                visualDensity: VisualDensity.compact,
                padding: const EdgeInsets.symmetric(horizontal: 12),
              ),
              onPressed: _saveAndClose,
              icon: const Icon(Icons.check, size: 17),
              label: const Text(
                'Applica',
                style: TextStyle(fontWeight: FontWeight.w800),
              ),
            ),
          ),
        ],
      ),
      body: SafeArea(
        child: Column(
          children: [
            // Spacious single Wrap toolbar
            Container(
              width: double.infinity,
              padding: const EdgeInsets.fromLTRB(10, 8, 10, 8),
              decoration: BoxDecoration(
                color: barBg,
                border: Border(
                  bottom: BorderSide(color: Theme.of(context).dividerColor),
                ),
              ),
              child: Wrap(
                spacing: 6,
                runSpacing: 6,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  ChoiceChip(
                    visualDensity: VisualDensity.compact,
                    avatar: const Icon(Icons.open_with, size: 15),
                    label: const Text('Sposta', style: TextStyle(fontSize: 12)),
                    selected: _toolMode == _TraceToolMode.move,
                    onSelected: (_) =>
                        setState(() => _toolMode = _TraceToolMode.move),
                  ),
                  ChoiceChip(
                    visualDensity: VisualDensity.compact,
                    avatar: const Icon(Icons.add_location_alt_outlined, size: 15),
                    label: const Text('+ Punto', style: TextStyle(fontSize: 12)),
                    selected: _toolMode == _TraceToolMode.addPoint,
                    onSelected: (_) =>
                        setState(() => _toolMode = _TraceToolMode.addPoint),
                  ),
                  ChoiceChip(
                    visualDensity: VisualDensity.compact,
                    avatar: const Icon(Icons.auto_fix_high, size: 15),
                    label: const Text('Tocca stanza', style: TextStyle(fontSize: 12)),
                    selected: _toolMode == _TraceToolMode.detectRoom,
                    onSelected: (_) => setState(() {
                      _toolMode = _TraceToolMode.detectRoom;
                      _statusBanner = 'Tocca dentro la stanza da rilevare';
                    }),
                  ),
                  FilledButton.tonalIcon(
                    style: FilledButton.styleFrom(
                      visualDensity: VisualDensity.compact,
                      backgroundColor: const Color(0xFF0F766E).withAlpha(32),
                      foregroundColor: const Color(0xFF0F766E),
                    ),
                    onPressed: (_detecting || _analyzing) ? null : () => _runAutoDetect(),
                    icon: (_detecting || _analyzing)
                        ? const SizedBox(
                            width: 14,
                            height: 14,
                            child: CircularProgressIndicator(strokeWidth: 2),
                          )
                        : const Icon(Icons.crop_free, size: 16),
                    label: const Text(
                      'Rileva stanza',
                      style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700),
                    ),
                  ),
                  FilterChip(
                    visualDensity: VisualDensity.compact,
                    avatar: Icon(
                      Icons.grid_goldenratio,
                      size: 15,
                      color: _magnetEnabled ? _snapColor : null,
                    ),
                    label: Text(
                      'Calamita',
                      style: TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w700,
                        color: _magnetEnabled ? _snapColor : null,
                      ),
                    ),
                    selected: _magnetEnabled,
                    selectedColor: _snapColor.withAlpha(35),
                    onSelected: (v) => setState(() => _magnetEnabled = v),
                  ),
                  FilterChip(
                    visualDensity: VisualDensity.compact,
                    avatar: Icon(
                      _photoLocked ? Icons.lock : Icons.lock_open,
                      size: 15,
                    ),
                    label: Text(
                      _photoLocked ? 'Bloccata' : 'Sbloccata',
                      style: const TextStyle(fontSize: 12),
                    ),
                    selected: _photoLocked,
                    onSelected: (v) => setState(() => _photoLocked = v),
                  ),
                  ActionChip(
                    visualDensity: VisualDensity.compact,
                    avatar: const Icon(Icons.add_circle_outline, size: 15),
                    label: const Text('+ Lato', style: TextStyle(fontSize: 12)),
                    onPressed: _vertsImg.length < 12 ? _insertVertexInLongestEdge : null,
                  ),
                  ActionChip(
                    visualDensity: VisualDensity.compact,
                    avatar: const Icon(Icons.remove_circle_outline, size: 15),
                    label: const Text('- Ultimo', style: TextStyle(fontSize: 12)),
                    onPressed: _vertsImg.length > 3 ? _deleteLastVertex : null,
                  ),
                  ActionChip(
                    visualDensity: VisualDensity.compact,
                    avatar: const Icon(Icons.crop_square, size: 15),
                    label: const Text('4 Angoli', style: TextStyle(fontSize: 12)),
                    onPressed: _lastCanvasSize.width > 20
                        ? () => _resetFourCorners(_lastCanvasSize)
                        : null,
                  ),
                ],
              ),
            ),

            // Full-bleed finger drawing canvas
            Expanded(
              child: LayoutBuilder(
                builder: (context, constraints) {
                  final size = Size(constraints.maxWidth, constraints.maxHeight);
                  _lastCanvasSize = size;
                  _ensureViewportInitialized(size);
                  final mapper = _currentMapper(size);

                  return Stack(
                    fit: StackFit.expand,
                    children: [
                      if (_photo == null)
                        const Center(child: CircularProgressIndicator())
                      else if (mapper != null)
                        GestureDetector(
                          behavior: HitTestBehavior.opaque,
                          onScaleStart: (d) => _onScaleStart(d, size),
                          onScaleUpdate: (d) => _onScaleUpdate(d, size),
                          onScaleEnd: (d) => _onScaleEnd(d, size),
                          onLongPressStart: (d) => _onLongPressVertex(d, size),
                          child: ClipRect(
                            child: Stack(
                              fit: StackFit.expand,
                              children: [
                                Transform.translate(
                                  offset: Offset(_panX, _panY),
                                  child: Transform.scale(
                                    scale: _zoom,
                                    child: Image.file(
                                      File(widget.room.sketchPhotoPath!),
                                      fit: BoxFit.contain,
                                    ),
                                  ),
                                ),
                                CustomPaint(
                                  painter: _PlanTracePainter(
                                    photo: _photo!,
                                    mapper: mapper,
                                    vertsImg: _vertsImg,
                                    detectedOpenings: _applyOpenings
                                        ? _detectedOpenings
                                        : const [],
                                    snapCornersImg:
                                        (_magnetEnabled && _snapIndex != null)
                                            ? _snapIndex!.cornersImg
                                            : const [],
                                    dragIdx: _dragIdx,
                                    isPlacingPreview: _isPlacingPreview,
                                    activeSnap: _activeSnap,
                                    isDarkTheme: isDark,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),

                      // Floating compact zoom controls when unlocked
                      if (!_photoLocked && _photo != null)
                        Positioned(
                          right: 12,
                          top: 12,
                          child: Card(
                            elevation: 3,
                            margin: EdgeInsets.zero,
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(12),
                            ),
                            child: Column(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                IconButton(
                                  visualDensity: VisualDensity.compact,
                                  icon: const Icon(Icons.add, size: 19),
                                  onPressed: () => setState(() {
                                    _zoom = (_zoom * 1.25)
                                        .clamp(_minZoom, _maxZoom)
                                        .toDouble();
                                  }),
                                ),
                                Text(
                                  '${_zoom.toStringAsFixed(1)}x',
                                  style: const TextStyle(
                                    fontSize: 10.5,
                                    fontWeight: FontWeight.w800,
                                  ),
                                ),
                                IconButton(
                                  visualDensity: VisualDensity.compact,
                                  icon: const Icon(Icons.remove, size: 19),
                                  onPressed: () => setState(() {
                                    _zoom = (_zoom / 1.25)
                                        .clamp(_minZoom, _maxZoom)
                                        .toDouble();
                                  }),
                                ),
                              ],
                            ),
                          ),
                        ),

                      // Bottom helper / detection summary pill
                      Positioned(
                        left: 12,
                        right: 12,
                        bottom: 12,
                        child: Container(
                          padding: const EdgeInsets.symmetric(
                              horizontal: 12, vertical: 8),
                          decoration: BoxDecoration(
                            color: (isDark
                                    ? const Color(0xFF0F172A)
                                    : Colors.white)
                                .withAlpha(242),
                            borderRadius: BorderRadius.circular(12),
                            border: Border.all(
                              color: _detectedOpenings.isNotEmpty
                                  ? const Color(0xFF0F766E).withAlpha(140)
                                  : Theme.of(context).dividerColor,
                            ),
                            boxShadow: [
                              BoxShadow(
                                color: Colors.black.withAlpha(30),
                                blurRadius: 8,
                                offset: const Offset(0, 2),
                              ),
                            ],
                          ),
                          child: Row(
                            children: [
                              Expanded(
                                child: Text(
                                  _statusBanner ??
                                      (_toolMode == _TraceToolMode.detectRoom
                                          ? 'Tocca dentro la stanza: rileverà bordi, porte e finestre'
                                          : (_toolMode == _TraceToolMode.addPoint
                                              ? 'Tocca o trascina per aggiungere un vertice con calamita'
                                              : 'Trascina i vertici (lente 2.8x + calamita) · Tieni premuto per eliminare')),
                                  style: TextStyle(
                                    fontSize: 12,
                                    fontWeight: FontWeight.w700,
                                    color: isDark
                                        ? const Color(0xFFE2E8F0)
                                        : const Color(0xFF1E293B),
                                  ),
                                ),
                              ),
                              if (_detectedOpenings.isNotEmpty) ...[
                                const SizedBox(width: 8),
                                FilterChip(
                                  visualDensity: VisualDensity.compact,
                                  label: Text(
                                    'Luci (${doorCount}P/${winCount}F)',
                                    style: const TextStyle(
                                      fontSize: 11,
                                      fontWeight: FontWeight.w800,
                                    ),
                                  ),
                                  selected: _applyOpenings,
                                  onSelected: (v) =>
                                      setState(() => _applyOpenings = v),
                                ),
                              ],
                            ],
                          ),
                        ),
                      ),
                    ],
                  );
                },
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _PlanTracePainter extends CustomPainter {
  static const Color _snapColor = Color(0xFF0891B2);

  final ui.Image photo;
  final PlanCoordinateMapper mapper;
  final List<({String id, String label, Point2D imgPt})> vertsImg;
  final List<DetectedWallOpening> detectedOpenings;
  final List<Point2D> snapCornersImg;
  final int? dragIdx;
  final bool isPlacingPreview;
  final PlanSnapResult? activeSnap;
  final bool isDarkTheme;

  _PlanTracePainter({
    required this.photo,
    required this.mapper,
    required this.vertsImg,
    required this.detectedOpenings,
    required this.snapCornersImg,
    required this.dragIdx,
    required this.isPlacingPreview,
    required this.activeSnap,
    required this.isDarkTheme,
  });

  @override
  void paint(Canvas canvas, Size size) {
    final pts = vertsImg.map((v) => mapper.imgToCanvas(v.imgPt)).toList();

    // Polygon fill + perimeter walls + detected openings
    _paintGeometry(canvas, pts, zoomComp: 1.0, showBadges: true);

    // Subtle snap guide line (for ortho 90° alignment)
    if (activeSnap != null &&
        activeSnap!.guideFrom != null &&
        activeSnap!.guideTo != null) {
      final p = Paint()
        ..color = _snapColor.withAlpha(210)
        ..strokeWidth = 1.6;
      _drawDashedLine(canvas, activeSnap!.guideFrom!, activeSnap!.guideTo!, p);
    }

    // Active snap target ring on main canvas
    if (activeSnap != null && activeSnap!.isSnapped) {
      final sp = activeSnap!.canvasPos;
      canvas.drawCircle(
        sp,
        15,
        Paint()
          ..color = _snapColor.withAlpha(210)
          ..style = PaintingStyle.stroke
          ..strokeWidth = 2.0,
      );
    }

    // Preview marker while placing a new vertex
    if (isPlacingPreview && activeSnap != null) {
      final pp = activeSnap!.canvasPos;
      if (pts.isNotEmpty) {
        canvas.drawLine(
          pts.last,
          pp,
          Paint()
            ..color = const Color(0xFFE30613).withAlpha(180)
            ..strokeWidth = 2.5,
        );
      }
      _drawPin(
        canvas,
        pp,
        String.fromCharCode(65 + pts.length % 26),
        isActive: true,
        snapped: activeSnap!.isSnapped,
      );
    }

    // Vertex pins
    for (int i = 0; i < pts.length; i++) {
      final isActive = dragIdx == i;
      _drawPin(
        canvas,
        pts[i],
        vertsImg[i].label,
        isActive: isActive,
        snapped: isActive && (activeSnap?.isSnapped ?? false),
      );
    }

    // Precision 2.8x Magnifying Loupe while dragging or adding a vertex
    if (activeSnap != null && (dragIdx != null || isPlacingPreview)) {
      final focusPx = activeSnap!.canvasPos;
      final label = dragIdx != null && dragIdx! < vertsImg.length
          ? vertsImg[dragIdx!].label
          : String.fromCharCode(65 + pts.length % 26);
      _drawLoupe(canvas, size, focusPx, label, pts);
    }
  }

  void _paintGeometry(
    Canvas canvas,
    List<Offset> pts, {
    required double zoomComp,
    required bool showBadges,
  }) {
    if (pts.length >= 3) {
      final path = Path()..moveTo(pts.first.dx, pts.first.dy);
      for (final p in pts.skip(1)) {
        path.lineTo(p.dx, p.dy);
      }
      path.close();
      canvas.drawPath(
        path,
        Paint()..color = const Color(0xFFEBDCCB).withAlpha(90),
      );
    }

    if (pts.length < 2) return;

    double cx = 0, cy = 0;
    for (final p in pts) {
      cx += p.dx;
      cy += p.dy;
    }
    cx /= pts.length;
    cy /= pts.length;

    final edgeCount = pts.length >= 3 ? pts.length : pts.length - 1;
    final wallPaint = Paint()
      ..color = const Color(0xFF16A34A)
      ..strokeWidth = 3.0 / zoomComp
      ..strokeCap = StrokeCap.round;

    for (int i = 0; i < edgeCount; i++) {
      final a = pts[i];
      final b = pts[(i + 1) % pts.length];
      canvas.drawLine(a, b, wallPaint);

      // Draw detected openings along this edge
      for (final op in detectedOpenings) {
        if (op.wallIndex != i) continue;
        final dx = b.dx - a.dx;
        final dy = b.dy - a.dy;
        final len = math.sqrt(dx * dx + dy * dy);
        if (len < 8) continue;
        final p1 = Offset(a.dx + dx * op.startFrac, a.dy + dy * op.startFrac);
        final p2 = Offset(a.dx + dx * op.endFrac, a.dy + dy * op.endFrac);
        final opColor = op.kind == OpeningKind.porta
            ? const Color(0xFFD97706)
            : const Color(0xFF0284C7);
        canvas.drawLine(
          p1,
          p2,
          Paint()
            ..color = opColor
            ..strokeWidth = 6.5 / zoomComp
            ..strokeCap = StrokeCap.butt,
        );

        if (op.kind == OpeningKind.porta) {
          final opLen = (p2 - p1).distance;
          double inX = -dy / len;
          double inY = dx / len;
          final midX = (a.dx + b.dx) * 0.5;
          final midY = (a.dy + b.dy) * 0.5;
          if ((cx - midX) * inX + (cy - midY) * inY < 0) {
            inX = -inX;
            inY = -inY;
          }
          final tip = Offset(p1.dx + inX * opLen, p1.dy + inY * opLen);
          final arcPaint = Paint()
            ..color = opColor.withAlpha(200)
            ..strokeWidth = 1.6 / zoomComp
            ..style = PaintingStyle.stroke;
          canvas.drawLine(p1, tip, arcPaint);
          if (opLen >= 4.0) {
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
              Rect.fromCircle(center: p1, radius: opLen),
              a1,
              sweep,
              false,
              arcPaint,
            );
          }
        }

        if (showBadges) {
          final mid = Offset((p1.dx + p2.dx) * 0.5, (p1.dy + p2.dy) * 0.5);
          _drawTag(
            canvas,
            mid,
            op.kind == OpeningKind.porta ? 'Porta' : 'Fin.',
            opColor,
          );
        }
      }

      if (showBadges && pts.length >= 3) {
        final mid = Offset((a.dx + b.dx) * 0.5, (a.dy + b.dy) * 0.5);
        final ox = mid.dx - cx;
        final oy = mid.dy - cy;
        final om = math.sqrt(ox * ox + oy * oy);
        final bPos = om > 1.0
            ? Offset(mid.dx + (ox / om) * 16, mid.dy + (oy / om) * 16)
            : mid;
        _drawTag(canvas, bPos, 'L${i + 1}', const Color(0xFF15803D));
      }
    }
  }

  void _drawPin(
    Canvas canvas,
    Offset p,
    String label, {
    required bool isActive,
    required bool snapped,
  }) {
    final ringCol = snapped
        ? _snapColor
        : (isActive ? const Color(0xFFE30613) : const Color(0xFF1E293B));
    final tickPaint = Paint()
      ..color = ringCol
      ..strokeWidth = 1.8;
    canvas.drawLine(Offset(p.dx, p.dy - 16), Offset(p.dx, p.dy - 8), tickPaint);
    canvas.drawLine(Offset(p.dx, p.dy + 8), Offset(p.dx, p.dy + 16), tickPaint);
    canvas.drawLine(Offset(p.dx - 16, p.dy), Offset(p.dx - 8, p.dy), tickPaint);
    canvas.drawLine(Offset(p.dx + 8, p.dy), Offset(p.dx + 16, p.dy), tickPaint);

    canvas.drawCircle(p, isActive ? 10.5 : 8.5, Paint()..color = Colors.white);
    canvas.drawCircle(
      p,
      isActive ? 10.5 : 8.5,
      Paint()
        ..color = ringCol
        ..style = PaintingStyle.stroke
        ..strokeWidth = isActive ? 2.6 : 2.0,
    );
    canvas.drawCircle(
      p,
      2.6,
      Paint()..color = snapped ? _snapColor : const Color(0xFFE30613),
    );

    final flagRect = RRect.fromRectAndRadius(
      Rect.fromLTWH(p.dx + 11, p.dy - 24, 19, 16),
      const Radius.circular(4),
    );
    canvas.drawRRect(flagRect, Paint()..color = ringCol);
    final tp = TextPainter(
      text: TextSpan(
        text: label,
        style: const TextStyle(
          color: Colors.white,
          fontSize: 10,
          fontWeight: FontWeight.w800,
        ),
      ),
      textDirection: TextDirection.ltr,
    )..layout();
    tp.paint(
      canvas,
      Offset(p.dx + 20.5 - tp.width / 2, p.dy - 16 - tp.height / 2),
    );
  }

  void _drawLoupe(
    Canvas canvas,
    Size size,
    Offset focusPx,
    String label,
    List<Offset> pts,
  ) {
    const double r = 64.0;
    const double loupeZoom = 2.8;
    final placeBelow = focusPx.dy < 150;
    final minCx = r + 10.0;
    final maxCx = math.max(minCx, size.width - r - 10.0);
    final minCy = r + 10.0;
    final maxCy = math.max(minCy, size.height - r - 10.0);
    final loupeCenter = Offset(
      focusPx.dx.clamp(minCx, maxCx).toDouble(),
      (placeBelow ? focusPx.dy + 104.0 : focusPx.dy - 104.0)
          .clamp(minCy, maxCy)
          .toDouble(),
    );

    final snapped = activeSnap?.isSnapped ?? false;
    final accent = snapped ? _snapColor : const Color(0xFFE30613);

    canvas.drawCircle(
      loupeCenter + const Offset(0, 4),
      r + 2,
      Paint()..color = Colors.black.withAlpha(75),
    );
    canvas.save();
    canvas.clipPath(
      Path()..addOval(Rect.fromCircle(center: loupeCenter, radius: r)),
    );
    canvas.drawRect(
      Rect.fromCircle(center: loupeCenter, radius: r),
      Paint()..color = Colors.white,
    );

    canvas.translate(loupeCenter.dx, loupeCenter.dy);
    canvas.scale(loupeZoom);
    canvas.translate(-focusPx.dx, -focusPx.dy);

    // Draw exact underlying image
    final imgW = photo.width.toDouble();
    final imgH = photo.height.toDouble();
    final fit = math.min(size.width / imgW, size.height / imgH);
    final drawW = imgW * fit;
    final drawH = imgH * fit;
    final baseDx = (size.width - drawW) * 0.5;
    final baseDy = (size.height - drawH) * 0.5;

    canvas.save();
    canvas.translate(mapper.panX, mapper.panY);
    canvas.translate(size.width * 0.5, size.height * 0.5);
    canvas.scale(mapper.zoom);
    canvas.translate(-size.width * 0.5, -size.height * 0.5);
    canvas.drawImageRect(
      photo,
      Rect.fromLTWH(0, 0, imgW, imgH),
      Rect.fromLTWH(baseDx, baseDy, drawW, drawH),
      Paint()..filterQuality = FilterQuality.medium,
    );
    canvas.restore();

    // Subtle detected snap corner dots visible inside loupe
    for (final c in snapCornersImg) {
      final cp = mapper.imgToCanvas(c);
      if ((cp - focusPx).distance > r / loupeZoom + 8) continue;
      canvas.drawCircle(
        cp,
        3.0 / loupeZoom,
        Paint()..color = _snapColor.withAlpha(200),
      );
    }

    _paintGeometry(canvas, pts, zoomComp: loupeZoom, showBadges: false);
    canvas.restore();

    // Reticle crosshairs
    final ret = Paint()
      ..color = accent
      ..strokeWidth = 1.4;
    canvas.drawLine(
      Offset(loupeCenter.dx - r, loupeCenter.dy),
      Offset(loupeCenter.dx - 6, loupeCenter.dy),
      ret,
    );
    canvas.drawLine(
      Offset(loupeCenter.dx + 6, loupeCenter.dy),
      Offset(loupeCenter.dx + r, loupeCenter.dy),
      ret,
    );
    canvas.drawLine(
      Offset(loupeCenter.dx, loupeCenter.dy - r),
      Offset(loupeCenter.dx, loupeCenter.dy - 6),
      ret,
    );
    canvas.drawLine(
      Offset(loupeCenter.dx, loupeCenter.dy + 6),
      Offset(loupeCenter.dx, loupeCenter.dy + r),
      ret,
    );
    canvas.drawCircle(loupeCenter, 2.4, Paint()..color = accent);

    // Outer bezel
    canvas.drawCircle(
      loupeCenter,
      r,
      Paint()
        ..color = const Color(0xFF1E293B)
        ..style = PaintingStyle.stroke
        ..strokeWidth = 3.2,
    );
    canvas.drawCircle(
      loupeCenter,
      r + 2,
      Paint()
        ..color = accent
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.6,
    );

    // Top badge (shows snap status!)
    final badgeText = snapped
        ? '$label · ${activeSnap!.badgeLabel}'
        : 'LENTE $label (2.8x)';
    final tp = TextPainter(
      text: TextSpan(
        text: badgeText,
        style: const TextStyle(
          color: Colors.white,
          fontSize: 9.5,
          fontWeight: FontWeight.w800,
        ),
      ),
      textDirection: TextDirection.ltr,
    )..layout();
    final rect = RRect.fromRectAndRadius(
      Rect.fromCenter(
        center: Offset(loupeCenter.dx, loupeCenter.dy - r + 14),
        width: tp.width + 14,
        height: 17,
      ),
      const Radius.circular(6),
    );
    canvas.drawRRect(rect, Paint()..color = accent);
    tp.paint(
      canvas,
      Offset(loupeCenter.dx - tp.width / 2, loupeCenter.dy - r + 14 - tp.height / 2),
    );
  }

  void _drawDashedLine(Canvas canvas, Offset a, Offset b, Paint p) {
    final dx = b.dx - a.dx;
    final dy = b.dy - a.dy;
    final dist = math.sqrt(dx * dx + dy * dy);
    if (dist < 1) return;
    double cur = 0;
    while (cur < dist) {
      final t1 = cur / dist;
      final t2 = math.min(cur + 6, dist) / dist;
      canvas.drawLine(
        Offset(a.dx + dx * t1, a.dy + dy * t1),
        Offset(a.dx + dx * t2, a.dy + dy * t2),
        p,
      );
      cur += 10;
    }
  }

  void _drawTag(Canvas canvas, Offset c, String text, Color bg) {
    final tp = TextPainter(
      text: TextSpan(
        text: text,
        style: const TextStyle(
          color: Colors.white,
          fontSize: 9.5,
          fontWeight: FontWeight.w800,
        ),
      ),
      textDirection: TextDirection.ltr,
    )..layout();
    final rect = RRect.fromRectAndRadius(
      Rect.fromCenter(center: c, width: tp.width + 9, height: tp.height + 4),
      const Radius.circular(5),
    );
    canvas.drawRRect(rect, Paint()..color = bg.withAlpha(232));
    tp.paint(canvas, Offset(c.dx - tp.width / 2, c.dy - tp.height / 2));
  }

  @override
  bool shouldRepaint(covariant _PlanTracePainter old) => true;
}
