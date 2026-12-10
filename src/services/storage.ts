import {
  DEFAULT_CROSSHAIR_PARAMS,
  formatLocalDateTimeInput,
  InternalFloor,
  InternalRoom,
  InternalSurveyData,
  InternalWall,
  OpeningType,
  PhotoSource,
  PlanIndex,
  RoomDiagonal,
  RoomPassage,
  RoomSketchVertex,
  SurveyMode,
  SurveyPoint,
  SurveyProject,
  SurveySettings,
  SyncQueueItem,
  SyncStatus,
  WallSegment,
} from '../types/survey';
import { createDefaultInternalData } from './internalGeometry';

const DB_NAME = 'rilievo_disto_db';
const DB_VERSION = 3;
const STORE_POINTS = 'survey_points';
const STORE_PROJECTS = 'survey_projects';
const STORE_SYNC_QUEUE = 'sync_queue';
const SETTINGS_KEY = 'rilievo_disto_settings';
const PHOTO_SOURCE_KEY = 'rilievo_disto_photo_source';
const ACTIVE_PROJECT_KEY = 'rilievo_disto_active_project_id';

let memoryPointsFallback: SurveyPoint[] = [];
let memoryProjectsFallback: SurveyProject[] = [];
let memorySyncQueueFallback: SyncQueueItem[] = [];

function normalizeSyncStatus(raw: unknown): SyncStatus {
  if (raw === 'PENDING' || raw === 'SYNCED' || raw === 'ERROR') {
    return raw;
  }
  return 'LOCAL_ONLY';
}

function normalizeSurveyMode(raw: unknown): SurveyMode {
  return raw === 'INTERNO_PLANIMETRICO' ? 'INTERNO_PLANIMETRICO' : 'PUNTUALE';
}

function normalizeOpeningType(raw: unknown): OpeningType {
  if (raw === 'PORTA') return 'PORTA';
  if (raw === 'PORTAFINESTRA') return 'PORTAFINESTRA';
  return 'FINESTRA';
}

