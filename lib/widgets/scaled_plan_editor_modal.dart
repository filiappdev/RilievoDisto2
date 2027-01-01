import 'dart:io';
import 'dart:math' as math;
import 'dart:ui' as ui;
import 'package:flutter/material.dart';
import '../models/survey_models.dart';
import '../services/crosshair_renderer.dart';
import '../services/internal_geometry.dart';
import '../services/plan_edge_detector.dart';
import 'opening_detail_photo_modal.dart';
import 'opening_jamb_grid_modal.dart';

class _PlanBackgroundAlignment {
  final Point2D centerImgPx;
  final Point2D centerWorld;
  final double worldPerImgPx;
  final double angleRad;
  final double sy;

  const _PlanBackgroundAlignment({
    required this.centerImgPx,
    required this.centerWorld,
    required this.worldPerImgPx,
    required this.angleRad,
    required this.sy,
  });

  Point2D imgNormToWorld(Point2D norm, double imgW, double imgH) {
    final dx = norm.x * imgW - centerImgPx.x;
    final dy = (norm.y * imgH - centerImgPx.y) * sy;
    final c = math.cos(angleRad);
    final s = math.sin(angleRad);
    return Point2D(
      centerWorld.x + worldPerImgPx * (c * dx - s * dy),
      centerWorld.y + worldPerImgPx * (s * dx + c * dy),
    );
  }
}

class _CadQuoteHitBox {
  final int wallIndex;
  final WallDimensionSpan span;
  final Offset centerPx;
  final double wallLengthM;

  const _CadQuoteHitBox({
    required this.wallIndex,
    required this.span,
    required this.centerPx,
    required this.wallLengthM,
  });
}

class ScaledPlanEditorModal extends StatefulWidget {
  final InternalRoom room;
  final List<InternalRoom> allRooms;
  final bool isClosed;
  final DistoModel distoModel;
  final ValueChanged<InternalRoom> onSaveRoom;
  final VoidCallback? onUnlockProject;

  const ScaledPlanEditorModal({
    super.key,
    required this.room,
    this.allRooms = const [],
    this.isClosed = false,
    this.distoModel = DistoModel.d5,
    required this.onSaveRoom,
    this.onUnlockProject,
  });

  @override
  State<ScaledPlanEditorModal> createState() => _ScaledPlanEditorModalState();
}

class _ScaledPlanEditorModalState extends State<ScaledPlanEditorModal> {
  late InternalRoom _room;
  late bool _isClosed;
  double _zoom = 1.0;
  Offset _panOffset = Offset.zero;

  OpeningKind? _draggingKind;
  bool _draggingStair = false;
  Offset? _dragPointerLocal;
  ({
    int wallIndex,
    double offsetM,
    double widthM,
    bool snappedMagnet,
    bool fromSpan,
    String? magnetLabel,
  })? _snapPreview;
  ({
    int wallIndex,
    int? wallIndexB,
    Point2D snappedPt,
    double rotationDeg,
    double? turnAngleDeg,
    double? cornerAngleDeg,
    bool? mirrored,
  })? _stairSnapPreview;

  ({int wallIndex, String openingId})? _selectedOpening;
  ({int wallIndex, String openingId})? _movingOpening;
  String? _selectedStairId;
  ({String stairId, Point2D startWorld, double origXM, double origYM})?
      _movingStair;
  int? _selectedWallIndex;

  Offset? _lastPanPos;

  ui.Image? _decodedPhoto;
  PlanSnapIndex? _snapIndex;
  List<DetectedWallOpening> _detectedPlanOpenings = const [];
  bool _showPlanBackground = true;
  bool _magnetEnabled = true;

  @override
  void initState() {
    super.initState();
    _room = widget.room;
    _isClosed = widget.isClosed;
    _initPlanBackground();
  }

  @override
  void dispose() {
    _decodedPhoto?.dispose();
    super.dispose();
  }

  Future<void> _initPlanBackground() async {
    final path = _room.sketchPhotoPath;
    if (path == null || path.trim().isEmpty) return;
    if (!File(path).existsSync()) return;
    final img = await decodeFileUiImage(path);
    if (!mounted) {
      img?.dispose();
      return;
    }
    if (img == null) return;
    _decodedPhoto?.dispose();
    setState(() => _decodedPhoto = img);

    final snapIdx = await PlanSnapIndex.buildFromUiImage(img);
    if (!mounted) return;
    final vertsImg = _extractVertsImgNorm(
      img.width.toDouble(),
      img.height.toDouble(),
    );
    final detected = (snapIdx != null && vertsImg.length >= 3)
        ? snapIdx.detectOpeningsAlongPolygon(vertsImg)
        : const <DetectedWallOpening>[];
    setState(() {
      _snapIndex = snapIdx;
      _detectedPlanOpenings = detected;
    });
  }

  List<Point2D> _extractVertsImgNorm(double imgW, double imgH) {
    final verts = _room.sketchVertices;
    if (verts.isEmpty) return const [];
    const canvasH = 295.0;
    final aspect = (_room.sketchAspectRatio != null &&
            _room.sketchAspectRatio!.isFinite &&
            _room.sketchAspectRatio! > 0.25)
        ? _room.sketchAspectRatio!
        : 1.22;
    final canvasW = aspect * canvasH;
    final mapper = PlanCoordinateMapper(
      canvasSize: Size(canvasW, canvasH),
      imgWidth: imgW,
      imgHeight: imgH,
      zoom: _room.photoZoom,
      panX: _room.photoPanX,
      panY: _room.photoPanY,
    );
    return [
      for (final v in verts)
        v.hasImgCoords
            ? Point2D(v.imgU!, v.imgV!)
            : mapper.canvasToImg(
                Offset((v.xPct / 100.0) * canvasW, (v.yPct / 100.0) * canvasH),
              ),
    ];
  }

  _PlanBackgroundAlignment? _computePlanAlignment(
    List<OutwardWallFrame> frames,
    ui.Image? img,
  ) {
    if (img == null || frames.length < 3) return null;
    if (_room.sketchVertices.length != frames.length) return null;
    final imgW = img.width.toDouble();
    final imgH = img.height.toDouble();
    final norms = _extractVertsImgNorm(imgW, imgH);
    if (norms.length != frames.length) return null;

    final ptsPx = <Point2D>[
      for (final n in norms) Point2D(n.x * imgW, n.y * imgH),
    ];
    final ptsWorld = <Point2D>[
      for (final f in frames) f.innerA,
    ];

    double areaP = 0.0;
    double areaW = 0.0;
    double cPxX = 0.0, cPxY = 0.0;
    double cWX = 0.0, cWY = 0.0;
    final n = ptsPx.length;
    for (int i = 0; i < n; i++) {
      final p0 = ptsPx[i];
      final p1 = ptsPx[(i + 1) % n];
      final w0 = ptsWorld[i];
      final w1 = ptsWorld[(i + 1) % n];
      areaP += p0.x * p1.y - p1.x * p0.y;
      areaW += w0.x * w1.y - w1.x * w0.y;
      cPxX += p0.x;
      cPxY += p0.y;
      cWX += w0.x;
      cWY += w0.y;
    }
    final centerImgPx = Point2D(cPxX / n, cPxY / n);
    final centerWorld = Point2D(cWX / n, cWY / n);
    final sy = (areaP * areaW < 0) ? -1.0 : 1.0;

    double denom = 0.0;
    double numA = 0.0;
    double numB = 0.0;
    for (int i = 0; i < n; i++) {
      final px = ptsPx[i].x - centerImgPx.x;
      final py = (ptsPx[i].y - centerImgPx.y) * sy;
      final wx = ptsWorld[i].x - centerWorld.x;
      final wy = ptsWorld[i].y - centerWorld.y;
      denom += px * px + py * py;
      numA += px * wx + py * wy;
      numB += px * wy - py * wx;
    }
    if (denom < 1e-6) return null;
    final a = numA / denom;
    final b = numB / denom;
    final worldPerImgPx = math.sqrt(a * a + b * b);
    if (!worldPerImgPx.isFinite || worldPerImgPx <= 1e-7) return null;
    final angleRad = math.atan2(b, a);
    return _PlanBackgroundAlignment(
      centerImgPx: centerImgPx,
      centerWorld: centerWorld,
      worldPerImgPx: worldPerImgPx,
      angleRad: angleRad,
      sy: sy,
    );
  }

  void _commit(InternalRoom updated) {
    setState(() => _room = updated);
    widget.onSaveRoom(updated);
  }

  ({double scale, double offsetX, double offsetY}) _computeTransform(
    List<OutwardWallFrame> frames,
    Size size,
  ) {
    if (frames.isEmpty) {
      return (scale: 40.0, offsetX: size.width / 2, offsetY: size.height / 2);
    }
    double minX = double.infinity, maxX = double.negativeInfinity;
    double minY = double.infinity, maxY = double.negativeInfinity;
    for (final f in frames) {
      for (final p in [f.innerA, f.innerB, f.outerA, f.outerB]) {
        if (p.x < minX) minX = p.x;
        if (p.x > maxX) maxX = p.x;
        if (p.y < minY) minY = p.y;
        if (p.y > maxY) maxY = p.y;
      }
    }
    final spanW = math.max(1.0, maxX - minX);
    final spanH = math.max(1.0, maxY - minY);
    final fitScale = math.min(
      (size.width - 110) / spanW,
      (size.height - 130) / spanH,
    );
    final scale = math.max(18.0, fitScale) * _zoom;
    final cx = (minX + maxX) / 2.0;
    final cy = (minY + maxY) / 2.0;
    return (
      scale: scale,
      offsetX: size.width / 2.0 - cx * scale + _panOffset.dx,
      offsetY: size.height / 2.0 - cy * scale + _panOffset.dy,
    );
  }

  Offset _worldToPx(
    Point2D w,
    ({double scale, double offsetX, double offsetY}) tf,
  ) =>
      Offset(w.x * tf.scale + tf.offsetX, w.y * tf.scale + tf.offsetY);

  Point2D _pxToWorld(
    Offset px,
    ({double scale, double offsetX, double offsetY}) tf,
  ) =>
      Point2D((px.dx - tf.offsetX) / tf.scale, (px.dy - tf.offsetY) / tf.scale);

  double _snapOffsetToPlanFeatures(
    int wallIdx,
    OutwardWallFrame f,
    double candidateOffsetM,
    double widthM,
    _PlanBackgroundAlignment? align,
  ) {
    if (!_magnetEnabled || !_showPlanBackground || _decodedPhoto == null || align == null) {
      return candidateOffsetM;
    }
    double bestOffset = candidateOffsetM;
    double bestDelta = 0.16;

    for (final dop in _detectedPlanOpenings) {
      if (dop.wallIndex != wallIdx) continue;
      final startM = dop.startFrac * f.lengthM;
      final endM = dop.endFrac * f.lengthM;
      final midM = (startM + endM) * 0.5;
      final dStart = (candidateOffsetM - startM).abs();
      if (dStart < bestDelta) {
        bestDelta = dStart;
        bestOffset = startM;
      }
      final dEnd = ((candidateOffsetM + widthM) - endM).abs();
      if (dEnd < bestDelta) {
        bestDelta = dEnd;
        bestOffset = endM - widthM;
      }
      final dMid = ((candidateOffsetM + widthM * 0.5) - midM).abs();
      if (dMid < bestDelta) {
        bestDelta = dMid;
        bestOffset = midM - widthM * 0.5;
      }
    }

    if (_snapIndex != null) {
      final imgW = _decodedPhoto!.width.toDouble();
      final imgH = _decodedPhoto!.height.toDouble();
      final maxBand = math.max(0.32, f.averageThicknessM * 1.15);
      for (final cNorm in _snapIndex!.cornersImg) {
        final cW = align.imgNormToWorld(cNorm, imgW, imgH);
        final cProj = projectPointOntoSegment(cW, f.innerA, f.innerB);
        if (cProj.dist > maxBand) continue;
        final cM = cProj.distFromStartM;
        final dL = (candidateOffsetM - cM).abs();
        if (dL < bestDelta) {
          bestDelta = dL;
          bestOffset = cM;
        }
        final dR = ((candidateOffsetM + widthM) - cM).abs();
        if (dR < bestDelta) {
          bestDelta = dR;
          bestOffset = cM - widthM;
        }
      }
    }

    return bestOffset.clamp(0.0, math.max(0.0, f.lengthM - widthM)).toDouble();
  }

