import '../models/survey_models.dart';

String normalizePointKey(String value) => value.trim().toLowerCase();

String formatMeasureQuotaLabel(String measureRaw) {
  final cleaned = measureRaw.trim().replaceAll(',', '.');
  if (cleaned.isEmpty) return '';
  if (RegExp(r'm$', caseSensitive: false).hasMatch(cleaned)) {
    return cleaned;
  }
  return '$cleaned m';
}

({CrosshairParams? fromParams, CrosshairParams? toParams})
    resolvePointPlanPosition(
  SurveyPoint point,
  List<SurveyPoint> allProjectPoints,
) {
  final targetKey = normalizePointKey(point.toPoint);
  final toParams = point.planParams ??
      () {
        if (targetKey.isEmpty) return null;
        for (final other in allProjectPoints) {
          if (other.planIndex == point.planIndex &&
              other.planParams != null &&
              normalizePointKey(other.toPoint) == targetKey) {
            return other.planParams;
          }
        }
        return null;
      }();

  final fromKey = normalizePointKey(point.fromPoint);
  final fromParams = point.planFromParams ??
      () {
        if (fromKey.isEmpty) return null;
        for (final other in allProjectPoints) {
          if (other.planIndex != point.planIndex) continue;
          if (other.planParams != null &&
              normalizePointKey(other.toPoint) == fromKey) {
            return other.planParams;
          }
          if (other.planFromParams != null &&
              normalizePointKey(other.fromPoint) == fromKey) {
            return other.planFromParams;
          }
        }
        return null;
      }();

  return (fromParams: fromParams, toParams: toParams);
}

List<PlanExistingMarker> resolvePlanOverlayMarkers(
  List<SurveyPoint> points,
  int planIndex, {
  int? excludePointId,
}) {
  final markers = <PlanExistingMarker>[];

  void addOrReusePin(
    CrosshairParams params,
    String preferredLabel,
    String fallbackCode,
  ) {
    final cleanLabel = preferredLabel.trim();
    final effectiveLabel = cleanLabel.isNotEmpty ? cleanLabel : fallbackCode;

    final nearIdx = markers.indexWhere(
      (m) =>
          (m.params.xPct - params.xPct).abs() < 0.8 &&
          (m.params.yPct - params.yPct).abs() < 0.8,
    );
    if (nearIdx != -1) {
      final ex = markers[nearIdx];
      final names = [...ex.pointNames];
      if (!names.any(
        (n) => n.trim().toLowerCase() == effectiveLabel.toLowerCase(),
      )) {
        names.add(effectiveLabel);
      }
      markers[nearIdx] = PlanExistingMarker(
        code: ex.code,
        label: ex.label,
        params: ex.params,
        pointNames: names,
      );
      return;
    }

    markers.add(
      PlanExistingMarker(
        code: fallbackCode,
        label: effectiveLabel,
        params: params,
        pointNames: [effectiveLabel],
      ),
    );
  }

  for (int idx = 0; idx < points.length; idx++) {
    final p = points[idx];
    if (excludePointId != null && p.id == excludePointId) continue;
    if (p.planIndex != planIndex) continue;
    final numLabel = '${idx + 1}';

    if (p.planFromParams != null) {
      addOrReusePin(p.planFromParams!, p.fromPoint, numLabel);
    }
    if (p.planParams != null) {
      addOrReusePin(p.planParams!, p.toPoint, numLabel);
    }
  }

  return markers;
}

List<PlanQuotaSegment> resolvePlanQuotaSegments(
  List<SurveyPoint> points,
  int planIndex,
) {
  final segments = <PlanQuotaSegment>[];
  for (int idx = 0; idx < points.length; idx++) {
    final pt = points[idx];
    if (pt.planIndex != planIndex) continue;
    final pos = resolvePointPlanPosition(pt, points);
    if (pos.fromParams == null || pos.toParams == null) continue;
    segments.add(
      PlanQuotaSegment(
        fromParams: pos.fromParams!,
        toParams: pos.toParams!,
        measureLabel: formatMeasureQuotaLabel(pt.measure),
        fromLabel: pt.fromPoint.trim().isEmpty ? 'DA' : pt.fromPoint.trim(),
        toLabel:
            pt.toPoint.trim().isEmpty ? 'P${idx + 1}' : pt.toPoint.trim(),
      ),
    );
  }
  return segments;
}
