import {
  InternalFloor,
  InternalRoom,
  InternalSurveyData,
  OpeningHingeSide,
  OpeningSwingSide,
  RoomPlanPlacement,
  WallOpening,
} from '../types/survey';
import { sanitizeName } from './exportManager';
import {
  computeOutwardEdgeFrames,
  DEFAULT_WALL_THICKNESS_M,
  OutwardWallFrame,
  parseNumericMeasureM,
  Point2D,
  SolvedRoomPolygon,
  solveRoomPolygon,
} from './internalGeometry';

interface FloorLayerPalette {
  wallAci: number;
  openingsAci: number;
  textAci: number;
}

const FLOOR_ACI_PALETTE: FloorLayerPalette[] = [
  { wallAci: 7, openingsAci: 1, textAci: 3 },    // P0: White/Black walls, Red openings, Green text
  { wallAci: 5, openingsAci: 30, textAci: 4 },   // P1: Blue walls, Orange openings, Cyan text
  { wallAci: 6, openingsAci: 2, textAci: 94 },   // P2: Magenta walls, Yellow openings, Light-green text
  { wallAci: 140, openingsAci: 12, textAci: 42 }, // P3: Indigo walls, Brick openings, Amber text
  { wallAci: 170, openingsAci: 22, textAci: 84 }, // P4: Violet walls, Coral openings, Mint text
  { wallAci: 210, openingsAci: 52, textAci: 132 }, // P5: Rose walls, Gold openings, Teal text
];

interface DxfLayerDef {
  name: string;
  aciColor: number;
}

interface DxfEntityCollector {
  entities: string[];
  allocHandle: () => string;
  minX: number;
  minY: number;
  maxX: number;
  maxY: number;
  trackPoint: (x: number, y: number) => void;
}

interface PlacedRoomExportItem {
  room: InternalRoom;
  solved: SolvedRoomPolygon;
  frames: OutwardWallFrame[];
  innerVerts: Point2D[];
  outerCorners: Point2D[];
  centroid: Point2D;
}

interface OpeningInterval {
  startM: number;
  endM: number;
}

function fmtNum(val: number): string {
  const rounded = Math.abs(val) < 1e-7 ? 0 : val;
  return rounded.toFixed(4);
}

function sanitizeDxfText(raw: string): string {
  // Strip control characters and preserve clean ASCII/Latin readable CAD text
  return raw
    .replace(/[\r\n\t]+/g, ' ')
    .replace(/²/g, '2')
    .replace(/€/g, 'EUR')
    .trim();
}

function normalizeDeg(deg: number): number {
  const m = ((deg % 360) + 360) % 360;
  return Math.abs(m - 360) < 1e-6 ? 0 : m;
}

function makeReadableTextAngleDeg(ux: number, uy: number): number {
  let deg = (Math.atan2(uy, ux) * 180) / Math.PI;
  if (deg > 90) deg -= 180;
  if (deg <= -90) deg += 180;
  return normalizeDeg(deg);
}

function rotatePointWorld(
  pt: Point2D,
  pivot: Point2D,
  trans: Point2D,
  cosA: number,
  sinA: number,
): Point2D {
  const rx = pt.x - pivot.x;
  const ry = pt.y - pivot.y;
  return {
    x: trans.x + rx * cosA - ry * sinA,
    y: trans.y + rx * sinA + ry * cosA,
  };
}

function rotateVecWorld(vx: number, vy: number, cosA: number, sinA: number): Point2D {
  return {
    x: vx * cosA - vy * sinA,
    y: vx * sinA + vy * cosA,
  };
}

function worldToDxf(p: Point2D, shiftX = 0, shiftY = 0): Point2D {
  // Canvas/world space is Y-down; AutoCAD DXF space is Y-up -> negate Y
  return {
    x: p.x + shiftX,
    y: -p.y + shiftY,
  };
}

function mergeOpeningIntervals(
  wallLengthM: number,
  openings: WallOpening[],
): OpeningInterval[] {
  if (wallLengthM <= 0.02 || openings.length === 0) return [];
  const raw = openings
    .map((op) => {
      const w = Math.min(
        wallLengthM,
        Math.max(0.2, parseNumericMeasureM(op.widthM) ?? 0.8),
      );
      const startM = Math.max(0, Math.min(wallLengthM - w, op.offsetM));
      const endM = Math.min(wallLengthM, startM + w);
      return { startM, endM };
    })
    .filter((iv) => iv.endM - iv.startM > 0.01)
    .sort((a, b) => a.startM - b.startM);

  const merged: OpeningInterval[] = [];
  for (const iv of raw) {
    const prev = merged[merged.length - 1];
    if (prev && iv.startM <= prev.endM + 0.005) {
      prev.endM = Math.max(prev.endM, iv.endM);
    } else {
      merged.push({ ...iv });
    }
  }
  return merged;
}

