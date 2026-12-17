import { useCallback, useEffect, useRef, useState } from 'react';
import { ArrowLeft, Check, Crosshair, Trash2 } from 'lucide-react';
import {
  drawPlanMarkerOverlay,
  drawPlanQuotaSegmentOverlay,
  subscribeReticleReady,
} from '../services/crosshairRenderer';
import { getImageAspectRatio } from '../services/imageUtils';
import { formatMeasureQuotaLabel } from '../services/planResolver';
import {
  CrosshairParams,
  DEFAULT_PLAN_CROSSHAIR_PARAMS,
  PlanEditTarget,
  PlanExistingMarker,
} from '../types/survey';

type ActivePinMode = 'DA' | 'A';

interface PlanPointModalProps {
  target: PlanEditTarget;
  onConfirm: (
    toParams: CrosshairParams | null,
    fromParams: CrosshairParams | null,
  ) => void;
  onRemoveMarker?: () => void;
  onCancel: () => void;
}

function findInitialFromParams(target: PlanEditTarget): CrosshairParams | null {
  if (target.initialFromParams) return target.initialFromParams;
  const key = (target.fromLabelText ?? '').trim().toLowerCase();
  if (!key) return null;
  const match = target.existingMarkers.find(
    (m: PlanExistingMarker) =>
      m.label.trim().toLowerCase() === key ||
      m.code.trim().toLowerCase() === key ||
      Boolean(m.pointNames?.some((n) => n.trim().toLowerCase() === key)),
  );
  return match ? match.params : null;
}

