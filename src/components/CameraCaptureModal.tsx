import { ChangeEvent, useCallback, useEffect, useRef, useState } from 'react';
import { Camera, Crosshair, Image as ImageIcon, X } from 'lucide-react';
import {
  drawCrosshairOverlay,
  subscribeReticleReady,
} from '../services/crosshairRenderer';
import { normalizeImageFileToJpeg } from '../services/imageUtils';
import {
  CameraCaptureMode,
  CrosshairParams,
  DEFAULT_CROSSHAIR_PARAMS,
  DistoModel,
  getDistoLabel,
} from '../types/survey';

interface CameraCaptureModalProps {
  mode: CameraCaptureMode;
  distoModel: DistoModel;
  toPointLabel?: string;
  onCaptured: (dataUrl: string, liveParams: CrosshairParams) => void;
  onPickFromGallery: () => void;
  onClose: () => void;
}

export function CameraCaptureModal({
  mode,
  distoModel,
  toPointLabel,
  onCaptured,
  onPickFromGallery,
  onClose,
}: CameraCaptureModalProps) {
  const videoRef = useRef<HTMLVideoElement | null>(null);
  const canvasRef = useRef<HTMLCanvasElement | null>(null);
  const previewBoxRef = useRef<HTMLDivElement | null>(null);
  const nativeCameraInputRef = useRef<HTMLInputElement | null>(null);
  const draggingRef = useRef(false);

  const [crosshairParams, setCrosshairParams] = useState<CrosshairParams>({
    ...DEFAULT_CROSSHAIR_PARAMS,
  });
  const [cameraError, setCameraError] = useState<string | null>(null);
  const [isCameraReady, setIsCameraReady] = useState(false);

  const isCrosshairMode =
    mode === 'REF_DA_CROSSHAIR' || mode === 'REF_A_CROSSHAIR';
  const isPlanMode = mode === 'PLAN_1' || mode === 'PLAN_2';

  useEffect(() => {
    let stream: MediaStream | null = null;
    let cancelled = false;

    async function startCamera() {
      if (!navigator.mediaDevices || !navigator.mediaDevices.getUserMedia) {
        setCameraError('Fotocamera non supportata dal browser.');
        return;
      }
      try {
        stream = await navigator.mediaDevices.getUserMedia({
          video: { facingMode: { ideal: 'environment' } },
          audio: false,
        });
        if (cancelled) {
          stream.getTracks().forEach((t) => t.stop());
          return;
        }
        if (videoRef.current) {
          videoRef.current.srcObject = stream;
          await videoRef.current.play();
          setIsCameraReady(true);
        }
      } catch (err) {
        if (!cancelled) {
          const msg =
            err instanceof Error ? err.message : 'Fotocamera non disponibile.';
          setCameraError(msg);
        }
      }
    }

    startCamera();
    return () => {
      cancelled = true;
      if (stream) {
        stream.getTracks().forEach((t) => t.stop());
      }
    };
  }, []);

  useEffect(() => {
    const onKeyDown = (e: KeyboardEvent) => {
      if (e.key === 'Escape') onClose();
    };
    window.addEventListener('keydown', onKeyDown);
    return () => window.removeEventListener('keydown', onKeyDown);
  }, [onClose]);

  const redrawOverlay = useCallback(() => {
    const canvas = canvasRef.current;
    const box = previewBoxRef.current;
    if (!canvas || !box) return;
    const rect = box.getBoundingClientRect();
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

    if (isCrosshairMode) {
      drawCrosshairOverlay(ctx, width, height, crosshairParams);
    } else if (isPlanMode) {
      const margin = 18;
      ctx.strokeStyle = 'rgba(234, 88, 12, 0.85)';
      ctx.lineWidth = 2;
      ctx.setLineDash([8, 6]);
      ctx.strokeRect(margin, margin, width - margin * 2, height - margin * 2);
      ctx.setLineDash([]);
    } else {
      // Disto LCD guide rectangle
      const boxW = width * 0.78;
      const boxH = height * 0.48;
      const left = (width - boxW) / 2;
      const top = (height - boxH) / 2;
      ctx.strokeStyle = '#EA580C';
      ctx.lineWidth = 3;
      ctx.beginPath();
      ctx.roundRect(left, top, boxW, boxH, 12);
      ctx.stroke();
    }
  }, [crosshairParams, isCrosshairMode, isPlanMode]);

  useEffect(() => {
    redrawOverlay();
    const unsubReticle = isCrosshairMode
      ? subscribeReticleReady(() => redrawOverlay())
      : () => {};
    const observer = new ResizeObserver(() => redrawOverlay());
    if (previewBoxRef.current) observer.observe(previewBoxRef.current);
    return () => {
      unsubReticle();
      observer.disconnect();
    };
  }, [redrawOverlay, isCrosshairMode]);

  const updateCrosshairFromPointer = (clientX: number, clientY: number) => {
    if (!isCrosshairMode) return;
    const box = previewBoxRef.current;
    if (!box) return;
    const rect = box.getBoundingClientRect();
    if (rect.width <= 0 || rect.height <= 0) return;
    const xPct = Math.min(95, Math.max(5, ((clientX - rect.left) / rect.width) * 100));
    const yPct = Math.min(95, Math.max(5, ((clientY - rect.top) / rect.height) * 100));
    setCrosshairParams((prev) => ({ ...prev, xPct, yPct }));
  };

  const maxDimForMode =
    mode === 'SCREEN_OCR' ? 1280 : isPlanMode ? 2048 : 1440;

  const handleCapture = () => {
    const video = videoRef.current;
    if (!video || video.videoWidth <= 0 || video.videoHeight <= 0) return;

    const maxSide = Math.max(video.videoWidth, video.videoHeight);
    const scale = maxSide > maxDimForMode ? maxDimForMode / maxSide : 1;
    const targetW = Math.max(1, Math.round(video.videoWidth * scale));
    const targetH = Math.max(1, Math.round(video.videoHeight * scale));

    const offscreen = document.createElement('canvas');
    offscreen.width = targetW;
    offscreen.height = targetH;
    const ctx = offscreen.getContext('2d');
    if (!ctx) return;
    ctx.drawImage(video, 0, 0, targetW, targetH);
    const dataUrl = offscreen.toDataURL('image/jpeg', 0.88);
    onCaptured(dataUrl, crosshairParams);
  };

  const handleNativeCameraFile = async (e: ChangeEvent<HTMLInputElement>) => {
    const file = e.target.files?.[0];
    if (!file) return;
    try {
      const dataUrl = await normalizeImageFileToJpeg(file, maxDimForMode, 0.88);
      onCaptured(dataUrl, crosshairParams);
    } catch {
      setCameraError('Impossibile elaborare la foto scattata.');
    }
  };

  const titleText = (() => {
    switch (mode) {
      case 'SCREEN_OCR':
        return `1. Inquadra schermo ${getDistoLabel(distoModel)}`;
      case 'REF_DA_CROSSHAIR':
        return '5. Collima Rif. punto DAL PUNTO';
      case 'REF_A_CROSSHAIR':
        return `6. Collima Rif. punto ${toPointLabel?.trim() || 'AL PUNTO'}`;
      case 'PLAN_1':
        return 'Acquisisci Planimetria 1';
      case 'PLAN_2':
        return 'Acquisisci Planimetria 2';
      case 'OPENING_PHOTO':
        return `Foto serramento${toPointLabel?.trim() ? ` — ${toPointLabel.trim()}` : ''}`;
    }
  })();

  return (
    <div
      role="dialog"
      aria-modal="true"
      className="fixed inset-0 z-50 flex flex-col bg-black text-white"
    >
      {/* Top Bar */}
      <div className="flex items-center justify-between gap-2 px-[max(0.75rem,env(safe-area-inset-left,0px))] pr-[max(0.75rem,env(safe-area-inset-right,0px))] pt-[max(0.625rem,env(safe-area-inset-top,0px))] pb-2.5">
        <div className="flex min-w-0 flex-1 items-center gap-2">
          {mode === 'SCREEN_OCR' && (
            <img
              src={
                distoModel === 'CLASSIC'
                  ? '/assets/aistudio/image_b9adcbd8.png'
                  : '/assets/aistudio/image_b461c77c.png'
              }
              alt={getDistoLabel(distoModel)}
              referrerPolicy="no-referrer"
              className="h-8 w-5 shrink-0 rounded-[4px] bg-[#1C1917] object-cover ring-1 ring-white/30"
            />
          )}
          <h2 className="min-w-0 flex-1 truncate text-base font-bold">{titleText}</h2>
        </div>
        {isCrosshairMode && (
          <button
            type="button"
            onClick={() => setCrosshairParams({ ...DEFAULT_CROSSHAIR_PARAMS })}
            aria-label="Centra mirino"
            title="Centra mirino"
            className="flex h-11 w-11 items-center justify-center rounded-xl text-white hover:bg-white/10"
          >
            <Crosshair className="h-5 w-5" />
          </button>
        )}
        <button
          type="button"
          onClick={onClose}
          aria-label="Chiudi fotocamera"
          className="flex h-11 w-11 items-center justify-center rounded-xl text-white hover:bg-white/10"
        >
          <X className="h-5 w-5" />
        </button>
      </div>

      {/* Camera Preview Container */}
      <div
        ref={previewBoxRef}
        onPointerDown={(e) => {
          if (!isCrosshairMode) return;
          draggingRef.current = true;
          e.currentTarget.setPointerCapture(e.pointerId);
          updateCrosshairFromPointer(e.clientX, e.clientY);
        }}
        onPointerMove={(e) => {
          if (!draggingRef.current) return;
          updateCrosshairFromPointer(e.clientX, e.clientY);
        }}
        onPointerUp={() => {
          draggingRef.current = false;
        }}
        onPointerCancel={() => {
          draggingRef.current = false;
        }}
        className="relative mx-3 min-h-0 flex-1 overflow-hidden rounded-[18px] bg-[#1C1917]"
      >
        {cameraError === null ? (
          <>
            <video
              ref={videoRef}
              playsInline
              muted
              autoPlay
              className="h-full w-full object-cover"
            />
            <canvas
              ref={canvasRef}
              className="pointer-events-none absolute inset-0 h-full w-full"
            />
          </>
        ) : (
          <div className="flex h-full flex-col items-center justify-center p-6 text-center">
            <input
              ref={nativeCameraInputRef}
              type="file"
              accept="image/*"
              capture="environment"
              onChange={handleNativeCameraFile}
              className="hidden"
            />
            <p className="text-base font-bold text-white">
              Fotocamera live non disponibile ({cameraError})
            </p>
            <div className="mt-4 flex flex-wrap items-center justify-center gap-2.5">
              <button
                type="button"
                onClick={() => nativeCameraInputRef.current?.click()}
                className="inline-flex h-11 items-center gap-2 rounded-xl bg-[#EA580C] px-5 text-sm font-bold text-white hover:bg-[#D44E0A]"
              >
                <Camera className="h-4 w-4" />
                <span>Apri Fotocamera</span>
              </button>
              <button
                type="button"
                onClick={onPickFromGallery}
                className="inline-flex h-11 items-center gap-2 rounded-xl bg-[#6E8B6B] px-5 text-sm font-bold text-white hover:bg-[#5E785B]"
              >
                <ImageIcon className="h-4 w-4" />
                <span>Galleria</span>
              </button>
            </div>
          </div>
        )}
      </div>

      {/* Bottom Controls */}
      <div className="flex flex-col items-center gap-3 px-4 pt-4 pb-[max(1rem,env(safe-area-inset-bottom,0px))]">
        <p className="text-center text-[13px] text-[#D6D3D1]">
          {isCrosshairMode
            ? 'Tocca o trascina per spostare il mirino live, poi scatta.'
            : isPlanMode
              ? 'Inquadra tutta la planimetria in modo uniforme, poi scatta.'
              : mode === 'OPENING_PHOTO'
                ? 'Inquadra finestra, porta o serramento e scatta.'
                : 'Allinea le cifre del display nel riquadro arancione.'}
        </p>

        <div className="relative flex w-full max-w-md items-center justify-center">
          <button
            type="button"
            disabled={!isCameraReady || cameraError !== null}
            onClick={handleCapture}
            aria-label="Scatta foto"
            className="flex h-[72px] w-[72px] items-center justify-center rounded-full border-[3px] border-white bg-[#EA580C] text-white transition-transform hover:scale-105 disabled:cursor-not-allowed disabled:opacity-45"
          >
            <Camera className="h-7 w-7" />
          </button>

          <button
            type="button"
            onClick={onPickFromGallery}
            aria-label="Scegli da Galleria"
            title="Scegli foto da Galleria"
            className="absolute right-0 flex h-11 items-center gap-1.5 rounded-xl border border-white/20 bg-white/10 px-3 text-xs font-semibold text-white transition-colors hover:bg-white/20"
          >
            <ImageIcon className="h-4 w-4" />
            <span>Galleria</span>
          </button>
        </div>
      </div>
    </div>
  );
}