  ({
    int wallIndex,
    double offsetM,
    double widthM,
    bool snappedMagnet,
    bool fromSpan,
    String? magnetLabel,
  })? _findSnapOnWalls(
    Offset localPx,
    OpeningKind kind,
    List<OutwardWallFrame> frames,
    ({double scale, double offsetX, double offsetY}) tf,
    _PlanBackgroundAlignment? align,
  ) {
    final defaultWidth = kind == OpeningKind.porta
        ? (parseNumericMeasureM(_room.lastDoorWidthM) ?? 0.80)
        : (parseNumericMeasureM(_room.lastWindowWidthM) ?? 1.20);

    final ptWorld = _pxToWorld(localPx, tf);
    const snapTolerancePx = 42.0;
    int bestWall = -1;
    double bestDistPx = snapTolerancePx;
    double bestProjM = 0.0;

    for (int i = 0; i < frames.length; i++) {
      final f = frames[i];
      if (f.lengthM < 0.25) continue;
      final midA = Point2D(
        (f.innerA.x + f.outerA.x) / 2.0,
        (f.innerA.y + f.outerA.y) / 2.0,
      );
      final midB = Point2D(
        (f.innerB.x + f.outerB.x) / 2.0,
        (f.innerB.y + f.outerB.y) / 2.0,
      );
      final proj = projectPointOntoSegment(ptWorld, midA, midB);
      final distPx = proj.dist * tf.scale;
      if (distPx <= bestDistPx) {
        bestDistPx = distPx;
        bestWall = i;
        bestProjM = proj.distFromStartM;
      }
    }

    if (bestWall == -1) return null;
    final f = frames[bestWall];
    final wClamped = math.min(f.lengthM, defaultWidth);
    double bestStartM = (bestProjM - wClamped / 2.0)
        .clamp(0.0, math.max(0.0, f.lengthM - wClamped))
        .toDouble();

    if (_magnetEnabled && _showPlanBackground && _decodedPhoto != null && align != null) {
      // 1. Magnetic catch on detected door/window spans along this wall
      DetectedWallOpening? bestSpan;
      double bestSpanScore = double.infinity;
      for (final dop in _detectedPlanOpenings) {
        if (dop.wallIndex != bestWall) continue;
        final startM = dop.startFrac * f.lengthM;
        final endM = dop.endFrac * f.lengthM;
        if (bestProjM >= startM - 0.28 && bestProjM <= endM + 0.28) {
          final midM = (startM + endM) * 0.5;
          final d = (bestProjM - midM).abs();
          if (d < bestSpanScore) {
            bestSpanScore = d;
            bestSpan = dop;
          }
        }
      }
      if (bestSpan != null) {
        final rawStartM = (bestSpan.startFrac * f.lengthM)
            .clamp(0.0, math.max(0.0, f.lengthM - 0.30))
            .toDouble();
        final rawEndM = (bestSpan.endFrac * f.lengthM)
            .clamp(rawStartM + 0.30, f.lengthM)
            .toDouble();
        final spanWidth = (((rawEndM - rawStartM) * 100).round() / 100.0)
            .clamp(0.30, f.lengthM - rawStartM)
            .toDouble();
        return (
          wallIndex: bestWall,
          offsetM: (rawStartM * 1000).round() / 1000.0,
          widthM: spanWidth,
          snappedMagnet: true,
          fromSpan: true,
          magnetLabel: bestSpan.kind == OpeningKind.porta
              ? 'Calamita · Porta'
              : 'Calamita · Finestra',
        );
      }

      // 2. Fallback magnetic catch on structural wall corners / jambs
      if (_snapIndex != null) {
        final imgW = _decodedPhoto!.width.toDouble();
        final imgH = _decodedPhoto!.height.toDouble();
        final maxBand = math.max(0.32, f.averageThicknessM * 1.15);
        double bestJambDelta = 0.24;
        double? snappedJambOffset;
        for (final cNorm in _snapIndex!.cornersImg) {
          final cW = align.imgNormToWorld(cNorm, imgW, imgH);
          final cProj = projectPointOntoSegment(cW, f.innerA, f.innerB);
          if (cProj.dist > maxBand) continue;
          final cM = cProj.distFromStartM;
          final candLeft = cM.clamp(0.0, math.max(0.0, f.lengthM - wClamped)).toDouble();
          final dL = (bestStartM - candLeft).abs();
          if (dL < bestJambDelta) {
            bestJambDelta = dL;
            snappedJambOffset = candLeft;
          }
          final candRight =
              (cM - wClamped).clamp(0.0, math.max(0.0, f.lengthM - wClamped)).toDouble();
          final dR = (bestStartM - candRight).abs();
          if (dR < bestJambDelta) {
            bestJambDelta = dR;
            snappedJambOffset = candRight;
          }
          final candCenter = (cM - wClamped * 0.5)
              .clamp(0.0, math.max(0.0, f.lengthM - wClamped))
              .toDouble();
          final dC = (bestStartM - candCenter).abs();
          if (dC < bestJambDelta) {
            bestJambDelta = dC;
            snappedJambOffset = candCenter;
          }
        }
        if (snappedJambOffset != null) {
          return (
            wallIndex: bestWall,
            offsetM: (snappedJambOffset * 1000).round() / 1000.0,
            widthM: wClamped,
            snappedMagnet: true,
            fromSpan: false,
            magnetLabel: 'Calamita · Spigolo',
          );
        }
      }
    }

    return (
      wallIndex: bestWall,
      offsetM: (bestStartM * 1000).round() / 1000.0,
      widthM: wClamped,
      snappedMagnet: false,
      fromSpan: false,
      magnetLabel: null,
    );
  }

  void _placeOpeningAtSnap(
    OpeningKind kind,
    ({
      int wallIndex,
      double offsetM,
      double widthM,
      bool snappedMagnet,
      bool fromSpan,
      String? magnetLabel,
    }) snap,
    double wallFrameLenM,
  ) {
    final walls = [..._room.walls];
    final targetWall = walls[snap.wallIndex];
    final countOfKind = walls
        .expand((w) => w.openings)
        .where((o) => o.kind == kind)
        .length;

    final resolvedWidthM = snap.fromSpan
        ? snap.widthM.toStringAsFixed(2)
        : (kind == OpeningKind.porta
            ? _room.lastDoorWidthM
            : _room.lastWindowWidthM);

    final newOp = WallOpening(
      id: makeInternalId('op'),
      kind: kind,
      label: '${kind == OpeningKind.porta ? 'P' : 'F'}${countOfKind + 1}',
      offsetM: snap.offsetM,
      widthM: resolvedWidthM,
      heightM: kind == OpeningKind.porta
          ? _room.lastDoorHeightM
          : _room.lastWindowHeightM,
      sillHeightM:
          kind == OpeningKind.porta ? '0.00' : _room.lastWindowSillHeightM,
      hingeSide: OpeningHingeSide.left,
      swingSide: OpeningSwingSide.inward,
    );

    final withOpening = targetWall.copyWith(
      openings: sortWallOpenings([...targetWall.openings, newOp]),
    );
    walls[snap.wallIndex] = withOpening.copyWith(
      segments: syncWallSegmentsFromOpenings(
        withOpening,
        fallbackLengthM: wallFrameLenM,
      ),
    );
    _commit(_room.copyWith(
      walls: walls,
      updatedAtMillis: DateTime.now().millisecondsSinceEpoch,
    ));
    setState(() {
      _selectedOpening = (wallIndex: snap.wallIndex, openingId: newOp.id);
      _selectedStairId = null;
      _selectedWallIndex = null;
    });
  }

  void _placeStairAtWorld(Point2D worldPt, {double? rotationDeg}) {
    final nextNum = _room.stairs.length + 1;
    final newStair = RoomStair(
      id: makeInternalId('st'),
      label: 'S$nextNum',
      shape: StairShape.straight,
      xM: (worldPt.x * 100).round() / 100.0,
      yM: (worldPt.y * 100).round() / 100.0,
      rotationDeg: rotationDeg ?? 0.0,
      mirrored: false,
      treadDepthM: '0.28',
      treadCount: 12,
      firstFlightTreads: 6,
      widthM: '0.90',
      turnAngleDeg: 90.0,
    );
    _commit(_room.copyWith(
      stairs: [..._room.stairs, newStair],
      updatedAtMillis: DateTime.now().millisecondsSinceEpoch,
    ));
    setState(() {
      _selectedStairId = newStair.id;
      _selectedOpening = null;
      _selectedWallIndex = null;
    });
  }

  ({
    int wallIndex,
    int? wallIndexB,
    Point2D snappedPt,
    double rotationDeg,
    double? turnAngleDeg,
    double? cornerAngleDeg,
    bool? mirrored,
  })? _findSnapWallForStair(
    Point2D ptWorld,
    List<OutwardWallFrame> frames, {
    RoomStair? stair,
    bool forDrop = false,
  }) {
    final refStair = stair ??
        const RoomStair(
          id: '_snap_ref',
          label: 'S',
          shape: StairShape.straight,
          xM: 0.0,
          yM: 0.0,
          treadDepthM: '0.28',
          treadCount: 12,
          firstFlightTreads: 6,
          widthM: '0.90',
          turnAngleDeg: 90.0,
        );

    // 1. For L- and U-shaped stairs, check two-wall room corners FIRST so both
    // outer faces sit flush against adjacent (even oblique / sghembre) walls.
    if (refStair.shape != StairShape.straight && frames.length >= 2) {
      final cornerThreshold = forDrop ? 1.15 : 0.72;
      double bestCornerDist = cornerThreshold;
      RoomCornerStairSnap? bestCornerSnap;

      for (int i = 0; i < frames.length; i++) {
        final nextI = (i + 1) % frames.length;
        final corner = Point2D(
          (frames[i].innerB.x + frames[nextI].innerA.x) * 0.5,
          (frames[i].innerB.y + frames[nextI].innerA.y) * 0.5,
        );
        final dist = math.sqrt(
          math.pow(ptWorld.x - corner.x, 2) + math.pow(ptWorld.y - corner.y, 2),
        );
        if (dist <= bestCornerDist) {
          final snap0 = solveStairCornerSnap(
            stair: refStair,
            frames: frames,
            wallIndexA: i,
            wallIndexB: nextI,
            swapFlights: false,
          );
          final snap1 = solveStairCornerSnap(
            stair: refStair,
            frames: frames,
            wallIndexA: i,
            wallIndexB: nextI,
            swapFlights: true,
          );
          final chosen = (snap0 != null && snap1 != null)
              ? ((math.pow(ptWorld.x - snap0.snappedCenterPt.x, 2) +
                          math.pow(ptWorld.y - snap0.snappedCenterPt.y, 2)) <=
                      (math.pow(ptWorld.x - snap1.snappedCenterPt.x, 2) +
                          math.pow(ptWorld.y - snap1.snappedCenterPt.y, 2))
                  ? snap0
                  : snap1)
              : (snap0 ?? snap1);
          if (chosen != null) {
            bestCornerDist = dist;
            bestCornerSnap = chosen;
          }
        }
      }

      if (bestCornerSnap != null) {
        return (
          wallIndex: bestCornerSnap.wallIndexA,
          wallIndexB: bestCornerSnap.wallIndexB,
          snappedPt: bestCornerSnap.snappedCenterPt,
          rotationDeg: bestCornerSnap.rotationDeg,
          turnAngleDeg: bestCornerSnap.turnAngleDeg,
          cornerAngleDeg: bestCornerSnap.cornerAngleDeg,
          mirrored: bestCornerSnap.mirrored,
        );
      }
    }

    // 2. Fallback: single-wall flush snap
    int? bestIdx;
    double bestScore = double.infinity;
    Point2D? bestSnappedPt;
    double bestAngle = 0.0;

    for (int i = 0; i < frames.length; i++) {
      final f = frames[i];
      if (f.lengthM < 0.20) continue;
      final proj = projectPointOntoSegment(ptWorld, f.innerA, f.innerB);
      final projPt = Point2D(
        f.innerA.x + f.ux * proj.distFromStartM,
        f.innerA.y + f.uy * proj.distFromStartM,
      );

      double wallDeg = (math.atan2(f.uy, f.ux) * 180.0 / math.pi) % 360.0;
      if (wallDeg < 0) wallDeg += 360.0;

      final probe = computeRoomStairGeometry(
        refStair.copyWith(xM: 0.0, yM: 0.0, rotationDeg: wallDeg),
      );
      double minInProj = double.infinity;
      for (final v in probe.outerPolygon) {
        final dIn = v.x * f.inX + v.y * f.inY;
        if (dIn < minInProj) minInProj = dIn;
      }
      final flushOffset = minInProj.isFinite ? math.max(0.12, -minInProj) : 0.45;
      final signedIn =
          (ptWorld.x - projPt.x) * f.inX + (ptWorld.y - projPt.y) * f.inY;

      if (forDrop) {
        if (proj.dist <= 0.65 && proj.dist < bestScore) {
          bestScore = proj.dist;
          bestIdx = i;
          bestSnappedPt = Point2D(
            projPt.x + f.inX * flushOffset,
            projPt.y + f.inY * flushOffset,
          );
          bestAngle = wallDeg;
        }
      } else {
        final deltaFromFlush = (signedIn - flushOffset).abs();
        if (signedIn >= -0.25 &&
            deltaFromFlush <= 0.26 &&
            deltaFromFlush < bestScore) {
          bestScore = deltaFromFlush;
          bestIdx = i;
          bestSnappedPt = Point2D(
            projPt.x + f.inX * flushOffset,
            projPt.y + f.inY * flushOffset,
          );
          bestAngle = wallDeg;
        }
      }
    }

    if (bestIdx != null && bestSnappedPt != null) {
      return (
        wallIndex: bestIdx,
        wallIndexB: null,
        snappedPt: bestSnappedPt,
        rotationDeg: bestAngle,
        turnAngleDeg: null,
        cornerAngleDeg: null,
        mirrored: null,
      );
    }
    return null;
  }

  String? _hitTestStair(
    Offset pos,
    ({double scale, double offsetX, double offsetY}) tf,
  ) {
    final ptWorld = _pxToWorld(pos, tf);
    for (int i = _room.stairs.length - 1; i >= 0; i--) {
      if (hitTestRoomStair(ptWorld, _room.stairs[i])) {
        return _room.stairs[i].id;
      }
    }
    return null;
  }

  void _updateStair(RoomStair updated) {
    _commit(_room.copyWith(
      stairs: _room.stairs
          .map((s) => s.id == updated.id ? updated : s)
          .toList(),
      updatedAtMillis: DateTime.now().millisecondsSinceEpoch,
    ));
  }

  void _deleteStair(String stairId) {
    _commit(_room.copyWith(
      stairs: _room.stairs.where((s) => s.id != stairId).toList(),
      updatedAtMillis: DateTime.now().millisecondsSinceEpoch,
    ));
    setState(() => _selectedStairId = null);
  }

  List<_CadQuoteHitBox> _buildQuoteHitBoxes(
    List<OutwardWallFrame> frames,
    ({double scale, double offsetX, double offsetY}) tf,
  ) {
    final list = <_CadQuoteHitBox>[];
    for (int i = 0; i < frames.length && i < _room.walls.length; i++) {
      final f = frames[i];
      final wall = _room.walls[i];
      if (wall.openings.isEmpty) continue;
      final spans = computeWallDimensionSpans(f.lengthM, wall.openings);
      for (final sp in spans) {
        if (sp.kind == WallDimensionSpanKind.openingWidth) continue;
        final midM = (sp.startM + sp.endM) / 2.0;
        final tAtMid = f.thicknessAtM(midM);
        final quoteWorld = Point2D(
          f.innerA.x + f.ux * midM + f.outX * (tAtMid + 0.42),
          f.innerA.y + f.uy * midM + f.outY * (tAtMid + 0.42),
        );
        list.add(_CadQuoteHitBox(
          wallIndex: i,
          span: sp,
          centerPx: _worldToPx(quoteWorld, tf),
          wallLengthM: f.lengthM,
        ));
      }
    }
    return list;
  }

  ({int wallIndex, String openingId})? _hitTestOpening(
    Offset pos,
    List<OutwardWallFrame> frames,
    ({double scale, double offsetX, double offsetY}) tf,
  ) {
    final ptWorld = _pxToWorld(pos, tf);
    for (int i = 0; i < frames.length && i < _room.walls.length; i++) {
      final f = frames[i];
      final midA = Point2D(
          (f.innerA.x + f.outerA.x) / 2, (f.innerA.y + f.outerA.y) / 2);
      final midB = Point2D(
          (f.innerB.x + f.outerB.x) / 2, (f.innerB.y + f.outerB.y) / 2);
      final proj = projectPointOntoSegment(ptWorld, midA, midB);
      final distPx = proj.dist * tf.scale;
      final bandPx = math.max(22.0, (f.averageThicknessM * tf.scale) / 2.0 + 12.0);
      if (distPx <= bandPx) {
        for (final op in _room.walls[i].openings) {
          final w = parseNumericMeasureM(op.widthM) ?? 0.8;
          if (proj.distFromStartM >= op.offsetM - 0.14 &&
              proj.distFromStartM <= op.offsetM + w + 0.14) {
            return (wallIndex: i, openingId: op.id);
          }
        }
      }
    }
    return null;
  }

