import React, { useEffect, useMemo, useRef, useState } from 'react';
import {
  Compass,
  DoorOpen,
  Download,
  Eye,
  EyeOff,
  Layers,
  Magnet,
  Maximize2,
  Move,
  Pencil,
  Plus,
  RotateCcw,
  RotateCw,
  ZoomIn,
  ZoomOut,
} from 'lucide-react';
import {
  countExportableRoomsForDxf,
  downloadBuildingDxf,
} from '../services/dxfExporter';
import {
  computeOutwardEdgeFrames,
  createEmptyFloor,
  createEmptyRoom,
  DEFAULT_WALL_THICKNESS_M,
  getDefaultFloorName,
  OutwardWallFrame,
  parseNumericMeasureM,
  Point2D,
  SolvedRoomPolygon,
  solveRoomPolygon,
} from '../services/internalGeometry';
import {
  InternalRoom,
  InternalSurveyData,
  OpeningHingeSide,
  OpeningSwingSide,
  ProjectStatus,
  RoomPlanPlacement,
  WallOpening,
} from '../types/survey';

interface FloorPlanAssemblyPaneProps {
  internalData: InternalSurveyData;
  projectTitle?: string;
  projectStatus: ProjectStatus;
  onUpdateInternalData: (
    updater: (prev: InternalSurveyData) => InternalSurveyData,
  ) => void;
  onExportNotice?: (message: string) => void;
}

interface LocalRoomCad {
  room: InternalRoom;
  solved: SolvedRoomPolygon;
  frames: OutwardWallFrame[];
  pivot: Point2D;
  radiusM: number;
}

interface WorldDoorRef {
  opening: WallOpening;
  wallIndex: number;
  thicknessM: number;
  innerCenter: Point2D;
  outerCenter: Point2D;
  ux: number;
  uy: number;
  outX: number;
  outY: number;
}

interface WorldRoomCad {
  room: InternalRoom;
  solved: SolvedRoomPolygon;
  placement: RoomPlanPlacement;
  centroid: Point2D;
  innerVerts: Point2D[];
  frames: OutwardWallFrame[];
  outerCorners: Point2D[];
  doors: WorldDoorRef[];
  isStairwell: boolean;
}

interface CollinearGuide {
  a: Point2D;
  b: Point2D;
}

interface SnapOverlay {
  kind: 'DOOR_TO_DOOR' | 'VERTEX_TO_VERTEX' | 'STAIRWELL' | 'COLLINEAR_ONLY' | null;
  contactPoint: Point2D | null;
  secondaryPoint: Point2D | null;
  label: string | null;
  guides: CollinearGuide[];
}

type AssemblyDragSession =
  | {
      mode: 'PAN';
      pointerId: number;
      startClientX: number;
      startClientY: number;
      initPanX: number;
      initPanY: number;
    }
  | {
      mode: 'MOVE_ROOM';
      roomId: string;
      pointerId: number;
      offsetWorldX: number;
      offsetWorldY: number;
    }
  | {
      mode: 'ROTATE_ROOM';
      roomId: string;
      pointerId: number;
      centroid: Point2D;
      startPointerAngleDeg: number;
      initRotationDeg: number;
    }
  | {
      mode: 'DROP_NEW_ROOM';
      roomId: string;
      pointerId: number;
      clientX: number;
      clientY: number;
    }
  | {
      mode: 'MOVE_WHOLE_FLOOR';
      pointerId: number;
      startWorldX: number;
      startWorldY: number;
      initPlacements: Record<string, RoomPlanPlacement>;
    }
  | {
      mode: 'ROTATE_WHOLE_FLOOR';
      pointerId: number;
      pivot: Point2D;
      startPointerAngleDeg: number;
      initPlacements: Record<string, RoomPlanPlacement>;
    };

const ORTHOGONAL_ANGLES = [0, 90, 180, 270];
const ORTHO_SNAP_TOLERANCE_DEG = 6;
const DOOR_SNAP_PX = 38;
const VERTEX_SNAP_PX = 34;
const STAIRWELL_SNAP_PX = 42;
const WALL_COLLINEAR_SNAP_PX = 22;

function isStairwellRoom(room: InternalRoom): boolean {
  return Boolean(room.isStairwell) || /scal/i.test(room.name);
}

function normalizeAngleDeg(deg: number): number {
  const mod = ((deg % 360) + 360) % 360;
  return Math.round(mod * 10) / 10;
}

function snapAngleToOrthogonal(deg: number): { angle: number; isOrtho: boolean } {
  const norm = ((deg % 360) + 360) % 360;
  for (const ortho of ORTHOGONAL_ANGLES) {
    const diff = Math.abs(norm - ortho);
    const wrappedDiff = Math.min(diff, 360 - diff);
    if (wrappedDiff <= ORTHO_SNAP_TOLERANCE_DEG) {
      return { angle: ortho, isOrtho: true };
    }
  }
  if (Math.abs(norm - 360) <= ORTHO_SNAP_TOLERANCE_DEG) {
    return { angle: 0, isOrtho: true };
  }
  return { angle: Math.round(norm), isOrtho: false };
}

function rotatePointAround(
  pt: Point2D,
  pivot: Point2D,
  translation: Point2D,
  cosA: number,
  sinA: number,
): Point2D {
  const rx = pt.x - pivot.x;
  const ry = pt.y - pivot.y;
  return {
    x: translation.x + rx * cosA - ry * sinA,
    y: translation.y + rx * sinA + ry * cosA,
  };
}

function rotateVec(vx: number, vy: number, cosA: number, sinA: number): Point2D {
  return {
    x: vx * cosA - vy * sinA,
    y: vx * sinA + vy * cosA,
  };
}

function buildLocalRoomCad(room: InternalRoom): LocalRoomCad {
  const solved = solveRoomPolygon(room);
  const thicknesses = room.walls.map(
    (w) => parseNumericMeasureM(w.thicknessM) ?? Number(DEFAULT_WALL_THICKNESS_M),
  );
  const frames = computeOutwardEdgeFrames(solved.vertices, thicknesses);
  const n = solved.vertices.length || 1;
  const pivot: Point2D = {
    x: solved.vertices.reduce((s, p) => s + p.x, 0) / n,
    y: solved.vertices.reduce((s, p) => s + p.y, 0) / n,
  };
  let maxR = 1.2;
  for (const f of frames) {
    maxR = Math.max(
      maxR,
      Math.hypot(f.outerA.x - pivot.x, f.outerA.y - pivot.y),
    );
  }
  return { room, solved, frames, pivot, radiusM: maxR };
}