function dedupePts(pts: Point2D[]): Point2D[] {
  const out: Point2D[] = [];
  for (const p of pts) {
    const last = out[out.length - 1];
    if (!last || Math.hypot(p.x - last.x, p.y - last.y) > 1e-4) {
      out.push(p);
    }
  }
  if (out.length > 1) {
    const first = out[0];
    const last = out[out.length - 1];
    if (Math.hypot(first.x - last.x, first.y - last.y) <= 1e-4) {
      out.pop();
    }
  }
  return out;
}

function polygonArea2D(pts: Point2D[]): number {
  if (pts.length < 3) return 0;
  let sum = 0;
  for (let i = 0; i < pts.length; i++) {
    const a = pts[i];
    const b = pts[(i + 1) % pts.length];
    sum += a.x * b.y - b.x * a.y;
  }
  return Math.abs(sum) / 2;
}

function buildInterruptedWallPolylinesDxf(
  item: PlacedRoomExportItem,
  shiftX: number,
  shiftY: number,
): Point2D[][] {
  const frames = item.frames;
  const n = frames.length;
  if (n < 3) return [];

  const wallIntervals = frames.map((f, idx) =>
    mergeOpeningIntervals(f.lengthM, item.room.walls[idx]?.openings ?? []),
  );
  const hasAnyOpening = wallIntervals.some((list) => list.length > 0);

  if (!hasAnyOpening) {
    const innerLoop = dedupePts(
      item.innerVerts.map((p) => worldToDxf(p, shiftX, shiftY)),
    );
    const outerLoop = dedupePts(
      item.outerCorners.map((p) => worldToDxf(p, shiftX, shiftY)),
    );
    const loops: Point2D[][] = [];
    if (innerLoop.length >= 3) loops.push(innerLoop);
    if (outerLoop.length >= 3) loops.push(outerLoop);
    return loops;
  }

  // Build ordered list of openings around the closed perimeter
  interface GapRef {
    wallIdx: number;
    startM: number;
    endM: number;
  }
  const gaps: GapRef[] = [];
  wallIntervals.forEach((list, wallIdx) => {
    list.forEach((iv) => {
      gaps.push({ wallIdx, startM: iv.startM, endM: iv.endM });
    });
  });

  const pointAlongFrame = (
    f: OutwardWallFrame,
    distM: number,
  ): { inner: Point2D; outer: Point2D } => {
    const inner = {
      x: f.innerA.x + f.ux * distM,
      y: f.innerA.y + f.uy * distM,
    };
    const outer = {
      x: inner.x + f.outX * f.thicknessM,
      y: inner.y + f.outY * f.thicknessM,
    };
    return { inner, outer };
  };

  const masonryPolygons: Point2D[][] = [];

  for (let gIdx = 0; gIdx < gaps.length; gIdx++) {
    const currGap = gaps[gIdx];
    const nextGap = gaps[(gIdx + 1) % gaps.length];

    const fStart = frames[currGap.wallIdx];
    const fEnd = frames[nextGap.wallIdx];

    const startCut = pointAlongFrame(fStart, currGap.endM);
    const endCut = pointAlongFrame(fEnd, nextGap.startM);

    const innerChain: Point2D[] = [startCut.inner];
    const outerChain: Point2D[] = [startCut.outer];

    const wrapsSameWall =
      gIdx === gaps.length - 1 && currGap.wallIdx === nextGap.wallIdx;

    if (currGap.wallIdx === nextGap.wallIdx && !wrapsSameWall) {
      // Masonry pillar strictly between two openings on the same wall
      innerChain.push(endCut.inner);
      outerChain.push(endCut.outer);
    } else {
      // Walk forward wall by wall around corners until reaching nextGap.wallIdx
      const steps =
        ((nextGap.wallIdx - currGap.wallIdx + n) % n) || n;
      for (let step = 0; step < steps; step++) {
        const wIdx = (currGap.wallIdx + step) % n;
        const cornerIdx = (wIdx + 1) % n;
        innerChain.push(frames[cornerIdx].innerA);
        outerChain.push(frames[cornerIdx].outerA);
      }
      innerChain.push(endCut.inner);
      outerChain.push(endCut.outer);
    }

    const combinedWorld = [...innerChain, ...outerChain.reverse()];
    const combinedDxf = dedupePts(
      combinedWorld.map((p) => worldToDxf(p, shiftX, shiftY)),
    );
    if (combinedDxf.length >= 3 && polygonArea2D(combinedDxf) > 1e-4) {
      masonryPolygons.push(combinedDxf);
    }
  }

  return masonryPolygons;
}

