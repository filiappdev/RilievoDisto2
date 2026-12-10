import { FirebaseApp, initializeApp } from 'firebase/app';
import {
  Auth,
  browserLocalPersistence,
  getAuth,
  GoogleAuthProvider,
  setPersistence,
  signInWithPopup,
  signOut,
  User,
} from 'firebase/auth';
import {
  collection,
  deleteDoc,
  doc,
  Firestore,
  getDoc,
  getDocFromServer,
  getDocs,
  initializeFirestore,
  limit,
  orderBy,
  persistentLocalCache,
  persistentMultipleTabManager,
  query,
  serverTimestamp,
  setDoc,
  updateDoc,
  where,
  writeBatch,
} from 'firebase/firestore';
import firebaseConfig from '../firebase-applet-config.json';
import {
  CrosshairParams,
  DEFAULT_CROSSHAIR_PARAMS,
  DistoModel,
  InternalFloor,
  InternalRoom,
  PlanIndex,
  ProjectStatus,
  RoomPassage,
  SurveyMode,
  SurveyPoint,
  SurveyProject,
  SurveySettings,
} from './types/survey';

export const isFirebaseConfigured = Boolean(
  firebaseConfig.apiKey &&
    firebaseConfig.projectId &&
    firebaseConfig.projectId !== 'remixed-project-id',
);

const app: FirebaseApp | null = isFirebaseConfigured
  ? initializeApp(firebaseConfig)
  : null;

function createFirestoreInstance(firebaseApp: FirebaseApp): Firestore {
  const databaseId = firebaseConfig.firestoreDatabaseId || undefined;
  try {
    return initializeFirestore(
      firebaseApp,
      {
        experimentalAutoDetectLongPolling: true,
        localCache: persistentLocalCache({
          tabManager: persistentMultipleTabManager(),
        }),
      },
      databaseId,
    );
  } catch {
    return initializeFirestore(
      firebaseApp,
      { experimentalAutoDetectLongPolling: true },
      databaseId,
    );
  }
}

export const db: Firestore | null = app ? createFirestoreInstance(app) : null;

export const auth: Auth | null = app ? getAuth(app) : null;
export const googleProvider = new GoogleAuthProvider();
googleProvider.addScope('email');
googleProvider.addScope('profile');
googleProvider.setCustomParameters({ prompt: 'select_account' });

if (auth) {
  void setPersistence(auth, browserLocalPersistence).catch(() => {
    // Ignore persistence errors in restricted browser contexts
  });
}

export enum OperationType {
  CREATE = 'create',
  UPDATE = 'update',
  DELETE = 'delete',
  LIST = 'list',
  GET = 'get',
  WRITE = 'write',
}

export interface FirestoreErrorInfo {
  error: string;
  operationType: OperationType;
  path: string | null;
  authInfo: {
    userId?: string | null;
    email?: string | null;
    emailVerified?: boolean | null;
    isAnonymous?: boolean | null;
    tenantId?: string | null;
    providerInfo?: {
      providerId?: string | null;
      email?: string | null;
    }[];
  };
}

export function handleFirestoreError(
  error: unknown,
  operationType: OperationType,
  path: string | null,
): never {
  const errInfo: FirestoreErrorInfo = {
    error: error instanceof Error ? error.message : String(error),
    authInfo: {
      userId: auth?.currentUser?.uid,
      email: auth?.currentUser?.email,
      emailVerified: auth?.currentUser?.emailVerified,
      isAnonymous: auth?.currentUser?.isAnonymous,
      tenantId: auth?.currentUser?.tenantId,
      providerInfo:
        auth?.currentUser?.providerData?.map((provider) => ({
          providerId: provider.providerId,
          email: provider.email,
        })) || [],
    },
    operationType,
    path,
  };
  console.error('Firestore Error: ', JSON.stringify(errInfo));
  throw new Error(JSON.stringify(errInfo));
}

async function testConnection(): Promise<void> {
  if (!db) return;
  if (typeof navigator !== 'undefined' && !navigator.onLine) return;
  try {
    await getDocFromServer(doc(db, 'test', 'connection'));
  } catch (error) {
    if (
      error instanceof Error &&
      error.message.includes('the client is offline')
    ) {
      console.warn('Firestore non raggiungibile: modalità locale attiva.');
    }
  }
}