  void _moveExistingOpening(
    Offset localPx,
    ({int wallIndex, String openingId}) target,
    List<OutwardWallFrame> frames,
    ({double scale, double offsetX, double offsetY}) tf,
    _PlanBackgroundAlignment? align,
  ) {
    if (_isClosed) return;
    final wallIdx = target.wallIndex;
    if (wallIdx < 0 || wallIdx >= frames.length || wallIdx >= _room.walls.length) {
      return;
    }
    final f = frames[wallIdx];
    final ptWorld = _pxToWorld(localPx, tf);
    final midA = Point2D(
        (f.innerA.x + f.outerA.x) / 2.0, (f.innerA.y + f.outerA.y) / 2.0);
    final midB = Point2D(
        (f.innerB.x + f.outerB.x) / 2.0, (f.innerB.y + f.outerB.y) / 2.0);
    final proj = projectPointOntoSegment(ptWorld, midA, midB);

    final walls = [..._room.walls];
    final ops = [...walls[wallIdx].openings];
    final opIdx = ops.indexWhere((o) => o.id == target.openingId);
    if (opIdx < 0) return;
    final op = ops[opIdx];
    final w = math.min(f.lengthM, parseNumericMeasureM(op.widthM) ?? 0.8);
    final rawOffset = (proj.distFromStartM - w / 2.0)
        .clamp(0.0, math.max(0.0, f.lengthM - w))
        .toDouble();
    final nextOffset = _snapOffsetToPlanFeatures(wallIdx, f, rawOffset, w, align);
    final roundedOffset = (nextOffset * 1000).round() / 1000.0;
    ops[opIdx] = op.copyWith(offsetM: roundedOffset);
    final withMoved = walls[wallIdx].copyWith(openings: sortWallOpenings(ops));
    walls[wallIdx] = withMoved.copyWith(
      segments: syncWallSegmentsFromOpenings(
        withMoved,
        fallbackLengthM: f.lengthM,
      ),
    );
    _commit(_room.copyWith(
      walls: walls,
      updatedAtMillis: DateTime.now().millisecondsSinceEpoch,
    ));
  }

  void _handleCanvasTap(
    Offset pos,
    List<OutwardWallFrame> frames,
    ({double scale, double offsetX, double offsetY}) tf,
  ) {
    if (!_isClosed) {
      // 1. Check quote hit-boxes
      final quotes = _buildQuoteHitBoxes(frames, tf);
      for (final q in quotes) {
        final d = math.sqrt(
          math.pow(pos.dx - q.centerPx.dx, 2) +
              math.pow(pos.dy - q.centerPx.dy, 2),
        );
        if (d <= 26.0) {
          _openQuoteEditDialog(q);
          return;
        }
      }
    }

    // 1.5 Check placed stairs (drawn inside room)
    final hitStairId = _hitTestStair(pos, tf);
    if (hitStairId != null) {
      setState(() {
        _selectedStairId = hitStairId;
        _selectedOpening = null;
        _selectedWallIndex = null;
      });
      return;
    }

    // 2. Check placed openings or walls
    final ptWorld = _pxToWorld(pos, tf);
    for (int i = 0; i < frames.length && i < _room.walls.length; i++) {
      final f = frames[i];
      final midA = Point2D(
          (f.innerA.x + f.outerA.x) / 2, (f.innerA.y + f.outerA.y) / 2);
      final midB = Point2D(
          (f.innerB.x + f.outerB.x) / 2, (f.innerB.y + f.outerB.y) / 2);
      final proj = projectPointOntoSegment(ptWorld, midA, midB);
      final distPx = proj.dist * tf.scale;
      final bandPx = math.max(20.0, (f.averageThicknessM * tf.scale) / 2.0 + 10.0);
      if (distPx <= bandPx) {
        for (final op in _room.walls[i].openings) {
          final w = parseNumericMeasureM(op.widthM) ?? 0.8;
          if (proj.distFromStartM >= op.offsetM - 0.12 &&
              proj.distFromStartM <= op.offsetM + w + 0.12) {
            setState(() {
              _selectedOpening = (wallIndex: i, openingId: op.id);
              _selectedStairId = null;
              _selectedWallIndex = null;
            });
            return;
          }
        }
        if (!_isClosed) {
          setState(() {
            _selectedWallIndex = i;
            _selectedOpening = null;
            _selectedStairId = null;
          });
          _openWallThicknessDialog(i);
        }
        return;
      }
    }

    setState(() {
      _selectedOpening = null;
      _selectedStairId = null;
      _selectedWallIndex = null;
    });
  }

