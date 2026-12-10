import {
  deleteCloudInternalRooms,
  deleteCloudProject,
  deleteCloudSurveyPoint,
  saveCloudSettings,
  saveOrUpdateCloudInternalRoom,
  saveOrUpdateCloudProject,
  saveOrUpdateCloudSurveyPoint,
} from '../firebase';
import {
  enqueueSyncOperation,
  getAllProjects,
  getAllSurveyPoints,
  getAllSyncQueueItems,
  loadSurveySettings,
  markSyncQueueItemFailed,
  removeSyncQueueItem,
  saveProject,
  updateSurveyPoint,
} from './storage';
import { SurveyPoint, SurveyProject, SyncQueueItem } from '../types/survey';

export async function queueProjectUpsert(
  projectId: string,
): Promise<SyncQueueItem[]> {
  return enqueueSyncOperation({
    queueKey: `PROJECT:${projectId}`,
    entityType: 'PROJECT',
    entityId: projectId,
    operation: 'UPSERT',
    timestampMillis: Date.now(),
  });
}

export async function queueProjectDelete(
  projectId: string,
  pointIds: number[],
  roomIds: string[] = [],
): Promise<SyncQueueItem[]> {
  for (const ptId of pointIds) {
    await removeSyncQueueItem(`POINT:${ptId}`);
  }
  for (const rId of roomIds) {
    await removeSyncQueueItem(`INTERNAL_ROOM:${rId}`);
  }
  return enqueueSyncOperation({
    queueKey: `PROJECT:${projectId}`,
    entityType: 'PROJECT',
    entityId: projectId,
    operation: 'DELETE',
    timestampMillis: Date.now(),
    payload: { pointIds, roomIds },
  });
}

export async function queueInternalRoomUpsert(
  projectId: string,
  roomId: string,
): Promise<SyncQueueItem[]> {
  return enqueueSyncOperation({
    queueKey: `INTERNAL_ROOM:${roomId}`,
    entityType: 'INTERNAL_ROOM',
    entityId: roomId,
    operation: 'UPSERT',
    timestampMillis: Date.now(),
    payload: { projectId },
  });
}

export async function queueInternalRoomDelete(
  roomId: string,
): Promise<SyncQueueItem[]> {
  return enqueueSyncOperation({
    queueKey: `INTERNAL_ROOM:${roomId}`,
    entityType: 'INTERNAL_ROOM',
    entityId: roomId,
    operation: 'DELETE',
    timestampMillis: Date.now(),
  });
}

export async function queuePointUpsert(
  pointId: number,
): Promise<SyncQueueItem[]> {
  return enqueueSyncOperation({
    queueKey: `POINT:${pointId}`,
    entityType: 'POINT',
    entityId: String(pointId),
    operation: 'UPSERT',
    timestampMillis: Date.now(),
  });
}

export async function queuePointDelete(
  pointId: number,
): Promise<SyncQueueItem[]> {
  return enqueueSyncOperation({
    queueKey: `POINT:${pointId}`,
    entityType: 'POINT',
    entityId: String(pointId),
    operation: 'DELETE',
    timestampMillis: Date.now(),
  });
}

export async function queueSettingsUpsert(): Promise<SyncQueueItem[]> {
  return enqueueSyncOperation({
    queueKey: 'SETTINGS:preferences',
    entityType: 'SETTINGS',
    entityId: 'preferences',
    operation: 'UPSERT',
    timestampMillis: Date.now(),
  });
}

function summarizeSyncError(err: unknown): string {
  const msg = err instanceof Error ? err.message : String(err);
  if (
    msg.includes('offline') ||
    msg.includes('unavailable') ||
    msg.includes('network')
  ) {
    return 'Rete non disponibile: operazione mantenuta in coda.';
  }
  return 'Sincronizzazione rimandata: verifica la connessione.';
}

export interface FlushSyncResult {
  syncedCount: number;
  failedCount: number;
  remainingQueue: SyncQueueItem[];
  updatedProjects: SurveyProject[];
  updatedPoints: SurveyPoint[];
}

