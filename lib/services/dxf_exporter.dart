import 'dart:math' as math;
import '../models/survey_models.dart';
import 'internal_geometry.dart';

class _FloorLayerPalette {
  final int wallAci;
  final int openingsAci;
  final int textAci;

  const _FloorLayerPalette({
    required this.wallAci,
    required this.openingsAci,
    required this.textAci,
  });
}

const List<_FloorLayerPalette> _floorAciPalette = [
  _FloorLayerPalette(wallAci: 7, openingsAci: 1, textAci: 3),
  _FloorLayerPalette(wallAci: 5, openingsAci: 30, textAci: 4),
  _FloorLayerPalette(wallAci: 6, openingsAci: 2, textAci: 94),
  _FloorLayerPalette(wallAci: 140, openingsAci: 12, textAci: 42),
  _FloorLayerPalette(wallAci: 170, openingsAci: 22, textAci: 84),
];

class _PlacedRoomExportItem {
  final InternalRoom room;
  final SolvedRoomPolygon solved;
  final List<OutwardWallFrame> frames;
  final List<Point2D> innerVerts;
  final List<Point2D> outerCorners;
  final Point2D centroid;
  final List<({RoomStair stair, RoomStairGeometry geom})> stairGeoms;

  const _PlacedRoomExportItem({
    required this.room,
    required this.solved,
    required this.frames,
    required this.innerVerts,
    required this.outerCorners,
    required this.centroid,
    this.stairGeoms = const [],
  });
}

class _DxfCollector {
  final List<String> entities = [];
  double minX = double.infinity;
  double minY = double.infinity;
  double maxX = double.negativeInfinity;
  double maxY = double.negativeInfinity;

  void trackPoint(double x, double y) {
    if (!x.isFinite || !y.isFinite) return;
    if (x < minX) minX = x;
    if (y < minY) minY = y;
    if (x > maxX) maxX = x;
    if (y > maxY) maxY = y;
  }
}

String _fmtNum(double val) {
  if (!val.isFinite || val.abs() < 1e-7) return '0.0';
  return val.toStringAsFixed(4);
}

String _sanitizeDxfText(String rawText) {
  return rawText
      .replaceAll(RegExp(r'[\r\n\t]+'), ' ')
      .replaceAll('²', '2')
      .replaceAll('↔', '-')
      .replaceAll('·', '-')
      .replaceAll('°', ' deg')
      .replaceAll('à', "a'")
      .replaceAll('è', "e'")
      .replaceAll('é', "e'")
      .replaceAll('ì', "i'")
      .replaceAll('ò', "o'")
      .replaceAll('ù', "u'")
      .replaceAll('À', "A'")
      .replaceAll('È', "E'")
      .replaceAll('É', "E'")
      .replaceAll('Ì', "I'")
      .replaceAll('Ò', "O'")
      .replaceAll('Ù', "U'")
      .replaceAll(RegExp(r'[^\x20-\x7E]'), '')
      .trim();
}

double _normalizeDeg(double deg) {
  final m = ((deg % 360.0) + 360.0) % 360.0;
  return (m - 360.0).abs() < 1e-6 ? 0.0 : m;
}

double _makeReadableTextAngleDeg(double ux, double uy) {
  double deg = (math.atan2(uy, ux) * 180.0) / math.pi;
  if (deg > 90.0) deg -= 180.0;
  if (deg <= -90.0) deg += 180.0;
  return _normalizeDeg(deg);
}

Point2D _rotatePointWorld(
  Point2D pt,
  Point2D pivot,
  Point2D trans,
  double cosA,
  double sinA,
) {
  final rx = pt.x - pivot.x;
  final ry = pt.y - pivot.y;
  return Point2D(
    trans.x + rx * cosA - ry * sinA,
    trans.y + rx * sinA + ry * cosA,
  );
}

Point2D _rotateVecWorld(double vx, double vy, double cosA, double sinA) {
  return Point2D(vx * cosA - vy * sinA, vx * sinA + vy * cosA);
}

Point2D _worldToDxf(Point2D p, double shiftX, double shiftY) {
  return Point2D(p.x + shiftX, -p.y + shiftY);
}

