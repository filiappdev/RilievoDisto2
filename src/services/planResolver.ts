import { CrosshairParams, PlanIndex, SurveyPoint } from '../types/survey';
import { PlanCompositeMarker, PlanQuotaSegment } from './crosshairRenderer';

export function formatPointCode(index: number): string {
  return `P${String(index + 1).padStart(2, '0')}`;
}

export function formatMeasureQuotaLabel(measure: string): string {
  const clean = measure.trim();
  if (!clean) return '';
  return clean.toLowerCase().endsWith('m') ? clean : `${clean} m`;
}

export interface ResolvedRowPlanPins {
  fromParams: CrosshairParams | null;
  toParams: CrosshairParams | null;
  fromLabel: string;
  toLabel: string;
  measureLabel: string;
}

export function findMatchingPinByName(
  points: SurveyPoint[],
  planIndex: PlanIndex,
  pointName: string,
  excludePointId?: number,
): CrosshairParams | null {
  const key = pointName.trim().toLowerCase();
  if (!key) return null;

  for (let i = 0; i < points.length; i++) {
    const other = points[i];
    if (other.id === excludePointId || other.planIndex !== planIndex) continue;
    if (
      other.planParams &&
      (other.toPoint.trim().toLowerCase() === key ||
        formatPointCode(i).toLowerCase() === key)
    ) {
      return other.planParams;
    }
  }

  for (let i = 0; i < points.length; i++) {
    const other = points[i];
    if (other.id === excludePointId || other.planIndex !== planIndex) continue;
    if (other.planFromParams && other.fromPoint.trim().toLowerCase() === key) {
      return other.planFromParams;
    }
  }

  return null;
}

export function resolveRowPlanPins(
  points: SurveyPoint[],
  idx: number,
): ResolvedRowPlanPins {
  const pt = points[idx];
  const code = formatPointCode(idx);
  const toParams = pt.planParams ?? null;
  const fromParams =
    pt.planFromParams ??
    findMatchingPinByName(points, pt.planIndex, pt.fromPoint, pt.id);

  return {
    fromParams,
    toParams,
    fromLabel: pt.fromPoint.trim() || 'DA',
    toLabel: pt.toPoint.trim() || code,
    measureLabel: formatMeasureQuotaLabel(pt.measure),
  };
}

export function collectGeneralPlanOverlay(
  points: SurveyPoint[],
  planIndex: PlanIndex,
): { markers: PlanCompositeMarker[]; segments: PlanQuotaSegment[] } {
  const markers: PlanCompositeMarker[] = [];
  const segments: PlanQuotaSegment[] = [];

  const addUniqueMarker = (
    params: CrosshairParams,
    label: string,
    variant: 'A' | 'DA',
  ) => {
    const clean = label.trim();
    const keyLabel = clean.toLowerCase();
    const exists = markers.some(
      (m) =>
        m.label.trim().toLowerCase() === keyLabel &&
        Math.abs(m.params.xPct - params.xPct) < 1.2 &&
        Math.abs(m.params.yPct - params.yPct) < 1.2,
    );
    if (!exists) {
      markers.push({ params, label: clean, variant });
    }
  };

  points.forEach((pt, idx) => {
    if (pt.planIndex !== planIndex) return;
    const resolved = resolveRowPlanPins(points, idx);
    if (resolved.fromParams) {
      addUniqueMarker(resolved.fromParams, resolved.fromLabel, 'DA');
    }
    if (resolved.toParams) {
      addUniqueMarker(resolved.toParams, resolved.toLabel, 'A');
    }
    if (resolved.fromParams && resolved.toParams) {
      segments.push({
        fromParams: resolved.fromParams,
        toParams: resolved.toParams,
        measureLabel: resolved.measureLabel,
      });
    }
  });

  return { markers, segments };
}
