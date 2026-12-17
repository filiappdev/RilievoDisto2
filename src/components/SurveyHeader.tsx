import { useEffect, useRef, useState } from 'react';
import {
  CalendarClock,
  Camera,
  Check,
  CheckCircle2,
  ChevronDown,
  CloudOff,
  Download,
  DraftingCompass,
  FolderOpen,
  Image as ImageIcon,
  LocateFixed,
  Lock,
  LogOut,
  MapPin,
  Moon,
  RefreshCw,
  Settings,
  Sun,
  User as UserIcon,
  WifiOff,
  X,
} from 'lucide-react';
import leicaBadgeImg from '../assets/images/leica_camera_executive_icon_1797498699627.jpg';
import {
  DistoModel,
  PhotoSource,
  ProjectStatus,
  SurveyMode,
} from '../types/survey';

export interface HeaderUserProfile {
  email: string | null;
  displayName: string | null;
  photoURL: string | null;
  uid?: string;
}

interface SurveyToolbarProps {
  projectTitle: string;
  surveyMode: SurveyMode;
  distoModel: DistoModel;
  isDarkTheme: boolean;
  user: HeaderUserProfile | null;
  isAuthBusy: boolean;
  isOnline?: boolean;
  isSyncing?: boolean;
  isWide?: boolean;
  onToggleTheme: () => void;
  onSignIn: () => void;
  onSignOut: () => void;
  onOpenSettings: () => void;
}

