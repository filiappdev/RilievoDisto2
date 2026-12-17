import React, { useEffect, useMemo, useRef, useState } from 'react';
import {
  ArrowLeftRight,
  Check,
  DoorOpen,
  FlipVertical2,
  Maximize2,
  Ruler,
  ScanText,
  SquareSplitHorizontal,
  Trash2,
  X,
  ZoomIn,
  ZoomOut,
} from 'lucide-react';
import {
  applyDimensionQuoteEdit,
  computeOutwardEdgeFrames,
  computeWallDimensionSpans,
  DEFAULT_WALL_THICKNESS_M,
  makeInternalId,
  OutwardWallFrame,
  parseNumericMeasureM,
  Point2D,
  projectPointOntoSegment,
  SolvedRoomPolygon,
  sortWallOpenings,
  WallDimensionSpan,
} from '../services/internalGeometry';
import {
  InternalRoom,
  InternalSurveyData,
  InternalWall,
  OpeningHingeSide,
  OpeningSwingSide,
  WallOpening,
} from '../types/survey';

interface ScaledPlanEditorModalProps {
  room: InternalRoom;
  floorName: string;
  solved: SolvedRoomPolygon;
  isClosed: boolean;
  isOcrRunning: boolean;
  onUpdateInternalData: (
    updater: (prev: InternalSurveyData) => InternalSurveyData,
  ) => void;
  onRequestDistoOcr: (
    callback: (measure: string, imgPath: string | null) => void,
  ) => void;
  onClose: () => void;
}

type DragSession =
  | {
      mode: 'NEW';
      kind: 'PORTA' | 'FINESTRA';
      pointerId: number;
      clientX: number;
      clientY: number;
    }
  | {
      mode: 'MOVE';
      opening: WallOpening;
      originWallId: string;
      pointerId: number;
      startClientX: number;
      startClientY: number;
      clientX: number;
      clientY: number;
      hasMoved: boolean;
    }
  | {
      mode: 'PAN';
      pointerId: number;
      startClientX: number;
      startClientY: number;
      initPanX: number;
      initPanY: number;
    };

interface SnapCandidate {
  wallIndex: number;
  wall: InternalWall;
  frame: OutwardWallFrame;
  offsetM: number;
  widthM: number;
  distPx: number;
  snapPointWorld: Point2D;
}

const SNAP_RADIUS_PX = 40;
const WALL_THICKNESS_PRESETS = ['0.10', '0.15', '0.30', '0.40', '0.50'];

function nextOpeningLabel(
  room: InternalRoom,
  kind: 'PORTA' | 'FINESTRA',
): string {
  const prefix = kind === 'PORTA' ? 'P' : 'F';
  let count = 0;
  for (const w of room.walls) {
    for (const op of w.openings ?? []) {
      if (op.kind === kind) count += 1;
    }
  }
  return `${prefix}${count + 1}`;
}

