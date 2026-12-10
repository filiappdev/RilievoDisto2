import 'dart:math' as math;
import '../models/survey_models.dart';

const String defaultWallThicknessM = '0.30';

int _idCounter = 0;
String makeInternalId(String prefix) {
  _idCounter += 1;
  return '${prefix}_${DateTime.now().millisecondsSinceEpoch}_$_idCounter';
}

double? parseNumericMeasureM(String? raw) {
  if (raw == null) return null;
  final cleaned = raw.trim().replaceAll(',', '.');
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

List<RoomDiagonal> getRecommendedDiagonalsForVertices(
  List<RoomSketchVertex> vertices, [
  List<RoomDiagonal>? existingDiagonals,
]) {
  final n = vertices.length;
  if (n < 4) return [];
  final existingMap = <String, RoomDiagonal>{};
  if (existingDiagonals != null) {
    for (final d in existingDiagonals) {
      existingMap[canonicalChordKey(d.fromVertexIndex, d.toVertexIndex)] = d;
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
          notes: ex?.notes ?? '',
        ),
      );
    }
    return result;
  }

  int dCount = 1;
  for (int k = 2; k <= n - 2; k++) {
    final key = canonicalChordKey(0, k);
    final ex = existingMap[key];
    result.add(
      RoomDiagonal(
        id: ex?.id ?? makeInternalId('diag'),
        code: ex?.code ?? 'D${dCount++}',
        fromVertexIndex: 0,
        toVertexIndex: k,
        lengthM: ex?.lengthM ?? '',
        notes: ex?.notes ?? '',
      ),
    );
  }
  return result;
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

  if (n < 3 || measuredCount < 3) {
    final fallbackVerts =
        sketchPoints ?? _buildFallbackEstimatedPolygon(wallLengthsM);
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
    for (int iter = 0; iter < n * 2; iter++) {
      bool progressed = false;
      for (int k = 0; k < n; k++) {
        if (coords[k] != null) continue;
        bool found = false;
        for (int a = 0; a < n && !found; a++) {
          if (coords[a] == null) continue;
          final da = distMap[canonicalChordKey(a, k)];
          if (da == null) continue;
          for (int b = a + 1; b < n && !found; b++) {
            if (coords[b] == null) continue;
            final db = distMap[canonicalChordKey(b, k)];
            if (db == null) continue;
            final candPos = _solveThirdVertex(coords[a]!, coords[b]!, da, db, 1);
            final candNeg = _solveThirdVertex(coords[a]!, coords[b]!, da, db, -1);

            if (alignedSketch != null && k < alignedSketch.length) {
              final errPos = _dist2d(candPos, alignedSketch[k]);
              final errNeg = _dist2d(candNeg, alignedSketch[k]);
              coords[k] = errPos <= errNeg ? candPos : candNeg;
            } else {
              final knownPts = coords.whereType<Point2D>().toList();
              final cx = knownPts.fold<double>(0, (s, p) => s + p.x) / knownPts.length;
              final cy = knownPts.fold<double>(0, (s, p) => s + p.y) / knownPts.length;
              final distPos = _hypot(candPos.x - cx, candPos.y - cy);
              final distNeg = _hypot(candNeg.x - cx, candNeg.y - cy);
              coords[k] = distPos >= distNeg ? candPos : candNeg;
            }
            progressed = true;
            found = true;
          }
        }
      }
      if (!progressed) break;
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
    vertices = sketchPoints ?? _buildFallbackEstimatedPolygon(wallLengthsM);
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
    squarenessStatus = RoomSquarenessStatus.complexRigid;
    squarenessTitle = 'Poligono $n lati risolto';
    squarenessDetail = 'Area ${areaSqm.toStringAsFixed(2)} m²';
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
    required this.ux,
    required this.uy,
    required this.outX,
    required this.outY,
    required this.inX,
    required this.inY,
  });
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
  List<double> wallThicknessesM,
) {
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
    final t = math.max(0.05, i < wallThicknessesM.length ? wallThicknessesM[i] : 0.3);
    return (
      a: a,
      b: b,
      len: len,
      ux: ux,
      uy: uy,
      outX: outX,
      outY: outY,
      t: t,
      shiftA: Point2D(a.x + outX * t, a.y + outY * t),
      shiftB: Point2D(b.x + outX * t, b.y + outY * t),
    );
  });

  final outerCorners = <Point2D>[];
  for (int i = 0; i < n; i++) {
    final prev = rawEdges[(i - 1 + n) % n];
    final curr = rawEdges[i];
    final inter = _intersectLines(
      prev.shiftA,
      prev.ux,
      prev.uy,
      curr.shiftA,
      curr.ux,
      curr.uy,
    );
    final maxMiter = math.max(prev.t, curr.t) * 3.0;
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
      thicknessM: e.t,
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
