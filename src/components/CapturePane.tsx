import { useCallback, useEffect, useRef } from 'react';
import {
  Camera,
  Check,
  Copy,
  Crosshair,
  Image as ImageIcon,
  Loader2,
  Map as MapIcon,
  Mic,
  PlusCircle,
  ScanText,
  SlidersHorizontal,
  Square,
  X,
} from 'lucide-react';
import {
  drawPlanMarkerOverlay,
  drawPlanQuotaSegmentOverlay,
  subscribeReticleReady,
} from '../services/crosshairRenderer';
import { formatMeasureQuotaLabel } from '../services/planResolver';
import {
  CrosshairParams,
  DistoModel,
  PhotoSource,
  PlanIndex,
  ProjectStatus,
  SurveyDraftState,
  VoiceField,
} from '../types/survey';

interface CapturePaneProps {
  draft: SurveyDraftState;
  distoModel: DistoModel;
  projectStatus: ProjectStatus;
  photoSource: PhotoSource;
  plan1ImgPath: string | null;
  plan2ImgPath: string | null;
  hasLastToPoint: boolean;
  isOcrRunning: boolean;
  listeningField: VoiceField | null;
  onOpenCameraForScreen: () => void;
  onPickScreenFromGallery: () => void;
  onRerunOcr: () => void;
  onRemoveScreenPhoto: () => void;
  onMeasureChanged: (value: string) => void;
  onFromPointChanged: (value: string) => void;
  onToPointChanged: (value: string) => void;
  onNotesChanged: (value: string) => void;
  onPlanIndexChanged: (planIndex: PlanIndex) => void;
  onOpenPlanMarkerEditor: () => void;
  onClearDraftPlanMarker: () => void;
  onCopyLastToPoint: () => void;
  onToggleVoice: (field: VoiceField) => void;
  onOpenCameraForRef: (isDa: boolean) => void;
  onPickRefFromGallery: (isDa: boolean) => void;
  onEditRefCrosshair: (isDa: boolean) => void;
  onRemoveRefPhoto: (isDa: boolean) => void;
  onPreviewPhoto: (path: string, title: string) => void;
  onAddPoint: () => void;
}

