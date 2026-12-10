import { useEffect, useState } from 'react';
import {
  AlertCircle,
  CheckCircle2,
  Clock,
  Cloud,
  Download,
  FileCode2,
  FileJson,
  FileSpreadsheet,
  FileText,
  FolderArchive,
  FolderOpen,
  HardDrive,
  Lock,
  LockOpen,
  PlusCircle,
  Trash2,
  X,
} from 'lucide-react';
import { ExportFormat, SurveyProject } from '../types/survey';

interface ProjectsManagerModalProps {
  projects: SurveyProject[];
  activeProjectId: string;
  pointCountsByProject: Record<string, number>;
  isExporting?: boolean;
  onSelectProject: (projectId: string, unlockIfClosed?: boolean) => void;
  onExportProject: (projectId: string, format: ExportFormat) => void;
  onCreateNewProject: () => void;
  onDeleteProject: (projectId: string) => void;
  onClose: () => void;
}

const ARCHIVE_EXPORT_FORMATS: {
  format: ExportFormat;
  label: string;
  title: string;
  className: string;
  Icon: typeof FileSpreadsheet;
}[] = [
  {
    format: 'XLSX',
    label: 'Excel (.xlsx)',
    title: 'Scarica tabella Excel con foto incorporate nelle celle',
    className: 'bg-[#1D6F42] text-white hover:bg-[#165A34]',
    Icon: FileSpreadsheet,
  },
  {
    format: 'CSV',
    label: 'CSV',
    title: 'Scarica dati tabellari CSV',
    className: 'bg-[#44403C] text-white hover:bg-[#292524]',
    Icon: FileText,
  },
  {
    format: 'JSON',
    label: 'JSON',
    title: 'Scarica struttura completa JSON',
    className: 'bg-[#0F766E] text-white hover:bg-[#115E59]',
    Icon: FileJson,
  },
  {
    format: 'PYTHON',
    label: 'Script (.py)',
    title: 'Scarica script Python per analisi ed estrazione',
    className: 'bg-[#2563EB] text-white hover:bg-[#1D4ED8]',
    Icon: FileCode2,
  },
  {
    format: 'ZIP',
    label: 'ZIP Completo',
    title: 'Scarica archivio ZIP con Excel, CSV, JSON, script .py, foto e planimetrie',
    className:
      'bg-[#EA580C] text-white hover:bg-[#D44E0A] dark:bg-[#FB923C] dark:text-[#2B1204]',
    Icon: FolderArchive,
  },
];