void testConnection();

export function getGoogleAuthErrorMessage(error: unknown): string {
  const code =
    typeof error === 'object' &&
    error !== null &&
    'code' in error &&
    typeof (error as { code?: unknown }).code === 'string'
      ? (error as { code: string }).code
      : '';

  switch (code) {
    case 'auth/not-configured':
      return 'Firebase non ancora configurato: collega il nuovo progetto rilievo-disto-app.';
    case 'auth/popup-closed-by-user':
    case 'auth/cancelled-popup-request':
      return 'Accesso con Google annullato.';
    case 'auth/popup-blocked':
      return 'Popup bloccato dal browser: abilita i popup per accedere con Google.';
    case 'auth/unauthorized-domain':
      return 'Dominio non ancora autorizzato in Firebase Authentication.';
    case 'auth/operation-not-allowed':
      return 'Provider Google non abilitato nella console Firebase.';
    case 'auth/network-request-failed':
      return 'Connessione assente: controlla la rete e riprova.';
    default:
      return 'Accesso Google non riuscito. Riprova.';
  }
}

export async function signInWithGoogle(): Promise<User> {
  if (!auth) {
    const err = new Error('Firebase not configured') as Error & { code: string };
    err.code = 'auth/not-configured';
    throw err;
  }
  const result = await signInWithPopup(auth, googleProvider);
  return result.user;
}

export async function signOutFirebase(): Promise<void> {
  if (!auth) return;
  await signOut(auth);
}

function clampCrosshairParams(p: CrosshairParams): CrosshairParams {
  return {
    xPct: Math.min(100, Math.max(0, Number.isFinite(p.xPct) ? p.xPct : 50)),
    yPct: Math.min(100, Math.max(0, Number.isFinite(p.yPct) ? p.yPct : 50)),
    scale: Math.min(3, Math.max(0.2, Number.isFinite(p.scale) ? p.scale : 1.2)),
    angleDeg: Math.min(
      180,
      Math.max(-180, Number.isFinite(p.angleDeg) ? p.angleDeg : 0),
    ),
  };
}

function sanitizeStr(val: string, maxLen: number): string {
  return val.slice(0, maxLen);
}

function sanitizeSafeId(val: string, fallback = 'proj_initial'): string {
  const clean = val.replace(/[^a-zA-Z0-9_-]/g, '_').slice(0, 128);
  return clean || fallback;
}

function pointDocId(localId: number): string {
  return `pt_${localId}`;
}

export interface CloudInternalRoomRecord {
  projectId: string;
  room: InternalRoom;
}

function sanitizeFloorsForCloud(floors: InternalFloor[] | undefined): InternalFloor[] {
  if (!Array.isArray(floors)) return [];
  return floors.slice(0, 20).map((f, idx) => ({
    id: sanitizeSafeId(f.id, `floor_${idx}`),
    name: sanitizeStr(f.name || `Piano ${idx}`, 120),
    orderIndex: Number.isFinite(f.orderIndex) ? Math.round(f.orderIndex) : idx,
  }));
}

function sanitizePassagesForCloud(passages: RoomPassage[] | undefined): RoomPassage[] {
  if (!Array.isArray(passages)) return [];
  return passages.slice(0, 60).map((p, idx) => ({
    id: sanitizeSafeId(p.id, `pass_${idx}`),
    floorId: sanitizeSafeId(p.floorId, 'floor_0'),
    fromRoomId: sanitizeSafeId(p.fromRoomId, 'room_0'),
    toRoomId: sanitizeSafeId(p.toRoomId, 'room_1'),
    openingLabel: sanitizeStr(p.openingLabel || 'Varco', 120),
    wallThicknessM: sanitizeStr(p.wallThicknessM || '', 24),
    notes: sanitizeStr(p.notes || '', 240),
    timestampMillis: Number.isFinite(p.timestampMillis)
      ? Math.round(p.timestampMillis)
      : Date.now(),
  }));
}

