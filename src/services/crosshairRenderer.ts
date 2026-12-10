import { CrosshairParams } from '../types/survey';
import { loadImage } from './imageUtils';

export const CROSSHAIR_RETICLE_ASSET = '/assets/aistudio/image_35a7e8e8.png';
const DISTO_RED_HEX = '#DC2626';

let cachedReticleCanvas: HTMLCanvasElement | null = null;
let reticleLoadPromise: Promise<HTMLCanvasElement> | null = null;
const readyListeners = new Set<() => void>();

function buildTransparentReticleCanvas(img: HTMLImageElement): HTMLCanvasElement {
  const w = img.naturalWidth || img.width;
  const h = img.naturalHeight || img.height;
  const canvas = document.createElement('canvas');
  canvas.width = w;
  canvas.height = h;

  const ctx = canvas.getContext('2d');
  if (!ctx) return canvas;

  ctx.drawImage(img, 0, 0, w, h);
  const imageData = ctx.getImageData(0, 0, w, h);
  const data = imageData.data;

  for (let i = 0; i < data.length; i += 4) {
    const r = data[i];
    const g = data[i + 1];
    const b = data[i + 2];
    const origA = data[i + 3];

    // Convert white background to transparency while preserving smooth anti-aliased red strokes
    const minGB = Math.min(g, b);
    const rawAlpha = (255 - minGB) * 1.15;
    const alpha = rawAlpha < 10 ? 0 : Math.min(255, Math.round(rawAlpha));

    if (alpha === 0 || origA === 0) {
      data[i + 3] = 0;
      continue;
    }

    const a = alpha / 255;
    data[i] = Math.max(0, Math.min(255, Math.round((r - (1 - a) * 255) / a)));
    data[i + 1] = Math.max(0, Math.min(255, Math.round((g - (1 - a) * 255) / a)));
    data[i + 2] = Math.max(0, Math.min(255, Math.round((b - (1 - a) * 255) / a)));
    data[i + 3] = Math.round((origA * alpha) / 255);
  }

  ctx.putImageData(imageData, 0, 0);
  return canvas;
}

export function loadTransparentReticleCanvas(): Promise<HTMLCanvasElement> {
  if (cachedReticleCanvas) {
    return Promise.resolve(cachedReticleCanvas);
  }
  if (!reticleLoadPromise) {
    reticleLoadPromise = loadImage(CROSSHAIR_RETICLE_ASSET)
      .then((img) => {
        const processed = buildTransparentReticleCanvas(img);
        cachedReticleCanvas = processed;
        readyListeners.forEach((cb) => cb());
        readyListeners.clear();
        return processed;
      })
      .catch((err) => {
        reticleLoadPromise = null;
        throw err;
      });
  }
  return reticleLoadPromise;
}

export function subscribeReticleReady(onReady: () => void): () => void {
  if (cachedReticleCanvas) {
    onReady();
    return () => {};
  }
  readyListeners.add(onReady);
  void loadTransparentReticleCanvas().catch(() => {
    readyListeners.delete(onReady);
  });
  return () => {
    readyListeners.delete(onReady);
  };
}

export function drawCrosshairOverlay(
  ctx: CanvasRenderingContext2D,
  w: number,
  h: number,
  params: CrosshairParams,
  sizeFactor = 0.56,
): void {
  if (w <= 0 || h <= 0) return;

  const cx = (w * params.xPct) / 100;
  const cy = (h * params.yPct) / 100;
  const minSide = Math.min(w, h);
  const reticleSize = minSide * sizeFactor * params.scale;

  ctx.save();
  ctx.beginPath();
  ctx.rect(0, 0, w, h);
  ctx.clip();

  ctx.translate(cx, cy);
  ctx.rotate((params.angleDeg * Math.PI) / 180);

  if (cachedReticleCanvas) {
    ctx.imageSmoothingEnabled = true;
    ctx.imageSmoothingQuality = 'high';
    ctx.shadowColor = 'rgba(255, 255, 255, 0.35)';
    ctx.shadowBlur = Math.max(1.5, reticleSize * 0.008);
    ctx.drawImage(
      cachedReticleCanvas,
      -reticleSize / 2,
      -reticleSize / 2,
      reticleSize,
      reticleSize,
    );
  } else {
    void loadTransparentReticleCanvas().catch(() => {});
    const arm = reticleSize * 0.45;
    ctx.strokeStyle = DISTO_RED_HEX;
    ctx.lineWidth = Math.max(2.5, minSide * 0.006);
    ctx.beginPath();
    ctx.arc(0, 0, reticleSize * 0.42, 0, Math.PI * 2);
    ctx.moveTo(0, -arm);
    ctx.lineTo(0, arm);
    ctx.moveTo(-arm, 0);
    ctx.lineTo(arm, 0);
    ctx.stroke();
  }

  ctx.restore();
}

