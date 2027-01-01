import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;
import 'package:flutter/material.dart';
import '../models/survey_models.dart';

const String defaultWallThicknessM = '0.30';

int _idCounter = 0;
String makeInternalId(String prefix) {
  _idCounter += 1;
  return '${prefix}_${DateTime.now().millisecondsSinceEpoch}_$_idCounter';
}

double? parseNumericMeasureM(String? raw) {
  if (raw == null) return null;
  final cleaned = raw
      .trim()
      .replaceAll(',', '.')
      .replaceAll(RegExp(r'\s*m(?:t)?\.?$', caseSensitive: false), '')
      .trim();
  if (cleaned.isEmpty) return null;
  final n = double.tryParse(cleaned);
  return (n != null && n.isFinite && n > 0) ? n : null;
}

class Point2D {
  final double x;
  final double y;

  const Point2D(this.x, this.y);
}

double _hypot(double dx, double dy) => math.sqrt(dx * dx + dy * dy);
double _dist2d(Point2D a, Point2D b) => _hypot(b.x - a.x, b.y - a.y);

String getDefaultFloorName(int floorNumber) {
  if (floorNumber <= 0) return 'Piano Terra';
  if (floorNumber == 1) return 'Piano Primo';
  if (floorNumber == 2) return 'Piano Secondo';
  if (floorNumber == 3) return 'Piano Terzo';
  return 'Piano $floorNumber';
}

List<RoomSketchVertex> getDefaultRectangularVertices() {
  return [
    RoomSketchVertex(id: makeInternalId('vx'), label: 'A', xPct: 20, yPct: 20),
    RoomSketchVertex(id: makeInternalId('vx'), label: 'B', xPct: 80, yPct: 20),
    RoomSketchVertex(id: makeInternalId('vx'), label: 'C', xPct: 80, yPct: 80),
    RoomSketchVertex(id: makeInternalId('vx'), label: 'D', xPct: 20, yPct: 80),
  ];
}

List<RoomSketchVertex> getDefaultLShapedVertices() {
  return [
    RoomSketchVertex(id: makeInternalId('vx'), label: 'A', xPct: 20, yPct: 20),
    RoomSketchVertex(id: makeInternalId('vx'), label: 'B', xPct: 80, yPct: 20),
    RoomSketchVertex(id: makeInternalId('vx'), label: 'C', xPct: 80, yPct: 52),
    RoomSketchVertex(id: makeInternalId('vx'), label: 'D', xPct: 52, yPct: 52),
    RoomSketchVertex(id: makeInternalId('vx'), label: 'E', xPct: 52, yPct: 80),
    RoomSketchVertex(id: makeInternalId('vx'), label: 'F', xPct: 20, yPct: 80),
  ];
}

String canonicalChordKey(int a, int b) => a < b ? '$a-$b' : '$b-$a';

bool isNonAdjacentVertices(int a, int b, int wallCount) {
  if (wallCount < 4) return false;
  if (a == b || a < 0 || b < 0 || a >= wallCount || b >= wallCount) {
    return false;
  }
  final diff = (a - b).abs();
  return diff != 1 && diff != wallCount - 1;
}

List<InternalWall> buildWallsFromSketchVertices(
  List<RoomSketchVertex> vertices, [
  List<InternalWall>? existingWalls,
]) {
  final n = vertices.length;
  final existingMap = <String, InternalWall>{};
  if (existingWalls != null) {
    for (int idx = 0; idx < existingWalls.length; idx++) {
      final w = existingWalls[idx];
      existingMap['idx_$idx'] = w;
      existingMap[w.code] = w;
    }
  }

  final walls = <InternalWall>[];
  for (int i = 0; i < n; i++) {
    final v1 = vertices[i];
    final v2 = vertices[(i + 1) % n];
    final wallCode = 'L${i + 1}';
    final wallLabel = 'Parete ${v1.label}${v2.label} ($wallCode)';
    final existing = existingMap[wallCode] ?? existingMap['idx_$i'];
    walls.add(
      InternalWall(
        id: existing?.id ?? makeInternalId('wall'),
        code: wallCode,
        label: wallLabel,
        totalLengthM: existing?.totalLengthM ?? '',
        toleranceMm: existing?.toleranceMm ?? 10,
        thicknessM: existing?.thicknessM ?? defaultWallThicknessM,
        openings: existing?.openings ?? const [],
        segments: (existing != null && existing.segments.isNotEmpty)
            ? existing.segments
            : [
                WallSegment(
                  id: makeInternalId('seg'),
                  kind: WallSegmentKind.muro,
                  label: 'Muro ${v1.label}-${v2.label}',
                  lengthM: '',
                ),
              ],
        notes: existing?.notes ?? '',
      ),
    );
  }
  return walls;
}

double _cross2d(Point2D a, Point2D b, Point2D c) =>
    (b.x - a.x) * (c.y - a.y) - (b.y - a.y) * (c.x - a.x);

bool _segmentsProperlyIntersect(
  Point2D p1,
  Point2D p2,
  Point2D p3,
  Point2D p4,
) {
  const eps = 1e-9;
  final d1 = _cross2d(p3, p4, p1);
  final d2 = _cross2d(p3, p4, p2);
  final d3 = _cross2d(p1, p2, p3);
  final d4 = _cross2d(p1, p2, p4);
  return ((d1 > eps && d2 < -eps) || (d1 < -eps && d2 > eps)) &&
      ((d3 > eps && d4 < -eps) || (d3 < -eps && d4 > eps));
}

bool _pointInPolygon2D(Point2D pt, List<Point2D> poly) {
  bool inside = false;
  final n = poly.length;
  for (int i = 0; i < n; i++) {
    final p1 = poly[i];
    final p2 = poly[(i + 1) % n];
    if ((p1.y > pt.y) != (p2.y > pt.y)) {
      final denom = p2.y - p1.y;
      if (denom.abs() > 1e-12) {
        final xi = (p2.x - p1.x) * (pt.y - p1.y) / denom + p1.x;
        if (pt.x < xi) inside = !inside;
      }
    }
  }
  return inside;
}

bool _isInternalChord(int i, int j, List<Point2D> poly) {
  final n = poly.length;
  if (!isNonAdjacentVertices(i, j, n)) return false;
  final a = poly[i];
  final b = poly[j];
  final mid = Point2D((a.x + b.x) / 2.0, (a.y + b.y) / 2.0);
  if (!_pointInPolygon2D(mid, poly)) return false;
  for (int k = 0; k < n; k++) {
    final k2 = (k + 1) % n;
    if (k == i || k == j || k2 == i || k2 == j) continue;
    if (_segmentsProperlyIntersect(a, b, poly[k], poly[k2])) return false;
  }
  for (final t in const [0.25, 0.75]) {
    final qp = Point2D(a.x + t * (b.x - a.x), a.y + t * (b.y - a.y));
    if (!_pointInPolygon2D(qp, poly)) return false;
  }
  return true;
}

List<(int, int)> _triangulateInternalChords(
  List<Point2D> poly,
  List<int> ring,
) {
  final m = ring.length;
  if (m <= 3) return const [];
  double bestScore = double.infinity;
  int bestIi = -1;
  int bestJj = -1;
  (int, int)? bestKey;

  for (int ii = 0; ii < m; ii++) {
    for (int jj = ii + 2; jj < m; jj++) {
      if (ii == 0 && jj == m - 1) continue;
      final u = ring[ii];
      final v = ring[jj];
      if (!_isInternalChord(u, v, poly)) continue;
      final dist = _dist2d(poly[u], poly[v]);
      final splitA = jj - ii;
      final splitB = m - splitA;
      final score = dist * (1.0 + 0.1 * (splitA - splitB).abs());
      if (score < bestScore) {
        bestScore = score;
        bestIi = ii;
        bestJj = jj;
        bestKey = u < v ? (u, v) : (v, u);
      }
    }
  }

  if (bestKey == null) {
    final fallback = <(int, int)>[];
    for (int k = 2; k < m - 1; k++) {
      final a = ring[0];
      final b = ring[k];
      fallback.add(a < b ? (a, b) : (b, a));
    }
    return fallback;
  }

  final ring1 = ring.sublist(bestIi, bestJj + 1);
  final ring2 = [...ring.sublist(bestJj), ...ring.sublist(0, bestIi + 1)];
  return [
    bestKey,
    ..._triangulateInternalChords(poly, ring1),
    ..._triangulateInternalChords(poly, ring2),
  ];
}

double _distoEdgeWeight(double lengthM) => 0.002 + 0.0005 * lengthM;

List<double> _computeDijkstraVertexCosts(
  int n,
  Map<String, double> distMap,
  List<int> anchors,
) {
  const inf = 1e18;
  final cost = List<double>.filled(n, inf);
  final visited = List<bool>.filled(n, false);
  final adj = List<List<({int to, double weight})>>.generate(n, (_) => []);

  distMap.forEach((key, d) {
    if (!d.isFinite || d <= 0) return;
    final parts = key.split('-');
    if (parts.length != 2) return;
    final a = int.tryParse(parts[0]);
    final b = int.tryParse(parts[1]);
    if (a == null || b == null || a < 0 || b < 0 || a >= n || b >= n) return;
    final w = _distoEdgeWeight(d);
    adj[a].add((to: b, weight: w));
    adj[b].add((to: a, weight: w));
  });

  for (final s in anchors) {
    if (s >= 0 && s < n) cost[s] = 0.0;
  }

  for (int step = 0; step < n; step++) {
    int u = -1;
    double best = inf;
    for (int i = 0; i < n; i++) {
      if (!visited[i] && cost[i] < best) {
        best = cost[i];
        u = i;
      }
    }
    if (u == -1) break;
    visited[u] = true;
    for (final edge in adj[u]) {
      final cand = cost[u] + edge.weight;
      if (cand < cost[edge.to]) {
        cost[edge.to] = cand;
      }
    }
  }
  return cost;
}

double _triangleConditionPenalty(double dAB, double dAK, double dBK) {
  if (dAB < 1e-6 || dAK < 1e-6 || dBK < 1e-6) return 1e4;
  final s = 0.5 * (dAB + dAK + dBK);
  final areaSq = s * (s - dAB) * (s - dAK) * (s - dBK);
  if (areaSq <= 1e-12) return 1e4;
  final area = math.sqrt(areaSq);
  final sinK = ((2.0 * area) / (dAK * dBK)).clamp(1e-4, 1.0);
  return (1.0 / sinK) - 1.0;
}

List<RoomDiagonal> getRecommendedDiagonalsForVertices(
  List<RoomSketchVertex> vertices, [
  List<RoomDiagonal>? existingDiagonals,
]) {
  final n = vertices.length;
  if (n < 4) return [];
  final existingMap = <String, RoomDiagonal>{};
  if (existingDiagonals != null) {
    for (final d in existingDiagonals) {
      if (isNonAdjacentVertices(d.fromVertexIndex, d.toVertexIndex, n)) {
        existingMap[canonicalChordKey(d.fromVertexIndex, d.toVertexIndex)] = d;
      }
    }
  }

  final result = <RoomDiagonal>[];
  if (n == 4) {
    const pairs = [
      (0, 2, 'D1'),
      (1, 3, 'D2'),
    ];
    for (final p in pairs) {
      final key = canonicalChordKey(p.$1, p.$2);
      final ex = existingMap[key];
      result.add(
        RoomDiagonal(
          id: ex?.id ?? makeInternalId('diag'),
          code: ex?.code ?? p.$3,
          fromVertexIndex: p.$1,
          toVertexIndex: p.$2,
          lengthM: ex?.lengthM ?? '',
          screenImgPath: ex?.screenImgPath,
          notes: ex?.notes ?? '',
          timestampMillis: ex?.timestampMillis,
        ),
      );
    }
    return result;
  }

  final polyPts = vertices.map((v) => Point2D(v.xPct, v.yPct)).toList();
  final chords = _triangulateInternalChords(
    polyPts,
    List<int>.generate(n, (i) => i),
  );
  final usedKeys = <String>{};
  int dCount = 1;
  for (final chord in chords) {
    final key = canonicalChordKey(chord.$1, chord.$2);
    if (!usedKeys.add(key)) continue;
    final ex = existingMap[key];
    result.add(
      RoomDiagonal(
        id: ex?.id ?? makeInternalId('diag'),
        code: ex?.code ?? 'D${dCount++}',
        fromVertexIndex: chord.$1,
        toVertexIndex: chord.$2,
        lengthM: ex?.lengthM ?? '',
        screenImgPath: ex?.screenImgPath,
        notes: ex?.notes ?? '',
        timestampMillis: ex?.timestampMillis,
      ),
    );
  }
  // Preserve any extra user-measured diagonals so no field data is lost
  existingMap.forEach((key, ex) {
    if (!usedKeys.contains(key) &&
        (ex.lengthM.trim().isNotEmpty ||
            (ex.screenImgPath != null && ex.screenImgPath!.isNotEmpty))) {
      usedKeys.add(key);
      result.add(ex);
    }
  });
  return result;
}

enum WallChainPreset { blind, oneOpening, twoOpenings5Measures, twoOpenings, twoAperture, cieca, oneApertura }

WallSegment createSegment(
  WallSegmentKind kind,
  int indexInWall, [
  OpeningType openingType = OpeningType.finestra,
  String? customLabel,
]) {
  return WallSegment(
    id: makeInternalId('seg'),
    kind: kind,
    openingType: kind == WallSegmentKind.apertura ? openingType : null,
    label: customLabel ??
        (kind == WallSegmentKind.muro
            ? 'M$indexInWall'
            : openingType.label),
    lengthM: '',
    sillHeightM: openingType == OpeningType.finestra ? '' : '0.00',
    timestampMillis: DateTime.now().millisecondsSinceEpoch,
  );
}

List<WallSegment> buildPresetSegments(WallChainPreset preset) {
  if (preset == WallChainPreset.blind) {
    return [
      createSegment(
        WallSegmentKind.muro,
        1,
        OpeningType.finestra,
        'M1 (Totale muro)',
      ),
    ];
  }
  if (preset == WallChainPreset.oneOpening) {
    return [
      createSegment(WallSegmentKind.muro, 1, OpeningType.finestra, 'M1'),
      createSegment(WallSegmentKind.apertura, 2, OpeningType.finestra, 'Finestra'),
      createSegment(WallSegmentKind.muro, 3, OpeningType.finestra, 'M2'),
    ];
  }
  return [
    createSegment(WallSegmentKind.muro, 1, OpeningType.finestra, 'M1'),
    createSegment(WallSegmentKind.apertura, 2, OpeningType.finestra, 'Finestra 1'),
    createSegment(WallSegmentKind.muro, 3, OpeningType.finestra, 'M2'),
    createSegment(WallSegmentKind.apertura, 4, OpeningType.finestra, 'Finestra 2'),
    createSegment(WallSegmentKind.muro, 5, OpeningType.finestra, 'M3'),
  ];
}

InternalWall createEmptyWall(
  int wallNumber, [
  WallChainPreset preset = WallChainPreset.oneOpening,
]) {
  return InternalWall(
    id: makeInternalId('wall'),
    code: 'L$wallNumber',
    label: 'Parete L$wallNumber',
    totalLengthM: '',
    toleranceMm: 10,
    thicknessM: defaultWallThicknessM,
    segments: buildPresetSegments(preset),
  );
}

String vertexPointLabel(int vertexIndex) {
  if (vertexIndex < 0) return 'A';
  if (vertexIndex < 26) return String.fromCharCode(65 + vertexIndex);
  return 'P${vertexIndex + 1}';
}

String vertexWallsLabel(int vertexIndex, int wallCount) {
  if (wallCount <= 0) return vertexPointLabel(vertexIndex);
  final vNorm = ((vertexIndex % wallCount) + wallCount) % wallCount;
  final prevWall = ((vNorm - 1 + wallCount) % wallCount) + 1;
  final nextWall = vNorm + 1;
  return 'L$prevWall-L$nextWall';
}

String formatDiagonalLabel(
  int fromVertexIdx,
  int toVertexIdx,
  int wallCount, [
  String? code,
]) {
  final pFrom = vertexPointLabel(fromVertexIdx);
  final pTo = vertexPointLabel(toVertexIdx);
  final rawCode = code?.trim() ?? '';
  if (rawCode.isEmpty) {
    return 'da $pFrom a $pTo';
  }
  final dMatch = RegExp(r'^[Dd](\d+)$').firstMatch(rawCode);
  if (dMatch != null) {
    return 'Diagonale ${dMatch.group(1)}: da $pFrom a $pTo';
  }
  return '$rawCode: da $pFrom a $pTo';
}

InternalRoom createEmptyRoom(String floorId, int roomNumber, [String? customName]) {
  final verts = getDefaultRectangularVertices();
  final cleaned = customName?.trim() ?? '';
  return InternalRoom(
    id: makeInternalId('room'),
    floorId: floorId,
    name: cleaned.isNotEmpty ? cleaned : 'Vano $roomNumber',
    walls: buildWallsFromSketchVertices(verts),
    diagonals: getRecommendedDiagonalsForVertices(verts),
    sketchVertices: verts,
    updatedAtMillis: DateTime.now().millisecondsSinceEpoch,
  );
}

InternalFloor createEmptyFloor(int floorNumber, [String? customName]) {
  final cleaned = customName?.trim() ?? '';
  return InternalFloor(
    id: makeInternalId('floor'),
    name: cleaned.isNotEmpty ? cleaned : getDefaultFloorName(floorNumber),
    orderIndex: floorNumber,
  );
}

InternalSurveyData createDefaultInternalData() {
  final floor0 = createEmptyFloor(0, 'Piano Terra');
  final room1 = createEmptyRoom(floor0.id, 1, 'Vano 1');
  return InternalSurveyData(
    floors: [floor0],
    rooms: [room1],
    passages: const [],
    activeFloorId: floor0.id,
    activeRoomId: room1.id,
    activeWallId: room1.walls.first.id,
  );
}

