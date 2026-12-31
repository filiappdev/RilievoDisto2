import 'dart:math' as math;
import '../models/survey_models.dart';
import 'internal_geometry.dart';

String normalizeTriangulationLabel(String raw) {
  return raw.trim().toUpperCase().replaceAll(RegExp(r'\s+'), ' ');
}

String makePairKey(String a, String b) {
  final na = normalizeTriangulationLabel(a);
  final nb = normalizeTriangulationLabel(b);
  return na.compareTo(nb) <= 0 ? '$na|$nb' : '$nb|$na';
}

List<String> parseAssociatedPointTokens(String raw) {
  if (raw.trim().isEmpty) return const [];
  final parts = raw
      .split(RegExp(r'[,;\s]+'))
      .map((s) => s.trim())
      .where((s) => s.isNotEmpty)
      .toList();
  final seen = <String>{};
  final result = <String>[];
  for (final p in parts) {
    final key = normalizeTriangulationLabel(p);
    if (seen.add(key)) {
      result.add(p.toUpperCase());
    }
  }
  return result;
}

bool isNumericPointLabel(String raw) {
  return RegExp(r'^\d+([.,]\d+)?$').hasMatch(raw.trim());
}

int _compareNaturalLabels(String a, String b) {
  final na = double.tryParse(a.trim().replaceAll(',', '.'));
  final nb = double.tryParse(b.trim().replaceAll(',', '.'));
  if (na != null && nb != null) return na.compareTo(nb);
  if (na != null) return -1;
  if (nb != null) return 1;
  return a.toUpperCase().compareTo(b.toUpperCase());
}

int _compareChipLabels(String a, String b) {
  final aNum = isNumericPointLabel(a);
  final bNum = isNumericPointLabel(b);
  if (aNum != bNum) return aNum ? 1 : -1;
  return _compareNaturalLabels(a, b);
}

enum CaposaldoSolveStatus {
  anchorOrigin,
  anchorBaseline,
  solved,
  manualOverride,
  missingBaseline,
  missingReferences,
  impossibleTriangle,
}

class SolvedCaposaldo {
  final int index;
  final String id;
  final String label;
  final List<String> associatedPoints;
  final double? x;
  final double? y;
  final CaposaldoSolveStatus status;
  final String statusNote;
  final int sideSign;
  final bool isManual;
  final double? rmsErrorMm;

  const SolvedCaposaldo({
    required this.index,
    required this.id,
    required this.label,
    required this.associatedPoints,
    required this.x,
    required this.y,
    required this.status,
    required this.statusNote,
    required this.sideSign,
    required this.isManual,
    this.rmsErrorMm,
  });

  bool get isSolved => x != null && y != null && x!.isFinite && y!.isFinite;
}

enum TriangulatedPointStatus {
  ok,
  okRedundant,
  missingMeasures,
  needsSecondCaposaldo,
  unsolvedCaposaldo,
  impossibleTriangle,
}

class TriangulationLink {
  final String caposaldoLabel;
  final String targetLabel;
  final double distanceM;
  final bool isManual;

  const TriangulationLink({
    required this.caposaldoLabel,
    required this.targetLabel,
    required this.distanceM,
    required this.isManual,
  });
}

class MeasuredDistanceRecord {
  final String code;
  final String fromLabel;
  final String toLabel;
  final double distanceM;
  final bool isManual;
  final bool fromIsStation;
  final bool toIsStation;
  final String notes;

  const MeasuredDistanceRecord({
    required this.code,
    required this.fromLabel,
    required this.toLabel,
    required this.distanceM,
    required this.isManual,
    required this.fromIsStation,
    required this.toIsStation,
    required this.notes,
  });

  String get categoryLabel {
    if (fromIsStation && toIsStation) return 'Base stazioni';
    if (fromIsStation || toIsStation) return 'Stazione → Punto';
    return 'Tra punti';
  }
}

class DerivedTargetDistance {
  final String fromLabel;
  final String toLabel;
  final double distanceM;
  final double? directMeasuredM;
  final double? deltaMm;
  final bool isClosingEdge;

  const DerivedTargetDistance({
    required this.fromLabel,
    required this.toLabel,
    required this.distanceM,
    this.directMeasuredM,
    this.deltaMm,
    this.isClosingEdge = false,
  });
}

class TriangulatedPointResult {
  final String label;
  final List<String> associatedCapisaldi;
  final List<TriangulationLink> links;
  final List<String> missingFromCapisaldi;
  final double? x;
  final double? y;
  final TriangulatedPointStatus status;
  final String statusMessage;
  final int sideSign;
  final double? rmsErrorMm;
  final double? maxErrorMm;
  final double? minAngleGon;
  final double? maxAngleGon;
  final String? angleWarning;

  const TriangulatedPointResult({
    required this.label,
    required this.associatedCapisaldi,
    required this.links,
    required this.missingFromCapisaldi,
    required this.x,
    required this.y,
    required this.status,
    required this.statusMessage,
    required this.sideSign,
    this.rmsErrorMm,
    this.maxErrorMm,
    this.minAngleGon,
    this.maxAngleGon,
    this.angleWarning,
  });

  bool get isSolved => x != null && y != null && x!.isFinite && y!.isFinite;
}

class ExternalTriangulationResult {
  final List<SolvedCaposaldo> capisaldi;
  final List<TriangulationLink> baselineLinks;
  final List<String> missingBaselinePairs;
  final List<TriangulatedPointResult> points;
  final List<DerivedTargetDistance> derivedDistances;
  final int okPointsCount;
  final int missingPointsCount;
  final int impossiblePointsCount;

  const ExternalTriangulationResult({
    required this.capisaldi,
    required this.baselineLinks,
    required this.missingBaselinePairs,
    required this.points,
    required this.derivedDistances,
    required this.okPointsCount,
    required this.missingPointsCount,
    required this.impossiblePointsCount,
  });
}

({Point2D? point, bool impossible}) _intersectTwoCircles(
  Point2D c1,
  double r1,
  Point2D c2,
  double r2,
  int sideSign,
) {
  final dx = c2.x - c1.x;
  final dy = c2.y - c1.y;
  final d = math.sqrt(dx * dx + dy * dy);
  if (d < 1e-6) {
    return (point: null, impossible: true);
  }
  const tol = 0.025; // 2.5 cm tolerance for field laser measurements
  if (d > r1 + r2 + tol || d < (r1 - r2).abs() - tol) {
    return (point: null, impossible: true);
  }
  final a = (r1 * r1 - r2 * r2 + d * d) / (2.0 * d);
  final hSq = r1 * r1 - a * a;
  final h = hSq > 0 ? math.sqrt(hSq) : 0.0;
  final ux = dx / d;
  final uy = dy / d;
  final s = sideSign < 0 ? -1.0 : 1.0;
  final px = c1.x + a * ux - s * h * uy;
  final py = c1.y + a * uy + s * h * ux;
  if (!px.isFinite || !py.isFinite) {
    return (point: null, impossible: true);
  }
  return (point: Point2D(px, py), impossible: false);
}