export function CapturePane({
  draft,
  distoModel,
  projectStatus,
  photoSource,
  plan1ImgPath,
  plan2ImgPath,
  hasLastToPoint,
  isOcrRunning,
  listeningField,
  onOpenCameraForScreen,
  onPickScreenFromGallery,
  onRerunOcr,
  onRemoveScreenPhoto,
  onMeasureChanged,
  onFromPointChanged,
  onToPointChanged,
  onNotesChanged,
  onPlanIndexChanged,
  onOpenPlanMarkerEditor,
  onClearDraftPlanMarker,
  onCopyLastToPoint,
  onToggleVoice,
  onOpenCameraForRef,
  onPickRefFromGallery,
  onEditRefCrosshair,
  onRemoveRefPhoto,
  onPreviewPhoto,
  onAddPoint,
}: CapturePaneProps) {
  const isClosed = projectStatus === 'CLOSED';
  const handleCaptureScreen =
    photoSource === 'GALLERY' ? onPickScreenFromGallery : onOpenCameraForScreen;
  const selectedPlanImg = draft.planIndex === 1 ? plan1ImgPath : plan2ImgPath;
  const toPointTarget = draft.toPoint.trim() || 'AL PUNTO';
  const distoThumbSrc =
    distoModel === 'CLASSIC'
      ? '/assets/aistudio/image_b9adcbd8.png'
      : '/assets/aistudio/image_b461c77c.png';
  const distoTitle =
    distoModel === 'CLASSIC' ? 'Leica DISTO Classic' : 'Leica DISTO D5';

  return (
    <section className="rounded-[16px] border border-[#A8A29E]/45 bg-[#FAF9F6] p-2.5 sm:p-3 lg:rounded-[18px] lg:p-4 dark:border-[#57534E]/60 dark:bg-[#1E1B18]">
      <div className="space-y-1.5 lg:space-y-3.5">
        <div className="flex items-center justify-between gap-2">
          <h2 className="text-xs font-bold tracking-wide text-[#57534E] lg:text-[13px] dark:text-[#A8A29E]">
            Nuova battuta / punto
          </h2>

          <button
            type="button"
            onClick={() => onPreviewPhoto(distoThumbSrc, distoTitle)}
            title={`Anteprima ${distoTitle}`}
            className="inline-flex items-center gap-1 rounded-lg border border-[#A8A29E]/45 bg-[#F1EFEA] px-1.5 py-0.5 text-[10px] font-bold text-[#1C1917] transition-colors hover:border-[#DC2626]/60 lg:px-2 lg:py-1 lg:text-[11px] dark:border-[#57534E] dark:bg-[#292420] dark:text-[#F5F5F4]"
          >
            <img
              src={distoThumbSrc}
              alt={distoTitle}
              referrerPolicy="no-referrer"
              className="h-4 w-3 shrink-0 rounded-[2px] bg-[#1C1917] object-cover lg:h-5 lg:w-3.5"
            />
            <span>{distoModel === 'CLASSIC' ? 'Classic' : 'D5'}</span>
          </button>
        </div>

        {/* ROW 1: Screen Photo + OCR + Measure (m) */}
        <div className="space-y-1.5 rounded-[12px] border border-[#A8A29E]/40 bg-[#F1EFEA] p-2 lg:space-y-2.5 lg:rounded-[14px] lg:p-3.5 dark:border-[#57534E]/50 dark:bg-[#292420]">
          <div className="flex items-center justify-between gap-2">
            <p className="text-[11px] font-bold text-[#57534E] lg:text-[13px] dark:text-[#A8A29E]">
              1. Foto dello schermo
            </p>
            {draft.screenImgPath && (
              <span className="text-[10px] font-bold text-[#1D6F42] lg:hidden dark:text-[#4ADE80]">
                Foto acquisita
              </span>
            )}
          </div>

          <div className="flex items-center gap-1.5 lg:gap-2.5">
            <div className="relative min-w-0 flex-1">
              <input
                type="text"
                inputMode="decimal"
                value={draft.measure}
                disabled={isClosed}
                onChange={(e) => onMeasureChanged(e.target.value)}
                placeholder="0.000"
                aria-label="Misura in metri"
                className="h-10 w-full rounded-[10px] border border-[#A8A29E]/60 bg-[#FAF9F6] pr-7 pl-2.5 font-mono text-lg font-bold tabular-nums text-[#EA580C] placeholder:text-[#A8A29E] focus:border-[#EA580C] focus:outline-none disabled:opacity-60 lg:h-12 lg:pr-9 lg:pl-3.5 lg:text-[22px] dark:border-[#57534E] dark:bg-[#1E1B18] dark:text-[#FB923C] dark:focus:border-[#FB923C]"
              />
              <span className="pointer-events-none absolute top-1/2 right-2.5 -translate-y-1/2 font-mono text-xs font-bold text-[#57534E] lg:right-3 lg:text-base dark:text-[#A8A29E]">
                m
              </span>
            </div>

            {draft.screenImgPath && (
              <div className="relative h-10 w-10 shrink-0 overflow-hidden rounded-lg border border-[#A8A29E]/55 bg-[#1C1917] lg:hidden">
                <button
                  type="button"
                  onClick={() =>
                    onPreviewPhoto(draft.screenImgPath!, '1. Foto schermo DISTO')
                  }
                  aria-label="Anteprima foto schermo"
                  className="h-full w-full cursor-zoom-in"
                >
                  <img
                    src={draft.screenImgPath}
                    alt="Schermo DISTO"
                    className="h-full w-full object-cover"
                  />
                </button>
                {!isClosed && (
                  <button
                    type="button"
                    onClick={onRemoveScreenPhoto}
                    aria-label="Rimuovi foto schermo"
                    className="absolute top-0.5 right-0.5 flex h-4 w-4 items-center justify-center rounded-full bg-[#DC2626] text-white"
                  >
                    <X className="h-2.5 w-2.5" />
                  </button>
                )}
              </div>
            )}

            <div className="flex shrink-0 items-center gap-1.5">
              <button
                type="button"
                disabled={isClosed}
                onClick={handleCaptureScreen}
                title={
                  photoSource === 'GALLERY'
                    ? 'Scegli foto schermo da Galleria'
                    : 'Scatta foto schermo con Fotocamera'
                }
                className="flex h-10 items-center justify-center gap-1 rounded-[10px] bg-[#EA580C] px-2.5 text-xs font-bold text-white whitespace-nowrap transition-colors hover:bg-[#D44E0A] disabled:opacity-50 lg:h-12 lg:px-3 dark:bg-[#FB923C] dark:text-[#2B1204] dark:hover:bg-[#F97316]"
              >
                {photoSource === 'GALLERY' ? (
                  <ImageIcon className="h-3.5 w-3.5 shrink-0 lg:h-4 lg:w-4" />
                ) : (
                  <Camera className="h-3.5 w-3.5 shrink-0 lg:h-4 lg:w-4" />
                )}
                <span>Foto</span>
              </button>

              <button
                type="button"
                onClick={onRerunOcr}
                disabled={isOcrRunning || isClosed}
                title="Leggi misura dallo schermo con OCR"
                className="flex h-10 items-center justify-center gap-1 rounded-[10px] bg-[#6E8B6B] px-2.5 text-xs font-bold text-white whitespace-nowrap transition-colors hover:bg-[#5E785B] disabled:opacity-60 lg:h-12 lg:px-3 dark:bg-[#8CAE88] dark:text-[#142414]"
              >
                {isOcrRunning ? (
                  <Loader2 className="h-3.5 w-3.5 shrink-0 animate-spin lg:h-4 lg:w-4" />
                ) : (
                  <ScanText className="h-3.5 w-3.5 shrink-0 lg:h-4 lg:w-4" />
                )}
                <span>{isOcrRunning ? 'OCR...' : 'OCR'}</span>
              </button>
            </div>
          </div>

          {draft.screenImgPath && (
            <div className="relative hidden h-24 w-full overflow-hidden rounded-[10px] bg-[#1C1917] lg:block">
              <button
                type="button"
                onClick={() =>
                  onPreviewPhoto(draft.screenImgPath!, '1. Foto schermo DISTO')
                }
                className="h-full w-full cursor-zoom-in"
              >
                <img
                  src={draft.screenImgPath}
                  alt="Anteprima schermo DISTO"
                  className="h-full w-full object-contain"
                />
              </button>
              {!isClosed && (
                <button
                  type="button"
                  onClick={onRemoveScreenPhoto}
                  aria-label="Rimuovi foto schermo"
                  className="absolute top-1.5 right-1.5 flex h-7 w-7 items-center justify-center rounded-full bg-[#DC2626] text-white transition-transform hover:scale-105"
                >
                  <X className="h-3.5 w-3.5" />
                </button>
              )}
            </div>
          )}
        </div>

        {/* ROW 2: Misura da punto */}
        <div className="space-y-1">
          <div className="flex items-center justify-between gap-2">
            <label
              htmlFor="from-point-input"
              className="text-[11px] font-bold text-[#57534E] lg:text-[13px] dark:text-[#A8A29E]"
            >
              2. Misura da punto
            </label>
            {hasLastToPoint && !isClosed && (
              <button
                type="button"
                onClick={onCopyLastToPoint}
                className="inline-flex items-center gap-1 rounded-md px-1.5 py-0.5 text-[11px] font-semibold text-[#EA580C] whitespace-nowrap transition-colors hover:bg-[#EA580C]/10 lg:text-xs dark:text-[#FB923C]"
              >
                <Copy className="h-3 w-3 lg:h-3.5 lg:w-3.5" />
                <span>Copia ultimo &quot;A punto&quot;</span>
              </button>
            )}
          </div>
          <VoiceFieldRow
            id="from-point-input"
            value={draft.fromPoint}
            disabled={isClosed}
            onChange={onFromPointChanged}
            placeholder="Es. Stazione 1 / Spigolo Nord"
            isListening={listeningField === 'FROM_POINT'}
            onToggleVoice={() => onToggleVoice('FROM_POINT')}
          />
        </div>

        {/* ROW 3: A punto */}
        <div className="space-y-1">
          <label
            htmlFor="to-point-input"
            className="block text-[11px] font-bold text-[#57534E] lg:text-[13px] dark:text-[#A8A29E]"
          >
            3. A punto
          </label>
          <VoiceFieldRow
            id="to-point-input"
            value={draft.toPoint}
            disabled={isClosed}
            onChange={onToPointChanged}
            placeholder="Es. Spigolo Sud / Stipite finestra"
            isListening={listeningField === 'TO_POINT'}
            onToggleVoice={() => onToggleVoice('TO_POINT')}
          />
        </div>

        {/* ROW 4: Note */}
        <div className="space-y-1">
          <label
            htmlFor="notes-input"
            className="block text-[11px] font-bold text-[#57534E] lg:text-[13px] dark:text-[#A8A29E]"
          >
            4. Note
          </label>
          <VoiceFieldRow
            id="notes-input"
            value={draft.notes}
            disabled={isClosed}
            onChange={onNotesChanged}
            placeholder="Detta o scrivi una nota..."
            isListening={listeningField === 'NOTES'}
            onToggleVoice={() => onToggleVoice('NOTES')}
          />
        </div>

        {/* PLAN 1 | PLAN 2 Selector + Planimetria Thumbnail */}
        <div className="rounded-[12px] border border-[#A8A29E]/45 bg-[#F1EFEA] p-2 lg:rounded-[14px] lg:p-3 dark:border-[#57534E]/55 dark:bg-[#292420]">
          <div className="flex items-center justify-between gap-2">
            <div className="min-w-0 flex-1 space-y-1">
              <div className="flex items-center gap-2">
                <span className="shrink-0 text-[11px] font-bold text-[#57534E] lg:text-xs dark:text-[#A8A29E]">
                  Planimetria
                </span>
                <div
                  role="group"
                  aria-label="Selezione planimetria"
                  className="inline-flex rounded-lg border border-[#A8A29E]/50 bg-[#FAF9F6] p-0.5 lg:rounded-xl lg:p-1 dark:border-[#57534E] dark:bg-[#1E1B18]"
                >
                  {([1, 2] as PlanIndex[]).map((idx) => {
                    const selected = draft.planIndex === idx;
                    return (
                      <button
                        key={idx}
                        type="button"
                        disabled={isClosed}
                        onClick={() => onPlanIndexChanged(idx)}
                        aria-pressed={selected}
                        className={`inline-flex min-h-7 items-center justify-center gap-1 rounded-md px-2 py-0.5 text-[11px] whitespace-nowrap shrink-0 transition-colors disabled:opacity-60 lg:min-h-8 lg:rounded-lg lg:px-2.5 lg:text-xs ${
                          selected
                            ? 'border border-[#DC2626]/65 bg-white font-bold text-[#DC2626] shadow-xs dark:border-[#F87171]/65 dark:bg-[#292420] dark:text-[#FCA5A5]'
                            : 'border border-transparent font-medium text-[#57534E] hover:text-[#1C1917] dark:text-[#A8A29E] dark:hover:text-[#F5F5F4]'
                        }`}
                      >
                        {selected && <Check className="h-3 w-3 shrink-0 stroke-[2.75]" />}
                        <span>{idx === 1 ? 'PLAN 1' : 'PLAN 2'}</span>
                      </button>
                    );
                  })}
                </div>
              </div>

              <p className="truncate text-[10px] text-[#57534E] lg:text-[11px] dark:text-[#A8A29E]">
                {selectedPlanImg
                  ? draft.planParams || draft.planFromParams
                    ? `Quota: ${draft.fromPoint.trim() || 'DA'} → ${draft.toPoint.trim() || 'Punto'}`
                    : 'Tocca miniatura per mettere reticolo'
                  : `Carica Plan ${draft.planIndex} o tocca a destra`}
              </p>
            </div>

            <div className="relative shrink-0">
              {selectedPlanImg ? (
                <div className="relative h-12 w-20 overflow-hidden rounded-lg border border-[#A8A29E]/60 bg-[#1C1917] shadow-xs lg:h-20 lg:w-28 lg:rounded-xl">
                  <button
                    type="button"
                    disabled={isClosed}
                    onClick={onOpenPlanMarkerEditor}
                    title={`Posiziona reticolo su Planimetria ${draft.planIndex}`}
                    className="group relative h-full w-full cursor-pointer disabled:cursor-not-allowed"
                  >
                    <PlanThumbnailCanvas
                      planImgPath={selectedPlanImg}
                      markerParams={draft.planParams}
                      fromParams={draft.planFromParams ?? null}
                      fromLabelText={draft.fromPoint.trim() || 'DA'}
                      labelText={draft.toPoint.trim() || 'Punto'}
                      measureText={formatMeasureQuotaLabel(draft.measure)}
                    />
                    <span className="pointer-events-none absolute right-0.5 bottom-0.5 left-0.5 rounded bg-black/70 px-1 py-0.5 text-center text-[9px] font-bold text-white lg:right-1 lg:bottom-1 lg:left-1 lg:text-[10px]">
                      {draft.planParams || draft.planFromParams
                        ? 'Modifica'
                        : 'Reticolo'}
                    </span>
                  </button>
                  {(draft.planParams || draft.planFromParams) && !isClosed && (
                    <button
                      type="button"
                      onClick={onClearDraftPlanMarker}
                      aria-label="Rimuovi reticolo da planimetria"
                      className="absolute top-0.5 right-0.5 flex h-4 w-4 items-center justify-center rounded-full bg-[#DC2626] text-white lg:top-1 lg:right-1 lg:h-5 lg:w-5"
                    >
                      <X className="h-2.5 w-2.5 lg:h-3 lg:w-3" />
                    </button>
                  )}
                </div>
              ) : (
                <button
                  type="button"
                  disabled={isClosed}
                  onClick={onOpenPlanMarkerEditor}
                  className="flex h-12 w-20 flex-col items-center justify-center gap-0.5 rounded-lg border border-dashed border-[#A8A29E] bg-[#FAF9F6] px-1 text-center text-[10px] font-semibold text-[#57534E] transition-colors hover:border-[#EA580C] hover:text-[#EA580C] disabled:opacity-50 lg:h-20 lg:w-28 lg:gap-1 lg:rounded-xl lg:px-2 lg:text-[11px] dark:border-[#57534E] dark:bg-[#1E1B18] dark:text-[#A8A29E]"
                >
                  <MapIcon className="h-4 w-4 shrink-0 lg:h-5 lg:w-5" />
                  <span>Plan {draft.planIndex}</span>
                </button>
              )}
            </div>
          </div>
        </div>

        {/* SECTION 6: Single-row Reference Photo (from row 3) */}
        <ReferencePhotoCard
          title={`6. Rif. punto ${toPointTarget}`}
          imagePath={draft.refAImgPath}
          photoSource={photoSource}
          canEdit={draft.refARawPath !== null && !isClosed}
          disabled={isClosed}
          onCapture={() =>
            photoSource === 'GALLERY'
              ? onPickRefFromGallery(false)
              : onOpenCameraForRef(false)
          }
          onEdit={() => onEditRefCrosshair(false)}
          onRemove={() => onRemoveRefPhoto(false)}
          onPreview={() => {
            if (draft.refAImgPath) {
              onPreviewPhoto(
                draft.refAImgPath,
                `6. Riferimento punto ${toPointTarget}`,
              );
            }
          }}
        />

        <button
          type="button"
          disabled={isClosed}
          onClick={onAddPoint}
          className="flex h-11 w-full items-center justify-center gap-2 rounded-[12px] bg-[#6E8B6B] px-4 text-sm font-bold text-white transition-colors hover:bg-[#5E785B] disabled:cursor-not-allowed disabled:opacity-50 lg:h-[52px] lg:rounded-[14px] lg:text-base dark:bg-[#8CAE88] dark:text-[#142414]"
        >
          <PlusCircle className="h-4 w-4 lg:h-5 lg:w-5" />
          <span>
            {isClosed ? 'Progetto chiuso (riapri con Modifica)' : 'Aggiungi punto a tabella'}
          </span>
        </button>
      </div>
    </section>
  );
}