export function ProjectsManagerModal({
  projects,
  activeProjectId,
  pointCountsByProject,
  isExporting = false,
  onSelectProject,
  onExportProject,
  onCreateNewProject,
  onDeleteProject,
  onClose,
}: ProjectsManagerModalProps) {
  const [confirmDeleteId, setConfirmDeleteId] = useState<string | null>(null);

  useEffect(() => {
    const onKeyDown = (e: KeyboardEvent) => {
      if (e.key === 'Escape') onClose();
    };
    window.addEventListener('keydown', onKeyDown);
    return () => window.removeEventListener('keydown', onKeyDown);
  }, [onClose]);

  const formatDate = (raw: string, fallbackMillis: number) => {
    if (raw.trim()) return raw.replace('T', ' ');
    const d = new Date(fallbackMillis);
    return d.toLocaleDateString('it-IT', {
      day: '2-digit',
      month: '2-digit',
      year: 'numeric',
      hour: '2-digit',
      minute: '2-digit',
    });
  };

  return (
    <div
      role="dialog"
      aria-modal="true"
      aria-label="Archivio progetti in memoria"
      onClick={onClose}
      className="fixed inset-0 z-50 flex items-center justify-center bg-black/60 p-4 backdrop-blur-xs"
    >
      <div
        onClick={(e) => e.stopPropagation()}
        className="flex max-h-[88vh] w-full max-w-2xl flex-col overflow-hidden rounded-[20px] border border-[#A8A29E]/50 bg-[#FAF9F6] text-[#1C1917] shadow-2xl dark:border-[#57534E] dark:bg-[#1E1B18] dark:text-[#F5F5F4]"
      >
        <div className="flex items-center justify-between border-b border-[#A8A29E]/35 px-4 py-3.5 dark:border-[#57534E]/60">
          <div className="flex items-center gap-2">
            <FolderOpen className="h-5 w-5 text-[#EA580C] dark:text-[#FB923C]" />
            <div>
              <h2 className="text-base font-extrabold">Archivio progetti in memoria</h2>
              <p className="text-xs text-[#57534E] dark:text-[#A8A29E]">
                Riapri un rilievo o scarica Excel (con foto nelle celle), CSV, JSON, script Python e ZIP
              </p>
            </div>
          </div>
          <button
            type="button"
            onClick={onClose}
            aria-label="Chiudi elenco progetti"
            className="flex h-10 w-10 items-center justify-center rounded-xl text-[#57534E] hover:bg-[#ECEAE6] dark:text-[#A8A29E] dark:hover:bg-[#292420]"
          >
            <X className="h-5 w-5" />
          </button>
        </div>

        <div className="min-h-0 flex-1 space-y-2.5 overflow-y-auto p-4">
          {projects.map((proj) => {
            const isCurrent = proj.id === activeProjectId;
            const ptsCount = pointCountsByProject[proj.id] ?? 0;
            const isInterno = proj.surveyMode === 'INTERNO_PLANIMETRICO';
            const roomsCount = proj.internalData?.rooms.length ?? 0;
            const wallsCount =
              proj.internalData?.rooms.reduce((s, r) => s + r.walls.length, 0) ?? 0;
            const title = proj.projectTitle.trim() || 'Progetto senza nome';
            const hasP1 = Boolean(proj.plan1ImgPath);
            const hasP2 = Boolean(proj.plan2ImgPath);
            const canDownload = isInterno
              ? roomsCount > 0 || hasP1 || hasP2
              : ptsCount > 0 || hasP1 || hasP2;

            return (
              <div
                key={proj.id}
                className={`rounded-[14px] border p-3.5 transition-colors ${
                  isCurrent
                    ? 'border-[#EA580C] bg-[#F1EFEA] dark:border-[#FB923C] dark:bg-[#292420]'
                    : 'border-[#A8A29E]/45 bg-[#FAF9F6] dark:border-[#57534E]/60 dark:bg-[#24201C]'
                }`}
              >
                <div className="flex items-start justify-between gap-2">
                  <div className="min-w-0 flex-1">
                    <div className="flex flex-wrap items-center gap-1.5">
                      <h3 className="truncate text-sm font-extrabold">{title}</h3>
                      <span
                        className={`rounded-md px-1.5 py-0.5 text-[10px] font-bold ${
                          isInterno
                            ? 'bg-[#1D6F42]/12 text-[#1D6F42] dark:text-[#4ADE80]'
                            : 'bg-[#EA580C]/12 text-[#EA580C] dark:text-[#FB923C]'
                        }`}
                      >
                        {isInterno ? 'Interno' : 'Esterno'}
                      </span>
                      {isCurrent && (
                        <span className="inline-flex items-center gap-1 text-[11px] font-bold text-[#EA580C] dark:text-[#FB923C]">
                          <CheckCircle2 className="h-3.5 w-3.5" />
                          <span>Aperto ora</span>
                        </span>
                      )}
                    </div>

                    <div className="mt-1 flex flex-wrap items-center gap-x-2 gap-y-0.5 text-xs text-[#57534E] dark:text-[#A8A29E]">
                      <span className="font-mono tabular-nums">
                        {formatDate(proj.surveyDateTime, proj.createdAtMillis)}
                      </span>
                      <span aria-hidden="true">·</span>
                      <span className="font-mono font-bold tabular-nums">
                        {isInterno
                          ? `${roomsCount} ${roomsCount === 1 ? 'vano' : 'vani'} · ${wallsCount} pareti`
                          : `${ptsCount} ${ptsCount === 1 ? 'punto' : 'punti'}`}
                      </span>
                      <span aria-hidden="true">·</span>
                      <span
                        className={`inline-flex items-center gap-1 font-semibold ${
                          proj.status === 'CLOSED'
                            ? 'text-[#DC2626] dark:text-[#FCA5A5]'
                            : 'text-[#1D6F42] dark:text-[#4ADE80]'
                        }`}
                      >
                        {proj.status === 'CLOSED' ? (
                          <Lock className="h-3 w-3" />
                        ) : (
                          <LockOpen className="h-3 w-3" />
                        )}
                        {proj.status === 'CLOSED' ? 'Chiuso' : 'Attivo'}
                      </span>
                      {(hasP1 || hasP2) && (
                        <>
                          <span aria-hidden="true">·</span>
                          <span>
                            {[hasP1 ? 'Plan 1' : '', hasP2 ? 'Plan 2' : '']
                              .filter(Boolean)
                              .join(' + ')}
                          </span>
                        </>
                      )}
                      <span aria-hidden="true">·</span>
                      <span
                        title={proj.lastSyncError || undefined}
                        className={`inline-flex items-center gap-1 font-semibold ${
                          proj.syncStatus === 'SYNCED'
                            ? 'text-[#1D6F42] dark:text-[#4ADE80]'
                            : proj.syncStatus === 'PENDING'
                              ? 'text-[#D97706] dark:text-[#FBBF24]'
                              : proj.syncStatus === 'ERROR'
                                ? 'text-[#DC2626] dark:text-[#F87171]'
                                : 'text-[#57534E] dark:text-[#A8A29E]'
                        }`}
                      >
                        {proj.syncStatus === 'SYNCED' ? (
                          <>
                            <Cloud className="h-3 w-3" />
                            <span>Sincronizzato</span>
                          </>
                        ) : proj.syncStatus === 'PENDING' ? (
                          <>
                            <Clock className="h-3 w-3" />
                            <span>In coda cloud</span>
                          </>
                        ) : proj.syncStatus === 'ERROR' ? (
                          <>
                            <AlertCircle className="h-3 w-3" />
                            <span>Errore sync</span>
                          </>
                        ) : (
                          <>
                            <HardDrive className="h-3 w-3" />
                            <span>Solo locale</span>
                          </>
                        )}
                      </span>
                    </div>
                  </div>

                  {confirmDeleteId === proj.id ? (
                    <div className="flex shrink-0 items-center gap-1">
                      <button
                        type="button"
                        onClick={() => setConfirmDeleteId(null)}
                        className="h-9 rounded-lg px-2.5 text-xs font-semibold text-[#57534E] hover:bg-[#E5E2DC] dark:text-[#A8A29E] dark:hover:bg-[#332D28]"
                      >
                        Annulla
                      </button>
                      <button
                        type="button"
                        onClick={() => {
                          setConfirmDeleteId(null);
                          onDeleteProject(proj.id);
                        }}
                        className="h-9 rounded-lg bg-[#DC2626] px-2.5 text-xs font-bold text-white hover:bg-[#B91C1C]"
                      >
                        Conferma
                      </button>
                    </div>
                  ) : (
                    <button
                      type="button"
                      onClick={() => setConfirmDeleteId(proj.id)}
                      aria-label={`Elimina ${title}`}
                      title={`Elimina ${title}`}
                      className="flex h-9 w-9 shrink-0 items-center justify-center rounded-lg text-[#DC2626] transition-colors hover:bg-[#DC2626]/10 dark:text-[#F87171]"
                    >
                      <Trash2 className="h-4 w-4" />
                    </button>
                  )}
                </div>

                {/* Download all formats directly from Archive */}
                <div className="mt-3 rounded-xl border border-[#A8A29E]/35 bg-[#FAF9F6]/75 p-2.5 dark:border-[#57534E]/50 dark:bg-[#1E1B18]/75">
                  <div className="mb-1.5 flex items-center gap-1.5 text-[11px] font-bold text-[#57534E] dark:text-[#A8A29E]">
                    <Download className="h-3.5 w-3.5 text-[#EA580C] dark:text-[#FB923C]" />
                    <span>
                      {canDownload
                        ? 'Scarica dati, Excel con foto o script Python:'
                        : 'Aggiungi almeno un punto o planimetria per scaricare'}
                    </span>
                  </div>
                  <div className="flex flex-wrap gap-1.5">
                    {ARCHIVE_EXPORT_FORMATS.map(
                      ({ format, label, title: btnTitle, className, Icon }) => (
                        <button
                          key={format}
                          type="button"
                          disabled={!canDownload || isExporting}
                          onClick={() => onExportProject(proj.id, format)}
                          title={btnTitle}
                          className={`inline-flex h-9 items-center gap-1.5 rounded-lg px-2.5 text-[11px] font-bold whitespace-nowrap transition-colors disabled:cursor-not-allowed disabled:opacity-40 ${className}`}
                        >
                          <Icon className="h-3.5 w-3.5 shrink-0" />
                          <span>{label}</span>
                        </button>
                      ),
                    )}
                  </div>
                </div>

                <div className="mt-2.5 flex flex-wrap items-center gap-2">
                  <button
                    type="button"
                    onClick={() => {
                      onSelectProject(proj.id, false);
                      onClose();
                    }}
                    className="h-9 rounded-lg border border-[#A8A29E]/55 bg-[#FAF9F6] px-3 text-xs font-bold text-[#1C1917] transition-colors hover:bg-[#E5E2DC] dark:border-[#57534E] dark:bg-[#1E1B18] dark:text-[#F5F5F4] dark:hover:bg-[#332D28]"
                  >
                    {isCurrent ? 'Visualizza corrente' : 'Apri progetto'}
                  </button>

                  {proj.status === 'CLOSED' && (
                    <button
                      type="button"
                      onClick={() => {
                        onSelectProject(proj.id, true);
                        onClose();
                      }}
                      className="h-9 rounded-lg bg-[#EA580C] px-3 text-xs font-bold text-white transition-colors hover:bg-[#D44E0A] dark:bg-[#FB923C] dark:text-[#2B1204]"
                    >
                      Riapri e modifica
                    </button>
                  )}
                </div>
              </div>
            );
          })}
        </div>

        <div className="border-t border-[#A8A29E]/35 p-3.5 dark:border-[#57534E]/60">
          <button
            type="button"
            onClick={() => {
              onCreateNewProject();
              onClose();
            }}
            className="flex h-11 w-full items-center justify-center gap-2 rounded-xl bg-[#6E8B6B] px-4 text-sm font-bold text-white transition-colors hover:bg-[#5E785B] dark:bg-[#8CAE88] dark:text-[#142414]"
          >
            <PlusCircle className="h-4 w-4" />
            <span>Crea Nuovo Progetto</span>
          </button>
        </div>
      </div>
    </div>
  );
}