export async function flushSyncQueue(uid: string): Promise<FlushSyncResult> {
  const queue = await getAllSyncQueueItems();
  if (queue.length === 0) {
    return {
      syncedCount: 0,
      failedCount: 0,
      remainingQueue: [],
      updatedProjects: await getAllProjects(),
      updatedPoints: await getAllSurveyPoints(),
    };
  }

  const priority = (item: SyncQueueItem) =>
    item.entityType === 'PROJECT'
      ? 0
      : item.entityType === 'POINT' || item.entityType === 'INTERNAL_ROOM'
        ? 1
        : 2;
  const ordered = queue.slice().sort((a, b) => {
    const p = priority(a) - priority(b);
    return p !== 0 ? p : a.timestampMillis - b.timestampMillis;
  });

  const allProjects = await getAllProjects();
  const projectMap = new Map(allProjects.map((p) => [p.id, p]));
  const allPoints = await getAllSurveyPoints();
  const pointMap = new Map(allPoints.map((pt) => [String(pt.id), pt]));

  let syncedCount = 0;
  let failedCount = 0;

  for (const item of ordered) {
    try {
      if (item.entityType === 'PROJECT') {
        if (item.operation === 'DELETE') {
          const payload = item.payload as
            | { pointIds?: number[]; roomIds?: string[] }
            | undefined;
          const pointIds = Array.isArray(payload?.pointIds)
            ? payload.pointIds
            : [];
          const roomIds = Array.isArray(payload?.roomIds)
            ? payload.roomIds
            : [];
          await deleteCloudProject(uid, item.entityId, pointIds, roomIds);
        } else {
          const proj = projectMap.get(item.entityId);
          if (proj) {
            await saveOrUpdateCloudProject(uid, proj);
            const syncedProj: SurveyProject = {
              ...proj,
              syncStatus: 'SYNCED',
              syncedAtMillis: Date.now(),
              lastSyncError: undefined,
            };
            await saveProject(syncedProj);
            projectMap.set(proj.id, syncedProj);
          }
        }
      } else if (item.entityType === 'INTERNAL_ROOM') {
        if (item.operation === 'DELETE') {
          await deleteCloudInternalRooms(uid, [item.entityId]);
        } else {
          const hintProjId = (item.payload as { projectId?: string } | undefined)
            ?.projectId;
          let targetProj: SurveyProject | undefined = hintProjId
            ? projectMap.get(hintProjId)
            : undefined;
          let targetRoom = targetProj?.internalData?.rooms.find(
            (r) => r.id === item.entityId,
          );
          if (!targetRoom) {
            for (const p of projectMap.values()) {
              const found = p.internalData?.rooms.find(
                (r) => r.id === item.entityId,
              );
              if (found) {
                targetProj = p;
                targetRoom = found;
                break;
              }
            }
          }
          if (targetProj && targetRoom) {
            await saveOrUpdateCloudInternalRoom(uid, targetProj.id, targetRoom);
          }
        }
      } else if (item.entityType === 'POINT') {
        const localId = Number(item.entityId);
        if (item.operation === 'DELETE') {
          if (Number.isFinite(localId) && localId > 0) {
            await deleteCloudSurveyPoint(uid, localId);
          }
        } else {
          const pt = pointMap.get(item.entityId);
          if (pt) {
            await saveOrUpdateCloudSurveyPoint(uid, pt);
            const syncedPt: SurveyPoint = {
              ...pt,
              syncStatus: 'SYNCED',
              syncedAtMillis: Date.now(),
              lastSyncError: undefined,
            };
            await updateSurveyPoint(syncedPt);
            pointMap.set(item.entityId, syncedPt);
          }
        }
      } else if (item.entityType === 'SETTINGS') {
        await saveCloudSettings(uid, loadSurveySettings());
      }

      await removeSyncQueueItem(item.queueKey);
      syncedCount += 1;
    } catch (err) {
      failedCount += 1;
      const errMsg = summarizeSyncError(err);
      await markSyncQueueItemFailed(item.queueKey, errMsg);
      if (item.entityType === 'PROJECT') {
        const proj = projectMap.get(item.entityId);
        if (proj) {
          const errored: SurveyProject = {
            ...proj,
            syncStatus: 'ERROR',
            lastSyncError: errMsg,
          };
          await saveProject(errored);
          projectMap.set(proj.id, errored);
        }
      } else if (item.entityType === 'POINT') {
        const pt = pointMap.get(item.entityId);
        if (pt) {
          const errored: SurveyPoint = {
            ...pt,
            syncStatus: 'ERROR',
            lastSyncError: errMsg,
          };
          await updateSurveyPoint(errored);
          pointMap.set(item.entityId, errored);
        }
      }
    }
  }

  return {
    syncedCount,
    failedCount,
    remainingQueue: await getAllSyncQueueItems(),
    updatedProjects: await getAllProjects(),
    updatedPoints: await getAllSurveyPoints(),
  };
}