function PlanThumbnailCanvas({
  planImgPath,
  markerParams,
  fromParams,
  fromLabelText,
  labelText,
  measureText,
}: {
  planImgPath: string;
  markerParams: CrosshairParams | null;
  fromParams: CrosshairParams | null;
  fromLabelText: string;
  labelText: string;
  measureText: string;
}) {
  const canvasRef = useRef<HTMLCanvasElement | null>(null);
  const boxRef = useRef<HTMLDivElement | null>(null);

  const drawOverlay = useCallback(() => {
    const canvas = canvasRef.current;
    const box = boxRef.current;
    if (!canvas || !box) return;
    const rect = box.getBoundingClientRect();
    const dpr = window.devicePixelRatio || 1;
    const w = Math.max(1, Math.round(rect.width));
    const h = Math.max(1, Math.round(rect.height));

    if (canvas.width !== w * dpr || canvas.height !== h * dpr) {
      canvas.width = w * dpr;
      canvas.height = h * dpr;
    }

    const ctx = canvas.getContext('2d');
    if (!ctx) return;
    ctx.setTransform(dpr, 0, 0, dpr, 0, 0);
    ctx.clearRect(0, 0, w, h);
    if (fromParams && markerParams) {
      drawPlanQuotaSegmentOverlay(ctx, w, h, {
        fromParams,
        toParams: markerParams,
        measureLabel: measureText,
      });
    }
    if (fromParams) {
      drawPlanMarkerOverlay(ctx, w, h, fromParams, fromLabelText, {
        variant: 'DA',
      });
    }
    if (markerParams) {
      drawPlanMarkerOverlay(ctx, w, h, markerParams, labelText, {
        variant: 'A',
      });
    }
  }, [fromLabelText, fromParams, labelText, markerParams, measureText]);

  useEffect(() => {
    drawOverlay();
    const unsub = subscribeReticleReady(() => drawOverlay());
    const observer = new ResizeObserver(() => drawOverlay());
    if (boxRef.current) observer.observe(boxRef.current);
    return () => {
      unsub();
      observer.disconnect();
    };
  }, [drawOverlay]);

  return (
    <div ref={boxRef} className="relative h-full w-full">
      <img
        src={planImgPath}
        alt="Miniatura planimetria selezionata"
        className="h-full w-full object-cover"
      />
      <canvas
        ref={canvasRef}
        className="pointer-events-none absolute inset-0 h-full w-full"
      />
    </div>
  );
}