  Future<void> _openWallThicknessDialog(int wallIdx) async {
    if (_isClosed) return;
    final wall = _room.walls[wallIdx];
    final startLabel = vertexPointLabel(wallIdx);
    final endLabel = vertexPointLabel((wallIdx + 1) % _room.walls.length);
    final thickStartCtrl = TextEditingController(text: wall.thicknessM);
    final thickEndCtrl =
        TextEditingController(text: wall.effectiveEndThicknessM);
    final lenCtrl = TextEditingController(text: wall.totalLengthM);
    bool isVariable = wall.hasVariableThickness;
    const presets = ['0.10', '0.15', '0.30', '0.40', '0.50'];

    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setLocal) => AlertDialog(
          title: Text('Parete ${wall.code} ($startLabel→$endLabel) · Spessore'),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                TextField(
                  controller: lenCtrl,
                  keyboardType:
                      const TextInputType.numberWithOptions(decimal: true),
                  decoration: const InputDecoration(
                    labelText: 'Lunghezza totale parete (m)',
                    hintText: 'es. 4.200',
                    border: OutlineInputBorder(),
                    isDense: true,
                  ),
                ),
                const SizedBox(height: 10),
                SwitchListTile(
                  contentPadding: EdgeInsets.zero,
                  dense: true,
                  value: isVariable,
                  title: const Text(
                    'Spessore variabile (caso speciale)',
                    style: TextStyle(fontSize: 13, fontWeight: FontWeight.w700),
                  ),
                  subtitle: Text(
                    'Permetti uno spessore diverso da $startLabel (inizio) a $endLabel (fine)',
                    style: const TextStyle(fontSize: 11.5),
                  ),
                  onChanged: (val) {
                    setLocal(() {
                      isVariable = val;
                      if (val && thickEndCtrl.text.trim().isEmpty) {
                        thickEndCtrl.text = thickStartCtrl.text.trim().isEmpty
                            ? '0.30'
                            : thickStartCtrl.text.trim();
                      }
                    });
                  },
                ),
                const SizedBox(height: 8),
                if (!isVariable) ...[
                  TextField(
                    controller: thickStartCtrl,
                    autofocus: true,
                    keyboardType:
                        const TextInputType.numberWithOptions(decimal: true),
                    decoration: const InputDecoration(
                      labelText: 'Spessore muro costante (m)',
                      hintText: 'es. 0.30',
                      border: OutlineInputBorder(),
                      isDense: true,
                    ),
                  ),
                  const SizedBox(height: 10),
                  const Text(
                    'Preset rapidi spessore (m)',
                    style: TextStyle(fontSize: 11.5, color: Color(0xFF64748B)),
                  ),
                  const SizedBox(height: 6),
                  Wrap(
                    spacing: 6,
                    runSpacing: 6,
                    children: presets
                        .map(
                          (p) => ActionChip(
                            label: Text('${p}m'),
                            onPressed: () {
                              thickStartCtrl.text = p;
                              Navigator.of(ctx).pop(true);
                            },
                          ),
                        )
                        .toList(),
                  ),
                ] else ...[
                  Row(
                    children: [
                      Expanded(
                        child: TextField(
                          controller: thickStartCtrl,
                          autofocus: true,
                          keyboardType: const TextInputType.numberWithOptions(
                              decimal: true),
                          decoration: InputDecoration(
                            labelText: 'Inizio $startLabel (m)',
                            hintText: '0.30',
                            border: const OutlineInputBorder(),
                            isDense: true,
                          ),
                        ),
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: TextField(
                          controller: thickEndCtrl,
                          keyboardType: const TextInputType.numberWithOptions(
                              decimal: true),
                          decoration: InputDecoration(
                            labelText: 'Fine $endLabel (m)',
                            hintText: '0.45',
                            border: const OutlineInputBorder(),
                            isDense: true,
                          ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 8),
                  Align(
                    alignment: Alignment.centerLeft,
                    child: OutlinedButton.icon(
                      onPressed: () {
                        final tmp = thickStartCtrl.text;
                        thickStartCtrl.text = thickEndCtrl.text;
                        thickEndCtrl.text = tmp;
                      },
                      icon: const Icon(Icons.swap_horiz, size: 16),
                      label: Text(
                        'Inverti $startLabel ↔ $endLabel',
                        style: const TextStyle(fontSize: 12),
                      ),
                    ),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    'Lo spessore varia linearmente da $startLabel a $endLabel lungo la parete ${wall.code}.',
                    style: const TextStyle(
                      fontSize: 11,
                      color: Color(0xFF64748B),
                    ),
                  ),
                ],
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(ctx).pop(false),
              child: const Text('Annulla'),
            ),
            FilledButton(
              style:
                  FilledButton.styleFrom(backgroundColor: const Color(0xFFE30613)),
              onPressed: () => Navigator.of(ctx).pop(true),
              child: const Text('Applica'),
            ),
          ],
        ),
      ),
    );
    final nextStart = thickStartCtrl.text.trim().replaceAll(',', '.');
    final nextEnd = thickEndCtrl.text.trim().replaceAll(',', '.');
    final nextLen = sanitizeDistoMeasureInput(lenCtrl.text);
    Future<void>.delayed(const Duration(milliseconds: 350), () {
      thickStartCtrl.dispose();
      thickEndCtrl.dispose();
      lenCtrl.dispose();
    });
    if (ok == true && mounted) {
      final walls = [..._room.walls];
      var updated = walls[wallIdx];
      final startVal = parseNumericMeasureM(nextStart);
      if (startVal != null) {
        updated = updated.copyWith(thicknessM: nextStart);
      }
      if (!isVariable) {
        updated = updated.copyWith(clearEndThicknessM: true);
      } else {
        final endVal = parseNumericMeasureM(nextEnd);
        final effStartVal = startVal ?? parseNumericMeasureM(updated.thicknessM);
        if (endVal != null) {
          if (effStartVal != null && (endVal - effStartVal).abs() <= 1e-4) {
            updated = updated.copyWith(clearEndThicknessM: true);
          } else {
            updated = updated.copyWith(endThicknessM: nextEnd);
          }
        }
      }
      if (nextLen.isEmpty || parseNumericMeasureM(nextLen) != null) {
        updated = updated.copyWith(totalLengthM: nextLen);
        if (updated.openings.isNotEmpty) {
          updated = updated.copyWith(
            segments: syncWallSegmentsFromOpenings(updated),
          );
        }
      }
      walls[wallIdx] = updated;
      _commit(_room.copyWith(
        walls: walls,
        updatedAtMillis: DateTime.now().millisecondsSinceEpoch,
      ));
    }
  }

  Future<void> _openQuoteEditDialog(_CadQuoteHitBox q) async {
    if (_isClosed) return;
    final ctrl = TextEditingController(text: q.span.lengthM.toStringAsFixed(2));
    final res = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text('${q.span.label} (${_room.walls[q.wallIndex].code})'),
        content: TextField(
          controller: ctrl,
          autofocus: true,
          keyboardType: const TextInputType.numberWithOptions(decimal: true),
          decoration: const InputDecoration(
            labelText: 'Misura Disto (m)',
            border: OutlineInputBorder(),
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(),
            child: const Text('Annulla'),
          ),
          FilledButton(
            style: FilledButton.styleFrom(backgroundColor: const Color(0xFFE30613)),
            onPressed: () => Navigator.of(ctx).pop(ctrl.text),
            child: const Text('Applica'),
          ),
        ],
      ),
    );
    Future<void>.delayed(const Duration(milliseconds: 350), ctrl.dispose);
    final val = parseNumericMeasureM(res) ??
        (res?.trim() == '0' || res?.trim() == '0.00' ? 0.0 : null);
    if (val != null) {
      final walls = [..._room.walls];
      final updatedOps = applyDimensionQuoteEdit(
        q.wallLengthM,
        walls[q.wallIndex].openings,
        q.span,
        val,
      );
      final withQuote = walls[q.wallIndex].copyWith(openings: updatedOps);
      walls[q.wallIndex] = withQuote.copyWith(
        segments: syncWallSegmentsFromOpenings(
          withQuote,
          fallbackLengthM: q.wallLengthM,
        ),
      );
      _commit(_room.copyWith(
        walls: walls,
        updatedAtMillis: DateTime.now().millisecondsSinceEpoch,
      ));
    }
  }

  Future<void> _openOpeningDetailPhoto(
    int wallIndex,
    WallOpening op,
    double wallLengthM,
  ) async {
    final updated = await showDialog<WallOpening>(
      context: context,
      builder: (_) => OpeningDetailPhotoModal(
        opening: op,
        wallCode: _room.walls[wallIndex].code,
        distoModel: widget.distoModel,
        isClosed: _isClosed,
      ),
    );
    if (updated == null || !mounted || _isClosed) return;
    final walls = [..._room.walls];
    final withOp = walls[wallIndex].copyWith(
      openings: walls[wallIndex]
          .openings
          .map((o) => o.id == op.id ? updated : o)
          .toList(),
    );
    walls[wallIndex] = withOp.copyWith(
      segments: syncWallSegmentsFromOpenings(
        withOp,
        fallbackLengthM: wallLengthM,
      ),
    );
    _commit(_room.copyWith(
      walls: walls,
      updatedAtMillis: DateTime.now().millisecondsSinceEpoch,
    ));
  }

  Future<void> _openOpeningJambGrid(
    int wallIndex,
    WallOpening op,
    double wallLengthM,
  ) async {
    final effectiveRooms = <InternalRoom>[
      for (final r in widget.allRooms) r.id == _room.id ? _room : r,
      if (!widget.allRooms.any((r) => r.id == _room.id)) _room,
    ];
    final updatedProfile = await showDialog<OpeningJambProfile>(
      context: context,
      builder: (_) => OpeningJambGridModal(
        opening: op,
        wallCode: _room.walls[wallIndex].code,
        distoModel: widget.distoModel,
        isClosed: _isClosed,
        availableTemplates: collectJambTemplates(
          null,
          fallbackRooms: effectiveRooms,
          excludeOpeningId: op.id,
        ),
      ),
    );
    if (updatedProfile == null || !mounted || _isClosed) return;
    final walls = [..._room.walls];
    final updatedOp = op.copyWith(
      jambProfile: updatedProfile,
      clearJambProfile: !updatedProfile.isNotEmpty,
    );
    final withOp = walls[wallIndex].copyWith(
      openings: walls[wallIndex]
          .openings
          .map((o) => o.id == op.id ? updatedOp : o)
          .toList(),
    );
    walls[wallIndex] = withOp.copyWith(
      segments: syncWallSegmentsFromOpenings(
        withOp,
        fallbackLengthM: wallLengthM,
      ),
    );
    _commit(_room.copyWith(
      walls: walls,
      updatedAtMillis: DateTime.now().millisecondsSinceEpoch,
    ));
  }

  @override
  Widget build(BuildContext context) {
    final solved = solveRoomPolygon(_room);
    final thickLists = extractRoomWallThicknesses(_room);
    final frames = computeOutwardEdgeFrames(
      solved.vertices,
      thickLists.startM,
      wallEndThicknessesM: thickLists.endM,
    );

    WallOpening? activeOp;
    if (_selectedOpening != null &&
        _selectedOpening!.wallIndex < _room.walls.length) {
      for (final o in _room.walls[_selectedOpening!.wallIndex].openings) {
        if (o.id == _selectedOpening!.openingId) {
          activeOp = o;
          break;
        }
      }
    }

    RoomStair? activeStair;
    if (_selectedStairId != null) {
      for (final s in _room.stairs) {
        if (s.id == _selectedStairId) {
          activeStair = s;
          break;
        }
      }
    }

    return Dialog.fullscreen(
      child: Scaffold(
        appBar: AppBar(
          title: Text(
            'Pianta · ${_room.name}',
            style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w700),
          ),
          leading: IconButton(
            icon: const Icon(Icons.close),
            onPressed: () => Navigator.of(context).pop(),
          ),
          actions: [
            if (_isClosed && widget.onUnlockProject != null)
              Padding(
                padding: const EdgeInsets.only(right: 4),
                child: FilledButton.icon(
                  style: FilledButton.styleFrom(
                    backgroundColor: const Color(0xFFDC2626),
                    padding: const EdgeInsets.symmetric(
                        horizontal: 10, vertical: 6),
                    minimumSize: Size.zero,
                  ),
                  onPressed: () {
                    widget.onUnlockProject!();
                    setState(() => _isClosed = false);
                  },
                  icon: const Icon(Icons.lock_open, size: 15),
                  label: const Text('Riapri', style: TextStyle(fontSize: 12)),
                ),
              ),
            IconButton(
              icon: const Icon(Icons.zoom_out),
              onPressed: () =>
                  setState(() => _zoom = (_zoom / 1.25).clamp(0.4, 5.0).toDouble()),
            ),
            IconButton(
              icon: const Icon(Icons.zoom_in),
              onPressed: () =>
                  setState(() => _zoom = (_zoom * 1.25).clamp(0.4, 5.0).toDouble()),
            ),
            IconButton(
              icon: const Icon(Icons.center_focus_strong),
              onPressed: () => setState(() {
                _zoom = 1.0;
                _panOffset = Offset.zero;
              }),
            ),
          ],
        ),
        body: Column(
          children: [
            Expanded(
              child: LayoutBuilder(
                builder: (context, constraints) {
                  final size = Size(constraints.maxWidth, constraints.maxHeight);
                  final tf = _computeTransform(frames, size);
                  final quotes = _buildQuoteHitBoxes(frames, tf);
                  final align = _computePlanAlignment(frames, _decodedPhoto);

                  return Listener(
                    onPointerMove: (ev) {
                      if (_draggingKind != null) {
                        final local = ev.localPosition;
                        final snap = _findSnapOnWalls(
                            local, _draggingKind!, frames, tf, align);
                        setState(() {
                          _dragPointerLocal = local;
                          _snapPreview = snap;
                        });
                      } else if (_draggingStair) {
                        final local = ev.localPosition;
                        final wPt = _pxToWorld(local, tf);
                        final snap = _findSnapWallForStair(
                          wPt,
                          frames,
                          forDrop: true,
                        );
                        setState(() {
                          _dragPointerLocal = local;
                          _stairSnapPreview = snap;
                        });
                      }
                    },
                    onPointerUp: (ev) {
                      if (_draggingKind != null) {
                        if (_snapPreview != null) {
                          final wIdx = _snapPreview!.wallIndex;
                          final wLen = wIdx < frames.length ? frames[wIdx].lengthM : 0.0;
                          _placeOpeningAtSnap(_draggingKind!, _snapPreview!, wLen);
                        }
                        setState(() {
                          _draggingKind = null;
                          _dragPointerLocal = null;
                          _snapPreview = null;
                        });
                      } else if (_draggingStair) {
                        final local = ev.localPosition;
                        final overPalette = local.dx < 330 && local.dy < 72;
                        if (!overPalette &&
                            local.dx >= 0 &&
                            local.dy >= 0 &&
                            local.dx <= size.width &&
                            local.dy <= size.height) {
                          final dropPt = _pxToWorld(local, tf);
                          final snap = _stairSnapPreview ??
                              _findSnapWallForStair(
                                dropPt,
                                frames,
                                forDrop: true,
                              );
                          if (snap != null) {
                            _placeStairAtWorld(snap.snappedPt,
                                rotationDeg: snap.rotationDeg);
                          } else {
                            _placeStairAtWorld(dropPt);
                          }
                        }
                        setState(() {
                          _draggingStair = false;
                          _dragPointerLocal = null;
                          _stairSnapPreview = null;
                        });
                      }
                    },
                    child: Stack(
                      fit: StackFit.expand,
                      children: [
                        GestureDetector(
                          onTapUp: (d) =>
                              _handleCanvasTap(d.localPosition, frames, tf),
                          onPanStart: (d) {
                            if (_draggingKind != null || _draggingStair) return;
                            _lastPanPos = d.localPosition;
                            if (!_isClosed) {
                              final hitOp = _hitTestOpening(
                                  d.localPosition, frames, tf);
                              if (hitOp != null) {
                                setState(() {
                                  _movingOpening = hitOp;
                                  _selectedOpening = hitOp;
                                  _selectedStairId = null;
                                  _selectedWallIndex = null;
                                });
                                return;
                              }
                              final hitStair =
                                  _hitTestStair(d.localPosition, tf);
                              if (hitStair != null) {
                                final st = _room.stairs
                                    .firstWhere((s) => s.id == hitStair);
                                setState(() {
                                  _movingStair = (
                                    stairId: hitStair,
                                    startWorld:
                                        _pxToWorld(d.localPosition, tf),
                                    origXM: st.xM,
                                    origYM: st.yM,
                                  );
                                  _selectedStairId = hitStair;
                                  _selectedOpening = null;
                                  _selectedWallIndex = null;
                                });
                                return;
                              }
                            }
                          },
                          onPanUpdate: (d) {
                            if (_draggingKind != null || _draggingStair) return;
                            if (_movingOpening != null) {
                              _moveExistingOpening(
                                d.localPosition,
                                _movingOpening!,
                                frames,
                                tf,
                                align,
                              );
                              return;
                            }
                            if (_movingStair != null) {
                              final mv = _movingStair!;
                              final curW = _pxToWorld(d.localPosition, tf);
                              final dx = curW.x - mv.startWorld.x;
                              final dy = curW.y - mv.startWorld.y;
                              final nextX =
                                  ((mv.origXM + dx) * 100).round() / 100.0;
                              final nextY =
                                  ((mv.origYM + dy) * 100).round() / 100.0;
                              final candPt = Point2D(nextX, nextY);
                              final idx = _room.stairs
                                  .indexWhere((s) => s.id == mv.stairId);
                              if (idx >= 0) {
                                final curStair = _room.stairs[idx];
                                final snap = _findSnapWallForStair(
                                  candPt,
                                  frames,
                                  stair: curStair,
                                );
                                if (snap != null) {
                                  _updateStair(curStair.copyWith(
                                    xM: (snap.snappedPt.x * 1000).round() /
                                        1000.0,
                                    yM: (snap.snappedPt.y * 1000).round() /
                                        1000.0,
                                    rotationDeg: snap.rotationDeg,
                                    turnAngleDeg: snap.turnAngleDeg ??
                                        curStair.turnAngleDeg,
                                    mirrored:
                                        snap.mirrored ?? curStair.mirrored,
                                  ));
                                  setState(() => _stairSnapPreview = snap);
                                } else {
                                  _updateStair(
                                      curStair.copyWith(xM: nextX, yM: nextY));
                                  if (_stairSnapPreview != null) {
                                    setState(() => _stairSnapPreview = null);
                                  }
                                }
                              }
                              return;
                            }
                            if (_lastPanPos == null) return;
                            setState(() {
                              _panOffset += d.localPosition - _lastPanPos!;
                              _lastPanPos = d.localPosition;
                            });
                          },
                          onPanEnd: (_) => setState(() {
                            _lastPanPos = null;
                            _movingOpening = null;
                            _movingStair = null;
                            _stairSnapPreview = null;
                          }),
                          onPanCancel: () => setState(() {
                            _lastPanPos = null;
                            _movingOpening = null;
                            _movingStair = null;
                            _stairSnapPreview = null;
                          }),
                          child: CustomPaint(
                            painter: _ScaledPlanPainter(
                              room: _room,
                              frames: frames,
                              tf: tf,
                              quotes: quotes,
                              selectedOpeningId: _selectedOpening?.openingId,
                              selectedStairId: _selectedStairId,
                              selectedWallIndex: _selectedWallIndex,
                              draggingKind: _draggingKind,
                              draggingStair: _draggingStair,
                              dragPointer: _dragPointerLocal,
                              snapPreview: _snapPreview,
                              stairSnapPreview: _stairSnapPreview,
                              decodedPhoto: _decodedPhoto,
                              planAlignment: align,
                              showPlanBackground: _showPlanBackground,
                              magnetEnabled: _magnetEnabled,
                              detectedPlanOpenings: _detectedPlanOpenings,
                              isClosed: _isClosed,
                            ),
                            child: const SizedBox.expand(),
                          ),
                        ),

                        // Top toolbar: draggable palette + locked plan background & magnet toggles
                        if (!_isClosed || _decodedPhoto != null)
                          Positioned(
                            left: 12,
                            right: 12,
                            top: 12,
                            child: Wrap(
                              spacing: 8,
                              runSpacing: 6,
                              alignment: WrapAlignment.spaceBetween,
                              crossAxisAlignment: WrapCrossAlignment.center,
                              children: [
                                if (!_isClosed)
                                  Card(
                                    elevation: 4,
                                    color: const Color(0xFFFCF9F5),
                                    child: Padding(
                                      padding: const EdgeInsets.all(8),
                                      child: Row(
                                        mainAxisSize: MainAxisSize.min,
                                        children: [
                                          _DraggableOpeningPaletteChip(
                                            kind: OpeningKind.porta,
                                            label: 'Porta',
                                            icon: Icons.door_front_door_outlined,
                                            onDragStart: (globalPos) {
                                              final box = context.findRenderObject()
                                                  as RenderBox?;
                                              final local = box != null
                                                  ? box.globalToLocal(globalPos)
                                                  : Offset.zero;
                                              setState(() {
                                                _draggingKind = OpeningKind.porta;
                                                _draggingStair = false;
                                                _stairSnapPreview = null;
                                                _snapPreview = null;
                                                _dragPointerLocal = local;
                                              });
                                            },
                                          ),
                                          const SizedBox(width: 6),
                                          _DraggableOpeningPaletteChip(
                                            kind: OpeningKind.finestra,
                                            label: 'Finestra',
                                            icon: Icons.window_outlined,
                                            onDragStart: (globalPos) {
                                              final box = context.findRenderObject()
                                                  as RenderBox?;
                                              final local = box != null
                                                  ? box.globalToLocal(globalPos)
                                                  : Offset.zero;
                                              setState(() {
                                                _draggingKind = OpeningKind.finestra;
                                                _draggingStair = false;
                                                _stairSnapPreview = null;
                                                _snapPreview = null;
                                                _dragPointerLocal = local;
                                              });
                                            },
                                          ),
                                          const SizedBox(width: 6),
                                          _DraggablePaletteChip(
                                            label: 'Scala',
                                            icon: Icons.stairs_outlined,
                                            color: const Color(0xFF0F766E),
                                            onDragStart: (globalPos) {
                                              final box = context.findRenderObject()
                                                  as RenderBox?;
                                              final local = box != null
                                                  ? box.globalToLocal(globalPos)
                                                  : Offset.zero;
                                              setState(() {
                                                _draggingStair = true;
                                                _draggingKind = null;
                                                _snapPreview = null;
                                                _stairSnapPreview = null;
                                                _dragPointerLocal = local;
                                              });
                                            },
                                          ),
                                        ],
                                      ),
                                    ),
                                  ),
                                if (_decodedPhoto != null)
                                  Card(
                                    elevation: 4,
                                    color: const Color(0xFFFCF9F5),
                                    child: Padding(
                                      padding: const EdgeInsets.symmetric(
                                          horizontal: 8, vertical: 6),
                                      child: Row(
                                        mainAxisSize: MainAxisSize.min,
                                        children: [
                                          FilterChip(
                                            visualDensity: VisualDensity.compact,
                                            avatar: Icon(
                                              _showPlanBackground
                                                  ? Icons.layers
                                                  : Icons.layers_outlined,
                                              size: 15,
                                            ),
                                            label: const Text(
                                              'Planimetria',
                                              style: TextStyle(
                                                  fontSize: 11.5,
                                                  fontWeight: FontWeight.w700),
                                            ),
                                            selected: _showPlanBackground,
                                            onSelected: (v) => setState(
                                                () => _showPlanBackground = v),
                                          ),
                                          if (!_isClosed) ...[
                                            const SizedBox(width: 6),
                                            FilterChip(
                                              visualDensity: VisualDensity.compact,
                                              avatar: Icon(
                                                Icons.gps_fixed,
                                                size: 15,
                                                color: (_showPlanBackground &&
                                                        _magnetEnabled)
                                                    ? const Color(0xFF0891B2)
                                                    : null,
                                              ),
                                              label: const Text(
                                                'Calamita',
                                                style: TextStyle(
                                                    fontSize: 11.5,
                                                    fontWeight: FontWeight.w700),
                                              ),
                                              selected: _showPlanBackground &&
                                                  _magnetEnabled,
                                              onSelected: _showPlanBackground
                                                  ? (v) => setState(
                                                      () => _magnetEnabled = v)
                                                  : null,
                                            ),
                                          ],
                                        ],
                                      ),
                                    ),
                                  ),
                              ],
                            ),
                          ),

                        // Hint bottom-left
                        Positioned(
                          left: 12,
                          bottom: 12,
                          child: Container(
                            padding: const EdgeInsets.symmetric(
                                horizontal: 10, vertical: 6),
                            decoration: BoxDecoration(
                              color: Colors.black.withAlpha(185),
                              borderRadius: BorderRadius.circular(10),
                            ),
                            child: Text(
                              _isClosed
                                  ? 'Progetto chiuso (sola lettura) · Tocca "Riapri" per modificare'
                                  : (_decodedPhoto != null &&
                                          _showPlanBackground &&
                                          _magnetEnabled
                                      ? 'Planimetria bloccata sotto il CAD · Trascina Porta/Finestra con calamita su infissi o Scala'
                                      : 'Trascina Porta/Finestra su muro o Scala in pianta · Tocca per modificare'),
                              style: const TextStyle(
                                  color: Colors.white, fontSize: 11),
                            ),
                          ),
                        ),
                      ],
                    ),
                  );
                },
              ),
            ),

            // Selected opening bottom drawer
            if (activeOp != null && _selectedOpening != null)
              _OpeningInspectorBar(
                opening: activeOp,
                wallCode: _room.walls[_selectedOpening!.wallIndex].code,
                wallLengthM: _selectedOpening!.wallIndex < frames.length
                    ? frames[_selectedOpening!.wallIndex].lengthM
                    : 0.0,
                isClosed: _isClosed,
                onOpenDetailPhoto: () => _openOpeningDetailPhoto(
                  _selectedOpening!.wallIndex,
                  activeOp!,
                  _selectedOpening!.wallIndex < frames.length
                      ? frames[_selectedOpening!.wallIndex].lengthM
                      : 0.0,
                ),
                onOpenJambGrid: () => _openOpeningJambGrid(
                  _selectedOpening!.wallIndex,
                  activeOp!,
                  _selectedOpening!.wallIndex < frames.length
                      ? frames[_selectedOpening!.wallIndex].lengthM
                      : 0.0,
                ),
                onUpdate: (updatedOp) {
                  final wIdx = _selectedOpening!.wallIndex;
                  final walls = [..._room.walls];
                  final ops = walls[wIdx]
                      .openings
                      .map((o) => o.id == updatedOp.id ? updatedOp : o)
                      .toList();
                  final withOp = walls[wIdx].copyWith(openings: ops);
                  final fallbackLen = wIdx < frames.length ? frames[wIdx].lengthM : 0.0;
                  walls[wIdx] = withOp.copyWith(
                    segments: syncWallSegmentsFromOpenings(
                      withOp,
                      fallbackLengthM: fallbackLen,
                    ),
                  );

                  if (updatedOp.kind == OpeningKind.porta) {
                    _commit(_room.copyWith(
                      walls: walls,
                      lastDoorWidthM: updatedOp.widthM,
                      lastDoorHeightM: updatedOp.heightM,
                      updatedAtMillis: DateTime.now().millisecondsSinceEpoch,
                    ));
                  } else {
                    _commit(_room.copyWith(
                      walls: walls,
                      lastWindowWidthM: updatedOp.widthM,
                      lastWindowHeightM: updatedOp.heightM,
                      lastWindowSillHeightM: updatedOp.sillHeightM,
                      updatedAtMillis: DateTime.now().millisecondsSinceEpoch,
                    ));
                  }
                },
                onDelete: () {
                  final wIdx = _selectedOpening!.wallIndex;
                  final walls = [..._room.walls];
                  final withoutOp = walls[wIdx].copyWith(
                    openings: walls[wIdx]
                        .openings
                        .where((o) => o.id != activeOp!.id)
                        .toList(),
                  );
                  final fallbackLen = wIdx < frames.length ? frames[wIdx].lengthM : 0.0;
                  walls[wIdx] = withoutOp.copyWith(
                    segments: syncWallSegmentsFromOpenings(
                      withoutOp,
                      fallbackLengthM: fallbackLen,
                    ),
                  );
                  _commit(_room.copyWith(
                    walls: walls,
                    updatedAtMillis: DateTime.now().millisecondsSinceEpoch,
                  ));
                  setState(() => _selectedOpening = null);
                },
              ),

            // Selected stair bottom drawer
            if (activeStair != null)
              _StairInspectorBar(
                stair: activeStair,
                frames: frames,
                wallCodes: [
                  for (int i = 0; i < frames.length; i++)
                    i < _room.walls.length ? _room.walls[i].code : 'L${i + 1}',
                ],
                isClosed: _isClosed,
                onUpdate: _updateStair,
                onDelete: () => _deleteStair(activeStair!.id),
              ),
          ],
        ),
      ),
    );
  }
}