List<Point2D> _dedupePts(List<Point2D> pts) {
  final out = <Point2D>[];
  for (final p in pts) {
    if (out.isEmpty ||
        math.sqrt(math.pow(p.x - out.last.x, 2) + math.pow(p.y - out.last.y, 2)) >
            1e-4) {
      out.add(p);
    }
  }
  if (out.length > 1) {
    final d = math.sqrt(
      math.pow(out.first.x - out.last.x, 2) +
          math.pow(out.first.y - out.last.y, 2),
    );
    if (d <= 1e-4) out.removeLast();
  }
  return out;
}

double _polygonArea(List<Point2D> pts) {
  if (pts.length < 3) return 0;
  double sum = 0;
  for (int i = 0; i < pts.length; i++) {
    final a = pts[i];
    final b = pts[(i + 1) % pts.length];
    sum += a.x * b.y - b.x * a.y;
  }
  return sum.abs() / 2.0;
}

List<({double startM, double endM})> _mergeOpeningIntervals(
  double wallLengthM,
  List<ResolvedWallOpening> openings,
) {
  if (wallLengthM <= 0.02 || openings.isEmpty) return [];
  final raw = <({double startM, double endM})>[];
  for (final op in openings) {
    final w = math.min(wallLengthM, math.max(0.05, op.widthM));
    final startM = op.offsetM.clamp(0.0, math.max(0.0, wallLengthM - w)).toDouble();
    final endM = math.min(wallLengthM, startM + w);
    if (endM - startM > 0.01) {
      raw.add((startM: startM, endM: endM));
    }
  }
  raw.sort((a, b) => a.startM.compareTo(b.startM));

  final merged = <({double startM, double endM})>[];
  for (final iv in raw) {
    if (merged.isNotEmpty && iv.startM <= merged.last.endM + 0.005) {
      final prev = merged.removeLast();
      merged.add((startM: prev.startM, endM: math.max(prev.endM, iv.endM)));
    } else {
      merged.add(iv);
    }
  }
  return merged;
}

List<List<Point2D>> _buildInterruptedWallPolylinesDxf(
  _PlacedRoomExportItem item,
  double shiftX,
  double shiftY,
) {
  final frames = item.frames;
  final n = frames.length;
  if (n < 3) return [];

  final wallIntervals = List.generate(
    n,
    (idx) => _mergeOpeningIntervals(
      frames[idx].lengthM,
      idx < item.room.walls.length
          ? resolveWallOpeningsForRender(item.room.walls[idx], frames[idx].lengthM)
          : const [],
    ),
  );
  final hasAnyOpening = wallIntervals.any((l) => l.isNotEmpty);

  if (!hasAnyOpening) {
    final innerLoop =
        _dedupePts(item.innerVerts.map((p) => _worldToDxf(p, shiftX, shiftY)).toList());
    final outerLoop =
        _dedupePts(item.outerCorners.map((p) => _worldToDxf(p, shiftX, shiftY)).toList());
    return [
      if (innerLoop.length >= 3) innerLoop,
      if (outerLoop.length >= 3) outerLoop,
    ];
  }

  final gaps = <({int wallIdx, double startM, double endM})>[];
  for (int wIdx = 0; wIdx < n; wIdx++) {
    for (final iv in wallIntervals[wIdx]) {
      gaps.add((wallIdx: wIdx, startM: iv.startM, endM: iv.endM));
    }
  }

  ({Point2D inner, Point2D outer}) pointAlong(OutwardWallFrame f, double d) {
    final inner = Point2D(f.innerA.x + f.ux * d, f.innerA.y + f.uy * d);
    final outer = f.outerPointAtM(d);
    return (inner: inner, outer: outer);
  }

  final masonryPolys = <List<Point2D>>[];
  for (int gIdx = 0; gIdx < gaps.length; gIdx++) {
    final currGap = gaps[gIdx];
    final nextGap = gaps[(gIdx + 1) % gaps.length];
    final fStart = frames[currGap.wallIdx];
    final fEnd = frames[nextGap.wallIdx];

    final startCut = pointAlong(fStart, currGap.endM);
    final endCut = pointAlong(fEnd, nextGap.startM);

    final innerChain = <Point2D>[startCut.inner];
    final outerChain = <Point2D>[startCut.outer];
    final wrapsSameWall =
        gIdx == gaps.length - 1 && currGap.wallIdx == nextGap.wallIdx;

    if (currGap.wallIdx == nextGap.wallIdx && !wrapsSameWall) {
      innerChain.add(endCut.inner);
      outerChain.add(endCut.outer);
    } else {
      final rem = (nextGap.wallIdx - currGap.wallIdx + n) % n;
      final steps = rem == 0 ? n : rem;
      for (int step = 0; step < steps; step++) {
        final wIdx = (currGap.wallIdx + step) % n;
        final cornerIdx = (wIdx + 1) % n;
        innerChain.add(frames[cornerIdx].innerA);
        outerChain.add(frames[cornerIdx].outerA);
      }
      innerChain.add(endCut.inner);
      outerChain.add(endCut.outer);
    }

    final combined = [...innerChain, ...outerChain.reversed];
    final dxfLoop =
        _dedupePts(combined.map((p) => _worldToDxf(p, shiftX, shiftY)).toList());
    if (dxfLoop.length >= 3 && _polygonArea(dxfLoop) > 1e-4) {
      masonryPolys.add(dxfLoop);
    }
  }
  return masonryPolys;
}