function buildRoomPlacedItem(
  room: InternalRoom,
  placement: RoomPlanPlacement,
): PlacedRoomExportItem {
  const solved = solveRoomPolygon(room);
  const thicknesses = room.walls.map(
    (w) => parseNumericMeasureM(w.thicknessM) ?? Number(DEFAULT_WALL_THICKNESS_M),
  );
  const framesLocal = computeOutwardEdgeFrames(solved.vertices, thicknesses);
  const n = solved.vertices.length || 1;
  const pivot: Point2D = {
    x: solved.vertices.reduce((s, p) => s + p.x, 0) / n,
    y: solved.vertices.reduce((s, p) => s + p.y, 0) / n,
  };

  const rad = (placement.rotationDeg * Math.PI) / 180;
  const cosA = Math.cos(rad);
  const sinA = Math.sin(rad);
  const trans = { x: placement.xM, y: placement.yM };

  const innerVerts = solved.vertices.map((p) =>
    rotatePointWorld(p, pivot, trans, cosA, sinA),
  );
  const frames: OutwardWallFrame[] = framesLocal.map((f) => {
    const uRot = rotateVecWorld(f.ux, f.uy, cosA, sinA);
    const outRot = rotateVecWorld(f.outX, f.outY, cosA, sinA);
    return {
      wallIndex: f.wallIndex,
      innerA: rotatePointWorld(f.innerA, pivot, trans, cosA, sinA),
      innerB: rotatePointWorld(f.innerB, pivot, trans, cosA, sinA),
      outerA: rotatePointWorld(f.outerA, pivot, trans, cosA, sinA),
      outerB: rotatePointWorld(f.outerB, pivot, trans, cosA, sinA),
      lengthM: f.lengthM,
      thicknessM: f.thicknessM,
      ux: uRot.x,
      uy: uRot.y,
      outX: outRot.x,
      outY: outRot.y,
      inX: -outRot.x,
      inY: -outRot.y,
    };
  });

  const outerCorners = frames.map((f) => f.outerA);
  return {
    room,
    solved,
    frames,
    innerVerts,
    outerCorners,
    centroid: { x: placement.xM, y: placement.yM },
  };
}

function pushLwPolyline(
  collector: DxfEntityCollector,
  layerName: string,
  pts: Point2D[],
  closed: boolean,
  modelSpaceHandle: string,
): void {
  if (pts.length < 2) return;
  const lines: string[] = [
    '0',
    'LWPOLYLINE',
    '5',
    collector.allocHandle(),
    '330',
    modelSpaceHandle,
    '100',
    'AcDbEntity',
    '8',
    layerName,
    '100',
    'AcDbPolyline',
    '90',
    String(pts.length),
    '70',
    closed ? '1' : '0',
    '43',
    '0.0',
  ];
  for (const p of pts) {
    collector.trackPoint(p.x, p.y);
    lines.push('10', fmtNum(p.x), '20', fmtNum(p.y));
  }
  collector.entities.push(lines.join('\r\n'));
}

function pushLine(
  collector: DxfEntityCollector,
  layerName: string,
  a: Point2D,
  b: Point2D,
  modelSpaceHandle: string,
): void {
  collector.trackPoint(a.x, a.y);
  collector.trackPoint(b.x, b.y);
  collector.entities.push(
    [
      '0',
      'LINE',
      '5',
      collector.allocHandle(),
      '330',
      modelSpaceHandle,
      '100',
      'AcDbEntity',
      '8',
      layerName,
      '100',
      'AcDbLine',
      '10',
      fmtNum(a.x),
      '20',
      fmtNum(a.y),
      '30',
      '0.0',
      '11',
      fmtNum(b.x),
      '21',
      fmtNum(b.y),
      '31',
      '0.0',
    ].join('\r\n'),
  );
}

function pushArc(
  collector: DxfEntityCollector,
  layerName: string,
  center: Point2D,
  radius: number,
  startAngleDeg: number,
  endAngleDeg: number,
  modelSpaceHandle: string,
): void {
  if (radius <= 1e-4) return;
  collector.trackPoint(center.x - radius, center.y - radius);
  collector.trackPoint(center.x + radius, center.y + radius);
  collector.entities.push(
    [
      '0',
      'ARC',
      '5',
      collector.allocHandle(),
      '330',
      modelSpaceHandle,
      '100',
      'AcDbEntity',
      '8',
      layerName,
      '100',
      'AcDbCircle',
      '10',
      fmtNum(center.x),
      '20',
      fmtNum(center.y),
      '30',
      '0.0',
      '40',
      fmtNum(radius),
      '100',
      'AcDbArc',
      '50',
      fmtNum(normalizeDeg(startAngleDeg)),
      '51',
      fmtNum(normalizeDeg(endAngleDeg)),
    ].join('\r\n'),
  );
}

