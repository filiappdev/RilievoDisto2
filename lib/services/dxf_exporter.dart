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

  const _PlacedRoomExportItem({
    required this.room,
    required this.solved,
    required this.frames,
    required this.innerVerts,
    required this.outerCorners,
    required this.centroid,
  });
}

class _DxfCollector {
  final List<String> entities = [];
  int _nextHandle = 0x100;
  double minX = double.infinity;
  double minY = double.infinity;
  double maxX = double.negativeInfinity;
  double maxY = double.negativeInfinity;

  String allocHandle() {
    final h = _nextHandle.toRadixString(16).toUpperCase();
    _nextHandle += 1;
    return h;
  }

  void trackPoint(double x, double y) {
    if (x < minX) minX = x;
    if (y < minY) minY = y;
    if (x > maxX) maxX = x;
    if (y > maxY) maxY = y;
  }
}

String _fmtNum(double val) => (val.abs() < 1e-7 ? 0.0 : val).toStringAsFixed(4);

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
  List<WallOpening> openings,
) {
  if (wallLengthM <= 0.02 || openings.isEmpty) return [];
  final raw = <({double startM, double endM})>[];
  for (final op in openings) {
    final w = math.min(
      wallLengthM,
      math.max(0.2, parseNumericMeasureM(op.widthM) ?? 0.8),
    );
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
      item.room.walls[idx].openings,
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
    final outer = Point2D(
      inner.x + f.outX * f.thicknessM,
      inner.y + f.outY * f.thicknessM,
    );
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
  final thicknesses = room.walls
      .map((w) => parseNumericMeasureM(w.thicknessM) ?? double.parse(defaultWallThicknessM))
      .toList();
  final framesLocal = computeOutwardEdgeFrames(solved.vertices, thicknesses);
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
      ux: uRot.x,
      uy: uRot.y,
      outX: outRot.x,
      outY: outRot.y,
      inX: -outRot.x,
      inY: -outRot.y,
    );
  }).toList();

  return _PlacedRoomExportItem(
    room: room,
    solved: solved,
    frames: frames,
    innerVerts: innerVerts,
    outerCorners: frames.map((f) => f.outerA).toList(),
    centroid: trans,
  );
}

void _pushLwPolyline(
  _DxfCollector col,
  String layer,
  List<Point2D> pts,
  String modelHandle,
) {
  if (pts.length < 2) return;
  final buf = [
    '0',
    'LWPOLYLINE',
    '5',
    col.allocHandle(),
    '330',
    modelHandle,
    '100',
    'AcDbEntity',
    '8',
    layer,
    '100',
    'AcDbPolyline',
    '90',
    '${pts.length}',
    '70',
    '1',
    '43',
    '0.0',
  ];
  for (final p in pts) {
    col.trackPoint(p.x, p.y);
    buf.addAll(['10', _fmtNum(p.x), '20', _fmtNum(p.y)]);
  }
  col.entities.add(buf.join('\r\n'));
}