class _DraggableOpeningPaletteChip extends StatelessWidget {
  final OpeningKind kind;
  final String label;
  final IconData icon;
  final ValueChanged<Offset> onDragStart;

  const _DraggableOpeningPaletteChip({
    required this.kind,
    required this.label,
    required this.icon,
    required this.onDragStart,
  });

  @override
  Widget build(BuildContext context) {
    final isDoor = kind == OpeningKind.porta;
    final color = isDoor ? const Color(0xFFD97706) : const Color(0xFF0284C7);
    return _DraggablePaletteChip(
      label: label,
      icon: icon,
      color: color,
      onDragStart: onDragStart,
    );
  }
}

class _DraggablePaletteChip extends StatelessWidget {
  final String label;
  final IconData icon;
  final Color color;
  final ValueChanged<Offset> onDragStart;

  const _DraggablePaletteChip({
    required this.label,
    required this.icon,
    required this.color,
    required this.onDragStart,
  });

  @override
  Widget build(BuildContext context) {
    return Listener(
      behavior: HitTestBehavior.opaque,
      onPointerDown: (ev) => onDragStart(ev.position),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
        decoration: BoxDecoration(
          color: color.withAlpha(24),
          borderRadius: BorderRadius.circular(10),
          border: Border.all(color: color),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icon, size: 17, color: color),
            const SizedBox(width: 5),
            Text(
              label,
              style: TextStyle(
                fontSize: 12.5,
                fontWeight: FontWeight.w700,
                color: color,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _StairInspectorBar extends StatefulWidget {
  final RoomStair stair;
  final List<OutwardWallFrame> frames;
  final List<String> wallCodes;
  final bool isClosed;
  final ValueChanged<RoomStair> onUpdate;
  final VoidCallback onDelete;

  const _StairInspectorBar({
    required this.stair,
    this.frames = const [],
    this.wallCodes = const [],
    this.isClosed = false,
    required this.onUpdate,
    required this.onDelete,
  });

  @override
  State<_StairInspectorBar> createState() => _StairInspectorBarState();
}

class _StairInspectorBarState extends State<_StairInspectorBar> {
  late TextEditingController _labelCtrl;
  late TextEditingController _treadCtrl;
  late TextEditingController _countCtrl;
  late TextEditingController _widthCtrl;

  void _syncCtrl(TextEditingController ctrl, String next,
      {bool numeric = false}) {
    if (ctrl.text == next) return;
    if (numeric) {
      final a = double.tryParse(ctrl.text.replaceAll(',', '.'));
      final b = double.tryParse(next.replaceAll(',', '.'));
      if (a != null && b != null && (a - b).abs() < 1e-4) return;
    }
    ctrl.value = TextEditingValue(
      text: next,
      selection: TextSelection.collapsed(offset: next.length),
    );
  }

  @override
  void initState() {
    super.initState();
    _labelCtrl = TextEditingController(text: widget.stair.label);
    _treadCtrl = TextEditingController(text: widget.stair.treadDepthM);
    _countCtrl = TextEditingController(text: widget.stair.treadCount.toString());
    _widthCtrl = TextEditingController(text: widget.stair.widthM);
  }

  @override
  void didUpdateWidget(covariant _StairInspectorBar oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.stair.id != widget.stair.id) {
      _labelCtrl.text = widget.stair.label;
      _treadCtrl.text = widget.stair.treadDepthM;
      _countCtrl.text = widget.stair.treadCount.toString();
      _widthCtrl.text = widget.stair.widthM;
      _lastCornerIdx = null;
      _lastCornerSwapped = false;
    } else {
      if (oldWidget.stair.label != widget.stair.label) {
        _syncCtrl(_labelCtrl, widget.stair.label);
      }
      if (oldWidget.stair.treadDepthM != widget.stair.treadDepthM) {
        _syncCtrl(_treadCtrl, widget.stair.treadDepthM, numeric: true);
      }
      if (oldWidget.stair.treadCount != widget.stair.treadCount) {
        _syncCtrl(_countCtrl, widget.stair.treadCount.toString());
      }
      if (oldWidget.stair.widthM != widget.stair.widthM) {
        _syncCtrl(_widthCtrl, widget.stair.widthM, numeric: true);
      }
    }
  }

  @override
  void dispose() {
    _labelCtrl.dispose();
    _treadCtrl.dispose();
    _countCtrl.dispose();
    _widthCtrl.dispose();
    super.dispose();
  }

  void _rotateBy(double delta) {
    double next = (widget.stair.rotationDeg + delta) % 360.0;
    if (next < 0) next += 360.0;
    widget.onUpdate(widget.stair.copyWith(rotationDeg: next));
  }

  void _adjustTurnAngle(double delta) {
    final next = (widget.stair.turnAngleDeg + delta).clamp(35.0, 145.0);
    widget.onUpdate(widget.stair.copyWith(turnAngleDeg: next));
  }

  void _alignToWall(int wallIndex) {
    if (wallIndex < 0 || wallIndex >= widget.frames.length) return;
    final f = widget.frames[wallIndex];
    final midX = (f.innerA.x + f.innerB.x) / 2.0;
    final midY = (f.innerA.y + f.innerB.y) / 2.0;
    double wallDeg = (math.atan2(f.uy, f.ux) * 180.0 / math.pi) % 360.0;
    if (wallDeg < 0) wallDeg += 360.0;

    final probe = computeRoomStairGeometry(
      widget.stair.copyWith(xM: 0.0, yM: 0.0, rotationDeg: wallDeg),
    );
    double minInProj = double.infinity;
    for (final v in probe.outerPolygon) {
      final dIn = v.x * f.inX + v.y * f.inY;
      if (dIn < minInProj) minInProj = dIn;
    }
    final flushOffset = minInProj.isFinite ? math.max(0.12, -minInProj) : 0.45;
    final alignedX = midX + f.inX * flushOffset;
    final alignedY = midY + f.inY * flushOffset;

    widget.onUpdate(widget.stair.copyWith(
      xM: (alignedX * 100).round() / 100.0,
      yM: (alignedY * 100).round() / 100.0,
      rotationDeg: wallDeg,
    ));
  }

  int? _lastCornerIdx;
  bool _lastCornerSwapped = false;

  void _alignToCorner(int wallIndexA, int wallIndexB) {
    final swap = (_lastCornerIdx == wallIndexA) ? !_lastCornerSwapped : false;
    final snap = solveStairCornerSnap(
      stair: widget.stair,
      frames: widget.frames,
      wallIndexA: wallIndexA,
      wallIndexB: wallIndexB,
      swapFlights: swap,
    );
    if (snap == null) return;
    _lastCornerIdx = wallIndexA;
    _lastCornerSwapped = swap;
    widget.onUpdate(widget.stair.copyWith(
      xM: (snap.snappedCenterPt.x * 1000).round() / 1000.0,
      yM: (snap.snappedCenterPt.y * 1000).round() / 1000.0,
      rotationDeg: snap.rotationDeg,
      turnAngleDeg: snap.turnAngleDeg,
      mirrored: snap.mirrored,
    ));
  }

  @override
  Widget build(BuildContext context) {
    final s = widget.stair;
    final geom = computeRoomStairGeometry(s);
    final isStraight = s.shape == StairShape.straight;
    final isL = s.shape == StairShape.lShape;
    final isU = s.shape == StairShape.uShape;
    final isMultiFlight = !isStraight;
    final n1 = geom.firstFlightTreads;
    final n2 = geom.secondFlightTreads;

    return Container(
      padding: const EdgeInsets.fromLTRB(12, 10, 12, 12),
      decoration: BoxDecoration(
        color: Theme.of(context).brightness == Brightness.dark
            ? Theme.of(context).colorScheme.surface
            : const Color(0xFFFCF9F5),
        border: Border(top: BorderSide(color: Theme.of(context).dividerColor)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: MainAxisSize.min,
        children: [
          Row(
            children: [
              const Icon(Icons.stairs_outlined,
                  size: 18, color: Color(0xFF0F766E)),
              const SizedBox(width: 6),
              Expanded(
                child: Text(
                  'Scala ${s.label} · ${geom.bboxWidthM.toStringAsFixed(2)}×${geom.bboxHeightM.toStringAsFixed(2)} m',
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                      fontWeight: FontWeight.w700, fontSize: 13),
                ),
              ),
              if (!widget.isClosed)
                IconButton(
                  onPressed: widget.onDelete,
                  icon:
                      const Icon(Icons.delete_outline, color: Color(0xFFE30613)),
                  tooltip: 'Elimina scala',
                  visualDensity: VisualDensity.compact,
                ),
            ],
          ),
          const SizedBox(height: 6),
          if (!widget.isClosed)
            Wrap(
              spacing: 6,
              runSpacing: 6,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                ChoiceChip(
                  visualDensity: VisualDensity.compact,
                  label: const Text('Diritta', style: TextStyle(fontSize: 11.5)),
                  selected: isStraight,
                  onSelected: (_) =>
                      widget.onUpdate(s.copyWith(shape: StairShape.straight)),
                ),
                ChoiceChip(
                  visualDensity: VisualDensity.compact,
                  label: const Text('Ad L', style: TextStyle(fontSize: 11.5)),
                  selected: isL,
                  onSelected: (_) {
                    final nextCount = math.max(2, s.treadCount);
                    final nextFirst =
                        s.firstFlightTreads.clamp(1, nextCount - 1);
                    widget.onUpdate(s.copyWith(
                      shape: StairShape.lShape,
                      treadCount: nextCount,
                      firstFlightTreads: nextFirst,
                    ));
                  },
                ),
                ChoiceChip(
                  visualDensity: VisualDensity.compact,
                  label: const Text('Ad U', style: TextStyle(fontSize: 11.5)),
                  selected: isU,
                  onSelected: (_) {
                    final nextCount = math.max(4, s.treadCount);
                    final nextFirst =
                        s.firstFlightTreads.clamp(1, nextCount - 1);
                    widget.onUpdate(s.copyWith(
                      shape: StairShape.uShape,
                      treadCount: nextCount,
                      firstFlightTreads: nextFirst,
                    ));
                  },
                ),
                FilterChip(
                  visualDensity: VisualDensity.compact,
                  avatar: const Icon(Icons.flip, size: 14),
                  label: Text(
                    isMultiFlight ? 'Rovesciata' : 'Inverti salita',
                    style: const TextStyle(fontSize: 11.5),
                  ),
                  selected: s.mirrored,
                  onSelected: (v) => widget.onUpdate(s.copyWith(mirrored: v)),
                ),
              ],
            ),
          if (!widget.isClosed) ...[
            const SizedBox(height: 6),
            Wrap(
              spacing: 4,
              runSpacing: 4,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                const Text(
                  'Ruota:',
                  style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.w700),
                ),
                OutlinedButton(
                  style: OutlinedButton.styleFrom(
                    visualDensity: VisualDensity.compact,
                    padding: const EdgeInsets.symmetric(horizontal: 7),
                    minimumSize: Size.zero,
                  ),
                  onPressed: () => _rotateBy(-90),
                  child: const Text('-90°', style: TextStyle(fontSize: 11)),
                ),
                OutlinedButton(
                  style: OutlinedButton.styleFrom(
                    visualDensity: VisualDensity.compact,
                    padding: const EdgeInsets.symmetric(horizontal: 7),
                    minimumSize: Size.zero,
                  ),
                  onPressed: () => _rotateBy(-15),
                  child: const Text('-15°', style: TextStyle(fontSize: 11)),
                ),
                OutlinedButton(
                  style: OutlinedButton.styleFrom(
                    visualDensity: VisualDensity.compact,
                    padding: const EdgeInsets.symmetric(horizontal: 6),
                    minimumSize: Size.zero,
                  ),
                  onPressed: () => _rotateBy(-1),
                  child: const Text('-1°', style: TextStyle(fontSize: 11)),
                ),
                Container(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                  decoration: BoxDecoration(
                    color: const Color(0xFF0F766E).withAlpha(24),
                    borderRadius: BorderRadius.circular(8),
                  ),
                  child: Text(
                    '${s.rotationDeg.round()}°',
                    style: const TextStyle(
                      fontSize: 11.5,
                      fontWeight: FontWeight.w800,
                      color: Color(0xFF0F766E),
                    ),
                  ),
                ),
                OutlinedButton(
                  style: OutlinedButton.styleFrom(
                    visualDensity: VisualDensity.compact,
                    padding: const EdgeInsets.symmetric(horizontal: 6),
                    minimumSize: Size.zero,
                  ),
                  onPressed: () => _rotateBy(1),
                  child: const Text('+1°', style: TextStyle(fontSize: 11)),
                ),
                OutlinedButton(
                  style: OutlinedButton.styleFrom(
                    visualDensity: VisualDensity.compact,
                    padding: const EdgeInsets.symmetric(horizontal: 7),
                    minimumSize: Size.zero,
                  ),
                  onPressed: () => _rotateBy(15),
                  child: const Text('+15°', style: TextStyle(fontSize: 11)),
                ),
                OutlinedButton(
                  style: OutlinedButton.styleFrom(
                    visualDensity: VisualDensity.compact,
                    padding: const EdgeInsets.symmetric(horizontal: 7),
                    minimumSize: Size.zero,
                  ),
                  onPressed: () => _rotateBy(90),
                  child: const Text('+90°', style: TextStyle(fontSize: 11)),
                ),
              ],
            ),
            if (isMultiFlight) ...[
              const SizedBox(height: 6),
              Wrap(
                spacing: 4,
                runSpacing: 4,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  Text(
                    isU ? 'Angolo muro fondo:' : 'Angolo rampe:',
                    style: const TextStyle(
                        fontSize: 11.5, fontWeight: FontWeight.w700),
                  ),
                  OutlinedButton(
                    style: OutlinedButton.styleFrom(
                      visualDensity: VisualDensity.compact,
                      padding: const EdgeInsets.symmetric(horizontal: 6),
                      minimumSize: Size.zero,
                    ),
                    onPressed: () => _adjustTurnAngle(-5),
                    child: const Text('-5°', style: TextStyle(fontSize: 11)),
                  ),
                  OutlinedButton(
                    style: OutlinedButton.styleFrom(
                      visualDensity: VisualDensity.compact,
                      padding: const EdgeInsets.symmetric(horizontal: 6),
                      minimumSize: Size.zero,
                    ),
                    onPressed: () => _adjustTurnAngle(-1),
                    child: const Text('-1°', style: TextStyle(fontSize: 11)),
                  ),
                  Container(
                    padding:
                        const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                    decoration: BoxDecoration(
                      color: const Color(0xFF2563EB).withAlpha(24),
                      borderRadius: BorderRadius.circular(8),
                    ),
                    child: Text(
                      '${s.turnAngleDeg.round()}°',
                      style: const TextStyle(
                        fontSize: 11.5,
                        fontWeight: FontWeight.w800,
                        color: Color(0xFF2563EB),
                      ),
                    ),
                  ),
                  OutlinedButton(
                    style: OutlinedButton.styleFrom(
                      visualDensity: VisualDensity.compact,
                      padding: const EdgeInsets.symmetric(horizontal: 6),
                      minimumSize: Size.zero,
                    ),
                    onPressed: () => _adjustTurnAngle(1),
                    child: const Text('+1°', style: TextStyle(fontSize: 11)),
                  ),
                  OutlinedButton(
                    style: OutlinedButton.styleFrom(
                      visualDensity: VisualDensity.compact,
                      padding: const EdgeInsets.symmetric(horizontal: 6),
                      minimumSize: Size.zero,
                    ),
                    onPressed: () => _adjustTurnAngle(5),
                    child: const Text('+5°', style: TextStyle(fontSize: 11)),
                  ),
                  if ((s.turnAngleDeg - 90.0).abs() > 0.5)
                    ActionChip(
                      visualDensity: VisualDensity.compact,
                      label: const Text('90°',
                          style: TextStyle(fontSize: 11)),
                      onPressed: () =>
                          widget.onUpdate(s.copyWith(turnAngleDeg: 90.0)),
                    ),
                ],
              ),
            ],
            if (isMultiFlight && widget.frames.length >= 2) ...[
              const SizedBox(height: 6),
              Wrap(
                spacing: 4,
                runSpacing: 4,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  const Text(
                    'Angolo (2 pareti):',
                    style:
                        TextStyle(fontSize: 11.5, fontWeight: FontWeight.w700),
                  ),
                  ...List.generate(widget.frames.length, (i) {
                    final nextI = (i + 1) % widget.frames.length;
                    final cA = i < widget.wallCodes.length
                        ? widget.wallCodes[i]
                        : 'L${i + 1}';
                    final cB = nextI < widget.wallCodes.length
                        ? widget.wallCodes[nextI]
                        : 'L${nextI + 1}';
                    final cornerDeg =
                        computeRoomCornerAngleDeg(widget.frames, i, nextI);
                    final isOblique = (cornerDeg - 90.0).abs() >= 1.0;
                    final isLast = _lastCornerIdx == i;
                    return ActionChip(
                      visualDensity: VisualDensity.compact,
                      backgroundColor: isLast
                          ? const Color(0xFF0F766E).withAlpha(32)
                          : null,
                      avatar: Icon(
                        Icons.rounded_corner,
                        size: 13,
                        color: isLast ? const Color(0xFF0F766E) : null,
                      ),
                      label: Text(
                        isOblique
                            ? '$cA–$cB (${cornerDeg.round()}°)'
                            : '$cA–$cB',
                        style: TextStyle(
                          fontSize: 11,
                          fontWeight: FontWeight.w700,
                          color: isLast ? const Color(0xFF0F766E) : null,
                        ),
                      ),
                      onPressed: () => _alignToCorner(i, nextI),
                    );
                  }),
                ],
              ),
            ],
            if (widget.frames.isNotEmpty) ...[
              const SizedBox(height: 6),
              Wrap(
                spacing: 4,
                runSpacing: 4,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  const Text(
                    'Allinea a parete:',
                    style:
                        TextStyle(fontSize: 11.5, fontWeight: FontWeight.w700),
                  ),
                  ...List.generate(widget.frames.length, (i) {
                    final code = i < widget.wallCodes.length
                        ? widget.wallCodes[i]
                        : 'L${i + 1}';
                    return ActionChip(
                      visualDensity: VisualDensity.compact,
                      avatar: const Icon(Icons.straighten, size: 12),
                      label: Text(
                        code,
                        style: const TextStyle(
                            fontSize: 11, fontWeight: FontWeight.w700),
                      ),
                      onPressed: () => _alignToWall(i),
                    );
                  }),
                ],
              ),
            ],
          ],
          const SizedBox(height: 8),
          Row(
            children: [
              Expanded(
                flex: 2,
                child: TextField(
                  controller: _labelCtrl,
                  readOnly: widget.isClosed,
                  decoration: const InputDecoration(
                    labelText: 'Sigla',
                    isDense: true,
                    border: OutlineInputBorder(),
                  ),
                  onChanged: (v) => widget.onUpdate(s.copyWith(label: v)),
                ),
              ),
              const SizedBox(width: 6),
              Expanded(
                flex: 3,
                child: TextField(
                  controller: _treadCtrl,
                  readOnly: widget.isClosed,
                  keyboardType:
                      const TextInputType.numberWithOptions(decimal: true),
                  decoration: const InputDecoration(
                    labelText: 'Pedata (m)',
                    isDense: true,
                    border: OutlineInputBorder(),
                  ),
                  onChanged: (v) {
                    final clean = sanitizeDistoMeasureInput(v);
                    widget.onUpdate(s.copyWith(treadDepthM: clean));
                  },
                ),
              ),
              const SizedBox(width: 6),
              Expanded(
                flex: 3,
                child: TextField(
                  controller: _countCtrl,
                  readOnly: widget.isClosed,
                  keyboardType: TextInputType.number,
                  decoration: const InputDecoration(
                    labelText: 'N° pedate',
                    isDense: true,
                    border: OutlineInputBorder(),
                  ),
                  onChanged: (v) {
                    final parsed = int.tryParse(v.trim());
                    if (parsed == null || parsed < 1) return;
                    final clamped = parsed.clamp(1, 100);
                    final nextFirst = clamped <= 1
                        ? 1
                        : s.firstFlightTreads.clamp(1, clamped - 1);
                    widget.onUpdate(s.copyWith(
                      treadCount: clamped,
                      firstFlightTreads: nextFirst,
                    ));
                  },
                ),
              ),
              const SizedBox(width: 6),
              Expanded(
                flex: 3,
                child: TextField(
                  controller: _widthCtrl,
                  readOnly: widget.isClosed,
                  keyboardType:
                      const TextInputType.numberWithOptions(decimal: true),
                  decoration: const InputDecoration(
                    labelText: 'Larghezza (m)',
                    isDense: true,
                    border: OutlineInputBorder(),
                  ),
                  onChanged: (v) {
                    final clean = sanitizeDistoMeasureInput(v);
                    widget.onUpdate(s.copyWith(widthM: clean));
                  },
                ),
              ),
            ],
          ),
          if (isMultiFlight && !widget.isClosed) ...[
            const SizedBox(height: 6),
            Row(
              children: [
                Text(
                  '${isU ? "Curva ad U" : "Curva ad L"}: Rampa 1 ($n1) · Rampa 2 ($n2)',
                  style: const TextStyle(
                      fontSize: 11.5, fontWeight: FontWeight.w600),
                ),
                const Spacer(),
                IconButton(
                  visualDensity: VisualDensity.compact,
                  tooltip: 'Sposta una pedata da Rampa 1 a Rampa 2',
                  icon: const Icon(Icons.remove_circle_outline, size: 19),
                  onPressed: n1 > 1
                      ? () =>
                          widget.onUpdate(s.copyWith(firstFlightTreads: n1 - 1))
                      : null,
                ),
                IconButton(
                  visualDensity: VisualDensity.compact,
                  tooltip: 'Sposta una pedata da Rampa 2 a Rampa 1',
                  icon: const Icon(Icons.add_circle_outline, size: 19),
                  onPressed: n2 > 1
                      ? () =>
                          widget.onUpdate(s.copyWith(firstFlightTreads: n1 + 1))
                      : null,
                ),
              ],
            ),
          ],
        ],
      ),
    );
  }
}