interface VoiceFieldRowProps {
  id: string;
  value: string;
  disabled?: boolean;
  onChange: (value: string) => void;
  placeholder: string;
  isListening: boolean;
  onToggleVoice: () => void;
}

function VoiceFieldRow({
  id,
  value,
  disabled,
  onChange,
  placeholder,
  isListening,
  onToggleVoice,
}: VoiceFieldRowProps) {
  return (
    <div className="flex items-center gap-1.5 lg:gap-2">
      <input
        id={id}
        type="text"
        value={value}
        disabled={disabled}
        onChange={(e) => onChange(e.target.value)}
        placeholder={placeholder}
        className="h-9 min-w-0 flex-1 rounded-[9px] border border-[#A8A29E]/60 bg-[#FAF9F6] px-2.5 text-[13px] text-[#1C1917] placeholder:text-[#57534E]/70 focus:border-[#EA580C] focus:outline-none disabled:opacity-60 lg:h-11 lg:rounded-[10px] lg:px-3.5 lg:text-[15px] dark:border-[#57534E] dark:bg-[#292420] dark:text-[#F5F5F4] dark:placeholder:text-[#A8A29E]/70 dark:focus:border-[#FB923C]"
      />
      <button
        type="button"
        disabled={disabled}
        onClick={onToggleVoice}
        aria-label={isListening ? 'Ferma dettatura' : 'Detta con microfono'}
        title={isListening ? 'Ferma dettatura' : 'Detta con microfono'}
        className={`flex h-9 w-9 shrink-0 items-center justify-center rounded-[9px] text-white transition-colors disabled:opacity-50 lg:h-11 lg:w-11 lg:rounded-xl ${
          isListening
            ? 'bg-[#DC2626] hover:bg-[#B91C1C]'
            : 'bg-[#EA580C] hover:bg-[#D44E0A] dark:bg-[#FB923C] dark:text-[#2B1204]'
        }`}
      >
        {isListening ? (
          <Square className="h-4 w-4 lg:h-5 lg:w-5" />
        ) : (
          <Mic className="h-4 w-4 lg:h-5 lg:w-5" />
        )}
      </button>
    </div>
  );
}