enum WallClosureStatus {
  empty,
  partialOnly,
  totalOnly,
  ok,
  outOfTolerance,
}

class WallClosureEvaluation {
  final double? totalM;
  final double partialsSumM;
  final int measuredPartialsCount;
  final int? deltaMm;
  final int? absDeltaMm;
  final int toleranceMm;
  final WallClosureStatus status;
  final double? effectiveLengthM;

  const WallClosureEvaluation({
    required this.totalM,
    required this.partialsSumM,
    required this.measuredPartialsCount,
    required this.deltaMm,
    required this.absDeltaMm,
    required this.toleranceMm,
    required this.status,
    required this.effectiveLengthM,
  });
}

WallClosureEvaluation evaluateWallChain(InternalWall wall) {
  final totalM = parseNumericMeasureM(wall.totalLengthM);
  double partialsSumM = 0;
  int measuredPartialsCount = 0;
  for (final seg in wall.segments) {
    final m = parseNumericMeasureM(seg.lengthM);
    if (m != null) {
      partialsSumM += m;
      measuredPartialsCount += 1;
    }
  }
  final tol = wall.toleranceMm > 0 ? wall.toleranceMm : 10;

  int? deltaMm;
  int? absDeltaMm;
  WallClosureStatus status = WallClosureStatus.empty;

  if (totalM != null && measuredPartialsCount > 0) {
    deltaMm = ((partialsSumM - totalM) * 1000).round();
    absDeltaMm = deltaMm.abs();
    status = absDeltaMm > tol
        ? WallClosureStatus.outOfTolerance
        : WallClosureStatus.ok;
  } else if (totalM != null) {
    status = WallClosureStatus.totalOnly;
  } else if (measuredPartialsCount > 0) {
    status = WallClosureStatus.partialOnly;
  }

  final effectiveLengthM =
      totalM ?? (measuredPartialsCount > 0 ? partialsSumM : null);

  return WallClosureEvaluation(
    totalM: totalM,
    partialsSumM: partialsSumM,
    measuredPartialsCount: measuredPartialsCount,
    deltaMm: deltaMm,
    absDeltaMm: absDeltaMm,
    toleranceMm: tol,
    status: status,
    effectiveLengthM: effectiveLengthM,
  );
}

enum PolygonSolverMethod { leastSquares, triangulation, estimated }

enum RoomSquarenessStatus {
  needsWalls,
  needsDiagonal,
  triangular,
  squared,
  singleDiagonalOk,
  outOfSquare,
  irregularPolygon,
  complexRigid,
}

class SolvedRoomPolygon {
  final List<Point2D> vertices;
  final List<double> wallLengthsM;
  final bool hasUnmeasuredWalls;
  final bool isEstimatedGeometry;
  final List<double> anglesDeg;
  final double areaSqm;
  final double perimeterM;
  final RoomSquarenessStatus squarenessStatus;
  final String squarenessTitle;
  final String squarenessDetail;
  final int? diagDiffMm;
  final int? oppositeWallsDiffMm;
  final double? maxAngleDeviationDeg;
  final int usedDiagonalsCount;
  final int requiredDiagonalsForRigidity;
  final PolygonSolverMethod solverMethod;
  final double? solverRmsErrorMm;
  final double? solverMaxErrorMm;
  final int solverConstraintsCount;
  final int solverIterations;
  final bool usedDijkstraOrdering;

  const SolvedRoomPolygon({
    required this.vertices,
    required this.wallLengthsM,
    required this.hasUnmeasuredWalls,
    required this.isEstimatedGeometry,
    required this.anglesDeg,
    required this.areaSqm,
    required this.perimeterM,
    required this.squarenessStatus,
    required this.squarenessTitle,
    required this.squarenessDetail,
    required this.diagDiffMm,
    required this.oppositeWallsDiffMm,
    required this.maxAngleDeviationDeg,
    required this.usedDiagonalsCount,
    required this.requiredDiagonalsForRigidity,
    required this.solverMethod,
    required this.solverRmsErrorMm,
    required this.solverMaxErrorMm,
    required this.solverConstraintsCount,
    required this.solverIterations,
    this.usedDijkstraOrdering = false,
  });
}

class _DistanceConstraint {
  final int a;
  final int b;
  final double targetDist;

  const _DistanceConstraint(this.a, this.b, this.targetDist);
}

Point2D _solveThirdVertex(
  Point2D pA,
  Point2D pB,
  double distAC,
  double distBC,
  int sideSign,
) {
  final dx = pB.x - pA.x;
  final dy = pB.y - pA.y;
  final d = _hypot(dx, dy);
  if (d < 1e-6) return Point2D(pA.x + distAC, pA.y);

  final a = (distAC * distAC - distBC * distBC + d * d) / (2 * d);
  final hSq = distAC * distAC - a * a;
  final h = hSq > 0 ? math.sqrt(hSq) : 0.0;
  final ux = dx / d;
  final uy = dy / d;
  final px = -uy * sideSign;
  final py = ux * sideSign;
  return Point2D(pA.x + a * ux + h * px, pA.y + a * uy + h * py);
}

double _signedCrossProductZ(Point2D a, Point2D b, Point2D c) {
  return (b.x - a.x) * (c.y - b.y) - (b.y - a.y) * (c.x - b.x);
}

double _computeShoelaceArea(List<Point2D> vertices) {
  final n = vertices.length;
  if (n < 3) return 0;
  double sum = 0;
  for (int i = 0; i < n; i++) {
    final a = vertices[i];
    final b = vertices[(i + 1) % n];
    sum += a.x * b.y - b.x * a.y;
  }
  return sum.abs() / 2.0;
}

List<double> _computeInteriorAnglesDeg(List<Point2D> vertices) {
  final n = vertices.length;
  if (n < 3) return [];
  double signedArea2 = 0;
  for (int i = 0; i < n; i++) {
    final p1 = vertices[i];
    final p2 = vertices[(i + 1) % n];
    signedArea2 += p1.x * p2.y - p2.x * p1.y;
  }
  final windingSign = signedArea2 >= 0 ? 1.0 : -1.0;

  final angles = <double>[];
  for (int i = 0; i < n; i++) {
    final prev = vertices[(i - 1 + n) % n];
    final curr = vertices[i];
    final next = vertices[(i + 1) % n];
    final v1x = prev.x - curr.x;
    final v1y = prev.y - curr.y;
    final v2x = next.x - curr.x;
    final v2y = next.y - curr.y;
    final mag1 = _hypot(v1x, v1y);
    final mag2 = _hypot(v2x, v2y);
    if (mag1 < 1e-6 || mag2 < 1e-6) {
      angles.add(90.0);
      continue;
    }
    final dot = ((v1x * v2x + v1y * v2y) / (mag1 * mag2)).clamp(-1.0, 1.0).toDouble();
    double deg = (math.acos(dot) * 180.0) / math.pi;
    final cross = v2x * v1y - v2y * v1x;
    if (cross * windingSign < 0) {
      deg = 360.0 - deg;
    }
    angles.add(deg);
  }
  return angles;
}

double _signedArea2(List<Point2D> pts) {
  final n = pts.length;
  double sum = 0;
  for (int i = 0; i < n; i++) {
    final a = pts[i];
    final b = pts[(i + 1) % n];
    sum += a.x * b.y - b.x * a.y;
  }
  return sum;
}

void _distributeAxisError(
  List<double> adj,
  List<Point2D> dirs,
  List<bool> measured,
  bool isX,
) {
  final n = adj.length;
  double err = 0;
  for (int i = 0; i < n; i++) {
    err += (isX ? dirs[i].x : dirs[i].y) * adj[i];
  }
  if (err.abs() <= 1e-6) return;

  bool hasUnmeasured = false;
  for (int i = 0; i < n; i++) {
    final comp = (isX ? dirs[i].x : dirs[i].y).abs();
    if (!measured[i] && comp > 0.05) {
      hasUnmeasured = true;
      break;
    }
  }

  final weights = List<double>.filled(n, 0.0);
  double totalW = 0.0;
  for (int i = 0; i < n; i++) {
    final c = isX ? dirs[i].x : dirs[i].y;
    if (c.abs() <= 0.05) continue;
    if (hasUnmeasured && measured[i]) continue;
    final w = hasUnmeasured ? (c * c) : (c * c * adj[i]);
    weights[i] = w;
    totalW += w;
  }
  if (totalW <= 1e-6) return;

  for (int i = 0; i < n; i++) {
    if (weights[i] <= 0) continue;
    final c = isX ? dirs[i].x : dirs[i].y;
    if (c.abs() <= 1e-6) continue;
    final delta = -err * (weights[i] / totalW) / c;
    adj[i] = math.max(0.05, adj[i] + delta);
  }
}

List<Point2D> _buildProportionalEstimatedPolygon(
  List<double> wallLengths, [
  List<Point2D>? sketchPts,
  List<bool>? measuredFlags,
]) {
  final n = wallLengths.length;
  if (n < 3) return [];
  final measured = (measuredFlags != null && measuredFlags.length == n)
      ? measuredFlags
      : List<bool>.filled(n, true);
  final lens = wallLengths.map((l) => math.max(0.05, l)).toList();

  double windingSign = 1.0;
  if (sketchPts != null && sketchPts.length == n) {
    final sa = _signedArea2(sketchPts);
    if (sa.abs() > 1e-6) {
      windingSign = sa >= 0 ? 1.0 : -1.0;
    }
  }

  // Mirror opposite unmeasured sides on 4-wall rooms so entering L1 & L2 draws a proportional rectangle immediately.
  if (n == 4) {
    for (int i = 0; i < 4; i++) {
      final opp = (i + 2) % 4;
      if (!measured[i] && measured[opp]) {
        lens[i] = lens[opp];
      }
    }
  }

  if (n == 3) {
    final a = lens[0];
    double b = lens[1];
    double c = lens[2];
    if (c + b <= a * 1.02) {
      final sc = (a * 1.05) / math.max(1e-6, c + b);
      b *= sc;
      c *= sc;
    }
    final x = (c * c - b * b + a * a) / (2.0 * a);
    final hSq = c * c - x * x;
    final h = math.sqrt(hSq > 0.01 ? hSq : 0.01);
    return [
      const Point2D(0, 0),
      Point2D(a, 0),
      Point2D(x, h * windingSign),
    ];
  }

  if (n == 4) {
    final l0 = lens[0];
    final l1 = lens[1];
    final l2 = lens[2];
    final l3 = lens[3];
    if ((l0 - l2).abs() >= (l1 - l3).abs()) {
      final side = (l1 + l3) / 2.0;
      final dx = (l0 - l2) / 2.0;
      final hSq = side * side - dx * dx;
      final h = hSq > 0.01 ? math.sqrt(hSq) : math.max(0.25, side * 0.5);
      return [
        const Point2D(0, 0),
        Point2D(l0, 0),
        Point2D(l0 - dx, h * windingSign),
        Point2D(dx, h * windingSign),
      ];
    } else {
      final horiz = (l0 + l2) / 2.0;
      final dy = (l3 - l1) / 2.0;
      final wSq = horiz * horiz - dy * dy;
      final w = wSq > 0.01 ? math.sqrt(wSq) : math.max(0.25, horiz * 0.5);
      return [
        const Point2D(0, 0),
        Point2D(w, dy * windingSign),
        Point2D(w, (dy + l1) * windingSign),
        Point2D(0, l3 * windingSign),
      ];
    }
  }

  // General n >= 5: walk sketch edge directions (snapping edges within 18 deg to H/V axes)
  // so L-shapes / U-shapes keep exact right angles while scaling proportionally to measured lengths.
  if (sketchPts != null && sketchPts.length == n) {
    final snapCos = math.cos(18.0 * math.pi / 180.0);
    final dirs = <Point2D>[];
    for (int i = 0; i < n; i++) {
      final a = sketchPts[i];
      final b = sketchPts[(i + 1) % n];
      final dx = b.x - a.x;
      final dy = b.y - a.y;
      final mag = _hypot(dx, dy);
      if (mag < 1e-6) {
        final ang = (2.0 * math.pi * i) / n;
        dirs.add(Point2D(math.cos(ang), math.sin(ang) * windingSign));
      } else {
        double ux = dx / mag;
        double uy = dy / mag;
        if (ux.abs() >= snapCos) {
          ux = ux >= 0 ? 1.0 : -1.0;
          uy = 0.0;
        } else if (uy.abs() >= snapCos) {
          ux = 0.0;
          uy = uy >= 0 ? 1.0 : -1.0;
        }
        dirs.add(Point2D(ux, uy));
      }
    }

    final adj = [...lens];
    _distributeAxisError(adj, dirs, measured, true);
    _distributeAxisError(adj, dirs, measured, false);
    _distributeAxisError(adj, dirs, measured, true);
    _distributeAxisError(adj, dirs, measured, false);

    final verts = <Point2D>[const Point2D(0, 0)];
    double x = 0;
    double y = 0;
    for (int i = 0; i < n - 1; i++) {
      x += dirs[i].x * adj[i];
      y += dirs[i].y * adj[i];
      verts.add(Point2D(x, y));
    }
    return verts;
  }

  return _buildFallbackEstimatedPolygon(lens);
}

List<Point2D> _buildFallbackEstimatedPolygon(List<double> wallLengths) {
  final n = wallLengths.length;
  if (n < 3) return [];
  if (n == 4) {
    final avgW = (wallLengths[0] + wallLengths[2]) / 2.0;
    final avgH = (wallLengths[1] + wallLengths[3]) / 2.0;
    return [
      const Point2D(0, 0),
      Point2D(wallLengths[0], 0),
      Point2D(avgW, avgH),
      Point2D(0, wallLengths[3]),
    ];
  }
  final verts = <Point2D>[const Point2D(0, 0)];
  double x = 0;
  double y = 0;
  final turn = (2.0 * math.pi) / n;
  for (int i = 0; i < n - 1; i++) {
    final angle = i * turn;
    x += wallLengths[i] * math.cos(angle);
    y += wallLengths[i] * math.sin(angle);
    verts.add(Point2D(x, y));
  }
  return verts;
}

List<Point2D> _alignSketchToBaseEdge(
  List<Point2D> sketchPts,
  double targetBaseLength,
  double targetPerimeter,
) {
  final n = sketchPts.length;
  if (n < 2) return sketchPts;

  final p0 = sketchPts[0];
  final p1 = sketchPts[1];
  final dx = p1.x - p0.x;
  final dy = p1.y - p0.y;
  final baseLen = _hypot(dx, dy);

  double sketchPerim = 0;
  for (int i = 0; i < n; i++) {
    sketchPerim += _dist2d(sketchPts[i], sketchPts[(i + 1) % n]);
  }
  final scale = (baseLen > 1e-6 && targetBaseLength > 0)
      ? targetBaseLength / baseLen
      : (sketchPerim > 1e-6 && targetPerimeter > 0)
          ? targetPerimeter / sketchPerim
          : 1.0;

  final angle = math.atan2(dy, dx);
  final cosA = math.cos(-angle);
  final sinA = math.sin(-angle);

  return sketchPts.map((p) {
    final rx = (p.x - p0.x) * scale;
    final ry = (p.y - p0.y) * scale;
    return Point2D(rx * cosA - ry * sinA, rx * sinA + ry * cosA);
  }).toList();
}

List<double>? _solveLinearSystem(List<List<double>> a, List<double> b) {
  final n = b.length;
  if (n == 0) return [];
  final m = List<List<double>>.generate(
    n,
    (i) => [...a[i], b[i]],
  );

  for (int col = 0; col < n; col++) {
    int pivotRow = col;
    double maxAbs = m[col][col].abs();
    for (int r = col + 1; r < n; r++) {
      final val = m[r][col].abs();
      if (val > maxAbs) {
        maxAbs = val;
        pivotRow = r;
      }
    }
    if (maxAbs < 1e-12) return null;
    if (pivotRow != col) {
      final tmp = m[col];
      m[col] = m[pivotRow];
      m[pivotRow] = tmp;
    }

    final pivot = m[col][col];
    for (int r = col + 1; r < n; r++) {
      final factor = m[r][col] / pivot;
      if (factor == 0) continue;
      for (int c = col; c <= n; c++) {
        m[r][c] -= factor * m[col][c];
      }
    }
  }

  final x = List<double>.filled(n, 0.0);
  for (int r = n - 1; r >= 0; r--) {
    double sum = m[r][n];
    for (int c = r + 1; c < n; c++) {
      sum -= m[r][c] * x[c];
    }
    x[r] = sum / m[r][r];
  }
  return x;
}

class _LeastSquaresResult {
  final List<Point2D> vertices;
  final double rmsErrorMm;
  final double maxErrorMm;
  final int iterations;

  const _LeastSquaresResult({
    required this.vertices,
    required this.rmsErrorMm,
    required this.maxErrorMm,
    required this.iterations,
  });
}