function sanitizeRoomForCloud(room: InternalRoom) {
  return {
    floorId: sanitizeSafeId(room.floorId, 'floor_0'),
    name: sanitizeStr(room.name.trim() || 'Vano', 120),
    ceilingHeightM: sanitizeStr(room.ceilingHeightM ?? '', 24),
    toleranceMm: Math.min(50, Math.max(1, Math.round(room.toleranceMm ?? 10))),
    walls: room.walls.slice(0, 24).map((w, wIdx) => ({
      id: sanitizeSafeId(w.id, `wall_${wIdx}`),
      code: sanitizeStr(w.code || `L${wIdx + 1}`, 24),
      label: sanitizeStr(w.label || `Parete L${wIdx + 1}`, 80),
      totalLengthM: sanitizeStr(w.totalLengthM || '', 24),
      toleranceMm: Math.min(50, Math.max(1, Math.round(w.toleranceMm || 10))),
      notes: sanitizeStr(w.notes ?? '', 300),
      segments: w.segments.slice(0, 24).map((s, sIdx) => ({
        id: sanitizeSafeId(s.id, `seg_${wIdx}_${sIdx}`),
        kind: s.kind === 'APERTURA' ? 'APERTURA' : 'MURO',
        openingType:
          s.kind === 'APERTURA' ? (s.openingType ?? 'FINESTRA') : '',
        label: sanitizeStr(s.label || '', 80),
        lengthM: sanitizeStr(s.lengthM || '', 24),
        openingHeightM: sanitizeStr(s.openingHeightM ?? '', 24),
        sillHeightM: sanitizeStr(s.sillHeightM ?? '', 24),
        notes: sanitizeStr(s.notes ?? '', 240),
        timestampMillis: Number.isFinite(s.timestampMillis)
          ? Math.round(s.timestampMillis!)
          : Date.now(),
      })),
    })),
    diagonals: room.diagonals.slice(0, 20).map((d, dIdx) => ({
      id: sanitizeSafeId(d.id, `diag_${dIdx}`),
      code: sanitizeStr(d.code || `D${dIdx + 1}`, 24),
      fromVertexIndex: Math.max(0, Math.round(d.fromVertexIndex)),
      toVertexIndex: Math.max(0, Math.round(d.toVertexIndex)),
      lengthM: sanitizeStr(d.lengthM || '', 24),
      notes: sanitizeStr(d.notes ?? '', 240),
      timestampMillis: Number.isFinite(d.timestampMillis)
        ? Math.round(d.timestampMillis!)
        : Date.now(),
    })),
    sketchVertices: Array.isArray(room.sketchVertices)
      ? room.sketchVertices.slice(0, 20).map((v, vIdx) => ({
          id: sanitizeSafeId(v.id, `vx_${vIdx}`),
          label: sanitizeStr(v.label || String.fromCharCode(65 + (vIdx % 26)), 6),
          xPct: Math.max(0, Math.min(100, Number(v.xPct) || 50)),
          yPct: Math.max(0, Math.min(100, Number(v.yPct) || 50)),
        }))
      : null,
    sketchMode: room.sketchMode === 'PHOTO' ? 'PHOTO' : 'DRAW',
    notes: sanitizeStr(room.notes ?? '', 500),
    updatedAtMillis: Math.max(0, Math.round(room.updatedAtMillis || Date.now())),
  };
}