export function normalizeInternalData(raw: unknown): InternalSurveyData | undefined {
  if (!raw || typeof raw !== 'object') return undefined;
  const obj = raw as Partial<InternalSurveyData>;
  const floors: InternalFloor[] = Array.isArray(obj.floors)
    ? obj.floors
        .filter((f): f is InternalFloor => Boolean(f && typeof f === 'object' && typeof f.id === 'string'))
        .map((f, idx) => ({
          id: f.id,
          name: typeof f.name === 'string' && f.name.trim() ? f.name : `Piano ${idx}`,
          orderIndex: typeof f.orderIndex === 'number' ? f.orderIndex : idx,
        }))
    : [];

  const rooms: InternalRoom[] = Array.isArray(obj.rooms)
    ? obj.rooms
        .filter((r): r is InternalRoom => Boolean(r && typeof r === 'object' && typeof r.id === 'string'))
        .map((r, rIdx) => {
          const walls: InternalWall[] = Array.isArray(r.walls)
            ? r.walls.map((w, wIdx) => {
                const segs: WallSegment[] = Array.isArray(w.segments)
                  ? w.segments.map((s, sIdx) => ({
                      id: typeof s.id === 'string' ? s.id : `seg_${wIdx}_${sIdx}`,
                      kind: s.kind === 'APERTURA' ? 'APERTURA' : 'MURO',
                      openingType:
                        s.kind === 'APERTURA'
                          ? normalizeOpeningType(s.openingType)
                          : undefined,
                      label: typeof s.label === 'string' ? s.label : '',
                      lengthM: typeof s.lengthM === 'string' ? s.lengthM : '',
                      screenImgPath: s.screenImgPath ?? null,
                      openingHeightM:
                        typeof s.openingHeightM === 'string' ? s.openingHeightM : '',
                      sillHeightM:
                        typeof s.sillHeightM === 'string' ? s.sillHeightM : '',
                      openingPhotoPath: s.openingPhotoPath ?? null,
                      notes: typeof s.notes === 'string' ? s.notes : '',
                      timestampMillis:
                        typeof s.timestampMillis === 'number'
                          ? s.timestampMillis
                          : undefined,
                    }))
                  : [];
                return {
                  id: typeof w.id === 'string' ? w.id : `wall_${rIdx}_${wIdx}`,
                  code: typeof w.code === 'string' && w.code ? w.code : `L${wIdx + 1}`,
                  label: typeof w.label === 'string' ? w.label : `Parete L${wIdx + 1}`,
                  totalLengthM: typeof w.totalLengthM === 'string' ? w.totalLengthM : '',
                  totalScreenImgPath: w.totalScreenImgPath ?? null,
                  toleranceMm: typeof w.toleranceMm === 'number' && w.toleranceMm > 0 ? w.toleranceMm : 10,
                  segments: segs,
                  notes: typeof w.notes === 'string' ? w.notes : '',
                };
              })
            : [];
          const diagonals: RoomDiagonal[] = Array.isArray(r.diagonals)
            ? r.diagonals.map((d, dIdx) => ({
                id: typeof d.id === 'string' ? d.id : `diag_${rIdx}_${dIdx}`,
                code: typeof d.code === 'string' && d.code ? d.code : `D${dIdx + 1}`,
                fromVertexIndex: Number(d.fromVertexIndex ?? 0),
                toVertexIndex: Number(d.toVertexIndex ?? 2),
                lengthM: typeof d.lengthM === 'string' ? d.lengthM : '',
                screenImgPath: d.screenImgPath ?? null,
                notes: typeof d.notes === 'string' ? d.notes : '',
                timestampMillis:
                  typeof d.timestampMillis === 'number' ? d.timestampMillis : undefined,
              }))
            : [];
          const sketchVertices: RoomSketchVertex[] | undefined = Array.isArray(
            r.sketchVertices,
          )
            ? r.sketchVertices.map((v, vIdx) => ({
                id: typeof v.id === 'string' ? v.id : `vx_${vIdx}`,
                label:
                  typeof v.label === 'string'
                    ? v.label
                    : String.fromCharCode(65 + (vIdx % 26)),
                xPct:
                  typeof v.xPct === 'number'
                    ? Math.max(0, Math.min(100, v.xPct))
                    : 50,
                yPct:
                  typeof v.yPct === 'number'
                    ? Math.max(0, Math.min(100, v.yPct))
                    : 50,
              }))
            : undefined;

          return {
            id: r.id,
            floorId:
              typeof r.floorId === 'string' ? r.floorId : floors[0]?.id ?? 'floor_0',
            name:
              typeof r.name === 'string' && r.name.trim()
                ? r.name
                : `Vano ${rIdx + 1}`,
            ceilingHeightM:
              typeof r.ceilingHeightM === 'string' ? r.ceilingHeightM : '',
            toleranceMm:
              typeof r.toleranceMm === 'number' && r.toleranceMm > 0
                ? r.toleranceMm
                : 10,
            walls,
            diagonals,
            sketchVertices,
            sketchPhotoPath:
              typeof r.sketchPhotoPath === 'string' ? r.sketchPhotoPath : null,
            sketchMode: r.sketchMode === 'PHOTO' ? 'PHOTO' : 'DRAW',
            photoZoom: typeof r.photoZoom === 'number' && r.photoZoom > 0 ? r.photoZoom : 1,
            photoPanX: typeof r.photoPanX === 'number' ? r.photoPanX : 0,
            photoPanY: typeof r.photoPanY === 'number' ? r.photoPanY : 0,
            notes: typeof r.notes === 'string' ? r.notes : '',
            updatedAtMillis:
              typeof r.updatedAtMillis === 'number'
                ? r.updatedAtMillis
                : Date.now(),
          };
        })
    : [];

  const passages: RoomPassage[] = Array.isArray(obj.passages)
    ? obj.passages
        .filter((p): p is RoomPassage => Boolean(p && typeof p === 'object' && typeof p.id === 'string'))
        .map((p) => ({
          id: p.id,
          floorId: typeof p.floorId === 'string' ? p.floorId : '',
          fromRoomId: typeof p.fromRoomId === 'string' ? p.fromRoomId : '',
          toRoomId: typeof p.toRoomId === 'string' ? p.toRoomId : '',
          openingLabel: typeof p.openingLabel === 'string' ? p.openingLabel : '',
          wallThicknessM: typeof p.wallThicknessM === 'string' ? p.wallThicknessM : '',
          notes: typeof p.notes === 'string' ? p.notes : '',
          timestampMillis:
            typeof p.timestampMillis === 'number' ? p.timestampMillis : Date.now(),
        }))
    : [];

  if (floors.length === 0) {
    return createDefaultInternalData();
  }

  return {
    floors,
    rooms,
    passages,
    activeFloorId: typeof obj.activeFloorId === 'string' ? obj.activeFloorId : floors[0]?.id,
    activeRoomId:
      typeof obj.activeRoomId === 'string'
        ? obj.activeRoomId
        : rooms.find((r) => r.floorId === (obj.activeFloorId ?? floors[0]?.id))?.id ?? rooms[0]?.id,
    activeWallId: typeof obj.activeWallId === 'string' ? obj.activeWallId : undefined,
  };
}