_LeastSquaresResult _optimizeVerticesLeastSquares(
  List<Point2D> initVertices,
  List<_DistanceConstraint> constraints,
) {
  final n = initVertices.length;
  final pCount = 2 * n - 3;

  final baseAngle = math.atan2(
    initVertices[1].y - initVertices[0].y,
    initVertices[1].x - initVertices[0].x,
  );
  final cosA = math.cos(-baseAngle);
  final sinA = math.sin(-baseAngle);

  final normalizedInit = initVertices.map((pt) {
    final dx = pt.x - initVertices[0].x;
    final dy = pt.y - initVertices[0].y;
    return Point2D(dx * cosA - dy * sinA, dx * sinA + dy * cosA);
  }).toList();

  List<Point2D> unpackTheta(List<double> theta) {
    final pts = <Point2D>[const Point2D(0, 0), Point2D(theta[0], 0)];
    for (int k = 2; k < n; k++) {
      pts.add(Point2D(theta[2 * (k - 2) + 1], theta[2 * (k - 2) + 2]));
    }
    return pts;
  }

  ({List<double> residuals, double cost, double sumSq, double maxAbs})
      evaluateCost(List<Point2D> pts) {
    final residuals = List<double>.filled(constraints.length, 0.0);
    double sumSq = 0;
    double maxAbs = 0;
    for (int c = 0; c < constraints.length; c++) {
      final con = constraints[c];
      final d = _hypot(pts[con.a].x - pts[con.b].x, pts[con.a].y - pts[con.b].y);
      final r = d - con.targetDist;
      residuals[c] = r;
      sumSq += r * r;
      final absR = r.abs();
      if (absR > maxAbs) maxAbs = absR;
    }
    return (residuals: residuals, cost: 0.5 * sumSq, sumSq: sumSq, maxAbs: maxAbs);
  }

  if (pCount <= 0 || constraints.isEmpty) {
    final ev = evaluateCost(normalizedInit);
    final rms = constraints.isNotEmpty
        ? math.sqrt(ev.sumSq / constraints.length) * 1000.0
        : 0.0;
    return _LeastSquaresResult(
      vertices: normalizedInit,
      rmsErrorMm: (rms * 10.0).round() / 10.0,
      maxErrorMm: (ev.maxAbs * 1000.0 * 10.0).round() / 10.0,
      iterations: 0,
    );
  }

  var theta = List<double>.filled(pCount, 0.0);
  theta[0] =
      normalizedInit[1].x.abs() > 1e-4 ? normalizedInit[1].x : 1.0;
  for (int k = 2; k < n; k++) {
    theta[2 * (k - 2) + 1] = normalizedInit[k].x;
    theta[2 * (k - 2) + 2] = normalizedInit[k].y;
  }

  var currentPts = unpackTheta(theta);
  var currentEval = evaluateCost(currentPts);
  double lambda = 1e-3;
  int acceptedIters = 0;

  for (int iter = 0; iter < 80; iter++) {
    if (currentEval.maxAbs < 1e-7) break;

    final jtj = List<List<double>>.generate(
      pCount,
      (_) => List<double>.filled(pCount, 0.0),
    );
    final negJtr = List<double>.filled(pCount, 0.0);

    for (int c = 0; c < constraints.length; c++) {
      final con = constraints[c];
      final dx = currentPts[con.a].x - currentPts[con.b].x;
      final dy = currentPts[con.a].y - currentPts[con.b].y;
      final dist = _hypot(dx, dy);
      if (dist < 1e-9) continue;

      final ux = dx / dist;
      final uy = dy / dist;
      final r = currentEval.residuals[c];

      final rowEntries = <({int idx, double val})>[];
      if (con.a == 1) {
        rowEntries.add((idx: 0, val: ux));
      } else if (con.a >= 2) {
        rowEntries.add((idx: 2 * (con.a - 2) + 1, val: ux));
        rowEntries.add((idx: 2 * (con.a - 2) + 2, val: uy));
      }

      if (con.b == 1) {
        rowEntries.add((idx: 0, val: -ux));
      } else if (con.b >= 2) {
        rowEntries.add((idx: 2 * (con.b - 2) + 1, val: -ux));
        rowEntries.add((idx: 2 * (con.b - 2) + 2, val: -uy));
      }

      for (final ei in rowEntries) {
        negJtr[ei.idx] -= ei.val * r;
        for (final ej in rowEntries) {
          jtj[ei.idx][ej.idx] += ei.val * ej.val;
        }
      }
    }

    final dampedA = List<List<double>>.generate(pCount, (i) {
      final copy = [...jtj[i]];
      final diag = math.max(copy[i], 1e-6);
      copy[i] += lambda * diag;
      return copy;
    });

    final delta = _solveLinearSystem(dampedA, negJtr);
    if (delta == null) {
      lambda = math.min(lambda * 10.0, 1e6);
      continue;
    }

    double maxStep = 0;
    for (final d in delta) {
      if (d.abs() > maxStep) maxStep = d.abs();
    }
    if (maxStep < 1e-7) break;

    final candidateTheta = List<double>.generate(
      pCount,
      (i) => theta[i] + delta[i],
    );
    if (candidateTheta[0] <= 1e-4) {
      lambda = math.min(lambda * 5.0, 1e6);
      continue;
    }

    final candidatePts = unpackTheta(candidateTheta);
    final candidateEval = evaluateCost(candidatePts);

    if (candidateEval.cost < currentEval.cost) {
      final improvement = currentEval.cost - candidateEval.cost;
      theta = candidateTheta;
      currentPts = candidatePts;
      currentEval = candidateEval;
      acceptedIters += 1;
      lambda = math.max(lambda / 3.0, 1e-9);
      if (improvement < 1e-11 && maxStep < 1e-5) break;
    } else {
      lambda = math.min(lambda * 5.0, 1e6);
      if (lambda >= 1e6) break;
    }
  }

  final rmsMm = math.sqrt(currentEval.sumSq / constraints.length) * 1000.0;
  final maxMm = currentEval.maxAbs * 1000.0;
  return _LeastSquaresResult(
    vertices: currentPts,
    rmsErrorMm: (rmsMm * 10.0).round() / 10.0,
    maxErrorMm: (maxMm * 10.0).round() / 10.0,
    iterations: acceptedIters,
  );
}

SolvedRoomPolygon solveRoomPolygon(InternalRoom room) {
  final walls = room.walls;
  final n = walls.length;
  final toleranceMm = room.toleranceMm > 0 ? room.toleranceMm : 10;

  final evals = walls.map(evaluateWallChain).toList();
  final measuredCount = evals.where((e) => e.effectiveLengthM != null).length;
  final hasUnmeasuredWalls = measuredCount < n;
  final wallLengthsM = evals.map((e) => e.effectiveLengthM ?? 3.0).toList();
  final perimeterM = wallLengthsM.fold<double>(0.0, (a, b) => a + b);

  final sketchPoints = (room.sketchVertices.length == n)
      ? room.sketchVertices
          .map((v) => Point2D((v.xPct / 100.0) * 10.0, (v.yPct / 100.0) * 10.0))
          .toList()
      : null;

  final measuredFlags = evals.map((e) => e.effectiveLengthM != null).toList();

  if (n < 3 || measuredCount < 3) {
    final fallbackVerts = (n >= 3 && measuredCount > 0)
        ? _buildProportionalEstimatedPolygon(
            wallLengthsM,
            sketchPoints,
            measuredFlags,
          )
        : (sketchPoints ?? _buildFallbackEstimatedPolygon(wallLengthsM));
    return SolvedRoomPolygon(
      vertices: fallbackVerts,
      wallLengthsM: wallLengthsM,
      hasUnmeasuredWalls: true,
      isEstimatedGeometry: true,
      anglesDeg: List<double>.filled(fallbackVerts.length, 90.0),
      areaSqm: _computeShoelaceArea(fallbackVerts),
      perimeterM: perimeterM,
      squarenessStatus: RoomSquarenessStatus.needsWalls,
      squarenessTitle: 'In attesa delle misure dei lati',
      squarenessDetail: 'Misura almeno i $n lati della stanza.',
      diagDiffMm: null,
      oppositeWallsDiffMm: null,
      maxAngleDeviationDeg: null,
      usedDiagonalsCount: 0,
      requiredDiagonalsForRigidity: math.max(0, n - 3),
      solverMethod: PolygonSolverMethod.estimated,
      solverRmsErrorMm: null,
      solverMaxErrorMm: null,
      solverConstraintsCount: 0,
      solverIterations: 0,
    );
  }

  final alignedSketch = sketchPoints != null
      ? _alignSketchToBaseEdge(sketchPoints, wallLengthsM[0], perimeterM)
      : null;

  final distMap = <String, double>{};
  final lsConstraints = <_DistanceConstraint>[];
  final addedEdgeKeys = <String>{};
  final distinctDiagonalKeys = <String>{};

  for (int i = 0; i < n; i++) {
    final j = (i + 1) % n;
    final key = canonicalChordKey(i, j);
    distMap[key] = wallLengthsM[i];
    if (evals[i].effectiveLengthM != null && !addedEdgeKeys.contains(key)) {
      addedEdgeKeys.add(key);
      lsConstraints.add(_DistanceConstraint(i, j, wallLengthsM[i]));
    }
  }

  int validDiagCount = 0;
  for (final d in room.diagonals) {
    final len = parseNumericMeasureM(d.lengthM);
    if (len != null &&
        isNonAdjacentVertices(d.fromVertexIndex, d.toVertexIndex, n)) {
      final a = math.min(d.fromVertexIndex, d.toVertexIndex);
      final b = math.max(d.fromVertexIndex, d.toVertexIndex);
      final key = canonicalChordKey(a, b);
      distMap[key] = len;
      distinctDiagonalKeys.add(key);
      validDiagCount += 1;
      lsConstraints.add(_DistanceConstraint(a, b, len));
    }
  }

  final coords = List<Point2D?>.filled(n, null);
  coords[0] = const Point2D(0, 0);
  coords[1] = Point2D(wallLengthsM[0], 0);
  bool solvedAll = false;
  bool usedDijkstraOrdering = false;

  if (n == 3) {
    coords[2] =
        _solveThirdVertex(coords[0]!, coords[1]!, wallLengthsM[2], wallLengthsM[1], 1);
    solvedAll = true;
  } else if (n == 4) {
    final d02 = distMap[canonicalChordKey(0, 2)];
    final d13 = distMap[canonicalChordKey(1, 3)];
    if (d02 != null) {
      final v3 =
          _solveThirdVertex(coords[0]!, coords[1]!, d02, wallLengthsM[1], 1);
      coords[2] = v3;
      final v2Side = _signedCrossProductZ(coords[0]!, v3, coords[1]!) >= 0 ? 1 : -1;
      coords[3] = _solveThirdVertex(
        coords[0]!,
        v3,
        wallLengthsM[3],
        wallLengthsM[2],
        -v2Side,
      );
      solvedAll = true;
    } else if (d13 != null) {
      final v4 =
          _solveThirdVertex(coords[0]!, coords[1]!, wallLengthsM[3], d13, 1);
      coords[3] = v4;
      final v1Side = _signedCrossProductZ(coords[1]!, v4, coords[0]!) >= 0 ? 1 : -1;
      coords[2] = _solveThirdVertex(
        coords[1]!,
        v4,
        wallLengthsM[1],
        wallLengthsM[2],
        -v1Side,
      );
      solvedAll = true;
    }
  } else {
    // Dijkstra shortest-path uncertainty costs from baseline {V0, V1}
    final dijkstraCosts = _computeDijkstraVertexCosts(n, distMap, const [0, 1]);
    final placedCosts = List<double>.filled(n, 1e18);
    placedCosts[0] = 0.0;
    placedCosts[1] = 0.0;
    usedDijkstraOrdering = true;

    for (int step = 0; step < n - 2; step++) {
      int bestK = -1;
      int bestA = -1;
      int bestB = -1;
      double bestDa = 0;
      double bestDb = 0;
      double bestScore = double.infinity;
      double bestNewCost = 0;

      for (int k = 0; k < n; k++) {
        if (coords[k] != null) continue;
        for (int a = 0; a < n; a++) {
          if (coords[a] == null) continue;
          final da = distMap[canonicalChordKey(a, k)];
          if (da == null) continue;
          for (int b = a + 1; b < n; b++) {
            if (coords[b] == null) continue;
            final db = distMap[canonicalChordKey(b, k)];
            if (db == null) continue;
            final dAB = _dist2d(coords[a]!, coords[b]!);
            final condPenalty = _triangleConditionPenalty(dAB, da, db);
            final baseCost = dijkstraCosts[a].isFinite && dijkstraCosts[b].isFinite
                ? (dijkstraCosts[a] + dijkstraCosts[b])
                : (placedCosts[a] + placedCosts[b]);
            final chainCost = math.max(placedCosts[a], placedCosts[b]) +
                _distoEdgeWeight(da) +
                _distoEdgeWeight(db);
            final score = (baseCost + chainCost) * (1.0 + 0.5 * condPenalty);
            if (score < bestScore) {
              bestScore = score;
              bestK = k;
              bestA = a;
              bestB = b;
              bestDa = da;
              bestDb = db;
              bestNewCost = chainCost;
            }
          }
        }
      }

      if (bestK == -1) break;
      final candPos = _solveThirdVertex(
        coords[bestA]!,
        coords[bestB]!,
        bestDa,
        bestDb,
        1,
      );
      final candNeg = _solveThirdVertex(
        coords[bestA]!,
        coords[bestB]!,
        bestDa,
        bestDb,
        -1,
      );

      if (alignedSketch != null && bestK < alignedSketch.length) {
        final errPos = _dist2d(candPos, alignedSketch[bestK]);
        final errNeg = _dist2d(candNeg, alignedSketch[bestK]);
        coords[bestK] = errPos <= errNeg ? candPos : candNeg;
      } else {
        final knownPts = coords.whereType<Point2D>().toList();
        final cx =
            knownPts.fold<double>(0, (s, p) => s + p.x) / knownPts.length;
        final cy =
            knownPts.fold<double>(0, (s, p) => s + p.y) / knownPts.length;
        final distPos = _hypot(candPos.x - cx, candPos.y - cy);
        final distNeg = _hypot(candNeg.x - cx, candNeg.y - cy);
        coords[bestK] = distPos >= distNeg ? candPos : candNeg;
      }
      placedCosts[bestK] = bestNewCost;
    }
    solvedAll = coords.every((c) => c != null);
  }

  final requiredForRigidity = math.max(0, n - 3);
  final canRunLeastSquares =
      !hasUnmeasuredWalls && distinctDiagonalKeys.length >= requiredForRigidity;

  late final List<Point2D> vertices;
  late final PolygonSolverMethod solverMethod;
  double? solverRmsErrorMm;
  double? solverMaxErrorMm;
  int solverIterations = 0;

  if (canRunLeastSquares) {
    final seedVerts = solvedAll
        ? coords.cast<Point2D>()
        : (alignedSketch ?? _buildFallbackEstimatedPolygon(wallLengthsM));
    final ls = _optimizeVerticesLeastSquares(seedVerts, lsConstraints);
    vertices = ls.vertices;
    solvedAll = true;
    solverMethod = PolygonSolverMethod.leastSquares;
    solverRmsErrorMm = ls.rmsErrorMm;
    solverMaxErrorMm = ls.maxErrorMm;
    solverIterations = ls.iterations;
  } else if (solvedAll) {
    vertices = coords.cast<Point2D>();
    solverMethod = PolygonSolverMethod.triangulation;
  } else {
    vertices = _buildProportionalEstimatedPolygon(
      wallLengthsM,
      sketchPoints,
      measuredFlags,
    );
    solverMethod = PolygonSolverMethod.estimated;
  }

  final isEstimatedGeometry = !solvedAll || hasUnmeasuredWalls;
  final anglesDeg = _computeInteriorAnglesDeg(vertices);
  final maxAngleDev = anglesDeg.isNotEmpty
      ? anglesDeg.map((a) => (a - 90.0).abs()).reduce(math.max)
      : 0.0;
  final areaSqm = _computeShoelaceArea(vertices);

  int? oppositeWallsDiffMm;
  if (n == 4) {
    final opp13 = ((wallLengthsM[0] - wallLengthsM[2]).abs() * 1000).round();
    final opp24 = ((wallLengthsM[1] - wallLengthsM[3]).abs() * 1000).round();
    oppositeWallsDiffMm = math.max(opp13, opp24);
  }

  int? diagDiffMm;
  final d02 = distMap[canonicalChordKey(0, 2)];
  final d13 = distMap[canonicalChordKey(1, 3)];
  if (n == 4 && d02 != null && d13 != null) {
    diagDiffMm = ((d02 - d13).abs() * 1000).round();
  }

  late final RoomSquarenessStatus squarenessStatus;
  late final String squarenessTitle;
  late final String squarenessDetail;

  if (n == 3) {
    squarenessStatus = RoomSquarenessStatus.triangular;
    squarenessTitle = 'Vano triangolare (rigido)';
    squarenessDetail = hasUnmeasuredWalls
        ? 'Completa tutti e 3 i lati.'
        : 'Geometria risolta ai minimi quadrati.';
  } else if (!solvedAll) {
    squarenessStatus = RoomSquarenessStatus.needsDiagonal;
    squarenessTitle = 'Serve una diagonale';
    squarenessDetail = n == 4
        ? 'Inserisci almeno 1 diagonale.'
        : 'Servono $requiredForRigidity diagonali non consecutive.';
  } else if (n == 4) {
    final diagTol = math.max(5, math.min(toleranceMm, 12));
    final oppDiff = oppositeWallsDiffMm ?? 0;
    final lsSuffix = (solverRmsErrorMm != null)
        ? ' · RMS ${solverRmsErrorMm.toStringAsFixed(1)} mm'
        : '';
    if (d02 != null && d13 != null && diagDiffMm != null) {
      if (diagDiffMm <= diagTol && oppDiff > toleranceMm) {
        squarenessStatus = RoomSquarenessStatus.irregularPolygon;
        squarenessTitle = 'Fuori squadro / Irregolare';
        squarenessDetail = 'Diagonali simili (Δ $diagDiffMm mm) ma lati diversi$lsSuffix';
      } else if (diagDiffMm > diagTol || maxAngleDev > 0.8 || oppDiff > toleranceMm) {
        squarenessStatus = RoomSquarenessStatus.outOfSquare;
        squarenessTitle = 'Fuori squadro';
        squarenessDetail =
            'Δ diag $diagDiffMm mm · dev ${maxAngleDev.toStringAsFixed(1)}°$lsSuffix';
      } else {
        squarenessStatus = RoomSquarenessStatus.squared;
        squarenessTitle = 'Locale in squadro';
        squarenessDetail =
            'D1 ≈ D2 (Δ $diagDiffMm mm)$lsSuffix';
      }
    } else if (maxAngleDev > 0.8 || oppDiff > toleranceMm) {
      squarenessStatus = RoomSquarenessStatus.outOfSquare;
      squarenessTitle = 'Possibile fuori squadro';
      squarenessDetail = 'Scostamento ${maxAngleDev.toStringAsFixed(1)}°$lsSuffix';
    } else {
      squarenessStatus = RoomSquarenessStatus.singleDiagonalOk;
      squarenessTitle = 'Geometria bloccata (1 diag)';
      squarenessDetail = 'Angoli coerenti con 90°$lsSuffix';
    }
  } else {
    final rmsPart = solverRmsErrorMm != null
        ? ' · RMS ${solverRmsErrorMm.toStringAsFixed(1)} mm'
        : '';
    squarenessStatus = RoomSquarenessStatus.complexRigid;
    squarenessTitle = 'Poligono $n lati risolto';
    squarenessDetail =
        'Area ${areaSqm.toStringAsFixed(2)} m² · dev max ${maxAngleDev.toStringAsFixed(1)}°$rmsPart';
  }

  return SolvedRoomPolygon(
    vertices: vertices,
    wallLengthsM: wallLengthsM,
    hasUnmeasuredWalls: hasUnmeasuredWalls,
    isEstimatedGeometry: isEstimatedGeometry,
    anglesDeg: anglesDeg,
    areaSqm: areaSqm,
    perimeterM: perimeterM,
    squarenessStatus: squarenessStatus,
    squarenessTitle: squarenessTitle,
    squarenessDetail: squarenessDetail,
    diagDiffMm: diagDiffMm,
    oppositeWallsDiffMm: oppositeWallsDiffMm,
    maxAngleDeviationDeg: maxAngleDev,
    usedDiagonalsCount: validDiagCount,
    requiredDiagonalsForRigidity: requiredForRigidity,
    solverMethod: solverMethod,
    solverRmsErrorMm: solverRmsErrorMm,
    solverMaxErrorMm: solverMaxErrorMm,
    solverConstraintsCount: lsConstraints.length,
    solverIterations: solverIterations,
    usedDijkstraOrdering: usedDijkstraOrdering,
  );
}

