import { useState } from 'react';
import {
  CheckCircle2,
  FolderOpen,
  Pencil,
  PlusCircle,
  Trash2,
} from 'lucide-react';
import { ProjectStatus } from '../types/survey';

interface ProjectsBottomBarProps {
  projectTitle: string;
  projectStatus: ProjectStatus;
  savedProjectsCount: number;
  onFinishProject: () => void;
  onNewProject: () => void;
  onEditOrOpenProjects: () => void;
  onDeleteCurrentProject: () => void;
}

export function ProjectsBottomBar({
  projectTitle,
  projectStatus,
  savedProjectsCount,
  onFinishProject,
  onNewProject,
  onEditOrOpenProjects,
  onDeleteCurrentProject,
}: ProjectsBottomBarProps) {
  const [showDeleteConfirm, setShowDeleteConfirm] = useState(false);

  return (
    <section
      aria-label="Gestione progetto"
      className="rounded-[16px] border border-[#A8A29E]/45 bg-[#FAF9F6] p-2 lg:rounded-[18px] lg:p-4 dark:border-[#57534E]/60 dark:bg-[#1E1B18]"
    >
      <div className="hidden flex-wrap items-center justify-between gap-2 pb-3 lg:flex">
        <div className="min-w-0">
          <h2 className="text-[13px] font-bold tracking-wide text-[#57534E] dark:text-[#A8A29E]">
            Gestione progetto ({savedProjectsCount} in memoria)
          </h2>
          <p className="truncate text-xs text-[#57534E] dark:text-[#A8A29E]">
            {projectTitle.trim() || 'Progetto corrente'} ·{' '}
            <span
              className={
                projectStatus === 'CLOSED'
                  ? 'font-bold text-[#DC2626] dark:text-[#FCA5A5]'
                  : 'font-bold text-[#1D6F42] dark:text-[#4ADE80]'
              }
            >
              {projectStatus === 'CLOSED' ? 'Chiuso' : 'Attivo'}
            </span>
          </p>
        </div>

        <button
          type="button"
          onClick={onEditOrOpenProjects}
          className="inline-flex h-9 items-center gap-1.5 rounded-lg border border-[#A8A29E]/55 bg-[#F1EFEA] px-3 text-xs font-bold text-[#1C1917] whitespace-nowrap transition-colors hover:bg-[#E5E2DC] dark:border-[#57534E] dark:bg-[#292420] dark:text-[#F5F5F4] dark:hover:bg-[#332D28]"
        >
          <FolderOpen className="h-3.5 w-3.5 text-[#EA580C] dark:text-[#FB923C]" />
          <span>Archivio ({savedProjectsCount})</span>
        </button>
      </div>

      <div className="grid grid-cols-4 gap-1.5 lg:gap-2.5">
        <button
          type="button"
          onClick={onFinishProject}
          disabled={projectStatus === 'CLOSED'}
          className="flex h-9 items-center justify-center gap-1 rounded-[10px] bg-[#1D6F42] px-1.5 text-[11px] font-bold text-white whitespace-nowrap transition-colors hover:bg-[#165A34] disabled:cursor-not-allowed disabled:opacity-50 lg:h-12 lg:gap-1.5 lg:rounded-[12px] lg:px-3 lg:text-xs"
        >
          <CheckCircle2 className="h-3.5 w-3.5 shrink-0 lg:h-4 lg:w-4" />
          <span className="lg:hidden">{projectStatus === 'CLOSED' ? 'Chiuso' : 'Fine'}</span>
          <span className="hidden lg:inline">
            {projectStatus === 'CLOSED' ? 'Chiuso' : 'Fine progetto'}
          </span>
        </button>

        <button
          type="button"
          onClick={onNewProject}
          className="flex h-9 items-center justify-center gap-1 rounded-[10px] bg-[#EA580C] px-1.5 text-[11px] font-bold text-white whitespace-nowrap transition-colors hover:bg-[#D44E0A] lg:h-12 lg:gap-1.5 lg:rounded-[12px] lg:px-3 lg:text-xs dark:bg-[#FB923C] dark:text-[#2B1204]"
        >
          <PlusCircle className="h-3.5 w-3.5 shrink-0 lg:h-4 lg:w-4" />
          <span className="lg:hidden">Nuovo</span>
          <span className="hidden lg:inline">Nuovo progetto</span>
        </button>

        <button
          type="button"
          onClick={onEditOrOpenProjects}
          className="flex h-9 items-center justify-center gap-1 rounded-[10px] border border-[#A8A29E]/60 bg-[#F1EFEA] px-1.5 text-[11px] font-bold text-[#1C1917] whitespace-nowrap transition-colors hover:bg-[#E5E2DC] lg:h-12 lg:gap-1.5 lg:rounded-[12px] lg:px-3 lg:text-xs dark:border-[#57534E] dark:bg-[#292420] dark:text-[#F5F5F4] dark:hover:bg-[#332D28]"
        >
          <Pencil className="h-3.5 w-3.5 shrink-0 text-[#EA580C] lg:h-4 lg:w-4 dark:text-[#FB923C]" />
          <span>Modifica</span>
        </button>

        <button
          type="button"
          onClick={() => setShowDeleteConfirm(true)}
          className="flex h-9 items-center justify-center gap-1 rounded-[10px] border border-[#DC2626]/60 bg-transparent px-1.5 text-[11px] font-bold text-[#DC2626] whitespace-nowrap transition-colors hover:bg-[#DC2626]/10 lg:h-12 lg:gap-1.5 lg:rounded-[12px] lg:px-3 lg:text-xs dark:border-[#F87171]/60 dark:text-[#F87171]"
        >
          <Trash2 className="h-3.5 w-3.5 shrink-0 lg:h-4 lg:w-4" />
          <span>Elimina</span>
        </button>
      </div>

      {showDeleteConfirm && (
        <div
          role="dialog"
          aria-modal="true"
          aria-labelledby="delete-project-dialog-title"
          className="fixed inset-0 z-50 flex items-center justify-center bg-black/60 p-4"
        >
          <div className="w-full max-w-md rounded-2xl border border-[#A8A29E]/40 bg-[#FAF9F6] p-5 dark:border-[#57534E] dark:bg-[#1E1B18]">
            <h3
              id="delete-project-dialog-title"
              className="text-lg font-bold text-[#1C1917] dark:text-[#F5F5F4]"
            >
              Eliminare questo progetto?
            </h3>
            <p className="mt-2 text-sm text-[#57534E] dark:text-[#A8A29E]">
              Il progetto &quot;{projectTitle.trim() || 'Senza nome'}&quot;, le sue
              planimetrie e tutti i suoi punti verranno eliminati definitivamente.
            </p>
            <div className="mt-5 flex justify-end gap-2">
              <button
                type="button"
                onClick={() => setShowDeleteConfirm(false)}
                className="h-10 rounded-lg px-4 text-sm font-semibold text-[#57534E] hover:bg-[#E5E2DC] dark:text-[#A8A29E] dark:hover:bg-[#332D28]"
              >
                Annulla
              </button>
              <button
                type="button"
                onClick={() => {
                  setShowDeleteConfirm(false);
                  onDeleteCurrentProject();
                }}
                className="h-10 rounded-lg bg-[#DC2626] px-4 text-sm font-bold text-white hover:bg-[#B91C1C]"
              >
                Sì, elimina
              </button>
            </div>
          </div>
        </div>
      )}
    </section>
  );
}