interface ReferencePhotoCardProps {
  title: string;
  imagePath: string | null;
  photoSource: PhotoSource;
  canEdit: boolean;
  disabled?: boolean;
  onCapture: () => void;
  onEdit: () => void;
  onRemove: () => void;
  onPreview: () => void;
}

function ReferencePhotoCard({
  title,
  imagePath,
  photoSource,
  canEdit,
  disabled,
  onCapture,
  onEdit,
  onRemove,
  onPreview,
}: ReferencePhotoCardProps) {
  return (
    <div className="flex flex-col gap-2 rounded-[12px] border border-[#A8A29E]/40 bg-[#F1EFEA] p-2 lg:rounded-[14px] lg:p-3 dark:border-[#57534E]/50 dark:bg-[#292420]">
      <div className="flex items-center justify-between gap-2">
        <p className="min-w-0 flex-1 truncate text-[11px] font-bold text-[#57534E] lg:text-[13px] dark:text-[#A8A29E]">
          {title}
        </p>

        <div className="flex shrink-0 items-center gap-1.5">
          {imagePath && (
            <div className="flex items-center gap-1 lg:hidden">
              <div className="relative h-9 w-11 overflow-hidden rounded-lg border border-[#A8A29E]/55 bg-[#1C1917]">
                <button
                  type="button"
                  onClick={onPreview}
                  aria-label={`Anteprima ${title}`}
                  className="h-full w-full cursor-zoom-in"
                >
                  <img
                    src={imagePath}
                    alt={title}
                    className="h-full w-full object-cover"
                  />
                </button>
                {!disabled && (
                  <button
                    type="button"
                    onClick={onRemove}
                    aria-label={`Rimuovi foto ${title}`}
                    className="absolute top-0.5 right-0.5 flex h-4 w-4 items-center justify-center rounded-full bg-[#DC2626] text-white"
                  >
                    <X className="h-2.5 w-2.5" />
                  </button>
                )}
              </div>
              {canEdit && (
                <button
                  type="button"
                  onClick={onEdit}
                  title="Regola mirino"
                  aria-label="Regola mirino"
                  className="flex h-9 w-9 items-center justify-center rounded-[9px] bg-black/80 text-white"
                >
                  <SlidersHorizontal className="h-3.5 w-3.5" />
                </button>
              )}
            </div>
          )}

          <button
            type="button"
            disabled={disabled}
            onClick={onCapture}
            className="flex h-9 shrink-0 items-center justify-center gap-1.5 rounded-[9px] bg-[#EA580C] px-3 text-xs font-bold text-white whitespace-nowrap transition-colors hover:bg-[#D44E0A] disabled:opacity-50 lg:h-10 lg:rounded-[10px] lg:px-4 dark:bg-[#FB923C] dark:text-[#2B1204]"
          >
            {photoSource === 'GALLERY' ? (
              <ImageIcon className="h-3.5 w-3.5 shrink-0 lg:h-4 lg:w-4" />
            ) : (
              <Crosshair className="h-3.5 w-3.5 shrink-0 lg:h-4 lg:w-4" />
            )}
            <span>{photoSource === 'GALLERY' ? 'Galleria' : 'Scatta'}</span>
          </button>
        </div>
      </div>

      {imagePath && (
        <div className="relative hidden h-28 w-full overflow-hidden rounded-[10px] bg-[#1C1917] lg:block">
          <button
            type="button"
            onClick={onPreview}
            className="h-full w-full cursor-zoom-in"
          >
            <img
              src={imagePath}
              alt={title}
              className="h-full w-full object-cover"
            />
          </button>

          {!disabled && (
            <button
              type="button"
              onClick={onRemove}
              aria-label={`Rimuovi foto ${title}`}
              className="absolute top-1.5 right-1.5 flex h-[30px] w-[30px] items-center justify-center rounded-full bg-[#DC2626] text-white transition-transform hover:scale-105"
            >
              <X className="h-3.5 w-3.5" />
            </button>
          )}

          {canEdit && (
            <button
              type="button"
              onClick={onEdit}
              className="absolute bottom-1.5 left-1.5 inline-flex items-center gap-1 rounded-lg bg-black/80 px-2.5 py-1 text-[11px] font-bold text-white transition-colors hover:bg-black"
            >
              <SlidersHorizontal className="h-3 w-3" />
              <span>Regola mirino</span>
            </button>
          )}
        </div>
      )}
    </div>
  );
}