class OutwardWallFrame {
  final int wallIndex;
  final Point2D innerA;
  final Point2D innerB;
  final Point2D outerA;
  final Point2D outerB;
  final double lengthM;
  final double thicknessM;
  final double endThicknessM;
  final double ux;
  final double uy;
  final double outX;
  final double outY;
  final double inX;
  final double inY;

  const OutwardWallFrame({
    required this.wallIndex,
    required this.innerA,
    required this.innerB,
    required this.outerA,
    required this.outerB,
    required this.lengthM,
    required this.thicknessM,
    double? endThicknessM,
    required this.ux,
    required this.uy,
    required this.outX,
    required this.outY,
    required this.inX,
    required this.inY,
  }) : endThicknessM = endThicknessM ?? thicknessM;

  double get startThicknessM => thicknessM;
  double get averageThicknessM => (thicknessM + endThicknessM) * 0.5;
  bool get isVariableThickness => (thicknessM - endThicknessM).abs() > 1e-4;

  double thicknessAtM(double distM) {
    if (!isVariableThickness || lengthM <= 1e-6) return thicknessM;
    final t = (distM / lengthM).clamp(0.0, 1.0);
    return thicknessM + (endThicknessM - thicknessM) * t;
  }

  Point2D outerPointAtM(double distM) {
    final t = thicknessAtM(distM);
    return Point2D(
      innerA.x + ux * distM + outX * t,
      innerA.y + uy * distM + outY * t,
    );
  }

  Point2D wallPointAtFraction(double distM, double depthFraction) {
    final t = thicknessAtM(distM) * depthFraction;
    return Point2D(
      innerA.x + ux * distM + outX * t,
      innerA.y + uy * distM + outY * t,
    );
  }
}

({List<double> startM, List<double> endM}) extractRoomWallThicknesses(
  InternalRoom room,
) {
  final defT = double.parse(defaultWallThicknessM);
  final startM = <double>[];
  final endM = <double>[];
  for (final w in room.walls) {
    final sT = parseNumericMeasureM(w.thicknessM) ?? defT;
    final eT = (w.endThicknessM != null && w.endThicknessM!.trim().isNotEmpty)
        ? (parseNumericMeasureM(w.endThicknessM) ?? sT)
        : sT;
    startM.add(sT);
    endM.add(eT);
  }
  return (startM: startM, endM: endM);
}

Point2D? _intersectLines(
  Point2D p1,
  double d1x,
  double d1y,
  Point2D p2,
  double d2x,
  double d2y,
) {
  final denom = d1x * d2y - d1y * d2x;
  if (denom.abs() < 1e-6) return null;
  final dx = p2.x - p1.x;
  final dy = p2.y - p1.y;
  final t = (dx * d2y - dy * d2x) / denom;
  return Point2D(p1.x + t * d1x, p1.y + t * d1y);
}

List<OutwardWallFrame> computeOutwardEdgeFrames(
  List<Point2D> vertices,
  List<double> wallThicknessesM, {
  List<double>? wallEndThicknessesM,
}) {
  final n = vertices.length;
  if (n < 3) return [];

  double signedArea2 = 0;
  for (int i = 0; i < n; i++) {
    final a = vertices[i];
    final b = vertices[(i + 1) % n];
    signedArea2 += a.x * b.y - b.x * a.y;
  }
  final outwardSign = signedArea2 >= 0 ? 1.0 : -1.0;

  final rawEdges = List.generate(n, (i) {
    final a = vertices[i];
    final b = vertices[(i + 1) % n];
    final dx = b.x - a.x;
    final dy = b.y - a.y;
    final len = _hypot(dx, dy);
    final ux = len > 1e-9 ? dx / len : 1.0;
    final uy = len > 1e-9 ? dy / len : 0.0;
    final outX = outwardSign * uy;
    final outY = -outwardSign * ux;
    final tStart =
        math.max(0.05, i < wallThicknessesM.length ? wallThicknessesM[i] : 0.3);
    final tEnd = math.max(
      0.05,
      (wallEndThicknessesM != null && i < wallEndThicknessesM.length)
          ? wallEndThicknessesM[i]
          : tStart,
    );
    final shiftA = Point2D(a.x + outX * tStart, a.y + outY * tStart);
    final shiftB = Point2D(b.x + outX * tEnd, b.y + outY * tEnd);
    final odx = shiftB.x - shiftA.x;
    final ody = shiftB.y - shiftA.y;
    final oLen = _hypot(odx, ody);
    final uxOuter = oLen > 1e-9 ? odx / oLen : ux;
    final uyOuter = oLen > 1e-9 ? ody / oLen : uy;
    return (
      a: a,
      b: b,
      len: len,
      ux: ux,
      uy: uy,
      uxOuter: uxOuter,
      uyOuter: uyOuter,
      outX: outX,
      outY: outY,
      tStart: tStart,
      tEnd: tEnd,
      shiftA: shiftA,
      shiftB: shiftB,
    );
  });

  final outerCorners = <Point2D>[];
  for (int i = 0; i < n; i++) {
    final prev = rawEdges[(i - 1 + n) % n];
    final curr = rawEdges[i];
    final inter = _intersectLines(
      prev.shiftA,
      prev.uxOuter,
      prev.uyOuter,
      curr.shiftA,
      curr.uxOuter,
      curr.uyOuter,
    );
    final maxMiter =
        math.max(math.max(prev.tStart, prev.tEnd), math.max(curr.tStart, curr.tEnd)) *
            3.0;
    if (inter != null && _dist2d(inter, curr.a) <= maxMiter) {
      outerCorners.add(inter);
    } else {
      outerCorners.add(Point2D(
        (prev.shiftB.x + curr.shiftA.x) / 2.0,
        (prev.shiftB.y + curr.shiftA.y) / 2.0,
      ));
    }
  }

  return List.generate(n, (i) {
    final e = rawEdges[i];
    return OutwardWallFrame(
      wallIndex: i,
      innerA: e.a,
      innerB: e.b,
      outerA: outerCorners[i],
      outerB: outerCorners[(i + 1) % n],
      lengthM: e.len,
      thicknessM: e.tStart,
      endThicknessM: e.tEnd,
      ux: e.ux,
      uy: e.uy,
      outX: e.outX,
      outY: e.outY,
      inX: -e.outX,
      inY: -e.outY,
    );
  });
}

({double dist, double t, Point2D proj, double distFromStartM})
    projectPointOntoSegment(Point2D p, Point2D a, Point2D b) {
  final dx = b.x - a.x;
  final dy = b.y - a.y;
  final lenSq = dx * dx + dy * dy;
  if (lenSq < 1e-12) {
    return (dist: _dist2d(p, a), t: 0.0, proj: a, distFromStartM: 0.0);
  }
  final dot = (p.x - a.x) * dx + (p.y - a.y) * dy;
  final t = (dot / lenSq).clamp(0.0, 1.0).toDouble();
  final proj = Point2D(a.x + t * dx, a.y + t * dy);
  final len = math.sqrt(lenSq);
  return (dist: _dist2d(p, proj), t: t, proj: proj, distFromStartM: t * len);
}

enum WallDimensionSpanKind { leftJamb, pillar, rightJamb, openingWidth }

class WallDimensionSpan {
  final String id;
  final WallDimensionSpanKind kind;
  final double startM;
  final double endM;
  final double lengthM;
  final String label;
  final String? leftOpeningId;
  final String? rightOpeningId;
  final String? openingId;

  const WallDimensionSpan({
    required this.id,
    required this.kind,
    required this.startM,
    required this.endM,
    required this.lengthM,
    required this.label,
    this.leftOpeningId,
    this.rightOpeningId,
    this.openingId,
  });
}

class ResolvedWallOpening {
  final String id;
  final OpeningKind kind;
  final bool isPortafinestra;
  final String label;
  final double offsetM;
  final double widthM;
  final String heightM;
  final String sillHeightM;
  final OpeningHingeSide hingeSide;
  final OpeningSwingSide swingSide;
  final bool fromCadOpening;

  const ResolvedWallOpening({
    required this.id,
    required this.kind,
    this.isPortafinestra = false,
    required this.label,
    required this.offsetM,
    required this.widthM,
    this.heightM = '',
    this.sillHeightM = '',
    this.hingeSide = OpeningHingeSide.left,
    this.swingSide = OpeningSwingSide.inward,
    required this.fromCadOpening,
  });
}

/// Resolves wall openings in exact metric scale from either CAD openings (`wall.openings`)
/// or, as fallback, measured opening segments inside the wall chain (`wall.segments`).
List<ResolvedWallOpening> resolveWallOpeningsForRender(
  InternalWall wall,
  double wallLengthM,
) {
  final safeWallLen = wallLengthM > 0.05 ? wallLengthM : 0.0;
  if (safeWallLen <= 0.0) return const [];

  if (wall.openings.isNotEmpty) {
    final sorted = sortWallOpenings(wall.openings);
    return sorted.map((op) {
      final rawW = parseNumericMeasureM(op.widthM) ?? 0.8;
      final w = math.min(safeWallLen, math.max(0.05, rawW));
      final safeOffset = op.offsetM.isFinite ? op.offsetM : 0.0;
      final start = safeOffset.clamp(0.0, math.max(0.0, safeWallLen - w)).toDouble();
      return ResolvedWallOpening(
        id: op.id,
        kind: op.kind,
        isPortafinestra: false,
        label: op.label,
        offsetM: start,
        widthM: w,
        heightM: op.heightM,
        sillHeightM: op.sillHeightM,
        hingeSide: op.hingeSide,
        swingSide: op.swingSide,
        fromCadOpening: true,
      );
    }).toList();
  }

  // Fallback: project measured WallSegmentKind.apertura items in true metric scale
  final segs = wall.segments;
  if (segs.isEmpty) return const [];

  final hasMeasuredWallBefore = segs.any((s) {
    if (s.kind != WallSegmentKind.muro) return false;
    return parseNumericMeasureM(s.lengthM) != null;
  });

  final measuredOpenings = <WallSegment>[];
  for (final s in segs) {
    if (s.kind == WallSegmentKind.apertura) {
      final m = parseNumericMeasureM(s.lengthM);
      if (m != null && m > 0) {
        measuredOpenings.add(s);
      }
    }
  }
  if (measuredOpenings.isEmpty) return const [];

  final result = <ResolvedWallOpening>[];
  if (!hasMeasuredWallBefore) {
    // Only opening width(s) entered so far: keep exact width in meters and center cleanly on wall.
    final totalOpenW = measuredOpenings.fold<double>(
      0.0,
      (sum, s) => sum + (parseNumericMeasureM(s.lengthM) ?? 0.8),
    );
    final gap = math.max(
      0.0,
      (safeWallLen - math.min(safeWallLen, totalOpenW)) /
          (measuredOpenings.length + 1),
    );
    double cursor = gap;
    for (final s in measuredOpenings) {
      final rawW = parseNumericMeasureM(s.lengthM) ?? 0.8;
      final w = math.min(safeWallLen, math.max(0.05, rawW));
      final start = cursor.clamp(0.0, math.max(0.0, safeWallLen - w)).toDouble();
      final isDoor = s.openingType == OpeningType.porta;
      final isPf = s.openingType == OpeningType.portafinestra;
      result.add(ResolvedWallOpening(
        id: s.id,
        kind: isDoor ? OpeningKind.porta : OpeningKind.finestra,
        isPortafinestra: isPf,
        label: s.label.trim().isNotEmpty
            ? s.label.trim()
            : (isDoor ? 'P' : (isPf ? 'PF' : 'F')),
        offsetM: start,
        widthM: w,
        heightM: s.openingHeightM,
        sillHeightM: isDoor ? '0.00' : s.sillHeightM,
        fromCadOpening: false,
      ));
      cursor = start + w + gap;
    }
    return result;
  }

  // Check whether any measured wall segment appears before the first measured opening.
  bool hasMeasuredWallBeforeFirstOpening = false;
  double trailingMeasuredSum = 0.0;
  bool seenMeasuredOpening = false;
  for (final s in segs) {
    final m = parseNumericMeasureM(s.lengthM);
    if (m == null || m <= 0) continue;
    if (s.kind == WallSegmentKind.apertura) {
      seenMeasuredOpening = true;
      trailingMeasuredSum += m;
    } else if (!seenMeasuredOpening) {
      hasMeasuredWallBeforeFirstOpening = true;
    } else {
      trailingMeasuredSum += m;
    }
  }

  double cursor = (!hasMeasuredWallBeforeFirstOpening &&
          trailingMeasuredSum > 0 &&
          trailingMeasuredSum < safeWallLen)
      ? (safeWallLen - trailingMeasuredSum)
      : 0.0;
  for (final s in segs) {
    final m = parseNumericMeasureM(s.lengthM);
    if (m == null || m <= 0) continue;
    if (s.kind == WallSegmentKind.apertura) {
      final w = math.min(safeWallLen, math.max(0.05, m));
      final start = cursor.clamp(0.0, math.max(0.0, safeWallLen - w)).toDouble();
      final isDoor = s.openingType == OpeningType.porta;
      final isPf = s.openingType == OpeningType.portafinestra;
      result.add(ResolvedWallOpening(
        id: s.id,
        kind: isDoor ? OpeningKind.porta : OpeningKind.finestra,
        isPortafinestra: isPf,
        label: s.label.trim().isNotEmpty
            ? s.label.trim()
            : (isDoor ? 'P' : (isPf ? 'PF' : 'F')),
        offsetM: start,
        widthM: w,
        heightM: s.openingHeightM,
        sillHeightM: isDoor ? '0.00' : s.sillHeightM,
        fromCadOpening: false,
      ));
    }
    cursor += m;
  }
  return result;
}

List<WallOpening> sortWallOpenings(List<WallOpening> openings) {
  final copy = [...openings];
  copy.sort((a, b) => a.offsetM.compareTo(b.offsetM));
  return copy;
}

List<WallDimensionSpan> computeWallDimensionSpans(
  double wallLengthM,
  List<WallOpening> openings,
) {
  final sorted = sortWallOpenings(openings);
  if (sorted.isEmpty || wallLengthM <= 0) return [];
  final spans = <WallDimensionSpan>[];
  double cursor = 0.0;

  for (int idx = 0; idx < sorted.length; idx++) {
    final op = sorted[idx];
    final w = parseNumericMeasureM(op.widthM) ?? 0.8;
    final start = op.offsetM.clamp(0.0, wallLengthM).toDouble();
    final end = (start + w).clamp(start, wallLengthM).toDouble();
    final gapLen = math.max(0.0, start - cursor);

    if (idx == 0) {
      spans.add(WallDimensionSpan(
        id: 'jamb_left_${op.id}',
        kind: WallDimensionSpanKind.leftJamb,
        startM: 0.0,
        endM: start,
        lengthM: gapLen,
        label: 'Spalletta SX',
        rightOpeningId: op.id,
      ));
    } else {
      final prev = sorted[idx - 1];
      spans.add(WallDimensionSpan(
        id: 'pillar_${prev.id}_${op.id}',
        kind: WallDimensionSpanKind.pillar,
        startM: cursor,
        endM: start,
        lengthM: gapLen,
        label: 'Pilastrino ${prev.label}-${op.label}',
        leftOpeningId: prev.id,
        rightOpeningId: op.id,
      ));
    }

    spans.add(WallDimensionSpan(
      id: 'op_width_${op.id}',
      kind: WallDimensionSpanKind.openingWidth,
      startM: start,
      endM: end,
      lengthM: end - start,
      label: op.label,
      openingId: op.id,
    ));
    cursor = end;
  }

  final lastOp = sorted.last;
  spans.add(WallDimensionSpan(
    id: 'jamb_right_${lastOp.id}',
    kind: WallDimensionSpanKind.rightJamb,
    startM: cursor,
    endM: wallLengthM,
    lengthM: math.max(0.0, wallLengthM - cursor),
    label: 'Spalletta DX',
    leftOpeningId: lastOp.id,
  ));
  return spans;
}