class _OpeningInspectorBar extends StatefulWidget {
  final WallOpening opening;
  final String wallCode;
  final double wallLengthM;
  final bool isClosed;
  final VoidCallback onOpenDetailPhoto;
  final VoidCallback onOpenJambGrid;
  final ValueChanged<WallOpening> onUpdate;
  final VoidCallback onDelete;

  const _OpeningInspectorBar({
    required this.opening,
    required this.wallCode,
    required this.wallLengthM,
    this.isClosed = false,
    required this.onOpenDetailPhoto,
    required this.onOpenJambGrid,
    required this.onUpdate,
    required this.onDelete,
  });

  @override
  State<_OpeningInspectorBar> createState() => _OpeningInspectorBarState();
}

class _OpeningInspectorBarState extends State<_OpeningInspectorBar> {
  late TextEditingController _labelCtrl;
  late TextEditingController _offsetCtrl;
  late TextEditingController _wCtrl;
  late TextEditingController _hCtrl;
  late TextEditingController _hpCtrl;

  String _fmtOffset(double v) => v.toStringAsFixed(3);

  void _syncCtrl(TextEditingController ctrl, String next, {bool numeric = false}) {
    if (ctrl.text == next) return;
    if (numeric) {
      final a = double.tryParse(ctrl.text.replaceAll(',', '.'));
      final b = double.tryParse(next.replaceAll(',', '.'));
      if (a != null && b != null && (a - b).abs() < 1e-4) return;
    }
    ctrl.value = TextEditingValue(
      text: next,
      selection: TextSelection.collapsed(offset: next.length),
    );
  }

  @override
  void initState() {
    super.initState();
    _labelCtrl = TextEditingController(text: widget.opening.label);
    _offsetCtrl =
        TextEditingController(text: _fmtOffset(widget.opening.offsetM));
    _wCtrl = TextEditingController(text: widget.opening.widthM);
    _hCtrl = TextEditingController(text: widget.opening.heightM);
    _hpCtrl = TextEditingController(text: widget.opening.sillHeightM);
  }

