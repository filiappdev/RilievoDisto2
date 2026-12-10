import {
  InternalFloor,
  InternalRoom,
  InternalSurveyData,
  InternalWall,
  OpeningType,
  RoomDiagonal,
  RoomPassage,
  RoomSketchVertex,
  WallOpening,
  WallSegment,
} from '../types/survey';

export const DEFAULT_WALL_THICKNESS_M = '0.30';

export function makeInternalId(prefix: string): string {
  const rand = Math.random().toString(36).slice(2, 7);
  return `${prefix}_${Date.now()}_${rand}`;
}

export function parseNumericMeasureM(raw: string | undefined | null): number | null {
  if (!raw) return null;
  const cleaned = raw.trim().replace(',', '.');
  if (!cleaned) return null;
  const n = Number(cleaned);
  return Number.isFinite(n) && n > 0 ? n : null;
}

export type WallChainPreset = 'BLIND' | 'ONE_OPENING' | 'TWO_OPENINGS_5_MEASURES';

export function createSegment(
  kind: 'MURO' | 'APERTURA',
  indexInWall: number,
  openingType: OpeningType = 'FINESTRA',
  customLabel?: string,
): WallSegment {
  const opLabel =
    openingType === 'PORTA'
      ? 'Porta'
      : openingType === 'PORTAFINESTRA'
        ? 'Portafinestra'
        : 'Finestra';
  return {
    id: makeInternalId('seg'),
    kind,
    openingType: kind === 'APERTURA' ? openingType : undefined,
    label: customLabel ?? (kind === 'MURO' ? `M${indexInWall}` : opLabel),
    lengthM: '',
    screenImgPath: null,
    openingHeightM: '',
    sillHeightM: openingType === 'FINESTRA' ? '' : '0.00',
    openingPhotoPath: null,
    notes: '',
    timestampMillis: Date.now(),
  };
}

export function buildPresetSegments(preset: WallChainPreset): WallSegment[] {
  if (preset === 'BLIND') {
    return [createSegment('MURO', 1, 'FINESTRA', 'M1 (Totale muro)')];
  }
  if (preset === 'ONE_OPENING') {
    return [
      createSegment('MURO', 1, 'FINESTRA', 'M1'),
      createSegment('APERTURA', 2, 'FINESTRA', 'Finestra'),
      createSegment('MURO', 3, 'FINESTRA', 'M2'),
    ];
  }
  return [
    createSegment('MURO', 1, 'FINESTRA', 'M1'),
    createSegment('APERTURA', 2, 'FINESTRA', 'Finestra 1'),
    createSegment('MURO', 3, 'FINESTRA', 'M2'),
    createSegment('APERTURA', 4, 'FINESTRA', 'Finestra 2'),
    createSegment('MURO', 5, 'FINESTRA', 'M3'),
  ];
}

export function createEmptyWall(
  wallNumber: number,
  preset: WallChainPreset = 'ONE_OPENING',
): InternalWall {
  return {
    id: makeInternalId('wall'),
    code: `L${wallNumber}`,
    label: `Parete L${wallNumber}`,
    totalLengthM: '',
    totalScreenImgPath: null,
    toleranceMm: 10,
    thicknessM: DEFAULT_WALL_THICKNESS_M,
    openings: [],
    segments: buildPresetSegments(preset),
    notes: '',
  };
}

export function createEmptyRoom(
  floorId: string,
  roomNumber: number,
  customName?: string,
): InternalRoom {
  const defaultVerts = getDefaultRectangularVertices();
  return {
    id: makeInternalId('room'),
    floorId,
    name: customName?.trim() || `Vano ${roomNumber}`,
    ceilingHeightM: '',
    toleranceMm: 10,
    walls: buildWallsFromSketchVertices(defaultVerts),
    diagonals: getRecommendedDiagonalsForVertices(defaultVerts),
    sketchVertices: defaultVerts,
    sketchMode: 'DRAW',
    notes: '',
    updatedAtMillis: Date.now(),
  };
}

export function getDefaultFloorName(floorNumber: number): string {
  if (floorNumber <= 0) return 'Piano Terra';
  if (floorNumber === 1) return 'Piano Primo';
  if (floorNumber === 2) return 'Piano Secondo';
  if (floorNumber === 3) return 'Piano Terzo';
  return `Piano ${floorNumber}`;
}

export function createEmptyFloor(
  floorNumber: number,
  customName?: string,
): InternalFloor {
  return {
    id: makeInternalId('floor'),
    name: customName?.trim() || getDefaultFloorName(floorNumber),
    orderIndex: floorNumber,
  };
}

export function createDefaultInternalData(): InternalSurveyData {
  const floor0 = createEmptyFloor(0, 'Piano Terra');
  const room1 = createEmptyRoom(floor0.id, 1, 'Vano 1');
  return {
    floors: [floor0],
    rooms: [room1],
    passages: [],
    activeFloorId: floor0.id,
    activeRoomId: room1.id,
    activeWallId: room1.walls[0].id,
  };
}

export type WallClosureStatus =
  | 'EMPTY'
  | 'PARTIAL_ONLY'
  | 'TOTAL_ONLY'
  | 'OK'
  | 'OUT_OF_TOLERANCE';

export interface WallClosureEvaluation {
  totalM: number | null;
  partialsSumM: number;
  measuredPartialsCount: number;
  totalSegmentsCount: number;
  deltaMm: number | null;
  absDeltaMm: number | null;
  toleranceMm: number;
  status: WallClosureStatus;
  effectiveLengthM: number | null;
}

export function evaluateWallChain(wall: InternalWall): WallClosureEvaluation {
  const totalM = parseNumericMeasureM(wall.totalLengthM);
  let partialsSumM = 0;
  let measuredPartialsCount = 0;
  for (const seg of wall.segments) {
    const m = parseNumericMeasureM(seg.lengthM);
    if (m !== null) {
      partialsSumM += m;
      measuredPartialsCount += 1;
    }
  }
  const toleranceMm = wall.toleranceMm > 0 ? wall.toleranceMm : 10;

  let deltaMm: number | null = null;
  let absDeltaMm: number | null = null;
  let status: WallClosureStatus = 'EMPTY';

  if (totalM !== null && measuredPartialsCount > 0) {
    deltaMm = Math.round((partialsSumM - totalM) * 1000);
    absDeltaMm = Math.abs(deltaMm);
    status = absDeltaMm > toleranceMm ? 'OUT_OF_TOLERANCE' : 'OK';
  } else if (totalM !== null) {
    status = 'TOTAL_ONLY';
  } else if (measuredPartialsCount > 0) {
    status = 'PARTIAL_ONLY';
  }

  const effectiveLengthM =
    totalM !== null ? totalM : measuredPartialsCount > 0 ? partialsSumM : null;

  return {
    totalM,
    partialsSumM,
    measuredPartialsCount,
    totalSegmentsCount: wall.segments.length,
    deltaMm,
    absDeltaMm,
    toleranceMm,
    status,
    effectiveLengthM,
  };
}

export function vertexWallsLabel(vertexIndex: number, wallCount: number): string {
  if (wallCount <= 0) return `V${vertexIndex + 1}`;
  const vNorm = ((vertexIndex % wallCount) + wallCount) % wallCount;
  const prevWall = ((vNorm - 1 + wallCount) % wallCount) + 1;
  const nextWall = vNorm + 1;
  return `L${prevWall}-L${nextWall}`;
}

export function formatDiagonalLabel(
  fromVertexIdx: number,
  toVertexIdx: number,
  wallCount: number,
  code?: string,
): string {
  const vFrom = `V${fromVertexIdx + 1}`;
  const vTo = `V${toVertexIdx + 1}`;
  const cornerFrom = vertexWallsLabel(fromVertexIdx, wallCount);
  const cornerTo = vertexWallsLabel(toVertexIdx, wallCount);
  const prefix = code ? `${code}: ` : '';
  return `${prefix}${vFrom} ↔ ${vTo} (tra ${cornerFrom} e ${cornerTo})`;
}

export function isNonAdjacentVertices(
  a: number,
  b: number,
  wallCount: number,
): boolean {
  if (wallCount < 4) return false;
  if (a === b || a < 0 || b < 0 || a >= wallCount || b >= wallCount) {
    return false;
  }
  const diff = Math.abs(a - b);
  return diff !== 1 && diff !== wallCount - 1;
}

export function canonicalChordKey(a: number, b: number): string {
  return a < b ? `${a}-${b}` : `${b}-${a}`;
}

export interface SuggestedDiagonal {
  fromVertexIndex: number;
  toVertexIndex: number;
  suggestedCode: string;
  priority: 'RIGIDITY' | 'SQUARENESS_CHECK';
  reason: string;
}

