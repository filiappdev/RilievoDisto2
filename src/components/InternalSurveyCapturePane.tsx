import { useEffect, useId, useMemo, useRef, useState } from 'react';
import {
  AlertTriangle,
  ArrowRight,
  Camera,
  CheckCircle2,
  ChevronLeft,
  ChevronRight,
  Clock,
  Compass,
  Hand,
  Layers,
  Loader2,
  Lock,
  Maximize2,
  Pencil,
  PenTool,
  Plus,
  RotateCcw,
  Ruler,
  ScanText,
  Unlock,
  ZoomIn,
  ZoomOut,
} from 'lucide-react';
import { ScaledPlanEditorModal } from './ScaledPlanEditorModal';
import {
  buildWallsFromSketchVertices,
  createEmptyFloor,
  createEmptyRoom,
  getDefaultFloorName,
  getDefaultLShapedVertices,
  getDefaultRectangularVertices,
  getRecommendedDiagonalsForVertices,
  makeInternalId,
  normalizeFreehandStrokeToVertices,
  Point2D,
  solveRoomPolygon,
} from '../services/internalGeometry';
import {
  DistoModel,
  InternalRoom,
  InternalSurveyData,
  PhotoSource,
  ProjectStatus,
  RoomSketchVertex,
} from '../types/survey';

interface InternalSurveyCapturePaneProps {
  internalData: InternalSurveyData;
  distoModel: DistoModel;
  projectStatus: ProjectStatus;
  photoSource: PhotoSource;
  isOcrRunning: boolean;
  onUpdateInternalData: (updater: (prev: InternalSurveyData) => InternalSurveyData) => void;
  onRequestDistoOcr: (callback: (measure: string, imgPath: string | null) => void) => void;
  onRequestOpeningPhoto?: (label: string, callback: (imgPath: string) => void) => void;
  onPreviewPhoto: (path: string, title: string) => void;
}