export function ScaledPlanEditorModal({
  room,
  floorName,
  solved,
  isClosed,
  isOcrRunning,
  onUpdateInternalData,
  onRequestDistoOcr,
  onClose,
}: ScaledPlanEditorModalProps) {
  const svgRef = useRef<SVGSVGElement>(null);
  const canvasHostRef = useRef<HTMLDivElement>(null);
  const [svgSize, setSvgSize] = useState<{ width: number; height: number }>({
    width: 800,
    height: 540,
  });

  // Camera state
  const [zoom, setZoom] = useState(1);
  const [pan, setPan] = useState<{ x: number; y: number }>({ x: 0, y: 0 });

  // Active editor panels
  const [selectedWallId, setSelectedWallId] = useState<string | null>(null);
  const [thicknessInput, setThicknessInput] = useState<string>(DEFAULT_WALL_THICKNESS_M);

  const [selectedOpeningRef, setSelectedOpeningRef] = useState<{
    wallId: string;
    openingId: string;
  } | null>(null);
  const [opWidthInput, setOpWidthInput] = useState('');
  const [opHeightInput, setOpHeightInput] = useState('');
  const [opSillInput, setOpSillInput] = useState('');

  const [selectedQuoteRef, setSelectedQuoteRef] = useState<{
    wallId: string;
    span: WallDimensionSpan;
  } | null>(null);
  const [quoteInput, setQuoteInput] = useState('');

  // Drag & Drop state
  const [dragSession, setDragSession] = useState<DragSession | null>(null);
  const dragSessionRef = useRef<DragSession | null>(null);
  dragSessionRef.current = dragSession;

  // Initialize default thickness '0.30' m on any wall missing it when opening editor
  useEffect(() => {
    if (isClosed) return;
    const needsDefault = room.walls.some((w) => !w.thicknessM?.trim());
    if (!needsDefault) return;
    onUpdateInternalData((prev) => ({
      ...prev,
      rooms: prev.rooms.map((r) => {
        if (r.id !== room.id) return r;
        return {
          ...r,
          walls: r.walls.map((w) =>
            w.thicknessM?.trim()
              ? w
              : { ...w, thicknessM: DEFAULT_WALL_THICKNESS_M },
          ),
        };
      }),
    }));
  }, [room.id, room.walls, isClosed, onUpdateInternalData]);

  // Observe canvas size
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

  // Smart defaults (inherited across openings in the room)
  const smartDefaults = useMemo(() => {
    let firstWindow: WallOpening | null = null;
    let firstDoor: WallOpening | null = null;
    for (const w of room.walls) {
      for (const op of w.openings ?? []) {
        if (op.kind === 'FINESTRA' && !firstWindow) firstWindow = op;
        if (op.kind === 'PORTA' && !firstDoor) firstDoor = op;
      }
    }
    return {
      windowWidthM:
        room.lastWindowWidthM || firstWindow?.widthM || '1.20',
      windowHeightM:
        room.lastWindowHeightM || firstWindow?.heightM || '1.40',
      windowSillHeightM:
        room.lastWindowSillHeightM || firstWindow?.sillHeightM || '1.00',
      doorWidthM: room.lastDoorWidthM || firstDoor?.widthM || '0.80',
      doorHeightM: room.lastDoorHeightM || firstDoor?.heightM || '2.10',
      doorSillHeightM: '0.00',
    };
  }, [room]);

  // Compute metric frames with outward wall thickness
  const wallThicknessesM = useMemo(
    () =>
      room.walls.map(
        (w) => parseNumericMeasureM(w.thicknessM) ?? Number(DEFAULT_WALL_THICKNESS_M),
      ),
    [room.walls],
  );

  const wallFrames = useMemo(
    () => computeOutwardEdgeFrames(solved.vertices, wallThicknessesM),
    [solved.vertices, wallThicknessesM],
  );

  // World bounding box including wall thickness + dimension lines
  const viewportTransform = useMemo(() => {
    const pts: Point2D[] = [];
    for (const f of wallFrames) {
      pts.push(f.innerA, f.innerB, f.outerA, f.outerB);
    }
    if (pts.length === 0) {
      return {
        midX: 2,
        midY: 2,
        viewScale: 80,
      };
    }
    let minX = Infinity;
    let maxX = -Infinity;
    let minY = Infinity;
    let maxY = -Infinity;
    for (const p of pts) {
      if (p.x < minX) minX = p.x;
      if (p.x > maxX) maxX = p.x;
      if (p.y < minY) minY = p.y;
      if (p.y > maxY) maxY = p.y;
    }
    const worldMidX = (minX + maxX) / 2;
    const worldMidY = (minY + maxY) / 2;
    // Extra 1.4m margin around room for outward dimension chains & door swings
    const spanX = Math.max(1.2, maxX - minX + 1.5);
    const spanY = Math.max(1.2, maxY - minY + 1.5);
    const padX = svgSize.width < 520 ? 34 : 72;
    const padY = svgSize.width < 520 ? 44 : 68;
    const baseFitScale = Math.min(
      Math.max(20, svgSize.width - padX * 2) / spanX,
      Math.max(20, svgSize.height - padY * 2) / spanY,
    );
    return {
      midX: worldMidX,
      midY: worldMidY,
      viewScale: baseFitScale * zoom,
    };
  }, [wallFrames, svgSize.width, svgSize.height, zoom]);

  const { midX, midY, viewScale } = viewportTransform;

  const worldToScreen = (p: Point2D): Point2D => ({
    x: svgSize.width / 2 + pan.x + (p.x - midX) * viewScale,
    y: svgSize.height / 2 + pan.y + (p.y - midY) * viewScale,
  });

  const screenToWorld = (sx: number, sy: number): Point2D => ({
    x: midX + (sx - svgSize.width / 2 - pan.x) / viewScale,
    y: midY + (sy - svgSize.height / 2 - pan.y) / viewScale,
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

  // Compute nearest magnetic snap wall candidate during drag
  const findSnapCandidate = (
    clientX: number,
    clientY: number,
    kind: 'PORTA' | 'FINESTRA',
    widthOverrideM?: number,
    excludeOpeningId?: string,
  ): SnapCandidate | null => {
    const svgPt = clientToSvgPx(clientX, clientY);
    if (!svgPt) return null;
    // Only snap when pointer is inside the canvas area
    if (
      svgPt.x < 0 ||
      svgPt.y < 0 ||
      svgPt.x > svgSize.width ||
      svgPt.y > svgSize.height
    ) {
      return null;
    }

    const worldPt = screenToWorld(svgPt.x, svgPt.y);
    const desiredW =
      widthOverrideM ??
      (parseNumericMeasureM(
        kind === 'PORTA' ? smartDefaults.doorWidthM : smartDefaults.windowWidthM,
      ) ??
        (kind === 'PORTA' ? 0.8 : 1.2));

    let best: SnapCandidate | null = null;

    for (let i = 0; i < wallFrames.length; i++) {
      const f = wallFrames[i];
      const wall = room.walls[i];
      if (!wall || f.lengthM < 0.25) continue;

      // Project onto the mid-axis of the wall band so both inner and outer lines snap naturally
      const midA = {
        x: f.innerA.x + f.outX * (f.thicknessM * 0.5),
        y: f.innerA.y + f.outY * (f.thicknessM * 0.5),
      };
      const midB = {
        x: f.innerB.x + f.outX * (f.thicknessM * 0.5),
        y: f.innerB.y + f.outY * (f.thicknessM * 0.5),
      };
      const proj = projectPointOntoSegment(worldPt, midA, midB);
      const distPx = proj.dist * viewScale;
      const bandTolerancePx = SNAP_RADIUS_PX + (f.thicknessM * viewScale) * 0.55;

      if (distPx <= bandTolerancePx) {
        const clampedW = Math.min(desiredW, Math.max(0.3, f.lengthM - 0.04));
        let startM = proj.distFromStartM - clampedW / 2;
        startM = Math.max(0, Math.min(f.lengthM - clampedW, startM));

        // Gently avoid colliding with other openings if space allows
        const others = sortWallOpenings(
          (wall.openings ?? []).filter((o) => o.id !== excludeOpeningId),
        );
        for (const other of others) {
          const ow = parseNumericMeasureM(other.widthM) ?? 0.8;
          const oStart = other.offsetM;
          const oEnd = oStart + ow;
          if (startM < oEnd && startM + clampedW > oStart) {
            const pushLeft = oStart - clampedW - 0.02;
            const pushRight = oEnd + 0.02;
            const leftValid = pushLeft >= 0;
            const rightValid = pushRight + clampedW <= f.lengthM;
            if (leftValid && rightValid) {
              startM =
                Math.abs(startM - pushLeft) <= Math.abs(startM - pushRight)
                  ? pushLeft
                  : pushRight;
            } else if (leftValid) {
              startM = pushLeft;
            } else if (rightValid) {
              startM = pushRight;
            }
          }
        }
        startM = Math.round(Math.max(0, Math.min(f.lengthM - clampedW, startM)) * 1000) / 1000;

        if (!best || distPx < best.distPx) {
          best = {
            wallIndex: i,
            wall,
            frame: f,
            offsetM: startM,
            widthM: clampedW,
            distPx,
            snapPointWorld: {
              x: f.innerA.x + f.ux * (startM + clampedW / 2),
              y: f.innerA.y + f.uy * (startM + clampedW / 2),
            },
          };
        }
      }
    }

    return best;
  };

  const activeSnapCandidate = useMemo(() => {
    if (!dragSession) return null;
    if (dragSession.mode === 'NEW') {
      return findSnapCandidate(
        dragSession.clientX,
        dragSession.clientY,
        dragSession.kind,
      );
    }
    if (dragSession.mode === 'MOVE' && dragSession.hasMoved) {
      const wNum = parseNumericMeasureM(dragSession.opening.widthM) ?? 0.8;
      return findSnapCandidate(
        dragSession.clientX,
        dragSession.clientY,
        dragSession.opening.kind,
        wNum,
        dragSession.opening.id,
      );
    }
    return null;
    // eslint-disable-next-line react-hooks/exhaustive-deps
  }, [dragSession, wallFrames, viewScale, pan, smartDefaults]);

  // Global window pointer move/up handlers during active drag session
  useEffect(() => {
    if (!dragSession) return;

    const handleMove = (e: PointerEvent) => {
      const cur = dragSessionRef.current;
      if (!cur || e.pointerId !== cur.pointerId) return;

      if (cur.mode === 'NEW') {
        setDragSession({ ...cur, clientX: e.clientX, clientY: e.clientY });
      } else if (cur.mode === 'MOVE') {
        const dist = Math.hypot(
          e.clientX - cur.startClientX,
          e.clientY - cur.startClientY,
        );
        setDragSession({
          ...cur,
          clientX: e.clientX,
          clientY: e.clientY,
          hasMoved: cur.hasMoved || dist > 6,
        });
      } else if (cur.mode === 'PAN') {
        setPan({
          x: cur.initPanX + (e.clientX - cur.startClientX),
          y: cur.initPanY + (e.clientY - cur.startClientY),
        });
      }
    };

    const handleUp = (e: PointerEvent) => {
      const cur = dragSessionRef.current;
      if (!cur || e.pointerId !== cur.pointerId) return;

      if (cur.mode === 'NEW') {
        const snap = findSnapCandidate(e.clientX, e.clientY, cur.kind);
        if (snap && !isClosed) {
          const widthStr =
            cur.kind === 'PORTA'
              ? smartDefaults.doorWidthM
              : smartDefaults.windowWidthM;
          const heightStr =
            cur.kind === 'PORTA'
              ? smartDefaults.doorHeightM
              : smartDefaults.windowHeightM;
          const sillStr =
            cur.kind === 'PORTA' ? '0.00' : smartDefaults.windowSillHeightM;

          const newOpening: WallOpening = {
            id: makeInternalId('op'),
            kind: cur.kind,
            label: nextOpeningLabel(room, cur.kind),
            offsetM: snap.offsetM,
            widthM:
              snap.widthM < (parseNumericMeasureM(widthStr) ?? 0.8)
                ? snap.widthM.toFixed(2)
                : widthStr,
            heightM: heightStr,
            sillHeightM: sillStr,
            hingeSide: cur.kind === 'PORTA' ? 'LEFT' : undefined,
            swingSide: cur.kind === 'PORTA' ? 'INWARD' : undefined,
          };

          onUpdateInternalData((prev) => ({
            ...prev,
            rooms: prev.rooms.map((r) => {
              if (r.id !== room.id) return r;
              return {
                ...r,
                walls: r.walls.map((w) =>
                  w.id === snap.wall.id
                    ? {
                        ...w,
                        openings: sortWallOpenings([
                          ...(w.openings ?? []),
                          newOpening,
                        ]),
                      }
                    : w,
                ),
                lastWindowWidthM:
                  cur.kind === 'FINESTRA'
                    ? r.lastWindowWidthM || newOpening.widthM
                    : r.lastWindowWidthM,
                lastWindowHeightM:
                  cur.kind === 'FINESTRA'
                    ? r.lastWindowHeightM || newOpening.heightM
                    : r.lastWindowHeightM,
                lastWindowSillHeightM:
                  cur.kind === 'FINESTRA'
                    ? r.lastWindowSillHeightM || newOpening.sillHeightM
                    : r.lastWindowSillHeightM,
                lastDoorWidthM:
                  cur.kind === 'PORTA'
                    ? r.lastDoorWidthM || newOpening.widthM
                    : r.lastDoorWidthM,
                lastDoorHeightM:
                  cur.kind === 'PORTA'
                    ? r.lastDoorHeightM || newOpening.heightM
                    : r.lastDoorHeightM,
                updatedAtMillis: Date.now(),
              };
            }),
          }));

          // Open dropdown immediately so user can confirm/tweak dimensions if desired
          openOpeningEditor(snap.wall.id, newOpening);
        }
      } else if (cur.mode === 'MOVE') {
        if (!cur.hasMoved) {
          // Tap -> open opening properties tendina
          openOpeningEditor(cur.originWallId, cur.opening);
        } else if (!isClosed) {
          const wNum = parseNumericMeasureM(cur.opening.widthM) ?? 0.8;
          const snap = findSnapCandidate(
            e.clientX,
            e.clientY,
            cur.opening.kind,
            wNum,
            cur.opening.id,
          );
          if (snap) {
            onUpdateInternalData((prev) => ({
              ...prev,
              rooms: prev.rooms.map((r) => {
                if (r.id !== room.id) return r;
                const movedOp: WallOpening = {
                  ...cur.opening,
                  offsetM: snap.offsetM,
                };
                return {
                  ...r,
                  walls: r.walls.map((w) => {
                    const filtered = (w.openings ?? []).filter(
                      (o) => o.id !== cur.opening.id,
                    );
                    if (w.id === snap.wall.id) {
                      return {
                        ...w,
                        openings: sortWallOpenings([...filtered, movedOp]),
                      };
                    }
                    return { ...w, openings: filtered };
                  }),
                  updatedAtMillis: Date.now(),
                };
              }),
            }));
          }
        }
      }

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
  }, [Boolean(dragSession), room, smartDefaults, viewScale, pan, isClosed]);

  const openWallThicknessEditor = (wall: InternalWall) => {
    setSelectedOpeningRef(null);
    setSelectedQuoteRef(null);
    setSelectedWallId(wall.id);
    setThicknessInput(wall.thicknessM || DEFAULT_WALL_THICKNESS_M);
  };

  const openOpeningEditor = (wallId: string, opening: WallOpening) => {
    setSelectedWallId(null);
    setSelectedQuoteRef(null);
    setSelectedOpeningRef({ wallId, openingId: opening.id });
    setOpWidthInput(opening.widthM);
    setOpHeightInput(opening.heightM);
    setOpSillInput(opening.kind === 'PORTA' ? '0.00' : opening.sillHeightM);
  };

  const openQuoteEditor = (wallId: string, span: WallDimensionSpan) => {
    if (span.kind === 'OPENING_WIDTH') return;
    setSelectedWallId(null);
    setSelectedOpeningRef(null);
    setSelectedQuoteRef({ wallId, span });
    setQuoteInput(span.lengthM.toFixed(3));
  };

  // Resolved selected entities from live room state
  const selectedWall = selectedWallId
    ? room.walls.find((w) => w.id === selectedWallId) || null
    : null;

  const selectedOpeningData = useMemo(() => {
    if (!selectedOpeningRef) return null;
    const w = room.walls.find((x) => x.id === selectedOpeningRef.wallId);
    const op = w?.openings?.find((o) => o.id === selectedOpeningRef.openingId);
    if (!w || !op) return null;
    return { wall: w, opening: op };
  }, [room.walls, selectedOpeningRef]);

  const selectedQuoteData = useMemo(() => {
    if (!selectedQuoteRef) return null;
    const wallIdx = room.walls.findIndex((x) => x.id === selectedQuoteRef.wallId);
    if (wallIdx === -1) return null;
    const wall = room.walls[wallIdx];
    const frame = wallFrames[wallIdx];
    if (!frame) return null;
    return { wall, frame, span: selectedQuoteRef.span };
  }, [room.walls, wallFrames, selectedQuoteRef]);

  // Save wall thickness
  const handleSaveWallThickness = (valRaw?: string) => {
    if (isClosed || !selectedWall) return;
    const parsed = parseNumericMeasureM(valRaw ?? thicknessInput);
    const clamped = parsed !== null ? Math.max(0.05, Math.min(2.0, parsed)) : 0.3;
    const formatted = clamped.toFixed(2);
    setThicknessInput(formatted);
    onUpdateInternalData((prev) => ({
      ...prev,
      rooms: prev.rooms.map((r) => {
        if (r.id !== room.id) return r;
        return {
          ...r,
          walls: r.walls.map((w) =>
            w.id === selectedWall.id ? { ...w, thicknessM: formatted } : w,
          ),
          updatedAtMillis: Date.now(),
        };
      }),
    }));
  };

  // Save opening properties & update Smart Defaults memory
  const handleSaveOpeningProps = (
    overrides?: Partial<Pick<WallOpening, 'hingeSide' | 'swingSide'>>,
  ) => {
    if (isClosed || !selectedOpeningData) return;
    const { wall, opening } = selectedOpeningData;
    const wallIdx = room.walls.findIndex((w) => w.id === wall.id);
    const wallLen = wallFrames[wallIdx]?.lengthM ?? 4;

    const wNum = parseNumericMeasureM(opWidthInput);
    const cleanWidth =
      wNum !== null ? Math.min(wallLen, Math.max(0.25, wNum)).toFixed(2) : opening.widthM;
    const hNum = parseNumericMeasureM(opHeightInput);
    const cleanHeight =
      hNum !== null ? Math.max(0.2, hNum).toFixed(2) : opening.heightM;
    const sillNum = parseNumericMeasureM(opSillInput);
    const cleanSill =
      opening.kind === 'PORTA'
        ? '0.00'
        : opSillInput.trim() === '0' || opSillInput.trim() === '0.00'
          ? '0.00'
          : sillNum !== null
            ? sillNum.toFixed(2)
            : opening.sillHeightM;

    const wFinal = parseNumericMeasureM(cleanWidth) ?? 0.8;
    const maxOffset = Math.max(0, wallLen - wFinal);
    const nextOffset = Math.min(maxOffset, opening.offsetM);

    const updatedOp: WallOpening = {
      ...opening,
      widthM: cleanWidth,
      heightM: cleanHeight,
      sillHeightM: cleanSill,
      offsetM: Math.round(nextOffset * 1000) / 1000,
      hingeSide: overrides?.hingeSide ?? opening.hingeSide ?? 'LEFT',
      swingSide: overrides?.swingSide ?? opening.swingSide ?? 'INWARD',
    };

    onUpdateInternalData((prev) => ({
      ...prev,
      rooms: prev.rooms.map((r) => {
        if (r.id !== room.id) return r;
        return {
          ...r,
          walls: r.walls.map((w) =>
            w.id === wall.id
              ? {
                  ...w,
                  openings: sortWallOpenings(
                    (w.openings ?? []).map((o) =>
                      o.id === opening.id ? updatedOp : o,
                    ),
                  ),
                }
              : w,
          ),
          lastWindowWidthM:
            opening.kind === 'FINESTRA' ? cleanWidth : r.lastWindowWidthM,
          lastWindowHeightM:
            opening.kind === 'FINESTRA' ? cleanHeight : r.lastWindowHeightM,
          lastWindowSillHeightM:
            opening.kind === 'FINESTRA' ? cleanSill : r.lastWindowSillHeightM,
          lastDoorWidthM:
            opening.kind === 'PORTA' ? cleanWidth : r.lastDoorWidthM,
          lastDoorHeightM:
            opening.kind === 'PORTA' ? cleanHeight : r.lastDoorHeightM,
          updatedAtMillis: Date.now(),
        };
      }),
    }));
  };

  const handleDeleteSelectedOpening = () => {
    if (isClosed || !selectedOpeningData) return;
    const { wall, opening } = selectedOpeningData;
    onUpdateInternalData((prev) => ({
      ...prev,
      rooms: prev.rooms.map((r) => {
        if (r.id !== room.id) return r;
        return {
          ...r,
          walls: r.walls.map((w) =>
            w.id === wall.id
              ? {
                  ...w,
                  openings: (w.openings ?? []).filter(
                    (o) => o.id !== opening.id,
                  ),
                }
              : w,
          ),
          updatedAtMillis: Date.now(),
        };
      }),
    }));
    setSelectedOpeningRef(null);
  };

  // Apply clickable dimension quote edit (translates opening keeping width fixed)
  const handleApplyQuoteEdit = (rawMeasure?: string) => {
    if (isClosed || !selectedQuoteData) return;
    const { wall, frame, span } = selectedQuoteData;
    const parsed = Number((rawMeasure ?? quoteInput).trim().replace(',', '.'));
    if (!Number.isFinite(parsed) || parsed < 0) return;

    const updatedOpenings = applyDimensionQuoteEdit(
      frame.lengthM,
      wall.openings ?? [],
      span,
      parsed,
    );

    onUpdateInternalData((prev) => ({
      ...prev,
      rooms: prev.rooms.map((r) => {
        if (r.id !== room.id) return r;
        return {
          ...r,
          walls: r.walls.map((w) =>
            w.id === wall.id ? { ...w, openings: updatedOpenings } : w,
          ),
          updatedAtMillis: Date.now(),
        };
      }),
    }));
    setSelectedQuoteRef(null);
  };

  const handleMeasureQuoteDisto = () => {
    if (isClosed || isOcrRunning || !selectedQuoteData) return;
    onRequestDistoOcr((measure) => {
      setQuoteInput(measure);
      handleApplyQuoteEdit(measure);
    });
  };

  const handleMeasureOpeningFieldDisto = (
    field: 'WIDTH' | 'HEIGHT' | 'SILL',
  ) => {
    if (isClosed || isOcrRunning) return;
    onRequestDistoOcr((measure) => {
      if (field === 'WIDTH') setOpWidthInput(measure);
      if (field === 'HEIGHT') setOpHeightInput(measure);
      if (field === 'SILL') setOpSillInput(measure);
    });
  };

  // Helper to render architectural door or window symbol on a wall frame
  const renderOpeningSymbol = (
    wall: InternalWall,
    frame: OutwardWallFrame,
    op: WallOpening,
    isGhost = false,
  ) => {
    const t = frame.thicknessM;
    const w = Math.min(
      frame.lengthM,
      Math.max(0.2, parseNumericMeasureM(op.widthM) ?? 0.8),
    );
    const start = Math.max(0, Math.min(frame.lengthM - w, op.offsetM));
    const end = start + w;

    const iStartW: Point2D = {
      x: frame.innerA.x + frame.ux * start,
      y: frame.innerA.y + frame.uy * start,
    };
    const iEndW: Point2D = {
      x: frame.innerA.x + frame.ux * end,
      y: frame.innerA.y + frame.uy * end,
    };
    const oStartW: Point2D = {
      x: iStartW.x + frame.outX * t,
      y: iStartW.y + frame.outY * t,
    };
    const oEndW: Point2D = {
      x: iEndW.x + frame.outX * t,
      y: iEndW.y + frame.outY * t,
    };

    const iStart = worldToScreen(iStartW);
    const iEnd = worldToScreen(iEndW);
    const oStart = worldToScreen(oStartW);
    const oEnd = worldToScreen(oEndW);
    const center = worldToScreen({
      x: (iStartW.x + oEndW.x) / 2,
      y: (iStartW.y + oEndW.y) / 2,
    });

    const isSelected = selectedOpeningRef?.openingId === op.id;

    if (op.kind === 'FINESTRA') {
      const g1A = worldToScreen({
        x: iStartW.x + frame.outX * (t * 0.4),
        y: iStartW.y + frame.outY * (t * 0.4),
      });
      const g1B = worldToScreen({
        x: iEndW.x + frame.outX * (t * 0.4),
        y: iEndW.y + frame.outY * (t * 0.4),
      });
      const g2A = worldToScreen({
        x: iStartW.x + frame.outX * (t * 0.6),
        y: iStartW.y + frame.outY * (t * 0.6),
      });
      const g2B = worldToScreen({
        x: iEndW.x + frame.outX * (t * 0.6),
        y: iEndW.y + frame.outY * (t * 0.6),
      });

      return (
        <g
          key={op.id}
          opacity={isGhost ? 0.85 : 1}
          className={isGhost ? 'pointer-events-none' : 'cursor-pointer'}
          onPointerDown={(e) => {
            if (isGhost) return;
            e.stopPropagation();
            setDragSession({
              mode: 'MOVE',
              opening: op,
              originWallId: wall.id,
              pointerId: e.pointerId,
              startClientX: e.clientX,
              startClientY: e.clientY,
              clientX: e.clientX,
              clientY: e.clientY,
              hasMoved: false,
            });
          }}
        >
          {/* Wall cutout */}
          <polygon
            points={`${iStart.x},${iStart.y} ${iEnd.x},${iEnd.y} ${oEnd.x},${oEnd.y} ${oStart.x},${oStart.y}`}
            className="fill-[#FAF9F6] dark:fill-[#171412]"
          />
          {/* Jamb caps & sills */}
          <line
            x1={iStart.x}
            y1={iStart.y}
            x2={oStart.x}
            y2={oStart.y}
            stroke={isSelected ? '#E30613' : '#0284C7'}
            strokeWidth={isSelected ? 2.5 : 1.75}
          />
          <line
            x1={iEnd.x}
            y1={iEnd.y}
            x2={oEnd.x}
            y2={oEnd.y}
            stroke={isSelected ? '#E30613' : '#0284C7'}
            strokeWidth={isSelected ? 2.5 : 1.75}
          />
          <line
            x1={iStart.x}
            y1={iStart.y}
            x2={iEnd.x}
            y2={iEnd.y}
            stroke="#0284C7"
            strokeWidth={1.25}
          />
          <line
            x1={oStart.x}
            y1={oStart.y}
            x2={oEnd.x}
            y2={oEnd.y}
            stroke="#0284C7"
            strokeWidth={1.25}
          />
          {/* Double glass lines */}
          <line
            x1={g1A.x}
            y1={g1A.y}
            x2={g1B.x}
            y2={g1B.y}
            stroke="#0284C7"
            strokeWidth={1.5}
          />
          <line
            x1={g2A.x}
            y1={g2A.y}
            x2={g2B.x}
            y2={g2B.y}
            stroke="#0284C7"
            strokeWidth={1.5}
          />
          {/* Touch hit zone + label */}
          <polygon
            points={`${iStart.x},${iStart.y} ${iEnd.x},${iEnd.y} ${oEnd.x},${oEnd.y} ${oStart.x},${oStart.y}`}
            fill="transparent"
            stroke="transparent"
            strokeWidth={22}
          />
          <rect
            x={center.x - 14}
            y={center.y - 9}
            width={28}
            height={18}
            rx={4}
            className="fill-[#0284C7] dark:fill-[#0369A1]"
          />
          <text
            x={center.x}
            y={center.y}
            textAnchor="middle"
            dominantBaseline="central"
            fill="#FFFFFF"
            fontSize="10"
            fontWeight="700"
          >
            {op.label}
          </text>
        </g>
      );
    }

    // PORTA: cutout + door leaf + 90-degree swing arc
    const hingeSide: OpeningHingeSide = op.hingeSide || 'LEFT';
    const swingSide: OpeningSwingSide = op.swingSide || 'INWARD';
    const swingVecWorld =
      swingSide === 'INWARD'
        ? { x: frame.inX, y: frame.inY }
        : { x: frame.outX, y: frame.outY };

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
      x: hingeW.x + swingVecWorld.x * w,
      y: hingeW.y + swingVecWorld.y * w,
    };

    const hinge = worldToScreen(hingeW);
    const latch = worldToScreen(latchW);
    const openTip = worldToScreen(openTipW);
    const radiusPx = Math.max(4, w * viewScale);
    const cross =
      (latch.x - hinge.x) * (openTip.y - hinge.y) -
      (latch.y - hinge.y) * (openTip.x - hinge.x);
    const sweepFlag = cross >= 0 ? 1 : 0;

    return (
      <g
        key={op.id}
        opacity={isGhost ? 0.85 : 1}
        className={isGhost ? 'pointer-events-none' : 'cursor-pointer'}
        onPointerDown={(e) => {
          if (isGhost) return;
          e.stopPropagation();
          setDragSession({
            mode: 'MOVE',
            opening: op,
            originWallId: wall.id,
            pointerId: e.pointerId,
            startClientX: e.clientX,
            startClientY: e.clientY,
            clientX: e.clientX,
            clientY: e.clientY,
            hasMoved: false,
          });
        }}
      >
        {/* Wall cutout */}
        <polygon
          points={`${iStart.x},${iStart.y} ${iEnd.x},${iEnd.y} ${oEnd.x},${oEnd.y} ${oStart.x},${oStart.y}`}
          className="fill-[#FAF9F6] dark:fill-[#171412]"
        />
        {/* Jamb end-caps */}
        <line
          x1={iStart.x}
          y1={iStart.y}
          x2={oStart.x}
          y2={oStart.y}
          stroke={isSelected ? '#E30613' : '#57534E'}
          strokeWidth={isSelected ? 2.5 : 1.75}
        />
        <line
          x1={iEnd.x}
          y1={iEnd.y}
          x2={oEnd.x}
          y2={oEnd.y}
          stroke={isSelected ? '#E30613' : '#57534E'}
          strokeWidth={isSelected ? 2.5 : 1.75}
        />
        {/* Door swing sector tint + 90 deg arc */}
        <path
          d={`M ${hinge.x} ${hinge.y} L ${latch.x} ${latch.y} A ${radiusPx} ${radiusPx} 0 0 ${sweepFlag} ${openTip.x} ${openTip.y} Z`}
          fill="rgba(227, 6, 19, 0.08)"
          stroke="none"
        />
        <path
          d={`M ${latch.x} ${latch.y} A ${radiusPx} ${radiusPx} 0 0 ${sweepFlag} ${openTip.x} ${openTip.y}`}
          fill="none"
          stroke="#E30613"
          strokeWidth={1.5}
          strokeDasharray="4 3"
        />
        {/* Door leaf */}
        <line
          x1={hinge.x}
          y1={hinge.y}
          x2={openTip.x}
          y2={openTip.y}
          stroke="#E30613"
          strokeWidth={3}
          strokeLinecap="round"
        />
        <circle cx={hinge.x} cy={hinge.y} r={3.5} fill="#E30613" />
        {/* Touch hit area + label */}
        <polygon
          points={`${iStart.x},${iStart.y} ${iEnd.x},${iEnd.y} ${oEnd.x},${oEnd.y} ${oStart.x},${oStart.y}`}
          fill="transparent"
          stroke="transparent"
          strokeWidth={24}
        />
        <rect
          x={center.x - 14}
          y={center.y - 9}
          width={28}
          height={18}
          rx={4}
          fill="#E30613"
        />
        <text
          x={center.x}
          y={center.y}
          textAnchor="middle"
          dominantBaseline="central"
          fill="#FFFFFF"
          fontSize="10"
          fontWeight="700"
        >
          {op.label}
        </text>
      </g>
    );
  };

  // Drag ghost preview when outside snap radius
  const floatingDragGhostPos = useMemo(() => {
    if (!dragSession || dragSession.mode !== 'NEW' || activeSnapCandidate) {
      return null;
    }
    return clientToSvgPx(dragSession.clientX, dragSession.clientY);
    // eslint-disable-next-line react-hooks/exhaustive-deps
  }, [dragSession, activeSnapCandidate, svgSize]);

  return (
    <div
      role="dialog"
      aria-modal="true"
      aria-label={`Disegno in scala ${room.name}`}
      className="fixed inset-0 z-50 flex flex-col bg-[#F5F4F0] text-slate-900 dark:bg-[#12100E] dark:text-slate-100 select-none"
    >
      {/* TOP TOOLBAR: Top-left Door & Window Figurines + Title + Zoom + Close */}
      <header className="flex flex-wrap items-center justify-between gap-2 pl-[max(0.75rem,env(safe-area-inset-left,0px))] pr-[max(0.75rem,env(safe-area-inset-right,0px))] pt-[max(0.625rem,env(safe-area-inset-top,0px))] pb-2.5 bg-white dark:bg-[#1C1917] border-b border-slate-200 dark:border-stone-800 shadow-sm shrink-0">
        {/* TOP-LEFT: Two draggable figurines (Porta & Finestra) */}
        <div className="flex items-center gap-2">
          <div
            role="button"
            tabIndex={0}
            aria-label="Trascina Porta sul muro"
            onPointerDown={(e) => {
              if (isClosed) return;
              e.preventDefault();
              setDragSession({
                mode: 'NEW',
                kind: 'PORTA',
                pointerId: e.pointerId,
                clientX: e.clientX,
                clientY: e.clientY,
              });
            }}
            className="touch-none min-h-[44px] px-3 py-1.5 rounded-xl border border-slate-300 dark:border-stone-700 bg-slate-50 dark:bg-stone-900 hover:border-[#E30613] hover:bg-red-50/40 dark:hover:bg-red-950/20 cursor-grab active:cursor-grabbing flex items-center gap-2 shadow-xs"
          >
            {/* Door architectural icon */}
            <svg width="24" height="24" viewBox="0 0 24 24" className="shrink-0">
              <line x1="3" y1="19" x2="21" y2="19" stroke="currentColor" strokeWidth="2" />
              <line x1="6" y1="19" x2="6" y2="5" stroke="#E30613" strokeWidth="2.5" strokeLinecap="round" />
              <path d="M 6 5 A 14 14 0 0 1 20 19" fill="rgba(227,6,19,0.12)" stroke="#E30613" strokeWidth="1.4" strokeDasharray="3 2" />
            </svg>
            <span className="text-xs font-bold whitespace-nowrap">Porta</span>
          </div>

          <div
            role="button"
            tabIndex={0}
            aria-label="Trascina Finestra sul muro"
            onPointerDown={(e) => {
              if (isClosed) return;
              e.preventDefault();
              setDragSession({
                mode: 'NEW',
                kind: 'FINESTRA',
                pointerId: e.pointerId,
                clientX: e.clientX,
                clientY: e.clientY,
              });
            }}
            className="touch-none min-h-[44px] px-3 py-1.5 rounded-xl border border-slate-300 dark:border-stone-700 bg-slate-50 dark:bg-stone-900 hover:border-[#0284C7] hover:bg-sky-50/50 dark:hover:bg-sky-950/20 cursor-grab active:cursor-grabbing flex items-center gap-2 shadow-xs"
          >
            {/* Window architectural icon */}
            <svg width="24" height="24" viewBox="0 0 24 24" className="shrink-0">
              <rect x="3" y="8" width="18" height="8" fill="none" stroke="#0284C7" strokeWidth="1.6" />
              <line x1="3" y1="11" x2="21" y2="11" stroke="#0284C7" strokeWidth="1.3" />
              <line x1="3" y1="13" x2="21" y2="13" stroke="#0284C7" strokeWidth="1.3" />
            </svg>
            <span className="text-xs font-bold whitespace-nowrap">Finestra</span>
          </div>

          <div className="hidden md:flex flex-col pl-2 border-l border-slate-200 dark:border-stone-800">
            <span className="text-xs font-bold text-slate-900 dark:text-white truncate max-w-[200px]">
              {floorName} · {room.name}
            </span>
            <span className="text-[11px] text-slate-500 dark:text-stone-400 tabular-nums">
              Sup. {solved.areaSqm.toFixed(2)} m² · Spessore default {DEFAULT_WALL_THICKNESS_M} m
            </span>
          </div>
        </div>

        {/* TOP-RIGHT: Zoom & Close */}
        <div className="flex items-center gap-1.5 shrink-0">
          <button
            type="button"
            onClick={() => setZoom((z) => Math.max(0.5, Math.round((z - 0.25) * 100) / 100))}
            aria-label="Riduci zoom"
            className="min-h-[40px] min-w-[40px] flex items-center justify-center rounded-lg border border-slate-200 dark:border-stone-700 bg-slate-50 dark:bg-stone-900 hover:bg-slate-100 dark:hover:bg-stone-800"
          >
            <ZoomOut className="w-4 h-4" />
          </button>
          <span className="text-xs font-mono font-bold tabular-nums w-11 text-center">
            {Math.round(zoom * 100)}%
          </span>
          <button
            type="button"
            onClick={() => setZoom((z) => Math.min(4, Math.round((z + 0.25) * 100) / 100))}
            aria-label="Aumenta zoom"
            className="min-h-[40px] min-w-[40px] flex items-center justify-center rounded-lg border border-slate-200 dark:border-stone-700 bg-slate-50 dark:bg-stone-900 hover:bg-slate-100 dark:hover:bg-stone-800"
          >
            <ZoomIn className="w-4 h-4" />
          </button>
          <button
            type="button"
            onClick={() => {
              setZoom(1);
              setPan({ x: 0, y: 0 });
            }}
            aria-label="Centra planimetria"
            className="min-h-[40px] px-2.5 flex items-center gap-1 rounded-lg border border-slate-200 dark:border-stone-700 bg-slate-50 dark:bg-stone-900 hover:bg-slate-100 dark:hover:bg-stone-800 text-xs font-semibold whitespace-nowrap shrink-0"
          >
            <Maximize2 className="w-3.5 h-3.5" />
            <span className="hidden sm:inline">Adatta</span>
          </button>
          <button
            type="button"
            onClick={onClose}
            className="min-h-[40px] px-3.5 rounded-lg bg-slate-900 dark:bg-white text-white dark:text-slate-900 text-xs font-bold flex items-center gap-1.5 hover:opacity-90 whitespace-nowrap shrink-0"
          >
            <X className="w-4 h-4" />
            Chiudi
          </button>
        </div>
      </header>

      {/* Subtle hint bar */}
      <div className="px-3 py-1.5 bg-slate-100 dark:bg-[#191614] border-b border-slate-200 dark:border-stone-800 text-[11px] text-slate-600 dark:text-stone-400 flex flex-wrap items-center justify-between gap-2 shrink-0">
        <span>
          Trascina <strong>Porta</strong> o <strong>Finestra</strong> su un muro · Tocca un muro per lo <strong>spessore</strong> · Tocca le <strong>quote</strong> per traslare il serramento
        </span>
        <span className="md:hidden font-semibold text-slate-800 dark:text-stone-200 tabular-nums">
          {room.name} · {solved.areaSqm.toFixed(2)} m²
        </span>
      </div>

      {/* INTERACTIVE CAD CANVAS */}
      <div
        ref={canvasHostRef}
        className="relative flex-1 overflow-hidden touch-none bg-[#FAF9F6] dark:bg-[#171412]"
        onPointerDown={(e) => {
          if (e.button !== 0 && e.pointerType === 'mouse') return;
          setSelectedWallId(null);
          setSelectedOpeningRef(null);
          setSelectedQuoteRef(null);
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
            Math.max(0.5, Math.min(4, Math.round(z * factor * 100) / 100)),
          );
        }}
      >
        <svg
          ref={svgRef}
          width={svgSize.width}
          height={svgSize.height}
          className="block w-full h-full"
        >
          {/* Architectural 0.5m / 1.0m metric background grid */}
          {(() => {
            const stepM = 0.5;
            const topLeftW = screenToWorld(0, 0);
            const botRightW = screenToWorld(svgSize.width, svgSize.height);
            const startX = Math.floor(topLeftW.x / stepM) * stepM;
            const endX = Math.ceil(botRightW.x / stepM) * stepM;
            const startY = Math.floor(topLeftW.y / stepM) * stepM;
            const endY = Math.ceil(botRightW.y / stepM) * stepM;
            const lines: React.ReactNode[] = [];
            for (let gx = startX; gx <= endX + 1e-6; gx += stepM) {
              const sx = worldToScreen({ x: gx, y: 0 }).x;
              const isMajor = Math.abs(Math.round(gx) - gx) < 0.01;
              lines.push(
                <line
                  key={`vx_${gx.toFixed(2)}`}
                  x1={sx}
                  y1={0}
                  x2={sx}
                  y2={svgSize.height}
                  className={
                    isMajor
                      ? 'stroke-slate-200 dark:stroke-stone-800'
                      : 'stroke-slate-200/50 dark:stroke-stone-800/45'
                  }
                  strokeWidth={isMajor ? 1 : 0.6}
                />,
              );
            }
            for (let gy = startY; gy <= endY + 1e-6; gy += stepM) {
              const sy = worldToScreen({ x: 0, y: gy }).y;
              const isMajor = Math.abs(Math.round(gy) - gy) < 0.01;
              lines.push(
                <line
                  key={`hy_${gy.toFixed(2)}`}
                  x1={0}
                  y1={sy}
                  x2={svgSize.width}
                  y2={sy}
                  className={
                    isMajor
                      ? 'stroke-slate-200 dark:stroke-stone-800'
                      : 'stroke-slate-200/50 dark:stroke-stone-800/45'
                  }
                  strokeWidth={isMajor ? 1 : 0.6}
                />,
              );
            }
            return <g>{lines}</g>;
          })()}

          {/* Room interior polygon fill + label */}
          {wallFrames.length >= 3 && (
            <g>
              <polygon
                points={wallFrames
                  .map((f) => {
                    const p = worldToScreen(f.innerA);
                    return `${p.x},${p.y}`;
                  })
                  .join(' ')}
                className="fill-white/90 dark:fill-[#1F1B18]"
              />
              {(() => {
                const cx =
                  wallFrames.reduce((s, f) => s + f.innerA.x, 0) /
                  wallFrames.length;
                const cy =
                  wallFrames.reduce((s, f) => s + f.innerA.y, 0) /
                  wallFrames.length;
                const cScr = worldToScreen({ x: cx, y: cy });
                return (
                  <g className="pointer-events-none">
                    <text
                      x={cScr.x}
                      y={cScr.y - 8}
                      textAnchor="middle"
                      className="fill-slate-800 dark:fill-stone-200 font-bold"
                      fontSize="13"
                    >
                      {room.name}
                    </text>
                    <text
                      x={cScr.x}
                      y={cScr.y + 10}
                      textAnchor="middle"
                      className="fill-slate-500 dark:fill-stone-400 font-mono font-semibold"
                      fontSize="12"
                    >
                      {solved.areaSqm.toFixed(2)} m²
                    </text>
                  </g>
                );
              })()}
            </g>
          )}

          {/* Double-line walls (with outward mitered thickness) */}
          {wallFrames.map((f, idx) => {
            const wall = room.walls[idx];
            if (!wall) return null;
            const iA = worldToScreen(f.innerA);
            const iB = worldToScreen(f.innerB);
            const oB = worldToScreen(f.outerB);
            const oA = worldToScreen(f.outerA);
            const isSelected = selectedWallId === wall.id;
            const isSnapTarget = activeSnapCandidate?.wall.id === wall.id;

            const midInner = { x: (iA.x + iB.x) / 2, y: (iA.y + iB.y) / 2 };
            const midOuter = { x: (oA.x + oB.x) / 2, y: (oA.y + oB.y) / 2 };
            const midWallX = (midInner.x + midOuter.x) / 2;
            const midWallY = (midInner.y + midOuter.y) / 2;
            const wallCenterHitWidth = Math.max(36, f.thicknessM * viewScale + 16);

            return (
              <g key={wall.id}>
                {/* Thick wall masonry quad */}
                <polygon
                  points={`${iA.x},${iA.y} ${iB.x},${iB.y} ${oB.x},${oB.y} ${oA.x},${oA.y}`}
                  className={
                    isSnapTarget
                      ? 'fill-sky-200/80 dark:fill-sky-900/60'
                      : isSelected
                        ? 'fill-red-100 dark:fill-red-950/60'
                        : 'fill-stone-300/85 dark:fill-stone-700/85'
                  }
                  stroke={
                    isSnapTarget
                      ? '#0284C7'
                      : isSelected
                        ? '#E30613'
                        : '#44403C'
                  }
                  strokeWidth={isSelected || isSnapTarget ? 2 : 1.3}
                  strokeLinejoin="miter"
                />
                {/* Wide touch target along wall to edit wall thickness */}
                <line
                  x1={midWallX - ((iB.x - iA.x) * 0.45)}
                  y1={midWallY - ((iB.y - iA.y) * 0.45)}
                  x2={midWallX + ((iB.x - iA.x) * 0.45)}
                  y2={midWallY + ((iB.y - iA.y) * 0.45)}
                  stroke="transparent"
                  strokeWidth={wallCenterHitWidth}
                  className="cursor-pointer"
                  onPointerDown={(e) => {
                    e.stopPropagation();
                    openWallThicknessEditor(wall);
                  }}
                />
              </g>
            );
          })}

          {/* Placed openings (doors & windows) */}
          {wallFrames.map((f, idx) => {
            const wall = room.walls[idx];
            if (!wall) return null;
            return (wall.openings ?? []).map((op) => {
              // Hide original opening cleanly while moving it cleanly onto a wall
              if (
                dragSession?.mode === 'MOVE' &&
                dragSession.hasMoved &&
                dragSession.opening.id === op.id
              ) {
                return null;
              }
              return renderOpeningSymbol(wall, f, op, false);
            });
          })}

          {/* Snapped Ghost Opening Preview during drag */}
          {activeSnapCandidate && dragSession && (dragSession.mode === 'NEW' || (dragSession.mode === 'MOVE' && dragSession.hasMoved)) && (
            <g>
              {renderOpeningSymbol(
                activeSnapCandidate.wall,
                activeSnapCandidate.frame,
                dragSession.mode === 'NEW'
                  ? {
                      id: 'ghost_preview',
                      kind: dragSession.kind,
                      label: dragSession.kind === 'PORTA' ? 'P' : 'F',
                      offsetM: activeSnapCandidate.offsetM,
                      widthM: activeSnapCandidate.widthM.toFixed(2),
                      heightM:
                        dragSession.kind === 'PORTA'
                          ? smartDefaults.doorHeightM
                          : smartDefaults.windowHeightM,
                      sillHeightM:
                        dragSession.kind === 'PORTA'
                          ? '0.00'
                          : smartDefaults.windowSillHeightM,
                      hingeSide: 'LEFT',
                      swingSide: 'INWARD',
                    }
                  : {
                      ...dragSession.opening,
                      offsetM: activeSnapCandidate.offsetM,
                    },
                true,
              )}

              {/* Live provisional left & right quotes during snap drag */}
              {(() => {
                const f = activeSnapCandidate.frame;
                const sx = activeSnapCandidate.offsetM;
                const dx = Math.max(
                  0,
                  f.lengthM - sx - activeSnapCandidate.widthM,
                );
                const leftMid = worldToScreen({
                  x: f.innerA.x + f.ux * (sx / 2) + f.outX * (f.thicknessM + 0.35),
                  y: f.innerA.y + f.uy * (sx / 2) + f.outY * (f.thicknessM + 0.35),
                });
                const rightMid = worldToScreen({
                  x:
                    f.innerA.x +
                    f.ux * (sx + activeSnapCandidate.widthM + dx / 2) +
                    f.outX * (f.thicknessM + 0.35),
                  y:
                    f.innerA.y +
                    f.uy * (sx + activeSnapCandidate.widthM + dx / 2) +
                    f.outY * (f.thicknessM + 0.35),
                });
                return (
                  <g className="pointer-events-none">
                    <rect
                      x={leftMid.x - 24}
                      y={leftMid.y - 10}
                      width={48}
                      height={20}
                      rx={4}
                      fill="#0284C7"
                    />
                    <text
                      x={leftMid.x}
                      y={leftMid.y}
                      textAnchor="middle"
                      dominantBaseline="central"
                      fill="#FFFFFF"
                      fontSize="10"
                      fontWeight="700"
                      fontFamily="monospace"
                    >
                      {sx.toFixed(2)}m
                    </text>
                    <rect
                      x={rightMid.x - 24}
                      y={rightMid.y - 10}
                      width={48}
                      height={20}
                      rx={4}
                      fill="#0284C7"
                    />
                    <text
                      x={rightMid.x}
                      y={rightMid.y}
                      textAnchor="middle"
                      dominantBaseline="central"
                      fill="#FFFFFF"
                      fontSize="10"
                      fontWeight="700"
                      fontFamily="monospace"
                    >
                      {dx.toFixed(2)}m
                    </text>
                  </g>
                );
              })()}
            </g>
          )}

          {/* Exterior clickable dimension quotes (Spalletta SX, Pilastrino, Spalletta DX) & wall thickness badges */}
          {wallFrames.map((f, idx) => {
            const wall = room.walls[idx];
            if (!wall) return null;
            const openings = sortWallOpenings(wall.openings ?? []);
            const spans = computeWallDimensionSpans(f.lengthM, openings);

            // Offset quotes cleanly outward from outer wall face
            const dimOffsetM = f.thicknessM + 34 / viewScale;
            const wallTagOffsetM = f.thicknessM + (spans.length > 0 ? 64 / viewScale : 26 / viewScale);

            const wallMid = worldToScreen({
              x: (f.innerA.x + f.innerB.x) / 2 + f.outX * wallTagOffsetM,
              y: (f.innerA.y + f.innerB.y) / 2 + f.outY * wallTagOffsetM,
            });

            return (
              <g key={`quotes_${wall.id}`}>
                {/* Dimension chain when wall has placed openings */}
                {spans.length > 0 && (
                  <g>
                    {/* Main dimension rail line */}
                    {(() => {
                      const railA = worldToScreen({
                        x: f.innerA.x + f.outX * dimOffsetM,
                        y: f.innerA.y + f.outY * dimOffsetM,
                      });
                      const railB = worldToScreen({
                        x: f.innerB.x + f.outX * dimOffsetM,
                        y: f.innerB.y + f.outY * dimOffsetM,
                      });
                      const oA = worldToScreen(f.outerA);
                      const oB = worldToScreen(f.outerB);
                      return (
                        <>
                          <line
                            x1={oA.x}
                            y1={oA.y}
                            x2={railA.x}
                            y2={railA.y}
                            className="stroke-slate-400 dark:stroke-stone-500"
                            strokeWidth={0.9}
                          />
                          <line
                            x1={oB.x}
                            y1={oB.y}
                            x2={railB.x}
                            y2={railB.y}
                            className="stroke-slate-400 dark:stroke-stone-500"
                            strokeWidth={0.9}
                          />
                          <line
                            x1={railA.x}
                            y1={railA.y}
                            x2={railB.x}
                            y2={railB.y}
                            className="stroke-slate-500 dark:stroke-stone-400"
                            strokeWidth={1.1}
                          />
                        </>
                      );
                    })()}

                    {spans.map((span) => {
                      const pStart = worldToScreen({
                        x: f.innerA.x + f.ux * span.startM + f.outX * dimOffsetM,
                        y: f.innerA.y + f.uy * span.startM + f.outY * dimOffsetM,
                      });
                      const pEnd = worldToScreen({
                        x: f.innerA.x + f.ux * span.endM + f.outX * dimOffsetM,
                        y: f.innerA.y + f.uy * span.endM + f.outY * dimOffsetM,
                      });
                      const mid = {
                        x: (pStart.x + pEnd.x) / 2,
                        y: (pStart.y + pEnd.y) / 2,
                      };
                      const isEditableSpan = span.kind !== 'OPENING_WIDTH';
                      const isSelectedSpan =
                        selectedQuoteRef?.wallId === wall.id &&
                        selectedQuoteRef?.span.id === span.id;

                      return (
                        <g
                          key={span.id}
                          className={isEditableSpan ? 'cursor-pointer' : 'pointer-events-none'}
                          onPointerDown={(e) => {
                            if (!isEditableSpan) return;
                            e.stopPropagation();
                            openQuoteEditor(wall.id, span);
                          }}
                        >
                          {/* Extension tick at span end */}
                          <circle
                            cx={pStart.x}
                            cy={pStart.y}
                            r={2}
                            className="fill-slate-500 dark:fill-stone-400"
                          />
                          <circle
                            cx={pEnd.x}
                            cy={pEnd.y}
                            r={2}
                            className="fill-slate-500 dark:fill-stone-400"
                          />
                          {/* Generous touch target around quote */}
                          {isEditableSpan && (
                            <rect
                              x={mid.x - 28}
                              y={mid.y - 18}
                              width={56}
                              height={36}
                              fill="transparent"
                            />
                          )}
                          <rect
                            x={mid.x - 22}
                            y={mid.y - 10}
                            width={44}
                            height={20}
                            rx={4}
                            className={
                              isSelectedSpan
                                ? 'fill-[#E30613]'
                                : isEditableSpan
                                  ? 'fill-white dark:fill-stone-900 stroke-amber-500 dark:stroke-amber-400'
                                  : 'fill-slate-100 dark:fill-stone-800 stroke-slate-300 dark:stroke-stone-600'
                            }
                            strokeWidth={isEditableSpan ? 1.3 : 1}
                          />
                          <text
                            x={mid.x}
                            y={mid.y}
                            textAnchor="middle"
                            dominantBaseline="central"
                            fontSize="10"
                            fontWeight="700"
                            fontFamily="monospace"
                            className={
                              isSelectedSpan
                                ? 'fill-white'
                                : isEditableSpan
                                  ? 'fill-amber-900 dark:fill-amber-200'
                                  : 'fill-slate-600 dark:fill-stone-300'
                            }
                          >
                            {span.lengthM.toFixed(2)}
                          </text>
                        </g>
                      );
                    })}
                  </g>
                )}

                {/* Clickable Wall Length + Thickness Badge */}
                <g
                  className="cursor-pointer"
                  onPointerDown={(e) => {
                    e.stopPropagation();
                    openWallThicknessEditor(wall);
                  }}
                >
                  <rect
                    x={wallMid.x - 46}
                    y={wallMid.y - 11}
                    width={92}
                    height={22}
                    rx={5}
                    className={
                      selectedWallId === wall.id
                        ? 'fill-[#E30613]'
                        : 'fill-white/95 dark:fill-stone-900/95 stroke-stone-300 dark:stroke-stone-600'
                    }
                    strokeWidth={1}
                  />
                  <text
                    x={wallMid.x}
                    y={wallMid.y}
                    textAnchor="middle"
                    dominantBaseline="central"
                    fontSize="10"
                    fontWeight="700"
                    fontFamily="monospace"
                    className={
                      selectedWallId === wall.id
                        ? 'fill-white'
                        : 'fill-slate-800 dark:fill-stone-200'
                    }
                  >
                    {wall.code}: {f.lengthM.toFixed(2)} · sp.{f.thicknessM.toFixed(2)}
                  </text>
                </g>
              </g>
            );
          })}

          {/* Corner vertex markers V1, V2... */}
          {wallFrames.map((f, idx) => {
            const p = worldToScreen(f.innerA);
            const label = room.sketchVertices?.[idx]?.label || `V${idx + 1}`;
            return (
              <g key={`vx_${idx}`} className="pointer-events-none">
                <circle
                  cx={p.x}
                  cy={p.y}
                  r={8}
                  className="fill-slate-900 dark:fill-white stroke-white dark:stroke-stone-900"
                  strokeWidth={1.5}
                />
                <text
                  x={p.x}
                  y={p.y}
                  textAnchor="middle"
                  dominantBaseline="central"
                  fontSize="9"
                  fontWeight="700"
                  className="fill-white dark:fill-slate-900"
                >
                  {label}
                </text>
              </g>
            );
          })}

          {/* Floating drag icon when dragging from top-left before snapping to a wall */}
          {floatingDragGhostPos && dragSession?.mode === 'NEW' && (
            <g
              transform={`translate(${floatingDragGhostPos.x}, ${floatingDragGhostPos.y})`}
              className="pointer-events-none"
            >
              <circle
                r={26}
                fill={
                  dragSession.kind === 'PORTA'
                    ? 'rgba(227, 6, 19, 0.14)'
                    : 'rgba(2, 132, 199, 0.14)'
                }
                stroke={dragSession.kind === 'PORTA' ? '#E30613' : '#0284C7'}
                strokeWidth={2}
                strokeDasharray="4 3"
              />
              <text
                y={2}
                textAnchor="middle"
                dominantBaseline="central"
                fontSize="11"
                fontWeight="700"
                fill={dragSession.kind === 'PORTA' ? '#E30613' : '#0284C7'}
              >
                {dragSession.kind === 'PORTA' ? 'PORTA' : 'FINESTRA'}
              </text>
            </g>
          )}
        </svg>

        {/* FLOATING TENDINA 1: SPESSORE MURO */}
        {selectedWall && (
          <div
            onPointerDown={(e) => e.stopPropagation()}
            className="absolute bottom-3 left-3 right-3 sm:left-auto sm:right-4 sm:bottom-4 sm:w-80 bg-white dark:bg-[#1C1917] border border-slate-200 dark:border-stone-700 rounded-2xl p-3.5 shadow-xl z-20 flex flex-col gap-2.5"
          >
            <div className="flex items-center justify-between gap-2">
              <div className="flex items-center gap-1.5">
                <SquareSplitHorizontal className="w-4 h-4 text-[#E30613]" />
                <span className="text-xs font-bold text-slate-900 dark:text-white">
                  Spessore muro {selectedWall.code}
                </span>
              </div>
              <button
                type="button"
                onClick={() => setSelectedWallId(null)}
                className="p-1 text-slate-400 hover:text-slate-700 dark:hover:text-white rounded-md"
              >
                <X className="w-4 h-4" />
              </button>
            </div>

            <div className="flex items-center gap-2">
              <label className="text-[11px] font-semibold text-slate-600 dark:text-stone-400 shrink-0">
                Spessore (m)
              </label>
              <input
                type="text"
                inputMode="decimal"
                value={thicknessInput}
                onChange={(e) => setThicknessInput(e.target.value)}
                onKeyDown={(e) => e.key === 'Enter' && handleSaveWallThickness()}
                className="flex-1 min-w-0 px-2.5 py-2 text-sm font-mono font-bold bg-slate-50 dark:bg-stone-900 border border-slate-300 dark:border-stone-700 rounded-lg focus:outline-none focus:border-[#E30613]"
              />
              <button
                type="button"
                disabled={isClosed}
                onClick={() => handleSaveWallThickness()}
                className="min-h-[38px] px-3 bg-[#E30613] hover:bg-red-700 text-white rounded-lg text-xs font-bold flex items-center gap-1 shrink-0"
              >
                <Check className="w-3.5 h-3.5" />
                Applica
              </button>
            </div>

            <div className="flex flex-wrap items-center gap-1.5">
              {WALL_THICKNESS_PRESETS.map((preset) => (
                <button
                  key={preset}
                  type="button"
                  disabled={isClosed}
                  onClick={() => {
                    setThicknessInput(preset);
                    handleSaveWallThickness(preset);
                  }}
                  className={`px-2.5 py-1 text-[11px] font-mono font-bold rounded-md border ${
                    thicknessInput === preset
                      ? 'bg-slate-900 dark:bg-white text-white dark:text-slate-900 border-slate-900 dark:border-white'
                      : 'bg-slate-50 dark:bg-stone-800 text-slate-700 dark:text-stone-300 border-slate-200 dark:border-stone-700'
                  }`}
                >
                  {preset} m
                </button>
              ))}
            </div>
          </div>
        )}

        {/* FLOATING TENDINA 2: PROPRIETA' PORTA / FINESTRA */}
        {selectedOpeningData && (
          <div
            onPointerDown={(e) => e.stopPropagation()}
            className="absolute bottom-3 left-3 right-3 sm:left-auto sm:right-4 sm:bottom-4 sm:w-96 bg-white dark:bg-[#1C1917] border border-slate-200 dark:border-stone-700 rounded-2xl p-3.5 shadow-xl z-20 flex flex-col gap-3"
          >
            <div className="flex items-center justify-between gap-2">
              <div className="flex items-center gap-1.5">
                <DoorOpen
                  className={`w-4 h-4 ${
                    selectedOpeningData.opening.kind === 'PORTA'
                      ? 'text-[#E30613]'
                      : 'text-[#0284C7]'
                  }`}
                />
                <span className="text-xs font-bold text-slate-900 dark:text-white">
                  {selectedOpeningData.opening.kind === 'PORTA'
                    ? `Porta ${selectedOpeningData.opening.label}`
                    : `Finestra ${selectedOpeningData.opening.label}`}{' '}
                  su {selectedOpeningData.wall.code}
                </span>
              </div>
              <div className="flex items-center gap-1">
                {!isClosed && (
                  <button
                    type="button"
                    onClick={handleDeleteSelectedOpening}
                    aria-label="Elimina serramento"
                    className="p-1.5 text-red-600 hover:bg-red-50 dark:hover:bg-red-950/30 rounded-md"
                  >
                    <Trash2 className="w-4 h-4" />
                  </button>
                )}
                <button
                  type="button"
                  onClick={() => setSelectedOpeningRef(null)}
                  className="p-1.5 text-slate-400 hover:text-slate-700 dark:hover:text-white rounded-md"
                >
                  <X className="w-4 h-4" />
                </button>
              </div>
            </div>

            <div className="grid grid-cols-3 gap-2">
              <div className="flex flex-col gap-1">
                <label className="text-[10px] font-semibold text-slate-500 dark:text-stone-400">
                  Larghezza (m)
                </label>
                <div className="flex items-center gap-1">
                  <input
                    type="text"
                    inputMode="decimal"
                    value={opWidthInput}
                    onChange={(e) => setOpWidthInput(e.target.value)}
                    className="w-full min-w-0 px-2 py-1.5 text-xs font-mono font-bold bg-slate-50 dark:bg-stone-900 border border-slate-300 dark:border-stone-700 rounded-lg focus:outline-none focus:border-[#E30613]"
                  />
                  <button
                    type="button"
                    disabled={isClosed || isOcrRunning}
                    onClick={() => handleMeasureOpeningFieldDisto('WIDTH')}
                    title="Misura con DISTO"
                    className="p-1.5 bg-[#E30613] text-white rounded-md shrink-0"
                  >
                    <ScanText className="w-3.5 h-3.5" />
                  </button>
                </div>
              </div>

              <div className="flex flex-col gap-1">
                <label className="text-[10px] font-semibold text-slate-500 dark:text-stone-400">
                  {selectedOpeningData.opening.kind === 'PORTA'
                    ? 'Altezza porta (m)'
                    : 'Altezza finestra (m)'}
                </label>
                <div className="flex items-center gap-1">
                  <input
                    type="text"
                    inputMode="decimal"
                    value={opHeightInput}
                    onChange={(e) => setOpHeightInput(e.target.value)}
                    className="w-full min-w-0 px-2 py-1.5 text-xs font-mono font-bold bg-slate-50 dark:bg-stone-900 border border-slate-300 dark:border-stone-700 rounded-lg focus:outline-none focus:border-[#E30613]"
                  />
                  <button
                    type="button"
                    disabled={isClosed || isOcrRunning}
                    onClick={() => handleMeasureOpeningFieldDisto('HEIGHT')}
                    title="Misura con DISTO"
                    className="p-1.5 bg-[#E30613] text-white rounded-md shrink-0"
                  >
                    <ScanText className="w-3.5 h-3.5" />
                  </button>
                </div>
              </div>

              <div className="flex flex-col gap-1">
                <label className="text-[10px] font-semibold text-slate-500 dark:text-stone-400">
                  Altezza da terra (m)
                </label>
                <input
                  type="text"
                  inputMode="decimal"
                  disabled={selectedOpeningData.opening.kind === 'PORTA'}
                  value={
                    selectedOpeningData.opening.kind === 'PORTA'
                      ? '0.00'
                      : opSillInput
                  }
                  onChange={(e) => setOpSillInput(e.target.value)}
                  className="w-full min-w-0 px-2 py-1.5 text-xs font-mono font-bold bg-slate-50 dark:bg-stone-900 border border-slate-300 dark:border-stone-700 rounded-lg disabled:opacity-60 focus:outline-none focus:border-[#E30613]"
                />
              </div>
            </div>

            {/* Extra controls for PORTA: cerniera & verso di apertura */}
            {selectedOpeningData.opening.kind === 'PORTA' && (
              <div className="grid grid-cols-2 gap-2 pt-1 border-t border-slate-100 dark:border-stone-800">
                <button
                  type="button"
                  disabled={isClosed}
                  onClick={() => {
                    const nextHinge: OpeningHingeSide =
                      selectedOpeningData.opening.hingeSide === 'RIGHT'
                        ? 'LEFT'
                        : 'RIGHT';
                    handleSaveOpeningProps({ hingeSide: nextHinge });
                  }}
                  className="min-h-[38px] px-2.5 py-1.5 rounded-lg border border-slate-200 dark:border-stone-700 bg-slate-50 dark:bg-stone-800 hover:bg-slate-100 dark:hover:bg-stone-700 text-[11px] font-semibold flex items-center justify-center gap-1.5"
                >
                  <ArrowLeftRight className="w-3.5 h-3.5 text-[#E30613]" />
                  <span>
                    Cerniera:{' '}
                    {selectedOpeningData.opening.hingeSide === 'RIGHT'
                      ? 'Destra'
                      : 'Sinistra'}
                  </span>
                </button>

                <button
                  type="button"
                  disabled={isClosed}
                  onClick={() => {
                    const nextSwing: OpeningSwingSide =
                      selectedOpeningData.opening.swingSide === 'OUTWARD'
                        ? 'INWARD'
                        : 'OUTWARD';
                    handleSaveOpeningProps({ swingSide: nextSwing });
                  }}
                  className="min-h-[38px] px-2.5 py-1.5 rounded-lg border border-slate-200 dark:border-stone-700 bg-slate-50 dark:bg-stone-800 hover:bg-slate-100 dark:hover:bg-stone-700 text-[11px] font-semibold flex items-center justify-center gap-1.5"
                >
                  <FlipVertical2 className="w-3.5 h-3.5 text-[#E30613]" />
                  <span>
                    Apertura:{' '}
                    {selectedOpeningData.opening.swingSide === 'OUTWARD'
                      ? 'Esterna'
                      : 'Interna'}
                  </span>
                </button>
              </div>
            )}

            <div className="flex items-center justify-between gap-2">
              <span className="text-[10px] text-slate-500 dark:text-stone-400">
                {selectedOpeningData.opening.kind === 'FINESTRA'
                  ? 'Le nuove finestre erediteranno queste misure.'
                  : 'Le nuove porte erediteranno larghezza e altezza.'}
              </span>
              <button
                type="button"
                disabled={isClosed}
                onClick={() => {
                  handleSaveOpeningProps();
                  setSelectedOpeningRef(null);
                }}
                className="min-h-[38px] px-3.5 bg-slate-900 dark:bg-white text-white dark:text-slate-900 rounded-lg text-xs font-bold flex items-center gap-1 shrink-0"
              >
                <Check className="w-3.5 h-3.5" />
                Salva
              </button>
            </div>
          </div>
        )}

        {/* FLOATING TENDINA 3: QUOTA CLICCABILE (SPALLETTA SX / PILASTRINO / SPALLETTA DX) */}
        {selectedQuoteData && (
          <div
            onPointerDown={(e) => e.stopPropagation()}
            className="absolute bottom-[max(0.75rem,env(safe-area-inset-bottom,0px))] left-3 right-3 sm:left-auto sm:right-4 sm:bottom-4 sm:w-88 bg-white dark:bg-[#1C1917] border border-slate-200 dark:border-stone-700 rounded-2xl p-3.5 shadow-xl z-20 flex flex-col gap-2.5"
          >
            <div className="flex items-center justify-between gap-2">
              <div className="flex items-center gap-1.5">
                <Ruler className="w-4 h-4 text-amber-600 dark:text-amber-400" />
                <span className="text-xs font-bold text-slate-900 dark:text-white">
                  {selectedQuoteData.span.label} ({selectedQuoteData.wall.code})
                </span>
              </div>
              <button
                type="button"
                onClick={() => setSelectedQuoteRef(null)}
                className="p-1 text-slate-400 hover:text-slate-700 dark:hover:text-white rounded-md"
              >
                <X className="w-4 h-4" />
              </button>
            </div>

            <div className="flex items-center gap-1.5">
              <input
                type="text"
                autoFocus
                inputMode="decimal"
                value={quoteInput}
                onChange={(e) => setQuoteInput(e.target.value)}
                onKeyDown={(e) => e.key === 'Enter' && handleApplyQuoteEdit()}
                placeholder="0.000"
                className="flex-1 min-w-0 px-2.5 py-2 text-sm font-mono font-bold bg-slate-50 dark:bg-stone-900 border border-slate-300 dark:border-stone-700 rounded-lg focus:outline-none focus:border-amber-500"
              />
              <button
                type="button"
                disabled={isClosed || isOcrRunning}
                onClick={handleMeasureQuoteDisto}
                className="min-h-[38px] px-2.5 bg-[#E30613] hover:bg-red-700 text-white rounded-lg text-xs font-bold flex items-center gap-1 shrink-0"
              >
                <ScanText className="w-3.5 h-3.5" />
                DISTO
              </button>
              <button
                type="button"
                disabled={isClosed}
                onClick={() => handleApplyQuoteEdit()}
                className="min-h-[38px] px-3 bg-slate-900 dark:bg-white text-white dark:text-slate-900 rounded-lg text-xs font-bold flex items-center gap-1 shrink-0"
              >
                <Check className="w-3.5 h-3.5" />
                Applica
              </button>
            </div>

            <p className="text-[11px] text-slate-500 dark:text-stone-400">
              {selectedQuoteData.span.kind === 'LEFT_JAMB'
                ? 'Il serramento trasla mantenendo fissa la propria larghezza e aggiornando la quota opposta.'
                : selectedQuoteData.span.kind === 'RIGHT_JAMB'
                  ? 'Il serramento trasla mantenendo fissa la propria larghezza e aggiornando la quota a sinistra.'
                  : 'Regola lo spazio libero (pilastrino) tra i due serramenti sul muro.'}
            </p>
          </div>
        )}
      </div>
    </div>
  );
}