export function drawPlanMarkerOverlay(
  ctx: CanvasRenderingContext2D,
  w: number,
  h: number,
  params: CrosshairParams,
  labelText: string,
  options?: { isSecondary?: boolean; variant?: 'A' | 'DA' },
): void {
  if (w <= 0 || h <= 0) return;
  const isSecondary = Boolean(options?.isSecondary);
  const variant = options?.variant ?? 'A';

  ctx.save();
  if (isSecondary) {
    ctx.globalAlpha = 0.72;
  }

  // Smaller architectural floor-plan reticle footprint (~16% of minSide * scale)
  drawCrosshairOverlay(ctx, w, h, params, 0.16);

  const cx = (w * params.xPct) / 100;
  const cy = (h * params.yPct) / 100;
  const minSide = Math.min(w, h);

  if (variant === 'DA') {
    ctx.beginPath();
    ctx.arc(cx, cy, Math.max(3.5, minSide * 0.007), 0, Math.PI * 2);
    ctx.fillStyle = '#1D4ED8';
    ctx.fill();
    ctx.lineWidth = Math.max(1.2, minSide * 0.0025);
    ctx.strokeStyle = '#FFFFFF';
    ctx.stroke();
  }

  const cleanLabel = labelText.trim();
  if (cleanLabel) {
    const reticleSize = minSide * 0.16 * params.scale;
    const fontSize = Math.max(9, Math.min(18, Math.round(minSide * 0.016)));
    const padX = Math.max(4, Math.round(fontSize * 0.35));
    const padY = Math.max(2, Math.round(fontSize * 0.2));

    ctx.font = `700 ${fontSize}px system-ui, -apple-system, BlinkMacSystemFont, "Segoe UI", sans-serif`;
    const metrics = ctx.measureText(cleanLabel);
    const maxTextW = Math.max(48, w * 0.32);
    const textW = Math.min(maxTextW, metrics.width);
    const boxW = textW + padX * 2;
    const boxH = fontSize + padY * 2;

    const gap = Math.max(4, reticleSize * 0.4);
    let boxX = variant === 'DA' ? cx - gap - boxW : cx + gap;
    if (boxX + boxW > w - 4) {
      boxX = cx - gap - boxW;
    }
    if (boxX < 4) {
      boxX = cx + gap;
    }
    boxX = Math.max(4, Math.min(w - boxW - 4, boxX));

    let boxY = cy - boxH / 2;
    boxY = Math.max(4, Math.min(h - boxH - 4, boxY));

    const strokeHex =
      variant === 'DA'
        ? '#1D4ED8'
        : isSecondary
          ? 'rgba(220, 38, 38, 0.75)'
          : DISTO_RED_HEX;
    const textHex =
      variant === 'DA' ? '#1E3A8A' : isSecondary ? '#991B1B' : DISTO_RED_HEX;

    const radius = Math.max(4, Math.round(fontSize * 0.3));
    ctx.fillStyle = isSecondary
      ? 'rgba(255, 255, 255, 0.88)'
      : 'rgba(255, 255, 255, 0.96)';
    ctx.strokeStyle = strokeHex;
    ctx.lineWidth = Math.max(1.6, minSide * 0.003);

    ctx.beginPath();
    ctx.roundRect(boxX, boxY, boxW, boxH, radius);
    ctx.fill();
    ctx.stroke();

    ctx.fillStyle = textHex;
    ctx.textBaseline = 'middle';
    ctx.fillText(cleanLabel, boxX + padX, boxY + boxH / 2, maxTextW);
  }

  ctx.restore();
}

export interface PlanQuotaSegment {
  fromParams: CrosshairParams;
  toParams: CrosshairParams;
  measureLabel: string;
}