_PlacedRoomExportItem _buildRoomExportItem(
  InternalRoom room,
  RoomPlanPlacement placement,
) {
  final solved = solveRoomPolygon(room);
  final thickLists = extractRoomWallThicknesses(room);
  final framesLocal = computeOutwardEdgeFrames(
    solved.vertices,
    thickLists.startM,
    wallEndThicknessesM: thickLists.endM,
  );
  final n = solved.vertices.isEmpty ? 1 : solved.vertices.length;
  final pivot = Point2D(
    solved.vertices.fold<double>(0, (s, p) => s + p.x) / n,
    solved.vertices.fold<double>(0, (s, p) => s + p.y) / n,
  );
  final rad = (placement.rotationDeg * math.pi) / 180.0;
  final cosA = math.cos(rad);
  final sinA = math.sin(rad);
  final trans = Point2D(placement.xM, placement.yM);

  final innerVerts = solved.vertices
      .map((p) => _rotatePointWorld(p, pivot, trans, cosA, sinA))
      .toList();
  final frames = framesLocal.map((f) {
    final uRot = _rotateVecWorld(f.ux, f.uy, cosA, sinA);
    final outRot = _rotateVecWorld(f.outX, f.outY, cosA, sinA);
    return OutwardWallFrame(
      wallIndex: f.wallIndex,
      innerA: _rotatePointWorld(f.innerA, pivot, trans, cosA, sinA),
      innerB: _rotatePointWorld(f.innerB, pivot, trans, cosA, sinA),
      outerA: _rotatePointWorld(f.outerA, pivot, trans, cosA, sinA),
      outerB: _rotatePointWorld(f.outerB, pivot, trans, cosA, sinA),
      lengthM: f.lengthM,
      thicknessM: f.thicknessM,
      endThicknessM: f.endThicknessM,
      ux: uRot.x,
      uy: uRot.y,
      outX: outRot.x,
      outY: outRot.y,
      inX: -outRot.x,
      inY: -outRot.y,
    );
  }).toList();

  final stairGeoms = room.stairs
      .map((s) => (
            stair: s,
            geom: computeRoomStairGeometry(s).mapPoints(
              (p) => _rotatePointWorld(p, pivot, trans, cosA, sinA),
            ),
          ))
      .toList();

  return _PlacedRoomExportItem(
    room: room,
    solved: solved,
    frames: frames,
    innerVerts: innerVerts,
    outerCorners: frames.map((f) => f.outerA).toList(),
    centroid: trans,
    stairGeoms: stairGeoms,
  );
}

void _pushLwPolyline(
  _DxfCollector col,
  String layer,
  List<Point2D> pts,
) {
  final validPts =
      pts.where((p) => p.x.isFinite && p.y.isFinite).toList(growable: false);
  if (validPts.length < 2) return;
  final buf = <String>[
    '0',
    'POLYLINE',
    '8',
    layer,
    '66',
    '1',
    '70',
    '1',
    '10',
    '0.0',
    '20',
    '0.0',
    '30',
    '0.0',
  ];
  for (final p in validPts) {
    col.trackPoint(p.x, p.y);
    buf.addAll([
      '0',
      'VERTEX',
      '8',
      layer,
      '10',
      _fmtNum(p.x),
      '20',
      _fmtNum(p.y),
      '30',
      '0.0',
    ]);
  }
  buf.addAll(['0', 'SEQEND', '8', layer]);
  col.entities.add(buf.join('\r\n'));
}