  @override
  void didUpdateWidget(covariant _OpeningInspectorBar oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.opening.id != widget.opening.id) {
      _labelCtrl.text = widget.opening.label;
      _offsetCtrl.text = _fmtOffset(widget.opening.offsetM);
      _wCtrl.text = widget.opening.widthM;
      _hCtrl.text = widget.opening.heightM;
      _hpCtrl.text = widget.opening.sillHeightM;
    } else {
      if (oldWidget.opening.label != widget.opening.label) {
        _syncCtrl(_labelCtrl, widget.opening.label);
      }
      if ((oldWidget.opening.offsetM - widget.opening.offsetM).abs() > 1e-4) {
        _syncCtrl(_offsetCtrl, _fmtOffset(widget.opening.offsetM),
            numeric: true);
      }
      if (oldWidget.opening.widthM != widget.opening.widthM) {
        _syncCtrl(_wCtrl, widget.opening.widthM, numeric: true);
      }
      if (oldWidget.opening.heightM != widget.opening.heightM) {
        _syncCtrl(_hCtrl, widget.opening.heightM, numeric: true);
      }
      if (oldWidget.opening.sillHeightM != widget.opening.sillHeightM) {
        _syncCtrl(_hpCtrl, widget.opening.sillHeightM, numeric: true);
      }
    }
  }

  @override
  void dispose() {
    _labelCtrl.dispose();
    _offsetCtrl.dispose();
    _wCtrl.dispose();
    _hCtrl.dispose();
    _hpCtrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final isDoor = widget.opening.kind == OpeningKind.porta;
    return Container(
      padding: const EdgeInsets.fromLTRB(12, 10, 12, 12),
      decoration: BoxDecoration(
        color: Theme.of(context).colorScheme.surface,
        border: Border(top: BorderSide(color: Theme.of(context).dividerColor)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: MainAxisSize.min,
        children: [
          Row(
            children: [
              Text(
                '${isDoor ? "Porta" : "Finestra"} ${widget.opening.label} su ${widget.wallCode}',
                style: const TextStyle(fontWeight: FontWeight.w700),
              ),
              const SizedBox(width: 8),
              if (!widget.isClosed)
                ActionChip(
                  visualDensity: VisualDensity.compact,
                  avatar: Icon(
                    isDoor
                        ? Icons.window_outlined
                        : Icons.door_front_door_outlined,
                    size: 14,
                  ),
                  label: Text(
                    isDoor ? 'Passa a Finestra' : 'Passa a Porta',
                    style: const TextStyle(fontSize: 11),
                  ),
                  onPressed: () => widget.onUpdate(
                    widget.opening.copyWith(
                      kind: isDoor ? OpeningKind.finestra : OpeningKind.porta,
                    ),
                  ),
                ),
              const Spacer(),
              if (!widget.isClosed)
                IconButton(
                  onPressed: widget.onDelete,
                  icon:
                      const Icon(Icons.delete_outline, color: Color(0xFFE30613)),
                  tooltip: 'Elimina apertura',
                ),
            ],
          ),
          const SizedBox(height: 6),
          Row(
            children: [
              Expanded(
                child: FilledButton.tonalIcon(
                  style: FilledButton.styleFrom(
                    visualDensity: VisualDensity.compact,
                    backgroundColor: widget.opening.hasDetailPhoto
                        ? const Color(0xFF15803D).withAlpha(32)
                        : const Color(0xFFEA580C).withAlpha(24),
                    foregroundColor: widget.opening.hasDetailPhoto
                        ? const Color(0xFF15803D)
                        : const Color(0xFFEA580C),
                  ),
                  onPressed: widget.onOpenDetailPhoto,
                  icon: const Icon(Icons.photo_camera_outlined, size: 16),
                  label: Text(
                    widget.opening.hasDetailPhoto
                        ? (widget.opening.photoQuotes.isNotEmpty
                            ? 'Foto (${widget.opening.photoQuotes.length} quote)'
                            : 'Foto & Quote')
                        : 'Foto & Quote',
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                        fontSize: 11.5, fontWeight: FontWeight.w700),
                  ),
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: FilledButton.tonalIcon(
                  style: FilledButton.styleFrom(
                    visualDensity: VisualDensity.compact,
                    backgroundColor: widget.opening.hasJambProfile
                        ? const Color(0xFF2563EB).withAlpha(28)
                        : const Color(0xFF0F766E).withAlpha(22),
                    foregroundColor: widget.opening.hasJambProfile
                        ? const Color(0xFF1D4ED8)
                        : const Color(0xFF0F766E),
                  ),
                  onPressed: widget.onOpenJambGrid,
                  icon: const Icon(Icons.grid_on, size: 16),
                  label: Text(
                    widget.opening.hasJambProfile
                        ? 'SPALLA LUCI (${widget.opening.jambProfile!.leftVertices.length}+${widget.opening.jambProfile!.rightVertices.length} pt)'
                        : 'SPALLA LUCI',
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                        fontSize: 11.5, fontWeight: FontWeight.w700),
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          Row(
            children: [
              Expanded(
                flex: 2,
                child: TextField(
                  controller: _labelCtrl,
                  readOnly: widget.isClosed,
                  decoration: const InputDecoration(
                    labelText: 'Sigla (es. P1)',
                    isDense: true,
                    border: OutlineInputBorder(),
                  ),
                  onChanged: (v) =>
                      widget.onUpdate(widget.opening.copyWith(label: v)),
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                flex: 3,
                child: TextField(
                  controller: _offsetCtrl,
                  readOnly: widget.isClosed,
                  keyboardType:
                      const TextInputType.numberWithOptions(decimal: true),
                  decoration: const InputDecoration(
                    labelText: 'Dist. da spigolo (m)',
                    isDense: true,
                    border: OutlineInputBorder(),
                  ),
                  onChanged: (v) {
                    final parsed = double.tryParse(v.replaceAll(',', '.'));
                    if (parsed == null) return;
                    final w = parseNumericMeasureM(widget.opening.widthM) ?? 0.8;
                    final maxOff = widget.wallLengthM > 0
                        ? math.max(0.0, widget.wallLengthM - w)
                        : parsed;
                    final clamped =
                        parsed.clamp(0.0, math.max(0.0, maxOff)).toDouble();
                    widget.onUpdate(
                      widget.opening.copyWith(
                        offsetM: (clamped * 1000).round() / 1000.0,
                      ),
                    );
                  },
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          Row(
            children: [
              Expanded(
                child: TextField(
                  controller: _wCtrl,
                  readOnly: widget.isClosed,
                  keyboardType:
                      const TextInputType.numberWithOptions(decimal: true),
                  decoration: const InputDecoration(
                    labelText: 'Larghezza (m)',
                    isDense: true,
                    border: OutlineInputBorder(),
                  ),
                  onChanged: (v) => widget.onUpdate(
                    widget.opening
                        .copyWith(widthM: sanitizeDistoMeasureInput(v)),
                  ),
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: TextField(
                  controller: _hCtrl,
                  readOnly: widget.isClosed,
                  keyboardType:
                      const TextInputType.numberWithOptions(decimal: true),
                  decoration: const InputDecoration(
                    labelText: 'Altezza (m)',
                    isDense: true,
                    border: OutlineInputBorder(),
                  ),
                  onChanged: (v) => widget.onUpdate(
                    widget.opening
                        .copyWith(heightM: sanitizeDistoMeasureInput(v)),
                  ),
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: TextField(
                  controller: _hpCtrl,
                  enabled: !isDoor && !widget.isClosed,
                  keyboardType:
                      const TextInputType.numberWithOptions(decimal: true),
                  decoration: const InputDecoration(
                    labelText: 'H da terra (m)',
                    isDense: true,
                    border: OutlineInputBorder(),
                  ),
                  onChanged: (v) => widget.onUpdate(
                    widget.opening
                        .copyWith(sillHeightM: sanitizeDistoMeasureInput(v)),
                  ),
                ),
              ),
            ],
          ),
          if (isDoor && !widget.isClosed) ...[
            const SizedBox(height: 8),
            Wrap(
              spacing: 8,
              children: [
                ActionChip(
                  avatar: const Icon(Icons.swap_horiz, size: 16),
                  label: Text(
                    'Cerniera: ${widget.opening.hingeSide == OpeningHingeSide.left ? "Sinistra" : "Destra"}',
                  ),
                  onPressed: () => widget.onUpdate(
                    widget.opening.copyWith(
                      hingeSide:
                          widget.opening.hingeSide == OpeningHingeSide.left
                              ? OpeningHingeSide.right
                              : OpeningHingeSide.left,
                    ),
                  ),
                ),
                ActionChip(
                  avatar: const Icon(Icons.sync_alt, size: 16),
                  label: Text(
                    'Apertura: ${widget.opening.swingSide == OpeningSwingSide.inward ? "Interno" : "Esterno"}',
                  ),
                  onPressed: () => widget.onUpdate(
                    widget.opening.copyWith(
                      swingSide:
                          widget.opening.swingSide == OpeningSwingSide.inward
                              ? OpeningSwingSide.outward
                              : OpeningSwingSide.inward,
                    ),
                  ),
                ),
              ],
            ),
          ],
        ],
      ),
    );
  }
}

class _ScaledPlanPainter extends CustomPainter {
  final InternalRoom room;
  final List<OutwardWallFrame> frames;
  final ({double scale, double offsetX, double offsetY}) tf;
  final List<_CadQuoteHitBox> quotes;
  final String? selectedOpeningId;
  final String? selectedStairId;
  final int? selectedWallIndex;
  final OpeningKind? draggingKind;
  final bool draggingStair;
  final Offset? dragPointer;
  final ({
    int wallIndex,
    double offsetM,
    double widthM,
    bool snappedMagnet,
    bool fromSpan,
    String? magnetLabel,
  })? snapPreview;
  final ({
    int wallIndex,
    int? wallIndexB,
    Point2D snappedPt,
    double rotationDeg,
    double? turnAngleDeg,
    double? cornerAngleDeg,
    bool? mirrored,
  })? stairSnapPreview;
  final ui.Image? decodedPhoto;
  final _PlanBackgroundAlignment? planAlignment;
  final bool showPlanBackground;
  final bool magnetEnabled;
  final List<DetectedWallOpening> detectedPlanOpenings;
  final bool isClosed;

  _ScaledPlanPainter({
    required this.room,
    required this.frames,
    required this.tf,
    required this.quotes,
    required this.selectedOpeningId,
    required this.selectedStairId,
    required this.selectedWallIndex,
    required this.draggingKind,
    required this.draggingStair,
    required this.dragPointer,
    required this.snapPreview,
    this.stairSnapPreview,
    this.decodedPhoto,
    this.planAlignment,
    this.showPlanBackground = true,
    this.magnetEnabled = true,
    this.detectedPlanOpenings = const [],
    this.isClosed = false,
  });

  Offset _toPx(Point2D p) => Offset(p.x * tf.scale + tf.offsetX, p.y * tf.scale + tf.offsetY);

  @override
  void paint(Canvas canvas, Size size) {
    final hasPlanBg =
        showPlanBackground && decodedPhoto != null && planAlignment != null;

    // Locked background planimetria aligned 1:1 with CAD polygon
    if (hasPlanBg) {
      final align = planAlignment!;
      final centerPx = _toPx(align.centerWorld);
      canvas.save();
      canvas.translate(centerPx.dx, centerPx.dy);
      canvas.rotate(align.angleRad);
      canvas.scale(
        align.worldPerImgPx * tf.scale,
        align.sy * align.worldPerImgPx * tf.scale,
      );
      canvas.drawImage(
        decodedPhoto!,
        Offset(-align.centerImgPx.x, -align.centerImgPx.y),
        Paint()
          ..color = Colors.white.withAlpha(215)
          ..filterQuality = FilterQuality.medium,
      );
      canvas.restore();
    }

    // Metric architectural background grid (0.5m minor, 1.0m major)
    const stepM = 0.5;
    final minorPaint = Paint()
      ..color = const Color(0xFF94A3B8).withAlpha(hasPlanBg ? 22 : 32)
      ..strokeWidth = 0.7;
    final majorPaint = Paint()
      ..color = const Color(0xFF64748B).withAlpha(hasPlanBg ? 38 : 55)
      ..strokeWidth = 1.0;

    final leftW = (-tf.offsetX / tf.scale / stepM).floorToDouble() * stepM;
    final rightW =
        ((size.width - tf.offsetX) / tf.scale / stepM).ceilToDouble() * stepM;
    for (double x = leftW; x <= rightW; x += stepM) {
      final isMajor = ((x * 2).round() % 2 == 0);
      final px = x * tf.scale + tf.offsetX;
      canvas.drawLine(
          Offset(px, 0), Offset(px, size.height), isMajor ? majorPaint : minorPaint);
    }
    final topW = (-tf.offsetY / tf.scale / stepM).floorToDouble() * stepM;
    final bottomW =
        ((size.height - tf.offsetY) / tf.scale / stepM).ceilToDouble() * stepM;
    for (double y = topW; y <= bottomW; y += stepM) {
      final isMajor = ((y * 2).round() % 2 == 0);
      final py = y * tf.scale + tf.offsetY;
      canvas.drawLine(
          Offset(0, py), Offset(size.width, py), isMajor ? majorPaint : minorPaint);
    }

    if (frames.isEmpty) return;

    // Room floor fill (semi-transparent when planimetria image is shown underneath)
    final floorPath = Path()
      ..moveTo(_toPx(frames.first.innerA).dx, _toPx(frames.first.innerA).dy);
    for (final f in frames.skip(1)) {
      final pt = _toPx(f.innerA);
      floorPath.lineTo(pt.dx, pt.dy);
    }
    floorPath.close();
    canvas.drawPath(
      floorPath,
      Paint()
        ..color = hasPlanBg
            ? const Color(0xFFFAF5EE).withAlpha(90)
            : const Color(0xFFFAF5EE),
    );

    // Double-line mitered walls
    for (int i = 0; i < frames.length; i++) {
      final f = frames[i];
      final isSelWall = selectedWallIndex == i;
      final quad = Path()
        ..moveTo(_toPx(f.innerA).dx, _toPx(f.innerA).dy)
        ..lineTo(_toPx(f.innerB).dx, _toPx(f.innerB).dy)
        ..lineTo(_toPx(f.outerB).dx, _toPx(f.outerB).dy)
        ..lineTo(_toPx(f.outerA).dx, _toPx(f.outerA).dy)
        ..close();
      final wallFill = isSelWall
          ? (hasPlanBg
              ? const Color(0xFFE9D8C3).withAlpha(155)
              : const Color(0xFFE9D8C3))
          : (hasPlanBg
              ? const Color(0xFFE2E0DB).withAlpha(118)
              : const Color(0xFFE2E0DB));
      canvas.drawPath(quad, Paint()..color = wallFill);
      canvas.drawLine(
        _toPx(f.innerA),
        _toPx(f.innerB),
        Paint()
          ..color = isSelWall ? const Color(0xFFE30613) : const Color(0xFF0F172A)
          ..strokeWidth = 2.0,
      );
      canvas.drawLine(
        _toPx(f.outerA),
        _toPx(f.outerB),
        Paint()
          ..color = isSelWall ? const Color(0xFFE30613) : const Color(0xFF334155)
          ..strokeWidth = 1.6,
      );

      // Wall thickness badge inside wall midpoint
      final midWall = _toPx(Point2D(
        (f.innerA.x + f.innerB.x) / 2 + f.outX * (f.averageThicknessM / 2),
        (f.innerA.y + f.innerB.y) / 2 + f.outY * (f.averageThicknessM / 2),
      ));
      final thickBadge = f.isVariableThickness
          ? '${room.walls[i].code} (${f.thicknessM.toStringAsFixed(2)}→${f.endThicknessM.toStringAsFixed(2)})'
          : '${room.walls[i].code} (${f.thicknessM.toStringAsFixed(2)})';
      _paintTag(
        canvas,
        midWall,
        thickBadge,
        isSelWall ? const Color(0xFFE30613) : const Color(0xFF475569),
      );

      // Openings on this wall (CAD openings, or proportional preview from wall.segments)
      if (room.walls[i].openings.isNotEmpty) {
        for (final op in room.walls[i].openings) {
          _drawOpening(
            canvas,
            f,
            op,
            op.id == selectedOpeningId,
            hasPlanBg: hasPlanBg,
          );
        }
      } else {
        for (final rop in resolveWallOpeningsForRender(room.walls[i], f.lengthM)) {
          final tempOp = WallOpening(
            id: rop.id,
            kind: rop.kind,
            label: rop.label,
            offsetM: rop.offsetM,
            widthM: rop.widthM.toStringAsFixed(3),
            heightM: rop.heightM,
            sillHeightM: rop.sillHeightM,
            hingeSide: rop.hingeSide,
            swingSide: rop.swingSide,
          );
          _drawOpening(
            canvas,
            f,
            tempOp,
            false,
            isPortafinestra: rop.isPortafinestra,
            isSegmentPreview: true,
            hasPlanBg: hasPlanBg,
          );
        }
      }
    }

    // Quote badges
    for (final q in quotes) {
      _paintTag(
        canvas,
        q.centerPx,
        '${q.span.lengthM.toStringAsFixed(2)} m',
        const Color(0xFF0369A1),
      );
    }

    // Inner corner labels (A, B, C, D...) to clarify wall start -> end direction
    for (int i = 0; i < frames.length; i++) {
      final f = frames[i];
      final cornerPos = _toPx(Point2D(
        f.innerA.x + f.inX * 0.16,
        f.innerA.y + f.inY * 0.16,
      ));
      _paintTag(
        canvas,
        cornerPos,
        vertexPointLabel(i),
        const Color(0xFF1E293B),
      );
    }

    // Placed stairs inside the room
    for (final st in room.stairs) {
      _drawStair(canvas, st, isSelected: st.id == selectedStairId);
    }

    // Highlight snapped wall(s) when aligning a stair to 1 wall or 2-wall corner
    if (stairSnapPreview != null) {
      final snap = stairSnapPreview!;
      final highlightPaint = Paint()
        ..color = const Color(0xFF0F766E)
        ..strokeWidth = 4.2
        ..strokeCap = StrokeCap.round;
      if (snap.wallIndex >= 0 && snap.wallIndex < frames.length) {
        final fA = frames[snap.wallIndex];
        canvas.drawLine(_toPx(fA.innerA), _toPx(fA.innerB), highlightPaint);
      }
      if (snap.wallIndexB != null &&
          snap.wallIndexB! >= 0 &&
          snap.wallIndexB! < frames.length) {
        final fB = frames[snap.wallIndexB!];
        canvas.drawLine(_toPx(fB.innerA), _toPx(fB.innerB), highlightPaint);
        final cornerPx = _toPx(Point2D(
          (frames[snap.wallIndex].innerB.x + fB.innerA.x) * 0.5,
          (frames[snap.wallIndex].innerB.y + fB.innerA.y) * 0.5,
        ));
        canvas.drawCircle(
          cornerPx,
          7.0,
          Paint()..color = const Color(0xFF0F766E),
        );
        final cA = snap.wallIndex < room.walls.length
            ? room.walls[snap.wallIndex].code
            : 'L${snap.wallIndex + 1}';
        final cB = snap.wallIndexB! < room.walls.length
            ? room.walls[snap.wallIndexB!].code
            : 'L${snap.wallIndexB! + 1}';
        final degTxt = snap.cornerAngleDeg != null
            ? ' · ${snap.cornerAngleDeg!.round()}°'
            : '';
        _paintTag(
          canvas,
          cornerPx + const Offset(0, -18),
          'Angolo $cA–$cB$degTxt',
          const Color(0xFF0F766E),
        );
      }
    }

    // Magnetic snap hints detected on planimetria walls
    if (hasPlanBg && magnetEnabled && !isClosed) {
      for (final dop in detectedPlanOpenings) {
        if (dop.wallIndex < 0 || dop.wallIndex >= frames.length) continue;
        final f = frames[dop.wallIndex];
        final sM = dop.startFrac * f.lengthM;
        final eM = dop.endFrac * f.lengthM;
        final iA = Point2D(f.innerA.x + f.ux * sM, f.innerA.y + f.uy * sM);
        final iB = Point2D(f.innerA.x + f.ux * eM, f.innerA.y + f.uy * eM);
        final oA = f.outerPointAtM(sM);
        final oB = f.outerPointAtM(eM);
        final band = Path()
          ..moveTo(_toPx(iA).dx, _toPx(iA).dy)
          ..lineTo(_toPx(iB).dx, _toPx(iB).dy)
          ..lineTo(_toPx(oB).dx, _toPx(oB).dy)
          ..lineTo(_toPx(oA).dx, _toPx(oA).dy)
          ..close();
        canvas.drawPath(
          band,
          Paint()..color = const Color(0xFF06B6D4).withAlpha(65),
        );
        canvas.drawPath(
          band,
          Paint()
            ..color = const Color(0xFF0891B2).withAlpha(185)
            ..style = PaintingStyle.stroke
            ..strokeWidth = 1.6,
        );
      }
    }

    // Snap magnetic preview
    if (draggingKind != null) {
      if (snapPreview != null) {
        final f = frames[snapPreview!.wallIndex];
        final tempOp = WallOpening(
          id: 'preview',
          kind: draggingKind!,
          label: 'NEW',
          offsetM: snapPreview!.offsetM,
          widthM: snapPreview!.widthM.toStringAsFixed(2),
          heightM: '1.40',
          sillHeightM: draggingKind == OpeningKind.porta ? '0.00' : '1.00',
        );
        _drawOpening(canvas, f, tempOp, true, hasPlanBg: hasPlanBg);
        if (snapPreview!.snappedMagnet) {
          final midM = snapPreview!.offsetM + snapPreview!.widthM * 0.5;
          final badgeWorld = Point2D(
            f.innerA.x + f.ux * midM + f.outX * (f.thicknessAtM(midM) + 0.34),
            f.innerA.y + f.uy * midM + f.outY * (f.thicknessAtM(midM) + 0.34),
          );
          _paintTag(
            canvas,
            _toPx(badgeWorld),
            snapPreview!.magnetLabel ?? 'Calamita',
            const Color(0xFF0891B2),
          );
        }
      } else if (dragPointer != null) {
        canvas.drawCircle(
          dragPointer!,
          16,
          Paint()..color = const Color(0xFFE30613).withAlpha(110),
        );
      }
    } else if (draggingStair && dragPointer != null) {
      final wPt = Point2D(
        (dragPointer!.dx - tf.offsetX) / tf.scale,
        (dragPointer!.dy - tf.offsetY) / tf.scale,
      );
      final snap = stairSnapPreview;
      _drawStair(
        canvas,
        RoomStair(
          id: 'preview_stair',
          label: 'S${room.stairs.length + 1}',
          xM: snap?.snappedPt.x ?? wPt.x,
          yM: snap?.snappedPt.y ?? wPt.y,
          rotationDeg: snap?.rotationDeg ?? 0.0,
          turnAngleDeg: snap?.turnAngleDeg ?? 90.0,
          mirrored: snap?.mirrored ?? false,
        ),
        isSelected: true,
        isGhost: true,
      );
    }
  }

  void _drawStair(
    Canvas canvas,
    RoomStair stair, {
    required bool isSelected,
    bool isGhost = false,
  }) {
    final geom = computeRoomStairGeometry(stair);
    if (geom.outerPolygon.length < 3) return;
    final path = Path()
      ..moveTo(_toPx(geom.outerPolygon.first).dx, _toPx(geom.outerPolygon.first).dy);
    for (final p in geom.outerPolygon.skip(1)) {
      final px = _toPx(p);
      path.lineTo(px.dx, px.dy);
    }
    path.close();

    final baseColor =
        isSelected ? const Color(0xFF0F766E) : const Color(0xFF334155);
    canvas.drawPath(
      path,
      Paint()
        ..color = isGhost
            ? const Color(0xFF0F766E).withAlpha(55)
            : (isSelected
                ? const Color(0xFFCCFBF1).withAlpha(200)
                : const Color(0xFFF1ECE4)),
    );

    if (geom.landingPolygon != null && geom.landingPolygon!.length >= 3) {
      final lp = Path()
        ..moveTo(_toPx(geom.landingPolygon!.first).dx,
            _toPx(geom.landingPolygon!.first).dy);
      for (final p in geom.landingPolygon!.skip(1)) {
        final px = _toPx(p);
        lp.lineTo(px.dx, px.dy);
      }
      lp.close();
      canvas.drawPath(
        lp,
        Paint()
          ..color = isGhost
              ? const Color(0xFF0F766E).withAlpha(40)
              : const Color(0xFFE7DDD0),
      );
    }

    final treadPaint = Paint()
      ..color = baseColor.withAlpha(isGhost ? 140 : 190)
      ..strokeWidth = 1.1;
    for (final seg in geom.treadLines) {
      canvas.drawLine(_toPx(seg.$1), _toPx(seg.$2), treadPaint);
    }

    canvas.drawPath(
      path,
      Paint()
        ..color = baseColor.withAlpha(isGhost ? 190 : 255)
        ..style = PaintingStyle.stroke
        ..strokeWidth = isSelected ? 2.4 : 1.7,
    );

    // Walk line + start dot + arrowhead
    final walkPaint = Paint()
      ..color = isSelected
          ? const Color(0xFFE30613).withAlpha(isGhost ? 170 : 235)
          : const Color(0xFF0F766E).withAlpha(isGhost ? 160 : 220)
      ..style = PaintingStyle.stroke
      ..strokeWidth = isSelected ? 2.0 : 1.5;
    if (geom.walkLine.length >= 2) {
      final wp = Path()
        ..moveTo(_toPx(geom.walkLine.first).dx, _toPx(geom.walkLine.first).dy);
      for (final p in geom.walkLine.skip(1)) {
        final px = _toPx(p);
        wp.lineTo(px.dx, px.dy);
      }
      canvas.drawPath(wp, walkPaint);
      canvas.drawCircle(
        _toPx(geom.firstStepCenter),
        3.5,
        Paint()..color = walkPaint.color,
      );
      canvas.drawLine(_toPx(geom.arrowTip), _toPx(geom.arrowLeft), walkPaint);
      canvas.drawLine(_toPx(geom.arrowTip), _toPx(geom.arrowRight), walkPaint);
    }

    if (!isGhost) {
      _paintTag(
        canvas,
        _toPx(geom.labelCenter),
        '${stair.label} · ${stair.treadCount}p',
        isSelected ? const Color(0xFF0F766E) : const Color(0xFF475569),
      );
    }
  }

  void _drawOpening(
    Canvas canvas,
    OutwardWallFrame f,
    WallOpening op,
    bool highlighted, {
    bool isPortafinestra = false,
    bool isSegmentPreview = false,
    bool hasPlanBg = false,
  }) {
    final rawW = parseNumericMeasureM(op.widthM) ?? 0.8;
    final w = math.min(f.lengthM, math.max(0.05, rawW));
    final start = op.offsetM.clamp(0.0, math.max(0.0, f.lengthM - w)).toDouble();
    final end = start + w;
    final iA = Point2D(f.innerA.x + f.ux * start, f.innerA.y + f.uy * start);
    final iB = Point2D(f.innerA.x + f.ux * end, f.innerA.y + f.uy * end);
    final oA = f.outerPointAtM(start);
    final oB = f.outerPointAtM(end);

    final clearQuad = Path()
      ..moveTo(_toPx(iA).dx, _toPx(iA).dy)
      ..lineTo(_toPx(iB).dx, _toPx(iB).dy)
      ..lineTo(_toPx(oB).dx, _toPx(oB).dy)
      ..lineTo(_toPx(oA).dx, _toPx(oA).dy)
      ..close();
    final fillColor = isSegmentPreview
        ? const Color(0xFFF8FAFC)
        : Colors.white;
    canvas.drawPath(
      clearQuad,
      Paint()..color = hasPlanBg ? fillColor.withAlpha(110) : fillColor,
    );

    final baseColor = highlighted
        ? const Color(0xFFE30613)
        : (op.kind == OpeningKind.porta
            ? const Color(0xFFD97706)
            : (isPortafinestra
                ? const Color(0xFF0369A1)
                : const Color(0xFF0284C7)));
    final stroke = Paint()
      ..color = isSegmentPreview ? baseColor.withAlpha(200) : baseColor
      ..strokeWidth = highlighted ? 2.4 : 1.7;

    canvas.drawLine(_toPx(iA), _toPx(oA), stroke);
    canvas.drawLine(_toPx(iB), _toPx(oB), stroke);

    if (op.kind == OpeningKind.finestra || isPortafinestra) {
      canvas.drawLine(_toPx(iA), _toPx(iB), stroke);
      canvas.drawLine(_toPx(oA), _toPx(oB), stroke);
      final g1A = f.wallPointAtFraction(start, 0.42);
      final g1B = f.wallPointAtFraction(end, 0.42);
      final g2A = f.wallPointAtFraction(start, 0.58);
      final g2B = f.wallPointAtFraction(end, 0.58);
      canvas.drawLine(_toPx(g1A), _toPx(g1B), stroke);
      canvas.drawLine(_toPx(g2A), _toPx(g2B), stroke);
    }

    if (op.kind == OpeningKind.porta || isPortafinestra) {
      final swingColor = (highlighted
              ? const Color(0xFFE30613)
              : const Color(0xFFD97706))
          .withAlpha(isSegmentPreview ? 140 : 170);
      final leafPaint = Paint()
        ..color = isSegmentPreview
            ? const Color(0xFFD97706).withAlpha(190)
            : stroke.color
        ..strokeWidth = highlighted ? 2.4 : 1.7;
      final swingVec = op.swingSide == OpeningSwingSide.inward
          ? Point2D(f.inX, f.inY)
          : Point2D(f.outX, f.outY);
      final hinge = op.hingeSide == OpeningHingeSide.left
          ? (op.swingSide == OpeningSwingSide.inward ? iA : oA)
          : (op.swingSide == OpeningSwingSide.inward ? iB : oB);
      final latch = op.hingeSide == OpeningHingeSide.left
          ? (op.swingSide == OpeningSwingSide.inward ? iB : oB)
          : (op.swingSide == OpeningSwingSide.inward ? iA : oA);
      final tip = Point2D(hinge.x + swingVec.x * w, hinge.y + swingVec.y * w);
      final hPx = _toPx(hinge);
      final lPx = _toPx(latch);
      final tPx = _toPx(tip);
      canvas.drawLine(hPx, tPx, leafPaint);

      final rPx = w * tf.scale;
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
          ..color = swingColor
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1.4,
      );
    }
  }

  void _paintTag(Canvas canvas, Offset center, String text, Color bg) {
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
    canvas.drawRRect(
      RRect.fromRectAndRadius(
        Rect.fromCenter(
          center: center,
          width: tp.width + 10,
          height: tp.height + 4,
        ),
        const Radius.circular(6),
      ),
      Paint()..color = bg.withAlpha(220),
    );
    tp.paint(canvas, Offset(center.dx - tp.width / 2, center.dy - tp.height / 2));
  }

  @override
  bool shouldRepaint(covariant _ScaledPlanPainter oldDelegate) => true;
}