export function drawPlanQuotaSegmentOverlay(
  ctx: CanvasRenderingContext2D,
  w: number,
  h: number,
  segment: PlanQuotaSegment,
  options?: { isSecondary?: boolean },
): void {
  if (w <= 0 || h <= 0) return;
  const isSecondary = Boolean(options?.isSecondary);
  const x1 = (w * segment.fromParams.xPct) / 100;
  const y1 = (h * segment.fromParams.yPct) / 100;
  const x2 = (w * segment.toParams.xPct) / 100;
  const y2 = (h * segment.toParams.yPct) / 100;
  const minSide = Math.min(w, h);
  const dx = x2 - x1;
  const dy = y2 - y1;
  const distPx = Math.hypot(dx, dy);

  ctx.save();
  if (isSecondary) {
    ctx.globalAlpha = 0.78;
  }

  if (distPx >= 4) {
    const ux = dx / distPx;
    const uy = dy / distPx;
    const px = -uy;
    const py = ux;

    // White halo for legibility on any background
    ctx.lineCap = 'round';
    ctx.strokeStyle = 'rgba(255, 255, 255, 0.94)';
    ctx.lineWidth = isSecondary
      ? Math.max(3.2, minSide * 0.0065)
      : Math.max(4.5, minSide * 0.0095);
    ctx.beginPath();
    ctx.moveTo(x1, y1);
    ctx.lineTo(x2, y2);
    ctx.stroke();

    // Inner red/orange dimension line
    ctx.strokeStyle = isSecondary ? '#EA580C' : DISTO_RED_HEX;
    ctx.lineWidth = isSecondary
      ? Math.max(1.8, minSide * 0.0032)
      : Math.max(2.4, minSide * 0.0046);
    ctx.beginPath();
    ctx.moveTo(x1, y1);
    ctx.lineTo(x2, y2);
    ctx.stroke();

    // Architectural arrowheads + perpendicular end ticks
    const arrowLen = Math.max(8, Math.min(24, minSide * (isSecondary ? 0.018 : 0.025)));
    const arrowSpread = arrowLen * 0.44;
    const tickHalf = arrowLen * 0.55;

    const drawEndpoint = (ex: number, ey: number, dirX: number, dirY: number) => {
      // Perpendicular tick
      ctx.strokeStyle = 'rgba(255, 255, 255, 0.92)';
      ctx.lineWidth = Math.max(3, minSide * 0.0065);
      ctx.beginPath();
      ctx.moveTo(ex - px * tickHalf, ey - py * tickHalf);
      ctx.lineTo(ex + px * tickHalf, ey + py * tickHalf);
      ctx.stroke();

      ctx.strokeStyle = isSecondary ? '#EA580C' : DISTO_RED_HEX;
      ctx.lineWidth = Math.max(1.8, minSide * 0.0036);
      ctx.beginPath();
      ctx.moveTo(ex - px * tickHalf, ey - py * tickHalf);
      ctx.lineTo(ex + px * tickHalf, ey + py * tickHalf);
      ctx.stroke();

      // Filled arrowhead
      if (distPx > arrowLen * 2.4) {
        const bx = ex + dirX * arrowLen;
        const by = ey + dirY * arrowLen;
        ctx.fillStyle = isSecondary ? '#EA580C' : DISTO_RED_HEX;
        ctx.strokeStyle = '#FFFFFF';
        ctx.lineWidth = Math.max(1, minSide * 0.002);
        ctx.beginPath();
        ctx.moveTo(ex, ey);
        ctx.lineTo(bx + px * arrowSpread, by + py * arrowSpread);
        ctx.lineTo(bx - px * arrowSpread, by - py * arrowSpread);
        ctx.closePath();
        ctx.fill();
        ctx.stroke();
      }
    };

    drawEndpoint(x1, y1, ux, uy);
    drawEndpoint(x2, y2, -ux, -uy);
  }

  // Distance badge on the quota line
  const cleanDist = segment.measureLabel.trim();
  if (cleanDist) {
    const mx = (x1 + x2) / 2;
    const my = (y1 + y2) / 2;
    const fontSize = isSecondary
      ? Math.max(11, Math.min(28, Math.round(minSide * 0.024)))
      : Math.max(13, Math.min(38, Math.round(minSide * 0.032)));
    const padX = Math.max(7, Math.round(fontSize * 0.48));
    const padY = Math.max(3, Math.round(fontSize * 0.26));

    ctx.font = `800 ${fontSize}px ui-monospace, SFMono-Regular, Menlo, monospace`;
    const textW = ctx.measureText(cleanDist).width;
    const boxW = textW + padX * 2;
    const boxH = fontSize + padY * 2;

    const boxX = Math.max(4, Math.min(w - boxW - 4, mx - boxW / 2));
    const boxY = Math.max(4, Math.min(h - boxH - 4, my - boxH / 2));
    const radius = Math.max(5, Math.round(fontSize * 0.34));

    ctx.fillStyle = isSecondary ? 'rgba(254, 249, 195, 0.94)' : '#FEF08A';
    ctx.strokeStyle = isSecondary ? '#EA580C' : '#1C1917';
    ctx.lineWidth = Math.max(1.8, minSide * 0.0032);
    ctx.beginPath();
    ctx.roundRect(boxX, boxY, boxW, boxH, radius);
    ctx.fill();
    ctx.stroke();

    ctx.fillStyle = '#1C1917';
    ctx.textBaseline = 'middle';
    ctx.fillText(cleanDist, boxX + padX, boxY + boxH / 2);
  }

  ctx.restore();
}