export function getSuggestedMissingDiagonals(
  wallCount: number,
  diagonals: RoomDiagonal[],
): SuggestedDiagonal[] {
  if (wallCount < 4) return [];

  const measuredChords = new Map<string, number>();
  diagonals.forEach((d) => {
    const m = parseNumericMeasureM(d.lengthM);
    if (
      m !== null &&
      isNonAdjacentVertices(d.fromVertexIndex, d.toVertexIndex, wallCount)
    ) {
      measuredChords.set(canonicalChordKey(d.fromVertexIndex, d.toVertexIndex), m);
    }
  });

  const nextCode = (offset: number) => `D${diagonals.length + 1 + offset}`;
  const suggestions: SuggestedDiagonal[] = [];

  if (wallCount === 4) {
    const hasD13 = measuredChords.has(canonicalChordKey(0, 2));
    const hasD24 = measuredChords.has(canonicalChordKey(1, 3));

    if (!hasD13 && !hasD24) {
      suggestions.push({
        fromVertexIndex: 0,
        toVertexIndex: 2,
        suggestedCode: nextCode(0),
        priority: 'RIGIDITY',
        reason:
          'Serve almeno 1 diagonale (V1 ↔ V3) per bloccare i 2 triangoli della stanza.',
      });
      suggestions.push({
        fromVertexIndex: 1,
        toVertexIndex: 3,
        suggestedCode: nextCode(1),
        priority: 'SQUARENESS_CHECK',
        reason:
          '2ª diagonale (V2 ↔ V4) per verifica incrociata dello squadro (D1 vs D2).',
      });
    } else if (hasD13 && !hasD24) {
      suggestions.push({
        fromVertexIndex: 1,
        toVertexIndex: 3,
        suggestedCode: nextCode(0),
        priority: 'SQUARENESS_CHECK',
        reason:
          'Manca V2 ↔ V4 per il controllo incrociato rettangolo vs fuori squadro.',
      });
    } else if (!hasD13 && hasD24) {
      suggestions.push({
        fromVertexIndex: 0,
        toVertexIndex: 2,
        suggestedCode: nextCode(0),
        priority: 'SQUARENESS_CHECK',
        reason:
          'Manca V1 ↔ V3 per il controllo incrociato dello squadro.',
      });
    }
    return suggestions;
  }

  let offset = 0;
  for (let k = 2; k <= wallCount - 2; k++) {
    const key = canonicalChordKey(0, k);
    if (!measuredChords.has(key)) {
      suggestions.push({
        fromVertexIndex: 0,
        toVertexIndex: k,
        suggestedCode: nextCode(offset++),
        priority: 'RIGIDITY',
        reason: `Diagonale da V1 a V${k + 1} per irrigidire il poligono a ${wallCount} lati.`,
      });
    }
  }
  return suggestions;
}

export interface Point2D {
  x: number;
  y: number;
}

export type RoomSquarenessStatus =
  | 'NEEDS_WALLS'
  | 'NEEDS_DIAGONAL'
  | 'TRIANGULAR'
  | 'SQUARED'
  | 'SINGLE_DIAGONAL_OK'
  | 'OUT_OF_SQUARE'
  | 'IRREGULAR_POLYGON'
  | 'COMPLEX_RIGID';

export type PolygonSolverMethod = 'LEAST_SQUARES' | 'TRIANGULATION' | 'ESTIMATED';

export interface SolvedRoomPolygon {
  vertices: Point2D[];
  wallLengthsM: number[];
  hasUnmeasuredWalls: boolean;
  isEstimatedGeometry: boolean;
  anglesDeg: number[];
  angleDeviationsFrom90Deg: number[];
  areaSqm: number;
  perimeterM: number;
  squarenessStatus: RoomSquarenessStatus;
  squarenessTitle: string;
  squarenessDetail: string;
  diagDiffMm: number | null;
  oppositeWallsDiffMm: number | null;
  maxAngleDeviationDeg: number | null;
  modelConsistencyErrorMm: number | null;
  usedDiagonalsCount: number;
  requiredDiagonalsForRigidity: number;
  solverMethod: PolygonSolverMethod;
  solverRmsErrorMm: number | null;
  solverMaxErrorMm: number | null;
  solverConstraintsCount: number;
  solverIterations: number;
}

function dist2d(a: Point2D, b: Point2D): number {
  return Math.hypot(b.x - a.x, b.y - a.y);
}

function solveThirdVertex(
  pA: Point2D,
  pB: Point2D,
  distAC: number,
  distBC: number,
  sideSign: 1 | -1,
): Point2D {
  const dx = pB.x - pA.x;
  const dy = pB.y - pA.y;
  const d = Math.hypot(dx, dy);
  if (d < 1e-6) {
    return { x: pA.x + distAC, y: pA.y };
  }
  // Clamp against mild measurement noise so polygon stays continuous
  const a = (distAC * distAC - distBC * distBC + d * d) / (2 * d);
  const hSq = distAC * distAC - a * a;
  const h = hSq > 0 ? Math.sqrt(hSq) : 0;

  const ux = dx / d;
  const uy = dy / d;
  // Perpendicular vector (sideSign = +1 pushes clockwise interior Y-down if needed)
  const px = -uy * sideSign;
  const py = ux * sideSign;

  return {
    x: pA.x + a * ux + h * px,
    y: pA.y + a * uy + h * py,
  };
}

function signedCrossProductZ(a: Point2D, b: Point2D, c: Point2D): number {
  return (b.x - a.x) * (c.y - b.y) - (b.y - a.y) * (c.x - b.x);
}

function computeInteriorAnglesDeg(vertices: Point2D[]): number[] {
  const n = vertices.length;
  if (n < 3) return [];
  // Signed area to detect winding
  let signedArea2 = 0;
  for (let i = 0; i < n; i++) {
    const p1 = vertices[i];
    const p2 = vertices[(i + 1) % n];
    signedArea2 += p1.x * p2.y - p2.x * p1.y;
  }
  const windingSign = signedArea2 >= 0 ? 1 : -1;

  const angles: number[] = [];
  for (let i = 0; i < n; i++) {
    const prev = vertices[(i - 1 + n) % n];
    const curr = vertices[i];
    const next = vertices[(i + 1) % n];
    const v1x = prev.x - curr.x;
    const v1y = prev.y - curr.y;
    const v2x = next.x - curr.x;
    const v2y = next.y - curr.y;
    const mag1 = Math.hypot(v1x, v1y);
    const mag2 = Math.hypot(v2x, v2y);
    if (mag1 < 1e-6 || mag2 < 1e-6) {
      angles.push(90);
      continue;
    }
    const dot = Math.max(-1, Math.min(1, (v1x * v2x + v1y * v2y) / (mag1 * mag2)));
    let deg = (Math.acos(dot) * 180) / Math.PI;
    // Check reflex angle using winding
    const cross = v2x * v1y - v2y * v1x;
    if (cross * windingSign < 0) {
      deg = 360 - deg;
    }
    angles.push(deg);
  }
  return angles;
}

function computeShoelaceArea(vertices: Point2D[]): number {
  const n = vertices.length;
  if (n < 3) return 0;
  let sum = 0;
  for (let i = 0; i < n; i++) {
    const a = vertices[i];
    const b = vertices[(i + 1) % n];
    sum += a.x * b.y - b.x * a.y;
  }
  return Math.abs(sum) / 2;
}

function buildFallbackEstimatedPolygon(wallLengths: number[]): Point2D[] {
  const n = wallLengths.length;
  if (n < 3) return [];
  if (n === 4) {
    // Clean visual approximation balancing opposite walls vertically & horizontally
    const avgW = (wallLengths[0] + wallLengths[2]) / 2;
    const avgH = (wallLengths[1] + wallLengths[3]) / 2;
    return [
      { x: 0, y: 0 },
      { x: wallLengths[0], y: 0 },
      { x: avgW, y: avgH },
      { x: 0, y: wallLengths[3] },
    ];
  }
  const verts: Point2D[] = [{ x: 0, y: 0 }];
  let x = 0;
  let y = 0;
  const turn = (2 * Math.PI) / n;
  for (let i = 0; i < n - 1; i++) {
    const angle = i * turn;
    x += wallLengths[i] * Math.cos(angle);
    y += wallLengths[i] * Math.sin(angle);
    verts.push({ x, y });
  }
  return verts;
}

interface DistanceConstraint {
  a: number;
  b: number;
  targetDist: number;
}

function alignSketchToBaseEdge(
  sketchPts: Point2D[],
  targetBaseLength: number,
  targetPerimeter: number,
): Point2D[] {
  const n = sketchPts.length;
  if (n < 2) return sketchPts;

  const p0 = sketchPts[0];
  const p1 = sketchPts[1];
  const dx = p1.x - p0.x;
  const dy = p1.y - p0.y;
  const baseLen = Math.hypot(dx, dy);

  let sketchPerim = 0;
  for (let i = 0; i < n; i++) {
    sketchPerim += dist2d(sketchPts[i], sketchPts[(i + 1) % n]);
  }
  const scale =
    baseLen > 1e-6 && targetBaseLength > 0
      ? targetBaseLength / baseLen
      : sketchPerim > 1e-6 && targetPerimeter > 0
        ? targetPerimeter / sketchPerim
        : 1;
  const angle = Math.atan2(dy, dx);
  const cosA = Math.cos(-angle);
  const sinA = Math.sin(-angle);

  return sketchPts.map((p) => {
    const rx = (p.x - p0.x) * scale;
    const ry = (p.y - p0.y) * scale;
    return {
      x: rx * cosA - ry * sinA,
      y: rx * sinA + ry * cosA,
    };
  });
}

function solveLinearSystem(A: number[][], b: number[]): number[] | null {
  const n = b.length;
  if (n === 0) return [];
  const M = A.map((row, i) => [...row, b[i]]);

  for (let col = 0; col < n; col++) {
    let pivotRow = col;
    let maxAbs = Math.abs(M[col][col]);
    for (let r = col + 1; r < n; r++) {
      const val = Math.abs(M[r][col]);
      if (val > maxAbs) {
        maxAbs = val;
        pivotRow = r;
      }
    }
    if (maxAbs < 1e-12) return null;
    if (pivotRow !== col) {
      const tmp = M[col];
      M[col] = M[pivotRow];
      M[pivotRow] = tmp;
    }

    const pivot = M[col][col];
    for (let r = col + 1; r < n; r++) {
      const factor = M[r][col] / pivot;
      if (factor === 0) continue;
      for (let c = col; c <= n; c++) {
        M[r][c] -= factor * M[col][c];
      }
    }
  }

  const x = new Array<number>(n).fill(0);
  for (let r = n - 1; r >= 0; r--) {
    let sum = M[r][n];
    for (let c = r + 1; c < n; c++) {
      sum -= M[r][c] * x[c];
    }
    x[r] = sum / M[r][r];
  }
  return x;
}