export function createProjectId(): string {
  const rand = Math.random().toString(36).slice(2, 8);
  return `proj_${Date.now()}_${rand}`;
}

export function createNewProjectObject(
  overrides: Partial<SurveyProject> = {},
): SurveyProject {
  const now = Date.now();
  const surveyMode = normalizeSurveyMode(overrides.surveyMode);
  const internalData =
    overrides.internalData !== undefined
      ? normalizeInternalData(overrides.internalData)
      : surveyMode === 'INTERNO_PLANIMETRICO'
        ? createDefaultInternalData()
        : undefined;
  return {
    id: overrides.id ?? createProjectId(),
    projectTitle: overrides.projectTitle ?? '',
    surveyDateTime: overrides.surveyDateTime ?? formatLocalDateTimeInput(),
    startCoordinates: overrides.startCoordinates ?? '',
    distoModel: overrides.distoModel ?? 'CLASSIC',
    surveyMode,
    hasChosenMode: overrides.hasChosenMode ?? false,
    internalData,
    plan1ImgPath: overrides.plan1ImgPath ?? null,
    plan2ImgPath: overrides.plan2ImgPath ?? null,
    status: overrides.status ?? 'ACTIVE',
    createdAtMillis: overrides.createdAtMillis ?? now,
    updatedAtMillis: overrides.updatedAtMillis ?? now,
    syncStatus: overrides.syncStatus ?? 'LOCAL_ONLY',
    syncedAtMillis: overrides.syncedAtMillis,
    lastSyncError: overrides.lastSyncError,
  };
}

function openDb(): Promise<IDBDatabase> {
  return new Promise((resolve, reject) => {
    if (typeof indexedDB === 'undefined') {
      reject(new Error('IndexedDB not supported'));
      return;
    }
    const req = indexedDB.open(DB_NAME, DB_VERSION);
    req.onupgradeneeded = () => {
      const db = req.result;
      const tx = req.transaction;
      let pointsStore: IDBObjectStore;
      if (!db.objectStoreNames.contains(STORE_POINTS)) {
        pointsStore = db.createObjectStore(STORE_POINTS, {
          keyPath: 'id',
          autoIncrement: true,
        });
      } else {
        pointsStore = tx!.objectStore(STORE_POINTS);
      }
      if (!pointsStore.indexNames.contains('by_project')) {
        pointsStore.createIndex('by_project', 'projectId', { unique: false });
      }
      if (!db.objectStoreNames.contains(STORE_PROJECTS)) {
        db.createObjectStore(STORE_PROJECTS, { keyPath: 'id' });
      }
      if (!db.objectStoreNames.contains(STORE_SYNC_QUEUE)) {
        db.createObjectStore(STORE_SYNC_QUEUE, { keyPath: 'queueKey' });
      }
    };
    req.onsuccess = () => resolve(req.result);
    req.onerror = () => reject(req.error ?? new Error('IndexedDB open error'));
  });
}