function pushText(
  collector: DxfEntityCollector,
  layerName: string,
  pos: Point2D,
  text: string,
  heightM: number,
  rotationDeg: number,
  centered: boolean,
  modelSpaceHandle: string,
): void {
  const clean = sanitizeDxfText(text);
  if (!clean) return;
  collector.trackPoint(pos.x, pos.y);
  const lines = [
    '0',
    'TEXT',
    '5',
    collector.allocHandle(),
    '330',
    modelSpaceHandle,
    '100',
    'AcDbEntity',
    '8',
    layerName,
    '100',
    'AcDbText',
    '10',
    fmtNum(pos.x),
    '20',
    fmtNum(pos.y),
    '30',
    '0.0',
    '40',
    fmtNum(heightM),
    '1',
    clean,
    '50',
    fmtNum(normalizeDeg(rotationDeg)),
    '7',
    'STANDARD',
  ];
  if (centered) {
    lines.push(
      '72',
      '1',
      '11',
      fmtNum(pos.x),
      '21',
      fmtNum(pos.y),
      '31',
      '0.0',
      '100',
      'AcDbText',
      '73',
      '2',
    );
  } else {
    lines.push('100', 'AcDbText');
  }
  collector.entities.push(lines.join('\r\n'));
}

export function countExportableRoomsForDxf(internalData: InternalSurveyData): number {
  const placedCount = internalData.rooms.filter(
    (r) => r.planPlacement?.isPlaced,
  ).length;
  return placedCount > 0 ? placedCount : internalData.rooms.length;
}

