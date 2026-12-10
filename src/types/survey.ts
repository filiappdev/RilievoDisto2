export type DistoModel = 'CLASSIC' | 'D5';

export type PhotoSource = 'CAMERA' | 'GALLERY';

export type PlanIndex = 1 | 2;

export type ProjectStatus = 'ACTIVE' | 'CLOSED';

export type SyncStatus = 'LOCAL_ONLY' | 'PENDING' | 'SYNCED' | 'ERROR';

export type SyncEntityType = 'PROJECT' | 'POINT' | 'SETTINGS' | 'INTERNAL_ROOM';

export type SyncOperationType = 'UPSERT' | 'DELETE' | 'CLEAR_POINTS';

export type SurveyMode = 'PUNTUALE' | 'INTERNO_PLANIMETRICO';

export type WallSegmentKind = 'MURO' | 'APERTURA';

export type OpeningType = 'FINESTRA' | 'PORTA' | 'PORTAFINESTRA';

export type OpeningHingeSide = 'LEFT' | 'RIGHT';

export type OpeningSwingSide = 'INWARD' | 'OUTWARD';

export interface WallOpening {
  id: string;
  kind: 'PORTA' | 'FINESTRA';
  label: string;
  offsetM: number; // distance from wall start vertex (A) in meters
  widthM: string;
  heightM: string;
  sillHeightM: string; // "0.00" for doors, e.g. "1.00" for windows
  hingeSide?: OpeningHingeSide; // for doors: LEFT (at offsetM) or RIGHT (at offsetM + widthM)
  swingSide?: OpeningSwingSide; // for doors: INWARD (into room) or OUTWARD
}

export interface WallSegment {
  id: string;
  kind: WallSegmentKind;
  openingType?: OpeningType;
  label: string;
  lengthM: string;
  screenImgPath?: string | null;
  openingHeightM?: string;
  sillHeightM?: string;
  openingPhotoPath?: string | null;
  notes?: string;
  timestampMillis?: number;
}

export interface InternalWall {
  id: string;
  code: string;
  label: string;
  totalLengthM: string;
  totalScreenImgPath?: string | null;
  toleranceMm: number;
  thicknessM?: string;
  openings?: WallOpening[];
  segments: WallSegment[];
  notes?: string;
}

export interface RoomDiagonal {
  id: string;
  code: string;
  fromVertexIndex: number;
  toVertexIndex: number;
  lengthM: string;
  screenImgPath?: string | null;
  notes?: string;
  timestampMillis?: number;
}

export interface RoomSketchVertex {
  id: string;
  label: string;
  xPct: number;
  yPct: number;
}

export interface RoomPlanPlacement {
  xM: number;
  yM: number;
  rotationDeg: number;
  isPlaced: boolean;
}

export interface InternalRoom {
  id: string;
  floorId: string;
  name: string;
  ceilingHeightM?: string;
  toleranceMm?: number;
  walls: InternalWall[];
  diagonals: RoomDiagonal[];
  notes?: string;
  updatedAtMillis: number;
  sketchPhotoPath?: string | null;
  sketchVertices?: RoomSketchVertex[];
  sketchMode?: 'DRAW' | 'PHOTO';
  photoZoom?: number;
  photoPanX?: number;
  photoPanY?: number;
  lastWindowWidthM?: string;
  lastWindowHeightM?: string;
  lastWindowSillHeightM?: string;
  lastDoorWidthM?: string;
  lastDoorHeightM?: string;
  isStairwell?: boolean;
  planPlacement?: RoomPlanPlacement;
}

export interface InternalFloor {
  id: string;
  name: string;
  orderIndex: number;
}

export interface RoomPassage {
  id: string;
  floorId: string;
  fromRoomId: string;
  toRoomId: string;
  openingLabel: string;
  wallThicknessM: string;
  notes?: string;
  timestampMillis: number;
}

export interface InternalSurveyData {
  floors: InternalFloor[];
  rooms: InternalRoom[];
  passages: RoomPassage[];
  activeFloorId?: string;
  activeRoomId?: string;
  activeWallId?: string;
}

export interface SyncQueueItem {
  queueKey: string;
  entityType: SyncEntityType;
  entityId: string;
  operation: SyncOperationType;
  timestampMillis: number;
  attempts: number;
  lastAttemptMillis?: number;
  lastError?: string;
  payload?: unknown;
}

export function getDistoLabel(model: DistoModel): string {
  return model === 'D5' ? 'DISTO D5' : 'DISTO Classic';
}