void _pushLine(
  _DxfCollector col,
  String layer,
  Point2D a,
  Point2D b,
) {
  if (!a.x.isFinite || !a.y.isFinite || !b.x.isFinite || !b.y.isFinite) return;
  col.trackPoint(a.x, a.y);
  col.trackPoint(b.x, b.y);
  col.entities.add([
    '0',
    'LINE',
    '8',
    layer,
    '10',
    _fmtNum(a.x),
    '20',
    _fmtNum(a.y),
    '30',
    '0.0',
    '11',
    _fmtNum(b.x),
    '21',
    _fmtNum(b.y),
    '31',
    '0.0',
  ].join('\r\n'));
}

void _pushArc(
  _DxfCollector col,
  String layer,
  Point2D center,
  double radius,
  double startAngle,
  double endAngle,
) {
  if (!radius.isFinite || radius <= 1e-4) return;
  if (!center.x.isFinite || !center.y.isFinite) return;
  col.trackPoint(center.x - radius, center.y - radius);
  col.trackPoint(center.x + radius, center.y + radius);
  col.entities.add([
    '0',
    'ARC',
    '8',
    layer,
    '10',
    _fmtNum(center.x),
    '20',
    _fmtNum(center.y),
    '30',
    '0.0',
    '40',
    _fmtNum(radius),
    '50',
    _fmtNum(_normalizeDeg(startAngle)),
    '51',
    _fmtNum(_normalizeDeg(endAngle)),
  ].join('\r\n'));
}

void _pushText(
  _DxfCollector col,
  String layer,
  Point2D pos,
  String rawText,
  double heightM,
  double rotationDeg,
) {
  final clean = _sanitizeDxfText(rawText);
  if (clean.isEmpty || !pos.x.isFinite || !pos.y.isFinite) return;
  col.trackPoint(pos.x, pos.y);
  col.entities.add([
    '0',
    'TEXT',
    '8',
    layer,
    '10',
    _fmtNum(pos.x),
    '20',
    _fmtNum(pos.y),
    '30',
    '0.0',
    '40',
    _fmtNum(heightM),
    '1',
    clean,
    '50',
    _fmtNum(_normalizeDeg(rotationDeg)),
    '7',
    'STANDARD',
    '72',
    '1',
    '11',
    _fmtNum(pos.x),
    '21',
    _fmtNum(pos.y),
    '31',
    '0.0',
    '73',
    '2',
  ].join('\r\n'));
}