interface LeastSquaresResult {
  vertices: Point2D[];
  rmsErrorMm: number;
  maxErrorMm: number;
  iterations: number;
}

function optimizeVerticesLeastSquares(
  initVertices: Point2D[],
  constraints: DistanceConstraint[],
): LeastSquaresResult {
  const n = initVertices.length;
  const pCount = 2 * n - 3;

  // Normalize initial guess into gauge-fixed frame: P0 = (0, 0), P1 = (+x1, 0)
  const baseAngle = Math.atan2(
    initVertices[1].y - initVertices[0].y,
    initVertices[1].x - initVertices[0].x,
  );
  const cosA = Math.cos(-baseAngle);
  const sinA = Math.sin(-baseAngle);
  const normalizedInit = initVertices.map((pt) => {
    const dx = pt.x - initVertices[0].x;
    const dy = pt.y - initVertices[0].y;
    return {
      x: dx * cosA - dy * sinA,
      y: dx * sinA + dy * cosA,
    };
  });

  const unpackTheta = (theta: number[]): Point2D[] => {
    const pts: Point2D[] = [{ x: 0, y: 0 }, { x: theta[0], y: 0 }];
    for (let k = 2; k < n; k++) {
      pts.push({
        x: theta[2 * (k - 2) + 1],
        y: theta[2 * (k - 2) + 2],
      });
    }
    return pts;
  };

  const evaluateCost = (pts: Point2D[]) => {
    const residuals = new Array<number>(constraints.length);
    let sumSq = 0;
    let maxAbs = 0;
    for (let c = 0; c < constraints.length; c++) {
      const { a, b, targetDist } = constraints[c];
      const d = Math.hypot(pts[a].x - pts[b].x, pts[a].y - pts[b].y);
      const r = d - targetDist;
      residuals[c] = r;
      sumSq += r * r;
      const absR = Math.abs(r);
      if (absR > maxAbs) maxAbs = absR;
    }
    return { residuals, cost: 0.5 * sumSq, sumSq, maxAbs };
  };

  if (pCount <= 0 || constraints.length === 0) {
    const ev = evaluateCost(normalizedInit);
    const rms =
      constraints.length > 0
        ? Math.sqrt(ev.sumSq / constraints.length) * 1000
        : 0;
    return {
      vertices: normalizedInit,
      rmsErrorMm: Math.round(rms * 10) / 10,
      maxErrorMm: Math.round(ev.maxAbs * 1000 * 10) / 10,
      iterations: 0,
    };
  }

  let theta = new Array<number>(pCount).fill(0);
  theta[0] = Math.abs(normalizedInit[1].x) > 1e-4 ? normalizedInit[1].x : 1.0;
  for (let k = 2; k < n; k++) {
    theta[2 * (k - 2) + 1] = normalizedInit[k].x;
    theta[2 * (k - 2) + 2] = normalizedInit[k].y;
  }

  let currentPts = unpackTheta(theta);
  let currentEval = evaluateCost(currentPts);
  let lambda = 1e-3;
  let acceptedIters = 0;

  for (let iter = 0; iter < 80; iter++) {
    if (currentEval.maxAbs < 1e-7) break;

    const JtJ: number[][] = Array.from({ length: pCount }, () =>
      new Array<number>(pCount).fill(0),
    );
    const negJtr = new Array<number>(pCount).fill(0);

    for (let c = 0; c < constraints.length; c++) {
      const { a, b } = constraints[c];
      const dx = currentPts[a].x - currentPts[b].x;
      const dy = currentPts[a].y - currentPts[b].y;
      const dist = Math.hypot(dx, dy);
      if (dist < 1e-9) continue;

      const ux = dx / dist;
      const uy = dy / dist;
      const r = currentEval.residuals[c];

      // Sparse row entries for vertex a and vertex b
      const rowEntries: { idx: number; val: number }[] = [];
      if (a === 1) {
        rowEntries.push({ idx: 0, val: ux });
      } else if (a >= 2) {
        rowEntries.push({ idx: 2 * (a - 2) + 1, val: ux });
        rowEntries.push({ idx: 2 * (a - 2) + 2, val: uy });
      }

      if (b === 1) {
        rowEntries.push({ idx: 0, val: -ux });
      } else if (b >= 2) {
        rowEntries.push({ idx: 2 * (b - 2) + 1, val: -ux });
        rowEntries.push({ idx: 2 * (b - 2) + 2, val: -uy });
      }

      for (let i = 0; i < rowEntries.length; i++) {
        const ei = rowEntries[i];
        negJtr[ei.idx] -= ei.val * r;
        for (let j = 0; j < rowEntries.length; j++) {
          const ej = rowEntries[j];
          JtJ[ei.idx][ej.idx] += ei.val * ej.val;
        }
      }
    }

    const dampedA = JtJ.map((row, i) => {
      const copy = [...row];
      const diag = Math.max(copy[i], 1e-6);
      copy[i] += lambda * diag;
      return copy;
    });

    const delta = solveLinearSystem(dampedA, negJtr);
    if (!delta) {
      lambda = Math.min(lambda * 10, 1e6);
      continue;
    }

    const maxStep = Math.max(...delta.map((d) => Math.abs(d)));
    if (maxStep < 1e-7) break;

    const candidateTheta = theta.map((v, i) => v + delta[i]);
    if (candidateTheta[0] <= 1e-4) {
      lambda = Math.min(lambda * 5, 1e6);
      continue;
    }

    const candidatePts = unpackTheta(candidateTheta);
    const candidateEval = evaluateCost(candidatePts);

    if (candidateEval.cost < currentEval.cost) {
      const improvement = currentEval.cost - candidateEval.cost;
      theta = candidateTheta;
      currentPts = candidatePts;
      currentEval = candidateEval;
      acceptedIters += 1;
      lambda = Math.max(lambda / 3, 1e-9);
      if (improvement < 1e-11 && maxStep < 1e-5) break;
    } else {
      lambda = Math.min(lambda * 5, 1e6);
      if (lambda >= 1e6) break;
    }
  }

  const rmsMm = Math.sqrt(currentEval.sumSq / constraints.length) * 1000;
  const maxMm = currentEval.maxAbs * 1000;

  return {
    vertices: currentPts,
    rmsErrorMm: Math.round(rmsMm * 10) / 10,
    maxErrorMm: Math.round(maxMm * 10) / 10,
    iterations: acceptedIters,
  };
}