export async function loadCloudProjects(uid: string): Promise<SurveyProject[]> {
  if (!db) return [];
  const path = `users/${uid}/projects`;
  try {
    const q = query(
      collection(db, path),
      where('ownerId', '==', uid),
      orderBy('updatedAtMillis', 'desc'),
      limit(100),
    );
    const snap = await getDocs(q);
    return snap.docs.map((d) => {
      const data = d.data();
      const status: ProjectStatus =
        data.status === 'CLOSED' ? 'CLOSED' : 'ACTIVE';
      const surveyMode: SurveyMode =
        data.surveyMode === 'INTERNO_PLANIMETRICO'
          ? 'INTERNO_PLANIMETRICO'
          : 'PUNTUALE';
      const floors = sanitizeFloorsForCloud(
        data.internalFloors as InternalFloor[] | undefined,
      );
      const passages = sanitizePassagesForCloud(
        data.roomPassages as RoomPassage[] | undefined,
      );
      return {
        id: typeof data.projectId === 'string' ? data.projectId : d.id,
        projectTitle: typeof data.projectTitle === 'string' ? data.projectTitle : '',
        surveyDateTime:
          typeof data.surveyDateTime === 'string' ? data.surveyDateTime : '',
        startCoordinates:
          typeof data.startCoordinates === 'string' ? data.startCoordinates : '',
        distoModel: (data.distoModel === 'D5' ? 'D5' : 'CLASSIC') as DistoModel,
        surveyMode,
        hasChosenMode:
          typeof data.hasChosenMode === 'boolean' ? data.hasChosenMode : true,
        internalData:
          floors.length > 0 || surveyMode === 'INTERNO_PLANIMETRICO'
            ? {
                floors,
                rooms: [],
                passages,
                activeFloorId:
                  typeof data.activeFloorId === 'string'
                    ? data.activeFloorId
                    : floors[0]?.id,
                activeRoomId:
                  typeof data.activeRoomId === 'string'
                    ? data.activeRoomId
                    : undefined,
                activeWallId:
                  typeof data.activeWallId === 'string'
                    ? data.activeWallId
                    : undefined,
              }
            : undefined,
        plan1ImgPath: null,
        plan2ImgPath: null,
        status,
        createdAtMillis: Number(data.createdAtMillis ?? Date.now()),
        updatedAtMillis: Number(data.updatedAtMillis ?? Date.now()),
      };
    });
  } catch (error) {
    handleFirestoreError(error, OperationType.LIST, path);
  }
}

export async function saveOrUpdateCloudProject(
  uid: string,
  project: SurveyProject,
): Promise<void> {
  if (!db) return;
  const safeProjId = sanitizeSafeId(project.id);
  const path = `users/${uid}/projects/${safeProjId}`;
  const floors = sanitizeFloorsForCloud(project.internalData?.floors);
  const passages = sanitizePassagesForCloud(project.internalData?.passages);
  try {
    const ref = doc(db, path);
    const snap = await getDoc(ref);
    const mutableFields: Record<string, unknown> = {
      projectTitle: sanitizeStr(project.projectTitle, 160),
      surveyDateTime: sanitizeStr(project.surveyDateTime, 64),
      startCoordinates: sanitizeStr(project.startCoordinates, 96),
      distoModel: project.distoModel,
      surveyMode: project.surveyMode,
      hasChosenMode: Boolean(project.hasChosenMode ?? true),
      internalFloors: floors,
      roomPassages: passages,
      status: project.status,
      updatedAtMillis: Math.max(0, Math.round(project.updatedAtMillis)),
      updatedAt: serverTimestamp(),
    };
    if (project.internalData?.activeFloorId) {
      mutableFields.activeFloorId = sanitizeSafeId(project.internalData.activeFloorId);
    }
    if (project.internalData?.activeRoomId) {
      mutableFields.activeRoomId = sanitizeSafeId(project.internalData.activeRoomId);
    }
    if (project.internalData?.activeWallId) {
      mutableFields.activeWallId = sanitizeSafeId(project.internalData.activeWallId);
    }

    if (snap.exists()) {
      await updateDoc(ref, mutableFields);
    } else {
      await setDoc(ref, {
        ownerId: uid,
        projectId: safeProjId,
        ...mutableFields,
        createdAtMillis: Math.max(0, Math.round(project.createdAtMillis)),
        createdAt: serverTimestamp(),
      });
    }
  } catch (error) {
    handleFirestoreError(error, OperationType.WRITE, path);
  }
}