void _pushLine(
  _DxfCollector col,
  String layer,
  Point2D a,
  Point2D b,
  String modelHandle,
) {
  col.trackPoint(a.x, a.y);
  col.trackPoint(b.x, b.y);
  col.entities.add([
    '0',
    'LINE',
    '5',
    col.allocHandle(),
    '330',
    modelHandle,
    '100',
    'AcDbEntity',
    '8',
    layer,
    '100',
    'AcDbLine',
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
  String modelHandle,
) {
  if (radius <= 1e-4) return;
  col.trackPoint(center.x - radius, center.y - radius);
  col.trackPoint(center.x + radius, center.y + radius);
  col.entities.add([
    '0',
    'ARC',
    '5',
    col.allocHandle(),
    '330',
    modelHandle,
    '100',
    'AcDbEntity',
    '8',
    layer,
    '100',
    'AcDbCircle',
    '10',
    _fmtNum(center.x),
    '20',
    _fmtNum(center.y),
    '30',
    '0.0',
    '40',
    _fmtNum(radius),
    '100',
    'AcDbArc',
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
  String modelHandle,
) {
  final clean = rawText
      .replaceAll(RegExp(r'[\r\n\t]+'), ' ')
      .replaceAll('²', '2')
      .trim();
  if (clean.isEmpty) return;
  col.trackPoint(pos.x, pos.y);
  col.entities.add([
    '0',
    'TEXT',
    '5',
    col.allocHandle(),
    '330',
    modelHandle,
    '100',
    'AcDbEntity',
    '8',
    layer,
    '100',
    'AcDbText',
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
    '100',
    'AcDbText',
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

  final hasPlaced = internalData.rooms.any((r) => r.planPlacement?.isPlaced == true);

  final itemsByFloor =
      <({int floorIdx, String floorId, List<_PlacedRoomExportItem> items})>[];
  for (int floorIdx = 0; floorIdx < sortedFloors.length; floorIdx++) {
    final fl = sortedFloors[floorIdx];
    final flRooms = internalData.rooms.where((r) => r.floorId == fl.id).toList();
    final items = <_PlacedRoomExportItem>[];

    if (hasPlaced) {
      for (final r in flRooms) {
        if (r.planPlacement?.isPlaced == true) {
          items.add(_buildRoomExportItem(r, r.planPlacement!));
        }
      }
    } else {
      double cursorX = 0.0;
      for (final r in flRooms) {
        final solved = solveRoomPolygon(r);
        double minRx = double.infinity;
        double maxRx = double.negativeInfinity;
        for (final v in solved.vertices) {
          if (v.x < minRx) minRx = v.x;
          if (v.x > maxRx) maxRx = v.x;
        }
        final spanW = math.max(2.0, maxRx - minRx);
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
        if (dp.x < rawMinX) rawMinX = dp.x;
        if (dp.y < rawMinY) rawMinY = dp.y;
      }
    }
    for (final q in internalData.quotes) {
      if (q.floorId != group.floorId) continue;
      for (final p in [Point2D(q.x1M, q.y1M), Point2D(q.x2M, q.y2M)]) {
        final dp = _worldToDxf(p, 0, 0);
        if (dp.x < rawMinX) rawMinX = dp.x;
        if (dp.y < rawMinY) rawMinY = dp.y;
      }
    }
  }
  final shiftX = rawMinX.isFinite ? -rawMinX + 1.0 : 0.0;
  final shiftY = rawMinY.isFinite ? -rawMinY + 1.0 : 0.0;

  const modelSpaceHandle = '1F';
  const paperSpaceHandle = '1B';
  final col = _DxfCollector();
  final layerDefs = <({String name, int aci})>[];

  for (final group in itemsByFloor) {
    final palette = _floorAciPalette[group.floorIdx % _floorAciPalette.length];
    final prefix = 'P${group.floorIdx}';
    final wallLayer = '${prefix}_MURI';
    final openingsLayer = '${prefix}_PORTE_FINESTRE';
    final textLayer = '${prefix}_TESTI_QUOTE';

    layerDefs.addAll([
      (name: wallLayer, aci: palette.wallAci),
      (name: openingsLayer, aci: palette.openingsAci),
      (name: textLayer, aci: palette.textAci),
    ]);

    for (final item in group.items) {
      final loops = _buildInterruptedWallPolylinesDxf(item, shiftX, shiftY);
      for (final loop in loops) {
        _pushLwPolyline(col, wallLayer, loop, modelSpaceHandle);
      }

      for (int wIdx = 0; wIdx < item.frames.length; wIdx++) {
        final f = item.frames[wIdx];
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
          modelSpaceHandle,
        );

        for (final op in wall.openings) {
          final t = f.thicknessM;
          final w = math.min(
            f.lengthM,
            math.max(0.2, parseNumericMeasureM(op.widthM) ?? 0.8),
          );
          final start = op.offsetM.clamp(0.0, math.max(0.0, f.lengthM - w)).toDouble();
          final end = start + w;

          final iStartW = Point2D(f.innerA.x + f.ux * start, f.innerA.y + f.uy * start);
          final iEndW = Point2D(f.innerA.x + f.ux * end, f.innerA.y + f.uy * end);
          final oStartW = Point2D(iStartW.x + f.outX * t, iStartW.y + f.outY * t);
          final oEndW = Point2D(iEndW.x + f.outX * t, iEndW.y + f.outY * t);

          final iStart = _worldToDxf(iStartW, shiftX, shiftY);
          final iEnd = _worldToDxf(iEndW, shiftX, shiftY);
          final oStart = _worldToDxf(oStartW, shiftX, shiftY);
          final oEnd = _worldToDxf(oEndW, shiftX, shiftY);

          if (op.kind == OpeningKind.finestra) {
            _pushLine(col, openingsLayer, iStart, oStart, modelSpaceHandle);
            _pushLine(col, openingsLayer, iEnd, oEnd, modelSpaceHandle);
            _pushLine(col, openingsLayer, iStart, iEnd, modelSpaceHandle);
            _pushLine(col, openingsLayer, oStart, oEnd, modelSpaceHandle);

            _pushLine(
              col,
              openingsLayer,
              _worldToDxf(
                Point2D(iStartW.x + f.outX * (t * 0.42), iStartW.y + f.outY * (t * 0.42)),
                shiftX,
                shiftY,
              ),
              _worldToDxf(
                Point2D(iEndW.x + f.outX * (t * 0.42), iEndW.y + f.outY * (t * 0.42)),
                shiftX,
                shiftY,
              ),
              modelSpaceHandle,
            );
            _pushLine(
              col,
              openingsLayer,
              _worldToDxf(
                Point2D(iStartW.x + f.outX * (t * 0.58), iStartW.y + f.outY * (t * 0.58)),
                shiftX,
                shiftY,
              ),
              _worldToDxf(
                Point2D(iEndW.x + f.outX * (t * 0.58), iEndW.y + f.outY * (t * 0.58)),
                shiftX,
                shiftY,
              ),
              modelSpaceHandle,
            );
          } else {
            _pushLine(col, openingsLayer, iStart, oStart, modelSpaceHandle);
            _pushLine(col, openingsLayer, iEnd, oEnd, modelSpaceHandle);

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

            _pushLine(col, openingsLayer, hingeDxf, openTipDxf, modelSpaceHandle);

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
            _pushArc(
              col,
              openingsLayer,
              hingeDxf,
              w,
              arcStart,
              arcEnd,
              modelSpaceHandle,
            );
          }

          final hVal = parseNumericMeasureM(op.heightM);
          final hpVal = op.kind == OpeningKind.porta
              ? null
              : parseNumericMeasureM(op.sillHeightM);
          final hStr = hVal?.toStringAsFixed(2) ??
              (op.kind == OpeningKind.porta ? '2.10' : '1.40');
          final hpStr =
              (hpVal != null && hpVal > 0) ? ' Hp ${hpVal.toStringAsFixed(2)}' : '';
          final opTextDxf = _worldToDxf(
            Point2D(
              f.innerA.x + f.ux * (start + w / 2.0) + f.outX * (t + 0.18),
              f.innerA.y + f.uy * (start + w / 2.0) + f.outY * (t + 0.18),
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
            modelSpaceHandle,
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
        modelSpaceHandle,
      );
      _pushText(
        col,
        textLayer,
        Point2D(centerDxf.x, centerDxf.y - 0.13),
        '${item.solved.areaSqm.toStringAsFixed(2)} mq',
        0.14,
        0.0,
        modelSpaceHandle,
      );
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
      _pushLine(col, textLayer, p1, p2, modelSpaceHandle);
      const tick = 0.08;
      _pushLine(
        col,
        textLayer,
        Point2D(p1.x - nx * tick, p1.y - ny * tick),
        Point2D(p1.x + nx * tick, p1.y + ny * tick),
        modelSpaceHandle,
      );
      _pushLine(
        col,
        textLayer,
        Point2D(p2.x - nx * tick, p2.y - ny * tick),
        Point2D(p2.x + nx * tick, p2.y + ny * tick),
        modelSpaceHandle,
      );
      // 45-degree architectural ticks
      final tx = (ux + nx) * 0.055;
      final ty = (uy + ny) * 0.055;
      _pushLine(
        col,
        textLayer,
        Point2D(p1.x - tx, p1.y - ty),
        Point2D(p1.x + tx, p1.y + ty),
        modelSpaceHandle,
      );
      _pushLine(
        col,
        textLayer,
        Point2D(p2.x - tx, p2.y - ty),
        Point2D(p2.x + tx, p2.y + ty),
        modelSpaceHandle,
      );
      final angDeg = _makeReadableTextAngleDeg(ux, uy);
      final mid = Point2D(
        (p1.x + p2.x) / 2.0 + nx * 0.14,
        (p1.y + p2.y) / 2.0 + ny * 0.14,
      );
      _pushText(
        col,
        textLayer,
        mid,
        q.displayText,
        0.13,
        angDeg,
        modelSpaceHandle,
      );
    }
  }

  final extMinX = col.minX.isFinite ? col.minX : 0.0;
  final extMinY = col.minY.isFinite ? col.minY : 0.0;
  final extMaxX = col.maxX.isFinite ? col.maxX : 10.0;
  final extMaxY = col.maxY.isFinite ? col.maxY : 10.0;
  final viewCx = (extMinX + extMaxX) / 2.0;
  final viewCy = (extMinY + extMaxY) / 2.0;
  final viewH = math.max(5.0, math.max((extMaxY - extMinY) * 1.25, (extMaxX - extMinX) * 0.8));

  final layerEntries = <String>[
    [
      '0', 'LAYER', '5', '10', '330', '2',
      '100', 'AcDbSymbolTableRecord', '100', 'AcDbLayerTableRecord',
      '2', '0', '70', '0', '62', '7', '6', 'CONTINUOUS',
    ].join('\r\n'),
  ];
  for (final def in layerDefs) {
    layerEntries.add([
      '0', 'LAYER', '5', col.allocHandle(), '330', '2',
      '100', 'AcDbSymbolTableRecord', '100', 'AcDbLayerTableRecord',
      '2', def.name, '70', '0', '62', '${def.aci}', '6', 'CONTINUOUS',
    ].join('\r\n'));
  }

  final handSeedHex = col.allocHandle();

  final header = [
    '0', 'SECTION', '2', 'HEADER',
    '9', '\$ACADVER', '1', 'AC1015',
    '9', '\$HANDSEED', '5', handSeedHex,
    '9', '\$INSBASE', '10', '0.0', '20', '0.0', '30', '0.0',
    '9', '\$EXTMIN', '10', _fmtNum(extMinX), '20', _fmtNum(extMinY), '30', '0.0',
    '9', '\$EXTMAX', '10', _fmtNum(extMaxX), '20', _fmtNum(extMaxY), '30', '0.0',
    '9', '\$INSUNITS', '70', '6',
    '9', '\$MEASUREMENT', '70', '1',
    '9', '\$LUNITS', '70', '2',
    '9', '\$LUPREC', '70', '3',
    '0', 'ENDSEC',
  ].join('\r\n');

  final tables = [
    '0', 'SECTION', '2', 'TABLES',
    '0', 'TABLE', '2', 'VPORT', '5', '8', '330', '0', '100', 'AcDbSymbolTable', '70', '1',
    '0', 'VPORT', '5', '30', '330', '8', '100', 'AcDbSymbolTableRecord', '100', 'AcDbViewportTableRecord',
    '2', '*ACTIVE', '70', '0', '10', '0.0', '20', '0.0', '11', '1.0', '21', '1.0',
    '12', _fmtNum(viewCx), '22', _fmtNum(viewCy), '40', _fmtNum(viewH), '41', '1.5',
    '0', 'ENDTAB',
    '0', 'TABLE', '2', 'LTYPE', '5', '5', '330', '0', '100', 'AcDbSymbolTable', '70', '3',
    '0', 'LTYPE', '5', '14', '330', '5', '100', 'AcDbSymbolTableRecord', '100', 'AcDbLinetypeTableRecord', '2', 'BYBLOCK', '70', '0', '3', '', '72', '65', '73', '0', '40', '0.0',
    '0', 'LTYPE', '5', '15', '330', '5', '100', 'AcDbSymbolTableRecord', '100', 'AcDbLinetypeTableRecord', '2', 'BYLAYER', '70', '0', '3', '', '72', '65', '73', '0', '40', '0.0',
    '0', 'LTYPE', '5', '16', '330', '5', '100', 'AcDbSymbolTableRecord', '100', 'AcDbLinetypeTableRecord', '2', 'CONTINUOUS', '70', '0', '3', 'Solid', '72', '65', '73', '0', '40', '0.0',
    '0', 'ENDTAB',
    '0', 'TABLE', '2', 'LAYER', '5', '2', '330', '0', '100', 'AcDbSymbolTable', '70', '${layerEntries.length}',
    ...layerEntries,
    '0', 'ENDTAB',
    '0', 'TABLE', '2', 'STYLE', '5', '3', '330', '0', '100', 'AcDbSymbolTable', '70', '1',
    '0', 'STYLE', '5', '11', '330', '3', '100', 'AcDbSymbolTableRecord', '100', 'AcDbTextStyleTableRecord', '2', 'STANDARD', '70', '0', '40', '0.0', '41', '1.0', '50', '0.0', '71', '0', '42', '0.18', '3', 'txt', '4', '',
    '0', 'ENDTAB',
    '0', 'TABLE', '2', 'APPID', '5', '9', '330', '0', '100', 'AcDbSymbolTable', '70', '1',
    '0', 'APPID', '5', '12', '330', '9', '100', 'AcDbSymbolTableRecord', '100', 'AcDbRegAppTableRecord', '2', 'ACAD', '70', '0',
    '0', 'ENDTAB',
    '0', 'TABLE', '2', 'BLOCK_RECORD', '5', '1', '330', '0', '100', 'AcDbSymbolTable', '70', '2',
    '0', 'BLOCK_RECORD', '5', modelSpaceHandle, '330', '1', '100', 'AcDbSymbolTableRecord', '100', 'AcDbBlockTableRecord', '2', '*Model_Space',
    '0', 'BLOCK_RECORD', '5', paperSpaceHandle, '330', '1', '100', 'AcDbSymbolTableRecord', '100', 'AcDbBlockTableRecord', '2', '*Paper_Space',
    '0', 'ENDTAB',
    '0', 'ENDSEC',
  ].join('\r\n');

  final blocks = [
    '0', 'SECTION', '2', 'BLOCKS',
    '0', 'BLOCK', '5', '20', '330', modelSpaceHandle, '100', 'AcDbEntity', '8', '0', '100', 'AcDbBlockBegin', '2', '*Model_Space', '70', '0', '10', '0.0', '20', '0.0', '30', '0.0', '3', '*Model_Space', '1', '',
    '0', 'ENDBLK', '5', '21', '330', modelSpaceHandle, '100', 'AcDbEntity', '8', '0', '100', 'AcDbBlockEnd',
    '0', 'BLOCK', '5', '1C', '330', paperSpaceHandle, '100', 'AcDbEntity', '8', '0', '100', 'AcDbBlockBegin', '2', '*Paper_Space', '70', '0', '10', '0.0', '20', '0.0', '30', '0.0', '3', '*Paper_Space', '1', '',
    '0', 'ENDBLK', '5', '1D', '330', paperSpaceHandle, '100', 'AcDbEntity', '8', '0', '100', 'AcDbBlockEnd',
    '0', 'ENDSEC',
  ].join('\r\n');

  final entities = [
    '0', 'SECTION', '2', 'ENTITIES',
    ...col.entities,
    '0', 'ENDSEC',
  ].join('\r\n');

  const objects = '0\r\nSECTION\r\n2\r\nOBJECTS\r\n0\r\nDICTIONARY\r\n5\r\nC\r\n330\r\n0\r\n100\r\nAcDbDictionary\r\n281\r\n1\r\n3\r\nACAD_GROUP\r\n350\r\nD\r\n0\r\nDICTIONARY\r\n5\r\nD\r\n330\r\nC\r\n100\r\nAcDbDictionary\r\n281\r\n1\r\n0\r\nENDSEC';

  return '$header\r\n$tables\r\n$blocks\r\n$entities\r\n$objects\r\n0\r\nEOF\r\n';
}