({Point2D point, double rmsMm, double maxMm}) _solveMultilateration(
  List<({Point2D center, double dist})> obs,
  Point2D seed,
) {
  double x = seed.x;
  double y = seed.y;

  double evalCost(double px, double py) {
    double sumSq = 0.0;
    for (final o in obs) {
      final d = math.sqrt(math.pow(px - o.center.x, 2) + math.pow(py - o.center.y, 2));
      final r = d - o.dist;
      sumSq += r * r;
    }
    return sumSq;
  }

  double currentCost = evalCost(x, y);
  double lambda = 1e-3;

  for (int iter = 0; iter < 50; iter++) {
    double h00 = 0, h01 = 0, h11 = 0;
    double g0 = 0, g1 = 0;
    for (final o in obs) {
      final dx = x - o.center.x;
      final dy = y - o.center.y;
      final d = math.sqrt(dx * dx + dy * dy);
      if (d < 1e-6) continue;
      final ux = dx / d;
      final uy = dy / d;
      final r = d - o.dist;
      h00 += ux * ux;
      h01 += ux * uy;
      h11 += uy * uy;
      g0 -= ux * r;
      g1 -= uy * r;
    }
    final a00 = h00 + lambda * math.max(h00, 1.0);
    final a11 = h11 + lambda * math.max(h11, 1.0);
    final det = a00 * a11 - h01 * h01;
    if (det.abs() < 1e-12) {
      lambda *= 10.0;
      if (lambda > 1e6) break;
      continue;
    }
    final stepX = (a11 * g0 - h01 * g1) / det;
    final stepY = (-h01 * g0 + a00 * g1) / det;
    if (stepX.abs() < 1e-6 && stepY.abs() < 1e-6) break;

    final nx = x + stepX;
    final ny = y + stepY;
    final nextCost = evalCost(nx, ny);
    if (nextCost < currentCost) {
      x = nx;
      y = ny;
      currentCost = nextCost;
      lambda = math.max(1e-7, lambda / 3.0);
    } else {
      lambda *= 5.0;
      if (lambda > 1e6) break;
    }
  }

  double sumSq = 0.0;
  double maxAbs = 0.0;
  for (final o in obs) {
    final d = math.sqrt(math.pow(x - o.center.x, 2) + math.pow(y - o.center.y, 2));
    final err = (d - o.dist).abs();
    sumSq += err * err;
    if (err > maxAbs) maxAbs = err;
  }
  final rmsMm = math.sqrt(sumSq / math.max(1, obs.length)) * 1000.0;
  final maxMm = maxAbs * 1000.0;
  return (
    point: Point2D(x, y),
    rmsMm: (rmsMm * 10.0).round() / 10.0,
    maxMm: (maxMm * 10.0).round() / 10.0,
  );
}

({Point2D? point, double? rmsMm, double? maxMm, bool impossible})
    _solvePointFromObs(
  List<({Point2D center, double dist})> obs,
  int preferredSideSign,
) {
  if (obs.length < 2) {
    return (point: null, rmsMm: null, maxMm: null, impossible: false);
  }
  if (obs.length == 2) {
    final res = _intersectTwoCircles(
      obs[0].center,
      obs[0].dist,
      obs[1].center,
      obs[1].dist,
      preferredSideSign,
    );
    if (res.point == null) {
      return (point: null, rmsMm: null, maxMm: null, impossible: true);
    }
    return (point: res.point, rmsMm: 0.0, maxMm: 0.0, impossible: false);
  }

  // Try all candidate pairs to find the best seed for 3+ observations
  Point2D? bestSeed;
  double bestCost = double.infinity;
  for (int i = 0; i < obs.length; i++) {
    for (int j = i + 1; j < obs.length; j++) {
      for (final s in const [1, -1]) {
        final inter = _intersectTwoCircles(
          obs[i].center,
          obs[i].dist,
          obs[j].center,
          obs[j].dist,
          s,
        );
        final p = inter.point;
        if (p == null) continue;
        double sumSq = 0.0;
        for (final o in obs) {
          final d = math.sqrt(
              math.pow(p.x - o.center.x, 2) + math.pow(p.y - o.center.y, 2));
          final r = d - o.dist;
          sumSq += r * r;
        }
        if (sumSq < bestCost) {
          bestCost = sumSq;
          bestSeed = p;
        }
      }
    }
  }

  if (bestSeed == null) {
    return (point: null, rmsMm: null, maxMm: null, impossible: true);
  }
  final ml = _solveMultilateration(obs, bestSeed);
  return (
    point: ml.point,
    rmsMm: ml.rmsMm,
    maxMm: ml.maxMm,
    impossible: false,
  );
}

/// Extracts all unique normalized point labels present in SurveyPoints.
/// Alphabetic labels (e.g. A, B, C, D) appear before numeric targets (100, 200, 300).
List<String> extractUniqueSurveyLabels(List<SurveyPoint> surveyPoints) {
  final displayByNorm = <String, String>{};
  void addRaw(String raw) {
    final trimmed = raw.trim();
    if (trimmed.isEmpty) return;
    final norm = normalizeTriangulationLabel(trimmed);
    displayByNorm.putIfAbsent(norm, () => trimmed.toUpperCase());
  }

  for (final pt in surveyPoints) {
    addRaw(pt.fromPoint);
    addRaw(pt.toPoint);
  }
  final labels = displayByNorm.values.toList();
  labels.sort(_compareChipLabels);
  return labels;
}

/// Lists all measured distances from SurveyPoints plus manual distances configured in Triangolazioni.
List<MeasuredDistanceRecord> extractAllMeasuredDistances(
  ExternalTriangulationConfig config,
  List<SurveyPoint> surveyPoints,
) {
  final stationNorms = config.capisaldi
      .map((c) => normalizeTriangulationLabel(c.label))
      .where((s) => s.isNotEmpty)
      .toSet();
  final capLabelByNorm = <String, String>{
    for (final c in config.capisaldi)
      if (c.label.trim().isNotEmpty)
        normalizeTriangulationLabel(c.label): c.label.trim().toUpperCase(),
  };

  final records = <MeasuredDistanceRecord>[];
  final seenSurveyPairs = <String>{};

  for (int i = 0; i < surveyPoints.length; i++) {
    final pt = surveyPoints[i];
    final d = parseNumericMeasureM(pt.measure);
    if (d == null || d <= 0) continue;
    final fp = pt.fromPoint.trim();
    final tp = pt.toPoint.trim();
    if (fp.isEmpty || tp.isEmpty) continue;
    final nfp = normalizeTriangulationLabel(fp);
    final ntp = normalizeTriangulationLabel(tp);
    if (nfp == ntp) continue;
    seenSurveyPairs.add(makePairKey(nfp, ntp));
    records.add(MeasuredDistanceRecord(
      code: 'P${i + 1}',
      fromLabel: fp.toUpperCase(),
      toLabel: tp.toUpperCase(),
      distanceM: d,
      isManual: false,
      fromIsStation: stationNorms.contains(nfp),
      toIsStation: stationNorms.contains(ntp),
      notes: pt.notes.trim(),
    ));
  }

  int manualIdx = 1;
  config.manualDistancesM.forEach((pairKey, rawVal) {
    final d = parseNumericMeasureM(rawVal);
    if (d == null || d <= 0) return;
    final parts = pairKey.split('|');
    if (parts.length != 2) return;
    final a = parts[0];
    final b = parts[1];
    final dispA = capLabelByNorm[a] ?? a;
    final dispB = capLabelByNorm[b] ?? b;
    records.add(MeasuredDistanceRecord(
      code: 'M$manualIdx',
      fromLabel: dispA,
      toLabel: dispB,
      distanceM: d,
      isManual: true,
      fromIsStation: stationNorms.contains(a),
      toIsStation: stationNorms.contains(b),
      notes: seenSurveyPairs.contains(pairKey) ? 'Sovrascritta manualmente' : 'Inserita manualmente',
    ));
    manualIdx++;
  });

  return records;
}