function transformRoomToWorld(
  local: LocalRoomCad,
  placement: RoomPlanPlacement,
): WorldRoomCad {
  const rad = (placement.rotationDeg * Math.PI) / 180;
  const cosA = Math.cos(rad);
  const sinA = Math.sin(rad);
  const trans = { x: placement.xM, y: placement.yM };

  const innerVerts = local.solved.vertices.map((p) =>
    rotatePointAround(p, local.pivot, trans, cosA, sinA),
  );

  const frames: OutwardWallFrame[] = local.frames.map((f) => {
    const uRot = rotateVec(f.ux, f.uy, cosA, sinA);
    const outRot = rotateVec(f.outX, f.outY, cosA, sinA);
    return {
      wallIndex: f.wallIndex,
      innerA: rotatePointAround(f.innerA, local.pivot, trans, cosA, sinA),
      innerB: rotatePointAround(f.innerB, local.pivot, trans, cosA, sinA),
      outerA: rotatePointAround(f.outerA, local.pivot, trans, cosA, sinA),
      outerB: rotatePointAround(f.outerB, local.pivot, trans, cosA, sinA),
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
  const doors: WorldDoorRef[] = [];

  frames.forEach((f, wallIdx) => {
    const wall = local.room.walls[wallIdx];
    if (!wall) return;
    for (const op of wall.openings ?? []) {
      if (op.kind !== 'PORTA') continue;
      const w = Math.min(
        f.lengthM,
        Math.max(0.2, parseNumericMeasureM(op.widthM) ?? 0.8),
      );
      const start = Math.max(0, Math.min(f.lengthM - w, op.offsetM));
      const centerDist = start + w / 2;
      const innerCenter: Point2D = {
        x: f.innerA.x + f.ux * centerDist,
        y: f.innerA.y + f.uy * centerDist,
      };
      const outerCenter: Point2D = {
        x: innerCenter.x + f.outX * f.thicknessM,
        y: innerCenter.y + f.outY * f.thicknessM,
      };
      doors.push({
        opening: op,
        wallIndex: wallIdx,
        thicknessM: f.thicknessM,
        innerCenter,
        outerCenter,
        ux: f.ux,
        uy: f.uy,
        outX: f.outX,
        outY: f.outY,
      });
    }
  });

  return {
    room: local.room,
    solved: local.solved,
    placement,
    centroid: { x: placement.xM, y: placement.yM },
    innerVerts,
    frames,
    outerCorners,
    doors,
    isStairwell: isStairwellRoom(local.room),
  };
}

function collectCollinearGuides(
  movingWorld: WorldRoomCad,
  otherWorlds: WorldRoomCad[],
): CollinearGuide[] {
  const guides: CollinearGuide[] = [];
  for (const fA of movingWorld.frames) {
    for (const other of otherWorlds) {
      for (const fB of other.frames) {
        const cross = Math.abs(fA.ux * fB.uy - fA.uy * fB.ux);
        if (cross > 0.035) continue;

        const perp = Math.abs(
          (fA.outerA.x - fB.outerA.x) * fB.outX +
            (fA.outerA.y - fB.outerA.y) * fB.outY,
        );
        if (perp > 0.03) continue;

        const origin = fB.outerA;
        const pts = [fA.outerA, fA.outerB, fB.outerA, fB.outerB];
        let minProj = Infinity;
        let maxProj = -Infinity;
        for (const p of pts) {
          const t = (p.x - origin.x) * fB.ux + (p.y - origin.y) * fB.uy;
          if (t < minProj) minProj = t;
          if (t > maxProj) maxProj = t;
        }
        guides.push({
          a: {
            x: origin.x + fB.ux * (minProj - 0.6),
            y: origin.y + fB.uy * (minProj - 0.6),
          },
          b: {
            x: origin.x + fB.ux * (maxProj + 0.6),
            y: origin.y + fB.uy * (maxProj + 0.6),
          },
        });
      }
    }
  }
  return guides;
}

function evaluateFloorSnap(
  movingLocal: LocalRoomCad,
  candidatePlacement: RoomPlanPlacement,
  otherWorlds: WorldRoomCad[],
  viewScale: number,
  snapEnabled: boolean,
): { placement: RoomPlanPlacement; overlay: SnapOverlay } {
  const baseWorld = transformRoomToWorld(movingLocal, candidatePlacement);

  if (!snapEnabled || otherWorlds.length === 0) {
    return {
      placement: candidatePlacement,
      overlay: {
        kind: null,
        contactPoint: null,
        secondaryPoint: null,
        label: null,
        guides: [],
      },
    };
  }

  let bestDoorSnap: {
    dx: number;
    dy: number;
    distPx: number;
    contact: Point2D;
    sharedT: number;
  } | null = null;

  for (const dA of baseWorld.doors) {
    for (const other of otherWorlds) {
      for (const dB of other.doors) {
        const dotNormals = dA.outX * dB.outX + dA.outY * dB.outY;
        if (dotNormals > -0.94) continue;

        const sharedT = Math.min(dA.thicknessM, dB.thicknessM);
        const targetInnerA: Point2D = {
          x: dB.innerCenter.x + dB.outX * sharedT,
          y: dB.innerCenter.y + dB.outY * sharedT,
        };
        const dx = targetInnerA.x - dA.innerCenter.x;
        const dy = targetInnerA.y - dA.innerCenter.y;
        const distPx = Math.hypot(dx, dy) * viewScale;
        if (distPx <= DOOR_SNAP_PX && (!bestDoorSnap || distPx < bestDoorSnap.distPx)) {
          bestDoorSnap = {
            dx,
            dy,
            distPx,
            contact: {
              x: (dB.innerCenter.x + targetInnerA.x) / 2,
              y: (dB.innerCenter.y + targetInnerA.y) / 2,
            },
            sharedT,
          };
        }
      }
    }
  }

  if (bestDoorSnap) {
    const snappedPlacement: RoomPlanPlacement = {
      ...candidatePlacement,
      xM: candidatePlacement.xM + bestDoorSnap.dx,
      yM: candidatePlacement.yM + bestDoorSnap.dy,
    };
    const snappedWorld = transformRoomToWorld(movingLocal, snappedPlacement);
    return {
      placement: snappedPlacement,
      overlay: {
        kind: 'DOOR_TO_DOOR',
        contactPoint: bestDoorSnap.contact,
        secondaryPoint: null,
        label: `Porta ↔ Porta · tramezzo ${bestDoorSnap.sharedT.toFixed(2)} m`,
        guides: collectCollinearGuides(snappedWorld, otherWorlds),
      },
    };
  }

  let bestVertexSnap: {
    dx: number;
    dy: number;
    distPx: number;
    contact: Point2D;
  } | null = null;

  for (const vA of baseWorld.outerCorners) {
    for (const other of otherWorlds) {
      for (const vB of other.outerCorners) {
        const dx = vB.x - vA.x;
        const dy = vB.y - vA.y;
        const distPx = Math.hypot(dx, dy) * viewScale;
        if (
          distPx <= VERTEX_SNAP_PX &&
          (!bestVertexSnap || distPx < bestVertexSnap.distPx)
        ) {
          bestVertexSnap = { dx, dy, distPx, contact: vB };
        }
      }
    }
  }

  if (bestVertexSnap) {
    const snappedPlacement: RoomPlanPlacement = {
      ...candidatePlacement,
      xM: candidatePlacement.xM + bestVertexSnap.dx,
      yM: candidatePlacement.yM + bestVertexSnap.dy,
    };
    const snappedWorld = transformRoomToWorld(movingLocal, snappedPlacement);
    return {
      placement: snappedPlacement,
      overlay: {
        kind: 'VERTEX_TO_VERTEX',
        contactPoint: bestVertexSnap.contact,
        secondaryPoint: null,
        label: 'Spigolo esterno ↔ Spigolo esterno',
        guides: collectCollinearGuides(snappedWorld, otherWorlds),
      },
    };
  }

  let bestCollinearSnap: { dx: number; dy: number; distPx: number } | null = null;
  for (const fA of baseWorld.frames) {
    for (const other of otherWorlds) {
      for (const fB of other.frames) {
        const cross = Math.abs(fA.ux * fB.uy - fA.uy * fB.ux);
        if (cross > 0.035) continue;
        const signedPerp =
          (fA.outerA.x - fB.outerA.x) * fB.outX +
          (fA.outerA.y - fB.outerA.y) * fB.outY;
        const distPx = Math.abs(signedPerp) * viewScale;
        if (
          distPx <= WALL_COLLINEAR_SNAP_PX &&
          (!bestCollinearSnap || distPx < bestCollinearSnap.distPx)
        ) {
          bestCollinearSnap = {
            dx: -signedPerp * fB.outX,
            dy: -signedPerp * fB.outY,
            distPx,
          };
        }
      }
    }
  }

  if (bestCollinearSnap) {
    const snappedPlacement: RoomPlanPlacement = {
      ...candidatePlacement,
      xM: candidatePlacement.xM + bestCollinearSnap.dx,
      yM: candidatePlacement.yM + bestCollinearSnap.dy,
    };
    const snappedWorld = transformRoomToWorld(movingLocal, snappedPlacement);
    const guides = collectCollinearGuides(snappedWorld, otherWorlds);
    return {
      placement: snappedPlacement,
      overlay: {
        kind: guides.length > 0 ? 'COLLINEAR_ONLY' : null,
        contactPoint: null,
        secondaryPoint: null,
        label: guides.length > 0 ? 'Pareti esterne allineate' : null,
        guides,
      },
    };
  }

  const guides = collectCollinearGuides(baseWorld, otherWorlds);
  return {
    placement: candidatePlacement,
    overlay: {
      kind: guides.length > 0 ? 'COLLINEAR_ONLY' : null,
      contactPoint: null,
      secondaryPoint: null,
      label: null,
      guides,
    },
  };
}

function evaluateWholeFloorSnap(
  candidatePlacements: Record<string, RoomPlanPlacement>,
  floorLocalMap: Map<string, LocalRoomCad>,
  underlayWorlds: WorldRoomCad[],
  viewScale: number,
  snapEnabled: boolean,
): { placements: Record<string, RoomPlanPlacement>; overlay: SnapOverlay } {
  const activeWorlds: WorldRoomCad[] = [];
  for (const [rid, pl] of Object.entries(candidatePlacements)) {
    const local = floorLocalMap.get(rid);
    if (local && pl.isPlaced) {
      activeWorlds.push(transformRoomToWorld(local, pl));
    }
  }

  if (!snapEnabled || underlayWorlds.length === 0 || activeWorlds.length === 0) {
    return {
      placements: candidatePlacements,
      overlay: {
        kind: null,
        contactPoint: null,
        secondaryPoint: null,
        label: null,
        guides: [],
      },
    };
  }

  // 1. Priority Snap: Vano scale <-> Vano scale (centroid or outer corners)
  const activeStairs = activeWorlds.filter((w) => w.isStairwell);
  const underlayStairs = underlayWorlds.filter((w) => w.isStairwell);
  let bestStairSnap: {
    dx: number;
    dy: number;
    distPx: number;
    contact: Point2D;
  } | null = null;

  for (const aStair of activeStairs) {
    for (const uStair of underlayStairs) {
      // Stairwell centroid-to-centroid
      const cdx = uStair.centroid.x - aStair.centroid.x;
      const cdy = uStair.centroid.y - aStair.centroid.y;
      const cDistPx = Math.hypot(cdx, cdy) * viewScale;
      if (
        cDistPx <= STAIRWELL_SNAP_PX &&
        (!bestStairSnap || cDistPx < bestStairSnap.distPx)
      ) {
        bestStairSnap = {
          dx: cdx,
          dy: cdy,
          distPx: cDistPx,
          contact: uStair.centroid,
        };
      }

      // Stairwell outer corner-to-outer corner
      for (const ac of aStair.outerCorners) {
        for (const uc of uStair.outerCorners) {
          const dx = uc.x - ac.x;
          const dy = uc.y - ac.y;
          const distPx = Math.hypot(dx, dy) * viewScale;
          if (
            distPx <= STAIRWELL_SNAP_PX &&
            (!bestStairSnap || distPx < bestStairSnap.distPx)
          ) {
            bestStairSnap = {
              dx,
              dy,
              distPx,
              contact: uc,
            };
          }
        }
      }
    }
  }

  if (bestStairSnap) {
    const shifted: Record<string, RoomPlanPlacement> = {};
    for (const [rid, pl] of Object.entries(candidatePlacements)) {
      shifted[rid] = {
        ...pl,
        xM: pl.xM + bestStairSnap.dx,
        yM: pl.yM + bestStairSnap.dy,
      };
    }
    const shiftedWorlds = Object.entries(shifted)
      .map(([rid, pl]) => {
        const local = floorLocalMap.get(rid);
        return local ? transformRoomToWorld(local, pl) : null;
      })
      .filter((w): w is WorldRoomCad => w !== null);
    const guides = shiftedWorlds.flatMap((w) =>
      collectCollinearGuides(w, underlayWorlds),
    );
    return {
      placements: shifted,
      overlay: {
        kind: 'STAIRWELL',
        contactPoint: bestStairSnap.contact,
        secondaryPoint: null,
        label: 'Allineamento verticale: Vano scale ↔ Vano scale',
        guides,
      },
    };
  }

  // 2. Outer Vertex <-> Outer Vertex against underlying floor
  let bestVertexSnap: {
    dx: number;
    dy: number;
    distPx: number;
    contact: Point2D;
  } | null = null;

  for (const aRoom of activeWorlds) {
    for (const ac of aRoom.outerCorners) {
      for (const uRoom of underlayWorlds) {
        for (const uc of uRoom.outerCorners) {
          const dx = uc.x - ac.x;
          const dy = uc.y - ac.y;
          const distPx = Math.hypot(dx, dy) * viewScale;
          if (
            distPx <= VERTEX_SNAP_PX &&
            (!bestVertexSnap || distPx < bestVertexSnap.distPx)
          ) {
            bestVertexSnap = {
              dx,
              dy,
              distPx,
              contact: uc,
            };
          }
        }
      }
    }
  }

  if (bestVertexSnap) {
    const shifted: Record<string, RoomPlanPlacement> = {};
    for (const [rid, pl] of Object.entries(candidatePlacements)) {
      shifted[rid] = {
        ...pl,
        xM: pl.xM + bestVertexSnap.dx,
        yM: pl.yM + bestVertexSnap.dy,
      };
    }
    const shiftedWorlds = Object.entries(shifted)
      .map(([rid, pl]) => {
        const local = floorLocalMap.get(rid);
        return local ? transformRoomToWorld(local, pl) : null;
      })
      .filter((w): w is WorldRoomCad => w !== null);
    const guides = shiftedWorlds.flatMap((w) =>
      collectCollinearGuides(w, underlayWorlds),
    );
    return {
      placements: shifted,
      overlay: {
        kind: 'VERTEX_TO_VERTEX',
        contactPoint: bestVertexSnap.contact,
        secondaryPoint: null,
        label: 'Allineamento verticale: Spigolo ↔ Piano sottostante',
        guides,
      },
    };
  }

  const guides = activeWorlds.flatMap((w) =>
    collectCollinearGuides(w, underlayWorlds),
  );
  return {
    placements: candidatePlacements,
    overlay: {
      kind: guides.length > 0 ? 'COLLINEAR_ONLY' : null,
      contactPoint: null,
      secondaryPoint: null,
      label: guides.length > 0 ? 'Pareti esterne allineate al piano sottostante' : null,
      guides,
    },
  };
}

export function FloorPlanAssemblyPane({
  internalData,
  projectTitle = '',
  projectStatus,
  onUpdateInternalData,
  onExportNotice,
}: FloorPlanAssemblyPaneProps) {
  const isClosed = projectStatus === 'CLOSED';
  const canvasHostRef = useRef<HTMLDivElement>(null);
  const [svgSize, setSvgSize] = useState<{ width: number; height: number }>({
    width: 900,
    height: 600,
  });

  const floors = useMemo(
    () =>
      internalData.floors.length > 0
        ? [...internalData.floors].sort((a, b) => a.orderIndex - b.orderIndex)
        : [{ id: 'default_floor', name: 'Piano Terra', orderIndex: 0 }],
    [internalData.floors],
  );
  const activeFloorId = internalData.activeFloorId || floors[0].id;
  const activeFloorIdx = Math.max(
    0,
    floors.findIndex((f) => f.id === activeFloorId),
  );
  const activeFloor = floors[activeFloorIdx] || floors[0];
  const underlayFloor = activeFloorIdx > 0 ? floors[activeFloorIdx - 1] : null;

  const floorRooms = useMemo(
    () => internalData.rooms.filter((r) => r.floorId === activeFloor.id),
    [internalData.rooms, activeFloor.id],
  );

  const underlayRooms = useMemo(
    () =>
      underlayFloor
        ? internalData.rooms.filter((r) => r.floorId === underlayFloor.id)
        : [],
    [internalData.rooms, underlayFloor],
  );

  // Camera zoom & pan
  const [zoom, setZoom] = useState(1);
  const [pan, setPan] = useState<{ x: number; y: number }>({ x: 0, y: 0 });
  const [snapEnabled, setSnapEnabled] = useState(true);
  const [showUnderlay, setShowUnderlay] = useState(false);
  const [isWholeFloorMode, setIsWholeFloorMode] = useState(false);
  const [wholeFloorDeltaDeg, setWholeFloorDeltaDeg] = useState(0);
  const [selectedRoomId, setSelectedRoomId] = useState<string | null>(null);

  // Floor add / rename modals
  const [showFloorModal, setShowFloorModal] = useState(false);
  const [newFloorName, setNewFloorName] = useState('');
  const [showRenameFloorModal, setShowRenameFloorModal] = useState(false);
  const [renameFloorInput, setRenameFloorInput] = useState('');

  const [liveOverrides, setLiveOverrides] = useState<
    Record<string, RoomPlanPlacement>
  >({});
  const liveOverridesRef = useRef(liveOverrides);
  liveOverridesRef.current = liveOverrides;

  const [snapOverlay, setSnapOverlay] = useState<SnapOverlay>({
    kind: null,
    contactPoint: null,
    secondaryPoint: null,
    label: null,
    guides: [],
  });
  const [dragSession, setDragSession] = useState<AssemblyDragSession | null>(
    null,
  );
  const dragSessionRef = useRef<AssemblyDragSession | null>(null);
  dragSessionRef.current = dragSession;

  // Observe canvas container size
  useEffect(() => {
    const el = canvasHostRef.current;
    if (!el) return;
    const update = () => {
      const rect = el.getBoundingClientRect();
      if (rect.width > 0 && rect.height > 0) {
        setSvgSize({ width: rect.width, height: rect.height });
      }
    };
    update();
    const ro = new ResizeObserver(update);
    ro.observe(el);
    return () => ro.disconnect();
  }, []);

  // Reset transient state on floor switch
  useEffect(() => {
    setSelectedRoomId(null);
    setIsWholeFloorMode(false);
    setWholeFloorDeltaDeg(0);
    setLiveOverrides({});
    setSnapOverlay({
      kind: null,
      contactPoint: null,
      secondaryPoint: null,
      label: null,
      guides: [],
    });
  }, [activeFloor.id]);

  const localCadMap = useMemo(() => {
    const map = new Map<string, LocalRoomCad>();
    for (const r of floorRooms) {
      map.set(r.id, buildLocalRoomCad(r));
    }
    return map;
  }, [floorRooms]);

  const placedRoomsWorld = useMemo(() => {
    const list: WorldRoomCad[] = [];
    for (const r of floorRooms) {
      const placement = liveOverrides[r.id] ?? r.planPlacement;
      if (!placement || !placement.isPlaced) continue;
      const local = localCadMap.get(r.id);
      if (!local) continue;
      list.push(transformRoomToWorld(local, placement));
    }
    return list;
  }, [floorRooms, liveOverrides, localCadMap]);

  const underlayRoomsWorld = useMemo(() => {
    if (!showUnderlay || !underlayFloor) return [];
    const list: WorldRoomCad[] = [];
    for (const r of underlayRooms) {
      if (!r.planPlacement?.isPlaced) continue;
      const local = buildLocalRoomCad(r);
      list.push(transformRoomToWorld(local, r.planPlacement));
    }
    return list;
  }, [showUnderlay, underlayFloor, underlayRooms]);

  const wholeFloorPivot: Point2D | null = useMemo(() => {
    if (placedRoomsWorld.length === 0) return null;
    const n = placedRoomsWorld.length;
    return {
      x: placedRoomsWorld.reduce((s, w) => s + w.centroid.x, 0) / n,
      y: placedRoomsWorld.reduce((s, w) => s + w.centroid.y, 0) / n,
    };
  }, [placedRoomsWorld]);

  // World-to-screen mapping
  const baseScalePxPerM = 75;
  const viewScale = baseScalePxPerM * zoom;

  const worldToScreen = (p: Point2D): Point2D => ({
    x: svgSize.width / 2 + pan.x + p.x * viewScale,
    y: svgSize.height / 2 + pan.y + p.y * viewScale,
  });

  const screenToWorld = (sx: number, sy: number): Point2D => ({
    x: (sx - svgSize.width / 2 - pan.x) / viewScale,
    y: (sy - svgSize.height / 2 - pan.y) / viewScale,
  });

  const clientToSvgPx = (clientX: number, clientY: number): Point2D | null => {
    const el = canvasHostRef.current;
    if (!el) return null;
    const rect = el.getBoundingClientRect();
    return {
      x: clientX - rect.left,
      y: clientY - rect.top,
    };
  };

  const fitViewToPlacedRooms = () => {
    const combined = [...placedRoomsWorld, ...underlayRoomsWorld];
    if (combined.length === 0) {
      setZoom(1);
      setPan({ x: 0, y: 0 });
      return;
    }
    let minX = Infinity;
    let maxX = -Infinity;
    let minY = Infinity;
    let maxY = -Infinity;
    for (const w of combined) {
      for (const c of w.outerCorners) {
        if (c.x < minX) minX = c.x;
        if (c.x > maxX) maxX = c.x;
        if (c.y < minY) minY = c.y;
        if (c.y > maxY) maxY = c.y;
      }
    }
    const spanX = Math.max(2, maxX - minX + 1.8);
    const spanY = Math.max(2, maxY - minY + 1.8);
    const targetScale = Math.min(
      Math.max(40, svgSize.width - 80) / spanX,
      Math.max(40, svgSize.height - 80) / spanY,
    );
    const nextZoom = Math.max(
      0.25,
      Math.min(3.5, Math.round((targetScale / baseScalePxPerM) * 100) / 100),
    );
    const midX = (minX + maxX) / 2;
    const midY = (minY + maxY) / 2;
    setZoom(nextZoom);
    setPan({
      x: -midX * baseScalePxPerM * nextZoom,
      y: -midY * baseScalePxPerM * nextZoom,
    });
  };

  const persistRoomPlacement = (roomId: string, placement: RoomPlanPlacement) => {
    onUpdateInternalData((prev) => ({
      ...prev,
      rooms: prev.rooms.map((r) =>
        r.id === roomId
          ? {
              ...r,
              planPlacement: placement,
              updatedAtMillis: Date.now(),
            }
          : r,
      ),
    }));
  };

  const persistMultiplePlacements = (
    updates: Record<string, RoomPlanPlacement>,
  ) => {
    const now = Date.now();
    onUpdateInternalData((prev) => ({
      ...prev,
      rooms: prev.rooms.map((r) => {
        const nextPl = updates[r.id];
        if (!nextPl) return r;
        return {
          ...r,
          planPlacement: {
            ...nextPl,
            xM: Math.round(nextPl.xM * 1000) / 1000,
            yM: Math.round(nextPl.yM * 1000) / 1000,
            rotationDeg: normalizeAngleDeg(nextPl.rotationDeg),
            isPlaced: true,
          },
          updatedAtMillis: now,
        };
      }),
    }));
  };

  const handleToggleWholeFloorMode = () => {
    if (isClosed) return;
    const next = !isWholeFloorMode;
    setIsWholeFloorMode(next);
    setSelectedRoomId(null);
    setWholeFloorDeltaDeg(0);
    if (next && underlayFloor && !showUnderlay) {
      setShowUnderlay(true);
    }
  };

  const handleQuickRotateWholeFloor = (deltaDeg: number) => {
    if (isClosed || !wholeFloorPivot || placedRoomsWorld.length === 0) return;
    const rad = (deltaDeg * Math.PI) / 180;
    const cosA = Math.cos(rad);
    const sinA = Math.sin(rad);
    const updates: Record<string, RoomPlanPlacement> = {};
    for (const w of placedRoomsWorld) {
      const rx = w.placement.xM - wholeFloorPivot.x;
      const ry = w.placement.yM - wholeFloorPivot.y;
      updates[w.room.id] = {
        ...w.placement,
        xM: wholeFloorPivot.x + rx * cosA - ry * sinA,
        yM: wholeFloorPivot.y + rx * sinA + ry * cosA,
        rotationDeg: normalizeAngleDeg(w.placement.rotationDeg + deltaDeg),
        isPlaced: true,
      };
    }
    setWholeFloorDeltaDeg((d) => normalizeAngleDeg(d + deltaDeg));
    persistMultiplePlacements(updates);
  };

  // Floor management inside Planimetria Piano
  const handleSelectFloor = (floorId: string) => {
    const targetRooms = internalData.rooms.filter((r) => r.floorId === floorId);
    onUpdateInternalData((prev) => ({
      ...prev,
      activeFloorId: floorId,
      activeRoomId: targetRooms[0]?.id || prev.activeRoomId,
      activeWallId: targetRooms[0]?.walls[0]?.id || prev.activeWallId,
    }));
  };

  const handleCreateFloor = () => {
    if (isClosed) return;
    const name = newFloorName.trim() || getDefaultFloorName(floors.length);
    const nextOrder =
      floors.reduce((m, f) => Math.max(m, f.orderIndex), -1) + 1;
    const newFloor = createEmptyFloor(nextOrder, name);
    const newRoom = createEmptyRoom(newFloor.id, 1, 'Vano 1');
    onUpdateInternalData((prev) => ({
      ...prev,
      floors: [...prev.floors, newFloor],
      rooms: [...prev.rooms, newRoom],
      activeFloorId: newFloor.id,
      activeRoomId: newRoom.id,
      activeWallId: newRoom.walls[0]?.id,
    }));
    setNewFloorName('');
    setShowFloorModal(false);
  };

  const handleRenameFloor = () => {
    if (isClosed) return;
    const trimmed = renameFloorInput.trim();
    if (!trimmed) return;
    onUpdateInternalData((prev) => ({
      ...prev,
      floors: prev.floors.map((f) =>
        f.id === activeFloor.id ? { ...f, name: trimmed } : f,
      ),
    }));
    setShowRenameFloorModal(false);
  };

  // Add room via click from palette
  const handleAddRoomByClick = (room: InternalRoom) => {
    if (isWholeFloorMode) setIsWholeFloorMode(false);
    const existing = placedRoomsWorld.find((w) => w.room.id === room.id);
    if (existing) {
      setSelectedRoomId(room.id);
      setPan({
        x: -existing.centroid.x * viewScale,
        y: -existing.centroid.y * viewScale,
      });
      return;
    }

    if (isClosed) return;
    const local = localCadMap.get(room.id);
    if (!local) return;

    let spawnX = 0;
    let spawnY = 0;
    if (placedRoomsWorld.length > 0) {
      let maxOuterX = -Infinity;
      let avgY = 0;
      for (const w of placedRoomsWorld) {
        for (const c of w.outerCorners) {
          if (c.x > maxOuterX) maxOuterX = c.x;
        }
        avgY += w.centroid.y;
      }
      avgY /= placedRoomsWorld.length;
      spawnX = maxOuterX + local.radiusM + 0.6;
      spawnY = avgY;
    } else if (underlayRoomsWorld.length > 0) {
      // Seed near underlying floor centroid when placing first room on an upper floor
      spawnX =
        underlayRoomsWorld.reduce((s, w) => s + w.centroid.x, 0) /
        underlayRoomsWorld.length;
      spawnY =
        underlayRoomsWorld.reduce((s, w) => s + w.centroid.y, 0) /
        underlayRoomsWorld.length;
    }

    const placement: RoomPlanPlacement = {
      xM: Math.round(spawnX * 1000) / 1000,
      yM: Math.round(spawnY * 1000) / 1000,
      rotationDeg: 0,
      isPlaced: true,
    };
    persistRoomPlacement(room.id, placement);
    setSelectedRoomId(room.id);
  };

  const handleRemoveRoomFromPlan = (roomId: string) => {
    if (isClosed) return;
    const current = floorRooms.find((r) => r.id === roomId)?.planPlacement;
    persistRoomPlacement(roomId, {
      xM: current?.xM ?? 0,
      yM: current?.yM ?? 0,
      rotationDeg: current?.rotationDeg ?? 0,
      isPlaced: false,
    });
    if (selectedRoomId === roomId) {
      setSelectedRoomId(null);
    }
  };

  const handleToggleRoomStairwell = (roomId: string) => {
    if (isClosed) return;
    onUpdateInternalData((prev) => ({
      ...prev,
      rooms: prev.rooms.map((r) =>
        r.id === roomId
          ? {
              ...r,
              isStairwell: !isStairwellRoom(r),
              updatedAtMillis: Date.now(),
            }
          : r,
      ),
    }));
  };

  const handleQuickRotateSelected = (deltaDeg: number, absoluteDeg?: number) => {
    if (isClosed || !selectedRoomId) return;
    const cur = placedRoomsWorld.find((w) => w.room.id === selectedRoomId)?.placement;
    if (!cur) return;
    const rawAngle =
      absoluteDeg !== undefined ? absoluteDeg : cur.rotationDeg + deltaDeg;
    const nextAngle = normalizeAngleDeg(rawAngle);
    persistRoomPlacement(selectedRoomId, {
      ...cur,
      rotationDeg: nextAngle,
    });
  };

  // Global drag/move/rotate listeners
  useEffect(() => {
    if (!dragSession) return;

    const handleMove = (e: PointerEvent) => {
      const cur = dragSessionRef.current;
      if (!cur || e.pointerId !== cur.pointerId) return;

      if (cur.mode === 'PAN') {
        setPan({
          x: cur.initPanX + (e.clientX - cur.startClientX),
          y: cur.initPanY + (e.clientY - cur.startClientY),
        });
        return;
      }

      const svgPt = clientToSvgPx(e.clientX, e.clientY);
      if (!svgPt) return;
      const worldPt = screenToWorld(svgPt.x, svgPt.y);

      if (cur.mode === 'MOVE_ROOM') {
        const local = localCadMap.get(cur.roomId);
        const curPlacement =
          liveOverridesRef.current[cur.roomId] ??
          floorRooms.find((r) => r.id === cur.roomId)?.planPlacement;
        if (!local || !curPlacement) return;

        const candidate: RoomPlanPlacement = {
          ...curPlacement,
          xM: worldPt.x - cur.offsetWorldX,
          yM: worldPt.y - cur.offsetWorldY,
          isPlaced: true,
        };
        const others = placedRoomsWorld.filter((w) => w.room.id !== cur.roomId);
        const snapRes = evaluateFloorSnap(
          local,
          candidate,
          others,
          viewScale,
          snapEnabled,
        );
        setLiveOverrides((prev) => ({
          ...prev,
          [cur.roomId]: snapRes.placement,
        }));
        setSnapOverlay(snapRes.overlay);
      } else if (cur.mode === 'DROP_NEW_ROOM') {
        setDragSession({ ...cur, clientX: e.clientX, clientY: e.clientY });
        const insideCanvas =
          svgPt.x >= 0 &&
          svgPt.y >= 0 &&
          svgPt.x <= svgSize.width &&
          svgPt.y <= svgSize.height;
        const local = localCadMap.get(cur.roomId);
        if (!local || !insideCanvas) {
          setLiveOverrides((prev) => {
            if (!(cur.roomId in prev)) return prev;
            const next = { ...prev };
            delete next[cur.roomId];
            return next;
          });
          setSnapOverlay({
            kind: null,
            contactPoint: null,
            secondaryPoint: null,
            label: null,
            guides: [],
          });
          return;
        }
        const existingPlacement = floorRooms.find(
          (r) => r.id === cur.roomId,
        )?.planPlacement;
        const candidate: RoomPlanPlacement = {
          xM: worldPt.x,
          yM: worldPt.y,
          rotationDeg: existingPlacement?.rotationDeg ?? 0,
          isPlaced: true,
        };
        const others = placedRoomsWorld.filter((w) => w.room.id !== cur.roomId);
        const snapRes = evaluateFloorSnap(
          local,
          candidate,
          others,
          viewScale,
          snapEnabled,
        );
        setLiveOverrides((prev) => ({
          ...prev,
          [cur.roomId]: snapRes.placement,
        }));
        setSnapOverlay(snapRes.overlay);
      } else if (cur.mode === 'ROTATE_ROOM') {
        const curPointerAngleDeg =
          (Math.atan2(
            worldPt.y - cur.centroid.y,
            worldPt.x - cur.centroid.x,
          ) *
            180) /
          Math.PI;
        const rawAngle =
          cur.initRotationDeg + (curPointerAngleDeg - cur.startPointerAngleDeg);
        const { angle, isOrtho } = snapAngleToOrthogonal(rawAngle);
        const curPlacement =
          liveOverridesRef.current[cur.roomId] ??
          floorRooms.find((r) => r.id === cur.roomId)?.planPlacement;
        if (!curPlacement) return;
        setLiveOverrides((prev) => ({
          ...prev,
          [cur.roomId]: {
            ...curPlacement,
            rotationDeg: angle,
            isPlaced: true,
          },
        }));
        setSnapOverlay({
          kind: null,
          contactPoint: null,
          secondaryPoint: null,
          label: isOrtho
            ? `Rotazione ortogonale: ${angle}°`
            : `Rotazione: ${angle}°`,
          guides: [],
        });
      } else if (cur.mode === 'MOVE_WHOLE_FLOOR') {
        const dx = worldPt.x - cur.startWorldX;
        const dy = worldPt.y - cur.startWorldY;
        const candidatePlacements: Record<string, RoomPlanPlacement> = {};
        for (const [rid, initPl] of Object.entries(cur.initPlacements)) {
          candidatePlacements[rid] = {
            ...initPl,
            xM: initPl.xM + dx,
            yM: initPl.yM + dy,
            isPlaced: true,
          };
        }
        const snapRes = evaluateWholeFloorSnap(
          candidatePlacements,
          localCadMap,
          underlayRoomsWorld,
          viewScale,
          snapEnabled,
        );
        setLiveOverrides(snapRes.placements);
        setSnapOverlay(snapRes.overlay);
      } else if (cur.mode === 'ROTATE_WHOLE_FLOOR') {
        const curPointerAngleDeg =
          (Math.atan2(worldPt.y - cur.pivot.y, worldPt.x - cur.pivot.x) * 180) /
          Math.PI;
        const rawDelta = curPointerAngleDeg - cur.startPointerAngleDeg;
        const { angle: snappedDelta, isOrtho } = snapAngleToOrthogonal(rawDelta);
        const rad = (snappedDelta * Math.PI) / 180;
        const cosA = Math.cos(rad);
        const sinA = Math.sin(rad);

        const nextPlacements: Record<string, RoomPlanPlacement> = {};
        for (const [rid, initPl] of Object.entries(cur.initPlacements)) {
          const rx = initPl.xM - cur.pivot.x;
          const ry = initPl.yM - cur.pivot.y;
          nextPlacements[rid] = {
            ...initPl,
            xM: cur.pivot.x + rx * cosA - ry * sinA,
            yM: cur.pivot.y + rx * sinA + ry * cosA,
            rotationDeg: normalizeAngleDeg(initPl.rotationDeg + snappedDelta),
            isPlaced: true,
          };
        }
        setWholeFloorDeltaDeg(snappedDelta);
        setLiveOverrides(nextPlacements);
        setSnapOverlay({
          kind: null,
          contactPoint: null,
          secondaryPoint: null,
          label: isOrtho
            ? `Rotazione piano ortogonale: ${snappedDelta}°`
            : `Rotazione piano: ${snappedDelta}°`,
          guides: [],
        });
      }
    };

    const handleUp = (e: PointerEvent) => {
      const cur = dragSessionRef.current;
      if (!cur || e.pointerId !== cur.pointerId) return;

      if (
        (cur.mode === 'MOVE_ROOM' ||
          cur.mode === 'ROTATE_ROOM' ||
          cur.mode === 'DROP_NEW_ROOM') &&
        !isClosed
      ) {
        const committed = liveOverridesRef.current[cur.roomId];
        if (committed) {
          persistRoomPlacement(cur.roomId, {
            ...committed,
            xM: Math.round(committed.xM * 1000) / 1000,
            yM: Math.round(committed.yM * 1000) / 1000,
            rotationDeg: normalizeAngleDeg(committed.rotationDeg),
            isPlaced: true,
          });
          setSelectedRoomId(cur.roomId);
        }
        setLiveOverrides((prev) => {
          const next = { ...prev };
          delete next[cur.roomId];
          return next;
        });
      } else if (
        (cur.mode === 'MOVE_WHOLE_FLOOR' || cur.mode === 'ROTATE_WHOLE_FLOOR') &&
        !isClosed
      ) {
        const committedAll = liveOverridesRef.current;
        if (Object.keys(committedAll).length > 0) {
          persistMultiplePlacements(committedAll);
        }
        setLiveOverrides({});
      }

      setSnapOverlay({
        kind: null,
        contactPoint: null,
        secondaryPoint: null,
        label: null,
        guides: [],
      });
      setDragSession(null);
    };

    window.addEventListener('pointermove', handleMove);
    window.addEventListener('pointerup', handleUp);
    window.addEventListener('pointercancel', handleUp);
    return () => {
      window.removeEventListener('pointermove', handleMove);
      window.removeEventListener('pointerup', handleUp);
      window.removeEventListener('pointercancel', handleUp);
    };
    // eslint-disable-next-line react-hooks/exhaustive-deps
  }, [
    Boolean(dragSession),
    viewScale,
    pan,
    snapEnabled,
    isClosed,
    floorRooms,
    underlayRoomsWorld,
    svgSize,
  ]);

  const selectedWorldRoom = selectedRoomId
    ? placedRoomsWorld.find((w) => w.room.id === selectedRoomId) || null
    : null;

  const totalPlacedAreaSqm = placedRoomsWorld.reduce(
    (sum, w) => sum + w.solved.areaSqm,
    0,
  );

  const renderWorldRoomOpenings = (wRoom: WorldRoomCad, isGhostUnderlay = false) => {
    const isSelected = !isGhostUnderlay && selectedRoomId === wRoom.room.id;
    return wRoom.frames.map((f, wallIdx) => {
      const wall = wRoom.room.walls[wallIdx];
      if (!wall) return null;
      return (wall.openings ?? []).map((op) => {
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

        const iStart = worldToScreen(iStartW);
        const iEnd = worldToScreen(iEndW);
        const oStart = worldToScreen(oStartW);
        const oEnd = worldToScreen(oEndW);

        if (isGhostUnderlay) {
          return (
            <polygon
              key={`ul_${wRoom.room.id}_${op.id}`}
              points={`${iStart.x},${iStart.y} ${iEnd.x},${iEnd.y} ${oEnd.x},${oEnd.y} ${oStart.x},${oStart.y}`}
              className="fill-[#FAF9F6] dark:fill-[#141210]"
              stroke="#9CA3AF"
              strokeWidth={0.8}
            />
          );
        }

        if (op.kind === 'FINESTRA') {
          const g1A = worldToScreen({
            x: iStartW.x + f.outX * (t * 0.42),
            y: iStartW.y + f.outY * (t * 0.42),
          });
          const g1B = worldToScreen({
            x: iEndW.x + f.outX * (t * 0.42),
            y: iEndW.y + f.outY * (t * 0.42),
          });
          const g2A = worldToScreen({
            x: iStartW.x + f.outX * (t * 0.58),
            y: iStartW.y + f.outY * (t * 0.58),
          });
          const g2B = worldToScreen({
            x: iEndW.x + f.outX * (t * 0.58),
            y: iEndW.y + f.outY * (t * 0.58),
          });
          return (
            <g key={`${wRoom.room.id}_${op.id}`} className="pointer-events-none">
              <polygon
                points={`${iStart.x},${iStart.y} ${iEnd.x},${iEnd.y} ${oEnd.x},${oEnd.y} ${oStart.x},${oStart.y}`}
                className="fill-[#FAF9F6] dark:fill-[#141210]"
              />
              <line x1={iStart.x} y1={iStart.y} x2={oStart.x} y2={oStart.y} stroke="#0284C7" strokeWidth={1.3} />
              <line x1={iEnd.x} y1={iEnd.y} x2={oEnd.x} y2={oEnd.y} stroke="#0284C7" strokeWidth={1.3} />
              <line x1={g1A.x} y1={g1A.y} x2={g1B.x} y2={g1B.y} stroke="#0284C7" strokeWidth={1.2} />
              <line x1={g2A.x} y1={g2A.y} x2={g2B.x} y2={g2B.y} stroke="#0284C7" strokeWidth={1.2} />
            </g>
          );
        }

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

        const hinge = worldToScreen(hingeW);
        const latch = worldToScreen(latchW);
        const openTip = worldToScreen(openTipW);
        const radiusPx = Math.max(4, w * viewScale);
        const cross =
          (latch.x - hinge.x) * (openTip.y - hinge.y) -
          (latch.y - hinge.y) * (openTip.x - hinge.x);
        const sweepFlag = cross >= 0 ? 1 : 0;
        const doorCenter = worldToScreen({
          x: (iStartW.x + oEndW.x) / 2,
          y: (iStartW.y + oEndW.y) / 2,
        });

        return (
          <g key={`${wRoom.room.id}_${op.id}`} className="pointer-events-none">
            <polygon
              points={`${iStart.x},${iStart.y} ${iEnd.x},${iEnd.y} ${oEnd.x},${oEnd.y} ${oStart.x},${oStart.y}`}
              className="fill-[#FAF9F6] dark:fill-[#141210]"
            />
            <path
              d={`M ${latch.x} ${latch.y} A ${radiusPx} ${radiusPx} 0 0 ${sweepFlag} ${openTip.x} ${openTip.y}`}
              fill="none"
              stroke={isSelected ? '#E30613' : '#DC2626'}
              strokeWidth={1.25}
              strokeDasharray="3 2"
            />
            <line
              x1={hinge.x}
              y1={hinge.y}
              x2={openTip.x}
              y2={openTip.y}
              stroke={isSelected ? '#E30613' : '#DC2626'}
              strokeWidth={2.2}
              strokeLinecap="round"
            />
            <circle cx={doorCenter.x} cy={doorCenter.y} r={3} fill="#E30613" opacity={0.75} />
          </g>
        );
      });
    });
  };

  return (
    <div className="flex flex-col gap-3">
      {/* Header / Floor Dropdown Selector + Underlay + Whole-Floor Move + Zoom */}
      <div className="bg-white dark:bg-[#1E1B18] border border-slate-200 dark:border-[#57534E]/60 rounded-2xl p-3 shadow-sm flex flex-wrap items-center justify-between gap-2.5">
        {/* 1. SELETTORE PIANO (Menu a tendina + Aggiungi/Rinomina) */}
        <div className="flex flex-wrap items-center gap-2 min-w-0">
          <div className="flex items-center gap-1.5">
            <Layers className="w-4 h-4 text-[#E30613] shrink-0" />
            <select
              aria-label="Seleziona piano"
              value={activeFloor.id}
              onChange={(e) => handleSelectFloor(e.target.value)}
              className="min-h-[36px] px-2.5 py-1 text-xs font-bold bg-slate-50 dark:bg-stone-900 border border-slate-300 dark:border-stone-700 rounded-lg text-slate-900 dark:text-white focus:outline-none focus:border-[#E30613]"
            >
              {floors.map((fl) => (
                <option key={fl.id} value={fl.id}>
                  {fl.name}
                </option>
              ))}
            </select>
          </div>

          {!isClosed && (
            <div className="flex items-center gap-1">
              <button
                type="button"
                onClick={() => {
                  setRenameFloorInput(activeFloor.name);
                  setShowRenameFloorModal(true);
                }}
                title="Rinomina piano attivo"
                className="min-h-[36px] px-2 py-1 rounded-lg border border-slate-200 dark:border-stone-700 bg-slate-50 dark:bg-stone-900 hover:bg-slate-100 dark:hover:bg-stone-800 text-slate-700 dark:text-stone-300 flex items-center gap-1 text-xs font-semibold whitespace-nowrap shrink-0"
              >
                <Pencil className="w-3.5 h-3.5" />
                <span className="hidden sm:inline">Rinomina</span>
              </button>
              <button
                type="button"
                onClick={() => {
                  setNewFloorName(getDefaultFloorName(floors.length));
                  setShowFloorModal(true);
                }}
                title="Aggiungi nuovo piano"
                className="min-h-[36px] px-2.5 py-1 rounded-lg border border-slate-200 dark:border-stone-700 bg-slate-50 dark:bg-stone-900 hover:bg-slate-100 dark:hover:bg-stone-800 text-slate-700 dark:text-stone-200 flex items-center gap-1 text-xs font-semibold whitespace-nowrap shrink-0"
              >
                <Plus className="w-3.5 h-3.5" />
                <span>Piano</span>
              </button>
            </div>
          )}

          <span className="text-xs text-slate-500 dark:text-stone-400 tabular-nums whitespace-nowrap">
            {placedRoomsWorld.length}/{floorRooms.length} vani · {totalPlacedAreaSqm.toFixed(2)} m²
          </span>
        </div>

        {/* 2. CARTA LUCIDO + 3. SPOSTA INTERO PIANO + CALAMITA + ZOOM */}
        <div className="flex flex-wrap items-center gap-1.5 shrink-0">
          {/* Interruttore Carta Lucido: Mostra piano sottostante */}
          <button
            type="button"
            disabled={!underlayFloor}
            aria-pressed={showUnderlay}
            onClick={() => setShowUnderlay((v) => !v)}
            title={
              underlayFloor
                ? `Mostra o nascondi in sfondo semitrasparente ${underlayFloor.name}`
                : 'Nessun piano sottostante disponibile'
            }
            className={`min-h-[36px] px-2.5 py-1 rounded-lg text-xs font-semibold flex items-center gap-1.5 border whitespace-nowrap shrink-0 transition-colors ${
              !underlayFloor
                ? 'bg-slate-50 border-slate-200 text-slate-400 dark:bg-stone-900 dark:border-stone-800 dark:text-stone-600 cursor-not-allowed'
                : showUnderlay
                  ? 'bg-slate-900 border-slate-900 text-white dark:bg-white dark:border-white dark:text-slate-900'
                  : 'bg-slate-50 border-slate-200 text-slate-700 dark:bg-stone-900 dark:border-stone-700 dark:text-stone-300'
            }`}
          >
            {showUnderlay ? <Eye className="w-3.5 h-3.5" /> : <EyeOff className="w-3.5 h-3.5" />}
            <span>Mostra piano sottostante</span>
          </button>

          {/* Pulsante Sposta intero piano */}
          <button
            type="button"
            disabled={isClosed || placedRoomsWorld.length === 0}
            aria-pressed={isWholeFloorMode}
            onClick={handleToggleWholeFloorMode}
            title="Trasla e ruota in blocco tutti i vani del piano attivo con snap su spigoli e vano scale del piano sottostante"
            className={`min-h-[36px] px-2.5 py-1 rounded-lg text-xs font-bold flex items-center gap-1.5 border whitespace-nowrap shrink-0 transition-colors ${
              isWholeFloorMode
                ? 'bg-[#E30613] border-[#E30613] text-white shadow-sm'
                : 'bg-slate-50 border-slate-200 text-slate-800 hover:bg-slate-100 dark:bg-stone-900 dark:border-stone-700 dark:text-stone-200 disabled:opacity-45 disabled:cursor-not-allowed'
            }`}
          >
            <Move className="w-3.5 h-3.5" />
            <span>Sposta intero piano</span>
          </button>

          <button
            type="button"
            aria-pressed={snapEnabled}
            onClick={() => setSnapEnabled((s) => !s)}
            className={`min-h-[36px] px-2.5 py-1 rounded-lg text-xs font-semibold flex items-center gap-1.5 border whitespace-nowrap shrink-0 transition-colors ${
              snapEnabled
                ? 'bg-sky-50 border-sky-300 text-sky-900 dark:bg-sky-950/40 dark:border-sky-700 dark:text-sky-200'
                : 'bg-slate-50 border-slate-200 text-slate-600 dark:bg-stone-900 dark:border-stone-700 dark:text-stone-400'
            }`}
            title="Attiva o disattiva calamita intelligente"
          >
            <Magnet className="w-3.5 h-3.5" />
            <span className="hidden sm:inline">Calamita</span>
          </button>

          <button
            type="button"
            disabled={countExportableRoomsForDxf(internalData) === 0}
            onClick={() => {
              const fileName = downloadBuildingDxf(internalData, projectTitle);
              onExportNotice?.(`File DXF esportato: ${fileName}`);
            }}
            title="Esporta l'intero edificio allineato in formato AutoCAD DXF (unità in metri, layer separati per piano)"
            className="min-h-[36px] px-2.5 py-1 rounded-lg text-xs font-bold flex items-center gap-1.5 border border-[#1C1917] bg-[#1C1917] text-white hover:bg-stone-800 dark:border-stone-200 dark:bg-stone-100 dark:text-stone-900 dark:hover:bg-white whitespace-nowrap shrink-0 transition-colors disabled:opacity-45 disabled:cursor-not-allowed"
          >
            <Download className="w-3.5 h-3.5" />
            <span>Esporta DXF</span>
          </button>

          <div className="flex items-center gap-1">
            <button
              type="button"
              onClick={() =>
                setZoom((z) => Math.max(0.25, Math.round((z - 0.2) * 100) / 100))
              }
              aria-label="Riduci zoom"
              className="min-h-[36px] min-w-[36px] flex items-center justify-center rounded-lg border border-slate-200 dark:border-stone-700 bg-slate-50 dark:bg-stone-900"
            >
              <ZoomOut className="w-4 h-4" />
            </button>
            <span className="text-xs font-mono font-bold tabular-nums w-10 text-center">
              {Math.round(zoom * 100)}%
            </span>
            <button
              type="button"
              onClick={() =>
                setZoom((z) => Math.min(3.5, Math.round((z + 0.2) * 100) / 100))
              }
              aria-label="Aumenta zoom"
              className="min-h-[36px] min-w-[36px] flex items-center justify-center rounded-lg border border-slate-200 dark:border-stone-700 bg-slate-50 dark:bg-stone-900"
            >
              <ZoomIn className="w-4 h-4" />
            </button>
            <button
              type="button"
              onClick={fitViewToPlacedRooms}
              className="min-h-[36px] px-2.5 rounded-lg border border-slate-200 dark:border-stone-700 bg-slate-50 dark:bg-stone-900 text-xs font-semibold flex items-center gap-1 whitespace-nowrap shrink-0"
            >
              <Maximize2 className="w-3.5 h-3.5" />
              <span className="hidden md:inline">Adatta</span>
            </button>
          </div>
        </div>
      </div>

      {/* Main Split Workspace: Left/Top Room List + Main Assembly Canvas */}
      <div className="flex flex-col lg:flex-row gap-3 items-stretch">
        {/* ELENCO VANI */}
        <aside className="lg:w-72 shrink-0 bg-white dark:bg-[#1E1B18] border border-slate-200 dark:border-[#57534E]/60 rounded-2xl p-3 shadow-sm flex flex-col gap-2">
          <div className="flex items-center justify-between gap-2">
            <span className="text-xs font-bold text-slate-800 dark:text-stone-200">
              Vani di {activeFloor.name} ({floorRooms.length})
            </span>
            <span className="text-[11px] text-slate-500 dark:text-stone-400">
              Clicca o trascina
            </span>
          </div>

          {floorRooms.length === 0 ? (
            <p className="text-xs text-slate-500 dark:text-stone-400 py-3">
              Nessun vano presente in questo piano.
            </p>
          ) : (
            <div className="flex lg:flex-col gap-2 overflow-x-auto lg:overflow-x-visible lg:overflow-y-auto lg:max-h-[540px] pb-1 lg:pb-0">
              {floorRooms.map((room) => {
                const local = localCadMap.get(room.id);
                const isPlaced = Boolean(
                  (liveOverrides[room.id] ?? room.planPlacement)?.isPlaced,
                );
                const isSelected = selectedRoomId === room.id;
                const stair = isStairwellRoom(room);
                const doorCount = room.walls.reduce(
                  (acc, w) =>
                    acc +
                    (w.openings ?? []).filter((o) => o.kind === 'PORTA').length,
                  0,
                );

                return (
                  <div
                    key={room.id}
                    role="button"
                    tabIndex={0}
                    onClick={() => handleAddRoomByClick(room)}
                    onPointerDown={(e) => {
                      if (isClosed || isPlaced || isWholeFloorMode) return;
                      if (e.button !== 0 && e.pointerType === 'mouse') return;
                      setDragSession({
                        mode: 'DROP_NEW_ROOM',
                        roomId: room.id,
                        pointerId: e.pointerId,
                        clientX: e.clientX,
                        clientY: e.clientY,
                      });
                    }}
                    className={`touch-none min-w-[180px] lg:min-w-0 p-2.5 rounded-xl border text-left cursor-pointer transition-colors flex items-center justify-between gap-2 shrink-0 ${
                      isSelected
                        ? 'border-[#E30613] bg-[#E30613]/6'
                        : isPlaced
                          ? 'border-emerald-300 dark:border-emerald-800 bg-emerald-50/40 dark:bg-emerald-950/20'
                          : 'border-slate-200 dark:border-stone-700 bg-slate-50 dark:bg-stone-900 hover:border-slate-400'
                    }`}
                  >
                    <div className="min-w-0 flex-1">
                      <div className="text-xs font-bold text-slate-900 dark:text-white truncate flex items-center gap-1.5">
                        <span className="truncate">{room.name}</span>
                        {stair && (
                          <span className="text-[10px] font-semibold text-amber-700 dark:text-amber-300">
                            (Scale)
                          </span>
                        )}
                      </div>
                      <div className="text-[11px] text-slate-500 dark:text-stone-400 tabular-nums flex items-center gap-2 mt-0.5">
                        <span>{local ? `${local.solved.areaSqm.toFixed(2)} m²` : '—'}</span>
                        {doorCount > 0 && (
                          <span className="inline-flex items-center gap-0.5 text-[#E30613]">
                            <DoorOpen className="w-3 h-3" />
                            {doorCount}
                          </span>
                        )}
                      </div>
                    </div>
                    <span
                      className={`text-[10px] font-bold px-2 py-0.5 rounded whitespace-nowrap shrink-0 ${
                        isPlaced
                          ? 'bg-emerald-600 text-white'
                          : 'bg-slate-200 dark:bg-stone-800 text-slate-700 dark:text-stone-300'
                      }`}
                    >
                      {isPlaced ? 'Sul piano' : '+ Aggiungi'}
                    </span>
                  </div>
                );
              })}
            </div>
          )}
        </aside>

        {/* MAIN ASSEMBLY SVG CANVAS */}
        <div className="relative flex-1 bg-white dark:bg-[#1E1B18] border border-slate-200 dark:border-[#57534E]/60 rounded-2xl shadow-sm overflow-hidden flex flex-col">
          <div
            ref={canvasHostRef}
            onPointerDown={(e) => {
              if (e.button !== 0 && e.pointerType === 'mouse') return;
              if (!isWholeFloorMode) setSelectedRoomId(null);
              setDragSession({
                mode: 'PAN',
                pointerId: e.pointerId,
                startClientX: e.clientX,
                startClientY: e.clientY,
                initPanX: pan.x,
                initPanY: pan.y,
              });
            }}
            onWheel={(e) => {
              e.preventDefault();
              const factor = e.deltaY < 0 ? 1.1 : 0.9;
              setZoom((z) =>
                Math.max(0.25, Math.min(3.5, Math.round(z * factor * 100) / 100)),
              );
            }}
            className="relative w-full h-[460px] sm:h-[540px] lg:h-[600px] bg-[#FAF9F6] dark:bg-[#141210] touch-none select-none overflow-hidden cursor-grab active:cursor-grabbing"
          >
            <svg
              width={svgSize.width}
              height={svgSize.height}
              className="block w-full h-full"
            >
              {/* Metric 0.5m / 1.0m background grid */}
              {(() => {
                const stepM = 0.5;
                const tl = screenToWorld(0, 0);
                const br = screenToWorld(svgSize.width, svgSize.height);
                const sx0 = Math.floor(tl.x / stepM) * stepM;
                const sx1 = Math.ceil(br.x / stepM) * stepM;
                const sy0 = Math.floor(tl.y / stepM) * stepM;
                const sy1 = Math.ceil(br.y / stepM) * stepM;
                const gridLines: React.ReactNode[] = [];
                for (let gx = sx0; gx <= sx1 + 1e-6; gx += stepM) {
                  const px = worldToScreen({ x: gx, y: 0 }).x;
                  const major = Math.abs(Math.round(gx) - gx) < 0.01;
                  gridLines.push(
                    <line
                      key={`fgx_${gx.toFixed(2)}`}
                      x1={px}
                      y1={0}
                      x2={px}
                      y2={svgSize.height}
                      className={
                        major
                          ? 'stroke-slate-200 dark:stroke-stone-800'
                          : 'stroke-slate-200/50 dark:stroke-stone-800/40'
                      }
                      strokeWidth={major ? 1 : 0.6}
                    />,
                  );
                }
                for (let gy = sy0; gy <= sy1 + 1e-6; gy += stepM) {
                  const py = worldToScreen({ x: 0, y: gy }).y;
                  const major = Math.abs(Math.round(gy) - gy) < 0.01;
                  gridLines.push(
                    <line
                      key={`fgy_${gy.toFixed(2)}`}
                      x1={0}
                      y1={py}
                      x2={svgSize.width}
                      y2={py}
                      className={
                        major
                          ? 'stroke-slate-200 dark:stroke-stone-800'
                          : 'stroke-slate-200/50 dark:stroke-stone-800/40'
                      }
                      strokeWidth={major ? 1 : 0.6}
                    />,
                  );
                }
                return <g>{gridLines}</g>;
              })()}

              {/* 2. CARTA LUCIDO: LOCKED UNDERLAY FLOOR (grigio chiaro semitrasparente, non selezionabile) */}
              {showUnderlay && underlayRoomsWorld.length > 0 && (
                <g className="pointer-events-none" opacity={0.42}>
                  {underlayRoomsWorld.map((uRoom) => {
                    const innerPts = uRoom.innerVerts
                      .map((p) => {
                        const s = worldToScreen(p);
                        return `${s.x},${s.y}`;
                      })
                      .join(' ');
                    const centerScr = worldToScreen(uRoom.centroid);
                    return (
                      <g key={`underlay_${uRoom.room.id}`}>
                        <polygon
                          points={innerPts}
                          fill={uRoom.isStairwell ? '#CBD5E1' : '#E2E8F0'}
                        />
                        {uRoom.frames.map((f, wIdx) => {
                          const iA = worldToScreen(f.innerA);
                          const iB = worldToScreen(f.innerB);
                          const oB = worldToScreen(f.outerB);
                          const oA = worldToScreen(f.outerA);
                          return (
                            <polygon
                              key={`ulw_${uRoom.room.id}_${wIdx}`}
                              points={`${iA.x},${iA.y} ${iB.x},${iB.y} ${oB.x},${oB.y} ${oA.x},${oA.y}`}
                              fill="#94A3B8"
                              stroke="#64748B"
                              strokeWidth={1}
                              strokeDasharray="3 2"
                            />
                          );
                        })}
                        {renderWorldRoomOpenings(uRoom, true)}
                        <text
                          x={centerScr.x}
                          y={centerScr.y}
                          textAnchor="middle"
                          dominantBaseline="central"
                          fontSize="11"
                          fontWeight="600"
                          fill="#475569"
                        >
                          {uRoom.room.name}
                          {uRoom.isStairwell ? ' (Scale)' : ''}
                        </text>
                      </g>
                    );
                  })}
                </g>
              )}

              {/* ACTIVE FLOOR PLACED ROOMS */}
              {placedRoomsWorld.map((wRoom) => {
                const isSelected =
                  !isWholeFloorMode && selectedRoomId === wRoom.room.id;
                const innerPolyPoints = wRoom.innerVerts
                  .map((p) => {
                    const s = worldToScreen(p);
                    return `${s.x},${s.y}`;
                  })
                  .join(' ');
                const centerScr = worldToScreen(wRoom.centroid);

                return (
                  <g
                    key={wRoom.room.id}
                    className={
                      isClosed
                        ? 'cursor-pointer'
                        : isWholeFloorMode
                          ? 'cursor-move'
                          : 'cursor-move'
                    }
                    onPointerDown={(e) => {
                      e.stopPropagation();
                      const svgPt = clientToSvgPx(e.clientX, e.clientY);
                      if (!svgPt) return;
                      const worldPt = screenToWorld(svgPt.x, svgPt.y);

                      if (isWholeFloorMode) {
                        if (isClosed) return;
                        const initPlacements: Record<string, RoomPlanPlacement> = {};
                        for (const pw of placedRoomsWorld) {
                          initPlacements[pw.room.id] = { ...pw.placement };
                        }
                        setDragSession({
                          mode: 'MOVE_WHOLE_FLOOR',
                          pointerId: e.pointerId,
                          startWorldX: worldPt.x,
                          startWorldY: worldPt.y,
                          initPlacements,
                        });
                        return;
                      }

                      setSelectedRoomId(wRoom.room.id);
                      if (isClosed) return;
                      setDragSession({
                        mode: 'MOVE_ROOM',
                        roomId: wRoom.room.id,
                        pointerId: e.pointerId,
                        offsetWorldX: worldPt.x - wRoom.placement.xM,
                        offsetWorldY: worldPt.y - wRoom.placement.yM,
                      });
                    }}
                  >
                    <polygon
                      points={innerPolyPoints}
                      className={
                        isWholeFloorMode
                          ? 'fill-red-50/70 dark:fill-red-950/25'
                          : isSelected
                            ? 'fill-sky-50/90 dark:fill-sky-950/35'
                            : wRoom.isStairwell
                              ? 'fill-amber-50/85 dark:fill-amber-950/25'
                              : 'fill-white/90 dark:fill-[#1F1B18]/95'
                      }
                    />

                    {wRoom.frames.map((f, wIdx) => {
                      const iA = worldToScreen(f.innerA);
                      const iB = worldToScreen(f.innerB);
                      const oB = worldToScreen(f.outerB);
                      const oA = worldToScreen(f.outerA);
                      return (
                        <polygon
                          key={`${wRoom.room.id}_w_${wIdx}`}
                          points={`${iA.x},${iA.y} ${iB.x},${iB.y} ${oB.x},${oB.y} ${oA.x},${oA.y}`}
                          className={
                            isWholeFloorMode
                              ? 'fill-red-200/75 dark:fill-red-900/50'
                              : isSelected
                                ? 'fill-stone-400/75 dark:fill-stone-600/80'
                                : 'fill-stone-300/80 dark:fill-stone-700/80'
                          }
                          stroke={
                            isWholeFloorMode || isSelected ? '#E30613' : '#44403C'
                          }
                          strokeWidth={isWholeFloorMode || isSelected ? 1.8 : 1.1}
                        />
                      );
                    })}

                    {(isSelected || isWholeFloorMode) &&
                      wRoom.outerCorners.map((c, cIdx) => {
                        const cs = worldToScreen(c);
                        return (
                          <circle
                            key={`oc_${cIdx}`}
                            cx={cs.x}
                            cy={cs.y}
                            r={3.2}
                            fill={wRoom.isStairwell ? '#F59E0B' : '#0284C7'}
                          />
                        );
                      })}

                    {renderWorldRoomOpenings(wRoom, false)}

                    <g className="pointer-events-none">
                      <text
                        x={centerScr.x}
                        y={centerScr.y - 7}
                        textAnchor="middle"
                        fontSize="12"
                        fontWeight="700"
                        className="fill-slate-900 dark:fill-stone-100"
                      >
                        {wRoom.room.name}
                        {wRoom.isStairwell ? ' [Scale]' : ''}
                      </text>
                      <text
                        x={centerScr.x}
                        y={centerScr.y + 9}
                        textAnchor="middle"
                        fontSize="11"
                        fontWeight="600"
                        fontFamily="monospace"
                        className="fill-slate-500 dark:fill-stone-400"
                      >
                        {wRoom.solved.areaSqm.toFixed(2)} m²
                      </text>
                    </g>
                  </g>
                );
              })}

              {/* Visual Rotation Handle for SINGLE Selected Room */}
              {!isWholeFloorMode &&
                selectedWorldRoom &&
                !isClosed &&
                (() => {
                  let topY = Infinity;
                  for (const c of selectedWorldRoom.outerCorners) {
                    const s = worldToScreen(c);
                    if (s.y < topY) topY = s.y;
                  }
                  const cScr = worldToScreen(selectedWorldRoom.centroid);
                  const handleY = Math.min(cScr.y - 44, topY - 28);
                  const handleX = cScr.x;

                  return (
                    <g>
                      <line
                        x1={cScr.x}
                        y1={cScr.y}
                        x2={handleX}
                        y2={handleY}
                        stroke="#E30613"
                        strokeWidth={1.6}
                        strokeDasharray="4 3"
                      />
                      <circle
                        cx={handleX}
                        cy={handleY}
                        r={20}
                        fill="transparent"
                        className="cursor-grab active:cursor-grabbing"
                        onPointerDown={(e) => {
                          e.stopPropagation();
                          const svgPt = clientToSvgPx(e.clientX, e.clientY);
                          if (!svgPt) return;
                          const worldPt = screenToWorld(svgPt.x, svgPt.y);
                          const startPointerAngleDeg =
                            (Math.atan2(
                              worldPt.y - selectedWorldRoom.centroid.y,
                              worldPt.x - selectedWorldRoom.centroid.x,
                            ) *
                              180) /
                            Math.PI;
                          setDragSession({
                            mode: 'ROTATE_ROOM',
                            roomId: selectedWorldRoom.room.id,
                            pointerId: e.pointerId,
                            centroid: selectedWorldRoom.centroid,
                            startPointerAngleDeg,
                            initRotationDeg:
                              selectedWorldRoom.placement.rotationDeg,
                          });
                        }}
                      />
                      <circle
                        cx={handleX}
                        cy={handleY}
                        r={11}
                        fill="#E30613"
                        stroke="#FFFFFF"
                        strokeWidth={2}
                        className="pointer-events-none"
                      />
                      <g
                        transform={`translate(${handleX - 6}, ${handleY - 6})`}
                        className="pointer-events-none"
                      >
                        <RotateCw width={12} height={12} color="#FFFFFF" />
                      </g>
                    </g>
                  );
                })()}

              {/* Visual Rotation Handle for WHOLE FLOOR Mode */}
              {isWholeFloorMode &&
                wholeFloorPivot &&
                placedRoomsWorld.length > 0 &&
                !isClosed &&
                (() => {
                  let minTopY = Infinity;
                  for (const w of placedRoomsWorld) {
                    for (const c of w.outerCorners) {
                      const s = worldToScreen(c);
                      if (s.y < minTopY) minTopY = s.y;
                    }
                  }
                  const pScr = worldToScreen(wholeFloorPivot);
                  const handleY = Math.min(pScr.y - 52, minTopY - 30);
                  const handleX = pScr.x;

                  return (
                    <g>
                      <circle
                        cx={pScr.x}
                        cy={pScr.y}
                        r={6}
                        fill="#E30613"
                        stroke="#FFFFFF"
                        strokeWidth={2}
                        className="pointer-events-none"
                      />
                      <line
                        x1={pScr.x}
                        y1={pScr.y}
                        x2={handleX}
                        y2={handleY}
                        stroke="#E30613"
                        strokeWidth={2}
                        strokeDasharray="4 3"
                      />
                      <circle
                        cx={handleX}
                        cy={handleY}
                        r={22}
                        fill="transparent"
                        className="cursor-grab active:cursor-grabbing"
                        onPointerDown={(e) => {
                          e.stopPropagation();
                          const svgPt = clientToSvgPx(e.clientX, e.clientY);
                          if (!svgPt) return;
                          const worldPt = screenToWorld(svgPt.x, svgPt.y);
                          const startPointerAngleDeg =
                            (Math.atan2(
                              worldPt.y - wholeFloorPivot.y,
                              worldPt.x - wholeFloorPivot.x,
                            ) *
                              180) /
                            Math.PI;
                          const initPlacements: Record<string, RoomPlanPlacement> = {};
                          for (const pw of placedRoomsWorld) {
                            initPlacements[pw.room.id] = { ...pw.placement };
                          }
                          setDragSession({
                            mode: 'ROTATE_WHOLE_FLOOR',
                            pointerId: e.pointerId,
                            pivot: wholeFloorPivot,
                            startPointerAngleDeg,
                            initPlacements,
                          });
                        }}
                      />
                      <circle
                        cx={handleX}
                        cy={handleY}
                        r={13}
                        fill="#E30613"
                        stroke="#FFFFFF"
                        strokeWidth={2}
                        className="pointer-events-none"
                      />
                      <g
                        transform={`translate(${handleX - 7}, ${handleY - 7})`}
                        className="pointer-events-none"
                      >
                        <RotateCw width={14} height={14} color="#FFFFFF" />
                      </g>
                    </g>
                  );
                })()}

              {/* Collinear External Wall Dashed Guidelines */}
              {snapOverlay.guides.map((g, idx) => {
                const aScr = worldToScreen(g.a);
                const bScr = worldToScreen(g.b);
                return (
                  <line
                    key={`guide_${idx}`}
                    x1={aScr.x}
                    y1={aScr.y}
                    x2={bScr.x}
                    y2={bScr.y}
                    stroke="#0284C7"
                    strokeWidth={1.8}
                    strokeDasharray="6 4"
                    className="pointer-events-none"
                  />
                );
              })}

              {/* Magnetic Snap Contact Point Highlight */}
              {snapOverlay.contactPoint &&
                (() => {
                  const pt = worldToScreen(snapOverlay.contactPoint);
                  const isDoorOrStair =
                    snapOverlay.kind === 'DOOR_TO_DOOR' ||
                    snapOverlay.kind === 'STAIRWELL';
                  return (
                    <g className="pointer-events-none">
                      <circle
                        cx={pt.x}
                        cy={pt.y}
                        r={15}
                        fill={
                          isDoorOrStair
                            ? 'rgba(16, 185, 129, 0.24)'
                            : 'rgba(245, 158, 11, 0.24)'
                        }
                        stroke={isDoorOrStair ? '#10B981' : '#F59E0B'}
                        strokeWidth={2}
                      />
                      <circle
                        cx={pt.x}
                        cy={pt.y}
                        r={5}
                        fill={isDoorOrStair ? '#10B981' : '#F59E0B'}
                      />
                    </g>
                  );
                })()}
            </svg>

            {/* Empty state prompt when no rooms are placed on canvas */}
            {placedRoomsWorld.length === 0 && (
              <div className="pointer-events-none absolute inset-0 flex flex-col items-center justify-center p-6 text-center">
                <div className="max-w-xs bg-white/90 dark:bg-stone-900/90 border border-slate-200 dark:border-stone-700 rounded-2xl p-4 shadow-sm">
                  <Plus className="w-6 h-6 text-[#E30613] mx-auto mb-1.5" />
                  <p className="text-xs font-bold text-slate-900 dark:text-white">
                    Assembla i vani di {activeFloor.name}
                  </p>
                  <p className="text-[11px] text-slate-500 dark:text-stone-400 mt-1">
                    Clicca o trascina i vani dall&apos;elenco per posizionarli sul foglio e allinearli con la calamita.
                  </p>
                </div>
              </div>
            )}

            {/* Underlay indicator chip when tracing paper mode is ON */}
            {showUnderlay && underlayFloor && !snapOverlay.label && (
              <div className="pointer-events-none absolute top-3 left-3 px-2.5 py-1 rounded-lg bg-white/90 dark:bg-stone-900/90 border border-slate-200 dark:border-stone-700 text-[11px] font-semibold text-slate-600 dark:text-stone-300 shadow-xs">
                Carta lucido: {underlayFloor.name} (bloccato in sfondo)
              </div>
            )}

            {/* Live Snap Feedback Badge */}
            {snapOverlay.label && (
              <div className="pointer-events-none absolute top-3 left-1/2 -translate-x-1/2 px-3 py-1.5 rounded-xl bg-slate-900/90 dark:bg-white/95 text-white dark:text-slate-900 text-xs font-bold shadow-md flex items-center gap-1.5 whitespace-nowrap">
                <Magnet className="w-3.5 h-3.5 text-emerald-400 dark:text-emerald-600" />
                <span>{snapOverlay.label}</span>
              </div>
            )}

            {/* Floating Control Bar: WHOLE FLOOR MODE */}
            {isWholeFloorMode && placedRoomsWorld.length > 0 && (
              <div
                onPointerDown={(e) => e.stopPropagation()}
                className="absolute bottom-3 left-3 right-3 sm:left-1/2 sm:right-auto sm:-translate-x-1/2 bg-white/95 dark:bg-[#1C1917]/95 backdrop-blur-sm border-2 border-[#E30613] rounded-2xl px-3 py-2 shadow-lg flex flex-wrap items-center justify-between sm:justify-center gap-2"
              >
                <div className="flex items-center gap-1.5 pr-2 border-r border-slate-200 dark:border-stone-700">
                  <Move className="w-3.5 h-3.5 text-[#E30613]" />
                  <span className="text-xs font-bold text-slate-900 dark:text-white whitespace-nowrap">
                    Intero piano ({activeFloor.name})
                  </span>
                </div>

                <div className="flex items-center gap-1">
                  <button
                    type="button"
                    disabled={isClosed}
                    onClick={() => handleQuickRotateWholeFloor(-90)}
                    className="min-h-[34px] px-2 rounded-lg bg-slate-100 dark:bg-stone-800 hover:bg-slate-200 dark:hover:bg-stone-700 text-xs font-bold flex items-center gap-0.5 whitespace-nowrap"
                  >
                    <RotateCcw className="w-3 h-3" />
                    -90°
                  </button>
                  <button
                    type="button"
                    disabled={isClosed}
                    onClick={() => handleQuickRotateWholeFloor(-1)}
                    className="min-h-[34px] px-2 rounded-lg bg-slate-100 dark:bg-stone-800 hover:bg-slate-200 dark:hover:bg-stone-700 text-xs font-bold whitespace-nowrap"
                  >
                    -1°
                  </button>
                  <span className="px-2 text-xs font-mono font-bold tabular-nums text-slate-900 dark:text-white">
                    {wholeFloorDeltaDeg.toFixed(0)}°
                  </span>
                  <button
                    type="button"
                    disabled={isClosed}
                    onClick={() => handleQuickRotateWholeFloor(1)}
                    className="min-h-[34px] px-2 rounded-lg bg-slate-100 dark:bg-stone-800 hover:bg-slate-200 dark:hover:bg-stone-700 text-xs font-bold whitespace-nowrap"
                  >
                    +1°
                  </button>
                  <button
                    type="button"
                    disabled={isClosed}
                    onClick={() => handleQuickRotateWholeFloor(90)}
                    className="min-h-[34px] px-2 rounded-lg bg-slate-100 dark:bg-stone-800 hover:bg-slate-200 dark:hover:bg-stone-700 text-xs font-bold flex items-center gap-0.5 whitespace-nowrap"
                  >
                    +90°
                    <RotateCw className="w-3 h-3" />
                  </button>
                </div>

                <button
                  type="button"
                  onClick={() => setIsWholeFloorMode(false)}
                  className="min-h-[34px] px-3 rounded-lg bg-[#E30613] text-white text-xs font-bold whitespace-nowrap"
                >
                  Fine
                </button>
              </div>
            )}

            {/* Floating Control Bar: SINGLE SELECTED ROOM */}
            {!isWholeFloorMode && selectedWorldRoom && (
              <div
                onPointerDown={(e) => e.stopPropagation()}
                className="absolute bottom-3 left-3 right-3 sm:left-1/2 sm:right-auto sm:-translate-x-1/2 bg-white/95 dark:bg-[#1C1917]/95 backdrop-blur-sm border border-slate-200 dark:border-stone-700 rounded-2xl px-3 py-2 shadow-lg flex flex-wrap items-center justify-between sm:justify-center gap-2"
              >
                <div className="flex items-center gap-1.5 pr-2 border-r border-slate-200 dark:border-stone-700">
                  <Move className="w-3.5 h-3.5 text-[#E30613]" />
                  <span className="text-xs font-bold text-slate-900 dark:text-white max-w-[110px] truncate">
                    {selectedWorldRoom.room.name}
                  </span>
                </div>

                <div className="flex items-center gap-1">
                  <button
                    type="button"
                    disabled={isClosed}
                    onClick={() => handleQuickRotateSelected(-90)}
                    className="min-h-[34px] px-2 rounded-lg bg-slate-100 dark:bg-stone-800 hover:bg-slate-200 dark:hover:bg-stone-700 text-xs font-bold flex items-center gap-0.5 whitespace-nowrap"
                  >
                    <RotateCcw className="w-3 h-3" />
                    -90°
                  </button>
                  <button
                    type="button"
                    disabled={isClosed}
                    onClick={() => handleQuickRotateSelected(-1)}
                    className="min-h-[34px] px-2 rounded-lg bg-slate-100 dark:bg-stone-800 hover:bg-slate-200 dark:hover:bg-stone-700 text-xs font-bold whitespace-nowrap"
                  >
                    -1°
                  </button>
                  <span className="px-2 text-xs font-mono font-bold tabular-nums text-slate-900 dark:text-white flex items-center gap-1">
                    <Compass className="w-3 h-3 text-slate-400" />
                    {selectedWorldRoom.placement.rotationDeg.toFixed(0)}°
                  </span>
                  <button
                    type="button"
                    disabled={isClosed}
                    onClick={() => handleQuickRotateSelected(1)}
                    className="min-h-[34px] px-2 rounded-lg bg-slate-100 dark:bg-stone-800 hover:bg-slate-200 dark:hover:bg-stone-700 text-xs font-bold whitespace-nowrap"
                  >
                    +1°
                  </button>
                  <button
                    type="button"
                    disabled={isClosed}
                    onClick={() => handleQuickRotateSelected(90)}
                    className="min-h-[34px] px-2 rounded-lg bg-slate-100 dark:bg-stone-800 hover:bg-slate-200 dark:hover:bg-stone-700 text-xs font-bold flex items-center gap-0.5 whitespace-nowrap"
                  >
                    +90°
                    <RotateCw className="w-3 h-3" />
                  </button>
                </div>

                {!isClosed && (
                  <button
                    type="button"
                    aria-pressed={selectedWorldRoom.isStairwell}
                    onClick={() =>
                      handleToggleRoomStairwell(selectedWorldRoom.room.id)
                    }
                    className={`min-h-[34px] px-2.5 rounded-lg border text-xs font-semibold whitespace-nowrap ${
                      selectedWorldRoom.isStairwell
                        ? 'bg-amber-500 border-amber-600 text-white'
                        : 'bg-slate-50 dark:bg-stone-800 border-slate-200 dark:border-stone-700 text-slate-700 dark:text-stone-300'
                    }`}
                    title="Segna questo vano come Vano scale per l'allineamento verticale tra piani"
                  >
                    Vano scale
                  </button>
                )}

                {!isClosed && (
                  <button
                    type="button"
                    onClick={() =>
                      handleRemoveRoomFromPlan(selectedWorldRoom.room.id)
                    }
                    className="min-h-[34px] px-2.5 rounded-lg border border-red-200 dark:border-red-900/60 bg-red-50 dark:bg-red-950/30 text-red-700 dark:text-red-300 text-xs font-semibold flex items-center gap-1 whitespace-nowrap"
                    title="Togli vano dalla planimetria del piano (i dati restano salvati)"
                  >
                    <EyeOff className="w-3.5 h-3.5" />
                    <span className="hidden sm:inline">Togli</span>
                  </button>
                )}
              </div>
            )}
          </div>
        </div>
      </div>

      {/* MODAL: AGGIUNGI PIANO */}
      {showFloorModal && (
        <div className="fixed inset-0 z-50 bg-black/60 backdrop-blur-sm flex items-center justify-center p-4">
          <div className="bg-white dark:bg-slate-900 border border-slate-200 dark:border-slate-800 rounded-2xl max-w-sm w-full p-4 shadow-xl flex flex-col gap-3">
            <h3 className="text-sm font-bold text-slate-900 dark:text-white">
              Aggiungi nuovo piano
            </h3>
            <input
              type="text"
              autoFocus
              value={newFloorName}
              onChange={(e) => setNewFloorName(e.target.value)}
              onKeyDown={(e) => e.key === 'Enter' && handleCreateFloor()}
              placeholder="es. Piano Primo, Piano Secondo"
              className="w-full text-sm px-3 py-2 bg-slate-100 dark:bg-slate-800 border border-slate-200 dark:border-slate-700 rounded-lg text-slate-900 dark:text-white focus:outline-none"
            />
            <div className="flex items-center justify-end gap-2 pt-1">
              <button
                type="button"
                onClick={() => setShowFloorModal(false)}
                className="px-3 py-1.5 text-xs text-slate-600 dark:text-slate-400 hover:bg-slate-100 dark:hover:bg-slate-800 rounded-lg"
              >
                Annulla
              </button>
              <button
                type="button"
                onClick={handleCreateFloor}
                className="px-3 py-1.5 text-xs font-semibold bg-[#E30613] text-white rounded-lg hover:bg-red-700 shadow-sm"
              >
                Crea Piano
              </button>
            </div>
          </div>
        </div>
      )}

      {/* MODAL: RINOMINA PIANO */}
      {showRenameFloorModal && (
        <div className="fixed inset-0 z-50 bg-black/60 backdrop-blur-sm flex items-center justify-center p-4">
          <div className="bg-white dark:bg-slate-900 border border-slate-200 dark:border-slate-800 rounded-2xl max-w-sm w-full p-4 shadow-xl flex flex-col gap-3">
            <h3 className="text-sm font-bold text-slate-900 dark:text-white">
              Rinomina piano
            </h3>
            <input
              type="text"
              autoFocus
              value={renameFloorInput}
              onChange={(e) => setRenameFloorInput(e.target.value)}
              onKeyDown={(e) => e.key === 'Enter' && handleRenameFloor()}
              placeholder="es. Piano Terra, Piano Primo"
              className="w-full text-sm px-3 py-2 bg-slate-100 dark:bg-slate-800 border border-slate-200 dark:border-slate-700 rounded-lg text-slate-900 dark:text-white focus:outline-none"
            />
            <div className="flex items-center justify-end gap-2 pt-1">
              <button
                type="button"
                onClick={() => setShowRenameFloorModal(false)}
                className="px-3 py-1.5 text-xs text-slate-600 dark:text-slate-400 hover:bg-slate-100 dark:hover:bg-slate-800 rounded-lg"
              >
                Annulla
              </button>
              <button
                type="button"
                onClick={handleRenameFloor}
                className="px-3 py-1.5 text-xs font-semibold bg-slate-900 dark:bg-white text-white dark:text-slate-900 rounded-lg shadow-sm"
              >
                Salva nome
              </button>
            </div>
          </div>
        </div>
      )}
    </div>
  );
}