export function solveRoomPolygon(room: InternalRoom): SolvedRoomPolygon {
  const walls = room.walls;
  const n = walls.length;
  const toleranceMm = room.toleranceMm && room.toleranceMm > 0 ? room.toleranceMm : 10;

  const evals = walls.map(evaluateWallChain);
  const measuredCount = evals.filter((e) => e.effectiveLengthM !== null).length;
  const hasUnmeasuredWalls = measuredCount < n;
  const wallLengthsM = evals.map((e) => e.effectiveLengthM ?? 3.0);
  const perimeterM = wallLengthsM.reduce((acc, v) => acc + v, 0);

  const sketchPoints: Point2D[] | null =
    room.sketchVertices && room.sketchVertices.length === n
      ? room.sketchVertices.map((v) => ({
          x: (v.xPct / 100) * 10,
          y: (v.yPct / 100) * 10,
        }))
      : null;

  if (n < 3 || measuredCount < 3) {
    const fallbackVerts = sketchPoints || buildFallbackEstimatedPolygon(wallLengthsM);
    return {
      vertices: fallbackVerts,
      wallLengthsM,
      hasUnmeasuredWalls: true,
      isEstimatedGeometry: true,
      anglesDeg: fallbackVerts.map(() => 90),
      angleDeviationsFrom90Deg: fallbackVerts.map(() => 0),
      areaSqm: computeShoelaceArea(fallbackVerts),
      perimeterM,
      squarenessStatus: 'NEEDS_WALLS',
      squarenessTitle: 'In attesa delle misure dei lati',
      squarenessDetail: `Misura almeno i ${n} lati della stanza per costruire lo schema.`,
      diagDiffMm: null,
      oppositeWallsDiffMm: null,
      maxAngleDeviationDeg: null,
      modelConsistencyErrorMm: null,
      usedDiagonalsCount: 0,
      requiredDiagonalsForRigidity: Math.max(0, n - 3),
      solverMethod: 'ESTIMATED',
      solverRmsErrorMm: null,
      solverMaxErrorMm: null,
      solverConstraintsCount: 0,
      solverIterations: 0,
    };
  }

  const alignedSketch = sketchPoints
    ? alignSketchToBaseEdge(sketchPoints, wallLengthsM[0], perimeterM)
    : null;

  // Known pairwise edge/diagonal distances map & least-squares constraint list
  const distMap = new Map<string, number>();
  const lsConstraints: DistanceConstraint[] = [];
  const addedEdgeKeys = new Set<string>();
  const distinctDiagonalKeys = new Set<string>();

  for (let i = 0; i < n; i++) {
    const j = (i + 1) % n;
    const key = canonicalChordKey(i, j);
    distMap.set(key, wallLengthsM[i]);
    if (evals[i].effectiveLengthM !== null && !addedEdgeKeys.has(key)) {
      addedEdgeKeys.add(key);
      lsConstraints.push({ a: i, b: j, targetDist: wallLengthsM[i] });
    }
  }
  const validDiagonals: { a: number; b: number; len: number; code: string }[] = [];
  for (const d of room.diagonals) {
    const len = parseNumericMeasureM(d.lengthM);
    if (
      len !== null &&
      isNonAdjacentVertices(d.fromVertexIndex, d.toVertexIndex, n)
    ) {
      const a = Math.min(d.fromVertexIndex, d.toVertexIndex);
      const b = Math.max(d.fromVertexIndex, d.toVertexIndex);
      const key = canonicalChordKey(a, b);
      distMap.set(key, len);
      distinctDiagonalKeys.add(key);
      validDiagonals.push({ a, b, len, code: d.code });
      lsConstraints.push({ a, b, targetDist: len });
    }
  }

  const coords: (Point2D | null)[] = Array.from({ length: n }, () => null);
  coords[0] = { x: 0, y: 0 };
  coords[1] = { x: wallLengthsM[0], y: 0 };

  let solvedAll = false;
  if (n === 3) {
    coords[2] = solveThirdVertex(
      coords[0],
      coords[1],
      wallLengthsM[2],
      wallLengthsM[1],
      1,
    );
    solvedAll = true;
  } else if (n === 4) {
    const d02 = distMap.get(canonicalChordKey(0, 2));
    const d13 = distMap.get(canonicalChordKey(1, 3));
    if (d02 !== undefined) {
      // Solve V3 from (V1, V2) via D(0,2) and L2
      const v3 = solveThirdVertex(coords[0], coords[1], d02, wallLengthsM[1], 1);
      coords[2] = v3;
      // Solve V4 from (V1, V3) on opposite side of V2
      const v2Side = signedCrossProductZ(coords[0], v3, coords[1]) >= 0 ? 1 : -1;
      coords[3] = solveThirdVertex(
        coords[0],
        v3,
        wallLengthsM[3],
        wallLengthsM[2],
        (v2Side * -1) as 1 | -1,
      );
      solvedAll = true;
    } else if (d13 !== undefined) {
      // Solve V4 from (V1, V2) via L4 and D(1,3)
      const v4 = solveThirdVertex(coords[0], coords[1], wallLengthsM[3], d13, 1);
      coords[3] = v4;
      // Solve V3 from (V2, V4) on opposite side of V1
      const v1Side = signedCrossProductZ(coords[1], v4, coords[0]) >= 0 ? 1 : -1;
      coords[2] = solveThirdVertex(
        coords[1],
        v4,
        wallLengthsM[1],
        wallLengthsM[2],
        (v1Side * -1) as 1 | -1,
      );
      solvedAll = true;
    }
  } else {
    // General N-gon greedy triangle propagation
    for (let iter = 0; iter < n * 2; iter++) {
      let progressed = false;
      for (let k = 0; k < n; k++) {
        if (coords[k] !== null) continue;
        // Find two already-solved vertices a < b with known distances to k
        outer: for (let a = 0; a < n; a++) {
          if (coords[a] === null) continue;
          const da = distMap.get(canonicalChordKey(a, k));
          if (da === undefined) continue;
          for (let b = a + 1; b < n; b++) {
            if (coords[b] === null) continue;
            const db = distMap.get(canonicalChordKey(b, k));
            if (db === undefined) continue;
            const candPos = solveThirdVertex(coords[a]!, coords[b]!, da, db, 1);
            const candNeg = solveThirdVertex(coords[a]!, coords[b]!, da, db, -1);

            if (alignedSketch && alignedSketch[k]) {
              // Preserve sketch concavity/branch orientation (critical for L-shaped rooms)
              const errPos = dist2d(candPos, alignedSketch[k]);
              const errNeg = dist2d(candNeg, alignedSketch[k]);
              coords[k] = errPos <= errNeg ? candPos : candNeg;
            } else {
              // Fallback: prefer outward convex side away from centroid
              const knownPts = coords.filter((pt): pt is Point2D => pt !== null);
              const cx =
                knownPts.reduce((acc, pt) => acc + pt.x, 0) / knownPts.length;
              const cy =
                knownPts.reduce((acc, pt) => acc + pt.y, 0) / knownPts.length;
              const distPos = Math.hypot(candPos.x - cx, candPos.y - cy);
              const distNeg = Math.hypot(candNeg.x - cx, candNeg.y - cy);
              coords[k] = distPos >= distNeg ? candPos : candNeg;
            }
            progressed = true;
            break outer;
          }
        }
      }
      if (!progressed) break;
    }
    solvedAll = coords.every((c) => c !== null);
  }

  const requiredForRigidity = Math.max(0, n - 3);
  const canRunLeastSquares =
    !hasUnmeasuredWalls && distinctDiagonalKeys.size >= requiredForRigidity;

  let vertices: Point2D[];
  let solverMethod: PolygonSolverMethod = 'ESTIMATED';
  let solverRmsErrorMm: number | null = null;
  let solverMaxErrorMm: number | null = null;
  let solverIterations = 0;

  if (canRunLeastSquares) {
    const seedVerts = solvedAll
      ? (coords as Point2D[])
      : alignedSketch || buildFallbackEstimatedPolygon(wallLengthsM);
    const ls = optimizeVerticesLeastSquares(seedVerts, lsConstraints);
    vertices = ls.vertices;
    solvedAll = true;
    solverMethod = 'LEAST_SQUARES';
    solverRmsErrorMm = ls.rmsErrorMm;
    solverMaxErrorMm = ls.maxErrorMm;
    solverIterations = ls.iterations;
  } else if (solvedAll) {
    vertices = coords as Point2D[];
    solverMethod = 'TRIANGULATION';
  } else {
    vertices = sketchPoints || buildFallbackEstimatedPolygon(wallLengthsM);
    solverMethod = 'ESTIMATED';
  }

  const isEstimatedGeometry = !solvedAll || hasUnmeasuredWalls;

  const anglesDeg = computeInteriorAnglesDeg(vertices);
  const angleDeviationsFrom90Deg = anglesDeg.map((a) => a - 90);
  const maxAngleDev =
    angleDeviationsFrom90Deg.length > 0
      ? Math.max(...angleDeviationsFrom90Deg.map((d) => Math.abs(d)))
      : 0;
  const areaSqm = computeShoelaceArea(vertices);

  // Opposite walls comparison (useful for quads)
  let oppositeWallsDiffMm: number | null = null;
  if (n === 4) {
    const opp13 = Math.round(Math.abs(wallLengthsM[0] - wallLengthsM[2]) * 1000);
    const opp24 = Math.round(Math.abs(wallLengthsM[1] - wallLengthsM[3]) * 1000);
    oppositeWallsDiffMm = Math.max(opp13, opp24);
  }

  // Compare two diagonals when both D1 (V1-V3) & D2 (V2-V4) are present
  let diagDiffMm: number | null = null;
  let modelConsistencyErrorMm: number | null =
    solverMaxErrorMm !== null ? Math.round(solverMaxErrorMm) : null;
  const d02 = distMap.get(canonicalChordKey(0, 2));
  const d13 = distMap.get(canonicalChordKey(1, 3));
  if (n === 4 && d02 !== undefined && d13 !== undefined) {
    diagDiffMm = Math.round(Math.abs(d02 - d13) * 1000);
  }

  let squarenessStatus: RoomSquarenessStatus;
  let squarenessTitle: string;
  let squarenessDetail: string;

  if (n === 3) {
    squarenessStatus = 'TRIANGULAR';
    squarenessTitle = 'Vano triangolare (rigido)';
    squarenessDetail = hasUnmeasuredWalls
      ? 'Schema parziale: completa tutti e 3 i lati.'
      : 'Geometria risolta ai minimi quadrati dai 3 lati misurati.';
  } else if (!solvedAll) {
    squarenessStatus = 'NEEDS_DIAGONAL';
    squarenessTitle = 'Serve una diagonale per fissare la forma';
    squarenessDetail =
      n === 4
        ? 'Inserisci almeno 1 diagonale (es. D1: V1 ↔ V3) nella sezione Diagonali stanza.'
        : `Servono ${requiredForRigidity} diagonali non consecutive per rendere il poligono calcolabile.`;
  } else if (n === 4) {
    const diagTol = Math.max(5, Math.min(toleranceMm, 12));
    const oppDiff = oppositeWallsDiffMm ?? 0;
    const lsSuffix =
      solverMethod === 'LEAST_SQUARES' && solverRmsErrorMm !== null
        ? ` · Minimi quadrati RMS ${solverRmsErrorMm.toFixed(1)} mm`
        : '';

    if (d02 !== undefined && d13 !== undefined && diagDiffMm !== null) {
      if (diagDiffMm <= diagTol && oppDiff > toleranceMm) {
        squarenessStatus = 'IRREGULAR_POLYGON';
        squarenessTitle = 'Fuori squadro / Poligono irregolare';
        squarenessDetail = `Diagonali quasi uguali (Δ ${diagDiffMm} mm) ma lati opposti diversi (scarto ${oppDiff} mm): probabile trapezio isoscele — non raddrizzare a 90° in ufficio${lsSuffix}.`;
      } else if (diagDiffMm > diagTol || maxAngleDev > 0.8 || oppDiff > toleranceMm) {
        squarenessStatus = 'OUT_OF_SQUARE';
        squarenessTitle = 'Fuori squadro / Poligono irregolare';
        squarenessDetail = `Δ diagonali ${diagDiffMm} mm · scostamento angolo max ${maxAngleDev.toFixed(1)}°${oppDiff > toleranceMm ? ` · lati opposti Δ ${oppDiff} mm` : ''}${lsSuffix}. Non forzare a 90° in CAD.`;
      } else {
        squarenessStatus = 'SQUARED';
        squarenessTitle = 'Locale in squadro (rettangolare)';
        squarenessDetail = `D1 ≈ D2 (Δ ${diagDiffMm} mm) e lati opposti coerenti (scostamento max ${maxAngleDev.toFixed(1)}°)${lsSuffix}.`;
      }
    } else if (maxAngleDev > 0.8 || oppDiff > toleranceMm) {
      squarenessStatus = 'OUT_OF_SQUARE';
      squarenessTitle = 'Possibile fuori squadro (1 diagonale)';
      squarenessDetail = `Scostamento da 90°: ${maxAngleDev.toFixed(1)}°${oppDiff > toleranceMm ? ` · lati opposti Δ ${oppDiff} mm` : ''}${lsSuffix}. Aggiungi la 2ª diagonale per controllo incrociato.`;
    } else {
      squarenessStatus = 'SINGLE_DIAGONAL_OK';
      squarenessTitle = 'Geometria bloccata (1 diagonale)';
      squarenessDetail = `Angoli coerenti con 90°${lsSuffix}. Misura la 2ª diagonale per verificare lo squadro con controllo incrociato.`;
    }
  } else {
    squarenessStatus = 'COMPLEX_RIGID';
    squarenessTitle =
      solverMethod === 'LEAST_SQUARES'
        ? `Poligono a ${n} lati ottimizzato (minimi quadrati)`
        : `Poligono a ${n} lati triangolato`;
    const lsSuffix =
      solverRmsErrorMm !== null ? ` · RMS ${solverRmsErrorMm.toFixed(1)} mm` : '';
    squarenessDetail = `Area ${areaSqm.toFixed(2)} m² · Scostamento max da 90°: ${maxAngleDev.toFixed(1)}°${lsSuffix}.`;
  }

  return {
    vertices,
    wallLengthsM,
    hasUnmeasuredWalls,
    isEstimatedGeometry,
    anglesDeg,
    angleDeviationsFrom90Deg,
    areaSqm,
    perimeterM,
    squarenessStatus,
    squarenessTitle,
    squarenessDetail,
    diagDiffMm,
    oppositeWallsDiffMm,
    maxAngleDeviationDeg: maxAngleDev,
    modelConsistencyErrorMm,
    usedDiagonalsCount: validDiagonals.length,
    requiredDiagonalsForRigidity: requiredForRigidity,
    solverMethod,
    solverRmsErrorMm,
    solverMaxErrorMm,
    solverConstraintsCount: lsConstraints.length,
    solverIterations,
  };
}