function normalizeProject(raw: Partial<SurveyProject>): SurveyProject {
  const now = Date.now();
  const surveyMode = normalizeSurveyMode(raw.surveyMode);
  const internalData = raw.internalData
    ? normalizeInternalData(raw.internalData)
    : surveyMode === 'INTERNO_PLANIMETRICO'
      ? createDefaultInternalData()
      : undefined;
  return {
    id: typeof raw.id === 'string' && raw.id ? raw.id : createProjectId(),
    projectTitle: typeof raw.projectTitle === 'string' ? raw.projectTitle : '',
    surveyDateTime:
      typeof raw.surveyDateTime === 'string' ? raw.surveyDateTime : '',
    startCoordinates:
      typeof raw.startCoordinates === 'string' ? raw.startCoordinates : '',
    distoModel: raw.distoModel === 'D5' ? 'D5' : 'CLASSIC',
    surveyMode,
    hasChosenMode:
      typeof raw.hasChosenMode === 'boolean'
        ? raw.hasChosenMode
        : Boolean(raw.projectTitle?.trim() || raw.surveyMode === 'INTERNO_PLANIMETRICO' || raw.plan1ImgPath || raw.plan2ImgPath),
    internalData,
    plan1ImgPath: raw.plan1ImgPath ?? null,
    plan2ImgPath: raw.plan2ImgPath ?? null,
    status: raw.status === 'CLOSED' ? 'CLOSED' : 'ACTIVE',
    createdAtMillis: Number(raw.createdAtMillis ?? now),
    updatedAtMillis: Number(raw.updatedAtMillis ?? now),
    syncStatus: normalizeSyncStatus(raw.syncStatus),
    syncedAtMillis:
      typeof raw.syncedAtMillis === 'number' ? raw.syncedAtMillis : undefined,
    lastSyncError:
      typeof raw.lastSyncError === 'string' ? raw.lastSyncError : undefined,
  };
}

function normalizePoint(raw: Partial<SurveyPoint>, fallbackProjectId: string): SurveyPoint {
  const planIndex: PlanIndex = raw.planIndex === 2 ? 2 : 1;
  return {
    id: Number(raw.id ?? 0),
    projectId:
      typeof raw.projectId === 'string' && raw.projectId.trim().length > 0
        ? raw.projectId
        : fallbackProjectId,
    timestampMillis: Number(raw.timestampMillis ?? Date.now()),
    distoModel: raw.distoModel === 'D5' ? 'D5' : 'CLASSIC',
    measure: typeof raw.measure === 'string' ? raw.measure : '',
    screenImgPath: raw.screenImgPath ?? null,
    fromPoint: typeof raw.fromPoint === 'string' ? raw.fromPoint : '',
    toPoint: typeof raw.toPoint === 'string' ? raw.toPoint : '',
    notes: typeof raw.notes === 'string' ? raw.notes : '',
    planIndex,
    planParams: raw.planParams ?? null,
    planFromParams: raw.planFromParams ?? null,
    refDaImgPath: raw.refDaImgPath ?? null,
    refDaRawPath: raw.refDaRawPath ?? null,
    refDaParams: raw.refDaParams ?? { ...DEFAULT_CROSSHAIR_PARAMS },
    refAImgPath: raw.refAImgPath ?? null,
    refARawPath: raw.refARawPath ?? null,
    refAParams: raw.refAParams ?? { ...DEFAULT_CROSSHAIR_PARAMS },
    syncStatus: normalizeSyncStatus(raw.syncStatus),
    syncedAtMillis:
      typeof raw.syncedAtMillis === 'number' ? raw.syncedAtMillis : undefined,
    lastSyncError:
      typeof raw.lastSyncError === 'string' ? raw.lastSyncError : undefined,
  };
}

function sortPoints(list: SurveyPoint[]): SurveyPoint[] {
  return list.slice().sort((a, b) => {
    if (a.timestampMillis !== b.timestampMillis) {
      return a.timestampMillis - b.timestampMillis;
    }
    return a.id - b.id;
  });
}

function sortProjects(list: SurveyProject[]): SurveyProject[] {
  return list.slice().sort((a, b) => b.updatedAtMillis - a.updatedAtMillis);
}

function sortQueue(list: SyncQueueItem[]): SyncQueueItem[] {
  return list.slice().sort((a, b) => a.timestampMillis - b.timestampMillis);
}

export async function getAllSyncQueueItems(): Promise<SyncQueueItem[]> {
  try {
    const db = await openDb();
    return await new Promise<SyncQueueItem[]>((resolve, reject) => {
      const tx = db.transaction(STORE_SYNC_QUEUE, 'readonly');
      const req = tx.objectStore(STORE_SYNC_QUEUE).getAll();
      req.onsuccess = () => resolve(sortQueue(req.result as SyncQueueItem[]));
      req.onerror = () => reject(req.error);
    });
  } catch {
    return sortQueue(memorySyncQueueFallback);
  }
}