export async function renderBurnedCrosshairDataUrl(
  rawDataUrl: string,
  params: CrosshairParams,
  quality = 0.88,
): Promise<string> {
  const [img] = await Promise.all([
    loadImage(rawDataUrl),
    loadTransparentReticleCanvas(),
  ]);
  const w = img.naturalWidth;
  const h = img.naturalHeight;
  const canvas = document.createElement('canvas');
  canvas.width = w;
  canvas.height = h;
  const ctx = canvas.getContext('2d');
  if (!ctx) throw new Error('Canvas 2D context unavailable');

  ctx.drawImage(img, 0, 0, w, h);
  drawCrosshairOverlay(ctx, w, h, params);
  return canvas.toDataURL('image/jpeg', quality);
}

export interface PlanCompositeMarker {
  params: CrosshairParams;
  label: string;
  variant?: 'A' | 'DA';
}

export async function renderCompositePlanDataUrl(
  planDataUrl: string,
  markers: PlanCompositeMarker[],
  quality = 0.9,
  segments: PlanQuotaSegment[] = [],
): Promise<string> {
  const [img] = await Promise.all([
    loadImage(planDataUrl),
    loadTransparentReticleCanvas(),
  ]);
  const w = img.naturalWidth;
  const h = img.naturalHeight;
  const canvas = document.createElement('canvas');
  canvas.width = w;
  canvas.height = h;
  const ctx = canvas.getContext('2d');
  if (!ctx) throw new Error('Canvas 2D context unavailable');

  ctx.drawImage(img, 0, 0, w, h);
  segments.forEach((seg) => {
    drawPlanQuotaSegmentOverlay(ctx, w, h, seg, { isSecondary: true });
  });
  markers.forEach((m) => {
    drawPlanMarkerOverlay(ctx, w, h, m.params, m.label, {
      variant: m.variant ?? 'A',
    });
  });
  return canvas.toDataURL('image/jpeg', quality);
}

export interface RowQuotaPlanRenderInput {
  fromParams: CrosshairParams | null;
  toParams: CrosshairParams | null;
  fromLabel: string;
  toLabel: string;
  measureLabel: string;
}

export async function renderRowQuotaPlanDataUrl(
  planDataUrl: string,
  input: RowQuotaPlanRenderInput,
  quality = 0.88,
): Promise<string> {
  const [img] = await Promise.all([
    loadImage(planDataUrl),
    loadTransparentReticleCanvas(),
  ]);
  const w = img.naturalWidth;
  const h = img.naturalHeight;
  const canvas = document.createElement('canvas');
  canvas.width = w;
  canvas.height = h;
  const ctx = canvas.getContext('2d');
  if (!ctx) throw new Error('Canvas 2D context unavailable');

  ctx.drawImage(img, 0, 0, w, h);

  if (input.fromParams && input.toParams) {
    drawPlanQuotaSegmentOverlay(ctx, w, h, {
      fromParams: input.fromParams,
      toParams: input.toParams,
      measureLabel: input.measureLabel,
    });
  }

  if (input.fromParams) {
    drawPlanMarkerOverlay(
      ctx,
      w,
      h,
      input.fromParams,
      input.fromLabel || 'DA',
      { variant: 'DA' },
    );
  }

  if (input.toParams) {
    drawPlanMarkerOverlay(
      ctx,
      w,
      h,
      input.toParams,
      input.toLabel || 'A',
      { variant: 'A' },
    );
  } else if (input.fromParams && input.measureLabel) {
    // Only DA pin placed; show distance label beside it if no segment was drawn
    drawPlanQuotaSegmentOverlay(ctx, w, h, {
      fromParams: input.fromParams,
      toParams: input.fromParams,
      measureLabel: input.measureLabel,
    });
  }

  return canvas.toDataURL('image/jpeg', quality);
}