export function renderRoomSchematicPlanDataUrl(
  room: InternalRoom,
  floorName: string,
  passages: RoomPassage[] = [],
  quality = 0.9,
): string | null {
  if (typeof document === 'undefined') return null;
  const solved = solveRoomPolygon(room);
  const verts = solved.vertices;
  if (verts.length < 3) return null;

  const width = 960;
  const height = 700;
  const canvas = document.createElement('canvas');
  canvas.width = width;
  canvas.height = height;
  const ctx = canvas.getContext('2d');
  if (!ctx) return null;

  // Background
  ctx.fillStyle = '#FFFFFF';
  ctx.fillRect(0, 0, width, height);

  // Subtle architectural grid
  ctx.strokeStyle = '#F1EFEA';
  ctx.lineWidth = 1;
  for (let gx = 40; gx < width; gx += 40) {
    ctx.beginPath();
    ctx.moveTo(gx, 72);
    ctx.lineTo(gx, height - 60);
    ctx.stroke();
  }
  for (let gy = 80; gy < height - 60; gy += 40) {
    ctx.beginPath();
    ctx.moveTo(30, gy);
    ctx.lineTo(width - 30, gy);
    ctx.stroke();
  }

  // Header bar (Leica inspired dark charcoal with red bottom border & yellow center line)
  ctx.fillStyle = '#26282C';
  ctx.fillRect(0, 0, width, 64);
  ctx.fillStyle = '#E30613';
  ctx.fillRect(0, 61, width, 3);

  ctx.fillStyle = '#FFFFFF';
  ctx.font = 'bold 22px system-ui, -apple-system, sans-serif';
  ctx.textAlign = 'left';
  ctx.textBaseline = 'middle';
  ctx.fillText(`${floorName} — ${room.name}`, 24, 24);

  ctx.fillStyle = '#D6D3D1';
  ctx.font = '14px system-ui, -apple-system, sans-serif';
  const subParts = [
    `Sup.: ${solved.areaSqm.toFixed(2)} m²`,
    `Perim.: ${solved.perimeterM.toFixed(2)} m`,
    room.ceilingHeightM?.trim() ? `H locale: ${room.ceilingHeightM.trim()} m` : '',
    solved.isEstimatedGeometry
      ? 'SCHEMA INDICATIVO (manca diagonale/lato)'
      : solved.solverMethod === 'LEAST_SQUARES'
        ? `MINIMI QUADRATI${solved.solverRmsErrorMm !== null ? ` (RMS ${solved.solverRmsErrorMm.toFixed(1)} mm)` : ''}`
        : 'RILIEVO TRIANGOLATO',
  ].filter(Boolean);
  ctx.fillText(subParts.join('  ·  '), 24, 46);

  // Compute bounding box & transform to canvas
  let minX = Infinity;
  let maxX = -Infinity;
  let minY = Infinity;
  let maxY = -Infinity;
  for (const p of verts) {
    if (p.x < minX) minX = p.x;
    if (p.x > maxX) maxX = p.x;
    if (p.y < minY) minY = p.y;
    if (p.y > maxY) maxY = p.y;
  }
  const spanX = Math.max(0.5, maxX - minX);
  const spanY = Math.max(0.5, maxY - minY);
  const padX = 135;
  const padTop = 125;
  const padBottom = 110;
  const scale = Math.min(
    (width - padX * 2) / spanX,
    (height - padTop - padBottom) / spanY,
  );
  const offsetX =
    (width - spanX * scale) / 2 - minX * scale;
  const offsetY =
    padTop + (height - padTop - padBottom - spanY * scale) / 2 - minY * scale;

  const toCanvas = (p: Point2D): Point2D => ({
    x: p.x * scale + offsetX,
    y: p.y * scale + offsetY,
  });
  const canvasVerts = verts.map(toCanvas);

  // Polygon fill
  ctx.beginPath();
  canvasVerts.forEach((p, idx) => {
    if (idx === 0) ctx.moveTo(p.x, p.y);
    else ctx.lineTo(p.x, p.y);
  });
  ctx.closePath();
  ctx.fillStyle =
    solved.squarenessStatus === 'OUT_OF_SQUARE' ||
    solved.squarenessStatus === 'IRREGULAR_POLYGON'
      ? 'rgba(234, 88, 12, 0.08)'
      : 'rgba(110, 139, 107, 0.09)';
  ctx.fill();

  // Diagonals
  room.diagonals.forEach((diag) => {
    const len = parseNumericMeasureM(diag.lengthM);
    const a = canvasVerts[diag.fromVertexIndex];
    const b = canvasVerts[diag.toVertexIndex];
    if (!a || !b) return;
    ctx.save();
    ctx.setLineDash([8, 6]);
    ctx.strokeStyle = '#2563EB';
    ctx.lineWidth = 2;
    ctx.beginPath();
    ctx.moveTo(a.x, a.y);
    ctx.lineTo(b.x, b.y);
    ctx.stroke();
    ctx.restore();

    const mx = (a.x + b.x) / 2;
    const my = (a.y + b.y) / 2;
    const label = `${diag.code} (${len !== null ? `${len.toFixed(3)} m` : '—'})`;
    ctx.font = 'bold 13px monospace';
    const tw = ctx.measureText(label).width;
    ctx.fillStyle = 'rgba(255, 255, 255, 0.94)';
    ctx.fillRect(mx - tw / 2 - 6, my - 11, tw + 12, 22);
    ctx.strokeStyle = '#2563EB';
    ctx.lineWidth = 1;
    ctx.strokeRect(mx - tw / 2 - 6, my - 11, tw + 12, 22);
    ctx.fillStyle = '#1D4ED8';
    ctx.textAlign = 'center';
    ctx.textBaseline = 'middle';
    ctx.fillText(label, mx, my);
  });

  // Centroid for outward label offsets
  const cx = canvasVerts.reduce((s, p) => s + p.x, 0) / canvasVerts.length;
  const cy = canvasVerts.reduce((s, p) => s + p.y, 0) / canvasVerts.length;

  // Walls + Opening ticks
  room.walls.forEach((wall, idx) => {
    const p1 = canvasVerts[idx];
    const p2 = canvasVerts[(idx + 1) % canvasVerts.length];
    if (!p1 || !p2) return;
    const evalRes = evaluateWallChain(wall);
    const hasWarn = evalRes.status === 'OUT_OF_TOLERANCE';

    ctx.strokeStyle = hasWarn ? '#EA580C' : '#1C1917';
    ctx.lineWidth = 5;
    ctx.lineCap = 'round';
    ctx.beginPath();
    ctx.moveTo(p1.x, p1.y);
    ctx.lineTo(p2.x, p2.y);
    ctx.stroke();

    // Draw openings along segment proportionally
    const totalSegSum = wall.segments.reduce(
      (acc, s) => acc + (parseNumericMeasureM(s.lengthM) ?? 0.6),
      0,
    );
    if (totalSegSum > 0) {
      let acc = 0;
      const dx = p2.x - p1.x;
      const dy = p2.y - p1.y;
      const wallPx = Math.hypot(dx, dy);
      const nx = wallPx > 0 ? -dy / wallPx : 0;
      const ny = wallPx > 0 ? dx / wallPx : 0;
      for (const seg of wall.segments) {
        const segLen = parseNumericMeasureM(seg.lengthM) ?? 0.6;
        const t0 = acc / totalSegSum;
        const t1 = (acc + segLen) / totalSegSum;
        acc += segLen;
        if (seg.kind !== 'APERTURA') continue;
        const sx0 = p1.x + dx * t0;
        const sy0 = p1.y + dy * t0;
        const sx1 = p1.x + dx * t1;
        const sy1 = p1.y + dy * t1;
        ctx.strokeStyle = seg.openingType === 'PORTA' ? '#DC2626' : '#0284C7';
        ctx.lineWidth = 7;
        ctx.beginPath();
        ctx.moveTo(sx0, sy0);
        ctx.lineTo(sx1, sy1);
        ctx.stroke();

        // Thin architectural window/door double bar offset
        ctx.strokeStyle = '#FFFFFF';
        ctx.lineWidth = 2;
        ctx.beginPath();
        ctx.moveTo(sx0 + nx * 1.5, sy0 + ny * 1.5);
        ctx.lineTo(sx1 + nx * 1.5, sy1 + ny * 1.5);
        ctx.stroke();
      }
    }

    // Wall dimension label outside polygon
    const mx = (p1.x + p2.x) / 2;
    const my = (p1.y + p2.y) / 2;
    let outX = mx - cx;
    let outY = my - cy;
    const outMag = Math.hypot(outX, outY) || 1;
    outX /= outMag;
    outY /= outMag;
    const lx = mx + outX * 34;
    const ly = my + outY * 34;

    const valLabel =
      evalRes.effectiveLengthM !== null
        ? `${wall.code}: ${evalRes.effectiveLengthM.toFixed(3)} m`
        : `${wall.code}: —`;
    const subLabel =
      evalRes.deltaMm !== null
        ? ` (${evalRes.deltaMm >= 0 ? '+' : ''}${evalRes.deltaMm} mm)`
        : '';
    const fullText = `${valLabel}${subLabel}`;
    ctx.font = 'bold 13px system-ui, -apple-system, sans-serif';
    const tw = ctx.measureText(fullText).width;
    ctx.fillStyle = hasWarn ? '#FFF7ED' : '#FAF9F6';
    ctx.fillRect(lx - tw / 2 - 7, ly - 12, tw + 14, 24);
    ctx.strokeStyle = hasWarn ? '#EA580C' : '#A8A29E';
    ctx.lineWidth = 1.2;
    ctx.strokeRect(lx - tw / 2 - 7, ly - 12, tw + 14, 24);
    ctx.fillStyle = hasWarn ? '#C2410C' : '#1C1917';
    ctx.textAlign = 'center';
    ctx.textBaseline = 'middle';
    ctx.fillText(fullText, lx, ly);
  });

  // Vertices & interior angle callouts
  canvasVerts.forEach((p, idx) => {
    ctx.beginPath();
    ctx.arc(p.x, p.y, 12, 0, Math.PI * 2);
    ctx.fillStyle = '#E30613';
    ctx.fill();
    ctx.strokeStyle = '#FFFFFF';
    ctx.lineWidth = 2;
    ctx.stroke();

    ctx.fillStyle = '#FFFFFF';
    ctx.font = 'bold 11px system-ui, sans-serif';
    ctx.textAlign = 'center';
    ctx.textBaseline = 'middle';
    ctx.fillText(`V${idx + 1}`, p.x, p.y);

    if (!solved.isEstimatedGeometry && solved.anglesDeg[idx] !== undefined) {
      const toCenterX = cx - p.x;
      const toCenterY = cy - p.y;
      const mag = Math.hypot(toCenterX, toCenterY) || 1;
      const ax = p.x + (toCenterX / mag) * 26;
      const ay = p.y + (toCenterY / mag) * 26;
      ctx.fillStyle =
        Math.abs(solved.anglesDeg[idx] - 90) > 0.8 ? '#C2410C' : '#1D6F42';
      ctx.font = 'bold 12px monospace';
      ctx.fillText(`${solved.anglesDeg[idx].toFixed(1)}°`, ax, ay);
    }
  });

  // Bottom status bar (Squareness verification & adjacent passages)
  ctx.fillStyle = '#F5F5F4';
  ctx.fillRect(0, height - 56, width, 56);
  ctx.strokeStyle = '#D6D3D1';
  ctx.lineWidth = 1;
  ctx.beginPath();
  ctx.moveTo(0, height - 56);
  ctx.lineTo(width, height - 56);
  ctx.stroke();

  const statusColor =
    solved.squarenessStatus === 'OUT_OF_SQUARE' ||
    solved.squarenessStatus === 'IRREGULAR_POLYGON'
      ? '#C2410C'
      : solved.squarenessStatus === 'NEEDS_DIAGONAL'
        ? '#B45309'
        : '#1D6F42';
  ctx.fillStyle = statusColor;
  ctx.font = 'bold 14px system-ui, sans-serif';
  ctx.textAlign = 'left';
  ctx.fillText(
    `${solved.squarenessTitle} — ${solved.squarenessDetail}`,
    20,
    height - 35,
  );

  const relatedPassages = passages.filter(
    (p) => p.fromRoomId === room.id || p.toRoomId === room.id,
  );
  ctx.fillStyle = '#57534E';
  ctx.font = '12px system-ui, sans-serif';
  ctx.fillText(
    relatedPassages.length > 0
      ? `Spessori/varchi collegati: ${relatedPassages
          .map((p) => `${p.openingLabel || 'Varco'} (${p.wallThicknessM || '?'} m)`)
          .join(' · ')}`
      : 'Rilievo Interno Planimetrico — Rilievo Disto',
    20,
    height - 15,
  );

  return canvas.toDataURL('image/jpeg', quality);
}