export function InternalSurveyCapturePane({
  internalData,
  distoModel,
  projectStatus,
  photoSource,
  isOcrRunning,
  onUpdateInternalData,
  onRequestDistoOcr,
  onPreviewPhoto,
}: InternalSurveyCapturePaneProps) {
  const isClosed = projectStatus === 'CLOSED';

  // Floors & Rooms references
  const floors = internalData.floors.length > 0 ? internalData.floors : [createEmptyFloor(0, 'Piano Terra')];
  const activeFloorId = internalData.activeFloorId || floors[0]?.id;
  const activeFloor = floors.find((f) => f.id === activeFloorId) || floors[0];

  const currentFloorRooms = internalData.rooms.filter((r) => r.floorId === activeFloorId);
  const rooms = currentFloorRooms.length > 0 ? currentFloorRooms : [createEmptyRoom(activeFloorId, 1, 'Vano 1')];
  const activeRoomId = internalData.activeRoomId || rooms[0]?.id;
  const activeRoom = rooms.find((r) => r.id === activeRoomId) || rooms[0];

  // Active wall cursor
  const activeWallId = internalData.activeWallId || activeRoom.walls[0]?.id;
  const activeWall = activeRoom.walls.find((w) => w.id === activeWallId) || activeRoom.walls[0];

  // Vertices of the active room (defaults to 4 corners A, B, C, D)
  const vertices: RoomSketchVertex[] = useMemo(() => {
    if (activeRoom.sketchVertices && activeRoom.sketchVertices.length >= 3) {
      return activeRoom.sketchVertices;
    }
    return getDefaultRectangularVertices();
  }, [activeRoom.sketchVertices]);

  // Sketch Mode: DRAW (finger/pen sketch) vs PHOTO (background photo with overlay vertices)
  const sketchMode = activeRoom.sketchMode || 'DRAW';

  // Photo transform state (zoom & pan to focus on specific room inside a large floorplan photo)
  const [photoZoom, setPhotoZoom] = useState<number>(activeRoom.photoZoom ?? 1);
  const [photoPan, setPhotoPan] = useState<{ x: number; y: number }>({
    x: activeRoom.photoPanX ?? 0,
    y: activeRoom.photoPanY ?? 0,
  });
  const [photoToolMode, setPhotoToolMode] = useState<'VERTICES' | 'PAN_PHOTO'>('VERTICES');
  const [isPhotoLocked, setIsPhotoLocked] = useState(false);
  const [isPanningPhoto, setIsPanningPhoto] = useState(false);
  const panStartRef = useRef<{ clientX: number; clientY: number; initX: number; initY: number } | null>(null);

  // Sync photo transform when room metadata changes
  useEffect(() => {
    setPhotoZoom(activeRoom.photoZoom ?? 1);
    setPhotoPan({
      x: activeRoom.photoPanX ?? 0,
      y: activeRoom.photoPanY ?? 0,
    });
  }, [activeRoom.id, activeRoom.photoZoom, activeRoom.photoPanX, activeRoom.photoPanY]);

  // Reset tool mode & photo lock only when switching to another room
  useEffect(() => {
    setPhotoToolMode('VERTICES');
    setIsPhotoLocked(false);
  }, [activeRoom.id]);

  // Unique SVG pattern/clipPath IDs (avoids collision between hidden desktop & mobile panes)
  const uid = useId();
  const smallGridId = `smallGrid-${uid}`;
  const gridId = `grid-${uid}`;
  const loupeClipId = `precisionLoupeClip-${uid}`;

  // Drawing & Canvas measurement state
  const svgContainerRef = useRef<HTMLDivElement>(null);
  const photoInputRef = useRef<HTMLInputElement>(null);
  const [containerSize, setContainerSize] = useState<{ width: number; height: number }>({ width: 360, height: 360 });
  const [isDrawing, setIsDrawing] = useState(false);
  const [strokePoints, setStrokePoints] = useState<Point2D[]>([]);
  const [draggingVertexId, setDraggingVertexId] = useState<string | null>(null);
  const dragOffsetRef = useRef<{ dx: number; dy: number }>({ dx: 0, dy: 0 });
  const [localVertices, setLocalVertices] = useState<RoomSketchVertex[]>(vertices);

  // Track container pixel dimensions accurately
  useEffect(() => {
    if (!svgContainerRef.current) return;
    const updateSize = () => {
      if (svgContainerRef.current) {
        const rect = svgContainerRef.current.getBoundingClientRect();
        if (rect.width > 0 && rect.height > 0) {
          setContainerSize({ width: rect.width, height: rect.height });
        }
      }
    };
    updateSize();
    const ro = new ResizeObserver(updateSize);
    ro.observe(svgContainerRef.current);
    return () => ro.disconnect();
  }, []);

  // Sync local vertices when active room changes and not dragging
  useEffect(() => {
    if (!draggingVertexId) {
      setLocalVertices(vertices);
    }
  }, [vertices, draggingVertexId]);

  // Wall measurement input
  const [manualMeasureInput, setManualMeasureInput] = useState<string>('');
  useEffect(() => {
    if (activeWall) {
      setManualMeasureInput(activeWall.totalLengthM || '');
    }
  }, [activeWall]);

  // Ceiling height state
  const [ceilingHeightInput, setCeilingHeightInput] = useState<string>(activeRoom.ceilingHeightM || '');
  useEffect(() => {
    setCeilingHeightInput(activeRoom.ceilingHeightM || '');
  }, [activeRoom.ceilingHeightM]);

  // Modals for adding / renaming floor / room
  const [showFloorModal, setShowFloorModal] = useState(false);
  const [newFloorName, setNewFloorName] = useState('');
  const [showRenameFloorModal, setShowRenameFloorModal] = useState(false);
  const [renameFloorInput, setRenameFloorInput] = useState('');
  const [showRoomModal, setShowRoomModal] = useState(false);
  const [newRoomName, setNewRoomName] = useState('');

  // Active diagonal for measurement
  const diagonals = activeRoom.diagonals;
  const [activeDiagId, setActiveDiagId] = useState<string>(diagonals[0]?.id || '');
  const activeDiag = diagonals.find((d) => d.id === activeDiagId) || diagonals[0];
  const [diagMeasureInput, setDiagMeasureInput] = useState<string>('');
  useEffect(() => {
    if (activeDiag) {
      setDiagMeasureInput(activeDiag.lengthM || '');
    }
  }, [activeDiag]);

  // Solved polygon for real-time squareness feedback
  const solved = useMemo(() => solveRoomPolygon(activeRoom), [activeRoom]);
  const [showScaledPlanEditor, setShowScaledPlanEditor] = useState(false);

  // Coordinate mapping between vertex percentage (0..100) and rendered screen pixels
  const effectiveZoom = sketchMode === 'PHOTO' ? photoZoom : 1;
  const effectivePanX = sketchMode === 'PHOTO' ? photoPan.x : 0;
  const effectivePanY = sketchMode === 'PHOTO' ? photoPan.y : 0;

  const toScreenPx = (xPct: number, yPct: number) => {
    const baseX = (xPct / 100) * containerSize.width;
    const baseY = (yPct / 100) * containerSize.height;
    return {
      x: effectivePanX + baseX * effectiveZoom,
      y: effectivePanY + baseY * effectiveZoom,
    };
  };

  const toVertexPct = (screenX: number, screenY: number) => {
    const baseX = (screenX - effectivePanX) / effectiveZoom;
    const baseY = (screenY - effectivePanY) / effectiveZoom;
    return {
      xPct: Math.round(Math.max(0, Math.min(100, (baseX / containerSize.width) * 100)) * 100) / 100,
      yPct: Math.round(Math.max(0, Math.min(100, (baseY / containerSize.height) * 100)) * 100) / 100,
    };
  };

  // Switch Floor
  const handleSelectFloor = (floorId: string) => {
    const floorRooms = internalData.rooms.filter((r) => r.floorId === floorId);
    const targetRoomId = floorRooms[0]?.id;
    onUpdateInternalData((prev) => ({
      ...prev,
      activeFloorId: floorId,
      activeRoomId: targetRoomId || prev.activeRoomId,
      activeWallId: floorRooms[0]?.walls[0]?.id || prev.activeWallId,
    }));
  };

  // Add Floor
  const handleCreateFloor = () => {
    const name = newFloorName.trim() || getDefaultFloorName(floors.length);
    const newFloor = createEmptyFloor(floors.length, name);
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

  // Rename active Floor
  const handleRenameFloor = () => {
    if (isClosed || !activeFloor) return;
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

  // Switch Room
  const handleSelectRoom = (roomId: string) => {
    const target = internalData.rooms.find((r) => r.id === roomId);
    onUpdateInternalData((prev) => ({
      ...prev,
      activeRoomId: roomId,
      activeWallId: target?.walls[0]?.id || prev.activeWallId,
    }));
  };

  // Add Room
  const handleCreateRoom = () => {
    const name = newRoomName.trim() || `Vano ${rooms.length + 1}`;
    const newRoom = createEmptyRoom(activeFloorId, rooms.length + 1, name);
    onUpdateInternalData((prev) => ({
      ...prev,
      rooms: [...prev.rooms, newRoom],
      activeRoomId: newRoom.id,
      activeWallId: newRoom.walls[0]?.id,
    }));
    setNewRoomName('');
    setShowRoomModal(false);
  };

  // Update room metadata
  const handleUpdateRoomMeta = (patch: Partial<InternalRoom>) => {
    onUpdateInternalData((prev) => ({
      ...prev,
      rooms: prev.rooms.map((r) => (r.id === activeRoom.id ? { ...r, ...patch, updatedAtMillis: Date.now() } : r)),
    }));
  };

  // Switch Sketch Mode (DRAW vs PHOTO)
  const handleSetSketchMode = (mode: 'DRAW' | 'PHOTO') => {
    handleUpdateRoomMeta({ sketchMode: mode });
  };

  // Photo Zoom controls
  const photoZoomRef = useRef<number>(photoZoom);
  useEffect(() => {
    photoZoomRef.current = photoZoom;
  }, [photoZoom]);

  const handleZoomPhoto = (delta: number) => {
    if (isPhotoLocked) return;
    const next = Math.max(
      0.6,
      Math.min(5.0, Math.round((photoZoomRef.current + delta) * 10) / 10),
    );
    photoZoomRef.current = next;
    setPhotoZoom(next);
    handleUpdateRoomMeta({ photoZoom: next });
  };

  const handleResetPhotoZoomPan = () => {
    if (isPhotoLocked) return;
    photoZoomRef.current = 1;
    setPhotoZoom(1);
    setPhotoPan({ x: 0, y: 0 });
    handleUpdateRoomMeta({ photoZoom: 1, photoPanX: 0, photoPanY: 0 });
  };

  const handleTogglePhotoLock = () => {
    setIsPhotoLocked((prev) => {
      const nextLocked = !prev;
      if (nextLocked) {
        setPhotoToolMode('VERTICES');
        setIsPanningPhoto(false);
        panStartRef.current = null;
      }
      return nextLocked;
    });
  };

  // Photo upload handler
  const handlePhotoUpload = (e: React.ChangeEvent<HTMLInputElement>) => {
    const file = e.target.files?.[0];
    if (!file) return;
    const reader = new FileReader();
    reader.onload = () => {
      const dataUrl = reader.result as string;
      handleUpdateRoomMeta({
        sketchPhotoPath: dataUrl,
        sketchMode: 'PHOTO',
        photoZoom: 1,
        photoPanX: 0,
        photoPanY: 0,
      });
      setPhotoZoom(1);
      setPhotoPan({ x: 0, y: 0 });
    };
    reader.readAsDataURL(file);
    e.target.value = '';
  };

  // Pointer down on canvas
  const handlePointerDown = (e: React.PointerEvent<HTMLDivElement>) => {
    if (isClosed) return;
    if (draggingVertexId) return; // Vertex handle takes priority

    // If in Photo Pan Mode (and photo is not locked): begin panning photo
    if (sketchMode === 'PHOTO' && photoToolMode === 'PAN_PHOTO' && !isPhotoLocked) {
      setIsPanningPhoto(true);
      panStartRef.current = {
        clientX: e.clientX,
        clientY: e.clientY,
        initX: photoPan.x,
        initY: photoPan.y,
      };
      (e.target as HTMLElement).setPointerCapture?.(e.pointerId);
      return;
    }

    // In Draw Mode: begin drawing freehand stroke
    if (sketchMode === 'DRAW') {
      const rect = svgContainerRef.current?.getBoundingClientRect();
      if (!rect) return;
      const ptX = e.clientX - rect.left;
      const ptY = e.clientY - rect.top;

      setIsDrawing(true);
      setStrokePoints([{ x: ptX, y: ptY }]);
      (e.target as HTMLElement).setPointerCapture?.(e.pointerId);
    }
  };

  // Pointer move on canvas
  const handlePointerMove = (e: React.PointerEvent<HTMLDivElement>) => {
    // 1. Dragging a vertex handle
    if (draggingVertexId) {
      const rect = svgContainerRef.current?.getBoundingClientRect();
      if (!rect) return;
      const screenX = e.clientX - rect.left + dragOffsetRef.current.dx;
      const screenY = e.clientY - rect.top + dragOffsetRef.current.dy;
      const { xPct, yPct } = toVertexPct(screenX, screenY);

      setLocalVertices((prev) =>
        prev.map((v) => (v.id === draggingVertexId ? { ...v, xPct, yPct } : v)),
      );
      return;
    }

    // 2. Panning the photo
    if (isPanningPhoto && panStartRef.current) {
      const dx = e.clientX - panStartRef.current.clientX;
      const dy = e.clientY - panStartRef.current.clientY;
      const newPanX = Math.round(panStartRef.current.initX + dx);
      const newPanY = Math.round(panStartRef.current.initY + dy);
      setPhotoPan({ x: newPanX, y: newPanY });
      return;
    }

    // 3. Drawing freehand stroke
    if (!isDrawing) return;
    const rect = svgContainerRef.current?.getBoundingClientRect();
    if (!rect) return;
    const ptX = e.clientX - rect.left;
    const ptY = e.clientY - rect.top;
    setStrokePoints((prev) => [...prev, { x: ptX, y: ptY }]);
  };

  // Pointer up on canvas
  const handlePointerUp = () => {
    // Commit dragged vertex
    if (draggingVertexId) {
      const updatedWalls = buildWallsFromSketchVertices(localVertices, activeRoom.walls);
      const updatedDiags = getRecommendedDiagonalsForVertices(localVertices, activeRoom.diagonals);
      onUpdateInternalData((prev) => ({
        ...prev,
        rooms: prev.rooms.map((r) =>
          r.id === activeRoom.id
            ? {
                ...r,
                sketchVertices: localVertices,
                walls: updatedWalls,
                diagonals: updatedDiags,
                updatedAtMillis: Date.now(),
              }
            : r,
        ),
      }));
      dragOffsetRef.current = { dx: 0, dy: 0 };
      setDraggingVertexId(null);
      return;
    }

    // Commit photo pan
    if (isPanningPhoto) {
      setIsPanningPhoto(false);
      panStartRef.current = null;
      handleUpdateRoomMeta({ photoPanX: photoPan.x, photoPanY: photoPan.y });
      return;
    }

    // Commit freehand stroke
    if (!isDrawing) return;
    setIsDrawing(false);

    if (strokePoints.length >= 8) {
      const w = containerSize.width || 360;
      const h = containerSize.height || 360;
      const normalizedVerts = normalizeFreehandStrokeToVertices(strokePoints, w, h);
      const newWalls = buildWallsFromSketchVertices(normalizedVerts, activeRoom.walls);
      const newDiags = getRecommendedDiagonalsForVertices(normalizedVerts, activeRoom.diagonals);

      setLocalVertices(normalizedVerts);
      onUpdateInternalData((prev) => ({
        ...prev,
        rooms: prev.rooms.map((r) =>
          r.id === activeRoom.id
            ? {
                ...r,
                sketchVertices: normalizedVerts,
                walls: newWalls,
                diagonals: newDiags,
                updatedAtMillis: Date.now(),
              }
            : r,
        ),
        activeWallId: newWalls[0]?.id,
      }));
    }
    setStrokePoints([]);
  };

  // Mouse wheel zoom over photo canvas
  const handleWheelZoom = (e: React.WheelEvent<HTMLDivElement>) => {
    if (sketchMode !== 'PHOTO' || !activeRoom.sketchPhotoPath || isPhotoLocked) return;
    e.preventDefault();
    const delta = e.deltaY < 0 ? 0.2 : -0.2;
    handleZoomPhoto(delta);
  };

  // Force close / normalize button
  const handleForceNormalizeClose = () => {
    if (strokePoints.length >= 6) {
      const w = containerSize.width || 360;
      const h = containerSize.height || 360;
      const normalizedVerts = normalizeFreehandStrokeToVertices(strokePoints, w, h);
      const newWalls = buildWallsFromSketchVertices(normalizedVerts, activeRoom.walls);
      const newDiags = getRecommendedDiagonalsForVertices(normalizedVerts, activeRoom.diagonals);
      setLocalVertices(normalizedVerts);
      onUpdateInternalData((prev) => ({
        ...prev,
        rooms: prev.rooms.map((r) =>
          r.id === activeRoom.id
            ? {
                ...r,
                sketchVertices: normalizedVerts,
                walls: newWalls,
                diagonals: newDiags,
                updatedAtMillis: Date.now(),
              }
            : r,
        ),
        activeWallId: newWalls[0]?.id,
      }));
      setStrokePoints([]);
      setIsDrawing(false);
    }
  };

  // Reset to 4 corners
  const handleResetToRectangle = () => {
    const rectVerts = getDefaultRectangularVertices();
    const newWalls = buildWallsFromSketchVertices(rectVerts, activeRoom.walls);
    const newDiags = getRecommendedDiagonalsForVertices(rectVerts, activeRoom.diagonals);
    setLocalVertices(rectVerts);
    onUpdateInternalData((prev) => ({
      ...prev,
      rooms: prev.rooms.map((r) =>
        r.id === activeRoom.id
          ? {
              ...r,
              sketchVertices: rectVerts,
              walls: newWalls,
              diagonals: newDiags,
              updatedAtMillis: Date.now(),
            }
          : r,
      ),
      activeWallId: newWalls[0]?.id,
    }));
  };

  // Preset to L-shaped 6 corners
  const handlePresetLShaped = () => {
    const lVerts = getDefaultLShapedVertices();
    const newWalls = buildWallsFromSketchVertices(lVerts, activeRoom.walls);
    const newDiags = getRecommendedDiagonalsForVertices(lVerts, activeRoom.diagonals);
    setLocalVertices(lVerts);
    onUpdateInternalData((prev) => ({
      ...prev,
      rooms: prev.rooms.map((r) =>
        r.id === activeRoom.id
          ? {
              ...r,
              sketchVertices: lVerts,
              walls: newWalls,
              diagonals: newDiags,
              updatedAtMillis: Date.now(),
            }
          : r,
      ),
      activeWallId: newWalls[0]?.id,
    }));
  };

  // Add vertex to polygon
  const handleAddVertex = () => {
    if (isClosed) return;
    const n = localVertices.length;
    if (n >= 12) return;
    const vLast = localVertices[n - 1];
    const vFirst = localVertices[0];
    const newX = Math.round(((vLast.xPct + vFirst.xPct) / 2) * 100) / 100;
    const newY = Math.round(((vLast.yPct + vFirst.yPct) / 2) * 100) / 100;
    const newVert: RoomSketchVertex = {
      id: makeInternalId('vx'),
      label: String.fromCharCode(65 + n),
      xPct: newX,
      yPct: newY,
    };
    const updated = [...localVertices, newVert];
    const newWalls = buildWallsFromSketchVertices(updated, activeRoom.walls);
    const newDiags = getRecommendedDiagonalsForVertices(updated, activeRoom.diagonals);
    setLocalVertices(updated);
    onUpdateInternalData((prev) => ({
      ...prev,
      rooms: prev.rooms.map((r) =>
        r.id === activeRoom.id
          ? {
              ...r,
              sketchVertices: updated,
              walls: newWalls,
              diagonals: newDiags,
              updatedAtMillis: Date.now(),
            }
          : r,
      ),
    }));
  };

  // Remove last vertex from polygon (minimum 3 vertices)
  const handleRemoveVertex = () => {
    if (isClosed) return;
    const n = localVertices.length;
    if (n <= 3) return;
    const updated = localVertices.slice(0, n - 1);
    const newWalls = buildWallsFromSketchVertices(updated, activeRoom.walls);
    const newDiags = getRecommendedDiagonalsForVertices(updated, activeRoom.diagonals);
    setLocalVertices(updated);
    onUpdateInternalData((prev) => ({
      ...prev,
      rooms: prev.rooms.map((r) =>
        r.id === activeRoom.id
          ? {
              ...r,
              sketchVertices: updated,
              walls: newWalls,
              diagonals: newDiags,
              updatedAtMillis: Date.now(),
            }
          : r,
      ),
      activeWallId: newWalls.some((w) => w.id === prev.activeWallId)
        ? prev.activeWallId
        : newWalls[0]?.id,
    }));
  };

  // Measure active wall with Leica DISTO OCR
  const handleMeasureActiveWallDisto = () => {
    if (isClosed || isOcrRunning) return;
    onRequestDistoOcr((measure, imgPath) => {
      onUpdateInternalData((prev) => ({
        ...prev,
        rooms: prev.rooms.map((r) => {
          if (r.id !== activeRoom.id) return r;
          return {
            ...r,
            walls: r.walls.map((w) => {
              if (w.id !== activeWall.id) return w;
              return {
                ...w,
                totalLengthM: measure,
                totalScreenImgPath: imgPath,
              };
            }),
            updatedAtMillis: Date.now(),
          };
        }),
      }));
      setManualMeasureInput(measure);
    });
  };

  // Save manual wall measure
  const handleSaveManualWallMeasure = () => {
    if (isClosed || !activeWall) return;
    onUpdateInternalData((prev) => ({
      ...prev,
      rooms: prev.rooms.map((r) => {
        if (r.id !== activeRoom.id) return r;
        return {
          ...r,
          walls: r.walls.map((w) => {
            if (w.id !== activeWall.id) return w;
            return {
              ...w,
              totalLengthM: manualMeasureInput.trim(),
            };
          }),
          updatedAtMillis: Date.now(),
        };
      }),
    }));
  };

  // Step to next wall in clockwise order
  const handleStepToNextWall = () => {
    const currentIdx = activeRoom.walls.findIndex((w) => w.id === activeWall.id);
    const nextIdx = (currentIdx + 1) % activeRoom.walls.length;
    const nextWall = activeRoom.walls[nextIdx];
    if (nextWall) {
      onUpdateInternalData((prev) => ({
        ...prev,
        activeWallId: nextWall.id,
      }));
    }
  };

  // Step to previous wall
  const handleStepToPrevWall = () => {
    const currentIdx = activeRoom.walls.findIndex((w) => w.id === activeWall.id);
    const prevIdx = (currentIdx - 1 + activeRoom.walls.length) % activeRoom.walls.length;
    const prevWall = activeRoom.walls[prevIdx];
    if (prevWall) {
      onUpdateInternalData((prev) => ({
        ...prev,
        activeWallId: prevWall.id,
      }));
    }
  };

  // Measure diagonal with Leica DISTO OCR
  const handleMeasureActiveDiagDisto = () => {
    if (isClosed || isOcrRunning || !activeDiag) return;
    onRequestDistoOcr((measure, imgPath) => {
      const updatedRoom: InternalRoom = {
        ...activeRoom,
        diagonals: activeRoom.diagonals.map((d) =>
          d.id === activeDiag.id
            ? { ...d, lengthM: measure, screenImgPath: imgPath }
            : d,
        ),
        updatedAtMillis: Date.now(),
      };
      onUpdateInternalData((prev) => ({
        ...prev,
        rooms: prev.rooms.map((r) => (r.id === activeRoom.id ? updatedRoom : r)),
      }));
      setDiagMeasureInput(measure);
    });
  };

  // Save manual diagonal measure
  const handleSaveManualDiagMeasure = () => {
    if (isClosed || !activeDiag) return;
    const trimmed = diagMeasureInput.trim();
    const updatedRoom: InternalRoom = {
      ...activeRoom,
      diagonals: activeRoom.diagonals.map((d) =>
        d.id === activeDiag.id ? { ...d, lengthM: trimmed } : d,
      ),
      updatedAtMillis: Date.now(),
    };
    onUpdateInternalData((prev) => ({
      ...prev,
      rooms: prev.rooms.map((r) => (r.id === activeRoom.id ? updatedRoom : r)),
    }));
  };

  // Active wall index
  const activeWallIdx = activeRoom.walls.findIndex((w) => w.id === activeWall.id);

  // Active vertex being dragged (for precision loupe)
  const activeDragVertex = draggingVertexId ? localVertices.find((v) => v.id === draggingVertexId) : null;
  const activeDragScreenPos = activeDragVertex ? toScreenPx(activeDragVertex.xPct, activeDragVertex.yPct) : null;

  // Compute Loupe Center coordinates (placed above finger so it never covers the point)
  const loupeRadius = 50;
  const loupeZoom = 2.8;
  const loupeCenterX = activeDragScreenPos
    ? Math.max(loupeRadius + 8, Math.min(containerSize.width - loupeRadius - 8, activeDragScreenPos.x))
    : 0;
  const loupeCenterY = activeDragScreenPos
    ? Math.max(
        loupeRadius + 8,
        Math.min(
          Math.max(loupeRadius + 8, containerSize.height - loupeRadius - 8),
          activeDragScreenPos.y < 110 ? activeDragScreenPos.y + 86 : activeDragScreenPos.y - 86,
        ),
      )
    : 0;

  return (
    <div className="flex flex-col gap-3">
      {/* 1. SEZIONE PIANO & VANI (Floor & Room Bar) */}
      <div className="bg-white dark:bg-slate-900 border border-slate-200 dark:border-slate-800 rounded-2xl p-3.5 shadow-sm flex flex-col gap-2.5">
        {/* Floor selector strip */}
        <div className="flex items-center justify-between gap-2">
          <div className="flex items-center gap-1.5 overflow-x-auto no-scrollbar py-0.5">
            <span className="text-xs font-semibold uppercase tracking-wider text-slate-500 dark:text-slate-400 shrink-0 mr-1 flex items-center gap-1">
              <Layers className="w-3.5 h-3.5" />
              Piano:
            </span>
            {floors.map((floor) => {
              const isCur = floor.id === activeFloorId;
              return (
                <button
                  key={floor.id}
                  type="button"
                  onClick={() => handleSelectFloor(floor.id)}
                  className={`px-3 py-1.5 text-xs font-medium rounded-lg whitespace-nowrap transition-colors shrink-0 ${
                    isCur
                      ? 'bg-slate-900 text-white dark:bg-white dark:text-slate-900 shadow-sm'
                      : 'bg-slate-100 dark:bg-slate-800 text-slate-600 dark:text-slate-300 hover:bg-slate-200'
                  }`}
                >
                  {floor.name}
                </button>
              );
            })}
          </div>

          <div className="flex items-center gap-1.5 shrink-0">
            <button
              type="button"
              disabled={isClosed}
              onClick={() => {
                setRenameFloorInput(activeFloor?.name || '');
                setShowRenameFloorModal(true);
              }}
              className="p-1.5 text-slate-600 hover:bg-slate-100 dark:text-slate-300 dark:hover:bg-slate-800 rounded-lg transition-colors disabled:opacity-45"
              title="Rinomina piano attivo"
            >
              <Pencil className="w-3.5 h-3.5" />
            </button>
            <button
              type="button"
              disabled={isClosed}
              onClick={() => {
                setNewFloorName(getDefaultFloorName(floors.length));
                setShowFloorModal(true);
              }}
              className="px-2.5 py-1.5 text-xs font-medium bg-slate-100 hover:bg-slate-200 dark:bg-slate-800 dark:hover:bg-slate-700 text-slate-700 dark:text-slate-200 rounded-lg flex items-center gap-1 shrink-0 transition-colors"
            >
              <Plus className="w-3.5 h-3.5" />
              Piano
            </button>
          </div>
        </div>

        {/* Room selector strip */}
        <div className="flex items-center justify-between gap-2 pt-1 border-t border-slate-100 dark:border-slate-800">
          <div className="flex items-center gap-1.5 overflow-x-auto no-scrollbar py-0.5">
            <span className="text-xs font-semibold uppercase tracking-wider text-slate-500 dark:text-slate-400 shrink-0 mr-1 flex items-center gap-1">
              <Compass className="w-3.5 h-3.5" />
              Vano:
            </span>
            {rooms.map((room) => {
              const isCur = room.id === activeRoomId;
              return (
                <button
                  key={room.id}
                  type="button"
                  onClick={() => handleSelectRoom(room.id)}
                  className={`px-3 py-1.5 text-xs font-medium rounded-lg whitespace-nowrap transition-colors shrink-0 ${
                    isCur
                      ? 'bg-[#E30613] text-white shadow-sm'
                      : 'bg-slate-100 dark:bg-slate-800 text-slate-600 dark:text-slate-300 hover:bg-slate-200'
                  }`}
                >
                  {room.name}
                </button>
              );
            })}
          </div>

          <button
            type="button"
            disabled={isClosed}
            onClick={() => {
              setNewRoomName(`Vano ${rooms.length + 1}`);
              setShowRoomModal(true);
            }}
            className="px-2.5 py-1.5 text-xs font-medium bg-slate-100 hover:bg-slate-200 dark:bg-slate-800 dark:hover:bg-slate-700 text-slate-700 dark:text-slate-200 rounded-lg flex items-center gap-1 shrink-0 transition-colors"
          >
            <Plus className="w-3.5 h-3.5" />
            Vano
          </button>
        </div>

        {/* Quick Room Properties (Name + Ceiling Height) */}
        <div className="grid grid-cols-2 gap-2 pt-1">
          <div className="flex items-center gap-1.5 bg-slate-50 dark:bg-slate-800/60 px-2.5 py-1.5 rounded-lg border border-slate-200/80 dark:border-slate-700">
            <span className="text-xs text-slate-500 shrink-0">Nome:</span>
            <input
              type="text"
              disabled={isClosed}
              value={activeRoom.name}
              onChange={(e) => handleUpdateRoomMeta({ name: e.target.value })}
              className="w-full text-xs font-semibold bg-transparent border-0 p-0 text-slate-800 dark:text-white focus:outline-none"
              placeholder="es. Soggiorno"
            />
          </div>
          <div className="flex items-center gap-1.5 bg-slate-50 dark:bg-slate-800/60 px-2.5 py-1.5 rounded-lg border border-slate-200/80 dark:border-slate-700">
            <span className="text-xs text-slate-500 shrink-0">H soffitto:</span>
            <input
              type="text"
              disabled={isClosed}
              value={ceilingHeightInput}
              onChange={(e) => {
                setCeilingHeightInput(e.target.value);
                handleUpdateRoomMeta({ ceilingHeightM: e.target.value });
              }}
              className="w-full text-xs font-semibold bg-transparent border-0 p-0 text-slate-800 dark:text-white focus:outline-none"
              placeholder="es. 2.70 m"
            />
          </div>
        </div>
      </div>

      {/* 2. LE DUE CELLE DI SCELTA (Disegna schizzo a mano vs Foto vano da smartphone) */}
      <div className="grid grid-cols-2 gap-2.5">
        <button
          type="button"
          onClick={() => handleSetSketchMode('DRAW')}
          className={`p-3.5 rounded-2xl border text-left transition-all flex items-center gap-3 ${
            sketchMode === 'DRAW'
              ? 'border-[#E30613] bg-[#E30613]/5 shadow-sm ring-1 ring-[#E30613]'
              : 'border-slate-200 dark:border-slate-800 bg-white dark:bg-slate-900 hover:border-slate-300'
          }`}
        >
          <div
            className={`w-11 h-11 rounded-xl flex items-center justify-center shrink-0 ${
              sketchMode === 'DRAW'
                ? 'bg-[#E30613] text-white shadow-sm'
                : 'bg-slate-100 dark:bg-slate-800 text-slate-700 dark:text-slate-200'
            }`}
          >
            <PenTool className="w-5 h-5" />
          </div>
          <div className="min-w-0 flex-1">
            <div className="font-semibold text-sm text-slate-900 dark:text-white flex items-center gap-1.5">
              Disegna schizzo a mano
              {sketchMode === 'DRAW' && <span className="w-2 h-2 rounded-full bg-[#E30613] shrink-0" />}
            </div>
            <div className="text-xs text-slate-500 dark:text-slate-400 truncate">
              Traccia il perimetro con il dito
            </div>
          </div>
        </button>

        <button
          type="button"
          onClick={() => {
            if (activeRoom.sketchPhotoPath) {
              handleSetSketchMode('PHOTO');
            } else {
              photoInputRef.current?.click();
            }
          }}
          className={`p-3.5 rounded-2xl border text-left transition-all flex items-center gap-3 ${
            sketchMode === 'PHOTO'
              ? 'border-[#E30613] bg-[#E30613]/5 shadow-sm ring-1 ring-[#E30613]'
              : 'border-slate-200 dark:border-slate-800 bg-white dark:bg-slate-900 hover:border-slate-300'
          }`}
        >
          <div
            className={`w-11 h-11 rounded-xl flex items-center justify-center shrink-0 ${
              sketchMode === 'PHOTO'
                ? 'bg-[#E30613] text-white shadow-sm'
                : 'bg-slate-100 dark:bg-slate-800 text-slate-700 dark:text-slate-200'
            }`}
          >
            <Camera className="w-5 h-5" />
          </div>
          <div className="min-w-0 flex-1">
            <div className="font-semibold text-sm text-slate-900 dark:text-white flex items-center gap-1.5">
              Foto vano da smartphone
              {sketchMode === 'PHOTO' && <span className="w-2 h-2 rounded-full bg-[#E30613] shrink-0" />}
            </div>
            <div className="text-xs text-slate-500 dark:text-slate-400 truncate">
              {activeRoom.sketchPhotoPath ? 'Foto caricata · Zoom e vertici' : 'Scatta con fotocamera o galleria'}
            </div>
          </div>
        </button>
      </div>

      <input
        ref={photoInputRef}
        type="file"
        accept="image/*"
        capture={photoSource === 'CAMERA' ? 'environment' : undefined}
        onChange={handlePhotoUpload}
        className="hidden"
      />

      {/* 3. INTERACTIVE CANVAS: TOUCH SCHIZZO O FOTO CON VERTICI TECNICI & LENTE */}
      <div className="bg-white dark:bg-slate-900 border border-slate-200 dark:border-slate-800 rounded-2xl overflow-hidden shadow-sm flex flex-col">
        {/* Canvas Toolbar Header */}
        <div className="px-3.5 py-2.5 bg-slate-50 dark:bg-slate-800/80 border-b border-slate-200 dark:border-slate-800 flex flex-wrap items-center justify-between gap-2">
          <div className="flex items-center gap-2">
            <span className="text-xs font-semibold text-slate-700 dark:text-slate-200 flex items-center gap-1">
              {sketchMode === 'DRAW' ? (
                <>
                  <PenTool className="w-3.5 h-3.5 text-[#E30613]" />
                  Schizzo schermo ({localVertices.length} vertici da A a {String.fromCharCode(65 + localVertices.length - 1)})
                </>
              ) : (
                <>
                  <Camera className="w-3.5 h-3.5 text-[#E30613]" />
                  Foto vano ({localVertices.length} vertici tecnici)
                </>
              )}
            </span>
          </div>

          {/* Controls: DRAW presets vs PHOTO zoom & pan tools */}
          <div className="flex items-center gap-1.5 flex-wrap">
            {sketchMode === 'DRAW' ? (
              <>
                <button
                  type="button"
                  onClick={handleForceNormalizeClose}
                  className="px-2 py-1 text-xs font-semibold bg-[#E30613] text-white rounded-md hover:bg-red-700 transition-colors shadow-sm"
                  title="Collega l'ultimo punto e normalizza in segmenti dritti"
                >
                  Chiudi stanza
                </button>
                <button
                  type="button"
                  onClick={handleResetToRectangle}
                  className="px-2 py-1 text-xs bg-slate-200 dark:bg-slate-700 text-slate-700 dark:text-slate-200 rounded-md hover:bg-slate-300 transition-colors"
                  title="Reimposta forma a rettangolo (4 vertici A..D)"
                >
                  4 Angoli
                </button>
                <button
                  type="button"
                  onClick={handlePresetLShaped}
                  className="px-2 py-1 text-xs bg-slate-200 dark:bg-slate-700 text-slate-700 dark:text-slate-200 rounded-md hover:bg-slate-300 transition-colors"
                  title="Reimposta forma a L (6 vertici A..F)"
                >
                  A &quot;L&quot;
                </button>
                <button
                  type="button"
                  disabled={isClosed || localVertices.length >= 12}
                  onClick={handleAddVertex}
                  className="px-2 py-1 text-xs bg-slate-200 dark:bg-slate-700 text-slate-700 dark:text-slate-200 rounded-md hover:bg-slate-300 dark:hover:bg-slate-600 disabled:opacity-45 disabled:cursor-not-allowed transition-colors whitespace-nowrap shrink-0"
                  title="Aggiungi un nuovo vertice al poligono"
                >
                  + Vertice
                </button>
                <button
                  type="button"
                  disabled={isClosed || localVertices.length <= 3}
                  onClick={handleRemoveVertex}
                  className="px-2 py-1 text-xs bg-slate-200 dark:bg-slate-700 text-slate-700 dark:text-slate-200 rounded-md hover:bg-slate-300 dark:hover:bg-slate-600 disabled:opacity-45 disabled:cursor-not-allowed transition-colors whitespace-nowrap shrink-0"
                  title={
                    localVertices.length <= 3
                      ? 'Un poligono chiuso richiede almeno 3 vertici'
                      : "Rimuovi l'ultimo vertice del poligono"
                  }
                >
                  - Vertice
                </button>
              </>
            ) : (
              <>
                {/* Photo Zoom and Pan Toolbar */}
                <div className="flex items-center bg-white dark:bg-slate-900 border border-slate-200 dark:border-slate-700 rounded-lg p-0.5 shadow-xs">
                  <button
                    type="button"
                    onClick={() => setPhotoToolMode('VERTICES')}
                    className={`px-2 py-1 text-xs font-medium rounded-md transition-colors flex items-center gap-1 ${
                      photoToolMode === 'VERTICES'
                        ? 'bg-slate-900 text-white dark:bg-white dark:text-slate-900 font-semibold'
                        : 'text-slate-600 dark:text-slate-400 hover:text-slate-900'
                    }`}
                    title="Modalità posizionamento vertici della stanza"
                  >
                    <span>🎯 Vertici</span>
                  </button>
                  <button
                    type="button"
                    disabled={isPhotoLocked}
                    onClick={() => setPhotoToolMode('PAN_PHOTO')}
                    className={`px-2 py-1 text-xs font-medium rounded-md transition-colors flex items-center gap-1 whitespace-nowrap shrink-0 ${
                      isPhotoLocked
                        ? 'text-slate-400 dark:text-slate-600 cursor-not-allowed opacity-60'
                        : photoToolMode === 'PAN_PHOTO'
                          ? 'bg-[#E30613] text-white font-semibold'
                          : 'text-slate-600 dark:text-slate-400 hover:text-slate-900'
                    }`}
                    title={
                      isPhotoLocked
                        ? 'Foto bloccata: sblocca per spostare la foto'
                        : 'Modalità sposta e ridimensiona foto (trascina per centrare la stanza)'
                    }
                  >
                    <Hand className="w-3.5 h-3.5" />
                    <span>Sposta foto</span>
                  </button>
                </div>

                {/* Zoom +/- controls */}
                <div className="flex items-center gap-1 bg-white dark:bg-slate-900 border border-slate-200 dark:border-slate-700 rounded-lg px-1 py-0.5 shadow-xs">
                  <button
                    type="button"
                    disabled={isPhotoLocked}
                    onClick={() => handleZoomPhoto(-0.25)}
                    className={`p-1 rounded transition-colors ${
                      isPhotoLocked
                        ? 'text-slate-300 dark:text-slate-600 cursor-not-allowed'
                        : 'text-slate-600 dark:text-slate-300 hover:bg-slate-100 dark:hover:bg-slate-800'
                    }`}
                    title={isPhotoLocked ? 'Foto bloccata' : 'Rimpicciolisci foto (-)'}
                  >
                    <ZoomOut className="w-3.5 h-3.5" />
                  </button>
                  <span className="text-[11px] font-mono font-bold text-slate-800 dark:text-slate-200 px-1 min-w-[34px] text-center tabular-nums">
                    {photoZoom.toFixed(1)}x
                  </span>
                  <button
                    type="button"
                    disabled={isPhotoLocked}
                    onClick={() => handleZoomPhoto(0.25)}
                    className={`p-1 rounded transition-colors ${
                      isPhotoLocked
                        ? 'text-slate-300 dark:text-slate-600 cursor-not-allowed'
                        : 'text-slate-600 dark:text-slate-300 hover:bg-slate-100 dark:hover:bg-slate-800'
                    }`}
                    title={isPhotoLocked ? 'Foto bloccata' : 'Ingrandisci foto (+)'}
                  >
                    <ZoomIn className="w-3.5 h-3.5" />
                  </button>
                  {(photoZoom !== 1 || photoPan.x !== 0 || photoPan.y !== 0) && (
                    <button
                      type="button"
                      disabled={isPhotoLocked}
                      onClick={handleResetPhotoZoomPan}
                      className={`p-1 rounded transition-colors ml-0.5 ${
                        isPhotoLocked
                          ? 'text-slate-300 dark:text-slate-600 cursor-not-allowed'
                          : 'text-slate-500 hover:text-[#E30613]'
                      }`}
                      title={isPhotoLocked ? 'Foto bloccata' : 'Reimposta zoom a 1.0x e centra'}
                    >
                      <RotateCcw className="w-3.5 h-3.5" />
                    </button>
                  )}
                </div>

                {/* Lock / Unlock Photo button */}
                <button
                  type="button"
                  aria-pressed={isPhotoLocked}
                  onClick={handleTogglePhotoLock}
                  className={`px-2 py-1 text-xs font-medium rounded-lg border transition-colors flex items-center gap-1 whitespace-nowrap shrink-0 shadow-xs ${
                    isPhotoLocked
                      ? 'bg-amber-500 border-amber-600 text-white font-semibold'
                      : 'bg-white dark:bg-slate-900 border-slate-200 dark:border-slate-700 text-slate-700 dark:text-slate-200 hover:bg-slate-100 dark:hover:bg-slate-800'
                  }`}
                  title={
                    isPhotoLocked
                      ? 'Sblocca zoom e spostamento foto'
                      : 'Blocca foto (impedisce spostamenti o zoom accidentali mentre posizioni i pin)'
                  }
                >
                  {isPhotoLocked ? <Lock className="w-3.5 h-3.5" /> : <Unlock className="w-3.5 h-3.5" />}
                  <span>{isPhotoLocked ? 'Foto bloccata' : 'Blocca foto'}</span>
                </button>

                <button
                  type="button"
                  disabled={isClosed || localVertices.length >= 12}
                  onClick={handleAddVertex}
                  className="px-2 py-1 text-xs bg-slate-200 dark:bg-slate-700 text-slate-700 dark:text-slate-200 rounded-md hover:bg-slate-300 dark:hover:bg-slate-600 disabled:opacity-45 disabled:cursor-not-allowed transition-colors whitespace-nowrap shrink-0"
                  title="Aggiungi un nuovo vertice al poligono"
                >
                  + Vertice
                </button>
                <button
                  type="button"
                  disabled={isClosed || localVertices.length <= 3}
                  onClick={handleRemoveVertex}
                  className="px-2 py-1 text-xs bg-slate-200 dark:bg-slate-700 text-slate-700 dark:text-slate-200 rounded-md hover:bg-slate-300 dark:hover:bg-slate-600 disabled:opacity-45 disabled:cursor-not-allowed transition-colors whitespace-nowrap shrink-0"
                  title={
                    localVertices.length <= 3
                      ? 'Un poligono chiuso richiede almeno 3 vertici'
                      : "Rimuovi l'ultimo vertice del poligono"
                  }
                >
                  - Vertice
                </button>

                {/* Upload new photo button */}
                <button
                  type="button"
                  onClick={() => photoInputRef.current?.click()}
                  className="px-2 py-1 text-xs font-semibold bg-[#E30613] text-white rounded-md hover:bg-red-700 transition-colors shadow-sm flex items-center gap-1 whitespace-nowrap shrink-0"
                >
                  <Camera className="w-3.5 h-3.5" />
                  Foto
                </button>
                {activeRoom.sketchPhotoPath && (
                  <button
                    type="button"
                    onClick={() => onPreviewPhoto(activeRoom.sketchPhotoPath!, `Foto ${activeRoom.name}`)}
                    className="p-1 text-slate-600 dark:text-slate-300 hover:bg-slate-200 dark:hover:bg-slate-700 rounded-md"
                    title="Ingrandisci foto"
                  >
                    <Maximize2 className="w-4 h-4" />
                  </button>
                )}
              </>
            )}
          </div>
        </div>

        {/* The Touch & Drawing Interactive SVG Area */}
        <div
          ref={svgContainerRef}
          onPointerDown={handlePointerDown}
          onPointerMove={handlePointerMove}
          onPointerUp={handlePointerUp}
          onPointerCancel={handlePointerUp}
          onWheel={handleWheelZoom}
          className={`relative w-full h-[380px] sm:h-[420px] bg-[#FAF9F6] dark:bg-slate-950 select-none touch-none overflow-hidden ${
            photoToolMode === 'PAN_PHOTO' && sketchMode === 'PHOTO'
              ? 'cursor-grab active:cursor-grabbing'
              : 'cursor-crosshair'
          }`}
          style={{ touchAction: 'none' }}
        >
          {/* Subtle architectural millimeter background grid */}
          <svg className="absolute inset-0 w-full h-full pointer-events-none opacity-40 dark:opacity-20">
            <defs>
              <pattern id={smallGridId} width="16" height="16" patternUnits="userSpaceOnUse">
                <path d="M 16 0 L 0 0 0 16" fill="none" stroke="#CBD5E1" strokeWidth="0.5" />
              </pattern>
              <pattern id={gridId} width="64" height="64" patternUnits="userSpaceOnUse">
                <rect width="64" height="64" fill={`url(#${smallGridId})`} />
                <path d="M 64 0 L 0 0 0 64" fill="none" stroke="#94A3B8" strokeWidth="1" />
              </pattern>
            </defs>
            <rect width="100%" height="100%" fill={`url(#${gridId})`} />
          </svg>

          {/* Photo background if in PHOTO mode (transformed by zoom & pan) */}
          {sketchMode === 'PHOTO' && activeRoom.sketchPhotoPath && (
            <div
              className="absolute inset-0 w-full h-full pointer-events-none origin-top-left"
              style={{
                transform: `translate(${photoPan.x}px, ${photoPan.y}px) scale(${photoZoom})`,
              }}
            >
              <img
                src={activeRoom.sketchPhotoPath}
                alt="Foto vano"
                className="w-full h-full object-contain opacity-90 select-none"
                draggable={false}
              />
            </div>
          )}

          {/* Polygon, Walls, Technical Surveyor Reticles and Loupe Magnifier */}
          <svg className="absolute inset-0 w-full h-full overflow-visible">
            {/* 1. Live stroke line while drawing freehand */}
            {isDrawing && strokePoints.length > 1 && (
              <polyline
                points={strokePoints.map((p) => `${p.x},${p.y}`).join(' ')}
                fill="none"
                stroke="#E30613"
                strokeWidth="4"
                strokeLinecap="round"
                strokeLinejoin="round"
                opacity="0.85"
              />
            )}

            {/* 2. Normalized polygon fill & interior diagonals */}
            {localVertices.length >= 3 && !isDrawing && (
              <>
                {/* Polygon fill */}
                <polygon
                  points={localVertices
                    .map((v) => {
                      const p = toScreenPx(v.xPct, v.yPct);
                      return `${p.x},${p.y}`;
                    })
                    .join(' ')}
                  className="fill-[#E30613]/5 dark:fill-[#E30613]/10"
                />

                {/* Diagonals rendered as dashed lines */}
                {diagonals.map((diag) => {
                  const vFrom = localVertices[diag.fromVertexIndex];
                  const vTo = localVertices[diag.toVertexIndex];
                  if (!vFrom || !vTo) return null;
                  const pFrom = toScreenPx(vFrom.xPct, vFrom.yPct);
                  const pTo = toScreenPx(vTo.xPct, vTo.yPct);
                  const isCurDiag = diag.id === activeDiag?.id;
                  return (
                    <g key={diag.id} className="cursor-pointer" onClick={() => setActiveDiagId(diag.id)}>
                      <line
                        x1={pFrom.x}
                        y1={pFrom.y}
                        x2={pTo.x}
                        y2={pTo.y}
                        stroke={isCurDiag ? '#2563EB' : '#94A3B8'}
                        strokeWidth={isCurDiag ? 2.5 : 1.5}
                        strokeDasharray="6,4"
                      />
                    </g>
                  );
                })}

                {/* 3. Walls (straight lines connecting consecutive vertices) */}
                {localVertices.map((v1, idx) => {
                  const v2 = localVertices[(idx + 1) % localVertices.length];
                  const p1 = toScreenPx(v1.xPct, v1.yPct);
                  const p2 = toScreenPx(v2.xPct, v2.yPct);
                  const wall = activeRoom.walls[idx];
                  const isCurWall = wall?.id === activeWall?.id;
                  const isMeasured = Boolean(wall?.totalLengthM);

                  const mx = (p1.x + p2.x) / 2;
                  const my = (p1.y + p2.y) / 2;

                  return (
                    <g
                      key={`wall_line_${idx}`}
                      onClick={(e) => {
                        e.stopPropagation();
                        if (wall) {
                          onUpdateInternalData((prev) => ({ ...prev, activeWallId: wall.id }));
                        }
                      }}
                      className="cursor-pointer"
                    >
                      {/* Thick transparent hit target */}
                      <line
                        x1={p1.x}
                        y1={p1.y}
                        x2={p2.x}
                        y2={p2.y}
                        stroke="transparent"
                        strokeWidth="24"
                      />

                      {/* Visible wall line */}
                      <line
                        x1={p1.x}
                        y1={p1.y}
                        x2={p2.x}
                        y2={p2.y}
                        stroke={isCurWall ? '#E30613' : isMeasured ? '#16A34A' : '#1E293B'}
                        strokeWidth={isCurWall ? 6 : 4}
                        strokeLinecap="round"
                        className="transition-colors"
                      />

                      {/* Wall label badge */}
                      <g transform={`translate(${mx}, ${my})`}>
                        <rect
                          x="-32"
                          y="-11"
                          width="64"
                          height="22"
                          rx="6"
                          fill={isCurWall ? '#E30613' : '#FFFFFF'}
                          stroke={isCurWall ? '#FFFFFF' : isMeasured ? '#16A34A' : '#94A3B8'}
                          strokeWidth="1.2"
                          className="shadow-sm"
                        />
                        <text
                          x="0"
                          y="0"
                          dominantBaseline="central"
                          textAnchor="middle"
                          fill={isCurWall ? '#FFFFFF' : isMeasured ? '#16A34A' : '#1E293B'}
                          fontSize="10.5"
                          fontWeight="700"
                          fontFamily="monospace"
                        >
                          {wall?.totalLengthM ? `${wall.totalLengthM}m` : `${v1.label}${v2.label}`}
                        </text>
                      </g>
                    </g>
                  );
                })}

                {/* 4. TECHNICAL SURVEYOR PINS (Pin tecnici e precisi con reticolo a croce e bandierina 45°) */}
                {localVertices.map((v) => {
                  const p = toScreenPx(v.xPct, v.yPct);
                  const isDraggingThis = draggingVertexId === v.id;
                  return (
                    <g
                      key={`handle_${v.id}`}
                      transform={`translate(${p.x}, ${p.y})`}
                      onPointerDown={(e) => {
                        e.stopPropagation();
                        // Allow dragging vertices only when not in PAN_PHOTO mode
                        if (photoToolMode !== 'PAN_PHOTO') {
                          const rect = svgContainerRef.current?.getBoundingClientRect();
                          if (rect) {
                            dragOffsetRef.current = {
                              dx: p.x - (e.clientX - rect.left),
                              dy: p.y - (e.clientY - rect.top),
                            };
                          } else {
                            dragOffsetRef.current = { dx: 0, dy: 0 };
                          }
                          setDraggingVertexId(v.id);
                          (e.currentTarget as Element).setPointerCapture?.(e.pointerId);
                        }
                      }}
                      className={photoToolMode === 'PAN_PHOTO' ? 'cursor-default' : 'cursor-grab active:cursor-grabbing select-none'}
                    >
                      {/* Big invisible touch hit area (56px) for effortless smartphone thumb navigation */}
                      <circle cx="0" cy="0" r="28" fill="transparent" />

                      {/* Precision surveyor crosshair tick marks */}
                      <line
                        x1="0"
                        y1="-14"
                        x2="0"
                        y2="-7"
                        stroke={isDraggingThis ? '#E30613' : '#1E293B'}
                        strokeWidth="1.6"
                      />
                      <line
                        x1="0"
                        y1="7"
                        x2="0"
                        y2="14"
                        stroke={isDraggingThis ? '#E30613' : '#1E293B'}
                        strokeWidth="1.6"
                      />
                      <line
                        x1="-14"
                        y1="0"
                        x2="-7"
                        y2="0"
                        stroke={isDraggingThis ? '#E30613' : '#1E293B'}
                        strokeWidth="1.6"
                      />
                      <line
                        x1="7"
                        y1="0"
                        x2="14"
                        y2="0"
                        stroke={isDraggingThis ? '#E30613' : '#1E293B'}
                        strokeWidth="1.6"
                      />

                      {/* Technical Target Circle with white fill and Leica red rim */}
                      <circle
                        cx="0"
                        cy="0"
                        r={isDraggingThis ? 8.5 : 7}
                        fill="#FFFFFF"
                        stroke={isDraggingThis ? '#E30613' : '#1E293B'}
                        strokeWidth={isDraggingThis ? 2.2 : 1.8}
                        className="shadow-md"
                      />

                      {/* Center pinpoint precision dot (exact vertex location) */}
                      <circle cx="0" cy="0" r="2.2" fill="#E30613" />

                      {/* Technical Surveyor Leader & Tag (Offset at 45° so the letter never covers the corner point) */}
                      <line x1="5" y1="-5" x2="11" y2="-11" stroke="#E30613" strokeWidth="1.2" />
                      <rect
                        x="11"
                        y="-20"
                        width="18"
                        height="15"
                        rx="3"
                        fill="#1E293B"
                        stroke="#E30613"
                        strokeWidth="1"
                        className="shadow"
                      />
                      <text
                        x="20"
                        y="-12"
                        dominantBaseline="central"
                        textAnchor="middle"
                        fill="#FFFFFF"
                        fontSize="10"
                        fontWeight="800"
                        fontFamily="monospace"
                      >
                        {v.label}
                      </text>
                    </g>
                  );
                })}

                {/* 5. PRECISION LOUPE MAGNIFIER (Funzione Lente attiva durante il trascinamento) */}
                {draggingVertexId && activeDragVertex && activeDragScreenPos && (
                  <g className="pointer-events-none select-none">
                    {/* Dashed connecting leader from loupe to touch point */}
                    <line
                      x1={loupeCenterX}
                      y1={loupeCenterY + (activeDragScreenPos.y < 110 ? -loupeRadius : loupeRadius)}
                      x2={activeDragScreenPos.x}
                      y2={activeDragScreenPos.y}
                      stroke="#E30613"
                      strokeWidth="1.5"
                      strokeDasharray="3,3"
                      opacity="0.85"
                    />

                    {/* Clip path for circular loupe */}
                    <defs>
                      <clipPath id={loupeClipId}>
                        <circle cx={loupeCenterX} cy={loupeCenterY} r={loupeRadius} />
                      </clipPath>
                    </defs>

                    {/* Loupe inner background */}
                    <circle
                      cx={loupeCenterX}
                      cy={loupeCenterY}
                      r={loupeRadius}
                      fill="#FAF9F6"
                      className="dark:fill-slate-950 shadow-2xl"
                    />

                    {/* Magnified view inside loupe (2.8x) */}
                    <g clipPath={`url(#${loupeClipId})`}>
                      <g
                        transform={`translate(${loupeCenterX}, ${loupeCenterY}) scale(${loupeZoom}) translate(${-activeDragScreenPos.x}, ${-activeDragScreenPos.y})`}
                      >
                        {/* Millimeter grid magnified */}
                        <rect
                          x={0}
                          y={0}
                          width={containerSize.width}
                          height={containerSize.height}
                          fill={`url(#${gridId})`}
                          opacity={0.45}
                        />

                        {/* Background photo magnified (xMidYMid meet matches CSS object-contain 1:1) */}
                        {sketchMode === 'PHOTO' && activeRoom.sketchPhotoPath && (
                          <g transform={`translate(${photoPan.x}, ${photoPan.y}) scale(${photoZoom})`}>
                            <image
                              href={activeRoom.sketchPhotoPath}
                              x="0"
                              y="0"
                              width={containerSize.width}
                              height={containerSize.height}
                              preserveAspectRatio="xMidYMid meet"
                              opacity={0.9}
                            />
                          </g>
                        )}

                        {/* Polygon fill magnified */}
                        <polygon
                          points={localVertices
                            .map((v) => {
                              const vp = toScreenPx(v.xPct, v.yPct);
                              return `${vp.x},${vp.y}`;
                            })
                            .join(' ')}
                          className="fill-[#E30613]/5 dark:fill-[#E30613]/10"
                        />

                        {/* Diagonals magnified */}
                        {diagonals.map((diag) => {
                          const vFrom = localVertices[diag.fromVertexIndex];
                          const vTo = localVertices[diag.toVertexIndex];
                          if (!vFrom || !vTo) return null;
                          const pFrom = toScreenPx(vFrom.xPct, vFrom.yPct);
                          const pTo = toScreenPx(vTo.xPct, vTo.yPct);
                          const isCurDiag = diag.id === activeDiag?.id;
                          return (
                            <line
                              key={`loupe_diag_${diag.id}`}
                              x1={pFrom.x}
                              y1={pFrom.y}
                              x2={pTo.x}
                              y2={pTo.y}
                              stroke={isCurDiag ? '#2563EB' : '#94A3B8'}
                              strokeWidth={(isCurDiag ? 2 : 1.2) / loupeZoom}
                              strokeDasharray={`${6 / loupeZoom},${4 / loupeZoom}`}
                            />
                          );
                        })}

                        {/* Wall segments magnified in loupe */}
                        {localVertices.map((v1, idx) => {
                          const v2 = localVertices[(idx + 1) % localVertices.length];
                          const p1 = toScreenPx(v1.xPct, v1.yPct);
                          const p2 = toScreenPx(v2.xPct, v2.yPct);
                          const wall = activeRoom.walls[idx];
                          const isCurWall = wall?.id === activeWall?.id;
                          const isMeasured = Boolean(wall?.totalLengthM);
                          return (
                            <line
                              key={`loupe_wall_${idx}`}
                              x1={p1.x}
                              y1={p1.y}
                              x2={p2.x}
                              y2={p2.y}
                              stroke={isCurWall ? '#E30613' : isMeasured ? '#16A34A' : '#1E293B'}
                              strokeWidth={(isCurWall ? 4.5 : 3) / loupeZoom}
                              strokeLinecap="round"
                              opacity="0.9"
                            />
                          );
                        })}

                        {/* Polygon vertex pins rendered inside loupe (centered on exact vertex coords) */}
                        {localVertices.map((v) => {
                          const vp = toScreenPx(v.xPct, v.yPct);
                          const isActive = v.id === draggingVertexId;
                          return (
                            <g
                              key={`loupe_pin_${v.id}`}
                              transform={`translate(${vp.x}, ${vp.y}) scale(${1 / loupeZoom})`}
                            >
                              <circle
                                cx="0"
                                cy="0"
                                r={isActive ? 7.5 : 5.5}
                                fill="#FFFFFF"
                                fillOpacity={0.85}
                                stroke={isActive ? '#E30613' : '#1E293B'}
                                strokeWidth={isActive ? 2 : 1.5}
                              />
                              <circle cx="0" cy="0" r="2" fill="#E30613" />
                            </g>
                          );
                        })}
                      </g>

                      {/* Centered precision loupe reticle */}
                      <line
                        x1={loupeCenterX - loupeRadius}
                        y1={loupeCenterY}
                        x2={loupeCenterX - 5}
                        y2={loupeCenterY}
                        stroke="#E30613"
                        strokeWidth="1.2"
                      />
                      <line
                        x1={loupeCenterX + 5}
                        y1={loupeCenterY}
                        x2={loupeCenterX + loupeRadius}
                        y2={loupeCenterY}
                        stroke="#E30613"
                        strokeWidth="1.2"
                      />
                      <line
                        x1={loupeCenterX}
                        y1={loupeCenterY - loupeRadius}
                        x2={loupeCenterX}
                        y2={loupeCenterY - 5}
                        stroke="#E30613"
                        strokeWidth="1.2"
                      />
                      <line
                        x1={loupeCenterX}
                        y1={loupeCenterY + 5}
                        x2={loupeCenterX}
                        y2={loupeCenterY + loupeRadius}
                        stroke="#E30613"
                        strokeWidth="1.2"
                      />
                      <circle cx={loupeCenterX} cy={loupeCenterY} r="2.2" fill="#E30613" />
                      <circle
                        cx={loupeCenterX}
                        cy={loupeCenterY}
                        r="14"
                        fill="none"
                        stroke="#E30613"
                        strokeWidth="1"
                        strokeDasharray="3,2"
                      />
                    </g>

                    {/* Outer Loupe Frame Bezel */}
                    <circle cx={loupeCenterX} cy={loupeCenterY} r={loupeRadius} fill="none" stroke="#1E293B" strokeWidth="3.5" />
                    <circle cx={loupeCenterX} cy={loupeCenterY} r={loupeRadius + 2} fill="none" stroke="#E30613" strokeWidth="1.5" />

                    {/* Loupe Header Badge */}
                    <rect
                      x={loupeCenterX - 42}
                      y={loupeCenterY - loupeRadius + 6}
                      width="84"
                      height="16"
                      rx="4"
                      fill="#1E293B"
                      stroke="#E30613"
                      strokeWidth="1"
                    />
                    <text
                      x={loupeCenterX}
                      y={loupeCenterY - loupeRadius + 14}
                      dominantBaseline="central"
                      fill="#FFFFFF"
                      fontSize="9.5"
                      fontWeight="bold"
                      fontFamily="monospace"
                      textAnchor="middle"
                    >
                      {`LENTE ${activeDragVertex.label} (2.8x)`}
                    </text>
                  </g>
                )}
              </>
            )}
          </svg>

          {/* User helper tip at bottom of canvas */}
          <div className="absolute bottom-2 left-2 right-2 flex items-center justify-between pointer-events-none">
            <span className="text-[11px] font-medium bg-white/95 dark:bg-slate-900/95 text-slate-700 dark:text-slate-300 px-2.5 py-1 rounded-md shadow-sm border border-slate-200 dark:border-slate-800">
              {isDrawing
                ? '✍️ Rilascia il dito per normalizzare la stanza'
                : sketchMode === 'PHOTO' && isPhotoLocked
                  ? '🔒 Foto bloccata · Trascina i vertici con la lente senza spostare lo sfondo'
                  : photoToolMode === 'PAN_PHOTO' && sketchMode === 'PHOTO'
                    ? '✋ Trascina la foto per centrare la stanza · Usa + e - per ingrandire'
                    : '🔍 Trascina un vertice: apparirà la lente di ingrandimento millimetrica'}
            </span>
          </div>
        </div>
      </div>

      {/* 4. MISURAZIONE PARETE ATTIVA (Leica DISTO OCR o Input manuale) */}
      <div className="bg-white dark:bg-slate-900 border border-slate-200 dark:border-slate-800 rounded-2xl p-4 shadow-sm flex flex-col gap-3">
        <div className="flex items-center justify-between gap-2">
          <div className="flex items-center gap-2">
            <span className="w-2.5 h-2.5 rounded-full bg-[#E30613]" />
            <h3 className="text-sm font-bold text-slate-900 dark:text-white">
              {activeWall ? activeWall.label : 'Parete'}
            </h3>
          </div>

          {/* Navigation between walls */}
          <div className="flex items-center gap-1">
            <button
              type="button"
              onClick={handleStepToPrevWall}
              className="p-1 text-slate-600 dark:text-slate-300 hover:bg-slate-100 dark:hover:bg-slate-800 rounded-lg transition-colors"
              title="Parete precedente"
            >
              <ChevronLeft className="w-5 h-5" />
            </button>
            <span className="text-xs font-mono font-semibold text-slate-500">
              {activeWallIdx + 1} / {activeRoom.walls.length}
            </span>
            <button
              type="button"
              onClick={handleStepToNextWall}
              className="p-1 text-slate-600 dark:text-slate-300 hover:bg-slate-100 dark:hover:bg-slate-800 rounded-lg transition-colors"
              title="Parete successiva"
            >
              <ChevronRight className="w-5 h-5" />
            </button>
          </div>
        </div>

        {/* Big Measure Input & Leica DISTO Trigger */}
        <div className="grid grid-cols-1 sm:grid-cols-12 gap-3 items-stretch">
          {/* Numeric input display */}
          <div className="sm:col-span-5 flex items-center bg-slate-50 dark:bg-slate-950 border border-slate-200 dark:border-slate-800 rounded-xl px-3.5 py-2.5">
            <input
              type="text"
              disabled={isClosed}
              value={manualMeasureInput}
              onChange={(e) => setManualMeasureInput(e.target.value)}
              onBlur={handleSaveManualWallMeasure}
              onKeyDown={(e) => e.key === 'Enter' && handleSaveManualWallMeasure()}
              className="w-full text-2xl font-mono font-bold bg-transparent border-0 p-0 text-slate-900 dark:text-white focus:outline-none"
              placeholder="0.000"
            />
            <span className="text-sm font-bold text-slate-400 ml-1">m</span>
          </div>

          {/* Primary Leica DISTO Laser Measure OCR Button */}
          <button
            type="button"
            disabled={isClosed || isOcrRunning}
            onClick={handleMeasureActiveWallDisto}
            className="sm:col-span-7 h-12 bg-[#E30613] hover:bg-[#c40510] active:scale-[0.98] text-white font-semibold text-sm rounded-xl flex items-center justify-center gap-2 shadow-sm transition-all"
          >
            {isOcrRunning ? (
              <>
                <Loader2 className="w-5 h-5 animate-spin" />
                <span>Lettura DISTO OCR in corso...</span>
              </>
            ) : (
              <>
                <ScanText className="w-5 h-5" />
                <span>Misura {distoModel === 'D5' ? 'DISTO D5' : 'DISTO'}</span>
              </>
            )}
          </button>
        </div>

        {/* Quick action: Save measure and Advance */}
        <div className="flex items-center justify-between gap-2 pt-1 border-t border-slate-100 dark:border-slate-800">
          <div className="text-xs text-slate-500">
            {activeWall?.totalLengthM ? (
              <span className="text-emerald-600 dark:text-emerald-400 font-medium flex items-center gap-1">
                <CheckCircle2 className="w-3.5 h-3.5" />
                Misurata: {activeWall.totalLengthM} m
              </span>
            ) : (
              <span className="text-amber-600 dark:text-amber-400 font-medium">In attesa di misura</span>
            )}
          </div>

          <button
            type="button"
            onClick={() => {
              handleSaveManualWallMeasure();
              handleStepToNextWall();
            }}
            className="px-3 py-1.5 text-xs font-semibold bg-slate-900 dark:bg-white text-white dark:text-slate-900 rounded-lg hover:bg-slate-800 flex items-center gap-1 transition-colors"
          >
            <span>Avanti</span>
            <ArrowRight className="w-3.5 h-3.5" />
          </button>
        </div>

        {/* Horizontal Wall Carousel (AB, BC, CD...) */}
        <div className="flex items-center gap-1.5 overflow-x-auto no-scrollbar pt-1">
          {activeRoom.walls.map((w) => {
            const isCur = w.id === activeWall?.id;
            const hasLen = Boolean(w.totalLengthM);
            return (
              <button
                key={w.id}
                type="button"
                onClick={() => onUpdateInternalData((prev) => ({ ...prev, activeWallId: w.id }))}
                className={`px-2.5 py-1.5 rounded-lg text-xs font-mono font-medium whitespace-nowrap transition-colors shrink-0 flex items-center gap-1.5 ${
                  isCur
                    ? 'bg-[#E30613] text-white shadow-sm'
                    : hasLen
                      ? 'bg-emerald-50 dark:bg-emerald-950/40 text-emerald-700 dark:text-emerald-300 border border-emerald-200 dark:border-emerald-800'
                      : 'bg-slate-100 dark:bg-slate-800 text-slate-600 dark:text-slate-400'
                }`}
              >
                <span>{w.code}</span>
                <span className="font-bold">{w.totalLengthM ? `${w.totalLengthM}m` : '—'}</span>
              </button>
            );
          })}
        </div>
      </div>

      {/* 5. VERIFICA SQUADRO & DIAGONALI (Rigidità e controllo 90°) */}
      <div className="bg-white dark:bg-slate-900 border border-slate-200 dark:border-slate-800 rounded-2xl p-4 shadow-sm flex flex-col gap-3">
        <div className="flex items-center justify-between gap-2">
          <div className="flex items-center gap-2">
            <Compass className="w-4 h-4 text-[#E30613]" />
            <h3 className="text-sm font-bold text-slate-900 dark:text-white">Verifica Squadro & Diagonali</h3>
          </div>
          <span className="text-xs text-slate-500">
            {diagonals.filter((d) => d.lengthM).length} / {diagonals.length} misurate
          </span>
        </div>

        {/* Diagnostic Status Badge */}
        <div
          className={`p-3 rounded-xl border flex items-start gap-2.5 ${
            solved.squarenessStatus === 'SQUARED'
              ? 'bg-emerald-50 dark:bg-emerald-950/30 border-emerald-200 dark:border-emerald-800 text-emerald-900 dark:text-emerald-200'
              : solved.squarenessStatus === 'OUT_OF_SQUARE' || solved.squarenessStatus === 'IRREGULAR_POLYGON'
                ? 'bg-amber-50 dark:bg-amber-950/30 border-amber-200 dark:border-amber-800 text-amber-900 dark:text-amber-200'
                : 'bg-slate-50 dark:bg-slate-800/60 border-slate-200 dark:border-slate-700 text-slate-700 dark:text-slate-300'
          }`}
        >
          {solved.squarenessStatus === 'SQUARED' ? (
            <CheckCircle2 className="w-5 h-5 text-emerald-600 dark:text-emerald-400 shrink-0 mt-0.5" />
          ) : (
            <AlertTriangle className="w-5 h-5 text-amber-600 dark:text-amber-400 shrink-0 mt-0.5" />
          )}
          <div className="min-w-0 flex-1">
            <div className="font-semibold text-xs">{solved.squarenessTitle}</div>
            <div className="text-[11px] opacity-90 mt-0.5">{solved.squarenessDetail}</div>
          </div>
        </div>

        {/* Diagonals List & Quick Measure */}
        {diagonals.length > 0 && (
          <div className="flex flex-col gap-2">
            {diagonals.map((diag) => {
              const vA = localVertices[diag.fromVertexIndex];
              const vB = localVertices[diag.toVertexIndex];
              const isCur = diag.id === activeDiag?.id;
              const label = `${diag.code}: ${vA?.label || `V${diag.fromVertexIndex + 1}`} ↔ ${vB?.label || `V${diag.toVertexIndex + 1}`}`;

              return (
                <div
                  key={diag.id}
                  onClick={() => setActiveDiagId(diag.id)}
                  className={`p-2.5 rounded-xl border flex items-center justify-between gap-2 cursor-pointer transition-colors ${
                    isCur
                      ? 'border-[#E30613] bg-[#E30613]/5'
                      : 'border-slate-200 dark:border-slate-800 bg-slate-50/50 dark:bg-slate-800/40'
                  }`}
                >
                  <div className="flex items-center gap-2">
                    <span className="text-xs font-semibold text-slate-800 dark:text-slate-200">{label}</span>
                  </div>

                  <div className="flex items-center gap-2">
                    {isCur ? (
                      <div className="flex items-center gap-1.5" onClick={(e) => e.stopPropagation()}>
                        <input
                          type="text"
                          value={diagMeasureInput}
                          onChange={(e) => setDiagMeasureInput(e.target.value)}
                          onBlur={handleSaveManualDiagMeasure}
                          onKeyDown={(e) => e.key === 'Enter' && handleSaveManualDiagMeasure()}
                          placeholder="0.000"
                          className="w-16 px-1.5 py-0.5 text-xs font-mono font-bold bg-white dark:bg-slate-900 border border-slate-300 dark:border-slate-700 rounded text-slate-900 dark:text-white focus:outline-none"
                        />
                        <button
                          type="button"
                          disabled={isClosed || isOcrRunning}
                          onClick={(e) => {
                            e.stopPropagation();
                            handleMeasureActiveDiagDisto();
                          }}
                          className="px-2.5 py-1 text-xs font-medium bg-[#E30613] text-white rounded-md hover:bg-red-700 flex items-center gap-1 shadow-sm shrink-0"
                        >
                          <ScanText className="w-3.5 h-3.5" />
                          DISTO
                        </button>
                      </div>
                    ) : (
                      <span className="text-xs font-mono font-bold text-slate-900 dark:text-white">
                        {diag.lengthM ? `${diag.lengthM} m` : '—'}
                      </span>
                    )}
                  </div>
                </div>
              );
            })}
          </div>
        )}

        {/* Compact 1-line Solver check + Room Surface Area */}
        <div className="pt-2 border-t border-slate-200 dark:border-slate-800 flex items-center justify-between gap-2 text-xs">
          <div className="flex items-center gap-1.5 min-w-0">
            {solved.solverMethod === 'LEAST_SQUARES' ? (
              <CheckCircle2 className="w-4 h-4 text-emerald-600 dark:text-emerald-400 shrink-0" />
            ) : (
              <Clock className="w-4 h-4 text-amber-600 dark:text-amber-400 shrink-0" />
            )}
            <span className="font-semibold text-slate-800 dark:text-slate-200 truncate">
              {solved.solverMethod === 'LEAST_SQUARES'
                ? 'Solver completato'
                : 'Solver in attesa'}
            </span>
          </div>
          <span className="font-mono font-bold text-slate-900 dark:text-white tabular-nums whitespace-nowrap shrink-0">
            Sup. {solved.areaSqm.toFixed(2)} m²
          </span>
        </div>

        {/* Open Scaled Plan Interactive Editor */}
        <button
          type="button"
          onClick={() => setShowScaledPlanEditor(true)}
          className="w-full min-h-[44px] px-4 py-2.5 rounded-xl bg-slate-900 dark:bg-slate-100 text-white dark:text-slate-900 hover:bg-slate-800 dark:hover:bg-white font-semibold text-xs flex items-center justify-center gap-2 shadow-sm whitespace-nowrap shrink-0"
        >
          <Ruler className="w-4 h-4 text-[#E30613]" />
          <span>Disegno in scala (Spessori, Porte &amp; Finestre)</span>
        </button>
      </div>

      {/* MODAL: NUOVO PIANO */}
      {showFloorModal && (
        <div className="fixed inset-0 z-50 bg-black/60 backdrop-blur-sm flex items-center justify-center p-4">
          <div className="bg-white dark:bg-slate-900 border border-slate-200 dark:border-slate-800 rounded-2xl max-w-sm w-full p-4 shadow-xl flex flex-col gap-3">
            <h3 className="text-sm font-bold text-slate-900 dark:text-white">Aggiungi nuovo piano</h3>
            <input
              type="text"
              autoFocus
              value={newFloorName}
              onChange={(e) => setNewFloorName(e.target.value)}
              onKeyDown={(e) => e.key === 'Enter' && handleCreateFloor()}
              placeholder="es. Piano 1, Mansarda, Interrato"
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
            <h3 className="text-sm font-bold text-slate-900 dark:text-white">Rinomina piano</h3>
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

      {/* MODAL: NUOVO VANO */}
      {showRoomModal && (
        <div className="fixed inset-0 z-50 bg-black/60 backdrop-blur-sm flex items-center justify-center p-4">
          <div className="bg-white dark:bg-slate-900 border border-slate-200 dark:border-slate-800 rounded-2xl max-w-sm w-full p-4 shadow-xl flex flex-col gap-3">
            <h3 className="text-sm font-bold text-slate-900 dark:text-white">
              Aggiungi vano a {activeFloor?.name || 'Piano'}
            </h3>
            <input
              type="text"
              autoFocus
              value={newRoomName}
              onChange={(e) => setNewRoomName(e.target.value)}
              onKeyDown={(e) => e.key === 'Enter' && handleCreateRoom()}
              placeholder="es. Soggiorno, Cucina, Bagno"
              className="w-full text-sm px-3 py-2 bg-slate-100 dark:bg-slate-800 border border-slate-200 dark:border-slate-700 rounded-lg text-slate-900 dark:text-white focus:outline-none"
            />
            <div className="flex items-center justify-end gap-2 pt-1">
              <button
                type="button"
                onClick={() => setShowRoomModal(false)}
                className="px-3 py-1.5 text-xs text-slate-600 dark:text-slate-400 hover:bg-slate-100 dark:hover:bg-slate-800 rounded-lg"
              >
                Annulla
              </button>
              <button
                type="button"
                onClick={handleCreateRoom}
                className="px-3 py-1.5 text-xs font-semibold bg-[#E30613] text-white rounded-lg hover:bg-red-700 shadow-sm"
              >
                Crea Vano
              </button>
            </div>
          </div>
        </div>
      )}
      {/* MODAL: DISEGNO IN SCALA INTERATTIVO */}
      {showScaledPlanEditor && (
        <ScaledPlanEditorModal
          room={activeRoom}
          floorName={activeFloor?.name || 'Piano'}
          solved={solved}
          isClosed={isClosed}
          isOcrRunning={isOcrRunning}
          onUpdateInternalData={onUpdateInternalData}
          onRequestDistoOcr={onRequestDistoOcr}
          onClose={() => setShowScaledPlanEditor(false)}
        />
      )}
    </div>
  );
}