/// Auto-detects capisaldi labels & associated points from existing SurveyPoints.
ExternalTriangulationConfig detectTriangulationFromSurveyPoints(
  ExternalTriangulationConfig current,
  List<SurveyPoint> surveyPoints, {
  bool replaceAssociations = false,
}) {
  final effective = current.withCount(current.capisaldiCount);
  final capNorms = effective.capisaldi
      .map((c) => normalizeTriangulationLabel(c.label))
      .toSet();
  final assocByCap = <String, List<String>>{
    for (final c in effective.capisaldi) normalizeTriangulationLabel(c.label): [],
  };

  for (final pt in surveyPoints) {
    final m = parseNumericMeasureM(pt.measure);
    if (m == null || m <= 0) continue;
    final fp = pt.fromPoint.trim();
    final tp = pt.toPoint.trim();
    if (fp.isEmpty || tp.isEmpty) continue;
    final nfp = normalizeTriangulationLabel(fp);
    final ntp = normalizeTriangulationLabel(tp);

    final fIsCap = capNorms.contains(nfp);
    final tIsCap = capNorms.contains(ntp);
    if (fIsCap && tIsCap) {
      // Baseline between two stations, keep out of target point column
      continue;
    }
    if (fIsCap) {
      final list = assocByCap[nfp]!;
      if (!list.any((e) => normalizeTriangulationLabel(e) == ntp)) {
        list.add(tp.toUpperCase());
      }
    } else if (tIsCap) {
      final list = assocByCap[ntp]!;
      if (!list.any((e) => normalizeTriangulationLabel(e) == nfp)) {
        list.add(fp.toUpperCase());
      }
    }
  }

  final nextCaps = effective.capisaldi.map((c) {
    final key = normalizeTriangulationLabel(c.label);
    final detected = assocByCap[key] ?? const [];
    final existingTokens = replaceAssociations
        ? const <String>[]
        : parseAssociatedPointTokens(c.associatedPointsText);
    final merged = <String>[...existingTokens];
    for (final tok in detected) {
      if (!merged.any((e) =>
          normalizeTriangulationLabel(e) == normalizeTriangulationLabel(tok))) {
        merged.add(tok);
      }
    }
    merged.sort(_compareNaturalLabels);
    return c.copyWith(associatedPointsText: merged.join(' '));
  }).toList();

  return effective.copyWith(capisaldi: nextCaps);
}

/// Infers an initial station configuration from SurveyPoints (used when project.externalTriangulation == null).
ExternalTriangulationConfig autoInferExternalTriangulationConfig(
  List<SurveyPoint> surveyPoints,
) {
  final allLabels = extractUniqueSurveyLabels(surveyPoints);
  final nonNumeric = allLabels.where((l) => !isNumericPointLabel(l)).toList();
  final chosen = nonNumeric.length >= 2
      ? nonNumeric.take(12).toList()
      : (allLabels.length >= 2
          ? allLabels.take(2).toList()
          : const ['A', 'B']);
  final caps = List.generate(
    chosen.length,
    (i) => ExternalCaposaldo(
      id: 'cap_${chosen[i]}_$i',
      label: chosen[i].toUpperCase(),
    ),
  );
  final base = ExternalTriangulationConfig(
    capisaldiCount: caps.length.clamp(2, 12),
    capisaldi: caps,
  );
  return detectTriangulationFromSurveyPoints(
    base,
    surveyPoints,
    replaceAssociations: true,
  );
}

/// Toggles a station label on/off from the fast 1-tap station chips and refreshes associated targets.
ExternalTriangulationConfig? toggleStationInConfig(
  ExternalTriangulationConfig current,
  String rawLabel,
  List<SurveyPoint> surveyPoints,
) {
  final norm = normalizeTriangulationLabel(rawLabel);
  if (norm.isEmpty) return null;

  final existing = current.capisaldi;
  final existingIdx = existing.indexWhere(
    (c) => normalizeTriangulationLabel(c.label) == norm,
  );

  final nextList = <ExternalCaposaldo>[...existing];
  if (existingIdx >= 0) {
    if (nextList.length <= 2) {
      return null;
    }
    nextList.removeAt(existingIdx);
  } else {
    if (nextList.length >= 12) return null;
    nextList.add(ExternalCaposaldo(
      id: 'cap_${norm}_${nextList.length}',
      label: rawLabel.trim().toUpperCase(),
    ));
  }

  nextList.sort((a, b) => _compareChipLabels(a.label, b.label));
  final nextCfg = current.copyWith(
    capisaldiCount: nextList.length.clamp(2, 12),
    capisaldi: nextList,
  );
  return detectTriangulationFromSurveyPoints(
    nextCfg,
    surveyPoints,
    replaceAssociations: true,
  );
}

/// Applies an explicit list of station labels (e.g. ['A', 'B', 'C', 'D']).
ExternalTriangulationConfig applySelectedStationsConfig(
  ExternalTriangulationConfig current,
  List<String> stationLabels,
  List<SurveyPoint> surveyPoints,
) {
  final byNorm = <String, ExternalCaposaldo>{
    for (final c in current.capisaldi)
      normalizeTriangulationLabel(c.label): c,
  };
  final uniqueNorms = <String>{};
  final nextList = <ExternalCaposaldo>[];
  for (final raw in stationLabels) {
    final norm = normalizeTriangulationLabel(raw);
    if (norm.isEmpty || !uniqueNorms.add(norm)) continue;
    final prev = byNorm[norm];
    nextList.add(prev ??
        ExternalCaposaldo(
          id: 'cap_${norm}_${nextList.length}',
          label: raw.trim().toUpperCase(),
        ));
    if (nextList.length >= 12) break;
  }
  while (nextList.length < 2) {
    final idx = nextList.length;
    final lbl = idx < ExternalTriangulationConfig.defaultLabels.length
        ? ExternalTriangulationConfig.defaultLabels[idx]
        : 'S${idx + 1}';
    if (!uniqueNorms.contains(lbl)) {
      uniqueNorms.add(lbl);
      nextList.add(ExternalCaposaldo(id: 'cap_${lbl}_$idx', label: lbl));
    } else {
      break;
    }
  }
  final nextCfg = current.copyWith(
    capisaldiCount: nextList.length.clamp(2, 12),
    capisaldi: nextList,
  );
  return detectTriangulationFromSurveyPoints(
    nextCfg,
    surveyPoints,
    replaceAssociations: true,
  );
}