export function getDefaultRectangularVertices(): RoomSketchVertex[] {
  return [
    { id: makeInternalId('vx'), label: 'A', xPct: 20, yPct: 20 },
    { id: makeInternalId('vx'), label: 'B', xPct: 80, yPct: 20 },
    { id: makeInternalId('vx'), label: 'C', xPct: 80, yPct: 80 },
    { id: makeInternalId('vx'), label: 'D', xPct: 20, yPct: 80 },
  ];
}

export function getDefaultLShapedVertices(): RoomSketchVertex[] {
  return [
    { id: makeInternalId('vx'), label: 'A', xPct: 20, yPct: 20 },
    { id: makeInternalId('vx'), label: 'B', xPct: 80, yPct: 20 },
    { id: makeInternalId('vx'), label: 'C', xPct: 80, yPct: 52 },
    { id: makeInternalId('vx'), label: 'D', xPct: 52, yPct: 52 },
    { id: makeInternalId('vx'), label: 'E', xPct: 52, yPct: 80 },
    { id: makeInternalId('vx'), label: 'F', xPct: 20, yPct: 80 },
  ];
}

function perpendicularDistance(p: Point2D, p1: Point2D, p2: Point2D): number {
  const dx = p2.x - p1.x;
  const dy = p2.y - p1.y;
  const lenSq = dx * dx + dy * dy;
  if (lenSq === 0) return Math.hypot(p.x - p1.x, p.y - p1.y);
  const u = ((p.x - p1.x) * dx + (p.y - p1.y) * dy) / lenSq;
  const clampedU = Math.max(0, Math.min(1, u));
  const projX = p1.x + clampedU * dx;
  const projY = p1.y + clampedU * dy;
  return Math.hypot(p.x - projX, p.y - projY);
}

export function simplifyPointsRDP(points: Point2D[], epsilon: number): Point2D[] {
  if (points.length <= 2) return [...points];
  let maxDist = 0;
  let index = 0;
  const last = points.length - 1;
  for (let i = 1; i < last; i++) {
    const d = perpendicularDistance(points[i], points[0], points[last]);
    if (d > maxDist) {
      maxDist = d;
      index = i;
    }
  }
  if (maxDist > epsilon) {
    const left = simplifyPointsRDP(points.slice(0, index + 1), epsilon);
    const right = simplifyPointsRDP(points.slice(index), epsilon);
    return left.slice(0, -1).concat(right);
  }
  return [points[0], points[last]];
}