export interface CrosshairParams {
  xPct: number;
  yPct: number;
  scale: number;
  angleDeg: number;
}

export const DEFAULT_CROSSHAIR_PARAMS: CrosshairParams = {
  xPct: 50,
  yPct: 50,
  scale: 1.2,
  angleDeg: 0,
};

export const DEFAULT_PLAN_CROSSHAIR_PARAMS: CrosshairParams = {
  xPct: 50,
  yPct: 50,
  scale: 0.75,
  angleDeg: 0,
};

export interface SurveyProject {
  id: string;
  projectTitle: string;
  surveyDateTime: string;
  startCoordinates: string;
  distoModel: DistoModel;
  surveyMode: SurveyMode;
  hasChosenMode?: boolean;
  internalData?: InternalSurveyData;
  plan1ImgPath: string | null;
  plan2ImgPath: string | null;
  status: ProjectStatus;
  createdAtMillis: number;
  updatedAtMillis: number;
  syncStatus?: SyncStatus;
  syncedAtMillis?: number;
  lastSyncError?: string;
}

export interface SurveyPoint {
  id: number;
  projectId: string;
  timestampMillis: number;
  distoModel: DistoModel;
  measure: string;
  screenImgPath: string | null;
  fromPoint: string;
  toPoint: string;
  notes: string;
  planIndex: PlanIndex;
  planParams: CrosshairParams | null;
  planFromParams?: CrosshairParams | null;
  refDaImgPath: string | null;
  refDaRawPath: string | null;
  refDaParams: CrosshairParams;
  refAImgPath: string | null;
  refARawPath: string | null;
  refAParams: CrosshairParams;
  syncStatus?: SyncStatus;
  syncedAtMillis?: number;
  lastSyncError?: string;
}

export interface SurveySettings {
  isDarkTheme: boolean;
  activeProjectId?: string;
  projectTitle: string;
  surveyDateTime: string;
  startCoordinates: string;
  distoModel: DistoModel;
}

export function formatLocalDateTimeInput(date: Date = new Date()): string {
  const pad = (n: number) => String(n).padStart(2, '0');
  return `${date.getFullYear()}-${pad(date.getMonth() + 1)}-${pad(date.getDate())}T${pad(date.getHours())}:${pad(date.getMinutes())}`;
}

export type VoiceField = 'FROM_POINT' | 'TO_POINT' | 'NOTES';

export interface CrosshairEditTarget {
  isDa: boolean;
  rawPath: string;
  initialParams: CrosshairParams;
  existingPointId?: number;
}

export interface PlanExistingMarker {
  code: string;
  label: string;
  params: CrosshairParams;
  pointNames?: string[];
}

export interface PlanEditTarget {
  planIndex: PlanIndex;
  planImgPath: string;
  labelText: string;
  fromLabelText?: string;
  measureText?: string;
  initialParams: CrosshairParams | null;
  initialFromParams?: CrosshairParams | null;
  existingMarkers: PlanExistingMarker[];
  existingPointId?: number;
}

export interface SurveyDraftState {
  measure: string;
  screenImgPath: string | null;
  fromPoint: string;
  toPoint: string;
  notes: string;
  planIndex: PlanIndex;
  planParams: CrosshairParams | null;
  planFromParams?: CrosshairParams | null;
  refDaImgPath: string | null;
  refDaRawPath: string | null;
  refDaParams: CrosshairParams;
  refAImgPath: string | null;
  refARawPath: string | null;
  refAParams: CrosshairParams;
}

export const INITIAL_DRAFT_STATE: SurveyDraftState = {
  measure: '',
  screenImgPath: null,
  fromPoint: '',
  toPoint: '',
  notes: '',
  planIndex: 1,
  planParams: null,
  planFromParams: null,
  refDaImgPath: null,
  refDaRawPath: null,
  refDaParams: { ...DEFAULT_CROSSHAIR_PARAMS },
  refAImgPath: null,
  refARawPath: null,
  refAParams: { ...DEFAULT_CROSSHAIR_PARAMS },
};

export type CameraCaptureMode =
  | 'SCREEN_OCR'
  | 'REF_DA_CROSSHAIR'
  | 'REF_A_CROSSHAIR'
  | 'PLAN_1'
  | 'PLAN_2'
  | 'OPENING_PHOTO';

export type ExportFormat = 'XLSX' | 'CSV' | 'JSON' | 'PYTHON' | 'ZIP';