export function PlanPointModal({
  target,
  onConfirm,
  onRemoveMarker,
  onCancel,
}: PlanPointModalProps) {
  const [activePin, setActivePin] = useState<ActivePinMode>('A');
  const [toParams, setToParams] = useState<CrosshairParams | null>(
    target.initialParams ?? { ...DEFAULT_PLAN_CROSSHAIR_PARAMS },
  );
  const [fromParams, setFromParams] = useState<CrosshairParams | null>(() =>
    findInitialFromParams(target),
  );
  const [aspectRatio, setAspectRatio] = useState<number>(4 / 3);
  const canvasRef = useRef<HTMLCanvasElement | null>(null);
  const containerRef = useRef<HTMLDivElement | null>(null);
  const draggingRef = useRef(false);

  useEffect(() => {
    setActivePin('A');
    setToParams(target.initialParams ?? { ...DEFAULT_PLAN_CROSSHAIR_PARAMS });
    setFromParams(findInitialFromParams(target));
    let active = true;
    getImageAspectRatio(target.planImgPath).then((ratio) => {
      if (active) setAspectRatio(ratio);
    });
    return () => {
      active = false;
    };
  }, [target]);

  useEffect(() => {
    const onKeyDown = (e: KeyboardEvent) => {
      if (e.key === 'Escape') onCancel();
    };
    window.addEventListener('keydown', onKeyDown);
    return () => window.removeEventListener('keydown', onKeyDown);
  }, [onCancel]);

  const fromLabel = target.fromLabelText?.trim() || 'DA';
  const toLabel = target.labelText.trim() || 'Punto';
  const measureLabel = formatMeasureQuotaLabel(target.measureText ?? '');

  const currentParams = activePin === 'DA' ? fromParams : toParams;
  const activeEditorParams = currentParams ?? { ...DEFAULT_PLAN_CROSSHAIR_PARAMS };

  const redrawOverlay = useCallback(() => {
    const canvas = canvasRef.current;
    const container = containerRef.current;
    if (!canvas || !container) return;
    const rect = container.getBoundingClientRect();
    const dpr = window.devicePixelRatio || 1;
    const width = Math.max(1, Math.round(rect.width));
    const height = Math.max(1, Math.round(rect.height));

    if (canvas.width !== width * dpr || canvas.height !== height * dpr) {
      canvas.width = width * dpr;
      canvas.height = height * dpr;
    }

    const ctx = canvas.getContext('2d');
    if (!ctx) return;
    ctx.setTransform(dpr, 0, 0, dpr, 0, 0);
    ctx.clearRect(0, 0, width, height);

    // Draw existing saved markers faintly
    target.existingMarkers.forEach((marker) => {
      drawPlanMarkerOverlay(
        ctx,
        width,
        height,
        marker.params,
        marker.label || marker.code,
        { isSecondary: true },
      );
    });

    // Draw live quota segment + distance label when both pins exist
    if (fromParams && toParams) {
      drawPlanQuotaSegmentOverlay(ctx, width, height, {
        fromParams,
        toParams,
        measureLabel,
      });
    }

    if (fromParams) {
      drawPlanMarkerOverlay(ctx, width, height, fromParams, fromLabel, {
        variant: 'DA',
        isSecondary: activePin !== 'DA',
      });
    }

    if (toParams) {
      drawPlanMarkerOverlay(ctx, width, height, toParams, toLabel, {
        variant: 'A',
        isSecondary: activePin !== 'A',
      });
    }
  }, [
    activePin,
    fromLabel,
    fromParams,
    measureLabel,
    target.existingMarkers,
    toLabel,
    toParams,
  ]);

  useEffect(() => {
    redrawOverlay();
    const unsubReticle = subscribeReticleReady(() => redrawOverlay());
    const observer = new ResizeObserver(() => redrawOverlay());
    if (containerRef.current) observer.observe(containerRef.current);
    return () => {
      unsubReticle();
      observer.disconnect();
    };
  }, [redrawOverlay]);

  const setActivePinParams = (
    updater: (prev: CrosshairParams) => CrosshairParams,
  ) => {
    if (activePin === 'DA') {
      setFromParams((prev) =>
        updater(prev ?? { ...DEFAULT_PLAN_CROSSHAIR_PARAMS }),
      );
    } else {
      setToParams((prev) =>
        updater(prev ?? { ...DEFAULT_PLAN_CROSSHAIR_PARAMS }),
      );
    }
  };

  const updatePositionFromPointer = (clientX: number, clientY: number) => {
    const container = containerRef.current;
    if (!container) return;
    const rect = container.getBoundingClientRect();
    if (rect.width <= 0 || rect.height <= 0) return;
    const xPct = Math.min(97, Math.max(3, ((clientX - rect.left) / rect.width) * 100));
    const yPct = Math.min(97, Math.max(3, ((clientY - rect.top) / rect.height) * 100));
    setActivePinParams((prev) => ({ ...prev, xPct, yPct }));
  };

  const handleClearActivePin = () => {
    if (activePin === 'DA') {
      setFromParams(null);
    } else if (fromParams) {
      setToParams(null);
    } else if (onRemoveMarker) {
      onRemoveMarker();
    }
  };

  return (
    <div
      role="dialog"
      aria-modal="true"
      className="fixed inset-0 z-50 flex flex-col bg-black text-white"
    >
      <div className="flex items-center justify-between gap-2 pl-[max(0.75rem,env(safe-area-inset-left,0px))] pr-[max(0.75rem,env(safe-area-inset-right,0px))] pt-[max(0.625rem,env(safe-area-inset-top,0px))] pb-2.5">
        <div className="flex min-w-0 items-center gap-2">
          <button
            type="button"
            onClick={onCancel}
            aria-label="Chiudi editor planimetria"
            className="flex h-11 w-11 shrink-0 items-center justify-center rounded-xl text-white transition-colors hover:bg-white/10"
          >
            <ArrowLeft className="h-5 w-5" />
          </button>
          <div className="min-w-0">
            <h2 className="truncate text-base font-bold">
              Posiziona su Planimetria {target.planIndex}
            </h2>
            <p className="truncate text-xs text-[#D6D3D1]">
              {fromLabel} → {toLabel}
              {measureLabel ? ` (${measureLabel})` : ''}
            </p>
          </div>
        </div>

        {(currentParams || (onRemoveMarker && target.initialParams)) && (
          <button
            type="button"
            onClick={() => {
              if (activePin === 'DA' && fromParams) {
                handleClearActivePin();
              } else if (onRemoveMarker && target.initialParams) {
                onRemoveMarker();
              } else {
                handleClearActivePin();
              }
            }}
            title={`Rimuovi pin ${activePin}`}
            className="flex h-10 shrink-0 items-center gap-1.5 rounded-xl border border-[#F87171]/50 px-3 text-xs font-bold text-[#FCA5A5] transition-colors hover:bg-[#DC2626]/20"
          >
            <Trash2 className="h-4 w-4" />
            <span>{activePin === 'DA' ? 'Rimuovi DA' : 'Rimuovi'}</span>
          </button>
        )}
      </div>

      <p className="px-4 pb-2 text-center text-[12px] text-[#D6D3D1]">
        Seleziona Pin DA (riga 2) o Pin A (riga 3), poi tocca o trascina sulla planimetria
      </p>

      <div className="flex min-h-0 flex-1 items-center justify-center p-3">
        <div
          ref={containerRef}
          style={{ aspectRatio: String(aspectRatio) }}
          onPointerDown={(e) => {
            draggingRef.current = true;
            e.currentTarget.setPointerCapture(e.pointerId);
            updatePositionFromPointer(e.clientX, e.clientY);
          }}
          onPointerMove={(e) => {
            if (!draggingRef.current) return;
            updatePositionFromPointer(e.clientX, e.clientY);
          }}
          onPointerUp={() => {
            draggingRef.current = false;
          }}
          onPointerCancel={() => {
            draggingRef.current = false;
          }}
          className="relative max-h-full max-w-full cursor-crosshair touch-none overflow-hidden rounded-[14px] border-2 border-[#DC2626] bg-[#1C1917]"
        >
          <img
            src={target.planImgPath}
            alt={`Planimetria ${target.planIndex}`}
            draggable={false}
            className="h-full w-full select-none object-contain"
          />
          <canvas
            ref={canvasRef}
            className="pointer-events-none absolute inset-0 h-full w-full"
          />
        </div>
      </div>

      <div className="rounded-t-[20px] bg-[#1C1917] px-4 pt-3.5 pb-[max(1rem,env(safe-area-inset-bottom,0px))]">
        <div className="mx-auto max-w-2xl space-y-2.5">
          {/* Pin 2 (DA) | Pin 3 (A) Selector */}
          <div className="grid grid-cols-2 gap-2 rounded-xl border border-[#44403C] bg-[#292420] p-1">
            <button
              type="button"
              onClick={() => setActivePin('DA')}
              aria-pressed={activePin === 'DA'}
              className={`flex min-h-10 items-center justify-center gap-1.5 rounded-lg px-2.5 py-1.5 text-xs transition-colors ${
                activePin === 'DA'
                  ? 'border border-[#60A5FA]/80 bg-[#1E3A8A]/45 font-bold text-white'
                  : 'border border-transparent font-medium text-[#D6D3D1] hover:text-white'
              }`}
            >
              <span
                className={`h-2.5 w-2.5 shrink-0 rounded-full ${
                  fromParams ? 'bg-[#3B82F6]' : 'border border-[#9CA3AF]'
                }`}
              />
              <span className="truncate">2. DA: {fromLabel}</span>
            </button>

            <button
              type="button"
              onClick={() => setActivePin('A')}
              aria-pressed={activePin === 'A'}
              className={`flex min-h-10 items-center justify-center gap-1.5 rounded-lg px-2.5 py-1.5 text-xs transition-colors ${
                activePin === 'A'
                  ? 'border border-[#F87171]/80 bg-[#7F1D1D]/45 font-bold text-white'
                  : 'border border-transparent font-medium text-[#D6D3D1] hover:text-white'
              }`}
            >
              <span
                className={`h-2.5 w-2.5 shrink-0 rounded-full ${
                  toParams ? 'bg-[#EF4444]' : 'border border-[#9CA3AF]'
                }`}
              />
              <span className="truncate">3. A: {toLabel}</span>
            </button>
          </div>

          <div className="grid grid-cols-2 gap-3">
            <PlanSliderRow
              label={`Posizione X (${activePin})`}
              valueText={`${activeEditorParams.xPct.toFixed(1)}%`}
              value={activeEditorParams.xPct}
              min={3}
              max={97}
              step={0.2}
              onChange={(xPct) =>
                setActivePinParams((p) => ({ ...p, xPct }))
              }
            />
            <PlanSliderRow
              label={`Posizione Y (${activePin})`}
              valueText={`${activeEditorParams.yPct.toFixed(1)}%`}
              value={activeEditorParams.yPct}
              min={3}
              max={97}
              step={0.2}
              onChange={(yPct) =>
                setActivePinParams((p) => ({ ...p, yPct }))
              }
            />
          </div>

          <PlanSliderRow
            label={`Dimensione reticolo (${activePin})`}
            valueText={`${activeEditorParams.scale.toFixed(2)}x`}
            value={activeEditorParams.scale}
            min={0.3}
            max={2.0}
            step={0.05}
            onChange={(scale) =>
              setActivePinParams((p) => ({ ...p, scale }))
            }
          />

          <div className="flex items-center gap-2.5 pt-1">
            <button
              type="button"
              onClick={() =>
                setActivePinParams(() => ({ ...DEFAULT_PLAN_CROSSHAIR_PARAMS }))
              }
              className="flex h-12 items-center justify-center gap-1.5 rounded-xl border border-[#A8A29E]/50 px-4 text-sm font-bold text-white transition-colors hover:bg-white/10"
            >
              <Crosshair className="h-4 w-4" />
              <span>Centra</span>
            </button>

            <button
              type="button"
              onClick={() => onConfirm(toParams, fromParams)}
              disabled={!toParams && !fromParams}
              className="flex h-12 flex-1 items-center justify-center gap-1.5 rounded-xl bg-[#6E8B6B] px-4 text-sm font-extrabold text-white transition-colors hover:bg-[#5E785B] disabled:opacity-45"
            >
              <Check className="h-4 w-4" />
              <span>Conferma su Planimetria {target.planIndex}</span>
            </button>
          </div>
        </div>
      </div>
    </div>
  );
}

function PlanSliderRow({
  label,
  valueText,
  value,
  min,
  max,
  step,
  onChange,
}: {
  label: string;
  valueText: string;
  value: number;
  min: number;
  max: number;
  step: number;
  onChange: (val: number) => void;
}) {
  return (
    <div className="space-y-1">
      <div className="flex items-center justify-between text-[11px] font-bold">
        <span className="text-[#D6D3D1]">{label}</span>
        <span className="font-mono tabular-nums text-[#FB923C]">{valueText}</span>
      </div>
      <input
        type="range"
        min={min}
        max={max}
        step={step}
        value={value}
        onChange={(e) => onChange(parseFloat(e.target.value))}
        className="h-2 w-full cursor-pointer accent-[#EA580C]"
      />
    </div>
  );
}