export function normalizeFreehandStrokeToVertices(
  rawPoints: Point2D[],
  canvasWidth: number,
  canvasHeight: number,
): RoomSketchVertex[] {
  const width = Math.max(100, canvasWidth);
  const height = Math.max(100, canvasHeight);

  // Filter jittery points
  const filtered: Point2D[] = [];
  for (const pt of rawPoints) {
    if (filtered.length === 0) {
      filtered.push(pt);
    } else {
      const prev = filtered[filtered.length - 1];
      if (Math.hypot(pt.x - prev.x, pt.y - prev.y) >= 4) {
        filtered.push(pt);
      }
    }
  }

  if (filtered.length < 8) {
    return getDefaultRectangularVertices();
  }

  // Auto-closure: connect end to start if not already close
  const startPt = filtered[0];
  const endPt = filtered[filtered.length - 1];
  if (Math.hypot(endPt.x - startPt.x, endPt.y - startPt.y) > 8) {
    filtered.push({ x: startPt.x, y: startPt.y });
  }

  // Calculate bounding box
  let minX = Infinity;
  let maxX = -Infinity;
  let minY = Infinity;
  let maxY = -Infinity;
  for (const p of filtered) {
    if (p.x < minX) minX = p.x;
    if (p.x > maxX) maxX = p.x;
    if (p.y < minY) minY = p.y;
    if (p.y > maxY) maxY = p.y;
  }
  const spanX = maxX - minX;
  const spanY = maxY - minY;
  if (spanX < 35 || spanY < 35) {
    return getDefaultRectangularVertices();
  }

  // Adaptive epsilon based on stroke size
  const diag = Math.hypot(spanX, spanY);
  let eps = Math.max(15, diag * 0.05);

  let simplified = simplifyPointsRDP(filtered, eps);

  let attempts = 0;
  while (simplified.length > 10 && attempts < 5) {
    eps *= 1.35;
    simplified = simplifyPointsRDP(filtered, eps);
    attempts++;
  }

  // Remove duplicate closed endpoint
  if (simplified.length > 1) {
    const f = simplified[0];
    const l = simplified[simplified.length - 1];
    if (Math.hypot(f.x - l.x, f.y - l.y) < 25) {
      simplified.pop();
    }
  }

  // Collinear reduction loop
  let verts = [...simplified];
  let changed = true;
  let loops = 0;
  while (changed && verts.length > 3 && loops < 5) {
    changed = false;
    loops++;
    const nextVerts: Point2D[] = [];
    const n = verts.length;
    for (let i = 0; i < n; i++) {
      const prev = verts[(i - 1 + n) % n];
      const curr = verts[i];
      const next = verts[(i + 1) % n];
      const v1x = curr.x - prev.x;
      const v1y = curr.y - prev.y;
      const v2x = next.x - curr.x;
      const v2y = next.y - curr.y;
      const m1 = Math.hypot(v1x, v1y);
      const m2 = Math.hypot(v2x, v2y);
      if (m1 < 10 || m2 < 10) {
        changed = true;
        continue;
      }
      const dot = (v1x * v2x + v1y * v2y) / (m1 * m2);
      const clampedDot = Math.max(-1, Math.min(1, dot));
      const angleTurnDeg = (Math.acos(clampedDot) * 180) / Math.PI;
      // If turn is less than 24°, it's nearly straight
      if (angleTurnDeg < 24) {
        changed = true;
        continue;
      }
      nextVerts.push(curr);
    }
    if (nextVerts.length >= 3) {
      verts = nextVerts;
    }
  }

  if (verts.length < 3) {
    return getDefaultRectangularVertices();
  }

  // Check orientation (signed area): make clockwise
  let area = 0;
  for (let i = 0; i < verts.length; i++) {
    const a = verts[i];
    const b = verts[(i + 1) % verts.length];
    area += a.x * b.y - b.x * a.y;
  }
  if (area < 0) {
    verts.reverse();
  }

  // Start with top-left vertex as 'A'
  let bestIdx = 0;
  let minScore = Infinity;
  for (let i = 0; i < verts.length; i++) {
    const score = verts[i].y * 1.5 + verts[i].x;
    if (score < minScore) {
      minScore = score;
      bestIdx = i;
    }
  }
  if (bestIdx > 0) {
    verts = [...verts.slice(bestIdx), ...verts.slice(0, bestIdx)];
  }

  // Convert to percentage coordinates (0..100)
  return verts.map((pt, idx) => {
    const label = String.fromCharCode(65 + (idx % 26));
    const xPct = Math.round(Math.max(5, Math.min(95, (pt.x / width) * 100)) * 10) / 10;
    const yPct = Math.round(Math.max(5, Math.min(95, (pt.y / height) * 100)) * 10) / 10;
    return {
      id: makeInternalId('vx'),
      label,
      xPct,
      yPct,
    };
  });
}

export function buildWallsFromSketchVertices(
  vertices: RoomSketchVertex[],
  existingWalls?: InternalWall[],
): InternalWall[] {
  const n = vertices.length;
  if (n < 3) {
    return existingWalls && existingWalls.length >= 3
      ? existingWalls
      : [
          createEmptyWall(1, 'BLIND'),
          createEmptyWall(2, 'BLIND'),
          createEmptyWall(3, 'BLIND'),
          createEmptyWall(4, 'BLIND'),
        ];
  }

  const existingMap = new Map<string, InternalWall>();
  if (existingWalls) {
    existingWalls.forEach((w, idx) => {
      existingMap.set(`idx_${idx}`, w);
      existingMap.set(w.code, w);
    });
  }

  const walls: InternalWall[] = [];
  for (let i = 0; i < n; i++) {
    const v1 = vertices[i];
    const v2 = vertices[(i + 1) % n];
    const wallCode = `L${i + 1}`;
    const wallLabel = `Parete ${v1.label}${v2.label} (${wallCode})`;
    const existing = existingMap.get(wallCode) || existingMap.get(`idx_${i}`);

    walls.push({
      id: existing ? existing.id : makeInternalId('wall'),
      code: wallCode,
      label: wallLabel,
      totalLengthM: existing?.totalLengthM || '',
      totalScreenImgPath: existing?.totalScreenImgPath || null,
      toleranceMm: existing?.toleranceMm || 10,
      thicknessM: existing?.thicknessM || DEFAULT_WALL_THICKNESS_M,
      openings: existing?.openings ? existing.openings : [],
      segments:
        existing?.segments && existing.segments.length > 0
          ? existing.segments
          : [createSegment('MURO', 1, 'FINESTRA', `Muro ${v1.label}-${v2.label}`)],
      notes: existing?.notes || '',
    });
  }
  return walls;
}

export function getRecommendedDiagonalsForVertices(
  vertices: RoomSketchVertex[],
  existingDiagonals?: RoomDiagonal[],
): RoomDiagonal[] {
  const n = vertices.length;
  if (n < 4) return [];
  const existingMap = new Map<string, RoomDiagonal>();
  if (existingDiagonals) {
    existingDiagonals.forEach((d) => {
      existingMap.set(canonicalChordKey(d.fromVertexIndex, d.toVertexIndex), d);
    });
  }

  const result: RoomDiagonal[] = [];
  let dCount = 1;

  if (n === 4) {
    const pairs = [
      { from: 0, to: 2, code: 'D1' },
      { from: 1, to: 3, code: 'D2' },
    ];
    for (const p of pairs) {
      const key = canonicalChordKey(p.from, p.to);
      const ex = existingMap.get(key);
      result.push({
        id: ex?.id || makeInternalId('diag'),
        code: ex?.code || p.code,
        fromVertexIndex: p.from,
        toVertexIndex: p.to,
        lengthM: ex?.lengthM || '',
        screenImgPath: ex?.screenImgPath || null,
        notes: ex?.notes || '',
        timestampMillis: ex?.timestampMillis || Date.now(),
      });
    }
    return result;
  }

  for (let k = 2; k <= n - 2; k++) {
    const key = canonicalChordKey(0, k);
    const ex = existingMap.get(key);
    result.push({
      id: ex?.id || makeInternalId('diag'),
      code: ex?.code || `D${dCount++}`,
      fromVertexIndex: 0,
      toVertexIndex: k,
      lengthM: ex?.lengthM || '',
      screenImgPath: ex?.screenImgPath || null,
      notes: ex?.notes || '',
      timestampMillis: ex?.timestampMillis || Date.now(),
    });
  }
  return result;
}

export interface OutwardWallFrame {
  wallIndex: number;
  innerA: Point2D;
  innerB: Point2D;
  outerA: Point2D;
  outerB: Point2D;
  lengthM: number;
  thicknessM: number;
  ux: number;
  uy: number;
  outX: number;
  outY: number;
  inX: number;
  inY: number;
}

function intersectLines(
  p1: Point2D,
  d1x: number,
  d1y: number,
  p2: Point2D,
  d2x: number,
  d2y: number,
): Point2D | null {
  const denom = d1x * d2y - d1y * d2x;
  if (Math.abs(denom) < 1e-6) return null;
  const dx = p2.x - p1.x;
  const dy = p2.y - p1.y;
  const t = (dx * d2y - dy * d2x) / denom;
  return {
    x: p1.x + t * d1x,
    y: p1.y + t * d1y,
  };
}

