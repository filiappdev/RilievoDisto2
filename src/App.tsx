import { ChangeEvent, useCallback, useEffect, useMemo, useRef, useState } from 'react';
import { onAuthStateChanged, User } from 'firebase/auth';
import { Camera, Layers, Settings, Table2 } from 'lucide-react';
import { AccountSettingsView } from './components/AccountSettingsView';
import { CameraCaptureModal } from './components/CameraCaptureModal';
import { CapturePane } from './components/CapturePane';
import { CrosshairEditorModal } from './components/CrosshairEditorModal';
import { FloorPlanAssemblyPane } from './components/FloorPlanAssemblyPane';
import { InternalSurveyCapturePane } from './components/InternalSurveyCapturePane';
import { InternalTableAndExportPane } from './components/InternalTableAndExportPane';
import { PhotoPreviewModal } from './components/PhotoPreviewModal';
import { PlanPointModal } from './components/PlanPointModal';
import { ProjectsBottomBar } from './components/ProjectsBottomBar';
import { ProjectsManagerModal } from './components/ProjectsManagerModal';
import {
  SurveyHeader,
  SurveyToolbar,
  HeaderUserProfile,
} from './components/SurveyHeader';
import { SurveyModeModal } from './components/SurveyModeModal';
import { TableAndExportPane } from './components/TableAndExportPane';
import {
  auth,
  CloudInternalRoomRecord,
  getGoogleAuthErrorMessage,
  loadCloudInternalRooms,
  loadCloudProjects,
  loadCloudSettings,
  loadCloudSurveyPoints,
  saveCloudSettings,
  saveCloudSurveyPoint,
  saveOrUpdateCloudInternalRoom,
  saveOrUpdateCloudProject,
  signInWithGoogle,
  signOutFirebase,
} from './firebase';
import { useOnlineStatus } from './hooks/useOnlineStatus';
import { usePWAInstall } from './hooks/usePWAInstall';
import { renderBurnedCrosshairDataUrl } from './services/crosshairRenderer';
import { extractDistoMeasure, warmUpOcrWorker } from './services/distoOcrProcessor';
import { exportSurveyFile } from './services/exportManager';
import { normalizeImageFileToJpeg } from './services/imageUtils';
import {
  createDefaultInternalData,
  parseNumericMeasureM,
} from './services/internalGeometry';
import {
  bootstrapWorkspaceStorage,
  clearProjectSurveyPoints,
  createNewProjectObject,
  deleteProject,
  deleteSurveyPoint,
  getAllProjects,
  getAllSurveyPoints,
  getAllSyncQueueItems,
  insertSurveyPoint,
  loadPhotoSource,
  loadSurveySettings,
  saveActiveProjectId,
  savePhotoSource,
  saveProject,
  saveSurveySettings,
  updateSurveyPoint,
} from './services/storage';
import {
  flushSyncQueue,
  queueInternalRoomDelete,
  queueInternalRoomUpsert,
  queuePointDelete,
  queuePointUpsert,
  queueProjectDelete,
  queueProjectUpsert,
  queueSettingsUpsert,
} from './services/syncQueueManager';
import { VoiceDictationController } from './services/voiceDictation';
import {
  CameraCaptureMode,
  CrosshairEditTarget,
  CrosshairParams,
  DEFAULT_CROSSHAIR_PARAMS,
  DistoModel,
  ExportFormat,
  formatLocalDateTimeInput,
  INITIAL_DRAFT_STATE,
  InternalRoom,
  InternalSurveyData,
  PhotoSource,
  PlanEditTarget,
  PlanIndex,
  SurveyDraftState,
  SurveyMode,
  SurveyPoint,
  SurveyProject,
  SurveySettings,
  SyncQueueItem,
  VoiceField,
} from './types/survey';

type GalleryTarget =
  | 'SCREEN'
  | 'REF_DA'
  | 'REF_A'
  | 'PLAN_1'
  | 'PLAN_2'
  | 'OPENING_PHOTO';

interface PhotoPreviewState {
  path: string;
  title: string;
}