export async function loadCloudInternalRooms(
  uid: string,
): Promise<CloudInternalRoomRecord[]> {
  if (!db) return [];
  const path = `users/${uid}/internalRooms`;
  try {
    const q = query(
      collection(db, path),
      where('ownerId', '==', uid),
      orderBy('updatedAtMillis', 'desc'),
      limit(300),
    );
    const snap = await getDocs(q);
    return snap.docs.map((d) => {
      const data = d.data();
      const projectId =
        typeof data.projectId === 'string' && data.projectId
          ? data.projectId
          : 'proj_initial';
      const room: InternalRoom = {
        id: typeof data.roomId === 'string' ? data.roomId : d.id,
        floorId: typeof data.floorId === 'string' ? data.floorId : 'floor_0',
        name: typeof data.name === 'string' ? data.name : 'Vano',
        ceilingHeightM:
          typeof data.ceilingHeightM === 'string' ? data.ceilingHeightM : '',
        toleranceMm:
          typeof data.toleranceMm === 'number' ? data.toleranceMm : 10,
        walls: Array.isArray(data.walls)
          ? (data.walls as InternalRoom['walls']).map((w) => ({
              ...w,
              totalScreenImgPath: null,
              segments: Array.isArray(w.segments)
                ? w.segments.map((s) => ({
                    ...s,
                    openingType:
                      s.kind === 'APERTURA'
                        ? s.openingType || 'FINESTRA'
                        : undefined,
                    screenImgPath: null,
                    openingPhotoPath: null,
                  }))
                : [],
            }))
          : [],
        diagonals: Array.isArray(data.diagonals)
          ? (data.diagonals as InternalRoom['diagonals']).map((dg) => ({
              ...dg,
              screenImgPath: null,
            }))
          : [],
        sketchVertices: Array.isArray(data.sketchVertices)
          ? data.sketchVertices.map((v: Record<string, unknown>, vIdx: number) => ({
              id: typeof v.id === 'string' ? v.id : `vx_${vIdx}`,
              label:
                typeof v.label === 'string'
                  ? v.label
                  : String.fromCharCode(65 + (vIdx % 26)),
              xPct: Number(v.xPct ?? 50),
              yPct: Number(v.yPct ?? 50),
            }))
          : undefined,
        sketchMode: data.sketchMode === 'PHOTO' ? 'PHOTO' : 'DRAW',
        notes: typeof data.notes === 'string' ? data.notes : '',
        updatedAtMillis: Number(data.updatedAtMillis ?? Date.now()),
      };
      return { projectId, room };
    });
  } catch (error) {
    handleFirestoreError(error, OperationType.LIST, path);
  }
}

export async function saveOrUpdateCloudInternalRoom(
  uid: string,
  projectId: string,
  room: InternalRoom,
): Promise<void> {
  if (!db) return;
  const safeProjId = sanitizeSafeId(projectId);
  const safeRoomId = sanitizeSafeId(room.id, `room_${Date.now()}`);
  const path = `users/${uid}/internalRooms/${safeRoomId}`;
  const cleanRoom = sanitizeRoomForCloud(room);
  try {
    const ref = doc(db, path);
    const snap = await getDoc(ref);
    if (snap.exists()) {
      await updateDoc(ref, {
        ...cleanRoom,
        updatedAt: serverTimestamp(),
      });
    } else {
      await setDoc(ref, {
        ownerId: uid,
        projectId: safeProjId,
        roomId: safeRoomId,
        ...cleanRoom,
        createdAt: serverTimestamp(),
        updatedAt: serverTimestamp(),
      });
    }
  } catch (error) {
    handleFirestoreError(error, OperationType.WRITE, path);
  }
}

export async function deleteCloudInternalRooms(
  uid: string,
  roomIds: string[],
): Promise<void> {
  if (!db || roomIds.length === 0) return;
  const basePath = `users/${uid}/internalRooms`;
  try {
    const batch = writeBatch(db);
    roomIds.slice(0, 400).forEach((id) => {
      batch.delete(doc(db, basePath, sanitizeSafeId(id, id)));
    });
    await batch.commit();
  } catch (error) {
    handleFirestoreError(error, OperationType.DELETE, basePath);
  }
}

export async function deleteCloudProject(
  uid: string,
  projectId: string,
  pointIds: number[],
  roomIds: string[] = [],
): Promise<void> {
  if (!db) return;
  const safeProjId = sanitizeSafeId(projectId);
  const projPath = `users/${uid}/projects/${safeProjId}`;
  try {
    await deleteDoc(doc(db, projPath));
    if (pointIds.length > 0) {
      await clearCloudSurveyPoints(uid, pointIds);
    }
    if (roomIds.length > 0) {
      await deleteCloudInternalRooms(uid, roomIds);
    }
  } catch (error) {
    handleFirestoreError(error, OperationType.DELETE, projPath);
  }
}