export function SurveyToolbar({
  projectTitle,
  surveyMode,
  distoModel,
  isDarkTheme,
  user,
  isAuthBusy,
  isOnline = true,
  isSyncing = false,
  isWide = false,
  onToggleTheme,
  onSignIn,
  onSignOut,
  onOpenSettings,
}: SurveyToolbarProps) {
  const [badgeImgFailed, setBadgeImgFailed] = useState(false);
  const [avatarFailed, setAvatarFailed] = useState(false);
  const [menuOpen, setMenuOpen] = useState(false);
  const menuContainerRef = useRef<HTMLDivElement | null>(null);

  useEffect(() => {
    setAvatarFailed(false);
  }, [user?.photoURL]);

  useEffect(() => {
    if (!menuOpen) return;
    const handlePointerDown = (e: MouseEvent) => {
      if (
        menuContainerRef.current &&
        !menuContainerRef.current.contains(e.target as Node)
      ) {
        setMenuOpen(false);
      }
    };
    const handleKeyDown = (e: KeyboardEvent) => {
      if (e.key === 'Escape') setMenuOpen(false);
    };
    window.addEventListener('mousedown', handlePointerDown);
    window.addEventListener('keydown', handleKeyDown);
    return () => {
      window.removeEventListener('mousedown', handlePointerDown);
      window.removeEventListener('keydown', handleKeyDown);
    };
  }, [menuOpen]);

  const userLabel =
    user?.displayName?.trim().split(/\s+/)[0] ||
    user?.email?.split('@')[0] ||
    'Account';

  const modeLabel =
    surveyMode === 'INTERNO_PLANIMETRICO' ? 'Interno' : 'Esterno';
  const distoLabel = distoModel === 'CLASSIC' ? 'Classic' : 'D5';
  const subtitleText = projectTitle.trim()
    ? `${projectTitle.trim()} · ${modeLabel} · ${distoLabel}`
    : `Rilievo ${modeLabel} · ${distoLabel}`;

  return (
    <header className="sticky top-0 z-30 w-full bg-[#1C1E22] text-white shadow-[0_2px_10px_rgba(0,0,0,0.28)] safe-area-top">
      <div
        className={`mx-auto flex min-h-[56px] w-full items-center gap-2.5 py-1.5 pl-[max(0.75rem,env(safe-area-inset-left))] pr-[max(0.75rem,env(safe-area-inset-right))] ${
          isWide ? 'max-w-[1160px]' : 'max-w-[600px]'
        }`}
      >
        <div className="relative flex h-9 w-9 shrink-0 items-center justify-center overflow-hidden rounded-full border-[1.5px] border-white/85 bg-white shadow-[0_2px_8px_rgba(227,6,19,0.35)]">
          {!badgeImgFailed ? (
            <img
              src={leicaBadgeImg}
              alt="Badge Rilievo Disto"
              referrerPolicy="no-referrer"
              onError={() => setBadgeImgFailed(true)}
              className="h-full w-full scale-[1.06] object-contain"
            />
          ) : (
            <span className="font-serif text-[11px] font-bold italic tracking-tight text-[#E30613]">
              Leica
            </span>
          )}
        </div>

        <div className="flex min-w-0 flex-1 flex-col">
          <div className="flex items-center gap-1.5">
            <h1 className="truncate text-[17px] leading-tight font-extrabold tracking-tight text-white">
              Rilievo Disto
            </h1>
            {!isOnline && (
              <span
                title="Modalità offline"
                className="inline-flex items-center gap-0.5 rounded-full bg-[#D97706]/25 px-1.5 py-0.5 text-[10px] font-bold text-[#FBBF24]"
              >
                <WifiOff className="h-2.5 w-2.5" />
                <span>Offline</span>
              </span>
            )}
            {isOnline && isSyncing && (
              <RefreshCw
                aria-label="Sincronizzazione in corso"
                className="h-3 w-3 shrink-0 animate-spin text-[#FB923C]"
              />
            )}
          </div>
          <p className="truncate text-[11px] leading-tight text-[#D6D3D1]">
            {subtitleText}
          </p>
        </div>

        <div className="flex shrink-0 items-center gap-0.5">
          {user ? (
            <div ref={menuContainerRef} className="relative">
              <button
                type="button"
                onClick={() => setMenuOpen((prev) => !prev)}
                aria-expanded={menuOpen}
                aria-haspopup="menu"
                title={user.email ? `Account Google: ${user.email}` : 'Account Google'}
                className="flex h-10 items-center gap-1.5 rounded-full border border-white/15 bg-[#26282C] pr-2 pl-1.5 text-xs font-semibold text-white whitespace-nowrap transition-transform active:scale-95 hover:bg-[#32353B] focus-visible:outline-2 focus-visible:outline-offset-2 focus-visible:outline-[#FB923C]"
              >
                <div className="relative flex h-6 w-6 shrink-0 items-center justify-center overflow-hidden rounded-full bg-[#EA580C] text-white">
                  {user.photoURL && !avatarFailed ? (
                    <img
                      src={user.photoURL}
                      alt={userLabel}
                      referrerPolicy="no-referrer"
                      onError={() => setAvatarFailed(true)}
                      className="h-full w-full object-cover"
                    />
                  ) : (
                    <UserIcon className="h-3.5 w-3.5" />
                  )}
                  <span
                    aria-hidden="true"
                    className="absolute right-0 bottom-0 h-2 w-2 rounded-full bg-[#22C55E] ring-1 ring-[#1C1E22]"
                  />
                </div>
                <span className="hidden max-w-[100px] truncate sm:inline">
                  {userLabel}
                </span>
                <ChevronDown className="h-3.5 w-3.5 shrink-0 text-[#D6D3D1]" />
              </button>

              {menuOpen && (
                <div
                  role="menu"
                  className="absolute top-12 right-0 z-50 w-64 max-w-[calc(100vw-1.5rem)] rounded-2xl border border-[#A8A29E]/50 bg-[#FAF9F6] p-2 text-[#1C1917] shadow-2xl dark:border-[#57534E] dark:bg-[#292420] dark:text-[#F5F5F4]"
                >
                  <div className="flex items-center gap-2.5 rounded-xl bg-[#F1EFEA] px-3 py-2.5 dark:bg-[#1E1B18]">
                    <div className="flex h-9 w-9 shrink-0 items-center justify-center overflow-hidden rounded-full bg-[#EA580C] text-white">
                      {user.photoURL && !avatarFailed ? (
                        <img
                          src={user.photoURL}
                          alt={userLabel}
                          referrerPolicy="no-referrer"
                          className="h-full w-full object-cover"
                        />
                      ) : (
                        <UserIcon className="h-5 w-5" />
                      )}
                    </div>
                    <div className="min-w-0 flex-1">
                      <p className="truncate text-xs font-bold">
                        {user.displayName || userLabel}
                      </p>
                      {user.email && (
                        <p className="truncate text-[11px] text-[#57534E] dark:text-[#A8A29E]">
                          {user.email}
                        </p>
                      )}
                      <div className="mt-0.5 flex items-center gap-1 text-[10px] font-semibold text-[#1D6F42] dark:text-[#4ADE80]">
                        <CheckCircle2 className="h-3 w-3 shrink-0" />
                        <span>Google Cloud attivo</span>
                      </div>
                    </div>
                  </div>

                  <div className="mt-1.5 space-y-1">
                    <button
                      type="button"
                      role="menuitem"
                      onClick={() => {
                        setMenuOpen(false);
                        onOpenSettings();
                      }}
                      className="flex w-full items-center gap-2.5 rounded-xl px-3 py-2.5 text-left text-xs font-semibold transition-colors hover:bg-[#ECEAE6] dark:hover:bg-[#332D28]"
                    >
                      <Settings className="h-4 w-4 text-[#57534E] dark:text-[#A8A29E]" />
                      <span>Impostazioni e versione</span>
                    </button>

                    <button
                      type="button"
                      role="menuitem"
                      disabled={isAuthBusy}
                      onClick={() => {
                        setMenuOpen(false);
                        onSignIn();
                      }}
                      className="flex w-full items-center gap-2.5 rounded-xl px-3 py-2.5 text-left text-xs font-semibold transition-colors hover:bg-[#ECEAE6] disabled:opacity-50 dark:hover:bg-[#332D28]"
                    >
                      <RefreshCw className="h-4 w-4 text-[#57534E] dark:text-[#A8A29E]" />
                      <span>Cambia account Google</span>
                    </button>

                    <button
                      type="button"
                      role="menuitem"
                      onClick={() => {
                        setMenuOpen(false);
                        onSignOut();
                      }}
                      className="flex w-full items-center gap-2.5 rounded-xl px-3 py-2.5 text-left text-xs font-semibold text-[#DC2626] transition-colors hover:bg-[#DC2626]/10 dark:text-[#F87171]"
                    >
                      <LogOut className="h-4 w-4" />
                      <span>Disconnetti</span>
                    </button>
                  </div>
                </div>
              )}
            </div>
          ) : (
            <button
              type="button"
              onClick={onSignIn}
              disabled={isAuthBusy}
              title="Accedi con account Google"
              aria-label="Accedi con Google"
              className="flex h-9 items-center gap-1.5 rounded-full border border-white/20 bg-[#26282C] px-2.5 text-[11px] font-semibold text-white whitespace-nowrap transition-transform active:scale-95 hover:bg-[#32353B] disabled:opacity-60 focus-visible:outline-2 focus-visible:outline-offset-2 focus-visible:outline-[#FB923C]"
            >
              <span className="flex h-5 w-5 shrink-0 items-center justify-center rounded-full bg-white/15">
                {isAuthBusy ? (
                  <RefreshCw className="h-3 w-3 animate-spin" />
                ) : (
                  <UserIcon className="h-3 w-3" />
                )}
              </span>
              <span>{isAuthBusy ? 'Accesso...' : 'Accedi'}</span>
            </button>
          )}

          <button
            type="button"
            onClick={onOpenSettings}
            aria-label="Impostazioni account e versione app"
            title="Impostazioni e versione app"
            className="flex h-10 w-10 shrink-0 items-center justify-center rounded-full text-white/90 transition-transform active:scale-95 active:bg-white/15 hover:bg-white/10 focus-visible:outline-2 focus-visible:outline-offset-2 focus-visible:outline-[#FB923C]"
          >
            <Settings className="h-5 w-5" />
          </button>

          <button
            type="button"
            onClick={onToggleTheme}
            aria-label={isDarkTheme ? 'Attiva tema chiaro' : 'Attiva tema scuro'}
            title={isDarkTheme ? 'Tema chiaro' : 'Tema scuro'}
            className="flex h-10 w-10 shrink-0 items-center justify-center rounded-full text-white/90 transition-transform active:scale-95 active:bg-white/15 hover:bg-white/10 focus-visible:outline-2 focus-visible:outline-offset-2 focus-visible:outline-[#FB923C]"
          >
            {isDarkTheme ? (
              <Sun className="h-5 w-5" />
            ) : (
              <Moon className="h-5 w-5" />
            )}
          </button>
        </div>
      </div>

      {/* Thin Leica dual accent bar (gold hairline + signature Leica red edge) */}
      <div aria-hidden="true" className="w-full">
        <div className="h-[1.5px] w-full bg-[#FACC15]/85" />
        <div className="h-[2.5px] w-full bg-[#E30613]" />
      </div>
    </header>
  );
}