export function App() {
  const [projects, setProjects] = useState<SurveyProject[]>(() => [
    createNewProjectObject({ id: 'proj_initial' }),
  ]);
  const [activeProjectId, setActiveProjectId] = useState<string>('proj_initial');
  const [allPoints, setAllPoints] = useState<SurveyPoint[]>([]);
  const [settings, setSettings] = useState<SurveySettings>(() => loadSurveySettings());
  const [photoSource, setPhotoSourceState] = useState<PhotoSource>(() =>
    loadPhotoSource(),
  );
  const [authUser, setAuthUser] = useState<User | null>(null);
  const [authReady, setAuthReady] = useState(false);
  const [isAuthBusy, setIsAuthBusy] = useState(false);
  const [draft, setDraft] = useState<SurveyDraftState>(INITIAL_DRAFT_STATE);
  const [isOcrRunning, setIsOcrRunning] = useState(false);
  const [isExporting, setIsExporting] = useState(false);
  const [listeningField, setListeningField] = useState<VoiceField | null>(null);
  const [isLocating, setIsLocating] = useState(false);
  const [selectedTab, setSelectedTab] = useState<0 | 1 | 2 | 3>(0);
  const [isSettingsOpen, setIsSettingsOpen] = useState(false);
  const [isProjectsModalOpen, setIsProjectsModalOpen] = useState(false);
  const [showModeModal, setShowModeModal] = useState(false);
  const [activeCameraMode, setActiveCameraMode] = useState<CameraCaptureMode | null>(null);
  const [crosshairTarget, setCrosshairTarget] = useState<CrosshairEditTarget | null>(null);
  const [planEditTarget, setPlanEditTarget] = useState<PlanEditTarget | null>(null);
  const [previewPhoto, setPreviewPhoto] = useState<PhotoPreviewState | null>(null);
  const [toastMessage, setToastMessage] = useState<string | null>(null);
  const [syncQueue, setSyncQueue] = useState<SyncQueueItem[]>([]);
  const [isSyncing, setIsSyncing] = useState(false);
  const [lastSyncedAtMillis, setLastSyncedAtMillis] = useState<number | null>(null);

  const isOnline = useOnlineStatus();
  const {
    canPromptInstall,
    isInstalled: isPwaInstalled,
    isIosSafari,
    promptInstall,
  } = usePWAInstall();

  const fileInputRef = useRef<HTMLInputElement | null>(null);
  const pendingGalleryTargetRef = useRef<GalleryTarget>('SCREEN');
  const pendingInternalOcrCbRef = useRef<
    ((measure: string, imgPath: string | null) => void) | null
  >(null);
  const pendingOpeningPhotoCbRef = useRef<{
    label: string;
    cb: (imgPath: string) => void;
  } | null>(null);
  const voiceControllerRef = useRef<VoiceDictationController | null>(null);
  const toastTimerRef = useRef<number | null>(null);
  const cloudSettingsTimerRef = useRef<number | null>(null);
  const cloudProjectTimerRef = useRef<number | null>(null);
  const storageBootstrappedRef = useRef(false);
  const syncInFlightRef = useRef(false);
  const prevOnlineRef = useRef(isOnline);

  const activeProject = useMemo(
    () => projects.find((p) => p.id === activeProjectId) ?? projects[0],
    [projects, activeProjectId],
  );

  const points = useMemo(
    () => allPoints.filter((pt) => pt.projectId === activeProject.id),
    [allPoints, activeProject.id],
  );

  const pointCountsByProject = useMemo(() => {
    const counts: Record<string, number> = {};
    allPoints.forEach((pt) => {
      counts[pt.projectId] = (counts[pt.projectId] ?? 0) + 1;
    });
    return counts;
  }, [allPoints]);

  const notifyMessage = useCallback((message: string) => {
    setToastMessage(message);
    if (toastTimerRef.current !== null) {
      window.clearTimeout(toastTimerRef.current);
    }
    toastTimerRef.current = window.setTimeout(() => {
      setToastMessage(null);
      toastTimerRef.current = null;
    }, 3600);
  }, []);

  const syncPendingQueueNow = useCallback(
    async (uidOverride?: string, showToast = false) => {
      const uid = uidOverride ?? authUser?.uid;
      if (!uid || !navigator.onLine || syncInFlightRef.current) return;
      syncInFlightRef.current = true;
      setIsSyncing(true);
      try {
        const res = await flushSyncQueue(uid);
        setSyncQueue(res.remainingQueue);
        if (res.updatedProjects.length > 0) {
          setProjects(res.updatedProjects);
        }
        if (res.updatedPoints.length > 0 || res.syncedCount > 0) {
          setAllPoints(res.updatedPoints);
        }
        if (res.syncedCount > 0 && res.failedCount === 0) {
          setLastSyncedAtMillis(Date.now());
          if (showToast) {
            notifyMessage(
              `Sincronizzazione completata (${res.syncedCount} ${res.syncedCount === 1 ? 'operazione' : 'operazioni'}).`,
            );
          }
        } else if (showToast && res.failedCount > 0) {
          notifyMessage(
            `${res.failedCount} modifiche restano in coda locale per il prossimo invio.`,
          );
        } else if (showToast && res.syncedCount === 0 && res.remainingQueue.length === 0) {
          setLastSyncedAtMillis(Date.now());
          notifyMessage('Tutti i dati sono già sincronizzati.');
        }
      } finally {
        syncInFlightRef.current = false;
        setIsSyncing(false);
      }
    },
    [authUser?.uid, notifyMessage],
  );

  const updateActiveProject = useCallback(
    (updater: (prev: SurveyProject) => SurveyProject, syncCloud = true) => {
      let updatedSnapshot: SurveyProject | null = null;
      const isSignedIn = Boolean(authReady && authUser);
      setProjects((prevList) =>
        prevList.map((proj) => {
          if (proj.id !== activeProject.id) return proj;
          updatedSnapshot = {
            ...updater(proj),
            updatedAtMillis: Date.now(),
            syncStatus: isSignedIn ? 'PENDING' : 'LOCAL_ONLY',
          };
          return updatedSnapshot;
        }),
      );

      if (updatedSnapshot) {
        const toSave: SurveyProject = updatedSnapshot;
        void saveProject(toSave);

        if (syncCloud && authReady && authUser) {
          const uid = authUser.uid;
          void queueProjectUpsert(toSave.id).then(setSyncQueue);
          if (cloudProjectTimerRef.current !== null) {
            window.clearTimeout(cloudProjectTimerRef.current);
          }
          if (navigator.onLine) {
            cloudProjectTimerRef.current = window.setTimeout(() => {
              void syncPendingQueueNow(uid, false);
            }, 900);
          }
        }
      }
    },
    [activeProject.id, authReady, authUser, syncPendingQueueNow],
  );

  const captureStartCoordinates = useCallback(
    (quiet: boolean, targetProjectId?: string) => {
      if (typeof navigator === 'undefined' || !('geolocation' in navigator)) {
        if (!quiet) {
          notifyMessage('Geolocalizzazione non supportata da questo browser.');
        }
        return;
      }

      setIsLocating(true);
      navigator.geolocation.getCurrentPosition(
        (pos) => {
          const formatted = `${pos.coords.latitude.toFixed(6)}, ${pos.coords.longitude.toFixed(6)}`;
          const projIdToUpdate = targetProjectId ?? activeProject.id;
          setProjects((prev) =>
            prev.map((p) => {
              if (p.id !== projIdToUpdate) return p;
              const nextProj = {
                ...p,
                startCoordinates: formatted,
                updatedAtMillis: Date.now(),
              };
              void saveProject(nextProj);
              return nextProj;
            }),
          );
          setSettings((prev) => ({ ...prev, startCoordinates: formatted }));
          setIsLocating(false);
          if (!quiet) {
            const acc = Number.isFinite(pos.coords.accuracy)
              ? ` (±${Math.round(pos.coords.accuracy)} m)`
              : '';
            notifyMessage(`Coordinate acquisite: ${formatted}${acc}`);
          }
        },
        (err) => {
          setIsLocating(false);
          if (quiet) return;
          switch (err.code) {
            case err.PERMISSION_DENIED:
              notifyMessage(
                'Permesso posizione negato: abilita il GPS o inserisci a mano.',
              );
              break;
            case err.POSITION_UNAVAILABLE:
              notifyMessage('Posizione GPS non disponibile al momento.');
              break;
            case err.TIMEOUT:
              notifyMessage('Timeout GPS: riprova all’aperto o inserisci a mano.');
              break;
            default:
              notifyMessage('Impossibile rilevare le coordinate GPS.');
          }
        },
        {
          enableHighAccuracy: true,
          timeout: 10000,
          maximumAge: 60000,
        },
      );
    },
    [activeProject.id, notifyMessage],
  );

  useEffect(() => {
    let active = true;
    voiceControllerRef.current = new VoiceDictationController();

    Promise.all([bootstrapWorkspaceStorage(), getAllSyncQueueItems()]).then(
      ([
        { projects: loadedProjects, activeProject: loadedActive, allPoints: loadedPoints },
        loadedQueue,
      ]) => {
        if (!active) return;
        storageBootstrappedRef.current = true;
        setProjects(loadedProjects);
        setActiveProjectId(loadedActive.id);
        setAllPoints(loadedPoints);
        setSyncQueue(loadedQueue);
        setSettings((prev) => ({
          ...prev,
          activeProjectId: loadedActive.id,
          projectTitle: loadedActive.projectTitle,
          surveyDateTime: loadedActive.surveyDateTime,
          startCoordinates: loadedActive.startCoordinates,
          distoModel: loadedActive.distoModel,
        }));
        if (!loadedActive.startCoordinates.trim()) {
          captureStartCoordinates(true, loadedActive.id);
        }
        const activeHasPoints = loadedPoints.some(
          (pt) => pt.projectId === loadedActive.id,
        );
        const activeHasRoomsData = Boolean(
          loadedActive.internalData?.rooms.some((r) =>
            r.walls.some(
              (w) =>
                Boolean(w.totalLengthM.trim()) ||
                w.segments.some((s) => Boolean(s.lengthM.trim())),
            ),
          ),
        );
        if (
          !loadedActive.hasChosenMode &&
          !activeHasPoints &&
          !activeHasRoomsData &&
          !loadedActive.projectTitle.trim()
        ) {
          setShowModeModal(true);
        }
      },
    );

    const ocrWarmTimer = window.setTimeout(() => {
      if (navigator.onLine) {
        void warmUpOcrWorker();
      }
    }, 1800);

    let unsubAuth: (() => void) | undefined;
    if (auth) {
      unsubAuth = onAuthStateChanged(auth, (user) => {
        setAuthUser(user);
        setAuthReady(true);
      });
    } else {
      setAuthReady(true);
    }

    return () => {
      active = false;
      window.clearTimeout(ocrWarmTimer);
      unsubAuth?.();
      voiceControllerRef.current?.stopListening();
      if (toastTimerRef.current !== null) {
        window.clearTimeout(toastTimerRef.current);
      }
      if (cloudSettingsTimerRef.current !== null) {
        window.clearTimeout(cloudSettingsTimerRef.current);
      }
      if (cloudProjectTimerRef.current !== null) {
        window.clearTimeout(cloudProjectTimerRef.current);
      }
    };
  }, [captureStartCoordinates]);

  const syncFromCloud = useCallback(
    async (uid: string) => {
      if (!navigator.onLine) return;
      try {
        await syncPendingQueueNow(uid, false);
        const pendingAfterFlush = await getAllSyncQueueItems();
        const pendingDeletedProjectIds = new Set(
          pendingAfterFlush
            .filter((q) => q.entityType === 'PROJECT' && q.operation === 'DELETE')
            .map((q) => q.entityId),
        );
        const pendingDeletedPointIds = new Set(
          pendingAfterFlush
            .filter((q) => q.entityType === 'POINT' && q.operation === 'DELETE')
            .map((q) => Number(q.entityId)),
        );

        const [
          cloudSettings,
          cloudProjects,
          cloudRooms,
          cloudPoints,
          localProjects,
          localPoints,
        ] = await Promise.all([
          loadCloudSettings(uid),
          loadCloudProjects(uid),
          loadCloudInternalRooms(uid),
          loadCloudSurveyPoints(uid),
          getAllProjects(),
          getAllSurveyPoints(),
        ]);

        const cloudRoomsByProj = new Map<string, InternalRoom[]>();
        cloudRooms.forEach((rec: CloudInternalRoomRecord) => {
          const list = cloudRoomsByProj.get(rec.projectId) ?? [];
          list.push(rec.room);
          cloudRoomsByProj.set(rec.projectId, list);
        });

        // Merge projects (preserving local floor plan / internal photos and sync metadata)
        const localProjById = new Map(localProjects.map((p) => [p.id, p]));
        const visibleCloudProjects = cloudProjects.filter(
          (cp) => !pendingDeletedProjectIds.has(cp.id),
        );
        const cloudProjIds = new Set(visibleCloudProjects.map((p) => p.id));

        const nowSynced = Date.now();
        await Promise.all(
          visibleCloudProjects.map(async (cp) => {
            const lp = localProjById.get(cp.id);
            const cRooms = cloudRoomsByProj.get(cp.id) ?? [];
            const mergeInternalData = (): InternalSurveyData | undefined => {
              const lData = lp?.internalData;
              const cData = cp.internalData;
              if (!lData && !cData && cRooms.length === 0) return undefined;
              const baseData = lData ?? cData ?? createDefaultInternalData();
              const localRoomMap = new Map(
                (lData?.rooms ?? []).map((r) => [r.id, r]),
              );
              const cloudRoomMap = new Map(cRooms.map((r) => [r.id, r]));
              const allRoomIds = new Set([
                ...localRoomMap.keys(),
                ...cloudRoomMap.keys(),
              ]);
              const mergedRooms: InternalRoom[] = [];
              allRoomIds.forEach((rid) => {
                const lr = localRoomMap.get(rid);
                const cr = cloudRoomMap.get(rid);
                if (lr && cr) {
                  if (lr.updatedAtMillis >= cr.updatedAtMillis) {
                    mergedRooms.push(lr);
                  } else {
                    mergedRooms.push({
                      ...cr,
                      walls: cr.walls.map((cw) => {
                        const lw = lr.walls.find((w) => w.id === cw.id);
                        return {
                          ...cw,
                          totalScreenImgPath: lw?.totalScreenImgPath ?? null,
                          segments: cw.segments.map((cs) => {
                            const ls = lw?.segments.find((s) => s.id === cs.id);
                            return {
                              ...cs,
                              screenImgPath: ls?.screenImgPath ?? null,
                              openingPhotoPath: ls?.openingPhotoPath ?? null,
                            };
                          }),
                        };
                      }),
                      diagonals: cr.diagonals.map((cd) => {
                        const ld = lr.diagonals.find((d) => d.id === cd.id);
                        return {
                          ...cd,
                          screenImgPath: ld?.screenImgPath ?? null,
                        };
                      }),
                    });
                  }
                } else if (lr) {
                  mergedRooms.push(lr);
                } else if (cr) {
                  mergedRooms.push(cr);
                }
              });

              const pickedSource =
                lp && lp.updatedAtMillis >= cp.updatedAtMillis ? lData : cData;
              const floors =
                pickedSource?.floors && pickedSource.floors.length > 0
                  ? pickedSource.floors
                  : baseData.floors;
              const passages = pickedSource?.passages ?? baseData.passages;
              return {
                floors,
                rooms:
                  mergedRooms.length > 0
                    ? mergedRooms
                    : createDefaultInternalData().rooms,
                passages,
                activeFloorId:
                  lData?.activeFloorId ?? cData?.activeFloorId ?? floors[0]?.id,
                activeRoomId:
                  lData?.activeRoomId ?? cData?.activeRoomId ?? mergedRooms[0]?.id,
                activeWallId:
                  lData?.activeWallId ??
                  cData?.activeWallId ??
                  mergedRooms[0]?.walls[0]?.id,
              };
            };

            if (lp) {
              const mergedInternal = mergeInternalData();
              const chosen: SurveyProject =
                lp.updatedAtMillis >= cp.updatedAtMillis
                  ? {
                      ...lp,
                      internalData: mergedInternal,
                      syncStatus: 'SYNCED',
                      syncedAtMillis: nowSynced,
                    }
                  : {
                      ...cp,
                      plan1ImgPath: lp.plan1ImgPath,
                      plan2ImgPath: lp.plan2ImgPath,
                      internalData: mergedInternal,
                      syncStatus: 'SYNCED',
                      syncedAtMillis: nowSynced,
                    };
              await saveProject(chosen);
              return chosen;
            }
            const fetched: SurveyProject = {
              ...cp,
              internalData: mergeInternalData(),
              syncStatus: 'SYNCED',
              syncedAtMillis: nowSynced,
            };
            await saveProject(fetched);
            return fetched;
          }),
        );

        const localOnlyProjects = localProjects.filter((lp) => !cloudProjIds.has(lp.id));
        if (localOnlyProjects.length > 0) {
          await Promise.all(
            localOnlyProjects.map(async (lp) => {
              try {
                await saveOrUpdateCloudProject(uid, lp);
                if (lp.internalData?.rooms.length) {
                  await Promise.all(
                    lp.internalData.rooms.map((r) =>
                      saveOrUpdateCloudInternalRoom(uid, lp.id, r),
                    ),
                  );
                }
                await saveProject({
                  ...lp,
                  syncStatus: 'SYNCED',
                  syncedAtMillis: Date.now(),
                });
              } catch {
                await queueProjectUpsert(lp.id);
              }
            }),
          );
        }

        const freshProjects = await getAllProjects();
        setProjects(freshProjects);

        // Merge points
        const localById = new Map(localPoints.map((p) => [p.id, p]));
        const visibleCloudPoints = cloudPoints.filter(
          (cp) =>
            !pendingDeletedPointIds.has(cp.id) &&
            !pendingDeletedProjectIds.has(cp.projectId),
        );
        const cloudIds = new Set(visibleCloudPoints.map((cp) => cp.id));

        await Promise.all(
          visibleCloudPoints.map(async (cp) => {
            const local = localById.get(cp.id);
            if (local) {
              const updatedLocal: SurveyPoint = {
                ...cp,
                screenImgPath: local.screenImgPath,
                refDaImgPath: local.refDaImgPath,
                refDaRawPath: local.refDaRawPath,
                refAImgPath: local.refAImgPath,
                refARawPath: local.refARawPath,
                syncStatus: 'SYNCED',
                syncedAtMillis: nowSynced,
              };
              await updateSurveyPoint(updatedLocal);
              return updatedLocal;
            }
            const fetchedPt: SurveyPoint = {
              ...cp,
              syncStatus: 'SYNCED',
              syncedAtMillis: nowSynced,
            };
            await updateSurveyPoint(fetchedPt);
            return fetchedPt;
          }),
        );

        const localOnlyPoints = localPoints.filter((lp) => !cloudIds.has(lp.id));
        if (localOnlyPoints.length > 0) {
          await Promise.all(
            localOnlyPoints.map(async (lp) => {
              try {
                await saveCloudSurveyPoint(uid, lp);
                await updateSurveyPoint({
                  ...lp,
                  syncStatus: 'SYNCED',
                  syncedAtMillis: Date.now(),
                });
              } catch {
                await queuePointUpsert(lp.id);
              }
            }),
          );
        }

        const freshPoints = await getAllSurveyPoints();
        setAllPoints(freshPoints);
        setSyncQueue(await getAllSyncQueueItems());
        setLastSyncedAtMillis(Date.now());

        if (cloudSettings) {
          setSettings((prev) => ({
            ...prev,
            isDarkTheme: cloudSettings.isDarkTheme,
          }));
        } else {
          await saveCloudSettings(uid, loadSurveySettings());
        }
      } catch (err) {
        console.error('Cloud sync deferred offline:', err);
      }
    },
    [syncPendingQueueNow],
  );

  useEffect(() => {
    if (!authReady || !authUser) return;
    if (!isOnline) return;
    void syncFromCloud(authUser.uid);
  }, [authReady, authUser, isOnline, syncFromCloud]);

  useEffect(() => {
    const wasOnline = prevOnlineRef.current;
    prevOnlineRef.current = isOnline;
    if (!wasOnline && isOnline) {
      void warmUpOcrWorker();
      if (authReady && authUser) {
        void syncPendingQueueNow(authUser.uid, syncQueue.length > 0);
      } else {
        notifyMessage('Connessione ripristinata.');
      }
    } else if (wasOnline && !isOnline) {
      notifyMessage('Sei offline: tutti i rilievi restano salvati in locale.');
    }
  }, [authReady, authUser, isOnline, notifyMessage, syncPendingQueueNow, syncQueue.length]);

  useEffect(() => {
    saveSurveySettings(settings);
    if (settings.isDarkTheme) {
      document.documentElement.classList.add('dark');
    } else {
      document.documentElement.classList.remove('dark');
    }

    if (authReady && authUser && storageBootstrappedRef.current) {
      const uid = authUser.uid;
      void queueSettingsUpsert().then(setSyncQueue);
      if (cloudSettingsTimerRef.current !== null) {
        window.clearTimeout(cloudSettingsTimerRef.current);
      }
      if (navigator.onLine) {
        cloudSettingsTimerRef.current = window.setTimeout(() => {
          void syncPendingQueueNow(uid, false);
        }, 1200);
      }
    }
  }, [settings, authReady, authUser, syncPendingQueueNow]);

  const handleSignIn = async () => {
    if (isAuthBusy) return;
    setIsAuthBusy(true);
    try {
      const user = await signInWithGoogle();
      notifyMessage(`Connesso come ${user.email ?? user.displayName ?? 'utente Google'}`);
    } catch (error) {
      notifyMessage(getGoogleAuthErrorMessage(error));
    } finally {
      setIsAuthBusy(false);
    }
  };

  const handleSignOut = async () => {
    try {
      await signOutFirebase();
      notifyMessage('Disconnesso dal cloud.');
    } catch {
      notifyMessage('Errore durante la disconnessione.');
    }
  };

  const setProjectTitle = (projectTitle: string) => {
    setSettings((prev) => ({ ...prev, projectTitle }));
    updateActiveProject((p) => ({ ...p, projectTitle }));
  };

  const setSurveyDateTime = (surveyDateTime: string) => {
    setSettings((prev) => ({ ...prev, surveyDateTime }));
    updateActiveProject((p) => ({ ...p, surveyDateTime }));
  };

  const refreshSurveyDateTime = () => {
    const now = formatLocalDateTimeInput();
    setSurveyDateTime(now);
    notifyMessage('Data e ora rilievo aggiornate.');
  };

  const setStartCoordinates = (startCoordinates: string) => {
    setSettings((prev) => ({ ...prev, startCoordinates }));
    updateActiveProject((p) => ({ ...p, startCoordinates }));
  };

  const setDistoModel = (distoModel: DistoModel) => {
    setSettings((prev) => ({ ...prev, distoModel }));
    updateActiveProject((p) => ({ ...p, distoModel }));
  };

  const handleSurveyModeChanged = (mode: SurveyMode) => {
    let seededRoomIds: string[] = [];
    updateActiveProject((p) => {
      const nextInternal =
        mode === 'INTERNO_PLANIMETRICO'
          ? p.internalData ?? createDefaultInternalData()
          : p.internalData;
      if (mode === 'INTERNO_PLANIMETRICO' && !p.internalData && nextInternal) {
        seededRoomIds = nextInternal.rooms.map((r) => r.id);
      }
      return {
        ...p,
        surveyMode: mode,
        hasChosenMode: true,
        internalData: nextInternal,
      };
    });
    if (authReady && authUser && seededRoomIds.length > 0) {
      seededRoomIds.forEach((rid) => {
        void queueInternalRoomUpsert(activeProject.id, rid).then(setSyncQueue);
      });
    }
    notifyMessage(
      mode === 'INTERNO_PLANIMETRICO'
        ? 'Modalità Rilievo Interno / Planimetrico attivata.'
        : 'Modalità Rilievo Esterno / Puntuale attivata.',
    );
  };

  const handleUpdateInternalData = useCallback(
    (updater: (prev: InternalSurveyData) => InternalSurveyData) => {
      const prevData =
        activeProject.internalData ?? createDefaultInternalData();
      const nextData = updater(prevData);
      updateActiveProject((p) => ({
        ...p,
        surveyMode: 'INTERNO_PLANIMETRICO',
        hasChosenMode: true,
        internalData: nextData,
      }));

      if (authReady && authUser) {
        const prevById = new Map(prevData.rooms.map((r) => [r.id, r]));
        const nextById = new Map(nextData.rooms.map((r) => [r.id, r]));
        nextData.rooms.forEach((r) => {
          const old = prevById.get(r.id);
          if (!old || old.updatedAtMillis !== r.updatedAtMillis) {
            void queueInternalRoomUpsert(activeProject.id, r.id).then(setSyncQueue);
          }
        });
        prevData.rooms.forEach((r) => {
          if (!nextById.has(r.id)) {
            void queueInternalRoomDelete(r.id).then(setSyncQueue);
          }
        });
      }
    },
    [activeProject.id, activeProject.internalData, authReady, authUser, updateActiveProject],
  );

  const handleClearInternalData = () => {
    const oldRoomIds = activeProject.internalData?.rooms.map((r) => r.id) ?? [];
    const freshData = createDefaultInternalData();
    updateActiveProject((p) => ({
      ...p,
      internalData: freshData,
    }));
    if (authReady && authUser) {
      oldRoomIds.forEach((rid) => {
        void queueInternalRoomDelete(rid).then(setSyncQueue);
      });
      freshData.rooms.forEach((r) => {
        void queueInternalRoomUpsert(activeProject.id, r.id).then(setSyncQueue);
      });
    }
    notifyMessage('Vani interni reimpostati.');
  };

  const setPhotoSource = (source: PhotoSource) => {
    setPhotoSourceState(source);
    savePhotoSource(source);
  };

  const toggleDarkTheme = () => {
    setSettings((prev) => ({ ...prev, isDarkTheme: !prev.isDarkTheme }));
  };

  const handleSelectProject = (projectId: string, unlockIfClosed = false) => {
    const target = projects.find((p) => p.id === projectId);
    if (!target) return;

    let finalProj = target;
    if (unlockIfClosed && target.status === 'CLOSED') {
      finalProj = {
        ...target,
        status: 'ACTIVE',
        updatedAtMillis: Date.now(),
        syncStatus: authUser ? 'PENDING' : 'LOCAL_ONLY',
      };
      setProjects((prev) => prev.map((p) => (p.id === projectId ? finalProj : p)));
      void saveProject(finalProj);
      if (authUser) {
        const uid = authUser.uid;
        void queueProjectUpsert(finalProj.id).then((q) => {
          setSyncQueue(q);
          if (navigator.onLine) void syncPendingQueueNow(uid, false);
        });
      }
    }

    setActiveProjectId(finalProj.id);
    saveActiveProjectId(finalProj.id);
    setSettings((prev) => ({
      ...prev,
      activeProjectId: finalProj.id,
      projectTitle: finalProj.projectTitle,
      surveyDateTime: finalProj.surveyDateTime,
      startCoordinates: finalProj.startCoordinates,
      distoModel: finalProj.distoModel,
    }));
    setDraft({
      ...INITIAL_DRAFT_STATE,
      refDaParams: { ...DEFAULT_CROSSHAIR_PARAMS },
      refAParams: { ...DEFAULT_CROSSHAIR_PARAMS },
    });
    notifyMessage(
      finalProj.status === 'CLOSED'
        ? `Aperto progetto "${finalProj.projectTitle.trim() || 'Senza nome'}" (sola lettura)`
        : `Progetto attivo: "${finalProj.projectTitle.trim() || 'Senza nome'}"`,
    );
  };

  const handleFinishProject = () => {
    if (activeProject.status === 'CLOSED') return;
    const closedProj: SurveyProject = {
      ...activeProject,
      status: 'CLOSED',
      updatedAtMillis: Date.now(),
      syncStatus: authUser ? 'PENDING' : 'LOCAL_ONLY',
    };
    setProjects((prev) => prev.map((p) => (p.id === closedProj.id ? closedProj : p)));
    void saveProject(closedProj);
    if (authUser) {
      const uid = authUser.uid;
      void queueProjectUpsert(closedProj.id).then((q) => {
        setSyncQueue(q);
        if (navigator.onLine) void syncPendingQueueNow(uid, false);
      });
    }
    notifyMessage(
      'Progetto chiuso e salvato in memoria. Puoi riaprirlo o avviare un nuovo progetto.',
    );
  };

  const handleCreateNewProject = () => {
    const newProj = createNewProjectObject({
      distoModel: settings.distoModel,
      surveyDateTime: formatLocalDateTimeInput(),
      startCoordinates: '',
      hasChosenMode: false,
      syncStatus: authUser ? 'PENDING' : 'LOCAL_ONLY',
    });
    setProjects((prev) => [newProj, ...prev]);
    setActiveProjectId(newProj.id);
    saveActiveProjectId(newProj.id);
    setSettings((prev) => ({
      ...prev,
      activeProjectId: newProj.id,
      projectTitle: '',
      surveyDateTime: newProj.surveyDateTime,
      startCoordinates: '',
    }));
    setDraft({
      ...INITIAL_DRAFT_STATE,
      refDaParams: { ...DEFAULT_CROSSHAIR_PARAMS },
      refAParams: { ...DEFAULT_CROSSHAIR_PARAMS },
    });
    void saveProject(newProj);
    if (authUser) {
      const uid = authUser.uid;
      void queueProjectUpsert(newProj.id).then((q) => {
        setSyncQueue(q);
        if (navigator.onLine) void syncPendingQueueNow(uid, false);
      });
    }
    captureStartCoordinates(true, newProj.id);
    setShowModeModal(true);
    notifyMessage('Nuova commessa creata: scegli il tipo di rilievo.');
  };

  const handleDeleteProjectById = async (projectIdToDelete: string) => {
    const ptsToDelete = allPoints
      .filter((pt) => pt.projectId === projectIdToDelete)
      .map((pt) => pt.id);
    const roomsToDelete =
      projects
        .find((p) => p.id === projectIdToDelete)
        ?.internalData?.rooms.map((r) => r.id) ?? [];

    await deleteProject(projectIdToDelete);
    if (authUser) {
      const uid = authUser.uid;
      const q = await queueProjectDelete(
        projectIdToDelete,
        ptsToDelete,
        roomsToDelete,
      );
      setSyncQueue(q);
      if (navigator.onLine) {
        void syncPendingQueueNow(uid, false);
      }
    }

    const remainingProjects = projects.filter((p) => p.id !== projectIdToDelete);
    setAllPoints((prev) => prev.filter((pt) => pt.projectId !== projectIdToDelete));

    if (remainingProjects.length === 0) {
      const replacement = createNewProjectObject({
        distoModel: settings.distoModel,
        surveyDateTime: formatLocalDateTimeInput(),
        syncStatus: authUser ? 'PENDING' : 'LOCAL_ONLY',
      });
      await saveProject(replacement);
      if (authUser) {
        const uid = authUser.uid;
        const q = await queueProjectUpsert(replacement.id);
        setSyncQueue(q);
        if (navigator.onLine) {
          void syncPendingQueueNow(uid, false);
        }
      }
      setProjects([replacement]);
      setActiveProjectId(replacement.id);
      saveActiveProjectId(replacement.id);
      setSettings((prev) => ({
        ...prev,
        activeProjectId: replacement.id,
        projectTitle: '',
        surveyDateTime: replacement.surveyDateTime,
        startCoordinates: '',
      }));
      captureStartCoordinates(true, replacement.id);
    } else {
      setProjects(remainingProjects);
      if (projectIdToDelete === activeProject.id) {
        const nextActive = remainingProjects[0];
        setActiveProjectId(nextActive.id);
        saveActiveProjectId(nextActive.id);
        setSettings((prev) => ({
          ...prev,
          activeProjectId: nextActive.id,
          projectTitle: nextActive.projectTitle,
          surveyDateTime: nextActive.surveyDateTime,
          startCoordinates: nextActive.startCoordinates,
          distoModel: nextActive.distoModel,
        }));
      }
    }

    setDraft({
      ...INITIAL_DRAFT_STATE,
      refDaParams: { ...DEFAULT_CROSSHAIR_PARAMS },
      refAParams: { ...DEFAULT_CROSSHAIR_PARAMS },
    });
    notifyMessage('Progetto eliminato.');
  };

  const runOcrOnDataUrl = async (dataUrl: string, model: DistoModel) => {
    const internalCb = pendingInternalOcrCbRef.current;
    pendingInternalOcrCbRef.current = null;
    setIsOcrRunning(true);
    try {
      const detected = await extractDistoMeasure(dataUrl, model);
      if (internalCb) {
        internalCb(detected?.trim() ?? '', dataUrl);
        notifyMessage(
          detected && detected.trim().length > 0
            ? `Misura rilevata: ${detected} m`
            : 'Numero non rilevato chiaramente: inseriscilo a mano.',
        );
        return;
      }
      if (detected && detected.trim().length > 0) {
        setDraft((prev) => ({ ...prev, measure: detected }));
        notifyMessage(`Misura rilevata: ${detected} m`);
      } else {
        notifyMessage('Numero non rilevato chiaramente: inseriscilo a mano.');
      }
    } catch {
      if (internalCb) {
        internalCb('', dataUrl);
      }
      notifyMessage('OCR non riuscito: inserisci la misura manualmente.');
    } finally {
      setIsOcrRunning(false);
    }
  };

  const handleScreenPhotoReady = async (dataUrl: string) => {
    if (!pendingInternalOcrCbRef.current) {
      setDraft((prev) => ({ ...prev, screenImgPath: dataUrl }));
    }
    await runOcrOnDataUrl(dataUrl, settings.distoModel);
  };

  const handleRequestInternalDistoOcr = (
    callback: (measure: string, imgPath: string | null) => void,
  ) => {
    pendingInternalOcrCbRef.current = callback;
    setActiveCameraMode('SCREEN_OCR');
  };

  const handleRequestOpeningPhoto = (
    label: string,
    callback: (imgPath: string) => void,
  ) => {
    pendingOpeningPhotoCbRef.current = { label, cb: callback };
    if (photoSource === 'GALLERY') {
      launchGallery('OPENING_PHOTO');
    } else {
      setActiveCameraMode('OPENING_PHOTO');
    }
  };

  const handleReferencePhotoReady = (
    isDa: boolean,
    rawDataUrl: string,
    initialParams: CrosshairParams = { ...DEFAULT_CROSSHAIR_PARAMS },
  ) => {
    setCrosshairTarget({
      isDa,
      rawPath: rawDataUrl,
      initialParams,
    });
  };

  const handlePlanPhotoReady = (planNum: 1 | 2, dataUrl: string) => {
    updateActiveProject((proj) =>
      planNum === 1
        ? { ...proj, plan1ImgPath: dataUrl }
        : { ...proj, plan2ImgPath: dataUrl },
    );
    notifyMessage(`Planimetria ${planNum} caricata!`);
  };

  const launchGallery = (target: GalleryTarget) => {
    pendingGalleryTargetRef.current = target;
    if (fileInputRef.current) {
      fileInputRef.current.value = '';
      fileInputRef.current.click();
    }
  };

  const handleCapturePlan = (planNum: 1 | 2) => {
    if (photoSource === 'GALLERY') {
      launchGallery(planNum === 1 ? 'PLAN_1' : 'PLAN_2');
    } else {
      setActiveCameraMode(planNum === 1 ? 'PLAN_1' : 'PLAN_2');
    }
  };

  const handleRemovePlan = (planNum: 1 | 2) => {
    updateActiveProject((proj) =>
      planNum === 1
        ? { ...proj, plan1ImgPath: null }
        : { ...proj, plan2ImgPath: null },
    );
    notifyMessage(`Planimetria ${planNum} rimossa.`);
  };

  const handleGalleryFileChange = async (e: ChangeEvent<HTMLInputElement>) => {
    const file = e.target.files?.[0];
    if (!file) {
      pendingInternalOcrCbRef.current = null;
      pendingOpeningPhotoCbRef.current = null;
      return;
    }
    const target = pendingGalleryTargetRef.current;

    try {
      const maxDim =
        target === 'SCREEN'
          ? 1280
          : target === 'PLAN_1' || target === 'PLAN_2'
            ? 2048
            : 1440;
      const dataUrl = await normalizeImageFileToJpeg(file, maxDim, 0.88);
      if (target === 'SCREEN') {
        await handleScreenPhotoReady(dataUrl);
      } else if (target === 'OPENING_PHOTO') {
        const openingCb = pendingOpeningPhotoCbRef.current;
        pendingOpeningPhotoCbRef.current = null;
        if (openingCb) {
          openingCb.cb(dataUrl);
          notifyMessage('Foto serramento salvata.');
        }
      } else if (target === 'REF_DA') {
        handleReferencePhotoReady(true, dataUrl);
      } else if (target === 'REF_A') {
        handleReferencePhotoReady(false, dataUrl);
      } else if (target === 'PLAN_1') {
        handlePlanPhotoReady(1, dataUrl);
      } else if (target === 'PLAN_2') {
        handlePlanPhotoReady(2, dataUrl);
      }
    } catch {
      pendingInternalOcrCbRef.current = null;
      pendingOpeningPhotoCbRef.current = null;
      notifyMessage('Impossibile leggere la foto selezionata.');
    }
  };

  const handleToggleVoice = (field: VoiceField) => {
    const voice = voiceControllerRef.current;
    if (!voice) return;

    if (listeningField === field) {
      voice.stopListening();
      setListeningField(null);
      return;
    }

    setListeningField(field);
    voice.startListening({
      onResult: (text) => {
        const clean = text.trim();
        if (!clean) return;
        setDraft((prev) => {
          if (field === 'FROM_POINT') {
            const p = prev.fromPoint.trim();
            return { ...prev, fromPoint: p ? `${p} ${clean}` : clean };
          }
          if (field === 'TO_POINT') {
            const p = prev.toPoint.trim();
            return { ...prev, toPoint: p ? `${p} ${clean}` : clean };
          }
          const p = prev.notes.trim();
          return { ...prev, notes: p ? `${p} ${clean}` : clean };
        });
        notifyMessage(`Dettato: "${clean}"`);
      },
      onError: (err) => notifyMessage(err),
      onEnded: () => setListeningField(null),
    });
  };

  const handleCopyLastToPoint = () => {
    const lastTo = points.at(-1)?.toPoint.trim() ?? '';
    if (!lastTo) {
      notifyMessage("Nessun 'A punto' precedente disponibile.");
      return;
    }
    setDraft((prev) => ({ ...prev, fromPoint: lastTo }));
    notifyMessage(`Copiato "${lastTo}" in Misura da punto.`);
  };

  const handleRerunOcr = () => {
    if (!draft.screenImgPath) {
      notifyMessage('Scatta o scegli prima la foto dello schermo DISTO.');
      return;
    }
    void runOcrOnDataUrl(draft.screenImgPath, settings.distoModel);
  };

  const handleOpenCrosshairEditorForDraft = (isDa: boolean) => {
    const rawPath = isDa ? draft.refDaRawPath : draft.refARawPath;
    if (!rawPath) return;
    const initialParams = isDa ? draft.refDaParams : draft.refAParams;
    setCrosshairTarget({ isDa, rawPath, initialParams });
  };

  const handleConfirmCrosshair = async (params: CrosshairParams) => {
    if (!crosshairTarget) return;
    try {
      const burned = await renderBurnedCrosshairDataUrl(
        crosshairTarget.rawPath,
        params,
        0.88,
      );
      if (crosshairTarget.isDa) {
        setDraft((prev) => ({
          ...prev,
          refDaImgPath: burned,
          refDaRawPath: crosshairTarget.rawPath,
          refDaParams: params,
        }));
      } else {
        setDraft((prev) => ({
          ...prev,
          refAImgPath: burned,
          refARawPath: crosshairTarget.rawPath,
          refAParams: params,
        }));
      }
      setCrosshairTarget(null);
      notifyMessage('Foto con mirino collimato salvata!');
    } catch {
      setCrosshairTarget(null);
      notifyMessage('Errore nella generazione del mirino.');
    }
  };

  const handleRemoveDraftRefPhoto = (isDa: boolean) => {
    setDraft((prev) =>
      isDa
        ? {
            ...prev,
            refDaImgPath: null,
            refDaRawPath: null,
            refDaParams: { ...DEFAULT_CROSSHAIR_PARAMS },
          }
        : {
            ...prev,
            refAImgPath: null,
            refARawPath: null,
            refAParams: { ...DEFAULT_CROSSHAIR_PARAMS },
          },
    );
  };

  const getExistingMarkersForPlan = (planIdx: PlanIndex, excludePointId?: number) => {
    const markers: {
      code: string;
      label: string;
      params: CrosshairParams;
      pointNames: string[];
    }[] = [];

    const pushUnique = (
      code: string,
      label: string,
      params: CrosshairParams,
      nameAlias?: string,
    ) => {
      const existing = markers.find(
        (m) =>
          Math.abs(m.params.xPct - params.xPct) < 1.2 &&
          Math.abs(m.params.yPct - params.yPct) < 1.2,
      );
      if (existing) {
        if (label && !existing.pointNames.includes(label)) {
          existing.pointNames.push(label);
        }
        if (nameAlias && !existing.pointNames.includes(nameAlias)) {
          existing.pointNames.push(nameAlias);
        }
        return;
      }
      markers.push({
        code,
        label: label || code,
        params,
        pointNames: [code, label, nameAlias ?? ''].filter(Boolean),
      });
    };

    points.forEach((pt, idx) => {
      if (pt.planIndex !== planIdx || pt.id === excludePointId) return;
      const code = `P${String(idx + 1).padStart(2, '0')}`;
      if (pt.planFromParams) {
        pushUnique(code, pt.fromPoint.trim() || 'DA', pt.planFromParams, pt.fromPoint.trim());
      }
      if (pt.planParams) {
        pushUnique(code, pt.toPoint.trim() || code, pt.planParams, pt.toPoint.trim());
      }
    });

    return markers;
  };

  const handleOpenDraftPlanEditor = () => {
    const planIdx = draft.planIndex;
    const planImg =
      planIdx === 1 ? activeProject.plan1ImgPath : activeProject.plan2ImgPath;
    if (!planImg) {
      handleCapturePlan(planIdx);
      return;
    }
    setPlanEditTarget({
      planIndex: planIdx,
      planImgPath: planImg,
      labelText: draft.toPoint.trim() || `P${String(points.length + 1).padStart(2, '0')}`,
      fromLabelText: draft.fromPoint.trim() || 'DA',
      measureText: draft.measure.trim(),
      initialParams: draft.planParams,
      initialFromParams: draft.planFromParams ?? null,
      existingMarkers: getExistingMarkersForPlan(planIdx),
    });
  };

  const handleOpenSavedPointPlanEditor = (pt: SurveyPoint) => {
    const planImg =
      pt.planIndex === 1
        ? activeProject.plan1ImgPath
        : activeProject.plan2ImgPath;
    if (!planImg) {
      notifyMessage(
        `Carica prima Planimetria ${pt.planIndex} in alto per posizionare il punto.`,
      );
      return;
    }
    const idx = points.findIndex((p) => p.id === pt.id);
    const fallbackCode = `P${String(Math.max(1, idx + 1)).padStart(2, '0')}`;
    setPlanEditTarget({
      planIndex: pt.planIndex,
      planImgPath: planImg,
      labelText: pt.toPoint.trim() || fallbackCode,
      fromLabelText: pt.fromPoint.trim() || 'DA',
      measureText: pt.measure.trim(),
      initialParams: pt.planParams,
      initialFromParams: pt.planFromParams ?? null,
      existingMarkers: getExistingMarkersForPlan(pt.planIndex, pt.id),
      existingPointId: pt.id,
    });
  };

  const handleConfirmPlanMarker = async (
    toParams: CrosshairParams | null,
    fromParams: CrosshairParams | null,
  ) => {
    if (!planEditTarget) return;
    if (planEditTarget.existingPointId !== undefined) {
      const targetPt = points.find((p) => p.id === planEditTarget.existingPointId);
      if (targetPt) {
        await handleUpdatePoint({
          ...targetPt,
          planParams: toParams,
          planFromParams: fromParams,
        });
      }
    } else {
      setDraft((prev) => ({
        ...prev,
        planParams: toParams,
        planFromParams: fromParams,
      }));
      notifyMessage(`Posizione salvata su Planimetria ${planEditTarget.planIndex}.`);
    }
    setPlanEditTarget(null);
  };

  const handleRemovePlanMarkerFromModal = async () => {
    if (!planEditTarget) return;
    if (planEditTarget.existingPointId !== undefined) {
      const targetPt = points.find((p) => p.id === planEditTarget.existingPointId);
      if (targetPt) {
        await handleUpdatePoint({
          ...targetPt,
          planParams: null,
          planFromParams: null,
        });
      }
    } else {
      setDraft((prev) => ({
        ...prev,
        planParams: null,
        planFromParams: null,
      }));
    }
    setPlanEditTarget(null);
  };

  const handleAddPoint = async () => {
    if (activeProject.status === 'CLOSED') {
      notifyMessage('Progetto chiuso: riaprilo con Modifica prima di aggiungere punti.');
      return;
    }
    const measureClean = draft.measure.trim().replace(',', '.');
    const fromClean = draft.fromPoint.trim();
    const toClean = draft.toPoint.trim();
    const notesClean = draft.notes.trim();

    if (
      !measureClean &&
      !fromClean &&
      !toClean &&
      !notesClean &&
      !draft.screenImgPath &&
      !draft.refDaImgPath &&
      !draft.refAImgPath &&
      !draft.planParams &&
      !draft.planFromParams
    ) {
      notifyMessage('Compila almeno un campo o una foto prima di aggiungere.');
      return;
    }

    const newPointData: Omit<SurveyPoint, 'id'> = {
      projectId: activeProject.id,
      timestampMillis: Date.now(),
      distoModel: settings.distoModel,
      measure: measureClean,
      screenImgPath: draft.screenImgPath,
      fromPoint: fromClean,
      toPoint: toClean,
      notes: notesClean,
      planIndex: draft.planIndex,
      planParams: draft.planParams,
      planFromParams: draft.planFromParams ?? null,
      refDaImgPath: draft.refDaImgPath,
      refDaRawPath: draft.refDaRawPath,
      refDaParams: draft.refDaParams,
      refAImgPath: draft.refAImgPath,
      refARawPath: draft.refARawPath,
      refAParams: draft.refAParams,
      syncStatus: authUser ? 'PENDING' : 'LOCAL_ONLY',
    };

    const inserted = await insertSurveyPoint(newPointData);
    setAllPoints((prev) => [...prev, inserted]);
    setDraft((prev) => ({
      ...INITIAL_DRAFT_STATE,
      planIndex: prev.planIndex,
      planParams: null,
      planFromParams: null,
      refDaParams: { ...DEFAULT_CROSSHAIR_PARAMS },
      refAParams: { ...DEFAULT_CROSSHAIR_PARAMS },
    }));

    updateActiveProject((p) => p);

    if (authUser) {
      const uid = authUser.uid;
      const q = await queuePointUpsert(inserted.id);
      setSyncQueue(q);
      if (navigator.onLine) {
        void syncPendingQueueNow(uid, false);
      }
    }
    notifyMessage(
      isOnline
        ? 'Punto aggiunto alla tabella!'
        : 'Punto salvato in locale (in coda per il cloud).',
    );
  };

  const handleUpdatePoint = async (updated: SurveyPoint) => {
    const clean: SurveyPoint = {
      ...updated,
      measure: updated.measure.trim().replace(',', '.'),
      syncStatus: authUser ? 'PENDING' : 'LOCAL_ONLY',
    };
    await updateSurveyPoint(clean);
    setAllPoints((prev) => prev.map((p) => (p.id === clean.id ? clean : p)));
    if (authUser) {
      const uid = authUser.uid;
      const q = await queuePointUpsert(clean.id);
      setSyncQueue(q);
      if (navigator.onLine) {
        void syncPendingQueueNow(uid, false);
      }
    }
    notifyMessage('Punto aggiornato.');
  };

  const handleDeletePoint = async (target: SurveyPoint) => {
    await deleteSurveyPoint(target.id);
    setAllPoints((prev) => prev.filter((p) => p.id !== target.id));
    if (authUser) {
      const uid = authUser.uid;
      const q = await queuePointDelete(target.id);
      setSyncQueue(q);
      if (navigator.onLine) {
        void syncPendingQueueNow(uid, false);
      }
    }
    notifyMessage('Riga eliminata.');
  };

  const handleClearAll = async () => {
    const prevIds = points.map((p) => p.id);
    await clearProjectSurveyPoints(activeProject.id);
    setAllPoints((prev) => prev.filter((pt) => pt.projectId !== activeProject.id));
    if (authUser && prevIds.length > 0) {
      const uid = authUser.uid;
      let latestQ = syncQueue;
      for (const id of prevIds) {
        latestQ = await queuePointDelete(id);
      }
      setSyncQueue(latestQ);
      if (navigator.onLine) {
        void syncPendingQueueNow(uid, false);
      }
    }
    notifyMessage('Tabella svuotata.');
  };

  const handleExportProject = async (projectId: string, format: ExportFormat) => {
    const targetProject = projects.find((p) => p.id === projectId);
    if (!targetProject) return;
    const isInterno = targetProject.surveyMode === 'INTERNO_PLANIMETRICO';
    const projectPoints = allPoints
      .filter((pt) => pt.projectId === projectId)
      .sort((a, b) => {
        if (a.timestampMillis !== b.timestampMillis) {
          return a.timestampMillis - b.timestampMillis;
        }
        return a.id - b.id;
      });

    if (
      !isInterno &&
      projectPoints.length === 0 &&
      !targetProject.plan1ImgPath &&
      !targetProject.plan2ImgPath
    ) {
      notifyMessage('Aggiungi almeno un punto o una planimetria prima di esportare.');
      return;
    }

    if (
      isInterno &&
      (targetProject.internalData?.rooms.length ?? 0) === 0
    ) {
      notifyMessage('Aggiungi almeno un vano interno prima di esportare.');
      return;
    }

    setIsExporting(true);
    try {
      const fileName = await exportSurveyFile(
        projectPoints,
        targetProject.projectTitle,
        format,
        {
          surveyDateTime: targetProject.surveyDateTime,
          startCoordinates: targetProject.startCoordinates,
          plan1ImgPath: targetProject.plan1ImgPath,
          plan2ImgPath: targetProject.plan2ImgPath,
          surveyMode: targetProject.surveyMode,
          internalData: targetProject.internalData,
        },
      );
      const hasPlans =
        (format === 'XLSX' || format === 'CSV' || format === 'ZIP') &&
        (isInterno || Boolean(targetProject.plan1ImgPath || targetProject.plan2ImgPath));
      notifyMessage(
        `File esportato: ${fileName}${hasPlans ? ' + planimetrie' : ''}`,
      );
    } catch (err) {
      const msg = err instanceof Error ? err.message : 'sconosciuto';
      notifyMessage(`Errore esportazione: ${msg}`);
    } finally {
      setIsExporting(false);
    }
  };

  const handleExport = async (format: ExportFormat) => {
    await handleExportProject(activeProject.id, format);
  };

  useEffect(() => {
    if (!isSettingsOpen) return;
    const onKeyDown = (e: KeyboardEvent) => {
      if (e.key === 'Escape') setIsSettingsOpen(false);
    };
    window.addEventListener('keydown', onKeyDown);
    return () => window.removeEventListener('keydown', onKeyDown);
  }, [isSettingsOpen]);

  const handleOpenSettings = () => {
    if (
      typeof window !== 'undefined' &&
      window.matchMedia('(min-width: 1024px)').matches
    ) {
      setIsSettingsOpen(true);
    } else {
      setSelectedTab(2);
    }
  };

  const isInternoMode = activeProject.surveyMode === 'INTERNO_PLANIMETRICO';
  const activeInternalData = useMemo(
    () => activeProject.internalData ?? createDefaultInternalData(),
    [activeProject.internalData],
  );
  const internalMeasureCount = useMemo(
    () =>
      activeInternalData.rooms.reduce(
        (s, r) =>
          s +
          r.walls.reduce(
            (ws, w) =>
              ws +
              (parseNumericMeasureM(w.totalLengthM) !== null ? 1 : 0) +
              w.segments.filter((seg) => parseNumericMeasureM(seg.lengthM) !== null)
                .length,
            0,
          ) +
          r.diagonals.filter((d) => parseNumericMeasureM(d.lengthM) !== null).length,
        0,
      ),
    [activeInternalData],
  );
  const navBadgeCount = isInternoMode ? internalMeasureCount : points.length;

  const hasLastToPoint = (points.at(-1)?.toPoint.trim().length ?? 0) > 0;
  const headerUser: HeaderUserProfile | null = authUser
    ? {
        email: authUser.email,
        displayName: authUser.displayName,
        photoURL: authUser.photoURL,
        uid: authUser.uid,
      }
    : null;

  const isWideWorkspace = selectedTab === 3 && isInternoMode;

  return (
    <div className="min-h-screen bg-[#ECEAE6] text-[#1C1917] dark:bg-[#141210] dark:text-[#F5F5F4]">
      <input
        ref={fileInputRef}
        type="file"
        accept="image/*"
        onChange={handleGalleryFileChange}
        className="hidden"
      />

      {/* Native Android Pinned TopAppBar / Toolbar with status-bar safe area */}
      <SurveyToolbar
        projectTitle={activeProject.projectTitle}
        surveyMode={activeProject.surveyMode}
        distoModel={activeProject.distoModel}
        isDarkTheme={settings.isDarkTheme}
        user={headerUser}
        isAuthBusy={isAuthBusy}
        isOnline={isOnline}
        isSyncing={isSyncing}
        isWide={isWideWorkspace}
        onToggleTheme={toggleDarkTheme}
        onSignIn={handleSignIn}
        onSignOut={handleSignOut}
        onOpenSettings={handleOpenSettings}
      />

      {/* Unified Single-Column Handheld / Compact Layout with safe-area padding */}
      <div
        className={`mx-auto flex flex-col gap-1.5 pt-2 pb-[calc(5rem+env(safe-area-inset-bottom,0px))] pl-[max(0.5rem,env(safe-area-inset-left,0px))] pr-[max(0.5rem,env(safe-area-inset-right,0px))] sm:gap-2 sm:pt-3 sm:pl-[max(0.75rem,env(safe-area-inset-left,0px))] sm:pr-[max(0.75rem,env(safe-area-inset-right,0px))] ${
          isWideWorkspace ? 'max-w-[1160px]' : 'max-w-[600px]'
        }`}
      >
        <div className="mx-auto w-full max-w-[600px]">
          <SurveyHeader
            projectTitle={activeProject.projectTitle}
            projectStatus={activeProject.status}
            surveyMode={activeProject.surveyMode}
            savedProjectsCount={projects.length}
            surveyDateTime={activeProject.surveyDateTime}
            startCoordinates={activeProject.startCoordinates}
            isLocating={isLocating}
            distoModel={activeProject.distoModel}
            photoSource={photoSource}
            plan1ImgPath={activeProject.plan1ImgPath}
            plan2ImgPath={activeProject.plan2ImgPath}
            user={headerUser}
            isOnline={isOnline}
            pendingSyncCount={syncQueue.length}
            isSyncing={isSyncing}
            canInstallPwa={canPromptInstall}
            onInstallPwa={() => void promptInstall()}
            onSyncNow={() => void syncPendingQueueNow(undefined, true)}
            onProjectTitleChanged={setProjectTitle}
            onSurveyModeChanged={handleSurveyModeChanged}
            onSurveyDateTimeChanged={setSurveyDateTime}
            onRefreshSurveyDateTime={refreshSurveyDateTime}
            onStartCoordinatesChanged={setStartCoordinates}
            onCaptureCoordinates={() => captureStartCoordinates(false)}
            onDistoModelChanged={setDistoModel}
            onPhotoSourceChanged={setPhotoSource}
            onCapturePlan={handleCapturePlan}
            onRemovePlan={handleRemovePlan}
            onPreviewPhoto={(path, title) => setPreviewPhoto({ path, title })}
            onUnlockProject={() => handleSelectProject(activeProject.id, true)}
            onOpenProjectsManager={() => setIsProjectsModalOpen(true)}
          />
        </div>

        {selectedTab === 0 ? (
          isInternoMode ? (
            <InternalSurveyCapturePane
              internalData={activeInternalData}
              distoModel={activeProject.distoModel}
              projectStatus={activeProject.status}
              photoSource={photoSource}
              isOcrRunning={isOcrRunning}
              onUpdateInternalData={handleUpdateInternalData}
              onRequestDistoOcr={handleRequestInternalDistoOcr}
              onRequestOpeningPhoto={handleRequestOpeningPhoto}
              onPreviewPhoto={(path, title) => setPreviewPhoto({ path, title })}
            />
          ) : (
            <CapturePane
              draft={draft}
              distoModel={activeProject.distoModel}
              projectStatus={activeProject.status}
              photoSource={photoSource}
              plan1ImgPath={activeProject.plan1ImgPath}
              plan2ImgPath={activeProject.plan2ImgPath}
              hasLastToPoint={hasLastToPoint}
              isOcrRunning={isOcrRunning}
              listeningField={listeningField}
              onOpenCameraForScreen={() => setActiveCameraMode('SCREEN_OCR')}
              onPickScreenFromGallery={() => launchGallery('SCREEN')}
              onRerunOcr={handleRerunOcr}
              onRemoveScreenPhoto={() =>
                setDraft((prev) => ({ ...prev, screenImgPath: null }))
              }
              onMeasureChanged={(measure) => setDraft((p) => ({ ...p, measure }))}
              onFromPointChanged={(fromPoint) =>
                setDraft((p) => ({ ...p, fromPoint }))
              }
              onToPointChanged={(toPoint) => setDraft((p) => ({ ...p, toPoint }))}
              onNotesChanged={(notes) => setDraft((p) => ({ ...p, notes }))}
              onPlanIndexChanged={(planIndex) =>
                setDraft((p) => ({
                  ...p,
                  planIndex,
                  planParams: p.planIndex === planIndex ? p.planParams : null,
                  planFromParams:
                    p.planIndex === planIndex ? (p.planFromParams ?? null) : null,
                }))
              }
              onOpenPlanMarkerEditor={handleOpenDraftPlanEditor}
              onClearDraftPlanMarker={() =>
                setDraft((p) => ({
                  ...p,
                  planParams: null,
                  planFromParams: null,
                }))
              }
              onCopyLastToPoint={handleCopyLastToPoint}
              onToggleVoice={handleToggleVoice}
              onOpenCameraForRef={(isDa) =>
                setActiveCameraMode(isDa ? 'REF_DA_CROSSHAIR' : 'REF_A_CROSSHAIR')
              }
              onPickRefFromGallery={(isDa) =>
                launchGallery(isDa ? 'REF_DA' : 'REF_A')
              }
              onEditRefCrosshair={handleOpenCrosshairEditorForDraft}
              onRemoveRefPhoto={handleRemoveDraftRefPhoto}
              onPreviewPhoto={(path, title) => setPreviewPhoto({ path, title })}
              onAddPoint={handleAddPoint}
            />
          )
        ) : selectedTab === 1 ? (
          isInternoMode ? (
            <InternalTableAndExportPane
              internalData={activeInternalData}
              projectStatus={activeProject.status}
              isExporting={isExporting}
              onExport={(fmt) => void handleExport(fmt)}
              onClearAll={handleClearInternalData}
              onPreviewPhoto={(path, title) => setPreviewPhoto({ path, title })}
            />
          ) : (
            <TableAndExportPane
              points={points}
              projectStatus={activeProject.status}
              plan1ImgPath={activeProject.plan1ImgPath}
              plan2ImgPath={activeProject.plan2ImgPath}
              isExporting={isExporting}
              onExport={handleExport}
              onUpdatePoint={handleUpdatePoint}
              onEditPointPlanMarker={handleOpenSavedPointPlanEditor}
              onDeletePoint={handleDeletePoint}
              onClearAll={handleClearAll}
              onPreviewPhoto={(path, title) => setPreviewPhoto({ path, title })}
            />
          )
        ) : selectedTab === 3 && isInternoMode ? (
          <FloorPlanAssemblyPane
            internalData={activeInternalData}
            projectTitle={activeProject.projectTitle}
            projectStatus={activeProject.status}
            onUpdateInternalData={handleUpdateInternalData}
            onExportNotice={notifyMessage}
          />
        ) : (
          <AccountSettingsView
            user={headerUser}
            isAuthBusy={isAuthBusy}
            isDarkTheme={settings.isDarkTheme}
            distoModel={settings.distoModel}
            photoSource={photoSource}
            pointsCount={navBadgeCount}
            isOnline={isOnline}
            pendingSyncCount={syncQueue.length}
            isSyncing={isSyncing}
            lastSyncedAtMillis={lastSyncedAtMillis}
            canInstallPwa={canPromptInstall}
            isPwaInstalled={isPwaInstalled}
            isIosSafari={isIosSafari}
            onInstallPwa={() => void promptInstall()}
            onSyncNow={() => void syncPendingQueueNow(undefined, true)}
            onSignIn={handleSignIn}
            onSignOut={handleSignOut}
            onToggleTheme={toggleDarkTheme}
            onDistoModelChanged={setDistoModel}
            onPhotoSourceChanged={setPhotoSource}
          />
        )}

        {selectedTab !== 2 && (
          <div className="mx-auto w-full max-w-[600px]">
            <ProjectsBottomBar
              projectTitle={activeProject.projectTitle}
              projectStatus={activeProject.status}
              savedProjectsCount={projects.length}
              onFinishProject={handleFinishProject}
              onNewProject={handleCreateNewProject}
              onEditOrOpenProjects={() => setIsProjectsModalOpen(true)}
              onDeleteCurrentProject={() => void handleDeleteProjectById(activeProject.id)}
            />
          </div>
        )}
      </div>

      {/* Fixed Bottom Navigation Bar (Material 3 Android NavigationBar + Safe Area) */}
      <nav
        aria-label="Navigazione principale"
        className="fixed inset-x-0 bottom-0 z-30 border-t border-[#A8A29E]/40 bg-[#FAF9F6]/95 backdrop-blur-md shadow-[0_-2px_10px_rgba(0,0,0,0.06)] safe-area-bottom pl-[env(safe-area-inset-left,0px)] pr-[env(safe-area-inset-right,0px)] dark:border-[#57534E]/60 dark:bg-[#1E1B18]/95 dark:shadow-[0_-2px_12px_rgba(0,0,0,0.3)]"
      >
        <div className="mx-auto flex h-[60px] w-full max-w-[600px] items-center">
          <button
            type="button"
            onClick={() => setSelectedTab(0)}
            className={`group flex flex-1 flex-col items-center justify-center gap-0.5 py-1 text-[11px] font-bold transition-transform active:scale-95 whitespace-nowrap ${
              selectedTab === 0
                ? 'text-[#EA580C] dark:text-[#FB923C]'
                : 'text-[#57534E] dark:text-[#A8A29E]'
            }`}
          >
            <span
              className={`flex h-7 w-12 items-center justify-center rounded-full transition-colors ${
                selectedTab === 0
                  ? 'bg-[#EA580C]/14 dark:bg-[#FB923C]/18'
                  : 'group-hover:bg-black/5 dark:group-hover:bg-white/5'
              }`}
            >
              <Camera className="h-[18px] w-[18px]" />
            </span>
            <span>Acquisizione</span>
          </button>

          {isInternoMode && (
            <button
              type="button"
              onClick={() => setSelectedTab(3)}
              className={`group flex flex-1 flex-col items-center justify-center gap-0.5 py-1 text-[11px] font-bold transition-transform active:scale-95 whitespace-nowrap ${
                selectedTab === 3
                  ? 'text-[#EA580C] dark:text-[#FB923C]'
                  : 'text-[#57534E] dark:text-[#A8A29E]'
              }`}
            >
              <span
                className={`flex h-7 w-12 items-center justify-center rounded-full transition-colors ${
                  selectedTab === 3
                    ? 'bg-[#EA580C]/14 dark:bg-[#FB923C]/18'
                    : 'group-hover:bg-black/5 dark:group-hover:bg-white/5'
                }`}
              >
                <Layers className="h-[18px] w-[18px]" />
              </span>
              <span>Planimetria</span>
            </button>
          )}

          <button
            type="button"
            onClick={() => setSelectedTab(1)}
            className={`group relative flex flex-1 flex-col items-center justify-center gap-0.5 py-1 text-[11px] font-bold transition-transform active:scale-95 whitespace-nowrap ${
              selectedTab === 1
                ? 'text-[#EA580C] dark:text-[#FB923C]'
                : 'text-[#57534E] dark:text-[#A8A29E]'
            }`}
          >
            <span
              className={`relative flex h-7 w-12 items-center justify-center rounded-full transition-colors ${
                selectedTab === 1
                  ? 'bg-[#EA580C]/14 dark:bg-[#FB923C]/18'
                  : 'group-hover:bg-black/5 dark:group-hover:bg-white/5'
              }`}
            >
              <Table2 className="h-[18px] w-[18px]" />
              {navBadgeCount > 0 && (
                <span className="absolute -top-0.5 right-0.5 flex min-w-[17px] items-center justify-center rounded-full bg-[#EA580C] px-1 font-mono text-[10px] font-bold tabular-nums text-white dark:bg-[#FB923C] dark:text-[#2B1204]">
                  {navBadgeCount}
                </span>
              )}
            </span>
            <span>Tabella</span>
          </button>

          <button
            type="button"
            onClick={() => setSelectedTab(2)}
            className={`group flex flex-1 flex-col items-center justify-center gap-0.5 py-1 text-[11px] font-bold transition-transform active:scale-95 whitespace-nowrap ${
              selectedTab === 2
                ? 'text-[#EA580C] dark:text-[#FB923C]'
                : 'text-[#57534E] dark:text-[#A8A29E]'
            }`}
          >
            <span
              className={`flex h-7 w-12 items-center justify-center rounded-full transition-colors ${
                selectedTab === 2
                  ? 'bg-[#EA580C]/14 dark:bg-[#FB923C]/18'
                  : 'group-hover:bg-black/5 dark:group-hover:bg-white/5'
              }`}
            >
              <Settings className="h-[18px] w-[18px]" />
            </span>
            <span>Impostazioni</span>
          </button>
        </div>
      </nav>

      {/* Fullscreen Overlays */}
      {showModeModal && (
        <SurveyModeModal
          currentMode={activeProject.surveyMode}
          allowDismiss={Boolean(activeProject.hasChosenMode)}
          onSelectMode={(mode) => {
            setShowModeModal(false);
            handleSurveyModeChanged(mode);
          }}
          onClose={() => setShowModeModal(false)}
        />
      )}

      {crosshairTarget && (
        <CrosshairEditorModal
          target={crosshairTarget}
          toPointLabel={draft.toPoint}
          onConfirm={handleConfirmCrosshair}
          onCancel={() => setCrosshairTarget(null)}
        />
      )}

      {planEditTarget && (
        <PlanPointModal
          target={planEditTarget}
          onConfirm={(toParams, fromParams) =>
            void handleConfirmPlanMarker(toParams, fromParams)
          }
          onRemoveMarker={() => void handleRemovePlanMarkerFromModal()}
          onCancel={() => setPlanEditTarget(null)}
        />
      )}

      {activeCameraMode && (
        <CameraCaptureModal
          mode={activeCameraMode}
          distoModel={settings.distoModel}
          toPointLabel={
            activeCameraMode === 'OPENING_PHOTO'
              ? (pendingOpeningPhotoCbRef.current?.label ?? '')
              : draft.toPoint
          }
          onCaptured={(dataUrl, liveParams) => {
            const mode = activeCameraMode;
            setActiveCameraMode(null);
            if (mode === 'SCREEN_OCR') {
              void handleScreenPhotoReady(dataUrl);
            } else if (mode === 'OPENING_PHOTO') {
              const openingCb = pendingOpeningPhotoCbRef.current;
              pendingOpeningPhotoCbRef.current = null;
              if (openingCb) {
                openingCb.cb(dataUrl);
                notifyMessage('Foto serramento salvata.');
              }
            } else if (mode === 'REF_DA_CROSSHAIR') {
              handleReferencePhotoReady(true, dataUrl, liveParams);
            } else if (mode === 'REF_A_CROSSHAIR') {
              handleReferencePhotoReady(false, dataUrl, liveParams);
            } else if (mode === 'PLAN_1') {
              handlePlanPhotoReady(1, dataUrl);
            } else if (mode === 'PLAN_2') {
              handlePlanPhotoReady(2, dataUrl);
            }
          }}
          onPickFromGallery={() => {
            const mode = activeCameraMode;
            setActiveCameraMode(null);
            if (mode === 'SCREEN_OCR') launchGallery('SCREEN');
            else if (mode === 'OPENING_PHOTO') launchGallery('OPENING_PHOTO');
            else if (mode === 'REF_DA_CROSSHAIR') launchGallery('REF_DA');
            else if (mode === 'REF_A_CROSSHAIR') launchGallery('REF_A');
            else if (mode === 'PLAN_1') launchGallery('PLAN_1');
            else launchGallery('PLAN_2');
          }}
          onClose={() => {
            pendingInternalOcrCbRef.current = null;
            pendingOpeningPhotoCbRef.current = null;
            setActiveCameraMode(null);
          }}
        />
      )}

      {previewPhoto && (
        <PhotoPreviewModal
          imagePath={previewPhoto.path}
          title={previewPhoto.title}
          onDismiss={() => setPreviewPhoto(null)}
        />
      )}

      {isProjectsModalOpen && (
        <ProjectsManagerModal
          projects={projects}
          activeProjectId={activeProject.id}
          pointCountsByProject={pointCountsByProject}
          isExporting={isExporting}
          onSelectProject={handleSelectProject}
          onExportProject={(id, format) => void handleExportProject(id, format)}
          onCreateNewProject={handleCreateNewProject}
          onDeleteProject={(id) => void handleDeleteProjectById(id)}
          onClose={() => setIsProjectsModalOpen(false)}
        />
      )}

      {isSettingsOpen && (
        <div
          role="dialog"
          aria-modal="true"
          aria-label="Impostazioni account e versione app"
          onClick={() => setIsSettingsOpen(false)}
          className="fixed inset-0 z-50 flex items-center justify-center bg-black/55 p-4 backdrop-blur-xs"
        >
          <div
            onClick={(e) => e.stopPropagation()}
            className="max-h-[90vh] w-full max-w-lg overflow-y-auto rounded-[18px]"
          >
            <AccountSettingsView
              user={headerUser}
              isAuthBusy={isAuthBusy}
              isDarkTheme={settings.isDarkTheme}
              distoModel={settings.distoModel}
              photoSource={photoSource}
              pointsCount={navBadgeCount}
              isOnline={isOnline}
              pendingSyncCount={syncQueue.length}
              isSyncing={isSyncing}
              lastSyncedAtMillis={lastSyncedAtMillis}
              canInstallPwa={canPromptInstall}
              isPwaInstalled={isPwaInstalled}
              isIosSafari={isIosSafari}
              onInstallPwa={() => void promptInstall()}
              onSyncNow={() => void syncPendingQueueNow(undefined, true)}
              isModal
              onSignIn={handleSignIn}
              onSignOut={handleSignOut}
              onToggleTheme={toggleDarkTheme}
              onDistoModelChanged={setDistoModel}
              onPhotoSourceChanged={setPhotoSource}
              onClose={() => setIsSettingsOpen(false)}
            />
          </div>
        </div>
      )}

      {/* Toast / Snackbar */}
      {toastMessage && (
        <div
          role="status"
          aria-live="polite"
          className="fixed bottom-[calc(4.75rem+env(safe-area-inset-bottom,0px))] left-1/2 z-50 max-w-[calc(100vw-2rem)] -translate-x-1/2 rounded-xl bg-[#1C1917] px-4 py-2.5 text-center text-sm font-medium text-white shadow-lg dark:bg-[#F5F5F4] dark:text-[#1C1917]"
        >
          {toastMessage}
        </div>
      )}
    </div>
  );
}

export default App;