export async function loadCloudSurveyPoints(
  uid: string,
): Promise<SurveyPoint[]> {
  if (!db) return [];
  const path = `users/${uid}/surveyPoints`;
  try {
    const q = query(
      collection(db, path),
      where('ownerId', '==', uid),
      orderBy('timestampMillis', 'asc'),
      limit(300),
    );
    const snap = await getDocs(q);
    return snap.docs.map((d) => {
      const data = d.data();
      const planIndex: PlanIndex = data.planIndex === 2 ? 2 : 1;
      return {
        id: Number(data.localId ?? 0),
        projectId:
          typeof data.projectId === 'string' && data.projectId
            ? data.projectId
            : 'proj_initial',
        timestampMillis: Number(data.timestampMillis ?? Date.now()),
        distoModel: data.distoModel === 'D5' ? 'D5' : 'CLASSIC',
        measure: typeof data.measure === 'string' ? data.measure : '',
        screenImgPath: null,
        fromPoint: typeof data.fromPoint === 'string' ? data.fromPoint : '',
        toPoint: typeof data.toPoint === 'string' ? data.toPoint : '',
        notes: typeof data.notes === 'string' ? data.notes : '',
        planIndex,
        planParams: data.planParams
          ? clampCrosshairParams(data.planParams as CrosshairParams)
          : null,
        planFromParams: data.planFromParams
          ? clampCrosshairParams(data.planFromParams as CrosshairParams)
          : null,
        refDaImgPath: null,
        refDaRawPath: null,
        refDaParams: data.refDaParams
          ? clampCrosshairParams(data.refDaParams as CrosshairParams)
          : { ...DEFAULT_CROSSHAIR_PARAMS },
        refAImgPath: null,
        refARawPath: null,
        refAParams: data.refAParams
          ? clampCrosshairParams(data.refAParams as CrosshairParams)
          : { ...DEFAULT_CROSSHAIR_PARAMS },
      };
    });
  } catch (error) {
    handleFirestoreError(error, OperationType.LIST, path);
  }
}

export async function saveCloudSurveyPoint(
  uid: string,
  point: SurveyPoint,
): Promise<void> {
  if (!db) return;
  const docId = pointDocId(point.id);
  const path = `users/${uid}/surveyPoints/${docId}`;
  try {
    await setDoc(doc(db, path), {
      ownerId: uid,
      projectId: sanitizeSafeId(point.projectId),
      localId: point.id,
      timestampMillis: point.timestampMillis,
      distoModel: point.distoModel,
      measure: sanitizeStr(point.measure, 32),
      fromPoint: sanitizeStr(point.fromPoint, 200),
      toPoint: sanitizeStr(point.toPoint, 200),
      notes: sanitizeStr(point.notes, 1000),
      planIndex: point.planIndex === 2 ? 2 : 1,
      planParams: point.planParams ? clampCrosshairParams(point.planParams) : null,
      planFromParams: point.planFromParams
        ? clampCrosshairParams(point.planFromParams)
        : null,
      refDaParams: clampCrosshairParams(point.refDaParams),
      refAParams: clampCrosshairParams(point.refAParams),
      createdAt: serverTimestamp(),
      updatedAt: serverTimestamp(),
    });
  } catch (error) {
    handleFirestoreError(error, OperationType.CREATE, path);
  }
}

export async function updateCloudSurveyPoint(
  uid: string,
  point: SurveyPoint,
): Promise<void> {
  if (!db) return;
  const docId = pointDocId(point.id);
  const path = `users/${uid}/surveyPoints/${docId}`;
  try {
    await updateDoc(doc(db, path), {
      projectId: sanitizeSafeId(point.projectId),
      distoModel: point.distoModel,
      measure: sanitizeStr(point.measure, 32),
      fromPoint: sanitizeStr(point.fromPoint, 200),
      toPoint: sanitizeStr(point.toPoint, 200),
      notes: sanitizeStr(point.notes, 1000),
      planIndex: point.planIndex === 2 ? 2 : 1,
      planParams: point.planParams ? clampCrosshairParams(point.planParams) : null,
      planFromParams: point.planFromParams
        ? clampCrosshairParams(point.planFromParams)
        : null,
      refDaParams: clampCrosshairParams(point.refDaParams),
      refAParams: clampCrosshairParams(point.refAParams),
      updatedAt: serverTimestamp(),
    });
  } catch (error) {
    handleFirestoreError(error, OperationType.UPDATE, path);
  }
}