interface SurveyHeaderProps {
  projectTitle: string;
  projectStatus: ProjectStatus;
  surveyMode: SurveyMode;
  savedProjectsCount: number;
  surveyDateTime: string;
  startCoordinates: string;
  isLocating: boolean;
  distoModel: DistoModel;
  photoSource: PhotoSource;
  plan1ImgPath: string | null;
  plan2ImgPath: string | null;
  user: HeaderUserProfile | null;
  isOnline?: boolean;
  pendingSyncCount?: number;
  isSyncing?: boolean;
  canInstallPwa?: boolean;
  onInstallPwa?: () => void;
  onSyncNow?: () => void;
  onProjectTitleChanged: (title: string) => void;
  onSurveyModeChanged: (mode: SurveyMode) => void;
  onSurveyDateTimeChanged: (dateTime: string) => void;
  onRefreshSurveyDateTime: () => void;
  onStartCoordinatesChanged: (coords: string) => void;
  onCaptureCoordinates: () => void;
  onDistoModelChanged: (model: DistoModel) => void;
  onPhotoSourceChanged: (source: PhotoSource) => void;
  onCapturePlan: (planNumber: 1 | 2) => void;
  onRemovePlan: (planNumber: 1 | 2) => void;
  onPreviewPhoto: (path: string, title: string) => void;
  onUnlockProject: () => void;
  onOpenProjectsManager: () => void;
}