/// Computes the complete triangulation network (stations + target points + verification + derived distances).
ExternalTriangulationResult solveExternalTriangulation(
  ExternalTriangulationConfig rawConfig,
  List<SurveyPoint> surveyPoints,
) {
  final config = rawConfig.withCount(rawConfig.capisaldiCount);
  final caps = config.capisaldi;
  final effectiveLabels = List.generate(
    caps.length,
    (i) {
      final raw = caps[i].label.trim();
      if (raw.isNotEmpty) return raw.toUpperCase();
      return i < ExternalTriangulationConfig.defaultLabels.length
          ? ExternalTriangulationConfig.defaultLabels[i]
          : 'S${i + 1}';
    },
  );
  final capNorms = effectiveLabels.map(normalizeTriangulationLabel).toList();
  final capNormSet = capNorms.toSet();

  // Build averaged distance map from SurveyPoints
  final surveyDistSums = <String, double>{};
  final surveyDistCounts = <String, int>{};
  for (final pt in surveyPoints) {
    final d = parseNumericMeasureM(pt.measure);
    if (d == null || d <= 0) continue;
    final fp = normalizeTriangulationLabel(pt.fromPoint);
    final tp = normalizeTriangulationLabel(pt.toPoint);
    if (fp.isEmpty || tp.isEmpty || fp == tp) continue;
    final key = makePairKey(fp, tp);
    surveyDistSums[key] = (surveyDistSums[key] ?? 0.0) + d;
    surveyDistCounts[key] = (surveyDistCounts[key] ?? 0) + 1;
  }

  ({double dist, bool isManual})? getDist(String a, String b) {
    final key = makePairKey(a, b);
    final manRaw = config.manualDistancesM[key];
    final manVal = parseNumericMeasureM(manRaw);
    if (manVal != null && manVal > 0) {
      return (dist: manVal, isManual: true);
    }
    final count = surveyDistCounts[key];
    if (count != null && count > 0) {
      return (dist: surveyDistSums[key]! / count, isManual: false);
    }
    return null;
  }

  // Record all baseline links present between configured stations
  final baselineLinks = <TriangulationLink>[];
  for (int i = 0; i < caps.length; i++) {
    for (int j = i + 1; j < caps.length; j++) {
      final d = getDist(effectiveLabels[i], effectiveLabels[j]);
      if (d != null) {
        baselineLinks.add(TriangulationLink(
          caposaldoLabel: effectiveLabels[i],
          targetLabel: effectiveLabels[j],
          distanceM: d.dist,
          isManual: d.isManual,
        ));
      }
    }
  }

  // Collect all target point labels (from associatedPoints column AND SurveyPoints referencing stations)
  final pointDisplayByNorm = <String, String>{};
  final associatedCapsByNorm = <String, List<String>>{};

  void ensureTarget(String rawLabel) {
    final norm = normalizeTriangulationLabel(rawLabel);
    if (norm.isEmpty || capNormSet.contains(norm)) return;
    pointDisplayByNorm.putIfAbsent(norm, () => rawLabel.trim().toUpperCase());
    associatedCapsByNorm.putIfAbsent(norm, () => []);
  }

  for (int i = 0; i < caps.length; i++) {
    for (final p in parseAssociatedPointTokens(caps[i].associatedPointsText)) {
      final norm = normalizeTriangulationLabel(p);
      if (capNormSet.contains(norm)) continue;
      ensureTarget(p);
      final list = associatedCapsByNorm[norm]!;
      if (!list.contains(effectiveLabels[i])) list.add(effectiveLabels[i]);
    }
  }

  for (final pt in surveyPoints) {
    final d = parseNumericMeasureM(pt.measure);
    if (d == null || d <= 0) continue;
    final nfp = normalizeTriangulationLabel(pt.fromPoint);
    final ntp = normalizeTriangulationLabel(pt.toPoint);
    if (capNormSet.contains(nfp) && !capNormSet.contains(ntp) && ntp.isNotEmpty) {
      ensureTarget(pt.toPoint);
    } else if (capNormSet.contains(ntp) && !capNormSet.contains(nfp) && nfp.isNotEmpty) {
      ensureTarget(pt.fromPoint);
    }
  }

  // Also include manual distance endpoints involving a configured station or known target
  config.manualDistancesM.forEach((pairKey, rawVal) {
    final d = parseNumericMeasureM(rawVal);
    if (d == null || d <= 0) return;
    final parts = pairKey.split('|');
    if (parts.length != 2) return;
    final n0 = parts[0];
    final n1 = parts[1];
    if (capNormSet.contains(n0) && !capNormSet.contains(n1)) {
      ensureTarget(n1);
    } else if (capNormSet.contains(n1) && !capNormSet.contains(n0)) {
      ensureTarget(n0);
    }
  });

  final sortedPointNorms = pointDisplayByNorm.keys.toList()
    ..sort((a, b) => _compareNaturalLabels(
        pointDisplayByNorm[a]!, pointDisplayByNorm[b]!));

  // Unified node coordinates for both stations and target points
  final capCoords = List<Point2D?>.filled(caps.length, null);
  final capStatuses = List<CaposaldoSolveStatus>.filled(
    caps.length,
    CaposaldoSolveStatus.missingReferences,
  );
  final capNotes = List<String>.filled(caps.length, '');
  final capRms = List<double?>.filled(caps.length, null);

  final targetCoords = <String, Point2D>{};
  final targetRms = <String, double?>{};
  final targetMax = <String, double?>{};
  final targetImpossible = <String>{};

  // Manual coordinates on stations
  for (int i = 0; i < caps.length; i++) {
    final ci = caps[i];
    if (ci.manualX != null && ci.manualY != null) {
      capCoords[i] = Point2D(ci.manualX!, ci.manualY!);
      capStatuses[i] = CaposaldoSolveStatus.manualOverride;
      capNotes[i] = 'Coordinate manuali';
    }
  }

  // Anchor Station 0 (A) at origin if not manually placed
  if (caps.isNotEmpty && capCoords[0] == null) {
    capCoords[0] = const Point2D(0.0, 0.0);
    capStatuses[0] = CaposaldoSolveStatus.anchorOrigin;
    capNotes[0] = 'Origine (0, 0)';
  }

  // Anchor a second reference node along +X so the network has orientation
  final solvedStationCount = capCoords.where((p) => p != null).length;
  bool usedAltAnchor = false;
  if (solvedStationCount < 2 && caps.length >= 2) {
    final lbl0 = effectiveLabels[0];
    final origin = capCoords[0] ?? const Point2D(0.0, 0.0);

    // 1) Prefer primary baseline A - B
    final dAB = getDist(lbl0, effectiveLabels[1]);
    if (dAB != null) {
      capCoords[1] = Point2D(origin.x + dAB.dist, origin.y);
      capStatuses[1] = CaposaldoSolveStatus.anchorBaseline;
      capNotes[1] = 'Base $lbl0-${effectiveLabels[1]} = ${dAB.dist.toStringAsFixed(3)} m';
    } else {
      // 2) Try direct distance from A to any other station C, D...
      int? anchoredStationIdx;
      for (int i = 2; i < caps.length; i++) {
        final dAI = getDist(lbl0, effectiveLabels[i]);
        if (dAI != null) {
          capCoords[i] = Point2D(origin.x + dAI.dist, origin.y);
          capStatuses[i] = CaposaldoSolveStatus.anchorBaseline;
          capNotes[i] = 'Base $lbl0-${effectiveLabels[i]} = ${dAI.dist.toStringAsFixed(3)} m';
          anchoredStationIdx = i;
          usedAltAnchor = true;
          break;
        }
      }

      // 3) If no station-to-station distance from A, try anchoring a target point T
      //    that has a direct target-to-target tie allowing trilateration (e.g. A-100 + 100-200 + A-200)
      if (anchoredStationIdx == null) {
        for (final tNorm in sortedPointNorms) {
          final tLbl = pointDisplayByNorm[tNorm]!;
          final dAT = getDist(lbl0, tLbl);
          if (dAT == null) continue;
          // Check if T connects to another target point T2 that also connects to A
          final formsTriangle = sortedPointNorms.any((otherNorm) {
            if (otherNorm == tNorm) return false;
            final otherLbl = pointDisplayByNorm[otherNorm]!;
            return getDist(tLbl, otherLbl) != null &&
                getDist(lbl0, otherLbl) != null;
          });
          if (formsTriangle) {
            targetCoords[tNorm] = Point2D(origin.x + dAT.dist, origin.y);
            targetRms[tNorm] = 0.0;
            targetMax[tNorm] = 0.0;
            usedAltAnchor = true;
            break;
          }
        }
      }
    }
  }

  // Helper to collect ALL solved neighbor observations for any node label
  List<({Point2D center, double dist})> collectAllSolvedObs(String nodeLabel) {
    final norm = normalizeTriangulationLabel(nodeLabel);
    final obs = <({Point2D center, double dist})>[];
    for (int j = 0; j < caps.length; j++) {
      if (capNorms[j] == norm || capCoords[j] == null) continue;
      final d = getDist(nodeLabel, effectiveLabels[j]);
      if (d != null) {
        obs.add((center: capCoords[j]!, dist: d.dist));
      }
    }
    for (final tNorm in sortedPointNorms) {
      if (tNorm == norm) continue;
      final tc = targetCoords[tNorm];
      if (tc == null) continue;
      final tLbl = pointDisplayByNorm[tNorm]!;
      final d = getDist(nodeLabel, tLbl);
      if (d != null) {
        obs.add((center: tc, dist: d.dist));
      }
    }
    return obs;
  }

  // Unified iterative propagation across BOTH stations and target points
  bool progress = true;
  int guard = 0;
  while (progress && guard < 40) {
    progress = false;
    guard++;

    // Try solving target points that have >= 2 solved neighbors
    for (final pNorm in sortedPointNorms) {
      if (targetCoords.containsKey(pNorm) || targetImpossible.contains(pNorm)) {
        continue;
      }
      final pLabel = pointDisplayByNorm[pNorm]!;
      final obs = collectAllSolvedObs(pLabel);
      if (obs.length >= 2) {
        final sideSign = config.pointSideSigns[pNorm] ?? 1;
        final solved = _solvePointFromObs(obs, sideSign);
        if (solved.impossible || solved.point == null) {
          targetImpossible.add(pNorm);
        } else {
          targetCoords[pNorm] = solved.point!;
          targetRms[pNorm] = solved.rmsMm;
          targetMax[pNorm] = solved.maxMm;
          progress = true;
        }
      }
    }

    // Try solving stations (1..N-1) that have >= 2 solved neighbors (stations or solved targets!)
    for (int i = 1; i < caps.length; i++) {
      if (capCoords[i] != null) continue;
      final ci = caps[i];
      final lblI = effectiveLabels[i];
      final obs = collectAllSolvedObs(lblI);
      if (obs.length >= 2) {
        final res = _solvePointFromObs(obs, ci.sideSign);
        if (res.point != null) {
          capCoords[i] = res.point;
          capStatuses[i] = CaposaldoSolveStatus.solved;
          capRms[i] = res.rmsMm;
          capNotes[i] = obs.length == 2
              ? 'Triangolata da 2 riferimenti'
              : 'Multilaterata (${obs.length} rif., RMS ${res.rmsMm?.toStringAsFixed(1) ?? "0"} mm)';
          progress = true;
        } else {
          capStatuses[i] = CaposaldoSolveStatus.impossibleTriangle;
          capNotes[i] = 'Triangolo impossibile: controlla le distanze di $lblI';
        }
      }
    }
  }

  // Final refinement pass for already-solved targets if extra stations got solved later!
  for (final pNorm in sortedPointNorms) {
    if (!targetCoords.containsKey(pNorm)) continue;
    final pLabel = pointDisplayByNorm[pNorm]!;
    final obs = collectAllSolvedObs(pLabel);
    if (obs.length >= 3) {
      final sideSign = config.pointSideSigns[pNorm] ?? 1;
      final solved = _solvePointFromObs(obs, sideSign);
      if (!solved.impossible && solved.point != null) {
        targetCoords[pNorm] = solved.point!;
        targetRms[pNorm] = solved.rmsMm;
        targetMax[pNorm] = solved.maxMm;
      }
    }
  }

  final missingBaselinePairs = <String>[];
  if (caps.length >= 2 && capCoords[1] == null) {
    if (capStatuses[1] != CaposaldoSolveStatus.impossibleTriangle) {
      capStatuses[1] = CaposaldoSolveStatus.missingBaseline;
      capNotes[1] =
          'Manca distanza base ${effectiveLabels[0]}-${effectiveLabels[1]} (o lato tra punti es. 100-200)';
    }
    if (!usedAltAnchor) {
      missingBaselinePairs.add('${effectiveLabels[0]}-${effectiveLabels[1]}');
    }
  }
  for (int i = 2; i < caps.length; i++) {
    if (capCoords[i] == null &&
        capStatuses[i] != CaposaldoSolveStatus.impossibleTriangle) {
      capStatuses[i] = CaposaldoSolveStatus.missingReferences;
      final obsCount = collectAllSolvedObs(effectiveLabels[i]).length;
      capNotes[i] =
          'Servono 2 collegamenti a punti/stazioni noti (es. base tra stazioni: $obsCount/2)';
      missingBaselinePairs.add(effectiveLabels[i]);
    }
  }

  final solvedCapisaldi = List.generate(caps.length, (i) {
    final c = caps[i];
    return SolvedCaposaldo(
      index: i,
      id: c.id,
      label: effectiveLabels[i],
      associatedPoints: parseAssociatedPointTokens(c.associatedPointsText),
      x: capCoords[i]?.x,
      y: capCoords[i]?.y,
      status: capStatuses[i],
      statusNote: capNotes[i],
      sideSign: c.sideSign,
      isManual: capStatuses[i] == CaposaldoSolveStatus.manualOverride,
      rmsErrorMm: capRms[i],
    );
  });

  final pointResults = <TriangulatedPointResult>[];
  int okCount = 0;
  int missingCount = 0;
  int impossibleCount = 0;

  for (final pNorm in sortedPointNorms) {
    final pLabel = pointDisplayByNorm[pNorm]!;
    final assocCaps = associatedCapsByNorm[pNorm] ?? const [];
    final links = <TriangulationLink>[];
    final missingFrom = <String>[];
    bool hasUnsolvedCapWithMeasure = false;

    for (final cap in solvedCapisaldi) {
      final d = getDist(cap.label, pLabel);
      if (d != null) {
        links.add(TriangulationLink(
          caposaldoLabel: cap.label,
          targetLabel: pLabel,
          distanceM: d.dist,
          isManual: d.isManual,
        ));
        if (!cap.isSolved) {
          hasUnsolvedCapWithMeasure = true;
        }
      } else if (assocCaps.contains(cap.label)) {
        missingFrom.add(cap.label);
      }
    }

    final sideSign = config.pointSideSigns[pNorm] ?? 1;

    if (links.isEmpty) {
      missingCount++;
      pointResults.add(TriangulatedPointResult(
        label: pLabel,
        associatedCapisaldi: assocCaps,
        links: links,
        missingFromCapisaldi: missingFrom,
        x: null,
        y: null,
        status: TriangulatedPointStatus.missingMeasures,
        statusMessage: 'Mancano le misure (0/2 stazioni)',
        sideSign: sideSign,
      ));
      continue;
    }

    if (links.length == 1) {
      missingCount++;
      final used = links.first.caposaldoLabel;
      pointResults.add(TriangulatedPointResult(
        label: pLabel,
        associatedCapisaldi: assocCaps,
        links: links,
        missingFromCapisaldi: missingFrom,
        x: null,
        y: null,
        status: TriangulatedPointStatus.needsSecondCaposaldo,
        statusMessage:
            'Manca 1 misura: rilevato solo da $used (1/2 stazioni)',
        sideSign: sideSign,
      ));
      continue;
    }

    final solvedPos = targetCoords[pNorm];
    if (targetImpossible.contains(pNorm)) {
      impossibleCount++;
      pointResults.add(TriangulatedPointResult(
        label: pLabel,
        associatedCapisaldi: assocCaps,
        links: links,
        missingFromCapisaldi: missingFrom,
        x: null,
        y: null,
        status: TriangulatedPointStatus.impossibleTriangle,
        statusMessage:
            'Triangolo impossibile: verifica le distanze misurate',
        sideSign: sideSign,
      ));
      continue;
    }

    if (solvedPos == null) {
      missingCount++;
      pointResults.add(TriangulatedPointResult(
        label: pLabel,
        associatedCapisaldi: assocCaps,
        links: links,
        missingFromCapisaldi: missingFrom,
        x: null,
        y: null,
        status: TriangulatedPointStatus.unsolvedCaposaldo,
        statusMessage: hasUnsolvedCapWithMeasure
            ? 'Rilevato da ${links.length} stazioni (${links.map((l) => l.caposaldoLabel).join(", ")}), ma manca una distanza base tra stazioni per orientarlo'
            : 'Mancano coordinate delle stazioni di riferimento',
        sideSign: sideSign,
      ));
      continue;
    }

    okCount++;
    final obsCount = collectAllSolvedObs(pLabel).length;
    final isRedundant = obsCount >= 3;
    final rms = targetRms[pNorm];

    // Non-blocking geometry check: intersection angle in gon between linked solved stations
    final linkedSolvedCaps = <SolvedCaposaldo>[];
    for (final l in links) {
      final capNorm = normalizeTriangulationLabel(l.caposaldoLabel);
      for (final cap in solvedCapisaldi) {
        if (cap.isSolved && normalizeTriangulationLabel(cap.label) == capNorm) {
          linkedSolvedCaps.add(cap);
          break;
        }
      }
    }
    double? minAngleGon;
    double? maxAngleGon;
    String? angleWarning;
    for (int i = 0; i < linkedSolvedCaps.length; i++) {
      for (int j = i + 1; j < linkedSolvedCaps.length; j++) {
        final c1 = linkedSolvedCaps[i];
        final c2 = linkedSolvedCaps[j];
        final v1x = c1.x! - solvedPos.x;
        final v1y = c1.y! - solvedPos.y;
        final v2x = c2.x! - solvedPos.x;
        final v2y = c2.y! - solvedPos.y;
        final len1 = math.sqrt(v1x * v1x + v1y * v1y);
        final len2 = math.sqrt(v2x * v2x + v2y * v2y);
        if (len1 < 1e-6 || len2 < 1e-6) continue;
        final rawCos = (v1x * v2x + v1y * v2y) / (len1 * len2);
        final double cosA = rawCos < -1.0 ? -1.0 : (rawCos > 1.0 ? 1.0 : rawCos);
        final angleGon = math.acos(cosA) * 200.0 / math.pi;
        if (minAngleGon == null || angleGon < minAngleGon) {
          minAngleGon = angleGon;
        }
        if (maxAngleGon == null || angleGon > maxAngleGon) {
          maxAngleGon = angleGon;
        }
        if (angleWarning == null && angleGon < 30.0) {
          angleWarning =
              'Angolo acuto ${angleGon.toStringAsFixed(1)} gon (${c1.label}–$pLabel–${c2.label} < 30 gon): solo segnalazione.';
        } else if (angleWarning == null && angleGon > 120.0) {
          angleWarning =
              'Angolo aperto ${angleGon.toStringAsFixed(1)} gon (${c1.label}–$pLabel–${c2.label} > 120 gon): solo segnalazione.';
        }
      }
    }

    pointResults.add(TriangulatedPointResult(
      label: pLabel,
      associatedCapisaldi: assocCaps,
      links: links,
      missingFromCapisaldi: missingFrom,
      x: solvedPos.x,
      y: solvedPos.y,
      status: isRedundant
          ? TriangulatedPointStatus.okRedundant
          : TriangulatedPointStatus.ok,
      statusMessage: isRedundant
          ? 'OK (${links.length} staz., RMS ${rms?.toStringAsFixed(1) ?? "0"} mm)'
          : 'OK (${links.length} stazioni)',
      sideSign: sideSign,
      rmsErrorMm: rms,
      maxErrorMm: targetMax[pNorm],
      minAngleGon: minAngleGon,
      maxAngleGon: maxAngleGon,
      angleWarning: angleWarning,
    ));
  }

  // Compute derived point-to-point distances (e.g. 100-200, 200-300, ...)
  final solvedTargets = pointResults.where((p) => p.isSolved).toList();
  final derivedDistances = <DerivedTargetDistance>[];
  if (solvedTargets.length >= 2) {
    void addDerivedPair(
      TriangulatedPointResult a,
      TriangulatedPointResult b, {
      required bool closing,
    }) {
      final d = math.sqrt(
        math.pow(b.x! - a.x!, 2) + math.pow(b.y! - a.y!, 2),
      );
      final direct = getDist(a.label, b.label);
      final deltaMm = direct != null
          ? ((d - direct.dist) * 1000.0 * 10.0).round() / 10.0
          : null;
      derivedDistances.add(DerivedTargetDistance(
        fromLabel: a.label,
        toLabel: b.label,
        distanceM: d,
        directMeasuredM: direct?.dist,
        deltaMm: deltaMm,
        isClosingEdge: closing,
      ));
    }

    for (int i = 0; i < solvedTargets.length - 1; i++) {
      addDerivedPair(solvedTargets[i], solvedTargets[i + 1], closing: false);
    }
    if (solvedTargets.length >= 3) {
      addDerivedPair(solvedTargets.last, solvedTargets.first, closing: true);
    }
  }

  return ExternalTriangulationResult(
    capisaldi: solvedCapisaldi,
    baselineLinks: baselineLinks,
    missingBaselinePairs: missingBaselinePairs,
    points: pointResults,
    derivedDistances: derivedDistances,
    okPointsCount: okCount,
    missingPointsCount: missingCount,
    impossiblePointsCount: impossibleCount,
  );
}