export async function enqueueSyncOperation(
  item: Omit<SyncQueueItem, 'attempts'>,
): Promise<SyncQueueItem[]> {
  const entry: SyncQueueItem = {
    ...item,
    attempts: 0,
    lastAttemptMillis: undefined,
    lastError: undefined,
  };
  try {
    const db = await openDb();
    await new Promise<void>((resolve, reject) => {
      const tx = db.transaction(STORE_SYNC_QUEUE, 'readwrite');
      const req = tx.objectStore(STORE_SYNC_QUEUE).put(entry);
      req.onsuccess = () => resolve();
      req.onerror = () => reject(req.error);
    });
  } catch {
    memorySyncQueueFallback = [
      ...memorySyncQueueFallback.filter((q) => q.queueKey !== entry.queueKey),
      entry,
    ];
  }
  return getAllSyncQueueItems();
}

export async function removeSyncQueueItem(
  queueKey: string,
): Promise<SyncQueueItem[]> {
  try {
    const db = await openDb();
    await new Promise<void>((resolve, reject) => {
      const tx = db.transaction(STORE_SYNC_QUEUE, 'readwrite');
      const req = tx.objectStore(STORE_SYNC_QUEUE).delete(queueKey);
      req.onsuccess = () => resolve();
      req.onerror = () => reject(req.error);
    });
  } catch {
    memorySyncQueueFallback = memorySyncQueueFallback.filter(
      (q) => q.queueKey !== queueKey,
    );
  }
  return getAllSyncQueueItems();
}

export async function markSyncQueueItemFailed(
  queueKey: string,
  errorMessage: string,
): Promise<SyncQueueItem[]> {
  try {
    const db = await openDb();
    await new Promise<void>((resolve, reject) => {
      const tx = db.transaction(STORE_SYNC_QUEUE, 'readwrite');
      const store = tx.objectStore(STORE_SYNC_QUEUE);
      const getReq = store.get(queueKey);
      getReq.onsuccess = () => {
        const cur = getReq.result as SyncQueueItem | undefined;
        if (cur) {
          store.put({
            ...cur,
            attempts: (cur.attempts ?? 0) + 1,
            lastAttemptMillis: Date.now(),
            lastError: errorMessage.slice(0, 200),
          });
        }
      };
      tx.oncomplete = () => resolve();
      tx.onerror = () => reject(tx.error);
    });
  } catch {
    memorySyncQueueFallback = memorySyncQueueFallback.map((q) =>
      q.queueKey === queueKey
        ? {
            ...q,
            attempts: q.attempts + 1,
            lastAttemptMillis: Date.now(),
            lastError: errorMessage.slice(0, 200),
          }
        : q,
    );
  }
  return getAllSyncQueueItems();
}

export async function getAllProjects(): Promise<SurveyProject[]> {
  try {
    const db = await openDb();
    return await new Promise<SurveyProject[]>((resolve, reject) => {
      const tx = db.transaction(STORE_PROJECTS, 'readonly');
      const store = tx.objectStore(STORE_PROJECTS);
      const req = store.getAll();
      req.onsuccess = () =>
        resolve(
          sortProjects(
            (req.result as Partial<SurveyProject>[]).map(normalizeProject),
          ),
        );
      req.onerror = () => reject(req.error);
    });
  } catch {
    return sortProjects(memoryProjectsFallback.map(normalizeProject));
  }
}

export async function saveProject(project: SurveyProject): Promise<void> {
  try {
    const db = await openDb();
    await new Promise<void>((resolve, reject) => {
      const tx = db.transaction(STORE_PROJECTS, 'readwrite');
      const store = tx.objectStore(STORE_PROJECTS);
      const req = store.put(project);
      req.onsuccess = () => resolve();
      req.onerror = () => reject(req.error);
    });
  } catch {
    const idx = memoryProjectsFallback.findIndex((p) => p.id === project.id);
    if (idx >= 0) {
      memoryProjectsFallback = memoryProjectsFallback.map((p) =>
        p.id === project.id ? project : p,
      );
    } else {
      memoryProjectsFallback = [project, ...memoryProjectsFallback];
    }
  }
}

export async function deleteProject(projectId: string): Promise<void> {
  try {
    const db = await openDb();
    await new Promise<void>((resolve, reject) => {
      const tx = db.transaction([STORE_PROJECTS, STORE_POINTS], 'readwrite');
      tx.objectStore(STORE_PROJECTS).delete(projectId);
      const ptsStore = tx.objectStore(STORE_POINTS);
      const getAllReq = ptsStore.getAll();
      getAllReq.onsuccess = () => {
        const all = getAllReq.result as Partial<SurveyPoint>[];
        all.forEach((pt) => {
          if (pt.projectId === projectId && typeof pt.id === 'number') {
            ptsStore.delete(pt.id);
          }
        });
      };
      tx.oncomplete = () => resolve();
      tx.onerror = () => reject(tx.error);
    });
  } catch {
    memoryProjectsFallback = memoryProjectsFallback.filter((p) => p.id !== projectId);
    memoryPointsFallback = memoryPointsFallback.filter((pt) => pt.projectId !== projectId);
  }
}