export function SurveyHeader({
  projectTitle,
  projectStatus,
  surveyMode,
  savedProjectsCount,
  surveyDateTime,
  startCoordinates,
  isLocating,
  distoModel,
  photoSource,
  plan1ImgPath,
  plan2ImgPath,
  user,
  isOnline = true,
  pendingSyncCount = 0,
  isSyncing = false,
  canInstallPwa = false,
  onInstallPwa,
  onSyncNow,
  onProjectTitleChanged,
  onSurveyModeChanged,
  onSurveyDateTimeChanged,
  onRefreshSurveyDateTime,
  onStartCoordinatesChanged,
  onCaptureCoordinates,
  onDistoModelChanged,
  onPhotoSourceChanged,
  onCapturePlan,
  onRemovePlan,
  onPreviewPhoto,
  onUnlockProject,
  onOpenProjectsManager,
}: SurveyHeaderProps) {
  const [mobileDetailsOpen, setMobileDetailsOpen] = useState(false);
  const isClosed = projectStatus === 'CLOSED';
  const loadedPlansCount = (plan1ImgPath ? 1 : 0) + (plan2ImgPath ? 1 : 0);

  return (
    <section className="rounded-[16px] border border-[#A8A29E]/45 bg-[#FAF9F6] shadow-xs dark:border-[#57534E]/60 dark:bg-[#1E1B18]">
      {/* Collapsible cantiere / mode / instrument strip */}
      <div className="flex items-center justify-between gap-1.5 px-3 py-2">
        <button
          type="button"
          onClick={() => setMobileDetailsOpen((prev) => !prev)}
          aria-expanded={mobileDetailsOpen}
          className="flex min-w-0 flex-1 items-center gap-1.5 text-left"
        >
          <DraftingCompass className="h-3.5 w-3.5 shrink-0 text-[#EA580C] dark:text-[#FB923C]" />
          <span className="truncate text-xs font-bold text-[#1C1917] dark:text-[#F5F5F4]">
            {projectTitle.trim() || 'Cantiere'}
          </span>
          <span className="shrink-0 text-[11px] font-medium text-[#57534E] dark:text-[#A8A29E]">
            · {surveyMode === 'INTERNO_PLANIMETRICO' ? 'Interno' : 'Esterno'} ·{' '}
            {distoModel === 'CLASSIC' ? 'Classic' : 'D5'}
            {surveyMode === 'PUNTUALE' ? ` · Plan ${loadedPlansCount}/2` : ''}
          </span>
          {!isOnline && (
            <WifiOff className="h-3.5 w-3.5 shrink-0 text-[#D97706]" />
          )}
          {isClosed && (
            <Lock className="h-3.5 w-3.5 shrink-0 text-[#DC2626]" />
          )}
        </button>

        <div className="flex shrink-0 items-center gap-1">
          <button
            type="button"
            disabled={isClosed}
            onClick={() =>
              onSurveyModeChanged(
                surveyMode === 'INTERNO_PLANIMETRICO'
                  ? 'PUNTUALE'
                  : 'INTERNO_PLANIMETRICO',
              )
            }
            title="Cambia modalità Esterno / Interno"
            className="inline-flex h-7 items-center rounded-lg border border-[#A8A29E]/45 bg-[#F1EFEA] px-2 text-[11px] font-bold text-[#1D6F42] disabled:opacity-50 dark:border-[#57534E] dark:bg-[#292420] dark:text-[#4ADE80]"
          >
            {surveyMode === 'INTERNO_PLANIMETRICO' ? 'Interno' : 'Esterno'}
          </button>

          <button
            type="button"
            onClick={onOpenProjectsManager}
            className="inline-flex h-7 items-center gap-1 rounded-lg border border-[#A8A29E]/45 bg-[#F1EFEA] px-2 text-[11px] font-bold text-[#EA580C] dark:border-[#57534E] dark:bg-[#292420] dark:text-[#FB923C]"
          >
            <FolderOpen className="h-3 w-3 shrink-0" />
            <span>{savedProjectsCount}</span>
          </button>

          <button
            type="button"
            onClick={() => setMobileDetailsOpen((prev) => !prev)}
            className="inline-flex h-7 items-center gap-1 rounded-lg border border-[#A8A29E]/55 bg-[#F1EFEA] px-2 text-[11px] font-bold text-[#1C1917] dark:border-[#57534E] dark:bg-[#292420] dark:text-[#F5F5F4]"
          >
            <span>{mobileDetailsOpen ? 'Chiudi' : 'Dati'}</span>
            <ChevronDown
              className={`h-3.5 w-3.5 transition-transform ${
                mobileDetailsOpen ? 'rotate-180' : ''
              }`}
            />
          </button>
        </div>
      </div>

      {/* Project & Instrument controls */}
      <div
        className={`${
          mobileDetailsOpen ? 'block border-t border-[#A8A29E]/30 dark:border-[#57534E]/45' : 'hidden'
        } space-y-2.5 p-3`}
      >
        {(!isOnline || pendingSyncCount > 0 || isSyncing || canInstallPwa) && (
          <div
            className={`flex flex-wrap items-center justify-between gap-2 rounded-xl border px-3 py-2 text-xs ${
              !isOnline
                ? 'border-[#D97706]/50 bg-[#D97706]/10 text-[#92400E] dark:border-[#FBBF24]/45 dark:bg-[#D97706]/18 dark:text-[#FDE68A]'
                : 'border-[#A8A29E]/45 bg-[#F1EFEA] text-[#1C1917] dark:border-[#57534E] dark:bg-[#292420] dark:text-[#F5F5F4]'
            }`}
          >
            <div className="flex min-w-0 items-center gap-2 font-semibold">
              {!isOnline ? (
                <WifiOff className="h-3.5 w-3.5 shrink-0" />
              ) : isSyncing ? (
                <RefreshCw className="h-3.5 w-3.5 shrink-0 animate-spin text-[#EA580C] dark:text-[#FB923C]" />
              ) : (
                <CloudOff className="h-3.5 w-3.5 shrink-0 text-[#EA580C] dark:text-[#FB923C]" />
              )}
              <span className="truncate">
                {!isOnline
                  ? pendingSyncCount > 0
                    ? `Offline · Salvataggio locale (${pendingSyncCount} in coda)`
                    : 'Offline · Tutti i dati vengono salvati in locale'
                  : isSyncing
                    ? 'Sincronizzazione cloud in corso...'
                    : pendingSyncCount > 0
                      ? `${pendingSyncCount} ${pendingSyncCount === 1 ? 'modifica' : 'modifiche'} in coda cloud`
                      : 'App pronta anche per uso offline'}
              </span>
            </div>

            <div className="flex shrink-0 items-center gap-1.5">
              {canInstallPwa && onInstallPwa && (
                <button
                  type="button"
                  onClick={onInstallPwa}
                  className="inline-flex h-8 items-center gap-1 rounded-lg bg-[#EA580C] px-2.5 text-[11px] font-bold text-white transition-colors hover:bg-[#D44E0A] dark:bg-[#FB923C] dark:text-[#2B1204]"
                >
                  <Download className="h-3.5 w-3.5" />
                  <span>Installa</span>
                </button>
              )}

              {user && isOnline && pendingSyncCount > 0 && onSyncNow && (
                <button
                  type="button"
                  disabled={isSyncing}
                  onClick={onSyncNow}
                  className="inline-flex h-8 items-center gap-1 rounded-lg border border-[#A8A29E]/55 bg-[#FAF9F6] px-2.5 text-[11px] font-bold text-[#1C1917] transition-colors hover:bg-[#E5E2DC] disabled:opacity-50 dark:border-[#57534E] dark:bg-[#1E1B18] dark:text-[#F5F5F4]"
                >
                  <RefreshCw className={`h-3 w-3 ${isSyncing ? 'animate-spin' : ''}`} />
                  <span>Sincronizza</span>
                </button>
              )}
            </div>
          </div>
        )}

        {isClosed && (
          <div className="flex flex-wrap items-center justify-between gap-2 rounded-xl border border-[#DC2626]/45 bg-[#DC2626]/8 px-3 py-2 text-xs text-[#991B1B] dark:border-[#F87171]/45 dark:bg-[#DC2626]/15 dark:text-[#FCA5A5]">
            <div className="flex items-center gap-1.5 font-semibold">
              <Lock className="h-3.5 w-3.5 shrink-0" />
              <span>Progetto chiuso in memoria.</span>
            </div>
            <button
              type="button"
              onClick={onUnlockProject}
              className="rounded-lg bg-[#DC2626] px-2.5 py-1 text-xs font-bold text-white transition-colors hover:bg-[#B91C1C]"
            >
              Riapri per modificare
            </button>
          </div>
        )}

        <div>
          <div className="mb-1.5 flex items-center justify-between gap-2">
            <label
              htmlFor="project-title-input"
              className="text-xs font-semibold text-[#57534E] dark:text-[#A8A29E]"
            >
              Cantiere / Progetto
            </label>
            <button
              type="button"
              onClick={onOpenProjectsManager}
              className="inline-flex items-center gap-1 text-xs font-bold text-[#EA580C] hover:underline dark:text-[#FB923C]"
            >
              <FolderOpen className="h-3.5 w-3.5" />
              <span>Progetti ({savedProjectsCount})</span>
            </button>
          </div>
          <div className="relative">
            <DraftingCompass className="pointer-events-none absolute top-1/2 left-3.5 h-4 w-4 -translate-y-1/2 text-[#57534E] dark:text-[#A8A29E]" />
            <input
              id="project-title-input"
              type="text"
              value={projectTitle}
              disabled={isClosed}
              onChange={(e) => onProjectTitleChanged(e.target.value)}
              placeholder="Es. Rilievo Facciata Sud - Lotto 2"
              className="h-11 w-full rounded-xl border border-[#A8A29E]/60 bg-[#FAF9F6] pr-3.5 pl-10 text-[15px] text-[#1C1917] placeholder:text-[#57534E]/70 focus:border-[#EA580C] focus:outline-none disabled:opacity-65 dark:border-[#57534E] dark:bg-[#292420] dark:text-[#F5F5F4] dark:placeholder:text-[#A8A29E]/70 dark:focus:border-[#FB923C]"
            />
          </div>
        </div>

        {/* Date/Time & Start GPS Coordinates row */}
        <div className="grid grid-cols-1 gap-3 sm:grid-cols-2">
          <div>
            <label
              htmlFor="survey-datetime-input"
              className="mb-1.5 block text-xs font-semibold text-[#57534E] dark:text-[#A8A29E]"
            >
              Data e ora rilievo
            </label>
            <div className="flex items-center gap-1.5">
              <div className="relative min-w-0 flex-1">
                <CalendarClock className="pointer-events-none absolute top-1/2 left-3.5 h-4 w-4 -translate-y-1/2 text-[#57534E] dark:text-[#A8A29E]" />
                <input
                  id="survey-datetime-input"
                  type="datetime-local"
                  value={surveyDateTime}
                  disabled={isClosed}
                  onChange={(e) => onSurveyDateTimeChanged(e.target.value)}
                  className="h-11 w-full rounded-xl border border-[#A8A29E]/60 bg-[#FAF9F6] pr-2.5 pl-10 font-mono text-[13px] text-[#1C1917] focus:border-[#EA580C] focus:outline-none disabled:opacity-65 dark:border-[#57534E] dark:bg-[#292420] dark:text-[#F5F5F4] dark:focus:border-[#FB923C]"
                />
              </div>
              <button
                type="button"
                disabled={isClosed}
                onClick={onRefreshSurveyDateTime}
                title="Imposta data e ora attuali"
                aria-label="Imposta data e ora attuali"
                className="flex h-11 shrink-0 items-center justify-center gap-1.5 rounded-xl border border-[#A8A29E]/60 bg-[#F1EFEA] px-3 text-xs font-bold text-[#1C1917] whitespace-nowrap transition-colors hover:bg-[#E5E2DC] disabled:opacity-55 dark:border-[#57534E] dark:bg-[#292420] dark:text-[#F5F5F4] dark:hover:bg-[#332D28]"
              >
                <RefreshCw className="h-3.5 w-3.5 text-[#EA580C] dark:text-[#FB923C]" />
                <span>Ora</span>
              </button>
            </div>
          </div>

          <div>
            <label
              htmlFor="start-coordinates-input"
              className="mb-1.5 block text-xs font-semibold text-[#57534E] dark:text-[#A8A29E]"
            >
              Coordinate inizio (GPS)
            </label>
            <div className="flex items-center gap-1.5">
              <div className="relative min-w-0 flex-1">
                <MapPin className="pointer-events-none absolute top-1/2 left-3.5 h-4 w-4 -translate-y-1/2 text-[#57534E] dark:text-[#A8A29E]" />
                <input
                  id="start-coordinates-input"
                  type="text"
                  value={startCoordinates}
                  disabled={isClosed}
                  onChange={(e) => onStartCoordinatesChanged(e.target.value)}
                  placeholder="Es. 45.464210, 9.190020"
                  className="h-11 w-full rounded-xl border border-[#A8A29E]/60 bg-[#FAF9F6] pr-3 pl-10 font-mono text-[13px] text-[#1C1917] placeholder:font-sans placeholder:text-[#57534E]/70 focus:border-[#EA580C] focus:outline-none disabled:opacity-65 dark:border-[#57534E] dark:bg-[#292420] dark:text-[#F5F5F4] dark:placeholder:text-[#A8A29E]/70 dark:focus:border-[#FB923C]"
                />
              </div>
              <button
                type="button"
                onClick={onCaptureCoordinates}
                disabled={isLocating || isClosed}
                title="Acquisisci posizione GPS smartphone"
                aria-label="Acquisisci posizione GPS smartphone"
                className="flex h-11 shrink-0 items-center justify-center gap-1.5 rounded-xl border border-[#EA580C]/45 bg-[#EA580C]/10 px-3 text-xs font-bold text-[#EA580C] whitespace-nowrap transition-colors hover:bg-[#EA580C]/18 disabled:opacity-55 dark:border-[#FB923C]/50 dark:bg-[#FB923C]/15 dark:text-[#FB923C] dark:hover:bg-[#FB923C]/25"
              >
                {isLocating ? (
                  <RefreshCw className="h-3.5 w-3.5 animate-spin" />
                ) : (
                  <LocateFixed className="h-3.5 w-3.5" />
                )}
                <span>{isLocating ? 'GPS...' : 'GPS'}</span>
              </button>
            </div>
          </div>
        </div>

        {/* Modalità Rilievo selector */}
        <div className="flex items-center justify-between gap-2">
          <span className="shrink-0 text-xs font-semibold tracking-wide text-[#57534E] dark:text-[#A8A29E]">
            Modalità rilievo
          </span>

          <div
            role="group"
            aria-label="Modalità rilievo"
            className="inline-flex max-w-full rounded-xl border border-[#A8A29E]/50 bg-[#F1EFEA] p-1 dark:border-[#57534E] dark:bg-[#292420]"
          >
            {(
              [
                { id: 'PUNTUALE', label: 'Esterno / Puntuale' },
                { id: 'INTERNO_PLANIMETRICO', label: 'Interno / Planimetrico' },
              ] as { id: SurveyMode; label: string }[]
            ).map((opt) => {
              const selected = surveyMode === opt.id;
              return (
                <button
                  key={opt.id}
                  type="button"
                  disabled={isClosed}
                  onClick={() => onSurveyModeChanged(opt.id)}
                  aria-pressed={selected}
                  className={`inline-flex min-h-8 items-center justify-center gap-1 rounded-lg px-2.5 py-1 text-[11px] whitespace-nowrap shrink-0 transition-colors disabled:opacity-60 ${
                    selected
                      ? opt.id === 'INTERNO_PLANIMETRICO'
                        ? 'border border-[#1D6F42]/65 bg-white font-bold text-[#1D6F42] shadow-xs dark:border-[#4ADE80]/65 dark:bg-[#1E1B18] dark:text-[#4ADE80]'
                        : 'border border-[#DC2626]/65 bg-white font-bold text-[#DC2626] shadow-xs dark:border-[#F87171]/65 dark:bg-[#1E1B18] dark:text-[#FCA5A5]'
                      : 'border border-transparent font-medium text-[#57534E] hover:text-[#1C1917] dark:text-[#A8A29E] dark:hover:text-[#F5F5F4]'
                  }`}
                >
                  {selected && <Check className="h-3 w-3 shrink-0 stroke-[2.75]" />}
                  <span>{opt.label}</span>
                </button>
              );
            })}
          </div>
        </div>

        {/* Strumento row with instrument thumbnails + checkmark + bold red on active selection */}
        <div className="flex items-center justify-between gap-2">
          <span className="shrink-0 text-xs font-semibold tracking-wide text-[#57534E] dark:text-[#A8A29E]">
            Strumento
          </span>

          <div
            role="group"
            aria-label="Modello DISTO"
            className="inline-flex max-w-full rounded-xl border border-[#A8A29E]/50 bg-[#F1EFEA] p-1 dark:border-[#57534E] dark:bg-[#292420]"
          >
            {(['CLASSIC', 'D5'] as DistoModel[]).map((model) => {
              const selected = distoModel === model;
              const thumbSrc =
                model === 'CLASSIC'
                  ? '/assets/aistudio/image_b9adcbd8.png'
                  : '/assets/aistudio/image_b461c77c.png';
              const thumbAlt =
                model === 'CLASSIC' ? 'Leica DISTO classic' : 'Leica DISTO D5';

              return (
                <button
                  key={model}
                  type="button"
                  disabled={isClosed}
                  onClick={() => onDistoModelChanged(model)}
                  aria-pressed={selected}
                  className={`inline-flex min-h-9 items-center justify-center gap-1.5 rounded-lg px-2.5 py-1 text-xs whitespace-nowrap shrink-0 transition-colors disabled:opacity-60 ${
                    selected
                      ? 'border border-[#DC2626]/65 bg-white font-bold text-[#DC2626] shadow-xs dark:border-[#F87171]/65 dark:bg-[#1E1B18] dark:text-[#FCA5A5]'
                      : 'border border-transparent font-medium text-[#57534E] hover:text-[#1C1917] dark:text-[#A8A29E] dark:hover:text-[#F5F5F4]'
                  }`}
                >
                  <img
                    src={thumbSrc}
                    alt={thumbAlt}
                    referrerPolicy="no-referrer"
                    className="h-6 w-4 shrink-0 rounded-[4px] bg-[#1C1917] object-cover ring-1 ring-black/15"
                  />
                  {selected && <Check className="h-3.5 w-3.5 shrink-0 stroke-[2.75]" />}
                  <span>{model === 'CLASSIC' ? 'Classic' : 'D5'}</span>
                </button>
              );
            })}
          </div>
        </div>

        {/* Sorgente foto row: narrower compact buttons so Fotocamera never overflows */}
        <div className="flex items-center justify-between gap-2">
          <span className="shrink-0 text-xs font-semibold tracking-wide text-[#57534E] dark:text-[#A8A29E]">
            Sorgente
          </span>

          <div
            role="group"
            aria-label="Sorgente foto"
            className="inline-flex max-w-full rounded-xl border border-[#A8A29E]/50 bg-[#F1EFEA] p-1 dark:border-[#57534E] dark:bg-[#292420]"
          >
            {(['CAMERA', 'GALLERY'] as PhotoSource[]).map((source) => {
              const selected = photoSource === source;
              return (
                <button
                  key={source}
                  type="button"
                  onClick={() => onPhotoSourceChanged(source)}
                  aria-pressed={selected}
                  className={`inline-flex min-h-8 items-center justify-center gap-1 rounded-lg px-2.5 py-1 text-[11px] whitespace-nowrap shrink-0 transition-colors ${
                    selected
                      ? 'border border-[#DC2626]/65 bg-white font-bold text-[#DC2626] shadow-xs dark:border-[#F87171]/65 dark:bg-[#1E1B18] dark:text-[#FCA5A5]'
                      : 'border border-transparent font-medium text-[#57534E] hover:text-[#1C1917] dark:text-[#A8A29E] dark:hover:text-[#F5F5F4]'
                  }`}
                >
                  {selected && <Check className="h-3 w-3 shrink-0 stroke-[2.75]" />}
                  <span>{source === 'CAMERA' ? 'Fotocamera' : 'Galleria'}</span>
                </button>
              );
            })}
          </div>
        </div>

        {/* Planimetria 1 & Planimetria 2 upload rows */}
        <PlanimetriaHeaderRow
          label="Carica planimetria 1"
          planNumber={1}
          imagePath={plan1ImgPath}
          photoSource={photoSource}
          disabled={isClosed}
          onCapture={() => onCapturePlan(1)}
          onRemove={() => onRemovePlan(1)}
          onPreview={() => {
            if (plan1ImgPath) onPreviewPhoto(plan1ImgPath, 'Planimetria 1');
          }}
        />

        <PlanimetriaHeaderRow
          label="Carica planimetria 2"
          planNumber={2}
          imagePath={plan2ImgPath}
          photoSource={photoSource}
          disabled={isClosed}
          onCapture={() => onCapturePlan(2)}
          onRemove={() => onRemovePlan(2)}
          onPreview={() => {
            if (plan2ImgPath) onPreviewPhoto(plan2ImgPath, 'Planimetria 2');
          }}
        />
      </div>
    </section>
  );
}