List<WallOpening> applyDimensionQuoteEdit(
  double wallLengthM,
  List<WallOpening> openings,
  WallDimensionSpan span,
  double newMeasureM,
) {
  final sorted = sortWallOpenings(openings);
  final val = math.max(0.0, newMeasureM);

  if (span.kind == WallDimensionSpanKind.leftJamb && span.rightOpeningId != null) {
    final idx = sorted.indexWhere((o) => o.id == span.rightOpeningId);
    if (idx == -1) return openings;
    final target = sorted[idx];
    final w = parseNumericMeasureM(target.widthM) ?? 0.8;
    final nextOp = idx + 1 < sorted.length ? sorted[idx + 1] : null;
    final maxOffset = nextOp != null
        ? math.max(0.0, nextOp.offsetM - w)
        : math.max(0.0, wallLengthM - w);
    final nextOffset = val.clamp(0.0, maxOffset).toDouble();
    return sorted
        .map((o) => o.id == target.id
            ? o.copyWith(offsetM: (nextOffset * 1000).round() / 1000)
            : o)
        .toList();
  }

  if (span.kind == WallDimensionSpanKind.rightJamb && span.leftOpeningId != null) {
    final idx = sorted.indexWhere((o) => o.id == span.leftOpeningId);
    if (idx == -1) return openings;
    final target = sorted[idx];
    final w = parseNumericMeasureM(target.widthM) ?? 0.8;
    final prevOp = idx > 0 ? sorted[idx - 1] : null;
    final minOffset = prevOp != null
        ? prevOp.offsetM + (parseNumericMeasureM(prevOp.widthM) ?? 0.8)
        : 0.0;
    final maxOffset = math.max(minOffset, wallLengthM - w);
    final nextOffset = (wallLengthM - val - w).clamp(minOffset, maxOffset).toDouble();
    return sorted
        .map((o) => o.id == target.id
            ? o.copyWith(offsetM: (nextOffset * 1000).round() / 1000)
            : o)
        .toList();
  }

  if (span.kind == WallDimensionSpanKind.pillar &&
      span.leftOpeningId != null &&
      span.rightOpeningId != null) {
    final leftIdx = sorted.indexWhere((o) => o.id == span.leftOpeningId);
    final rightIdx = sorted.indexWhere((o) => o.id == span.rightOpeningId);
    if (leftIdx == -1 || rightIdx == -1) return openings;
    final leftOp = sorted[leftIdx];
    final rightOp = sorted[rightIdx];
    final wLeft = parseNumericMeasureM(leftOp.widthM) ?? 0.8;
    final wRight = parseNumericMeasureM(rightOp.widthM) ?? 0.8;
    final nextAfterRight =
        rightIdx + 1 < sorted.length ? sorted[rightIdx + 1] : null;
    final maxRightOffset = nextAfterRight != null
        ? math.max(0.0, nextAfterRight.offsetM - wRight)
        : math.max(0.0, wallLengthM - wRight);
    final desiredRightOffset = leftOp.offsetM + wLeft + val;

    if (desiredRightOffset <= maxRightOffset + 1e-6) {
      final clamped = math.min(maxRightOffset, desiredRightOffset);
      return sorted
          .map((o) => o.id == rightOp.id
              ? o.copyWith(offsetM: (clamped * 1000).round() / 1000)
              : o)
          .toList();
    }

    final prevBeforeLeft = leftIdx > 0 ? sorted[leftIdx - 1] : null;
    final minLeftOffset = prevBeforeLeft != null
        ? prevBeforeLeft.offsetM +
            (parseNumericMeasureM(prevBeforeLeft.widthM) ?? 0.8)
        : 0.0;
    final nextLeftOffset = (maxRightOffset - val - wLeft)
        .clamp(minLeftOffset, math.max(minLeftOffset, leftOp.offsetM))
        .toDouble();
    return sorted.map((o) {
      if (o.id == rightOp.id) {
        return o.copyWith(offsetM: (maxRightOffset * 1000).round() / 1000);
      }
      if (o.id == leftOp.id) {
        return o.copyWith(offsetM: (nextLeftOffset * 1000).round() / 1000);
      }
      return o;
    }).toList();
  }

  return openings;
}

/// Synchronizes `wall.segments` (used by "Verifica misure parziali") from
/// CAD-placed `wall.openings` whenever openings are dropped, moved, resized,
/// quote-edited or deleted in `Pianta: Porte, Finestre & Spessori`.
List<WallSegment> syncWallSegmentsFromOpenings(
  InternalWall wall, {
  double? fallbackLengthM,
}) {
  final wallLenM = parseNumericMeasureM(wall.totalLengthM) ??
      ((fallbackLengthM != null && fallbackLengthM > 0.05)
          ? fallbackLengthM
          : 0.0);
  final sortedOps = sortWallOpenings(wall.openings);

  if (sortedOps.isEmpty) {
    final existingMuro = wall.segments
        .where((s) => s.kind == WallSegmentKind.muro)
        .cast<WallSegment?>()
        .firstWhere((_) => true, orElse: () => null);
    return [
      WallSegment(
        id: existingMuro?.id ?? makeInternalId('seg'),
        kind: WallSegmentKind.muro,
        label: 'M1 (Totale muro)',
        lengthM: wall.totalLengthM.trim().isNotEmpty
            ? wall.totalLengthM
            : (wallLenM > 0 ? wallLenM.toStringAsFixed(3) : ''),
        screenImgPath: existingMuro?.screenImgPath ?? wall.totalScreenImgPath,
        notes: existingMuro?.notes ?? '',
      ),
    ];
  }

  final oldSegById = <String, WallSegment>{
    for (final s in wall.segments) s.id: s,
  };
  final oldMuros =
      wall.segments.where((s) => s.kind == WallSegmentKind.muro).toList();
  final oldOpenings =
      wall.segments.where((s) => s.kind == WallSegmentKind.apertura).toList();

  final spans = wallLenM > 0.05
      ? computeWallDimensionSpans(wallLenM, sortedOps)
      : const <WallDimensionSpan>[];

  final nextSegs = <WallSegment>[];
  int muroIdx = 0;

  WallSegment buildOpeningSeg(WallOpening op, double widthVal) {
    final prevOpSeg = oldSegById['seg_${op.id}'] ??
        oldOpenings.cast<WallSegment?>().firstWhere(
              (s) =>
                  s != null &&
                  s.label.trim().toLowerCase() == op.label.trim().toLowerCase(),
              orElse: () => null,
            );
    final opType = op.kind == OpeningKind.porta
        ? OpeningType.porta
        : (prevOpSeg?.openingType == OpeningType.portafinestra
            ? OpeningType.portafinestra
            : OpeningType.finestra);
    return WallSegment(
      id: prevOpSeg?.id ?? 'seg_${op.id}',
      kind: WallSegmentKind.apertura,
      openingType: opType,
      label: op.label.trim().isNotEmpty
          ? op.label.trim()
          : (op.kind == OpeningKind.porta ? 'Porta' : 'Finestra'),
      lengthM: widthVal.toStringAsFixed(3),
      openingHeightM: op.heightM,
      sillHeightM: op.kind == OpeningKind.porta ? '0.00' : op.sillHeightM,
      screenImgPath: prevOpSeg?.screenImgPath,
      openingPhotoPath: prevOpSeg?.openingPhotoPath ?? op.detailPhotoPath,
      notes: (prevOpSeg?.notes ?? '').isNotEmpty
          ? prevOpSeg!.notes
          : op.detailNotes,
    );
  }

  if (spans.isNotEmpty) {
    for (final sp in spans) {
      if (sp.kind == WallDimensionSpanKind.openingWidth &&
          sp.openingId != null) {
        final op = sortedOps.firstWhere(
          (o) => o.id == sp.openingId,
          orElse: () => sortedOps.first,
        );
        final w = parseNumericMeasureM(op.widthM) ?? sp.lengthM;
        nextSegs.add(buildOpeningSeg(op, w));
      } else {
        if (sp.lengthM < 0.001) continue;
        muroIdx++;
        final prevMuro =
            muroIdx - 1 < oldMuros.length ? oldMuros[muroIdx - 1] : null;
        nextSegs.add(WallSegment(
          id: prevMuro?.id ?? 'seg_muro_${wall.id}_$muroIdx',
          kind: WallSegmentKind.muro,
          label: 'M$muroIdx (${sp.label})',
          lengthM: sp.lengthM.toStringAsFixed(3),
          screenImgPath: prevMuro?.screenImgPath,
          notes: prevMuro?.notes ?? '',
        ));
      }
    }
  } else {
    for (final op in sortedOps) {
      muroIdx++;
      final prevMuro =
          muroIdx - 1 < oldMuros.length ? oldMuros[muroIdx - 1] : null;
      nextSegs.add(WallSegment(
        id: prevMuro?.id ?? 'seg_muro_${wall.id}_$muroIdx',
        kind: WallSegmentKind.muro,
        label: 'M$muroIdx',
        lengthM: '',
        screenImgPath: prevMuro?.screenImgPath,
        notes: prevMuro?.notes ?? '',
      ));
      final w = parseNumericMeasureM(op.widthM) ?? 0.8;
      nextSegs.add(buildOpeningSeg(op, w));
    }
    muroIdx++;
    final lastMuro =
        muroIdx - 1 < oldMuros.length ? oldMuros[muroIdx - 1] : null;
    nextSegs.add(WallSegment(
      id: lastMuro?.id ?? 'seg_muro_${wall.id}_$muroIdx',
      kind: WallSegmentKind.muro,
      label: 'M$muroIdx',
      lengthM: '',
      screenImgPath: lastMuro?.screenImgPath,
      notes: lastMuro?.notes ?? '',
    ));
  }

  return nextSegs;
}

double _perpendicularDistance(Point2D p, Point2D p1, Point2D p2) {
  final dx = p2.x - p1.x;
  final dy = p2.y - p1.y;
  final lenSq = dx * dx + dy * dy;
  if (lenSq == 0) return _hypot(p.x - p1.x, p.y - p1.y);
  final u = (((p.x - p1.x) * dx + (p.y - p1.y) * dy) / lenSq)
      .clamp(0.0, 1.0)
      .toDouble();
  final projX = p1.x + u * dx;
  final projY = p1.y + u * dy;
  return _hypot(p.x - projX, p.y - projY);
}

List<Point2D> simplifyPointsRDP(List<Point2D> points, double epsilon) {
  if (points.length <= 2) return [...points];
  double maxDist = 0;
  int index = 0;
  final last = points.length - 1;
  for (int i = 1; i < last; i++) {
    final d = _perpendicularDistance(points[i], points.first, points[last]);
    if (d > maxDist) {
      maxDist = d;
      index = i;
    }
  }
  if (maxDist > epsilon) {
    final left = simplifyPointsRDP(points.sublist(0, index + 1), epsilon);
    final right = simplifyPointsRDP(points.sublist(index), epsilon);
    return [...left.take(left.length - 1), ...right];
  }
  return [points.first, points[last]];
}

List<RoomSketchVertex> normalizeFreehandStrokeToVertices(
  List<Point2D> rawPoints,
  double canvasWidth,
  double canvasHeight,
) {
  final width = math.max(100.0, canvasWidth);
  final height = math.max(100.0, canvasHeight);

  final filtered = <Point2D>[];
  for (final pt in rawPoints) {
    if (filtered.isEmpty || _dist2d(pt, filtered.last) >= 4.0) {
      filtered.add(pt);
    }
  }
  if (filtered.length < 8) return getDefaultRectangularVertices();

  if (_dist2d(filtered.last, filtered.first) > 8.0) {
    filtered.add(filtered.first);
  }

  double minX = double.infinity;
  double maxX = double.negativeInfinity;
  double minY = double.infinity;
  double maxY = double.negativeInfinity;
  for (final p in filtered) {
    if (p.x < minX) minX = p.x;
    if (p.x > maxX) maxX = p.x;
    if (p.y < minY) minY = p.y;
    if (p.y > maxY) maxY = p.y;
  }
  final spanX = maxX - minX;
  final spanY = maxY - minY;
  if (spanX < 35 || spanY < 35) return getDefaultRectangularVertices();

  final diag = _hypot(spanX, spanY);
  double eps = math.max(15.0, diag * 0.05);
  var simplified = simplifyPointsRDP(filtered, eps);

  int attempts = 0;
  while (simplified.length > 10 && attempts < 5) {
    eps *= 1.35;
    simplified = simplifyPointsRDP(filtered, eps);
    attempts += 1;
  }

  if (simplified.length > 1 && _dist2d(simplified.first, simplified.last) < 25.0) {
    simplified.removeLast();
  }

  var verts = [...simplified];
  bool changed = true;
  int loops = 0;
  while (changed && verts.length > 3 && loops < 5) {
    changed = false;
    loops += 1;
    final nextVerts = <Point2D>[];
    final n = verts.length;
    for (int i = 0; i < n; i++) {
      final prev = verts[(i - 1 + n) % n];
      final curr = verts[i];
      final next = verts[(i + 1) % n];
      final v1x = curr.x - prev.x;
      final v1y = curr.y - prev.y;
      final v2x = next.x - curr.x;
      final v2y = next.y - curr.y;
      final m1 = _hypot(v1x, v1y);
      final m2 = _hypot(v2x, v2y);
      if (m1 < 10 || m2 < 10) {
        changed = true;
        continue;
      }
      final dot = ((v1x * v2x + v1y * v2y) / (m1 * m2)).clamp(-1.0, 1.0).toDouble();
      final angleTurnDeg = (math.acos(dot) * 180.0) / math.pi;
      if (angleTurnDeg < 24.0) {
        changed = true;
        continue;
      }
      nextVerts.add(curr);
    }
    if (nextVerts.length >= 3) {
      verts = nextVerts;
    }
  }

  if (verts.length < 3) return getDefaultRectangularVertices();

  double area = 0;
  for (int i = 0; i < verts.length; i++) {
    final a = verts[i];
    final b = verts[(i + 1) % verts.length];
    area += a.x * b.y - b.x * a.y;
  }
  if (area < 0) {
    verts = verts.reversed.toList();
  }

  int bestIdx = 0;
  double minScore = double.infinity;
  for (int i = 0; i < verts.length; i++) {
    final score = verts[i].y * 1.5 + verts[i].x;
    if (score < minScore) {
      minScore = score;
      bestIdx = i;
    }
  }
  if (bestIdx > 0) {
    verts = [...verts.sublist(bestIdx), ...verts.sublist(0, bestIdx)];
  }

  return List.generate(verts.length, (idx) {
    final pt = verts[idx];
    final label = String.fromCharCode(65 + (idx % 26));
    final xPct =
        (((pt.x / width) * 100.0).clamp(5.0, 95.0) * 10.0).round() / 10.0;
    final yPct =
        (((pt.y / height) * 100.0).clamp(5.0, 95.0) * 10.0).round() / 10.0;
    return RoomSketchVertex(
      id: makeInternalId('vx'),
      label: label,
      xPct: xPct,
      yPct: yPct,
    );
  });
}

