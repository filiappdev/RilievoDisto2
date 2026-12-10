import { useEffect, useState } from 'react';
import {
  AlertCircle,
  Check,
  Clock,
  Cloud,
  Crosshair,
  FileCode2,
  FileJson,
  FileSpreadsheet,
  FileText,
  FolderArchive,
  HardDrive,
  Map as MapIcon,
  Pencil,
  Trash2,
} from 'lucide-react';
import { generateAnnotatedPlanimetrie } from '../services/exportManager';
import {
  CrosshairParams,
  ExportFormat,
  PlanIndex,
  ProjectStatus,
  SurveyPoint,
} from '../types/survey';

interface TableAndExportPaneProps {
  points: SurveyPoint[];
  projectStatus: ProjectStatus;
  plan1ImgPath: string | null;
  plan2ImgPath: string | null;
  isExporting: boolean;
  onExport: (format: ExportFormat) => void;
  onUpdatePoint: (point: SurveyPoint) => void;
  onEditPointPlanMarker: (point: SurveyPoint) => void;
  onDeletePoint: (point: SurveyPoint) => void;
  onClearAll: () => void;
  onPreviewPhoto: (path: string, title: string) => void;
}

export function TableAndExportPane({
  points,
  projectStatus,
  plan1ImgPath,
  plan2ImgPath,
  isExporting,
  onExport,
  onUpdatePoint,
  onEditPointPlanMarker,
  onDeletePoint,
  onClearAll,
  onPreviewPhoto,
}: TableAndExportPaneProps) {
  const [showClearDialog, setShowClearDialog] = useState(false);
  const [editingPoint, setEditingPoint] = useState<SurveyPoint | null>(null);
  const [emptyImgFailed, setEmptyImgFailed] = useState(false);
  const [compositePlans, setCompositePlans] = useState<{
    plan1: string | null;
    plan2: string | null;
  }>({ plan1: null, plan2: null });

  const isClosed = projectStatus === 'CLOSED';

  useEffect(() => {
    let active = true;
    if (!plan1ImgPath && !plan2ImgPath) {
      setCompositePlans({ plan1: null, plan2: null });
      return;
    }
    generateAnnotatedPlanimetrie(points, plan1ImgPath, plan2ImgPath)
      .then(({ plan1Composite, plan2Composite }) => {
        if (active) {
          setCompositePlans({ plan1: plan1Composite, plan2: plan2Composite });
        }
      })
      .catch(() => {
        if (active) {
          setCompositePlans({
            plan1: plan1ImgPath,
            plan2: plan2ImgPath,
          });
        }
      });
    return () => {
      active = false;
    };
  }, [points, plan1ImgPath, plan2ImgPath]);

  const plan1Count = points.filter(
    (p) => p.planIndex === 1 && (p.planParams || p.planFromParams),
  ).length;
  const plan2Count = points.filter(
    (p) => p.planIndex === 2 && (p.planParams || p.planFromParams),
  ).length;
  const hasAnyRefDa = points.some((p) => Boolean(p.refDaImgPath));

  return (
    <div className="space-y-3">
      {/* EXPORT BAR CARD */}
      <section className="rounded-[18px] border border-[#A8A29E]/45 bg-[#FAF9F6] p-4 dark:border-[#57534E]/60 dark:bg-[#1E1B18]">
        <div className="space-y-3">
          <div className="flex items-center justify-between gap-2">
            <h2 className="text-[13px] font-bold tracking-wide text-[#57534E] dark:text-[#A8A29E]">
              Esporta dati e planimetrie
            </h2>
            <span className="font-mono text-[13px] font-bold tabular-nums text-[#EA580C] dark:text-[#FB923C]">
              {points.length} {points.length === 1 ? 'punto' : 'punti'}
            </span>
          </div>

          {isExporting && (
            <div className="h-1.5 w-full overflow-hidden rounded-full bg-[#E5E2DC] dark:bg-[#332D28]">
              <div className="h-full w-1/2 animate-pulse rounded-full bg-[#EA580C] dark:bg-[#FB923C]" />
            </div>
          )}

          <div className="grid grid-cols-2 gap-2 sm:grid-cols-3">
            <button
              type="button"
              onClick={() => onExport('XLSX')}
              disabled={(points.length === 0 && !plan1ImgPath && !plan2ImgPath) || isExporting}
              className="flex h-12 items-center justify-center gap-1.5 rounded-[10px] bg-[#1D6F42] px-3 text-xs font-bold text-white whitespace-nowrap transition-colors hover:bg-[#165A34] disabled:cursor-not-allowed disabled:opacity-45"
            >
              <FileSpreadsheet className="h-4 w-4 shrink-0" />
              <span>Excel (.xlsx)</span>
            </button>

            <button
              type="button"
              onClick={() => onExport('CSV')}
              disabled={(points.length === 0 && !plan1ImgPath && !plan2ImgPath) || isExporting}
              className="flex h-12 items-center justify-center gap-1.5 rounded-[10px] bg-[#44403C] px-3 text-xs font-bold text-white whitespace-nowrap transition-colors hover:bg-[#292524] disabled:cursor-not-allowed disabled:opacity-45"
            >
              <FileText className="h-4 w-4 shrink-0" />
              <span>CSV (.csv)</span>
            </button>

            <button
              type="button"
              onClick={() => onExport('JSON')}
              disabled={(points.length === 0 && !plan1ImgPath && !plan2ImgPath) || isExporting}
              className="flex h-12 items-center justify-center gap-1.5 rounded-[10px] bg-[#0F766E] px-3 text-xs font-bold text-white whitespace-nowrap transition-colors hover:bg-[#115E59] disabled:cursor-not-allowed disabled:opacity-45"
            >
              <FileJson className="h-4 w-4 shrink-0" />
              <span>JSON (.json)</span>
            </button>

            <button
              type="button"
              onClick={() => onExport('PYTHON')}
              disabled={(points.length === 0 && !plan1ImgPath && !plan2ImgPath) || isExporting}
              className="flex h-12 items-center justify-center gap-1.5 rounded-[10px] bg-[#2563EB] px-3 text-xs font-bold text-white whitespace-nowrap transition-colors hover:bg-[#1D4ED8] disabled:cursor-not-allowed disabled:opacity-45"
            >
              <FileCode2 className="h-4 w-4 shrink-0" />
              <span>Script Python (.py)</span>
            </button>

            <button
              type="button"
              onClick={() => onExport('ZIP')}
              disabled={(points.length === 0 && !plan1ImgPath && !plan2ImgPath) || isExporting}
              className="flex h-12 items-center justify-center gap-1.5 rounded-[10px] bg-[#EA580C] px-3 text-xs font-bold text-white whitespace-nowrap transition-colors hover:bg-[#D44E0A] disabled:cursor-not-allowed disabled:opacity-45 dark:bg-[#FB923C] dark:text-[#2B1204]"
            >
              <FolderArchive className="h-4 w-4 shrink-0" />
              <span>ZIP + Foto/Plan</span>
            </button>

            <button
              type="button"
              onClick={() => setShowClearDialog(true)}
              disabled={points.length === 0 || isExporting || isClosed}
              className="flex h-12 items-center justify-center gap-1.5 rounded-[10px] border border-[#DC2626]/55 bg-transparent px-3 text-xs font-bold text-[#DC2626] whitespace-nowrap transition-colors hover:bg-[#DC2626]/10 disabled:cursor-not-allowed disabled:opacity-40 dark:border-[#F87171]/60 dark:text-[#F87171]"
            >
              <Trash2 className="h-4 w-4 shrink-0" />
              <span>Svuota</span>
            </button>
          </div>

          {(compositePlans.plan1 || compositePlans.plan2) && (
            <div className="rounded-[12px] border border-[#A8A29E]/40 bg-[#F1EFEA] p-2.5 dark:border-[#57534E]/50 dark:bg-[#292420]">
              <p className="mb-2 flex items-center gap-1.5 text-[11px] font-bold text-[#57534E] dark:text-[#A8A29E]">
                <MapIcon className="h-3.5 w-3.5 text-[#EA580C] dark:text-[#FB923C]" />
                <span>Planimetrie annotate incluse nell&apos;esportazione</span>
              </p>
              <div className="grid grid-cols-2 gap-2">
                {compositePlans.plan1 && (
                  <button
                    type="button"
                    onClick={() =>
                      onPreviewPhoto(
                        compositePlans.plan1!,
                        `Planimetria 1 (${plan1Count} punti)`,
                      )
                    }
                    className="group relative h-24 overflow-hidden rounded-lg border border-[#A8A29E]/50 bg-[#1C1917] text-left"
                  >
                    <img
                      src={compositePlans.plan1}
                      alt="Planimetria 1 annotata"
                      className="h-full w-full object-cover transition-transform group-hover:scale-105"
                    />
                    <span className="absolute right-1 bottom-1 left-1 rounded bg-black/75 px-1.5 py-0.5 text-[10px] font-bold text-white">
                      Plan 1 · {plan1Count} punti
                    </span>
                  </button>
                )}
                {compositePlans.plan2 && (
                  <button
                    type="button"
                    onClick={() =>
                      onPreviewPhoto(
                        compositePlans.plan2!,
                        `Planimetria 2 (${plan2Count} punti)`,
                      )
                    }
                    className="group relative h-24 overflow-hidden rounded-lg border border-[#A8A29E]/50 bg-[#1C1917] text-left"
                  >
                    <img
                      src={compositePlans.plan2}
                      alt="Planimetria 2 annotata"
                      className="h-full w-full object-cover transition-transform group-hover:scale-105"
                    />
                    <span className="absolute right-1 bottom-1 left-1 rounded bg-black/75 px-1.5 py-0.5 text-[10px] font-bold text-white">
                      Plan 2 · {plan2Count} punti
                    </span>
                  </button>
                )}
              </div>
            </div>
          )}
        </div>
      </section>

      {/* SURVEY TABLE CARD */}
      <section className="rounded-[18px] border border-[#A8A29E]/45 bg-[#FAF9F6] p-4 dark:border-[#57534E]/60 dark:bg-[#1E1B18]">
        <div className="space-y-3">
          <h2 className="text-[13px] font-bold tracking-wide text-[#57534E] dark:text-[#A8A29E]">
            Tabella rilievo
          </h2>

          {points.length === 0 ? (
            <div className="flex flex-col items-center justify-center px-3 py-6 text-center">
              {!emptyImgFailed ? (
                <img
                  src="/assets/img_empty_survey.jpg"
                  alt="Illustrazione distanziometro laser e planimetria"
                  referrerPolicy="no-referrer"
                  onError={() => setEmptyImgFailed(true)}
                  className="mb-3 h-[150px] w-full max-w-[320px] rounded-[14px] object-cover"
                />
              ) : (
                <div className="mb-3 flex h-[150px] w-full max-w-[320px] items-center justify-center rounded-[14px] bg-[#F1EFEA] text-[#57534E] dark:bg-[#292420] dark:text-[#A8A29E]">
                  <FileSpreadsheet className="h-10 w-10" />
                </div>
              )}
              <h3 className="text-base font-bold text-[#1C1917] dark:text-[#F5F5F4]">
                Nessun punto registrato
              </h3>
              <p className="mt-1 max-w-sm text-[13px] text-[#57534E] dark:text-[#A8A29E]">
                Acquisisci la misura dal display DISTO, detta i riferimenti e
                aggiungi il primo punto.
              </p>
            </div>
          ) : (
            <div className="overflow-x-auto rounded-[10px] border border-[#A8A29E]/45 dark:border-[#57534E]/70">
              <table className="w-full min-w-[850px] border-collapse text-left">
                <thead>
                  <tr className="border-b border-[#A8A29E]/40 bg-[#E5E2DC] text-[12px] font-bold text-[#57534E] dark:border-[#57534E]/60 dark:bg-[#332D28] dark:text-[#A8A29E]">
                    <th className="w-11 px-2.5 py-2.5">#</th>
                    <th className="w-36 px-2.5 py-2.5">1. Schermo</th>
                    <th className="w-36 px-2.5 py-2.5">2. Da punto</th>
                    <th className="w-36 px-2.5 py-2.5">3. A punto</th>
                    <th className="w-36 px-2.5 py-2.5">4. Note</th>
                    <th className="w-24 px-2.5 py-2.5">Plan.</th>
                    {hasAnyRefDa && (
                      <th className="w-24 px-2.5 py-2.5">5. Rif. DA</th>
                    )}
                    <th className="w-24 px-2.5 py-2.5">6. Rif. A</th>
                    <th className="w-24 px-2.5 py-2.5">Azioni</th>
                  </tr>
                </thead>
                <tbody className="divide-y divide-[#A8A29E]/25 dark:divide-[#57534E]/40">
                  {points.map((pt, idx) => (
                    <tr
                      key={pt.id}
                      className="transition-colors hover:bg-[#F1EFEA]/70 dark:hover:bg-[#292420]/70"
                    >
                      <td className="px-2.5 py-2 font-mono text-sm font-bold tabular-nums text-[#1C1917] dark:text-[#F5F5F4]">
                        <div className="flex items-center gap-1.5">
                          <span>{idx + 1}</span>
                          {pt.syncStatus === 'SYNCED' ? (
                            <span
                              title="Sincronizzato su cloud"
                              className="text-[#1D6F42] dark:text-[#4ADE80]"
                            >
                              <Cloud className="h-3.5 w-3.5" />
                            </span>
                          ) : pt.syncStatus === 'PENDING' ? (
                            <span
                              title="Salvato in locale (in coda per il cloud)"
                              className="text-[#D97706] dark:text-[#FBBF24]"
                            >
                              <Clock className="h-3.5 w-3.5" />
                            </span>
                          ) : pt.syncStatus === 'ERROR' ? (
                            <span
                              title={pt.lastSyncError || 'Errore sincronizzazione cloud'}
                              className="text-[#DC2626] dark:text-[#F87171]"
                            >
                              <AlertCircle className="h-3.5 w-3.5" />
                            </span>
                          ) : (
                            <span
                              title="Salvato in locale sul dispositivo"
                              className="text-[#57534E] dark:text-[#A8A29E]"
                            >
                              <HardDrive className="h-3.5 w-3.5" />
                            </span>
                          )}
                        </div>
                      </td>
                      <td className="px-2.5 py-2">
                        <div className="flex items-center gap-2">
                          <span className="min-w-0 flex-1 truncate font-mono text-sm font-bold tabular-nums text-[#EA580C] dark:text-[#FB923C]">
                            {pt.measure.trim() ? `${pt.measure} m` : '-'}
                          </span>
                          {pt.screenImgPath && (
                            <ThumbButton
                              src={pt.screenImgPath}
                              alt={`Foto schermo punto ${idx + 1}`}
                              onClick={() =>
                                onPreviewPhoto(
                                  pt.screenImgPath!,
                                  `Schermo #${idx + 1}`,
                                )
                              }
                            />
                          )}
                        </div>
                      </td>
                      <td className="max-w-[144px] px-2.5 py-2 text-[13px] text-[#1C1917] dark:text-[#F5F5F4]">
                        <span className="line-clamp-2">
                          {pt.fromPoint.trim() || '-'}
                        </span>
                      </td>
                      <td className="max-w-[144px] px-2.5 py-2 text-[13px] text-[#1C1917] dark:text-[#F5F5F4]">
                        <span className="line-clamp-2">
                          {pt.toPoint.trim() || '-'}
                        </span>
                      </td>
                      <td className="max-w-[144px] px-2.5 py-2 text-[13px] text-[#1C1917] dark:text-[#F5F5F4]">
                        <span className="line-clamp-2">
                          {pt.notes.trim() || '-'}
                        </span>
                      </td>
                      <td className="px-2.5 py-2">
                        <button
                          type="button"
                          disabled={isClosed}
                          onClick={() => onEditPointPlanMarker(pt)}
                          title={`Posiziona su PLAN ${pt.planIndex}`}
                          className="inline-flex items-center gap-1 rounded-lg px-2 py-1 text-xs font-bold text-[#1C1917] transition-colors hover:bg-[#E5E2DC] disabled:opacity-65 dark:text-[#F5F5F4] dark:hover:bg-[#332D28]"
                        >
                          <span className="text-[#DC2626] dark:text-[#FCA5A5]">
                            PLAN {pt.planIndex}
                          </span>
                          {(pt.planParams || pt.planFromParams) && (
                            <Crosshair className="h-3.5 w-3.5 text-[#1D6F42] dark:text-[#4ADE80]" />
                          )}
                        </button>
                      </td>
                      {hasAnyRefDa && (
                        <td className="px-2.5 py-2">
                          {pt.refDaImgPath ? (
                            <ThumbButton
                              src={pt.refDaImgPath}
                              alt={`Riferimento DA punto ${idx + 1}`}
                              onClick={() =>
                                onPreviewPhoto(
                                  pt.refDaImgPath!,
                                  `Rif. DA #${idx + 1}`,
                                )
                              }
                            />
                          ) : (
                            <span className="text-sm text-[#57534E] dark:text-[#A8A29E]">
                              -
                            </span>
                          )}
                        </td>
                      )}
                      <td className="px-2.5 py-2">
                        {pt.refAImgPath ? (
                          <ThumbButton
                            src={pt.refAImgPath}
                            alt={`Riferimento A punto ${idx + 1}`}
                            onClick={() =>
                              onPreviewPhoto(
                                pt.refAImgPath!,
                                `Rif. A #${idx + 1}`,
                              )
                            }
                          />
                        ) : (
                          <span className="text-sm text-[#57534E] dark:text-[#A8A29E]">
                            -
                          </span>
                        )}
                      </td>
                      <td className="px-2.5 py-2">
                        <div className="flex items-center gap-1">
                          <button
                            type="button"
                            disabled={isClosed}
                            onClick={() => setEditingPoint(pt)}
                            aria-label={`Modifica punto ${idx + 1}`}
                            title={`Modifica punto ${idx + 1}`}
                            className="flex h-10 w-10 items-center justify-center rounded-lg text-[#1C1917] transition-colors hover:bg-[#E5E2DC] disabled:opacity-40 dark:text-[#F5F5F4] dark:hover:bg-[#332D28]"
                          >
                            <Pencil className="h-4 w-4" />
                          </button>
                          <button
                            type="button"
                            disabled={isClosed}
                            onClick={() => onDeletePoint(pt)}
                            aria-label={`Elimina punto ${idx + 1}`}
                            title={`Elimina punto ${idx + 1}`}
                            className="flex h-10 w-10 items-center justify-center rounded-lg text-[#DC2626] transition-colors hover:bg-[#DC2626]/10 disabled:opacity-40 dark:text-[#F87171]"
                          >
                            <Trash2 className="h-4 w-4" />
                          </button>
                        </div>
                      </td>
                    </tr>
                  ))}
                </tbody>
              </table>
            </div>
          )}
        </div>
      </section>

      {/* Clear All Confirmation Modal */}
      {showClearDialog && (
        <div
          role="dialog"
          aria-modal="true"
          aria-labelledby="clear-dialog-title"
          className="fixed inset-0 z-50 flex items-center justify-center bg-black/60 p-4"
        >
          <div className="w-full max-w-md rounded-2xl border border-[#A8A29E]/40 bg-[#FAF9F6] p-5 dark:border-[#57534E] dark:bg-[#1E1B18]">
            <h3
              id="clear-dialog-title"
              className="text-lg font-bold text-[#1C1917] dark:text-[#F5F5F4]"
            >
              Svuotare tutta la tabella?
            </h3>
            <p className="mt-2 text-sm text-[#57534E] dark:text-[#A8A29E]">
              Tutti i punti registrati e le relative foto di questo progetto
              verranno rimossi dal dispositivo.
            </p>
            <div className="mt-5 flex justify-end gap-2">
              <button
                type="button"
                onClick={() => setShowClearDialog(false)}
                className="h-10 rounded-lg px-4 text-sm font-semibold text-[#57534E] hover:bg-[#E5E2DC] dark:text-[#A8A29E] dark:hover:bg-[#332D28]"
              >
                Annulla
              </button>
              <button
                type="button"
                onClick={() => {
                  setShowClearDialog(false);
                  onClearAll();
                }}
                className="h-10 rounded-lg bg-[#DC2626] px-4 text-sm font-bold text-white hover:bg-[#B91C1C]"
              >
                Sì, svuota
              </button>
            </div>
          </div>
        </div>
      )}

      {/* Edit Point Modal */}
      {editingPoint && (
        <EditPointDialog
          point={editingPoint}
          onDismiss={() => setEditingPoint(null)}
          onEditPlanPosition={(updated) => {
            setEditingPoint(null);
            onUpdatePoint(updated);
            onEditPointPlanMarker(updated);
          }}
          onSave={(updated) => {
            onUpdatePoint(updated);
            setEditingPoint(null);
          }}
        />
      )}
    </div>
  );
}