export async function getAllSurveyPoints(projectId?: string): Promise<SurveyPoint[]> {
  try {
    const db = await openDb();
    return await new Promise<SurveyPoint[]>((resolve, reject) => {
      const tx = db.transaction(STORE_POINTS, 'readonly');
      const store = tx.objectStore(STORE_POINTS);
      const req = store.getAll();
      req.onsuccess = () => {
        const rawList = req.result as Partial<SurveyPoint>[];
        const fallbackProj = loadActiveProjectId() || 'proj_default';
        const normalized = rawList.map((r) => normalizePoint(r, fallbackProj));
        const filtered = projectId
          ? normalized.filter((pt) => pt.projectId === projectId)
          : normalized;
        resolve(sortPoints(filtered));
      };
      req.onerror = () => reject(req.error);
    });
  } catch {
    const filtered = projectId
      ? memoryPointsFallback.filter((pt) => pt.projectId === projectId)
      : memoryPointsFallback;
    return sortPoints(filtered);
  }
}

export async function bootstrapWorkspaceStorage(): Promise<{
  projects: SurveyProject[];
  activeProject: SurveyProject;
  allPoints: SurveyPoint[];
}> {
  const settings = loadSurveySettings();
  let projects = await getAllProjects();
  let allPoints = await getAllSurveyPoints();

  if (projects.length === 0) {
    const initialId =
      settings.activeProjectId && settings.activeProjectId.trim().length > 0
        ? settings.activeProjectId
        : 'proj_initial';
    const initialProject = createNewProjectObject({
      id: initialId,
      projectTitle: settings.projectTitle,
      surveyDateTime: settings.surveyDateTime,
      startCoordinates: settings.startCoordinates,
      distoModel: settings.distoModel,
      hasChosenMode: allPoints.length > 0 || settings.projectTitle.trim().length > 0,
      status: 'ACTIVE',
    });
    await saveProject(initialProject);
    projects = [initialProject];

    // Migrate any legacy v1 points without projectId
    const migrated: SurveyPoint[] = [];
    for (const pt of allPoints) {
      if (!pt.projectId || pt.projectId === 'proj_default') {
        const fixed = { ...pt, projectId: initialProject.id };
        await updateSurveyPoint(fixed);
        migrated.push(fixed);
      } else {
        migrated.push(pt);
      }
    }
    allPoints = migrated;
    saveActiveProjectId(initialProject.id);
  }

  const savedActiveId = loadActiveProjectId() || settings.activeProjectId;
  const activeProject =
    projects.find((p) => p.id === savedActiveId) ?? projects[0];
  saveActiveProjectId(activeProject.id);

  return {
    projects: sortProjects(projects),
    activeProject,
    allPoints: sortPoints(allPoints),
  };
}

export async function insertSurveyPoint(
  point: Omit<SurveyPoint, 'id'>,
): Promise<SurveyPoint> {
  try {
    const db = await openDb();
    const id = await new Promise<number>((resolve, reject) => {
      const tx = db.transaction(STORE_POINTS, 'readwrite');
      const store = tx.objectStore(STORE_POINTS);
      const req = store.add(point);
      req.onsuccess = () => resolve(Number(req.result));
      req.onerror = () => reject(req.error);
    });
    return { ...point, id };
  } catch {
    const nextId = (memoryPointsFallback.at(-1)?.id ?? 0) + 1;
    const created: SurveyPoint = { ...point, id: nextId };
    memoryPointsFallback.push(created);
    return created;
  }
}

export async function updateSurveyPoint(point: SurveyPoint): Promise<void> {
  try {
    const db = await openDb();
    await new Promise<void>((resolve, reject) => {
      const tx = db.transaction(STORE_POINTS, 'readwrite');
      const store = tx.objectStore(STORE_POINTS);
      const req = store.put(point);
      req.onsuccess = () => resolve();
      req.onerror = () => reject(req.error);
    });
  } catch {
    memoryPointsFallback = memoryPointsFallback.map((p) =>
      p.id === point.id ? point : p,
    );
  }
}