Future<Uint8List?> renderRoomSchematicPlanPng(
  InternalRoom room,
  String floorName, [
  List<RoomPassage> passages = const [],
]) async {
  final solved = solveRoomPolygon(room);
  final verts = solved.vertices;
  if (verts.length < 3) return null;

  const width = 960.0;
  const height = 700.0;
  final recorder = ui.PictureRecorder();
  final canvas = Canvas(recorder);

  canvas.drawRect(
    const Rect.fromLTWH(0, 0, width, height),
    Paint()..color = Colors.white,
  );

  final gridPaint = Paint()
    ..color = const Color(0xFFF1EFEA)
    ..strokeWidth = 1;
  for (double gx = 40; gx < width; gx += 40) {
    canvas.drawLine(Offset(gx, 72), Offset(gx, height - 60), gridPaint);
  }
  for (double gy = 80; gy < height - 60; gy += 40) {
    canvas.drawLine(Offset(30, gy), Offset(width - 30, gy), gridPaint);
  }

  canvas.drawRect(
    const Rect.fromLTWH(0, 0, width, 64),
    Paint()..color = const Color(0xFF26282C),
  );
  canvas.drawRect(
    const Rect.fromLTWH(0, 61, width, 3),
    Paint()..color = const Color(0xFFE30613),
  );

  void paintText(
    String text,
    Offset pos,
    TextStyle style, {
    TextAlign align = TextAlign.left,
    bool centerOrigin = false,
  }) {
    final tp = TextPainter(
      text: TextSpan(text: text, style: style),
      textDirection: TextDirection.ltr,
      textAlign: align,
    )..layout();
    final dx = centerOrigin ? pos.dx - tp.width / 2 : pos.dx;
    final dy = centerOrigin ? pos.dy - tp.height / 2 : pos.dy - tp.height / 2;
    tp.paint(canvas, Offset(dx, dy));
  }

  paintText(
    '$floorName — ${room.name}',
    const Offset(24, 24),
    const TextStyle(
      color: Colors.white,
      fontSize: 21,
      fontWeight: FontWeight.w800,
    ),
  );

  final subParts = [
    'Sup.: ${solved.areaSqm.toStringAsFixed(2)} m²',
    'Perim.: ${solved.perimeterM.toStringAsFixed(2)} m',
    if (room.ceilingHeightM.trim().isNotEmpty)
      'H locale: ${room.ceilingHeightM.trim()} m',
    solved.isEstimatedGeometry
        ? 'SCHEMA INDICATIVO (manca diagonale/lato)'
        : solved.solverMethod == PolygonSolverMethod.leastSquares
            ? 'MINIMI QUADRATI${solved.solverRmsErrorMm != null ? " (RMS ${solved.solverRmsErrorMm!.toStringAsFixed(1)} mm)" : ""}'
            : 'RILIEVO TRIANGOLATO',
  ];
  paintText(
    subParts.join('  ·  '),
    const Offset(24, 46),
    const TextStyle(
      color: Color(0xFFD6D3D1),
      fontSize: 13.5,
      fontWeight: FontWeight.w500,
    ),
  );

  final thickLists = extractRoomWallThicknesses(room);
  final wallFrames = computeOutwardEdgeFrames(
    verts,
    thickLists.startM,
    wallEndThicknessesM: thickLists.endM,
  );

  double minX = double.infinity;
  double maxX = double.negativeInfinity;
  double minY = double.infinity;
  double maxY = double.negativeInfinity;
  for (final f in wallFrames) {
    for (final p in [f.innerA, f.innerB, f.outerA, f.outerB]) {
      if (p.x < minX) minX = p.x;
      if (p.x > maxX) maxX = p.x;
      if (p.y < minY) minY = p.y;
      if (p.y > maxY) maxY = p.y;
    }
  }
  if (!minX.isFinite) {
    for (final p in verts) {
      if (p.x < minX) minX = p.x;
      if (p.x > maxX) maxX = p.x;
      if (p.y < minY) minY = p.y;
      if (p.y > maxY) maxY = p.y;
    }
  }
  final spanX = math.max(0.5, maxX - minX);
  final spanY = math.max(0.5, maxY - minY);
  const padX = 135.0;
  const padTop = 125.0;
  const padBottom = 110.0;
  final scale = math.min(
    (width - padX * 2) / spanX,
    (height - padTop - padBottom) / spanY,
  );
  final offsetX = (width - spanX * scale) / 2 - minX * scale;
  final offsetY =
      padTop + (height - padTop - padBottom - spanY * scale) / 2 - minY * scale;

  Offset toPx(Point2D p) => Offset(p.x * scale + offsetX, p.y * scale + offsetY);

  final canvasVerts = verts.map(toPx).toList();

  final polyPath = Path()..moveTo(canvasVerts.first.dx, canvasVerts.first.dy);
  for (final p in canvasVerts.skip(1)) {
    polyPath.lineTo(p.dx, p.dy);
  }
  polyPath.close();

  final isWarnStatus =
      solved.squarenessStatus == RoomSquarenessStatus.outOfSquare ||
          solved.squarenessStatus == RoomSquarenessStatus.irregularPolygon;
  canvas.drawPath(
    polyPath,
    Paint()
      ..color = isWarnStatus
          ? const Color(0xFFEA580C).withAlpha(22)
          : const Color(0xFF6E8B6B).withAlpha(24),
  );

  for (final diag in room.diagonals) {
    if (diag.fromVertexIndex >= canvasVerts.length ||
        diag.toVertexIndex >= canvasVerts.length) {
      continue;
    }
    final a = canvasVerts[diag.fromVertexIndex];
    final b = canvasVerts[diag.toVertexIndex];
    final dx = b.dx - a.dx;
    final dy = b.dy - a.dy;
    final d = _hypot(dx, dy);
    if (d > 1) {
      const dash = 8.0;
      const gap = 6.0;
      double cur = 0;
      final dPaint = Paint()
        ..color = const Color(0xFF2563EB)
        ..strokeWidth = 2;
      while (cur < d) {
        final t1 = cur / d;
        final t2 = math.min(cur + dash, d) / d;
        canvas.drawLine(
          Offset(a.dx + dx * t1, a.dy + dy * t1),
          Offset(a.dx + dx * t2, a.dy + dy * t2),
          dPaint,
        );
        cur += dash + gap;
      }
    }
    final len = parseNumericMeasureM(diag.lengthM);
    final label =
        '${diag.code} (${len != null ? "${len.toStringAsFixed(3)} m" : "—"})';
    final mx = (a.dx + b.dx) / 2;
    final my = (a.dy + b.dy) / 2;
    final tp = TextPainter(
      text: TextSpan(
        text: label,
        style: const TextStyle(
          color: Color(0xFF1D4ED8),
          fontSize: 12.5,
          fontWeight: FontWeight.w700,
        ),
      ),
      textDirection: TextDirection.ltr,
    )..layout();
    final rect = Rect.fromCenter(
      center: Offset(mx, my),
      width: tp.width + 12,
      height: 22,
    );
    canvas.drawRect(rect, Paint()..color = Colors.white.withAlpha(240));
    canvas.drawRect(
      rect,
      Paint()
        ..color = const Color(0xFF2563EB)
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1,
    );
    tp.paint(canvas, Offset(mx - tp.width / 2, my - tp.height / 2));
  }

  final cx = canvasVerts.fold<double>(0, (s, p) => s + p.dx) / canvasVerts.length;
  final cy = canvasVerts.fold<double>(0, (s, p) => s + p.dy) / canvasVerts.length;

  for (int idx = 0; idx < room.walls.length && idx < canvasVerts.length; idx++) {
    final wall = room.walls[idx];
    final p1 = canvasVerts[idx];
    final p2 = canvasVerts[(idx + 1) % canvasVerts.length];
    final ev = evaluateWallChain(wall);
    final hasWarn = ev.status == WallClosureStatus.outOfTolerance;

    if (idx < wallFrames.length) {
      final f = wallFrames[idx];
      final quad = Path()
        ..moveTo(toPx(f.innerA).dx, toPx(f.innerA).dy)
        ..lineTo(toPx(f.innerB).dx, toPx(f.innerB).dy)
        ..lineTo(toPx(f.outerB).dx, toPx(f.outerB).dy)
        ..lineTo(toPx(f.outerA).dx, toPx(f.outerA).dy)
        ..close();
      canvas.drawPath(
        quad,
        Paint()
          ..color = hasWarn
              ? const Color(0xFFFED7AA)
              : const Color(0xFFCBD5E1),
      );
      final wStroke = Paint()
        ..color = hasWarn ? const Color(0xFFEA580C) : const Color(0xFF1C1917)
        ..strokeWidth = 2.4;
      canvas.drawLine(toPx(f.innerA), toPx(f.innerB), wStroke);
      canvas.drawLine(toPx(f.outerA), toPx(f.outerB), wStroke);

      // Draw proportional doors & windows inside wall frame
      final resolvedOps = resolveWallOpeningsForRender(wall, f.lengthM);
      for (final op in resolvedOps) {
        final dA = op.offsetM;
        final dB = op.offsetM + op.widthM;
        final iA = Point2D(
            f.innerA.x + f.ux * dA, f.innerA.y + f.uy * dA);
        final iB = Point2D(
            f.innerA.x + f.ux * dB, f.innerA.y + f.uy * dB);
        final oA = f.outerPointAtM(dA);
        final oB = f.outerPointAtM(dB);

        final clearQuad = Path()
          ..moveTo(toPx(iA).dx, toPx(iA).dy)
          ..lineTo(toPx(iB).dx, toPx(iB).dy)
          ..lineTo(toPx(oB).dx, toPx(oB).dy)
          ..lineTo(toPx(oA).dx, toPx(oA).dy)
          ..close();
        canvas.drawPath(clearQuad, Paint()..color = Colors.white);

        final opColor = op.kind == OpeningKind.porta
            ? const Color(0xFFD97706)
            : const Color(0xFF0284C7);
        final opStroke = Paint()
          ..color = opColor
          ..strokeWidth = 2.0;
        canvas.drawLine(toPx(iA), toPx(oA), opStroke);
        canvas.drawLine(toPx(iB), toPx(oB), opStroke);

        if (op.kind == OpeningKind.finestra || op.isPortafinestra) {
          canvas.drawLine(toPx(iA), toPx(iB), opStroke);
          canvas.drawLine(toPx(oA), toPx(oB), opStroke);
          final g1A = f.wallPointAtFraction(dA, 0.42);
          final g1B = f.wallPointAtFraction(dB, 0.42);
          final g2A = f.wallPointAtFraction(dA, 0.58);
          final g2B = f.wallPointAtFraction(dB, 0.58);
          canvas.drawLine(toPx(g1A), toPx(g1B), opStroke);
          canvas.drawLine(toPx(g2A), toPx(g2B), opStroke);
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
          final hPx = toPx(hinge);
          final lPx = toPx(latch);
          final tPx = toPx(tip);
          canvas.drawLine(hPx, tPx, opStroke);
          final rPx = op.widthM * scale;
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
                ..color = opColor.withAlpha(170)
                ..style = PaintingStyle.stroke
                ..strokeWidth = 1.5,
            );
          }
        }
      }
    } else {
      canvas.drawLine(
        p1,
        p2,
        Paint()
          ..color = hasWarn ? const Color(0xFFEA580C) : const Color(0xFF1C1917)
          ..strokeWidth = 5
          ..strokeCap = StrokeCap.round,
      );
    }

    final mx = (p1.dx + p2.dx) / 2;
    final my = (p1.dy + p2.dy) / 2;
    var outX = mx - cx;
    var outY = my - cy;
    final outMag = math.max(1.0, _hypot(outX, outY));
    outX /= outMag;
    outY /= outMag;
    final extraOut = idx < wallFrames.length
        ? wallFrames[idx].averageThicknessM * scale + 28.0
        : 34.0;
    final lx = mx + outX * extraOut;
    final ly = my + outY * extraOut;

    final valLabel = ev.effectiveLengthM != null
        ? '${wall.code}: ${ev.effectiveLengthM!.toStringAsFixed(3)} m'
        : '${wall.code}: —';
    final subLabel = ev.deltaMm != null
        ? ' (${ev.deltaMm! >= 0 ? "+" : ""}${ev.deltaMm} mm)'
        : '';
    final fullText = '$valLabel$subLabel';

    final tp = TextPainter(
      text: TextSpan(
        text: fullText,
        style: TextStyle(
          color: hasWarn ? const Color(0xFFC2410C) : const Color(0xFF1C1917),
          fontSize: 13,
          fontWeight: FontWeight.w700,
        ),
      ),
      textDirection: TextDirection.ltr,
    )..layout();
    final rect = Rect.fromCenter(
      center: Offset(lx, ly),
      width: tp.width + 14,
      height: 24,
    );
    canvas.drawRect(
      rect,
      Paint()..color = hasWarn ? const Color(0xFFFFF7ED) : const Color(0xFFFAF9F6),
    );
    canvas.drawRect(
      rect,
      Paint()
        ..color = hasWarn ? const Color(0xFFEA580C) : const Color(0xFFA8A29E)
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.2,
    );
    tp.paint(canvas, Offset(lx - tp.width / 2, ly - tp.height / 2));
  }

  for (int idx = 0; idx < canvasVerts.length; idx++) {
    final p = canvasVerts[idx];
    canvas.drawCircle(p, 12, Paint()..color = const Color(0xFFE30613));
    canvas.drawCircle(
      p,
      12,
      Paint()
        ..color = Colors.white
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2,
    );
    paintText(
      vertexPointLabel(idx),
      p,
      const TextStyle(
        color: Colors.white,
        fontSize: 11,
        fontWeight: FontWeight.w800,
      ),
      centerOrigin: true,
    );

    if (!solved.isEstimatedGeometry && idx < solved.anglesDeg.length) {
      final tcx = cx - p.dx;
      final tcy = cy - p.dy;
      final mag = math.max(1.0, _hypot(tcx, tcy));
      final ax = p.dx + (tcx / mag) * 26;
      final ay = p.dy + (tcy / mag) * 26;
      paintText(
        '${solved.anglesDeg[idx].toStringAsFixed(1)}°',
        Offset(ax, ay),
        TextStyle(
          color: (solved.anglesDeg[idx] - 90).abs() > 0.8
              ? const Color(0xFFC2410C)
              : const Color(0xFF1D6F42),
          fontSize: 11.5,
          fontWeight: FontWeight.w700,
        ),
        centerOrigin: true,
      );
    }
  }

  canvas.drawRect(
    const Rect.fromLTWH(0, height - 56, width, 56),
    Paint()..color = const Color(0xFFF5F5F4),
  );
  canvas.drawLine(
    const Offset(0, height - 56),
    const Offset(width, height - 56),
    Paint()
      ..color = const Color(0xFFD6D3D1)
      ..strokeWidth = 1,
  );
  final statusColor = isWarnStatus
      ? const Color(0xFFC2410C)
      : solved.squarenessStatus == RoomSquarenessStatus.needsDiagonal
          ? const Color(0xFFB45309)
          : const Color(0xFF1D6F42);
  paintText(
    '${solved.squarenessTitle} — ${solved.squarenessDetail}',
    const Offset(20, height - 36),
    TextStyle(color: statusColor, fontSize: 13.5, fontWeight: FontWeight.w700),
  );

  final relatedPassages = passages
      .where((p) => p.fromRoomId == room.id || p.toRoomId == room.id)
      .toList();
  paintText(
    relatedPassages.isNotEmpty
        ? 'Spessori/varchi collegati: ${relatedPassages.map((p) => "${p.openingLabel} (${p.wallThicknessM} m)").join(" · ")}'
        : 'Rilievo Interno Planimetrico — Rilievo Disto',
    const Offset(20, height - 16),
    const TextStyle(color: Color(0xFF57534E), fontSize: 12),
  );

  final pic = recorder.endRecording();
  final img = await pic.toImage(width.toInt(), height.toInt());
  final bd = await img.toByteData(format: ui.ImageByteFormat.png);
  return bd?.buffer.asUint8List();
}

OpeningJambProfile insertJambVertexAt(
  OpeningJambProfile profile,
  bool isLeft,
  int index,
  OpeningGridPoint pt,
) {
  final list = isLeft ? [...profile.leftVertices] : [...profile.rightVertices];
  if (index < 0) index = 0;
  if (index > list.length) index = list.length;

  if (index > 0 && index - 1 < list.length) {
    final prev = list[index - 1];
    if ((prev.x - pt.x).abs() < 1e-4 && (prev.y - pt.y).abs() < 1e-4) {
      return profile;
    }
  }
  if (index < list.length) {
    final next = list[index];
    if ((next.x - pt.x).abs() < 1e-4 && (next.y - pt.y).abs() < 1e-4) {
      return profile;
    }
  }

  final oldSegMap =
      isLeft ? profile.leftSegmentMeasures : profile.rightSegmentMeasures;
  list.insert(index, pt);

  final nextSegMap = <String, String>{};
  for (final e in oldSegMap.entries) {
    final sIdx = int.tryParse(e.key);
    if (sIdx == null || e.value.trim().isEmpty) continue;
    if (index == 0) {
      // Prepended: all segment indices shift by +1
      nextSegMap['${sIdx + 1}'] = e.value;
    } else if (index >= list.length - 1) {
      // Appended at end: existing segment indices unchanged
      nextSegMap['$sIdx'] = e.value;
    } else {
      // Inserted in middle: segments before index-1 unchanged; segment at index-1 split; segments from index shift +1
      if (sIdx < index - 1) {
        nextSegMap['$sIdx'] = e.value;
      } else if (sIdx >= index) {
        nextSegMap['${sIdx + 1}'] = e.value;
      }
    }
  }

  final nextSpans = <OpeningCrossSpan>[];
  for (final sp in profile.crossSpans) {
    final sideIdx = isLeft ? sp.leftVertexIndex : sp.rightVertexIndex;
    final shifted = sideIdx >= index ? sideIdx + 1 : sideIdx;
    nextSpans.add(isLeft
        ? sp.copyWith(leftVertexIndex: shifted)
        : sp.copyWith(rightVertexIndex: shifted));
  }

  return isLeft
      ? profile.copyWith(
          leftVertices: list,
          leftSegmentMeasures: nextSegMap,
          crossSpans: nextSpans,
        )
      : profile.copyWith(
          rightVertices: list,
          rightSegmentMeasures: nextSegMap,
          crossSpans: nextSpans,
        );
}

OpeningJambProfile addJambVertex(
  OpeningJambProfile profile,
  bool isLeft,
  OpeningGridPoint pt, {
  bool atStart = false,
}) {
  final list = isLeft ? profile.leftVertices : profile.rightVertices;
  if (atStart) {
    return insertJambVertexAt(profile, isLeft, 0, pt);
  } else {
    return insertJambVertexAt(profile, isLeft, list.length, pt);
  }
}

OpeningJambProfile reverseJambVertices(
  OpeningJambProfile profile,
  bool isLeft,
) {
  final list = isLeft ? [...profile.leftVertices] : [...profile.rightVertices];
  if (list.length < 2) return profile;
  final reversedList = list.reversed.toList();
  final n = list.length;
  final oldSegMap =
      isLeft ? profile.leftSegmentMeasures : profile.rightSegmentMeasures;

  final nextSegMap = <String, String>{};
  for (final e in oldSegMap.entries) {
    final sIdx = int.tryParse(e.key);
    if (sIdx == null || e.value.trim().isEmpty) continue;
    final newSIdx = (n - 2) - sIdx;
    if (newSIdx >= 0 && newSIdx < n - 1) {
      nextSegMap['$newSIdx'] = e.value;
    }
  }

  final nextSpans = <OpeningCrossSpan>[];
  for (final sp in profile.crossSpans) {
    final sideIdx = isLeft ? sp.leftVertexIndex : sp.rightVertexIndex;
    final newSideIdx = (n - 1) - sideIdx;
    nextSpans.add(isLeft
        ? sp.copyWith(leftVertexIndex: newSideIdx)
        : sp.copyWith(rightVertexIndex: newSideIdx));
  }

  return isLeft
      ? profile.copyWith(
          leftVertices: reversedList,
          leftSegmentMeasures: nextSegMap,
          crossSpans: nextSpans,
        )
      : profile.copyWith(
          rightVertices: reversedList,
          rightSegmentMeasures: nextSegMap,
          crossSpans: nextSpans,
        );
}

