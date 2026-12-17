import { useCallback, useEffect, useRef, useState } from 'react';
import { ArrowLeft, Check, Crosshair } from 'lucide-react';
import {
  drawCrosshairOverlay,
  subscribeReticleReady,
} from '../services/crosshairRenderer';
import { getImageAspectRatio } from '../services/imageUtils';
import {
  CrosshairEditTarget,
  CrosshairParams,
  DEFAULT_CROSSHAIR_PARAMS,
} from '../types/survey';

interface CrosshairEditorModalProps {
  target: CrosshairEditTarget;
  toPointLabel?: string;
  onConfirm: (params: CrosshairParams) => void;
  onCancel: () => void;
}

export function CrosshairEditorModal({
  target,
  toPointLabel,
  onConfirm,
  onCancel,
}: CrosshairEditorModalProps) {
  const [params, setParams] = useState<CrosshairParams>(target.initialParams);
  const [aspectRatio, setAspectRatio] = useState<number>(4 / 3);
  const canvasRef = useRef<HTMLCanvasElement | null>(null);
  const containerRef = useRef<HTMLDivElement | null>(null);
  const draggingRef = useRef(false);

  useEffect(() => {
    setParams(target.initialParams);
    let active = true;
    getImageAspectRatio(target.rawPath).then((ratio) => {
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
    drawCrosshairOverlay(ctx, width, height, params);
  }, [params]);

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

  const updatePositionFromPointer = (clientX: number, clientY: number) => {
    const container = containerRef.current;
    if (!container) return;
    const rect = container.getBoundingClientRect();
    if (rect.width <= 0 || rect.height <= 0) return;
    const xPct = Math.min(95, Math.max(5, ((clientX - rect.left) / rect.width) * 100));
    const yPct = Math.min(95, Math.max(5, ((clientY - rect.top) / rect.height) * 100));
    setParams((prev) => ({ ...prev, xPct, yPct }));
  };

  const angleSign = params.angleDeg >= 0 ? '+' : '';

  return (
    <div
      role="dialog"
      aria-modal="true"
      className="fixed inset-0 z-50 flex flex-col bg-black text-white"
    >
      {/* Top Bar */}
      <div className="flex items-center gap-2 pl-[max(0.75rem,env(safe-area-inset-left,0px))] pr-[max(0.75rem,env(safe-area-inset-right,0px))] pt-[max(0.625rem,env(safe-area-inset-top,0px))] pb-2.5">
        <button
          type="button"
          onClick={onCancel}
          aria-label="Annulla calibrazione"
          className="flex h-11 w-11 items-center justify-center rounded-xl text-white transition-colors hover:bg-white/10"
        >
          <ArrowLeft className="h-5 w-5" />
        </button>
        <h2 className="truncate text-base font-bold">
          {target.isDa
            ? '5. Calibra Mirino - Punto DAL PUNTO'
            : `6. Calibra Mirino - Punto ${toPointLabel?.trim() || 'AL PUNTO'}`}
        </h2>
      </div>

      <p className="px-4 pb-2 text-center text-[13px] text-[#D6D3D1]">
        Trascina sulla foto o usa i cursori per collimare il reticolo
      </p>

      {/* Interactive Image + Crosshair Canvas */}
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
          className="relative max-h-full max-w-full cursor-crosshair touch-none overflow-hidden rounded-[14px] border-2 border-[#DC2626]"
        >
          <img
            src={target.rawPath}
            alt="Foto di riferimento da collimare"
            draggable={false}
            className="h-full w-full select-none object-cover"
          />
          <canvas
            ref={canvasRef}
            className="pointer-events-none absolute inset-0 h-full w-full"
          />
        </div>
      </div>

      {/* Bottom Controls Sheet */}
      <div className="rounded-t-[20px] bg-[#1C1917] px-4 pt-4 pb-[max(1rem,env(safe-area-inset-bottom,0px))]">
        <div className="mx-auto max-w-2xl space-y-2.5">
          <SliderRow
            label="Posizione X"
            valueText={`${params.xPct.toFixed(1)}%`}
            value={params.xPct}
            min={5}
            max={95}
            step={0.1}
            onChange={(xPct) => setParams((p) => ({ ...p, xPct }))}
          />
          <SliderRow
            label="Posizione Y"
            valueText={`${params.yPct.toFixed(1)}%`}
            value={params.yPct}
            min={5}
            max={95}
            step={0.1}
            onChange={(yPct) => setParams((p) => ({ ...p, yPct }))}
          />

          <div className="grid grid-cols-2 gap-3">
            <SliderRow
              label="Scala"
              valueText={`${params.scale.toFixed(1)}x`}
              value={params.scale}
              min={0.6}
              max={2.2}
              step={0.05}
              onChange={(scale) => setParams((p) => ({ ...p, scale }))}
            />
            <SliderRow
              label="Angolo"
              valueText={`${angleSign}${params.angleDeg.toFixed(1)}°`}
              value={params.angleDeg}
              min={-45}
              max={45}
              step={0.5}
              onChange={(angleDeg) => setParams((p) => ({ ...p, angleDeg }))}
            />
          </div>

          <div className="flex items-center gap-2.5 pt-1.5">
            <button
              type="button"
              onClick={() => setParams({ ...DEFAULT_CROSSHAIR_PARAMS })}
              className="flex h-12 items-center justify-center gap-1.5 rounded-xl border border-[#A8A29E]/50 px-4 text-sm font-bold text-white transition-colors hover:bg-white/10"
            >
              <Crosshair className="h-4 w-4" />
              <span>Centra</span>
            </button>

            <button
              type="button"
              onClick={() => onConfirm(params)}
              className="flex h-12 flex-1 items-center justify-center gap-1.5 rounded-xl bg-[#6E8B6B] px-4 text-sm font-extrabold text-white transition-colors hover:bg-[#5E785B]"
            >
              <Check className="h-4 w-4" />
              <span>Conferma e Salva Foto</span>
            </button>
          </div>
        </div>
      </div>
    </div>
  );
}

function SliderRow({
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