interface PlanimetriaHeaderRowProps {
  label: string;
  planNumber: 1 | 2;
  imagePath: string | null;
  photoSource: PhotoSource;
  disabled: boolean;
  onCapture: () => void;
  onRemove: () => void;
  onPreview: () => void;
}

function PlanimetriaHeaderRow({
  label,
  planNumber,
  imagePath,
  photoSource,
  disabled,
  onCapture,
  onRemove,
  onPreview,
}: PlanimetriaHeaderRowProps) {
  return (
    <div className="flex items-center justify-between gap-2 pt-0.5">
      <span className="min-w-0 truncate text-xs font-semibold tracking-wide text-[#57534E] dark:text-[#A8A29E]">
        {label}
      </span>

      <div className="flex shrink-0 items-center gap-2">
        {imagePath && (
          <div className="relative h-9 w-12 overflow-hidden rounded-lg border border-[#A8A29E]/55 bg-[#1C1917]">
            <button
              type="button"
              onClick={onPreview}
              title={`Visualizza Planimetria ${planNumber}`}
              className="h-full w-full cursor-zoom-in"
            >
              <img
                src={imagePath}
                alt={`Miniatura Planimetria ${planNumber}`}
                className="h-full w-full object-cover"
              />
            </button>
            {!disabled && (
              <button
                type="button"
                onClick={onRemove}
                aria-label={`Rimuovi Planimetria ${planNumber}`}
                className="absolute top-0.5 right-0.5 flex h-4 w-4 items-center justify-center rounded-full bg-[#DC2626] text-white"
              >
                <X className="h-2.5 w-2.5" />
              </button>
            )}
          </div>
        )}

        <button
          type="button"
          disabled={disabled}
          onClick={onCapture}
          title={
            photoSource === 'GALLERY'
              ? `Carica Planimetria ${planNumber} da Galleria`
              : `Scatta foto Planimetria ${planNumber}`
          }
          className="inline-flex h-9 shrink-0 items-center justify-center gap-1.5 rounded-lg bg-[#EA580C] px-3 text-xs font-bold text-white whitespace-nowrap transition-colors hover:bg-[#D44E0A] disabled:opacity-50 dark:bg-[#FB923C] dark:text-[#2B1204]"
        >
          {photoSource === 'GALLERY' ? (
            <ImageIcon className="h-3.5 w-3.5 shrink-0" />
          ) : (
            <Camera className="h-3.5 w-3.5 shrink-0" />
          )}
          <span>{photoSource === 'GALLERY' ? 'Galleria' : 'Foto'}</span>
        </button>
      </div>
    </div>
  );
}