export function computeOutwardEdgeFrames(
  vertices: Point2D[],
  wallThicknessesM: number[],
): OutwardWallFrame[] {
  const n = vertices.length;
  if (n < 3) return [];

  // Signed area > 0 means CCW in standard math coords (y up), or CW in y-down SVG coords.
  // In both coordinate conventions, if we test candidate normal against signedArea2:
  // For an edge A -> B, left normal (-dy, dx) points INWARD when signedArea2 > 0, and OUTWARD when signedArea2 < 0.
  let signedArea2 = 0;
  for (let i = 0; i < n; i++) {
    const a = vertices[i];
    const b = vertices[(i + 1) % n];
    signedArea2 += a.x * b.y - b.x * a.y;
  }
  const outwardSign = signedArea2 >= 0 ? 1 : -1;
  // Wait: verify! Suppose vertices are (0,0)->(4,0)->(4,3)->(0,3) in SVG y-down:
  // signedArea2 = 0*0 - 0 + (4*3 - 4*0) + (4*3 - 0*3) + 0 = +24 (> 0).
  // Top edge (0,0)->(4,0) has dx=4, dy=0 -> ux=1, uy=0.
  // Its outward normal (pointing UP in y-down, i.e. y < 0) is (uy, -ux) = (0, -1).
  // Wait: (+dy, -dx) = (0, -4) -> (uy, -ux)!
  // Let's check for right edge (4,0)->(4,3): dx=0, dy=3 -> ux=0, uy=1.
  // Outward (right, x > 4) = (uy, -ux) = (1, 0)!
  // So when signedArea2 > 0: outward = (uy, -ux). When signedArea2 < 0: outward = (-uy, ux).
  // Therefore outward = (outwardSign * uy, -outwardSign * ux).

  const rawEdges = vertices.map((a, i) => {
    const b = vertices[(i + 1) % n];
    const dx = b.x - a.x;
    const dy = b.y - a.y;
    const len = Math.hypot(dx, dy);
    const ux = len > 1e-9 ? dx / len : 1;
    const uy = len > 1e-9 ? dy / len : 0;
    const outX = outwardSign * uy;
    const outY = -outwardSign * ux;
    const t = Math.max(0.05, wallThicknessesM[i] ?? 0.3);
    const shiftA = { x: a.x + outX * t, y: a.y + outY * t };
    const shiftB = { x: b.x + outX * t, y: b.y + outY * t };
    return { a, b, len, ux, uy, outX, outY, t, shiftA, shiftB };
  });

  const outerCorners: Point2D[] = [];
  for (let i = 0; i < n; i++) {
    const prev = rawEdges[(i - 1 + n) % n];
    const curr = rawEdges[i];
    const inter = intersectLines(
      prev.shiftA,
      prev.ux,
      prev.uy,
      curr.shiftA,
      curr.ux,
      curr.uy,
    );
    const maxMiter = Math.max(prev.t, curr.t) * 3.0;
    if (inter && Math.hypot(inter.x - curr.a.x, inter.y - curr.a.y) <= maxMiter) {
      outerCorners.push(inter);
    } else {
      outerCorners.push({
        x: (prev.shiftB.x + curr.shiftA.x) / 2,
        y: (prev.shiftB.y + curr.shiftA.y) / 2,
      });
    }
  }

  return rawEdges.map((e, i) => ({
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
  }));
}

export function projectPointOntoSegment(
  p: Point2D,
  a: Point2D,
  b: Point2D,
): { dist: number; t: number; proj: Point2D; distFromStartM: number } {
  const dx = b.x - a.x;
  const dy = b.y - a.y;
  const lenSq = dx * dx + dy * dy;
  if (lenSq < 1e-12) {
    return { dist: Math.hypot(p.x - a.x, p.y - a.y), t: 0, proj: { ...a }, distFromStartM: 0 };
  }
  const dot = (p.x - a.x) * dx + (p.y - a.y) * dy;
  const t = Math.max(0, Math.min(1, dot / lenSq));
  const proj = { x: a.x + t * dx, y: a.y + t * dy };
  const len = Math.sqrt(lenSq);
  return {
    dist: Math.hypot(p.x - proj.x, p.y - proj.y),
    t,
    proj,
    distFromStartM: t * len,
  };
}

export interface WallDimensionSpan {
  id: string;
  kind: 'LEFT_JAMB' | 'PILLAR' | 'RIGHT_JAMB' | 'OPENING_WIDTH';
  startM: number;
  endM: number;
  lengthM: number;
  label: string;
  leftOpeningId?: string;
  rightOpeningId?: string;
  openingId?: string;
}

export function sortWallOpenings(openings: WallOpening[]): WallOpening[] {
  return [...openings].sort((a, b) => a.offsetM - b.offsetM);
}

export function computeWallDimensionSpans(
  wallLengthM: number,
  openings: WallOpening[],
): WallDimensionSpan[] {
  const sorted = sortWallOpenings(openings);
  if (sorted.length === 0 || wallLengthM <= 0) return [];

  const spans: WallDimensionSpan[] = [];
  let cursor = 0;

  sorted.forEach((op, idx) => {
    const w = parseNumericMeasureM(op.widthM) ?? 0.8;
    const start = Math.max(0, Math.min(wallLengthM, op.offsetM));
    const end = Math.max(start, Math.min(wallLengthM, start + w));

    const gapLen = Math.max(0, start - cursor);
    if (idx === 0) {
      spans.push({
        id: `jamb_left_${op.id}`,
        kind: 'LEFT_JAMB',
        startM: 0,
        endM: start,
        lengthM: gapLen,
        label: 'Spalletta SX',
        rightOpeningId: op.id,
      });
    } else {
      const prevOp = sorted[idx - 1];
      spans.push({
        id: `pillar_${prevOp.id}_${op.id}`,
        kind: 'PILLAR',
        startM: cursor,
        endM: start,
        lengthM: gapLen,
        label: `Pilastrino ${prevOp.label}-${op.label}`,
        leftOpeningId: prevOp.id,
        rightOpeningId: op.id,
      });
    }

    spans.push({
      id: `op_width_${op.id}`,
      kind: 'OPENING_WIDTH',
      startM: start,
      endM: end,
      lengthM: end - start,
      label: op.label,
      openingId: op.id,
    });

    cursor = end;
  });

  const lastOp = sorted[sorted.length - 1];
  spans.push({
    id: `jamb_right_${lastOp.id}`,
    kind: 'RIGHT_JAMB',
    startM: cursor,
    endM: wallLengthM,
    lengthM: Math.max(0, wallLengthM - cursor),
    label: 'Spalletta DX',
    leftOpeningId: lastOp.id,
  });

  return spans;
}

export function applyDimensionQuoteEdit(
  wallLengthM: number,
  openings: WallOpening[],
  span: WallDimensionSpan,
  newMeasureM: number,
): WallOpening[] {
  const sorted = sortWallOpenings(openings);
  const val = Math.max(0, newMeasureM);

  if (span.kind === 'LEFT_JAMB' && span.rightOpeningId) {
    const idx = sorted.findIndex((o) => o.id === span.rightOpeningId);
    if (idx === -1) return openings;
    const target = sorted[idx];
    const w = parseNumericMeasureM(target.widthM) ?? 0.8;
    const nextOp = sorted[idx + 1];
    const maxOffset = nextOp
      ? Math.max(0, nextOp.offsetM - w)
      : Math.max(0, wallLengthM - w);
    const nextOffset = Math.max(0, Math.min(maxOffset, val));
    return sorted.map((o) =>
      o.id === target.id
        ? { ...o, offsetM: Math.round(nextOffset * 1000) / 1000 }
        : o,
    );
  }

  if (span.kind === 'RIGHT_JAMB' && span.leftOpeningId) {
    const idx = sorted.findIndex((o) => o.id === span.leftOpeningId);
    if (idx === -1) return openings;
    const target = sorted[idx];
    const w = parseNumericMeasureM(target.widthM) ?? 0.8;
    const prevOp = idx > 0 ? sorted[idx - 1] : null;
    const minOffset = prevOp
      ? prevOp.offsetM + (parseNumericMeasureM(prevOp.widthM) ?? 0.8)
      : 0;
    const maxOffset = Math.max(minOffset, wallLengthM - w);
    const desiredOffset = wallLengthM - val - w;
    const nextOffset = Math.max(minOffset, Math.min(maxOffset, desiredOffset));
    return sorted.map((o) =>
      o.id === target.id
        ? { ...o, offsetM: Math.round(nextOffset * 1000) / 1000 }
        : o,
    );
  }

  if (span.kind === 'PILLAR' && span.leftOpeningId && span.rightOpeningId) {
    const leftIdx = sorted.findIndex((o) => o.id === span.leftOpeningId);
    const rightIdx = sorted.findIndex((o) => o.id === span.rightOpeningId);
    if (leftIdx === -1 || rightIdx === -1) return openings;
    const leftOp = sorted[leftIdx];
    const rightOp = sorted[rightIdx];
    const wLeft = parseNumericMeasureM(leftOp.widthM) ?? 0.8;
    const wRight = parseNumericMeasureM(rightOp.widthM) ?? 0.8;
    const nextAfterRight = sorted[rightIdx + 1];
    const maxRightOffset = nextAfterRight
      ? Math.max(0, nextAfterRight.offsetM - wRight)
      : Math.max(0, wallLengthM - wRight);
    const desiredRightOffset = leftOp.offsetM + wLeft + val;

    if (desiredRightOffset <= maxRightOffset + 1e-6) {
      return sorted.map((o) =>
        o.id === rightOp.id
          ? {
              ...o,
              offsetM: Math.round(Math.min(maxRightOffset, desiredRightOffset) * 1000) / 1000,
            }
          : o,
      );
    }

    // If moving right opening hits wall limit, push right opening to limit and pull left opening if needed
    const prevBeforeLeft = leftIdx > 0 ? sorted[leftIdx - 1] : null;
    const minLeftOffset = prevBeforeLeft
      ? prevBeforeLeft.offsetM + (parseNumericMeasureM(prevBeforeLeft.widthM) ?? 0.8)
      : 0;
    const clampedRightOffset = maxRightOffset;
    const nextLeftOffset = Math.max(
      minLeftOffset,
      Math.min(leftOp.offsetM, clampedRightOffset - val - wLeft),
    );
    return sorted.map((o) => {
      if (o.id === rightOp.id) {
        return { ...o, offsetM: Math.round(clampedRightOffset * 1000) / 1000 };
      }
      if (o.id === leftOp.id) {
        return { ...o, offsetM: Math.round(nextLeftOffset * 1000) / 1000 };
      }
      return o;
    });
  }

  return openings;
}