OpeningJambProfile moveJambVertex(
  OpeningJambProfile profile,
  bool isLeft,
  int index,
  OpeningGridPoint pt,
) {
  final list = isLeft ? [...profile.leftVertices] : [...profile.rightVertices];
  if (index < 0 || index >= list.length) return profile;
  list[index] = pt;
  return isLeft
      ? profile.copyWith(leftVertices: list)
      : profile.copyWith(rightVertices: list);
}

OpeningJambProfile removeJambVertexAt(
  OpeningJambProfile profile,
  bool isLeft,
  int index,
) {
  final list = isLeft ? [...profile.leftVertices] : [...profile.rightVertices];
  if (index < 0 || index >= list.length) return profile;
  final oldSegMap =
      isLeft ? profile.leftSegmentMeasures : profile.rightSegmentMeasures;
  final oldLen = list.length;
  list.removeAt(index);

  final nextSegMap = <String, String>{};
  for (final e in oldSegMap.entries) {
    final sIdx = int.tryParse(e.key);
    if (sIdx == null || e.value.trim().isEmpty) continue;
    if (index == oldLen - 1) {
      // Last vertex removed: drop final segment only.
      if (sIdx < oldLen - 2) {
        nextSegMap['$sIdx'] = e.value;
      }
    } else if (index == 0) {
      // First vertex removed: drop segment 0 and shift others down by 1.
      if (sIdx > 0) {
        nextSegMap['${sIdx - 1}'] = e.value;
      }
    } else {
      // Interior vertex removed: drop segments adjacent to vertex (index-1 and index)
      // and shift segments strictly after down by 1.
      if (sIdx < index - 1) {
        nextSegMap['$sIdx'] = e.value;
      } else if (sIdx > index) {
        nextSegMap['${sIdx - 1}'] = e.value;
      }
    }
  }

  final nextSpans = <OpeningCrossSpan>[];
  for (final sp in profile.crossSpans) {
    final sideIdx = isLeft ? sp.leftVertexIndex : sp.rightVertexIndex;
    if (sideIdx == index) continue;
    final shifted = sideIdx > index ? sideIdx - 1 : sideIdx;
    nextSpans.add(isLeft
        ? sp.copyWith(leftVertexIndex: shifted)
        : sp.copyWith(rightVertexIndex: shifted));
  }

  return isLeft
      ? profile.copyWith(
          leftVertices: list,
          leftSegmentMeasures: nextSegMap,
          crossSpans: nextSpans,
        )
      : profile.copyWith(
          rightVertices: list,
          rightSegmentMeasures: nextSegMap,
          crossSpans: nextSpans,
        );
}

OpeningJambProfile undoLastJambVertex(OpeningJambProfile profile, bool isLeft) {
  final len = isLeft ? profile.leftVertices.length : profile.rightVertices.length;
  if (len <= 0) return profile;
  return removeJambVertexAt(profile, isLeft, len - 1);
}

OpeningJambProfile setJambSegmentMeasure(
  OpeningJambProfile profile,
  bool isLeft,
  int segIndex,
  String value,
) {
  final clean = value.trim();
  final nextMap = Map<String, String>.from(
    isLeft ? profile.leftSegmentMeasures : profile.rightSegmentMeasures,
  );
  if (clean.isEmpty) {
    nextMap.remove('$segIndex');
  } else {
    nextMap['$segIndex'] = clean;
  }
  return isLeft
      ? profile.copyWith(leftSegmentMeasures: nextMap)
      : profile.copyWith(rightSegmentMeasures: nextMap);
}

OpeningJambProfile upsertJambCrossSpan(
  OpeningJambProfile profile,
  OpeningCrossSpan span,
) {
  final list = [...profile.crossSpans];
  final idx = list.indexWhere((c) => c.id == span.id);
  if (idx >= 0) {
    list[idx] = span;
  } else {
    list.add(span);
  }
  return profile.copyWith(crossSpans: list);
}

OpeningJambProfile removeJambCrossSpan(
  OpeningJambProfile profile,
  String spanId,
) {
  return profile.copyWith(
    crossSpans: profile.crossSpans.where((c) => c.id != spanId).toList(),
  );
}

Future<Uint8List?> renderOpeningJambProfilePng(
  WallOpening opening,
  String roomName,
  String wallCode,
) async {
  final jp = opening.jambProfile;
  if (jp == null || !jp.isNotEmpty) return null;

  const width = 1000.0;
  const height = 780.0;
  final recorder = ui.PictureRecorder();
  final canvas = Canvas(recorder);

  canvas.drawRect(
    const Rect.fromLTWH(0, 0, width, height),
    Paint()..color = const Color(0xFFFFFFFF),
  );

  void paintText(
    String text,
    Offset pos,
    TextStyle style, {
    bool centerOrigin = false,
  }) {
    final tp = TextPainter(
      text: TextSpan(text: text, style: style),
      textDirection: TextDirection.ltr,
    )..layout();
    final off = centerOrigin
        ? Offset(pos.dx - tp.width / 2, pos.dy - tp.height / 2)
        : pos;
    tp.paint(canvas, off);
  }

  // Header
  canvas.drawRect(
    const Rect.fromLTWH(0, 0, width, 68),
    Paint()..color = const Color(0xFF1E293B),
  );
  paintText(
    'SAGOMA LUCE ${opening.label} — $roomName ($wallCode)',
    const Offset(24, 16),
    const TextStyle(
      color: Color(0xFFFFFFFF),
      fontSize: 20,
      fontWeight: FontWeight.w800,
    ),
  );
  paintText(
    'Spalla SX (Blu): ${jp.leftVertices.length} pt  ·  Spalla DX (Arancio): ${jp.rightVertices.length} pt  ·  Quote luce/diag: ${jp.crossSpans.length}  ·  Unità: ${jp.unit}',
    const Offset(24, 42),
    const TextStyle(
      color: Color(0xFFCBD5E1),
      fontSize: 13,
      fontWeight: FontWeight.w600,
    ),
  );

  const canvasRect = Rect.fromLTWH(40, 92, width - 80, height - 166);
  canvas.drawRect(canvasRect, Paint()..color = const Color(0xFFF8FAFC));
  canvas.drawRect(
    canvasRect,
    Paint()
      ..color = const Color(0xFFCBD5E1)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.5,
  );

  // Compute grid bounds from vertices
  final allPts = [...jp.leftVertices, ...jp.rightVertices];
  double minX = 0, maxX = 12, minY = 0, maxY = 12;
  if (allPts.isNotEmpty) {
    minX = allPts.map((p) => p.x).reduce(math.min) - 2;
    maxX = allPts.map((p) => p.x).reduce(math.max) + 2;
    minY = allPts.map((p) => p.y).reduce(math.min) - 2;
    maxY = allPts.map((p) => p.y).reduce(math.max) + 2;
    if (maxX - minX < 6) {
      final cx = (minX + maxX) * 0.5;
      minX = cx - 3;
      maxX = cx + 3;
    }
    if (maxY - minY < 6) {
      final cy = (minY + maxY) * 0.5;
      minY = cy - 3;
      maxY = cy + 3;
    }
  }

  final cellPx = math.min(
    (canvasRect.width - 40) / math.max(1.0, maxX - minX),
    (canvasRect.height - 40) / math.max(1.0, maxY - minY),
  );
  final cxGrid = (minX + maxX) * 0.5;
  final cyGrid = (minY + maxY) * 0.5;
  Offset toPx(OpeningGridPoint p) => Offset(
        canvasRect.center.dx + (p.x - cxGrid) * cellPx,
        canvasRect.center.dy + (p.y - cyGrid) * cellPx,
      );

  // Grid lines
  final gridPaint = Paint()
    ..color = const Color(0xFFE2E8F0)
    ..strokeWidth = 1.0;
  for (int gx = minX.floor(); gx <= maxX.ceil(); gx++) {
    final xPx = canvasRect.center.dx + (gx - cxGrid) * cellPx;
    if (xPx >= canvasRect.left && xPx <= canvasRect.right) {
      canvas.drawLine(
        Offset(xPx, canvasRect.top),
        Offset(xPx, canvasRect.bottom),
        gridPaint,
      );
    }
  }
  for (int gy = minY.floor(); gy <= maxY.ceil(); gy++) {
    final yPx = canvasRect.center.dy + (gy - cyGrid) * cellPx;
    if (yPx >= canvasRect.top && yPx <= canvasRect.bottom) {
      canvas.drawLine(
        Offset(canvasRect.left, yPx),
        Offset(canvasRect.right, yPx),
        gridPaint,
      );
    }
  }

  // Orientation labels INTERNO / ESTERNO
  paintText(
    'INTERNO',
    Offset(canvasRect.center.dx, canvasRect.top + 18),
    const TextStyle(
      color: Color(0xFF475569),
      fontSize: 13,
      fontWeight: FontWeight.w800,
      letterSpacing: 1.8,
    ),
    centerOrigin: true,
  );
  paintText(
    'ESTERNO',
    Offset(canvasRect.center.dx, canvasRect.bottom - 18),
    const TextStyle(
      color: Color(0xFF475569),
      fontSize: 13,
      fontWeight: FontWeight.w800,
      letterSpacing: 1.8,
    ),
    centerOrigin: true,
  );

  void drawMeasureBadge(Offset pos, String txt, Color borderColor, Color textColor) {
    final tp = TextPainter(
      text: TextSpan(
        text: txt,
        style: TextStyle(
          color: textColor,
          fontSize: 12,
          fontWeight: FontWeight.w800,
        ),
      ),
      textDirection: TextDirection.ltr,
    )..layout();
    final rect = Rect.fromCenter(
      center: pos,
      width: tp.width + 12,
      height: tp.height + 6,
    );
    canvas.drawRRect(
      RRect.fromRectAndRadius(rect, const Radius.circular(5)),
      Paint()..color = const Color(0xFFFFFFFF),
    );
    canvas.drawRRect(
      RRect.fromRectAndRadius(rect, const Radius.circular(5)),
      Paint()
        ..color = borderColor
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.2,
    );
    tp.paint(canvas, Offset(pos.dx - tp.width / 2, pos.dy - tp.height / 2));
  }

  // Dashed cross spans
  final dashPaint = Paint()
    ..color = const Color(0xFF0F766E)
    ..strokeWidth = 2.0
    ..style = PaintingStyle.stroke;
  for (final sp in jp.crossSpans) {
    if (sp.leftVertexIndex < 0 ||
        sp.leftVertexIndex >= jp.leftVertices.length ||
        sp.rightVertexIndex < 0 ||
        sp.rightVertexIndex >= jp.rightVertices.length) {
      continue;
    }
    final pA = toPx(jp.leftVertices[sp.leftVertexIndex]);
    final pB = toPx(jp.rightVertices[sp.rightVertexIndex]);
    final d = (pB - pA).distance;
    if (d > 1) {
      final dir = (pB - pA) / d;
      double cur = 0.0;
      while (cur < d) {
        final end = math.min(d, cur + 8.0);
        canvas.drawLine(pA + dir * cur, pA + dir * end, dashPaint);
        cur += 14.0;
      }
      final mid = Offset((pA.dx + pB.dx) * 0.5, (pA.dy + pB.dy) * 0.5);
      final txt = sp.measure.trim().isNotEmpty
          ? '${sp.label}: ${sp.measure} ${sp.unit}'
          : sp.label;
      drawMeasureBadge(mid, txt, const Color(0xFF0F766E), const Color(0xFF0F766E));
    }
  }

  void drawPolylineSide(
    List<OpeningGridPoint> verts,
    Map<String, String> segs,
    Color color,
  ) {
    if (verts.isEmpty) return;
    final linePaint = Paint()
      ..color = color
      ..strokeWidth = 3.2
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round
      ..style = PaintingStyle.stroke;

    for (int i = 0; i < verts.length - 1; i++) {
      final a = toPx(verts[i]);
      final b = toPx(verts[i + 1]);
      canvas.drawLine(a, b, linePaint);
      final m = segs['$i']?.trim() ?? '';
      if (m.isNotEmpty) {
        final mid = Offset((a.dx + b.dx) * 0.5, (a.dy + b.dy) * 0.5);
        drawMeasureBadge(mid, '$m ${jp.unit}', color, color);
      }
    }

    for (int i = 0; i < verts.length; i++) {
      final p = toPx(verts[i]);
      canvas.drawCircle(p, 9.5, Paint()..color = color);
      canvas.drawCircle(
        p,
        9.5,
        Paint()
          ..color = const Color(0xFFFFFFFF)
          ..style = PaintingStyle.stroke
          ..strokeWidth = 2.0,
      );
      paintText(
        'P${i + 1}',
        p - const Offset(0, 18),
        TextStyle(
          color: color,
          fontSize: 11.5,
          fontWeight: FontWeight.w800,
        ),
        centerOrigin: true,
      );
    }
  }

  drawPolylineSide(
    jp.leftVertices,
    jp.leftSegmentMeasures,
    const Color(0xFF2563EB),
  );
  drawPolylineSide(
    jp.rightVertices,
    jp.rightSegmentMeasures,
    const Color(0xFFEA580C),
  );

  // Footer notes
  canvas.drawRect(
    const Rect.fromLTWH(0, height - 56, width, 56),
    Paint()..color = const Color(0xFFF1F5F9),
  );
  paintText(
    jp.notes.trim().isNotEmpty
        ? 'Note SPALLA LUCI: ${jp.notes.trim()}'
        : 'SPALLA LUCI (Spallette / Sguinci / Trombature) — Rilievo Disto',
    const Offset(24, height - 35),
    const TextStyle(
      color: Color(0xFF334155),
      fontSize: 13,
      fontWeight: FontWeight.w600,
    ),
  );

  final pic = recorder.endRecording();
  final img = await pic.toImage(width.toInt(), height.toInt());
  final bd = await img.toByteData(format: ui.ImageByteFormat.png);
  return bd?.buffer.asUint8List();
}

bool isPointInPolygon2D(Point2D pt, List<Point2D> poly) =>
    _pointInPolygon2D(pt, poly);

class RoomStairGeometry {
  final List<Point2D> outerPolygon;
  final List<Point2D>? landingPolygon;
  final List<(Point2D, Point2D)> treadLines;
  final List<Point2D> walkLine;
  final Point2D firstStepCenter;
  final Point2D arrowTip;
  final Point2D arrowLeft;
  final Point2D arrowRight;
  final Point2D labelCenter;
  final Point2D? cornerAnchor;
  final List<List<Point2D>> hitPolygons;
  final double widthM;
  final double treadDepthM;
  final int treadCount;
  final int firstFlightTreads;
  final int secondFlightTreads;
  final double bboxWidthM;
  final double bboxHeightM;

  const RoomStairGeometry({
    required this.outerPolygon,
    this.landingPolygon,
    required this.treadLines,
    required this.walkLine,
    required this.firstStepCenter,
    required this.arrowTip,
    required this.arrowLeft,
    required this.arrowRight,
    required this.labelCenter,
    this.cornerAnchor,
    required this.hitPolygons,
    required this.widthM,
    required this.treadDepthM,
    required this.treadCount,
    required this.firstFlightTreads,
    required this.secondFlightTreads,
    required this.bboxWidthM,
    required this.bboxHeightM,
  });

  RoomStairGeometry mapPoints(Point2D Function(Point2D) fn) {
    return RoomStairGeometry(
      outerPolygon: outerPolygon.map(fn).toList(),
      landingPolygon: landingPolygon?.map(fn).toList(),
      treadLines: treadLines.map((seg) => (fn(seg.$1), fn(seg.$2))).toList(),
      walkLine: walkLine.map(fn).toList(),
      firstStepCenter: fn(firstStepCenter),
      arrowTip: fn(arrowTip),
      arrowLeft: fn(arrowLeft),
      arrowRight: fn(arrowRight),
      labelCenter: fn(labelCenter),
      cornerAnchor: cornerAnchor != null ? fn(cornerAnchor!) : null,
      hitPolygons: hitPolygons.map((p) => p.map(fn).toList()).toList(),
      widthM: widthM,
      treadDepthM: treadDepthM,
      treadCount: treadCount,
      firstFlightTreads: firstFlightTreads,
      secondFlightTreads: secondFlightTreads,
      bboxWidthM: bboxWidthM,
      bboxHeightM: bboxHeightM,
    );
  }
}