export function buildBuildingDxfString(
  internalData: InternalSurveyData,
  _projectTitle: string,
): string {
  const sortedFloors: InternalFloor[] =
    internalData.floors.length > 0
      ? [...internalData.floors].sort((a, b) => a.orderIndex - b.orderIndex)
      : [{ id: 'default_floor', name: 'Piano Terra', orderIndex: 0 }];

  const hasAnyPlacedInBuilding = internalData.rooms.some(
    (r) => r.planPlacement?.isPlaced,
  );

  // Build world items per floor (preserving vertical alignment across floors)
  const itemsByFloor: { floor: InternalFloor; floorIdx: number; items: PlacedRoomExportItem[] }[] =
    [];

  sortedFloors.forEach((floor, floorIdx) => {
    const floorRooms = internalData.rooms.filter((r) => r.floorId === floor.id);
    const items: PlacedRoomExportItem[] = [];

    if (hasAnyPlacedInBuilding) {
      for (const room of floorRooms) {
        if (!room.planPlacement?.isPlaced) continue;
        items.push(buildRoomPlacedItem(room, room.planPlacement));
      }
    } else {
      // Fallback auto-arrangement if user exports before placing rooms on the plan canvas
      let cursorX = 0;
      for (const room of floorRooms) {
        const solved = solveRoomPolygon(room);
        let minRx = Infinity;
        let maxRx = -Infinity;
        for (const v of solved.vertices) {
          if (v.x < minRx) minRx = v.x;
          if (v.x > maxRx) maxRx = v.x;
        }
        const spanW = Math.max(2, maxRx - minRx);
        items.push(
          buildRoomPlacedItem(room, {
            xM: cursorX + spanW / 2,
            yM: floorIdx * 8,
            rotationDeg: 0,
            isPlaced: true,
          }),
        );
        cursorX += spanW + 1.5;
      }
    }

    if (items.length > 0) {
      itemsByFloor.push({ floor, floorIdx, items });
    }
  });

  // Compute global bounding box in DXF space to shift entire building cleanly near (0,0)
  let rawMinX = Infinity;
  let rawMinY = Infinity;
  for (const group of itemsByFloor) {
    for (const item of group.items) {
      for (const p of [...item.innerVerts, ...item.outerCorners]) {
        const dp = worldToDxf(p, 0, 0);
        if (dp.x < rawMinX) rawMinX = dp.x;
        if (dp.y < rawMinY) rawMinY = dp.y;
      }
    }
  }
  const shiftX = Number.isFinite(rawMinX) ? -rawMinX + 1.0 : 0;
  const shiftY = Number.isFinite(rawMinY) ? -rawMinY + 1.0 : 0;

  let nextHandle = 0x100;
  const allocHandle = () => {
    const h = nextHandle.toString(16).toUpperCase();
    nextHandle += 1;
    return h;
  };

  const MODEL_SPACE_BR_HANDLE = '1F';
  const PAPER_SPACE_BR_HANDLE = '1B';

  const collector: DxfEntityCollector = {
    entities: [],
    allocHandle,
    minX: Infinity,
    minY: Infinity,
    maxX: -Infinity,
    maxY: -Infinity,
    trackPoint: (x, y) => {
      if (x < collector.minX) collector.minX = x;
      if (y < collector.minY) collector.minY = y;
      if (x > collector.maxX) collector.maxX = x;
      if (y > collector.maxY) collector.maxY = y;
    },
  };

  const layerDefs: DxfLayerDef[] = [];

  for (const { floorIdx, items } of itemsByFloor) {
    const palette = FLOOR_ACI_PALETTE[floorIdx % FLOOR_ACI_PALETTE.length];
    const prefix = `P${floorIdx}`;
    const wallLayer = `${prefix}_MURI`;
    const openingsLayer = `${prefix}_PORTE_FINESTRE`;
    const textLayer = `${prefix}_TESTI_QUOTE`;

    layerDefs.push(
      { name: wallLayer, aciColor: palette.wallAci },
      { name: openingsLayer, aciColor: palette.openingsAci },
      { name: textLayer, aciColor: palette.textAci },
    );

    for (const item of items) {
      // 1. MURI: closed LWPOLYLINEs (inner & outer walls, broken cleanly at openings)
      const masonryLoops = buildInterruptedWallPolylinesDxf(item, shiftX, shiftY);
      for (const loop of masonryLoops) {
        pushLwPolyline(collector, wallLayer, loop, true, MODEL_SPACE_BR_HANDLE);
      }

      // 2. PORTE_FINESTRE & 3. TESTI_QUOTE (walls & openings)
      item.frames.forEach((f, wallIdx) => {
        const wall = item.room.walls[wallIdx];
        if (!wall) return;

        // Wall length label slightly inside the room perimeter
        const wallMidWorld: Point2D = {
          x: (f.innerA.x + f.innerB.x) / 2 + f.inX * 0.18,
          y: (f.innerA.y + f.innerB.y) / 2 + f.inY * 0.18,
        };
        const wallMidDxf = worldToDxf(wallMidWorld, shiftX, shiftY);
        const wallAngleDxf = makeReadableTextAngleDeg(f.ux, -f.uy);
        pushText(
          collector,
          textLayer,
          wallMidDxf,
          `${wall.code}: ${f.lengthM.toFixed(2)} m`,
          0.11,
          wallAngleDxf,
          true,
          MODEL_SPACE_BR_HANDLE,
        );

        for (const op of wall.openings ?? []) {
          const t = f.thicknessM;
          const w = Math.min(
            f.lengthM,
            Math.max(0.2, parseNumericMeasureM(op.widthM) ?? 0.8),
          );
          const start = Math.max(0, Math.min(f.lengthM - w, op.offsetM));
          const end = start + w;

          const iStartW: Point2D = {
            x: f.innerA.x + f.ux * start,
            y: f.innerA.y + f.uy * start,
          };
          const iEndW: Point2D = {
            x: f.innerA.x + f.ux * end,
            y: f.innerA.y + f.uy * end,
          };
          const oStartW: Point2D = {
            x: iStartW.x + f.outX * t,
            y: iStartW.y + f.outY * t,
          };
          const oEndW: Point2D = {
            x: iEndW.x + f.outX * t,
            y: iEndW.y + f.outY * t,
          };

          const iStart = worldToDxf(iStartW, shiftX, shiftY);
          const iEnd = worldToDxf(iEndW, shiftX, shiftY);
          const oStart = worldToDxf(oStartW, shiftX, shiftY);
          const oEnd = worldToDxf(oEndW, shiftX, shiftY);

          if (op.kind === 'FINESTRA') {
            // Mazzette (jambs) + outer/inner sill boundary + doppio vetro centrale
            pushLine(collector, openingsLayer, iStart, oStart, MODEL_SPACE_BR_HANDLE);
            pushLine(collector, openingsLayer, iEnd, oEnd, MODEL_SPACE_BR_HANDLE);
            pushLine(collector, openingsLayer, iStart, iEnd, MODEL_SPACE_BR_HANDLE);
            pushLine(collector, openingsLayer, oStart, oEnd, MODEL_SPACE_BR_HANDLE);

            const g1A = worldToDxf(
              { x: iStartW.x + f.outX * (t * 0.42), y: iStartW.y + f.outY * (t * 0.42) },
              shiftX,
              shiftY,
            );
            const g1B = worldToDxf(
              { x: iEndW.x + f.outX * (t * 0.42), y: iEndW.y + f.outY * (t * 0.42) },
              shiftX,
              shiftY,
            );
            const g2A = worldToDxf(
              { x: iStartW.x + f.outX * (t * 0.58), y: iStartW.y + f.outY * (t * 0.58) },
              shiftX,
              shiftY,
            );
            const g2B = worldToDxf(
              { x: iEndW.x + f.outX * (t * 0.58), y: iEndW.y + f.outY * (t * 0.58) },
              shiftX,
              shiftY,
            );
            pushLine(collector, openingsLayer, g1A, g1B, MODEL_SPACE_BR_HANDLE);
            pushLine(collector, openingsLayer, g2A, g2B, MODEL_SPACE_BR_HANDLE);
          } else {
            // PORTA: mazzette + anta + arco di apertura ARC
            pushLine(collector, openingsLayer, iStart, oStart, MODEL_SPACE_BR_HANDLE);
            pushLine(collector, openingsLayer, iEnd, oEnd, MODEL_SPACE_BR_HANDLE);

            const hingeSide: OpeningHingeSide = op.hingeSide || 'LEFT';
            const swingSide: OpeningSwingSide = op.swingSide || 'INWARD';
            const swingVec =
              swingSide === 'INWARD'
                ? { x: f.inX, y: f.inY }
                : { x: f.outX, y: f.outY };

            const hingeW =
              hingeSide === 'LEFT'
                ? swingSide === 'INWARD'
                  ? iStartW
                  : oStartW
                : swingSide === 'INWARD'
                  ? iEndW
                  : oEndW;
            const latchW =
              hingeSide === 'LEFT'
                ? swingSide === 'INWARD'
                  ? iEndW
                  : oEndW
                : swingSide === 'INWARD'
                  ? iStartW
                  : oStartW;
            const openTipW: Point2D = {
              x: hingeW.x + swingVec.x * w,
              y: hingeW.y + swingVec.y * w,
            };

            const hingeDxf = worldToDxf(hingeW, shiftX, shiftY);
            const latchDxf = worldToDxf(latchW, shiftX, shiftY);
            const openTipDxf = worldToDxf(openTipW, shiftX, shiftY);

            // Door leaf (anta)
            pushLine(collector, openingsLayer, hingeDxf, openTipDxf, MODEL_SPACE_BR_HANDLE);

            // Quarter-circle opening swing ARC (DXF ARC always sweeps CCW from startAngle to endAngle)
            const angLatch = (Math.atan2(latchDxf.y - hingeDxf.y, latchDxf.x - hingeDxf.x) * 180) / Math.PI;
            const angTip = (Math.atan2(openTipDxf.y - hingeDxf.y, openTipDxf.x - hingeDxf.x) * 180) / Math.PI;
            const crossDxf =
              (latchDxf.x - hingeDxf.x) * (openTipDxf.y - hingeDxf.y) -
              (latchDxf.y - hingeDxf.y) * (openTipDxf.x - hingeDxf.x);
            const arcStart = crossDxf >= 0 ? angLatch : angTip;
            const arcEnd = crossDxf >= 0 ? angTip : angLatch;

            pushArc(
              collector,
              openingsLayer,
              hingeDxf,
              w,
              arcStart,
              arcEnd,
              MODEL_SPACE_BR_HANDLE,
            );
          }

          // Opening dimension text (L / H + Hp if present) on TESTI_QUOTE
          const hVal = parseNumericMeasureM(op.heightM);
          const hpVal =
            op.kind === 'PORTA' ? null : parseNumericMeasureM(op.sillHeightM);
          const sizeStr = `${w.toFixed(2)}/${hVal !== null ? hVal.toFixed(2) : (op.kind === 'PORTA' ? '2.10' : '1.40')}${
            hpVal !== null && hpVal > 0 ? ` Hp ${hpVal.toFixed(2)}` : ''
          }`;

          const opCenterMid = start + w / 2;
          const opTextWorld: Point2D = {
            x: f.innerA.x + f.ux * opCenterMid + f.outX * (t + 0.18),
            y: f.innerA.y + f.uy * opCenterMid + f.outY * (t + 0.18),
          };
          const opTextDxf = worldToDxf(opTextWorld, shiftX, shiftY);
          pushText(
            collector,
            textLayer,
            opTextDxf,
            sizeStr,
            0.10,
            wallAngleDxf,
            true,
            MODEL_SPACE_BR_HANDLE,
          );
        }
      });

      // Room Name + Surface Area (mq) centered in the room on TESTI_QUOTE
      const centerDxf = worldToDxf(item.centroid, shiftX, shiftY);
      pushText(
        collector,
        textLayer,
        { x: centerDxf.x, y: centerDxf.y + 0.13 },
        item.room.name,
        0.18,
        0,
        true,
        MODEL_SPACE_BR_HANDLE,
      );
      pushText(
        collector,
        textLayer,
        { x: centerDxf.x, y: centerDxf.y - 0.13 },
        `${item.solved.areaSqm.toFixed(2)} mq`,
        0.14,
        0,
        true,
        MODEL_SPACE_BR_HANDLE,
      );
    }
  }

  const extMinX = Number.isFinite(collector.minX) ? collector.minX : 0;
  const extMinY = Number.isFinite(collector.minY) ? collector.minY : 0;
  const extMaxX = Number.isFinite(collector.maxX) ? collector.maxX : 10;
  const extMaxY = Number.isFinite(collector.maxY) ? collector.maxY : 10;
  const viewCenterX = (extMinX + extMaxX) / 2;
  const viewCenterY = (extMinY + extMaxY) / 2;
  const viewHeight = Math.max(5, (extMaxY - extMinY) * 1.25, (extMaxX - extMinX) * 0.8);
  const handSeedHex = (nextHandle + 64).toString(16).toUpperCase();

  // Layer table entries (Layer 0 + P#_MURI / P#_PORTE_FINESTRE / P#_TESTI_QUOTE)
  const layerEntries: string[] = [
    [
      '0',
      'LAYER',
      '5',
      '10',
      '330',
      '2',
      '100',
      'AcDbSymbolTableRecord',
      '100',
      'AcDbLayerTableRecord',
      '2',
      '0',
      '70',
      '0',
      '62',
      '7',
      '6',
      'CONTINUOUS',
    ].join('\r\n'),
  ];

  for (const def of layerDefs) {
    layerEntries.push(
      [
        '0',
        'LAYER',
        '5',
        allocHandle(),
        '330',
        '2',
        '100',
        'AcDbSymbolTableRecord',
        '100',
        'AcDbLayerTableRecord',
        '2',
        def.name,
        '70',
        '0',
        '62',
        String(def.aciColor),
        '6',
        'CONTINUOUS',
      ].join('\r\n'),
    );
  }

  const headerSection = [
    '0',
    'SECTION',
    '2',
    'HEADER',
    '9',
    '$ACADVER',
    '1',
    'AC1015',
    '9',
    '$HANDSEED',
    '5',
    handSeedHex,
    '9',
    '$INSBASE',
    '10',
    '0.0',
    '20',
    '0.0',
    '30',
    '0.0',
    '9',
    '$EXTMIN',
    '10',
    fmtNum(extMinX),
    '20',
    fmtNum(extMinY),
    '30',
    '0.0',
    '9',
    '$EXTMAX',
    '10',
    fmtNum(extMaxX),
    '20',
    fmtNum(extMaxY),
    '30',
    '0.0',
    '9',
    '$LIMMIN',
    '10',
    fmtNum(extMinX - 1),
    '20',
    fmtNum(extMinY - 1),
    '9',
    '$LIMMAX',
    '10',
    fmtNum(extMaxX + 1),
    '20',
    fmtNum(extMaxY + 1),
    '9',
    '$INSUNITS',
    '70',
    '6', // 6 = Meters
    '9',
    '$MEASUREMENT',
    '70',
    '1', // 1 = Metric
    '9',
    '$LUNITS',
    '70',
    '2', // Decimal
    '9',
    '$LUPREC',
    '70',
    '3',
    '0',
    'ENDSEC',
  ].join('\r\n');

  const tablesSection = [
    '0',
    'SECTION',
    '2',
    'TABLES',
    // VPORT
    '0',
    'TABLE',
    '2',
    'VPORT',
    '5',
    '8',
    '330',
    '0',
    '100',
    'AcDbSymbolTable',
    '70',
    '1',
    '0',
    'VPORT',
    '5',
    allocHandle(),
    '330',
    '8',
    '100',
    'AcDbSymbolTableRecord',
    '100',
    'AcDbViewportTableRecord',
    '2',
    '*ACTIVE',
    '70',
    '0',
    '10',
    '0.0',
    '20',
    '0.0',
    '11',
    '1.0',
    '21',
    '1.0',
    '12',
    fmtNum(viewCenterX),
    '22',
    fmtNum(viewCenterY),
    '40',
    fmtNum(viewHeight),
    '41',
    '1.5',
    '0',
    'ENDTAB',
    // LTYPE
    '0',
    'TABLE',
    '2',
    'LTYPE',
    '5',
    '5',
    '330',
    '0',
    '100',
    'AcDbSymbolTable',
    '70',
    '3',
    '0',
    'LTYPE',
    '5',
    '14',
    '330',
    '5',
    '100',
    'AcDbSymbolTableRecord',
    '100',
    'AcDbLinetypeTableRecord',
    '2',
    'BYBLOCK',
    '70',
    '0',
    '3',
    '',
    '72',
    '65',
    '73',
    '0',
    '40',
    '0.0',
    '0',
    'LTYPE',
    '5',
    '15',
    '330',
    '5',
    '100',
    'AcDbSymbolTableRecord',
    '100',
    'AcDbLinetypeTableRecord',
    '2',
    'BYLAYER',
    '70',
    '0',
    '3',
    '',
    '72',
    '65',
    '73',
    '0',
    '40',
    '0.0',
    '0',
    'LTYPE',
    '5',
    '16',
    '330',
    '5',
    '100',
    'AcDbSymbolTableRecord',
    '100',
    'AcDbLinetypeTableRecord',
    '2',
    'CONTINUOUS',
    '70',
    '0',
    '3',
    'Solid line',
    '72',
    '65',
    '73',
    '0',
    '40',
    '0.0',
    '0',
    'ENDTAB',
    // LAYER
    '0',
    'TABLE',
    '2',
    'LAYER',
    '5',
    '2',
    '330',
    '0',
    '100',
    'AcDbSymbolTable',
    '70',
    String(layerEntries.length),
    ...layerEntries,
    '0',
    'ENDTAB',
    // STYLE
    '0',
    'TABLE',
    '2',
    'STYLE',
    '5',
    '3',
    '330',
    '0',
    '100',
    'AcDbSymbolTable',
    '70',
    '1',
    '0',
    'STYLE',
    '5',
    '11',
    '330',
    '3',
    '100',
    'AcDbSymbolTableRecord',
    '100',
    'AcDbTextStyleTableRecord',
    '2',
    'STANDARD',
    '70',
    '0',
    '40',
    '0.0',
    '41',
    '1.0',
    '50',
    '0.0',
    '71',
    '0',
    '42',
    '0.18',
    '3',
    'txt',
    '4',
    '',
    '0',
    'ENDTAB',
    // APPID
    '0',
    'TABLE',
    '2',
    'APPID',
    '5',
    '9',
    '330',
    '0',
    '100',
    'AcDbSymbolTable',
    '70',
    '1',
    '0',
    'APPID',
    '5',
    '12',
    '330',
    '9',
    '100',
    'AcDbSymbolTableRecord',
    '100',
    'AcDbRegAppTableRecord',
    '2',
    'ACAD',
    '70',
    '0',
    '0',
    'ENDTAB',
    // BLOCK_RECORD
    '0',
    'TABLE',
    '2',
    'BLOCK_RECORD',
    '5',
    '1',
    '330',
    '0',
    '100',
    'AcDbSymbolTable',
    '70',
    '2',
    '0',
    'BLOCK_RECORD',
    '5',
    MODEL_SPACE_BR_HANDLE,
    '330',
    '1',
    '100',
    'AcDbSymbolTableRecord',
    '100',
    'AcDbBlockTableRecord',
    '2',
    '*Model_Space',
    '0',
    'BLOCK_RECORD',
    '5',
    PAPER_SPACE_BR_HANDLE,
    '330',
    '1',
    '100',
    'AcDbSymbolTableRecord',
    '100',
    'AcDbBlockTableRecord',
    '2',
    '*Paper_Space',
    '0',
    'ENDTAB',
    '0',
    'ENDSEC',
  ].join('\r\n');

  const blocksSection = [
    '0',
    'SECTION',
    '2',
    'BLOCKS',
    '0',
    'BLOCK',
    '5',
    '20',
    '330',
    MODEL_SPACE_BR_HANDLE,
    '100',
    'AcDbEntity',
    '8',
    '0',
    '100',
    'AcDbBlockBegin',
    '2',
    '*Model_Space',
    '70',
    '0',
    '10',
    '0.0',
    '20',
    '0.0',
    '30',
    '0.0',
    '3',
    '*Model_Space',
    '1',
    '',
    '0',
    'ENDBLK',
    '5',
    '21',
    '330',
    MODEL_SPACE_BR_HANDLE,
    '100',
    'AcDbEntity',
    '8',
    '0',
    '100',
    'AcDbBlockEnd',
    '0',
    'BLOCK',
    '5',
    '1C',
    '330',
    PAPER_SPACE_BR_HANDLE,
    '100',
    'AcDbEntity',
    '8',
    '0',
    '100',
    'AcDbBlockBegin',
    '2',
    '*Paper_Space',
    '70',
    '0',
    '10',
    '0.0',
    '20',
    '0.0',
    '30',
    '0.0',
    '3',
    '*Paper_Space',
    '1',
    '',
    '0',
    'ENDBLK',
    '5',
    '1D',
    '330',
    PAPER_SPACE_BR_HANDLE,
    '100',
    'AcDbEntity',
    '8',
    '0',
    '100',
    'AcDbBlockEnd',
    '0',
    'ENDSEC',
  ].join('\r\n');

  const entitiesSection = [
    '0',
    'SECTION',
    '2',
    'ENTITIES',
    ...collector.entities,
    '0',
    'ENDSEC',
  ].join('\r\n');

  const objectsSection = [
    '0',
    'SECTION',
    '2',
    'OBJECTS',
    '0',
    'DICTIONARY',
    '5',
    'C',
    '330',
    '0',
    '100',
    'AcDbDictionary',
    '281',
    '1',
    '3',
    'ACAD_GROUP',
    '350',
    'D',
    '0',
    'DICTIONARY',
    '5',
    'D',
    '330',
    'C',
    '100',
    'AcDbDictionary',
    '281',
    '1',
    '0',
    'ENDSEC',
  ].join('\r\n');

  return (
    [
      headerSection,
      tablesSection,
      blocksSection,
      entitiesSection,
      objectsSection,
      '0',
      'EOF',
    ].join('\r\n') + '\r\n'
  );
}

export function downloadBuildingDxf(
  internalData: InternalSurveyData,
  projectTitle: string,
): string {
  const dxfContent = buildBuildingDxfString(internalData, projectTitle);
  const fileName = `${sanitizeName(projectTitle || 'rilievo_edificio')}_planimetria.dxf`;
  const blob = new Blob([dxfContent], { type: 'application/dxf' });
  const url = URL.createObjectURL(blob);
  const link = document.createElement('a');
  link.href = url;
  link.download = fileName;
  document.body.appendChild(link);
  link.click();
  document.body.removeChild(link);
  window.setTimeout(() => URL.revokeObjectURL(url), 1500);
  return fileName;
}