String buildBuildingDxfString(InternalSurveyData internalData) {
  final sortedFloors = [...internalData.floors]
    ..sort((a, b) => a.orderIndex.compareTo(b.orderIndex));
  if (sortedFloors.isEmpty) {
    sortedFloors.add(createEmptyFloor(0, 'Piano Terra'));
  }

  final validFloorIds = sortedFloors.map((f) => f.id).toSet();
  final hasPlaced = internalData.rooms.any((r) => r.planPlacement?.isPlaced == true);

  List<InternalRoom> roomsOnFloor(int floorIdx, InternalFloor fl) {
    return internalData.rooms.where((r) {
      if (r.floorId == fl.id) return true;
      // Recover legacy/orphaned rooms whose floorId does not match any floor
      if (floorIdx == 0 && !validFloorIds.contains(r.floorId)) return true;
      return false;
    }).toList();
  }

  final itemsByFloor =
      <({int floorIdx, String floorId, List<_PlacedRoomExportItem> items})>[];
  for (int floorIdx = 0; floorIdx < sortedFloors.length; floorIdx++) {
    final fl = sortedFloors[floorIdx];
    final flRooms = roomsOnFloor(floorIdx, fl);
    final items = <_PlacedRoomExportItem>[];

    if (hasPlaced) {
      for (final r in flRooms) {
        if (r.planPlacement?.isPlaced == true) {
          items.add(_buildRoomExportItem(r, r.planPlacement!));
        }
      }
    }

    if (items.isEmpty && flRooms.isNotEmpty) {
      double cursorX = 0.0;
      for (final r in flRooms) {
        final solved = solveRoomPolygon(r);
        double minRx = double.infinity;
        double maxRx = double.negativeInfinity;
        for (final v in solved.vertices) {
          if (v.x.isFinite && v.x < minRx) minRx = v.x;
          if (v.x.isFinite && v.x > maxRx) maxRx = v.x;
        }
        final spanW = (minRx.isFinite && maxRx.isFinite)
            ? math.max(2.0, maxRx - minRx)
            : 4.0;
        items.add(_buildRoomExportItem(
          r,
          RoomPlanPlacement(
            xM: cursorX + spanW / 2.0,
            yM: floorIdx * 8.0,
            rotationDeg: 0.0,
            isPlaced: true,
          ),
        ));
        cursorX += spanW + 1.5;
      }
    }

    if (items.isNotEmpty ||
        internalData.quotes.any((q) => q.floorId == fl.id)) {
      itemsByFloor.add((floorIdx: floorIdx, floorId: fl.id, items: items));
    }
  }

  double rawMinX = double.infinity;
  double rawMinY = double.infinity;
  for (final group in itemsByFloor) {
    for (final item in group.items) {
      for (final p in [...item.innerVerts, ...item.outerCorners]) {
        final dp = _worldToDxf(p, 0, 0);
        if (dp.x.isFinite && dp.x < rawMinX) rawMinX = dp.x;
        if (dp.y.isFinite && dp.y < rawMinY) rawMinY = dp.y;
      }
    }
    for (final q in internalData.quotes) {
      if (q.floorId != group.floorId) continue;
      for (final p in [Point2D(q.x1M, q.y1M), Point2D(q.x2M, q.y2M)]) {
        final dp = _worldToDxf(p, 0, 0);
        if (dp.x.isFinite && dp.x < rawMinX) rawMinX = dp.x;
        if (dp.y.isFinite && dp.y < rawMinY) rawMinY = dp.y;
      }
    }
  }
  final shiftX = rawMinX.isFinite ? -rawMinX + 1.0 : 0.0;
  final shiftY = rawMinY.isFinite ? -rawMinY + 1.0 : 0.0;

  final col = _DxfCollector();
  final layerDefs = <({String name, int aci})>[];

  for (final group in itemsByFloor) {
    final palette = _floorAciPalette[group.floorIdx % _floorAciPalette.length];
    final prefix = 'P${group.floorIdx}';
    final wallLayer = '${prefix}_MURI';
    final openingsLayer = '${prefix}_PORTE_FINESTRE';
    final stairsLayer = '${prefix}_SCALE';
    final textLayer = '${prefix}_TESTI_QUOTE';

    layerDefs.addAll([
      (name: wallLayer, aci: palette.wallAci),
      (name: openingsLayer, aci: palette.openingsAci),
      (name: stairsLayer, aci: 4),
      (name: textLayer, aci: palette.textAci),
    ]);

    for (final item in group.items) {
      final loops = _buildInterruptedWallPolylinesDxf(item, shiftX, shiftY);
      for (final loop in loops) {
        _pushLwPolyline(col, wallLayer, loop);
      }

      for (int wIdx = 0; wIdx < item.frames.length; wIdx++) {
        final f = item.frames[wIdx];
        if (wIdx >= item.room.walls.length) continue;
        final wall = item.room.walls[wIdx];
        final wallAngleDxf = _makeReadableTextAngleDeg(f.ux, -f.uy);
        final wallMidDxf = _worldToDxf(
          Point2D(
            (f.innerA.x + f.innerB.x) / 2.0 + f.inX * 0.18,
            (f.innerA.y + f.innerB.y) / 2.0 + f.inY * 0.18,
          ),
          shiftX,
          shiftY,
        );
        _pushText(
          col,
          textLayer,
          wallMidDxf,
          '${wall.code}: ${f.lengthM.toStringAsFixed(2)} m',
          0.11,
          wallAngleDxf,
        );

        for (final op in resolveWallOpeningsForRender(wall, f.lengthM)) {
          final w = op.widthM;
          final start = op.offsetM;
          final end = start + w;

          final iStartW = Point2D(f.innerA.x + f.ux * start, f.innerA.y + f.uy * start);
          final iEndW = Point2D(f.innerA.x + f.ux * end, f.innerA.y + f.uy * end);
          final oStartW = f.outerPointAtM(start);
          final oEndW = f.outerPointAtM(end);

          final iStart = _worldToDxf(iStartW, shiftX, shiftY);
          final iEnd = _worldToDxf(iEndW, shiftX, shiftY);
          final oStart = _worldToDxf(oStartW, shiftX, shiftY);
          final oEnd = _worldToDxf(oEndW, shiftX, shiftY);

          _pushLine(col, openingsLayer, iStart, oStart);
          _pushLine(col, openingsLayer, iEnd, oEnd);

          if (op.kind == OpeningKind.finestra || op.isPortafinestra) {
            _pushLine(col, openingsLayer, iStart, iEnd);
            _pushLine(col, openingsLayer, oStart, oEnd);

            _pushLine(
              col,
              openingsLayer,
              _worldToDxf(
                f.wallPointAtFraction(start, 0.42),
                shiftX,
                shiftY,
              ),
              _worldToDxf(
                f.wallPointAtFraction(end, 0.42),
                shiftX,
                shiftY,
              ),
            );
            _pushLine(
              col,
              openingsLayer,
              _worldToDxf(
                f.wallPointAtFraction(start, 0.58),
                shiftX,
                shiftY,
              ),
              _worldToDxf(
                f.wallPointAtFraction(end, 0.58),
                shiftX,
                shiftY,
              ),
            );
          }

          if (op.kind == OpeningKind.porta || op.isPortafinestra) {
            final swingVec = op.swingSide == OpeningSwingSide.inward
                ? Point2D(f.inX, f.inY)
                : Point2D(f.outX, f.outY);
            final hingeW = op.hingeSide == OpeningHingeSide.left
                ? (op.swingSide == OpeningSwingSide.inward ? iStartW : oStartW)
                : (op.swingSide == OpeningSwingSide.inward ? iEndW : oEndW);
            final latchW = op.hingeSide == OpeningHingeSide.left
                ? (op.swingSide == OpeningSwingSide.inward ? iEndW : oEndW)
                : (op.swingSide == OpeningSwingSide.inward ? iStartW : oStartW);
            final openTipW = Point2D(
              hingeW.x + swingVec.x * w,
              hingeW.y + swingVec.y * w,
            );

            final hingeDxf = _worldToDxf(hingeW, shiftX, shiftY);
            final latchDxf = _worldToDxf(latchW, shiftX, shiftY);
            final openTipDxf = _worldToDxf(openTipW, shiftX, shiftY);

            _pushLine(col, openingsLayer, hingeDxf, openTipDxf);

            final angLatch =
                (math.atan2(latchDxf.y - hingeDxf.y, latchDxf.x - hingeDxf.x) * 180.0) /
                    math.pi;
            final angTip =
                (math.atan2(openTipDxf.y - hingeDxf.y, openTipDxf.x - hingeDxf.x) * 180.0) /
                    math.pi;
            final crossDxf =
                (latchDxf.x - hingeDxf.x) * (openTipDxf.y - hingeDxf.y) -
                    (latchDxf.y - hingeDxf.y) * (openTipDxf.x - hingeDxf.x);
            final arcStart = crossDxf >= 0 ? angLatch : angTip;
            final arcEnd = crossDxf >= 0 ? angTip : angLatch;
            _pushArc(col, openingsLayer, hingeDxf, w, arcStart, arcEnd);
          }

          final hVal = parseNumericMeasureM(op.heightM);
          final hpVal = op.kind == OpeningKind.porta
              ? null
              : parseNumericMeasureM(op.sillHeightM);
          final hStr = hVal?.toStringAsFixed(2) ??
              (op.kind == OpeningKind.porta ? '2.10' : '1.40');
          final hpStr =
              (hpVal != null && hpVal > 0) ? ' Hp ${hpVal.toStringAsFixed(2)}' : '';
          final tAtMid = f.thicknessAtM(start + w / 2.0);
          final opTextDxf = _worldToDxf(
            Point2D(
              f.innerA.x + f.ux * (start + w / 2.0) + f.outX * (tAtMid + 0.18),
              f.innerA.y + f.uy * (start + w / 2.0) + f.outY * (tAtMid + 0.18),
            ),
            shiftX,
            shiftY,
          );
          _pushText(
            col,
            textLayer,
            opTextDxf,
            '${w.toStringAsFixed(2)}/$hStr$hpStr',
            0.10,
            wallAngleDxf,
          );
        }
      }

      final centerDxf = _worldToDxf(item.centroid, shiftX, shiftY);
      _pushText(
        col,
        textLayer,
        Point2D(centerDxf.x, centerDxf.y + 0.13),
        item.room.name,
        0.18,
        0.0,
      );
      _pushText(
        col,
        textLayer,
        Point2D(centerDxf.x, centerDxf.y - 0.13),
        '${item.solved.areaSqm.toStringAsFixed(2)} mq',
        0.14,
        0.0,
      );

      for (final sg in item.stairGeoms) {
        final g = sg.geom;
        if (g.outerPolygon.length >= 3) {
          final polyDxf = g.outerPolygon
              .map((p) => _worldToDxf(p, shiftX, shiftY))
              .toList();
          _pushLwPolyline(col, stairsLayer, polyDxf);
        }
        for (final seg in g.treadLines) {
          _pushLine(
            col,
            stairsLayer,
            _worldToDxf(seg.$1, shiftX, shiftY),
            _worldToDxf(seg.$2, shiftX, shiftY),
          );
        }
        if (g.walkLine.length >= 2) {
          for (int k = 0; k < g.walkLine.length - 1; k++) {
            _pushLine(
              col,
              stairsLayer,
              _worldToDxf(g.walkLine[k], shiftX, shiftY),
              _worldToDxf(g.walkLine[k + 1], shiftX, shiftY),
            );
          }
          final tipDxf = _worldToDxf(g.arrowTip, shiftX, shiftY);
          _pushLine(col, stairsLayer, tipDxf,
              _worldToDxf(g.arrowLeft, shiftX, shiftY));
          _pushLine(col, stairsLayer, tipDxf,
              _worldToDxf(g.arrowRight, shiftX, shiftY));
        }
        final stLabelDxf = _worldToDxf(g.labelCenter, shiftX, shiftY);
        _pushText(
          col,
          textLayer,
          stLabelDxf,
          '${sg.stair.label} ${sg.stair.treadCount}p',
          0.10,
          0.0,
        );
      }
    }

    // Export custom floor plan quotes (dimensions) for this floor
    final floorQuotes =
        internalData.quotes.where((q) => q.floorId == group.floorId).toList();
    for (final q in floorQuotes) {
      final p1 = _worldToDxf(Point2D(q.x1M, q.y1M), shiftX, shiftY);
      final p2 = _worldToDxf(Point2D(q.x2M, q.y2M), shiftX, shiftY);
      final dx = p2.x - p1.x;
      final dy = p2.y - p1.y;
      final len = math.sqrt(dx * dx + dy * dy);
      if (len < 0.02) continue;
      final ux = dx / len;
      final uy = dy / len;
      final nx = -uy;
      final ny = ux;
      _pushLine(col, textLayer, p1, p2);
      const tick = 0.08;
      _pushLine(
        col,
        textLayer,
        Point2D(p1.x - nx * tick, p1.y - ny * tick),
        Point2D(p1.x + nx * tick, p1.y + ny * tick),
      );
      _pushLine(
        col,
        textLayer,
        Point2D(p2.x - nx * tick, p2.y - ny * tick),
        Point2D(p2.x + nx * tick, p2.y + ny * tick),
      );
      final tx = (ux + nx) * 0.055;
      final ty = (uy + ny) * 0.055;
      _pushLine(
        col,
        textLayer,
        Point2D(p1.x - tx, p1.y - ty),
        Point2D(p1.x + tx, p1.y + ty),
      );
      _pushLine(
        col,
        textLayer,
        Point2D(p2.x - tx, p2.y - ty),
        Point2D(p2.x + tx, p2.y + ty),
      );
      final angDeg = _makeReadableTextAngleDeg(ux, uy);
      final mid = Point2D(
        (p1.x + p2.x) / 2.0 + nx * 0.14,
        (p1.y + p2.y) / 2.0 + ny * 0.14,
      );
      _pushText(col, textLayer, mid, q.displayText, 0.13, angDeg);
    }
  }

  final extMinX = col.minX.isFinite ? col.minX : 0.0;
  final extMinY = col.minY.isFinite ? col.minY : 0.0;
  final extMaxX = col.maxX.isFinite ? col.maxX : 10.0;
  final extMaxY = col.maxY.isFinite ? col.maxY : 10.0;
  final viewCx = (extMinX + extMaxX) / 2.0;
  final viewCy = (extMinY + extMaxY) / 2.0;
  final viewH = math.max(
    5.0,
    math.max((extMaxY - extMinY) * 1.25, (extMaxX - extMinX) * 0.8),
  );

  // Deduplicate layer names to satisfy strict CAD readers
  final seenLayers = <String>{'0'};
  final layerEntries = <String>[
    [
      '0', 'LAYER',
      '2', '0', '70', '0', '62', '7', '6', 'CONTINUOUS',
    ].join('\r\n'),
  ];
  for (final def in layerDefs) {
    if (!seenLayers.add(def.name)) continue;
    layerEntries.add([
      '0', 'LAYER',
      '2', def.name, '70', '0', '62', '${def.aci}', '6', 'CONTINUOUS',
    ].join('\r\n'));
  }

  // DXF R12 (AC1009) opens cleanly in AutoCAD, LibreCAD, QCAD, FreeCAD, Autodesk Viewer, and mobile CAD apps
  final header = [
    '0', 'SECTION', '2', 'HEADER',
    '9', '\$ACADVER', '1', 'AC1009',
    '9', '\$INSBASE', '10', '0.0', '20', '0.0', '30', '0.0',
    '9', '\$EXTMIN', '10', _fmtNum(extMinX), '20', _fmtNum(extMinY), '30', '0.0',
    '9', '\$EXTMAX', '10', _fmtNum(extMaxX), '20', _fmtNum(extMaxY), '30', '0.0',
    '9', '\$LIMMIN', '10', _fmtNum(extMinX), '20', _fmtNum(extMinY),
    '9', '\$LIMMAX', '10', _fmtNum(extMaxX), '20', _fmtNum(extMaxY),
    '9', '\$LUNITS', '70', '2',
    '9', '\$LUPREC', '70', '3',
    '9', '\$CLAYER', '8', '0',
    '9', '\$TEXTSTYLE', '7', 'STANDARD',
    '9', '\$TILEMODE', '70', '1',
    '0', 'ENDSEC',
  ].join('\r\n');

  final tables = [
    '0', 'SECTION', '2', 'TABLES',
    '0', 'TABLE', '2', 'VPORT', '70', '1',
    '0', 'VPORT',
    '2', '*ACTIVE', '70', '0',
    '10', '0.0', '20', '0.0',
    '11', '1.0', '21', '1.0',
    '12', _fmtNum(viewCx), '22', _fmtNum(viewCy),
    '40', _fmtNum(viewH), '41', '1.5',
    '0', 'ENDTAB',
    '0', 'TABLE', '2', 'LTYPE', '70', '1',
    '0', 'LTYPE', '2', 'CONTINUOUS', '70', '0', '3', 'Solid line', '72', '65', '73', '0', '40', '0.0',
    '0', 'ENDTAB',
    '0', 'TABLE', '2', 'LAYER', '70', '${layerEntries.length}',
    ...layerEntries,
    '0', 'ENDTAB',
    '0', 'TABLE', '2', 'STYLE', '70', '1',
    '0', 'STYLE', '2', 'STANDARD', '70', '0', '40', '0.0', '41', '1.0', '50', '0.0', '71', '0', '42', '0.18', '3', 'txt', '4', '',
    '0', 'ENDTAB',
    '0', 'ENDSEC',
  ].join('\r\n');

  const blocks = '0\r\nSECTION\r\n2\r\nBLOCKS\r\n0\r\nENDSEC';

  final entities = [
    '0', 'SECTION', '2', 'ENTITIES',
    ...col.entities,
    '0', 'ENDSEC',
  ].join('\r\n');

  return '$header\r\n$tables\r\n$blocks\r\n$entities\r\n0\r\nEOF\r\n';
}