export async function saveOrUpdateCloudSurveyPoint(
  uid: string,
  point: SurveyPoint,
): Promise<void> {
  if (!db) return;
  const docId = pointDocId(point.id);
  const path = `users/${uid}/surveyPoints/${docId}`;
  try {
    const ref = doc(db, path);
    const snap = await getDoc(ref);
    if (snap.exists()) {
      await updateCloudSurveyPoint(uid, point);
    } else {
      await saveCloudSurveyPoint(uid, point);
    }
  } catch (error) {
    handleFirestoreError(error, OperationType.WRITE, path);
  }
}

export async function deleteCloudSurveyPoint(
  uid: string,
  localId: number,
): Promise<void> {
  if (!db) return;
  const docId = pointDocId(localId);
  const path = `users/${uid}/surveyPoints/${docId}`;
  try {
    await deleteDoc(doc(db, path));
  } catch (error) {
    handleFirestoreError(error, OperationType.DELETE, path);
  }
}

export async function clearCloudSurveyPoints(
  uid: string,
  pointIds: number[],
): Promise<void> {
  if (!db || pointIds.length === 0) return;
  const basePath = `users/${uid}/surveyPoints`;
  try {
    const batch = writeBatch(db);
    pointIds.slice(0, 400).forEach((id) => {
      batch.delete(doc(db, basePath, pointDocId(id)));
    });
    await batch.commit();
  } catch (error) {
    handleFirestoreError(error, OperationType.DELETE, basePath);
  }
}

export async function loadCloudSettings(
  uid: string,
): Promise<SurveySettings | null> {
  if (!db) return null;
  const path = `users/${uid}/settings/preferences`;
  try {
    const snap = await getDoc(doc(db, path));
    if (!snap.exists()) return null;
    const data = snap.data();
    return {
      activeProjectId:
        typeof data.activeProjectId === 'string' && data.activeProjectId
          ? data.activeProjectId
          : undefined,
      projectTitle:
        typeof data.projectTitle === 'string' ? data.projectTitle : '',
      surveyDateTime:
        typeof data.surveyDateTime === 'string' ? data.surveyDateTime : '',
      startCoordinates:
        typeof data.startCoordinates === 'string' ? data.startCoordinates : '',
      distoModel: (data.distoModel === 'D5' ? 'D5' : 'CLASSIC') as DistoModel,
      isDarkTheme: Boolean(data.isDarkTheme),
    };
  } catch (error) {
    handleFirestoreError(error, OperationType.GET, path);
  }
}

export async function saveCloudSettings(
  uid: string,
  settings: SurveySettings,
): Promise<void> {
  if (!db) return;
  const path = `users/${uid}/settings/preferences`;
  try {
    const ref = doc(db, path);
    const existingSnap = await getDoc(ref);
    const activeProjectId = settings.activeProjectId
      ? sanitizeSafeId(settings.activeProjectId)
      : undefined;
    const payload: Record<string, unknown> = {
      ownerId: uid,
      projectTitle: sanitizeStr(settings.projectTitle, 160),
      surveyDateTime: sanitizeStr(settings.surveyDateTime, 64),
      startCoordinates: sanitizeStr(settings.startCoordinates, 96),
      distoModel: settings.distoModel,
      isDarkTheme: Boolean(settings.isDarkTheme),
      updatedAt: serverTimestamp(),
    };
    if (activeProjectId) {
      payload.activeProjectId = activeProjectId;
    }
    if (existingSnap.exists()) {
      const updatePayload: Record<string, unknown> = {
        projectTitle: payload.projectTitle,
        surveyDateTime: payload.surveyDateTime,
        startCoordinates: payload.startCoordinates,
        distoModel: payload.distoModel,
        isDarkTheme: payload.isDarkTheme,
        updatedAt: serverTimestamp(),
      };
      if (activeProjectId) {
        updatePayload.activeProjectId = activeProjectId;
      }
      await updateDoc(ref, updatePayload);
    } else {
      await setDoc(ref, payload);
    }
  } catch (error) {
    handleFirestoreError(error, OperationType.WRITE, path);
  }
}