export async function deleteSurveyPoint(id: number): Promise<void> {
  try {
    const db = await openDb();
    await new Promise<void>((resolve, reject) => {
      const tx = db.transaction(STORE_POINTS, 'readwrite');
      const store = tx.objectStore(STORE_POINTS);
      const req = store.delete(id);
      req.onsuccess = () => resolve();
      req.onerror = () => reject(req.error);
    });
  } catch {
    memoryPointsFallback = memoryPointsFallback.filter((p) => p.id !== id);
  }
}

export async function clearProjectSurveyPoints(projectId: string): Promise<void> {
  try {
    const db = await openDb();
    await new Promise<void>((resolve, reject) => {
      const tx = db.transaction(STORE_POINTS, 'readwrite');
      const store = tx.objectStore(STORE_POINTS);
      const req = store.getAll();
      req.onsuccess = () => {
        const list = req.result as Partial<SurveyPoint>[];
        list.forEach((pt) => {
          if (pt.projectId === projectId && typeof pt.id === 'number') {
            store.delete(pt.id);
          }
        });
      };
      tx.oncomplete = () => resolve();
      tx.onerror = () => reject(tx.error);
    });
  } catch {
    memoryPointsFallback = memoryPointsFallback.filter((p) => p.projectId !== projectId);
  }
}

export async function clearAllSurveyPoints(): Promise<void> {
  try {
    const db = await openDb();
    await new Promise<void>((resolve, reject) => {
      const tx = db.transaction(STORE_POINTS, 'readwrite');
      const store = tx.objectStore(STORE_POINTS);
      const req = store.clear();
      req.onsuccess = () => resolve();
      req.onerror = () => reject(req.error);
    });
  } catch {
    memoryPointsFallback = [];
  }
}

const getDefaultSettings = (): SurveySettings => ({
  isDarkTheme: false,
  activeProjectId: undefined,
  projectTitle: '',
  surveyDateTime: formatLocalDateTimeInput(),
  startCoordinates: '',
  distoModel: 'CLASSIC',
});

export function loadSurveySettings(): SurveySettings {
  const defaults = getDefaultSettings();
  try {
    const raw = localStorage.getItem(SETTINGS_KEY);
    if (!raw) return defaults;
    const parsed = JSON.parse(raw) as Partial<SurveySettings>;
    const savedDateTime =
      typeof parsed.surveyDateTime === 'string' &&
      parsed.surveyDateTime.trim().length > 0
        ? parsed.surveyDateTime
        : defaults.surveyDateTime;
    return {
      isDarkTheme: Boolean(parsed.isDarkTheme),
      activeProjectId:
        typeof parsed.activeProjectId === 'string' && parsed.activeProjectId.trim()
          ? parsed.activeProjectId
          : undefined,
      projectTitle:
        typeof parsed.projectTitle === 'string' ? parsed.projectTitle : '',
      surveyDateTime: savedDateTime,
      startCoordinates:
        typeof parsed.startCoordinates === 'string'
          ? parsed.startCoordinates
          : '',
      distoModel: parsed.distoModel === 'D5' ? 'D5' : 'CLASSIC',
    };
  } catch {
    return defaults;
  }
}

export function saveSurveySettings(settings: SurveySettings): void {
  try {
    localStorage.setItem(SETTINGS_KEY, JSON.stringify(settings));
  } catch {
    // ignore storage quota errors
  }
}

export function loadPhotoSource(): PhotoSource {
  try {
    return localStorage.getItem(PHOTO_SOURCE_KEY) === 'GALLERY'
      ? 'GALLERY'
      : 'CAMERA';
  } catch {
    return 'CAMERA';
  }
}

export function savePhotoSource(source: PhotoSource): void {
  try {
    localStorage.setItem(PHOTO_SOURCE_KEY, source);
  } catch {
    // ignore storage quota errors
  }
}

export function loadActiveProjectId(): string | null {
  try {
    return localStorage.getItem(ACTIVE_PROJECT_KEY);
  } catch {
    return null;
  }
}

export function saveActiveProjectId(projectId: string): void {
  try {
    localStorage.setItem(ACTIVE_PROJECT_KEY, projectId);
  } catch {
    // ignore storage quota errors
  }
}