RoomStairGeometry computeRoomStairGeometry(RoomStair stair) {
  final rawTread = parseNumericMeasureM(stair.treadDepthM) ?? 0.28;
  final treadDepth = rawTread.clamp(0.08, 1.20).toDouble();
  final rawWidth = parseNumericMeasureM(stair.widthM) ?? 0.90;
  final width = rawWidth.clamp(0.30, 5.00).toDouble();
  final totalTreads = stair.treadCount.clamp(1, 100);
  final isMirroredCorner =
      stair.mirrored && stair.shape != StairShape.straight;

  final rad = (stair.rotationDeg * math.pi) / 180.0;
  final cosA = math.cos(rad);
  final sinA = math.sin(rad);

  double cx = 0.0;
  double cy = 0.0;
  Point2D transformPt(Point2D p) {
    double lx = p.x - cx;
    final ly = p.y - cy;
    if (isMirroredCorner) {
      lx = -lx;
    }
    return Point2D(
      stair.xM + lx * cosA - ly * sinA,
      stair.yM + lx * sinA + ly * cosA,
    );
  }

  List<Point2D> rawOuter;
  List<Point2D>? rawLanding;
  final rawTreads = <(Point2D, Point2D)>[];
  List<Point2D> rawWalk;
  List<List<Point2D>> rawHits;
  Point2D rawLabelCenter;
  Point2D? rawCornerAnchor;
  int n1;
  int n2;
  double bboxW;
  double bboxH;

  if (stair.shape == StairShape.straight) {
    n1 = totalTreads;
    n2 = 0;
    final length = totalTreads * treadDepth;
    bboxW = width;
    bboxH = length;
    cx = width / 2.0;
    cy = length / 2.0;

    rawOuter = [
      Point2D(0, 0),
      Point2D(width, 0),
      Point2D(width, length),
      Point2D(0, length),
    ];
    rawHits = [rawOuter];
    rawLanding = null;
    rawCornerAnchor = Point2D(0, 0);

    for (int k = 1; k < totalTreads; k++) {
      final y = k * treadDepth;
      rawTreads.add((Point2D(0, y), Point2D(width, y)));
    }

    final startY = stair.mirrored ? 0.5 * treadDepth : length - 0.5 * treadDepth;
    final endY = stair.mirrored ? length - 0.25 * treadDepth : 0.25 * treadDepth;
    rawWalk = [
      Point2D(width / 2.0, startY),
      Point2D(width / 2.0, endY),
    ];
    rawLabelCenter = Point2D(width / 2.0, length / 2.0);
  } else if (stair.shape == StairShape.lShape) {
    n1 = totalTreads <= 1
        ? 1
        : stair.firstFlightTreads.clamp(1, totalTreads - 1);
    n2 = math.max(0, totalTreads - n1);
    final l1 = n1 * treadDepth;
    final l2 = n2 * treadDepth;

    final turnDeg = stair.turnAngleDeg.clamp(35.0, 145.0);
    final phi = (turnDeg * math.pi) / 180.0;
    final sinPhi = math.sin(phi);
    final cosPhi = math.cos(phi);
    final tanHalf = math.tan(phi / 2.0);

    // Landing outer corner intersection with x = 0
    final yCorner = width * (1.0 - tanHalf);
    final cornerOuter = Point2D(0, yCorner);
    final cornerInner = Point2D(width, width);
    final f2StartOut = Point2D(width * (1.0 - cosPhi), width * (1.0 - sinPhi));
    rawCornerAnchor = cornerOuter;

    rawLanding = [
      cornerOuter,
      f2StartOut,
      cornerInner,
      Point2D(0, width),
    ];
    final flight1Rect = [
      Point2D(0, width),
      cornerInner,
      Point2D(width, width + l1),
      Point2D(0, width + l1),
    ];
    rawHits = [rawLanding, flight1Rect];

    final f2EndIn = Point2D(width + l2 * sinPhi, width - l2 * cosPhi);
    final f2EndOut = Point2D(f2EndIn.x - width * cosPhi, f2EndIn.y - width * sinPhi);

    if (n2 > 0) {
      rawOuter = [
        cornerOuter,
        f2EndOut,
        f2EndIn,
        cornerInner,
        Point2D(width, width + l1),
        Point2D(0, width + l1),
      ];
      rawHits.add([
        f2StartOut,
        f2EndOut,
        f2EndIn,
        cornerInner,
      ]);
    } else {
      rawOuter = [
        cornerOuter,
        f2StartOut,
        cornerInner,
        Point2D(width, width + l1),
        Point2D(0, width + l1),
      ];
    }

    double minX = rawOuter.first.x, maxX = rawOuter.first.x;
    double minY = rawOuter.first.y, maxY = rawOuter.first.y;
    for (final p in rawOuter) {
      if (p.x < minX) minX = p.x;
      if (p.x > maxX) maxX = p.x;
      if (p.y < minY) minY = p.y;
      if (p.y > maxY) maxY = p.y;
    }
    bboxW = math.max(0.1, maxX - minX);
    bboxH = math.max(0.1, maxY - minY);
    cx = (minX + maxX) / 2.0;
    cy = (minY + maxY) / 2.0;

    for (int k = 0; k < n1; k++) {
      final y = width + k * treadDepth;
      rawTreads.add((Point2D(0, y), Point2D(width, y)));
    }
    for (int k = 0; k < n2; k++) {
      final s = k * treadDepth;
      final tin = Point2D(width + s * sinPhi, width - s * cosPhi);
      final tout = Point2D(tin.x - width * cosPhi, tin.y - width * sinPhi);
      rawTreads.add((tout, tin));
    }

    final startPt = Point2D(width / 2.0, width + l1 - 0.5 * treadDepth);
    final cornerPt = Point2D(
      (cornerOuter.x + cornerInner.x) / 2.0,
      (cornerOuter.y + cornerInner.y) / 2.0,
    );
    final endPt = n2 > 0
        ? Point2D(
            (f2EndOut.x + f2EndIn.x) / 2.0 - 0.25 * treadDepth * sinPhi,
            (f2EndOut.y + f2EndIn.y) / 2.0 + 0.25 * treadDepth * cosPhi,
          )
        : Point2D(width / 2.0, width * 0.25);
    rawWalk = [startPt, cornerPt, endPt];
    rawLabelCenter = cornerPt;
  } else {
    // U-shaped stair: Flight 1 outer edge along x=0, landing back edge angled by
    // turnAngleDeg (so oblique corner walls A and B both sit flush simultaneously),
    // and return Flight 2 going back down parallel to Flight 1 with small stairwell gap.
    n1 = totalTreads <= 1
        ? 1
        : stair.firstFlightTreads.clamp(1, totalTreads - 1);
    n2 = math.max(0, totalTreads - n1);
    final l1 = n1 * treadDepth;
    final l2 = n2 * treadDepth;
    const gap = 0.08;
    final totalW = width * 2.0 + gap;

    final turnDeg = stair.turnAngleDeg.clamp(35.0, 145.0);
    final phi = (turnDeg * math.pi) / 180.0;
    final sinPhi = math.sin(phi);
    final cosPhi = math.cos(phi);
    // Direction of the landing back edge going from x=0 across toward x=totalW
    final backDirX = sinPhi;
    final backDirY = -cosPhi;
    final slope = backDirX.abs() > 1e-4 ? (backDirY / backDirX) : 0.0;

    // Place cornerOuter at (0, 0); compute landing front boundary so landing depth is >= width
    final backYAt0 = 0.0;
    final backYAtTotalW = totalW * slope;
    final frontY = math.max(backYAt0, backYAtTotalW) + width;
    final f1EndY = frontY + l1;
    final f2EndY = frontY + l2;
    final cornerOuter = Point2D(0, backYAt0);
    final backFar = Point2D(totalW, backYAtTotalW);
    rawCornerAnchor = cornerOuter;

    rawLanding = [
      cornerOuter,
      backFar,
      Point2D(totalW, frontY),
      Point2D(0, frontY),
    ];

    final flight1Rect = [
      Point2D(0, frontY),
      Point2D(width, frontY),
      Point2D(width, f1EndY),
      Point2D(0, f1EndY),
    ];
    rawHits = [rawLanding, flight1Rect];

    if (n2 > 0) {
      rawOuter = [
        cornerOuter,
        backFar,
        Point2D(totalW, f2EndY),
        Point2D(width + gap, f2EndY),
        Point2D(width + gap, frontY),
        Point2D(width, frontY),
        Point2D(width, f1EndY),
        Point2D(0, f1EndY),
      ];
      rawHits.add([
        Point2D(width + gap, frontY),
        Point2D(totalW, frontY),
        Point2D(totalW, f2EndY),
        Point2D(width + gap, f2EndY),
      ]);
    } else {
      rawOuter = [
        cornerOuter,
        backFar,
        Point2D(totalW, frontY),
        Point2D(width, frontY),
        Point2D(width, f1EndY),
        Point2D(0, f1EndY),
      ];
    }

    double minX = rawOuter.first.x, maxX = rawOuter.first.x;
    double minY = rawOuter.first.y, maxY = rawOuter.first.y;
    for (final p in rawOuter) {
      if (p.x < minX) minX = p.x;
      if (p.x > maxX) maxX = p.x;
      if (p.y < minY) minY = p.y;
      if (p.y > maxY) maxY = p.y;
    }
    bboxW = math.max(0.1, maxX - minX);
    bboxH = math.max(0.1, maxY - minY);
    cx = (minX + maxX) / 2.0;
    cy = (minY + maxY) / 2.0;

    for (int k = 0; k < n1; k++) {
      final y = frontY + k * treadDepth;
      rawTreads.add((Point2D(0, y), Point2D(width, y)));
    }
    for (int k = 0; k < n2; k++) {
      final y = frontY + k * treadDepth;
      rawTreads.add((Point2D(width + gap, y), Point2D(totalW, y)));
    }

    final startPt = Point2D(width / 2.0, f1EndY - 0.5 * treadDepth);
    final midLand1 = Point2D(width / 2.0, frontY - width * 0.45);
    final midLand2 = Point2D(width + gap + width / 2.0, frontY - width * 0.45);
    final endPt = n2 > 0
        ? Point2D(width + gap + width / 2.0, f2EndY - 0.25 * treadDepth)
        : midLand2;
    rawWalk = [startPt, midLand1, midLand2, endPt];
    rawLabelCenter = Point2D(totalW / 2.0, frontY - width * 0.45);
  }

  final outer = rawOuter.map(transformPt).toList();
  final outerFinal = isMirroredCorner ? outer.reversed.toList() : outer;
  final landing = rawLanding?.map(transformPt).toList();
  final landingFinal =
      (landing != null && isMirroredCorner) ? landing.reversed.toList() : landing;
  final treadLines = rawTreads
      .map((seg) => (transformPt(seg.$1), transformPt(seg.$2)))
      .toList();
  final walkLine = rawWalk.map(transformPt).toList();
  final hits = rawHits.map((poly) {
    final tp = poly.map(transformPt).toList();
    return isMirroredCorner ? tp.reversed.toList() : tp;
  }).toList();

  final tip = walkLine.last;
  final prev =
      walkLine.length >= 2 ? walkLine[walkLine.length - 2] : walkLine.first;
  final dx = tip.x - prev.x;
  final dy = tip.y - prev.y;
  final len = math.sqrt(dx * dx + dy * dy);
  final ux = len > 1e-6 ? dx / len : 0.0;
  final uy = len > 1e-6 ? dy / len : -1.0;
  final px = -uy;
  final py = ux;
  final arrowLen = math.min(0.24, math.max(0.11, width * 0.22));
  final arrowHalfW = arrowLen * 0.65;
  final arrowLeft = Point2D(
    tip.x - ux * arrowLen + px * arrowHalfW,
    tip.y - uy * arrowLen + py * arrowHalfW,
  );
  final arrowRight = Point2D(
    tip.x - ux * arrowLen - px * arrowHalfW,
    tip.y - uy * arrowLen - py * arrowHalfW,
  );

  return RoomStairGeometry(
    outerPolygon: outerFinal,
    landingPolygon: landingFinal,
    treadLines: treadLines,
    walkLine: walkLine,
    firstStepCenter: walkLine.first,
    arrowTip: tip,
    arrowLeft: arrowLeft,
    arrowRight: arrowRight,
    labelCenter: transformPt(rawLabelCenter),
    cornerAnchor: rawCornerAnchor != null ? transformPt(rawCornerAnchor) : null,
    hitPolygons: hits,
    widthM: width,
    treadDepthM: treadDepth,
    treadCount: totalTreads,
    firstFlightTreads: n1,
    secondFlightTreads: n2,
    bboxWidthM: bboxW,
    bboxHeightM: bboxH,
  );
}

bool hitTestRoomStair(Point2D worldPt, RoomStair stair) {
  final geom = computeRoomStairGeometry(stair);
  for (final poly in geom.hitPolygons) {
    if (_pointInPolygon2D(worldPt, poly)) return true;
  }
  return false;
}

/// Result of snapping an L- or U-shaped stair flush into a two-wall room corner.
class RoomCornerStairSnap {
  final int wallIndexA;
  final int wallIndexB;
  final Point2D cornerPt;
  final Point2D snappedCenterPt;
  final double rotationDeg;
  final double turnAngleDeg;
  final double cornerAngleDeg;
  final bool mirrored;

  const RoomCornerStairSnap({
    required this.wallIndexA,
    required this.wallIndexB,
    required this.cornerPt,
    required this.snappedCenterPt,
    required this.rotationDeg,
    required this.turnAngleDeg,
    required this.cornerAngleDeg,
    required this.mirrored,
  });
}

/// Exact interior corner angle (degrees, 0..180) between adjacent room walls
/// [wallIndexA] (ending at the corner) and [wallIndexB] (starting at the corner).
double computeRoomCornerAngleDeg(
  List<OutwardWallFrame> frames,
  int wallIndexA,
  int wallIndexB,
) {
  if (wallIndexA < 0 ||
      wallIndexA >= frames.length ||
      wallIndexB < 0 ||
      wallIndexB >= frames.length) {
    return 90.0;
  }
  final fA = frames[wallIndexA];
  final fB = frames[wallIndexB];
  // Vectors pointing away from the shared corner vertex along each wall
  final uAx = -fA.ux;
  final uAy = -fA.uy;
  final uBx = fB.ux;
  final uBy = fB.uy;
  final dot = (uAx * uBx + uAy * uBy).clamp(-1.0, 1.0).toDouble();
  final cross = (uAx * uBy - uAy * uBx).abs();
  return (math.atan2(cross, dot) * 180.0) / math.pi;
}

/// Aligns [stair] flush against BOTH adjacent inner wall faces at corner
/// ([wallIndexA], [wallIndexB]). When [swapFlights] is true, Flight 1 runs along
/// wall B instead of wall A.
RoomCornerStairSnap? solveStairCornerSnap({
  required RoomStair stair,
  required List<OutwardWallFrame> frames,
  required int wallIndexA,
  required int wallIndexB,
  bool swapFlights = false,
}) {
  if (frames.length < 2 ||
      wallIndexA < 0 ||
      wallIndexA >= frames.length ||
      wallIndexB < 0 ||
      wallIndexB >= frames.length) {
    return null;
  }
  final fA = frames[wallIndexA];
  final fB = frames[wallIndexB];
  final corner = Point2D(
    (fA.innerB.x + fB.innerA.x) * 0.5,
    (fA.innerB.y + fB.innerA.y) * 0.5,
  );
  // Directions pointing along each wall away from the corner vertex
  final uAx = -fA.ux;
  final uAy = -fA.uy;
  final uBx = fB.ux;
  final uBy = fB.uy;

  final cornerAngleDeg = computeRoomCornerAngleDeg(frames, wallIndexA, wallIndexB);
  final turnAngleDeg = (180.0 - cornerAngleDeg).clamp(35.0, 145.0).toDouble();

  final targetD1x = swapFlights ? uBx : uAx;
  final targetD1y = swapFlights ? uBy : uAy;
  // Local outer wall edge of Flight 1 is (0, +1); after rotation R(theta):
  // (-sin(theta), cos(theta)) == (targetD1x, targetD1y)
  double rotDeg = (math.atan2(-targetD1x, targetD1y) * 180.0 / math.pi) % 360.0;
  if (rotDeg < 0) rotDeg += 360.0;

  final phi = (turnAngleDeg * math.pi) / 180.0;
  final sinPhi = math.sin(phi);
  final cosPhi = math.cos(phi);
  final rad = rotDeg * math.pi / 180.0;
  final cosR = math.cos(rad);
  final sinR = math.sin(rad);
  final otherUx = swapFlights ? uAx : uBx;
  final otherUy = swapFlights ? uAy : uBy;

  double bestScore = double.infinity;
  RoomCornerStairSnap? bestSnap;

  for (final mir in [false, true]) {
    final cand = stair.copyWith(
      xM: 0.0,
      yM: 0.0,
      rotationDeg: rotDeg,
      turnAngleDeg: turnAngleDeg,
      mirrored: mir,
    );
    final probe = computeRoomStairGeometry(cand);
    final anchor = probe.cornerAnchor;
    if (anchor == null) continue;

    final center = Point2D(corner.x - anchor.x, corner.y - anchor.y);

    // Direction of the second outer edge in world space
    final locD2x = mir ? -sinPhi : sinPhi;
    final locD2y = -cosPhi;
    final wD2x = locD2x * cosR - locD2y * sinR;
    final wD2y = locD2x * sinR + locD2y * cosR;
    final dirErr = 1.0 - (wD2x * otherUx + wD2y * otherUy);

    // Measure any protrusion outside either wall face (positive means inside room)
    double penalty = dirErr * 5.0;
    for (final v in probe.outerPolygon) {
      final wx = center.x + v.x;
      final wy = center.y + v.y;
      final dInA = (wx - fA.innerB.x) * fA.inX + (wy - fA.innerB.y) * fA.inY;
      final dInB = (wx - fB.innerA.x) * fB.inX + (wy - fB.innerA.y) * fB.inY;
      if (dInA < -0.02) penalty += (-dInA) * 4.0;
      if (dInB < -0.02) penalty += (-dInB) * 4.0;
    }

    if (penalty < bestScore) {
      bestScore = penalty;
      bestSnap = RoomCornerStairSnap(
        wallIndexA: wallIndexA,
        wallIndexB: wallIndexB,
        cornerPt: corner,
        snappedCenterPt: center,
        rotationDeg: rotDeg,
        turnAngleDeg: turnAngleDeg,
        cornerAngleDeg: cornerAngleDeg,
        mirrored: mir,
      );
    }
  }

  return bestSnap;
}