String _dxfNum(double val) {
  if (!val.isFinite || val.abs() < 1e-7) return '0.0';
  return val.toStringAsFixed(4);
}

String _dxfCleanText(String raw) {
  return raw
      .replaceAll(RegExp(r'[\r\n\t]+'), ' ')
      .replaceAll('²', '2')
      .replaceAll('↔', '-')
      .replaceAll('→', '-')
      .replaceAll('·', '-')
      .replaceAll('°', ' deg')
      .replaceAll('à', "a'")
      .replaceAll('è', "e'")
      .replaceAll('é', "e'")
      .replaceAll('ì', "i'")
      .replaceAll('ò', "o'")
      .replaceAll('ù', "u'")
      .replaceAll(RegExp(r'[^\x20-\x7E]'), '')
      .trim();
}

/// Generates a pure DXF R12 (AC1009) drawing containing solved stations,
/// triangulated target points, target contour segments (100-200, 200-300...),
/// measurement rays, and coordinate/distance labels.
String buildExternalTriangulationDxfString(
  ExternalTriangulationResult result,
  String projectTitle,
) {
  final entities = <String>[];
  double minX = double.infinity;
  double minY = double.infinity;
  double maxX = double.negativeInfinity;
  double maxY = double.negativeInfinity;

  void track(double x, double y) {
    if (!x.isFinite || !y.isFinite) return;
    if (x < minX) minX = x;
    if (y < minY) minY = y;
    if (x > maxX) maxX = x;
    if (y > maxY) maxY = y;
  }

  void pushLine(String layer, double x1, double y1, double x2, double y2) {
    if (!x1.isFinite || !y1.isFinite || !x2.isFinite || !y2.isFinite) return;
    track(x1, y1);
    track(x2, y2);
    entities.add([
      '0', 'LINE', '8', layer,
      '10', _dxfNum(x1), '20', _dxfNum(y1), '30', '0.0',
      '11', _dxfNum(x2), '21', _dxfNum(y2), '31', '0.0',
    ].join('\r\n'));
  }

  void pushCircle(String layer, double cx, double cy, double r) {
    if (!cx.isFinite || !cy.isFinite || !r.isFinite || r <= 0) return;
    track(cx - r, cy - r);
    track(cx + r, cy + r);
    entities.add([
      '0', 'CIRCLE', '8', layer,
      '10', _dxfNum(cx), '20', _dxfNum(cy), '30', '0.0',
      '40', _dxfNum(r),
    ].join('\r\n'));
  }

  void pushText(String layer, double x, double y, String raw, double h) {
    final txt = _dxfCleanText(raw);
    if (txt.isEmpty || !x.isFinite || !y.isFinite) return;
    track(x, y);
    entities.add([
      '0', 'TEXT', '8', layer,
      '10', _dxfNum(x), '20', _dxfNum(y), '30', '0.0',
      '40', _dxfNum(h),
      '1', txt,
      '50', '0.0',
      '7', 'STANDARD',
      '72', '1',
      '11', _dxfNum(x), '21', _dxfNum(y), '31', '0.0',
      '73', '2',
    ].join('\r\n'));
  }

  // First pass to compute drawing span for balanced symbol/text scale
  for (final c in result.capisaldi) {
    if (c.isSolved) track(c.x!, c.y!);
  }
  for (final p in result.points) {
    if (p.isSolved) track(p.x!, p.y!);
  }
  final span = (minX.isFinite && maxX.isFinite && minY.isFinite && maxY.isFinite)
      ? math.max(2.0, math.max(maxX - minX, maxY - minY))
      : 10.0;
  final symR = math.max(0.08, span * 0.018);
  final txtH = math.max(0.12, span * 0.024);

  final capMap = <String, SolvedCaposaldo>{
    for (final c in result.capisaldi) normalizeTriangulationLabel(c.label): c,
  };
  final targetMap = <String, TriangulatedPointResult>{
    for (final p in result.points)
      if (p.isSolved) normalizeTriangulationLabel(p.label): p,
  };

  // Baseline connections between stations
  for (final bl in result.baselineLinks) {
    final c1 = capMap[normalizeTriangulationLabel(bl.caposaldoLabel)];
    final c2 = capMap[normalizeTriangulationLabel(bl.targetLabel)];
    if (c1 == null || c2 == null || !c1.isSolved || !c2.isSolved) continue;
    pushLine('CAPISALDI', c1.x!, c1.y!, c2.x!, c2.y!);
    pushText(
      'TESTI_QUOTE',
      (c1.x! + c2.x!) / 2.0,
      (c1.y! + c2.y!) / 2.0 + txtH * 0.8,
      '${bl.distanceM.toStringAsFixed(3)} m',
      txtH * 0.72,
    );
  }

  // Measurement rays from stations to solved target points
  for (final p in result.points) {
    if (!p.isSolved) continue;
    for (final lk in p.links) {
      final c = capMap[normalizeTriangulationLabel(lk.caposaldoLabel)];
      if (c == null || !c.isSolved) continue;
      pushLine('MISURE_TRIANGOLAZIONE', c.x!, c.y!, p.x!, p.y!);
      pushText(
        'TESTI_QUOTE',
        (c.x! + p.x!) / 2.0,
        (c.y! + p.y!) / 2.0,
        '${lk.distanceM.toStringAsFixed(3)}',
        txtH * 0.62,
      );
    }
  }

  // Derived target contour lines (100-200, 200-300, ...)
  for (final dd in result.derivedDistances) {
    if (dd.isClosingEdge) continue;
    final p1 = targetMap[normalizeTriangulationLabel(dd.fromLabel)];
    final p2 = targetMap[normalizeTriangulationLabel(dd.toLabel)];
    if (p1 == null || p2 == null || !p1.isSolved || !p2.isSolved) continue;
    pushLine('CONTORNO_PUNTI', p1.x!, p1.y!, p2.x!, p2.y!);
    pushText(
      'TESTI_QUOTE',
      (p1.x! + p2.x!) / 2.0,
      (p1.y! + p2.y!) / 2.0 + txtH * 0.9,
      '${dd.fromLabel}-${dd.toLabel}: ${dd.distanceM.toStringAsFixed(3)} m',
      txtH * 0.82,
    );
  }

  // Stations triangular markers + labels
  for (final c in result.capisaldi) {
    if (!c.isSolved) continue;
    final x = c.x!;
    final y = c.y!;
    final triR = symR * 1.45;
    final p1x = x;
    final p1y = y + triR;
    final p2x = x - triR * 0.866;
    final p2y = y - triR * 0.5;
    final p3x = x + triR * 0.866;
    final p3y = y - triR * 0.5;
    pushLine('CAPISALDI', p1x, p1y, p2x, p2y);
    pushLine('CAPISALDI', p2x, p2y, p3x, p3y);
    pushLine('CAPISALDI', p3x, p3y, p1x, p1y);
    pushCircle('CAPISALDI', x, y, symR * 0.35);
    pushText(
      'TESTI_QUOTE',
      x,
      y + triR + txtH * 0.9,
      '${c.label} (${x.toStringAsFixed(3)}, ${y.toStringAsFixed(3)})',
      txtH,
    );
  }

  // Solved target points markers + labels
  for (final p in result.points) {
    if (!p.isSolved) continue;
    final x = p.x!;
    final y = p.y!;
    pushCircle('PUNTI_RILEVATI', x, y, symR * 0.85);
    pushLine('PUNTI_RILEVATI', x - symR * 1.2, y, x + symR * 1.2, y);
    pushLine('PUNTI_RILEVATI', x, y - symR * 1.2, x, y + symR * 1.2);
    pushText(
      'TESTI_QUOTE',
      x,
      y - symR - txtH * 0.85,
      '${p.label} (${x.toStringAsFixed(3)}, ${y.toStringAsFixed(3)})',
      txtH * 0.85,
    );
  }

  final safeTitle = _dxfCleanText(
    projectTitle.trim().isEmpty ? 'Rilievo Esterno' : projectTitle.trim(),
  );
  final rawMinX = minX.isFinite ? minX - symR * 3 : 0.0;
  final rawMaxX = maxX.isFinite ? maxX + symR * 3 : 10.0;
  final rawMinY = minY.isFinite ? minY - symR * 3 : 0.0;
  final rawMaxY = maxY.isFinite ? maxY + symR * 3 : 10.0;
  final titleX = (rawMinX + rawMaxX) / 2.0;
  final titleY = rawMaxY + txtH * 1.2;
  pushText(
    'TESTI_QUOTE',
    titleX,
    titleY,
    safeTitle,
    txtH * 1.15,
  );

  final extMinX = rawMinX;
  final extMinY = rawMinY;
  final extMaxX = rawMaxX;
  final extMaxY = titleY + txtH * 1.8;
  final viewCx = (extMinX + extMaxX) / 2.0;
  final viewCy = (extMinY + extMaxY) / 2.0;
  final viewH = math.max(
    4.0,
    math.max((extMaxY - extMinY) * 1.25, (extMaxX - extMinX) * 0.8),
  );

  final layerDefs = const [
    ('0', 7),
    ('CAPISALDI', 1),
    ('PUNTI_RILEVATI', 5),
    ('CONTORNO_PUNTI', 4),
    ('MISURE_TRIANGOLAZIONE', 8),
    ('TESTI_QUOTE', 3),
  ];
  final layerEntries = layerDefs
      .map((l) => [
            '0', 'LAYER',
            '2', l.$1, '70', '0', '62', '${l.$2}', '6', 'CONTINUOUS',
          ].join('\r\n'))
      .toList();

  final header = [
    '0', 'SECTION', '2', 'HEADER',
    '9', '\$ACADVER', '1', 'AC1009',
    '9', '\$INSBASE', '10', '0.0', '20', '0.0', '30', '0.0',
    '9', '\$EXTMIN', '10', _dxfNum(extMinX), '20', _dxfNum(extMinY), '30', '0.0',
    '9', '\$EXTMAX', '10', _dxfNum(extMaxX), '20', _dxfNum(extMaxY), '30', '0.0',
    '9', '\$LIMMIN', '10', _dxfNum(extMinX), '20', _dxfNum(extMinY),
    '9', '\$LIMMAX', '10', _dxfNum(extMaxX), '20', _dxfNum(extMaxY),
    '9', '\$LUNITS', '70', '2',
    '9', '\$LUPREC', '70', '3',
    '9', '\$CLAYER', '8', '0',
    '9', '\$TEXTSTYLE', '7', 'STANDARD',
    '9', '\$TILEMODE', '70', '1',
    '0', 'ENDSEC',
  ].join('\r\n');

  final tables = [
    '0', 'SECTION', '2', 'TABLES',
    '0', 'TABLE', '2', 'VPORT', '70', '1',
    '0', 'VPORT',
    '2', '*ACTIVE', '70', '0',
    '10', '0.0', '20', '0.0',
    '11', '1.0', '21', '1.0',
    '12', _dxfNum(viewCx), '22', _dxfNum(viewCy),
    '40', _dxfNum(viewH), '41', '1.5',
    '0', 'ENDTAB',
    '0', 'TABLE', '2', 'LTYPE', '70', '1',
    '0', 'LTYPE', '2', 'CONTINUOUS', '70', '0', '3', 'Solid line', '72', '65', '73', '0', '40', '0.0',
    '0', 'ENDTAB',
    '0', 'TABLE', '2', 'LAYER', '70', '${layerEntries.length}',
    ...layerEntries,
    '0', 'ENDTAB',
    '0', 'TABLE', '2', 'STYLE', '70', '1',
    '0', 'STYLE', '2', 'STANDARD', '70', '0', '40', '0.0', '41', '1.0', '50', '0.0', '71', '0', '42', '0.18', '3', 'txt', '4', '',
    '0', 'ENDTAB',
    '0', 'ENDSEC',
  ].join('\r\n');

  const blocks = '0\r\nSECTION\r\n2\r\nBLOCKS\r\n0\r\nENDSEC';
  final entSec = [
    '0', 'SECTION', '2', 'ENTITIES',
    ...entities,
    '0', 'ENDSEC',
  ].join('\r\n');

  return '$header\r\n$tables\r\n$blocks\r\n$entSec\r\n0\r\nEOF\r\n';
}