function ThumbButton({
  src,
  alt,
  onClick,
}: {
  src: string;
  alt: string;
  onClick: () => void;
}) {
  return (
    <button
      type="button"
      onClick={onClick}
      className="h-[54px] w-[54px] shrink-0 cursor-zoom-in overflow-hidden rounded-lg border border-[#A8A29E]/40 bg-[#1C1917]"
    >
      <img src={src} alt={alt} className="h-full w-full object-cover" />
    </button>
  );
}

function EditPointDialog({
  point,
  onDismiss,
  onEditPlanPosition,
  onSave,
}: {
  point: SurveyPoint;
  onDismiss: () => void;
  onEditPlanPosition: (updated: SurveyPoint) => void;
  onSave: (updated: SurveyPoint) => void;
}) {
  const [measure, setMeasure] = useState(point.measure);
  const [fromPoint, setFromPoint] = useState(point.fromPoint);
  const [toPoint, setToPoint] = useState(point.toPoint);
  const [notes, setNotes] = useState(point.notes);
  const [planIndex, setPlanIndex] = useState<PlanIndex>(point.planIndex);
  const [planParams, setPlanParams] = useState<CrosshairParams | null>(
    point.planParams,
  );
  const [planFromParams, setPlanFromParams] = useState<CrosshairParams | null>(
    point.planFromParams ?? null,
  );

  const buildUpdated = (): SurveyPoint => ({
    ...point,
    measure,
    fromPoint,
    toPoint,
    notes,
    planIndex,
    planParams,
    planFromParams,
  });

  return (
    <div
      role="dialog"
      aria-modal="true"
      aria-labelledby="edit-point-title"
      className="fixed inset-0 z-50 flex items-center justify-center bg-black/60 p-4"
    >
      <div className="w-full max-w-md rounded-2xl border border-[#A8A29E]/40 bg-[#FAF9F6] p-5 dark:border-[#57534E] dark:bg-[#1E1B18]">
        <h3
          id="edit-point-title"
          className="text-lg font-bold text-[#1C1917] dark:text-[#F5F5F4]"
        >
          Modifica punto
        </h3>

        <div className="mt-4 space-y-3">
          <div>
            <label className="mb-1 block text-xs font-semibold text-[#57534E] dark:text-[#A8A29E]">
              Misura (m)
            </label>
            <input
              type="text"
              inputMode="decimal"
              value={measure}
              onChange={(e) => setMeasure(e.target.value)}
              className="h-11 w-full rounded-lg border border-[#A8A29E]/60 bg-[#FAF9F6] px-3 font-mono text-sm font-bold text-[#1C1917] focus:border-[#EA580C] focus:outline-none dark:border-[#57534E] dark:bg-[#292420] dark:text-[#F5F5F4]"
            />
          </div>
          <div>
            <label className="mb-1 block text-xs font-semibold text-[#57534E] dark:text-[#A8A29E]">
              Misura da punto
            </label>
            <input
              type="text"
              value={fromPoint}
              onChange={(e) => setFromPoint(e.target.value)}
              className="h-11 w-full rounded-lg border border-[#A8A29E]/60 bg-[#FAF9F6] px-3 text-sm text-[#1C1917] focus:border-[#EA580C] focus:outline-none dark:border-[#57534E] dark:bg-[#292420] dark:text-[#F5F5F4]"
            />
          </div>
          <div>
            <label className="mb-1 block text-xs font-semibold text-[#57534E] dark:text-[#A8A29E]">
              A punto
            </label>
            <input
              type="text"
              value={toPoint}
              onChange={(e) => setToPoint(e.target.value)}
              className="h-11 w-full rounded-lg border border-[#A8A29E]/60 bg-[#FAF9F6] px-3 text-sm text-[#1C1917] focus:border-[#EA580C] focus:outline-none dark:border-[#57534E] dark:bg-[#292420] dark:text-[#F5F5F4]"
            />
          </div>
          <div>
            <label className="mb-1 block text-xs font-semibold text-[#57534E] dark:text-[#A8A29E]">
              Note
            </label>
            <textarea
              rows={2}
              value={notes}
              onChange={(e) => setNotes(e.target.value)}
              className="w-full rounded-lg border border-[#A8A29E]/60 bg-[#FAF9F6] px-3 py-2 text-sm text-[#1C1917] focus:border-[#EA580C] focus:outline-none dark:border-[#57534E] dark:bg-[#292420] dark:text-[#F5F5F4]"
            />
          </div>

          <div className="flex items-center justify-between gap-2 rounded-xl border border-[#A8A29E]/45 bg-[#F1EFEA] p-2.5 dark:border-[#57534E]/60 dark:bg-[#292420]">
            <div className="inline-flex rounded-lg bg-[#FAF9F6] p-0.5 dark:bg-[#1E1B18]">
              {([1, 2] as PlanIndex[]).map((idx) => {
                const selected = planIndex === idx;
                return (
                  <button
                    key={idx}
                    type="button"
                    onClick={() => {
                      if (idx !== planIndex) {
                        setPlanIndex(idx);
                        setPlanParams(null);
                        setPlanFromParams(null);
                      }
                    }}
                    className={`inline-flex items-center gap-1 rounded-md px-2.5 py-1 text-xs ${
                      selected
                        ? 'border border-[#DC2626]/60 bg-white font-bold text-[#DC2626] dark:bg-[#292420] dark:text-[#FCA5A5]'
                        : 'text-[#57534E] dark:text-[#A8A29E]'
                    }`}
                  >
                    {selected && <Check className="h-3 w-3 stroke-[2.75]" />}
                    <span>PLAN {idx}</span>
                  </button>
                );
              })}
            </div>

            <button
              type="button"
              onClick={() => onEditPlanPosition(buildUpdated())}
              className="inline-flex h-8 items-center gap-1 rounded-lg bg-[#EA580C] px-2.5 text-xs font-bold text-white hover:bg-[#D44E0A]"
            >
              <Crosshair className="h-3.5 w-3.5" />
              <span>Posiziona</span>
            </button>
          </div>
        </div>

        <div className="mt-5 flex justify-end gap-2">
          <button
            type="button"
            onClick={onDismiss}
            className="h-10 rounded-lg px-4 text-sm font-semibold text-[#57534E] hover:bg-[#E5E2DC] dark:text-[#A8A29E] dark:hover:bg-[#332D28]"
          >
            Annulla
          </button>
          <button
            type="button"
            onClick={() => onSave(buildUpdated())}
            className="h-10 rounded-lg bg-[#EA580C] px-4 text-sm font-bold text-white hover:bg-[#D44E0A] dark:bg-[#FB923C] dark:text-[#2B1204]"
          >
            Salva
          </button>
        </div>
      </div>
    </div>
  );
}
