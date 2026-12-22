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

int _compareNaturalLabels(String a, String b) {
  final na = double.tryParse(a.replaceAll(',', '.'));
  final nb = double.tryParse(b.replaceAll(',', '.'));
  if (na != null && nb != null) return na.compareTo(nb);
  if (na != null) return -1;
  if (nb != null) return 1;
  return a.toUpperCase().compareTo(b.toUpperCase());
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
  });

  bool get isSolved => x != null && y != null && x!.isFinite && y!.isFinite;
}

class ExternalTriangulationResult {
  final List<SolvedCaposaldo> capisaldi;
  final List<TriangulationLink> baselineLinks;
  final List<String> missingBaselinePairs;
  final List<TriangulatedPointResult> points;
  final int okPointsCount;
  final int missingPointsCount;
  final int impossiblePointsCount;

  const ExternalTriangulationResult({
    required this.capisaldi,
    required this.baselineLinks,
    required this.missingBaselinePairs,
    required this.points,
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

/// Auto-detects capisaldi labels & associated points from existing SurveyPoints.
ExternalTriangulationConfig detectTriangulationFromSurveyPoints(
  ExternalTriangulationConfig current,
  List<SurveyPoint> surveyPoints,
) {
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
      // Baseline between two capisaldi, keep out of target point column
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
    final existingTokens = parseAssociatedPointTokens(c.associatedPointsText);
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

/// Computes the complete triangulation network (capisaldi + target points + verification).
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
          : 'C${i + 1}';
    },
  );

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

  final capCoords = List<Point2D?>.filled(caps.length, null);
  final capStatuses = List<CaposaldoSolveStatus>.filled(
    caps.length,
    CaposaldoSolveStatus.missingReferences,
  );
  final capNotes = List<String>.filled(caps.length, '');
  final capRms = List<double?>.filled(caps.length, null);

  final baselineLinks = <TriangulationLink>[];
  final missingBaselinePairs = <String>[];

  // Record all baseline links present between capisaldi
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

  // Caposaldo 0 (A)
  if (caps.isNotEmpty) {
    final c0 = caps[0];
    if (c0.manualX != null && c0.manualY != null) {
      capCoords[0] = Point2D(c0.manualX!, c0.manualY!);
      capStatuses[0] = CaposaldoSolveStatus.manualOverride;
      capNotes[0] = 'Coordinate manuali';
    } else {
      capCoords[0] = const Point2D(0.0, 0.0);
      capStatuses[0] = CaposaldoSolveStatus.anchorOrigin;
      capNotes[0] = 'Origine (0, 0)';
    }
  }

  // Caposaldo 1 (B)
  if (caps.length >= 2) {
    final lbl0 = effectiveLabels[0];
    final lbl1 = effectiveLabels[1];
    final c1 = caps[1];
    if (c1.manualX != null && c1.manualY != null) {
      capCoords[1] = Point2D(c1.manualX!, c1.manualY!);
      capStatuses[1] = CaposaldoSolveStatus.manualOverride;
      capNotes[1] = 'Coordinate manuali';
    } else {
      final dAB = getDist(lbl0, lbl1);
      if (dAB != null) {
        final origin = capCoords[0] ?? const Point2D(0, 0);
        capCoords[1] = Point2D(origin.x + dAB.dist, origin.y);
        capStatuses[1] = CaposaldoSolveStatus.anchorBaseline;
        capNotes[1] = 'Base $lbl0-$lbl1 = ${dAB.dist.toStringAsFixed(3)} m';
      } else {
        capStatuses[1] = CaposaldoSolveStatus.missingBaseline;
        capNotes[1] = 'Manca la distanza base $lbl0-$lbl1';
        missingBaselinePairs.add('$lbl0-$lbl1');
      }
    }
  }

  // Capisaldi 2..4 (C, D, E) solved iteratively
  bool progress = true;
  while (progress) {
    progress = false;
    for (int i = 2; i < caps.length; i++) {
      if (capCoords[i] != null) continue;
      final ci = caps[i];
      final lblI = effectiveLabels[i];
      if (ci.manualX != null && ci.manualY != null) {
        capCoords[i] = Point2D(ci.manualX!, ci.manualY!);
        capStatuses[i] = CaposaldoSolveStatus.manualOverride;
        capNotes[i] = 'Coordinate manuali';
        progress = true;
        continue;
      }
      final obs = <({Point2D center, double dist})>[];
      for (int j = 0; j < caps.length; j++) {
        if (j == i || capCoords[j] == null) continue;
        final d = getDist(lblI, effectiveLabels[j]);
        if (d != null) {
          obs.add((center: capCoords[j]!, dist: d.dist));
        }
      }
      if (obs.length >= 2) {
        final res = _solvePointFromObs(obs, ci.sideSign);
        if (res.point != null) {
          capCoords[i] = res.point;
          capStatuses[i] = CaposaldoSolveStatus.solved;
          capRms[i] = res.rmsMm;
          capNotes[i] = obs.length == 2
              ? 'Triangolato da 2 capisaldi'
              : 'Multilaterato (${obs.length} cap., RMS ${res.rmsMm?.toStringAsFixed(1) ?? "0"} mm)';
          progress = true;
        } else {
          capStatuses[i] = CaposaldoSolveStatus.impossibleTriangle;
          capNotes[i] = 'Triangolo impossibile: controlla le distanze di $lblI';
        }
      } else {
        capStatuses[i] = CaposaldoSolveStatus.missingReferences;
        capNotes[i] =
            'Servono almeno 2 distanze verso capisaldi già posizionati (${obs.length}/2)';
      }
    }
  }

  for (int i = 2; i < caps.length; i++) {
    if (capCoords[i] == null &&
        capStatuses[i] == CaposaldoSolveStatus.missingReferences) {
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

  final capByNorm = <String, SolvedCaposaldo>{
    for (final c in solvedCapisaldi) normalizeTriangulationLabel(c.label): c,
  };

  // Collect all target point labels (from associatedPoints column AND SurveyPoints referencing capisaldi)
  final pointDisplayByNorm = <String, String>{};
  final associatedCapsByNorm = <String, List<String>>{};

  void ensureTarget(String rawLabel) {
    final norm = normalizeTriangulationLabel(rawLabel);
    if (norm.isEmpty || capByNorm.containsKey(norm)) return;
    pointDisplayByNorm.putIfAbsent(norm, () => rawLabel.trim().toUpperCase());
    associatedCapsByNorm.putIfAbsent(norm, () => []);
  }

  for (final c in solvedCapisaldi) {
    for (final p in c.associatedPoints) {
      final norm = normalizeTriangulationLabel(p);
      if (capByNorm.containsKey(norm)) continue;
      ensureTarget(p);
      final list = associatedCapsByNorm[norm]!;
      if (!list.contains(c.label)) list.add(c.label);
    }
  }

  for (final pt in surveyPoints) {
    final d = parseNumericMeasureM(pt.measure);
    if (d == null || d <= 0) continue;
    final nfp = normalizeTriangulationLabel(pt.fromPoint);
    final ntp = normalizeTriangulationLabel(pt.toPoint);
    if (capByNorm.containsKey(nfp) && !capByNorm.containsKey(ntp) && ntp.isNotEmpty) {
      ensureTarget(pt.toPoint);
    } else if (capByNorm.containsKey(ntp) && !capByNorm.containsKey(nfp) && nfp.isNotEmpty) {
      ensureTarget(pt.fromPoint);
    }
  }

  final sortedPointNorms = pointDisplayByNorm.keys.toList()
    ..sort((a, b) => _compareNaturalLabels(
        pointDisplayByNorm[a]!, pointDisplayByNorm[b]!));

  final pointResults = <TriangulatedPointResult>[];
  int okCount = 0;
  int missingCount = 0;
  int impossibleCount = 0;

  for (final pNorm in sortedPointNorms) {
    final pLabel = pointDisplayByNorm[pNorm]!;
    final assocCaps = associatedCapsByNorm[pNorm] ?? const [];
    final links = <TriangulationLink>[];
    final solvedObs = <({Point2D center, double dist})>[];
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
        if (cap.isSolved) {
          solvedObs.add((center: Point2D(cap.x!, cap.y!), dist: d.dist));
        } else {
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
        statusMessage: 'Mancano le misure (0/2 capisaldi)',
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
            'Manca 1 misura: rilevato solo da $used (1/2 capisaldi)',
        sideSign: sideSign,
      ));
      continue;
    }

    if (solvedObs.length < 2 && hasUnsolvedCapWithMeasure) {
      missingCount++;
      pointResults.add(TriangulatedPointResult(
        label: pLabel,
        associatedCapisaldi: assocCaps,
        links: links,
        missingFromCapisaldi: missingFrom,
        x: null,
        y: null,
        status: TriangulatedPointStatus.unsolvedCaposaldo,
        statusMessage:
            'Mancano coordinate dei capisaldi di riferimento',
        sideSign: sideSign,
      ));
      continue;
    }

    final solved = _solvePointFromObs(solvedObs, sideSign);
    if (solved.impossible || solved.point == null) {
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

    okCount++;
    final isRedundant = solvedObs.length >= 3;
    pointResults.add(TriangulatedPointResult(
      label: pLabel,
      associatedCapisaldi: assocCaps,
      links: links,
      missingFromCapisaldi: missingFrom,
      x: solved.point!.x,
      y: solved.point!.y,
      status: isRedundant
          ? TriangulatedPointStatus.okRedundant
          : TriangulatedPointStatus.ok,
      statusMessage: isRedundant
          ? 'OK (${solvedObs.length} cap., RMS ${solved.rmsMm?.toStringAsFixed(1) ?? "0"} mm)'
          : 'OK (2 capisaldi)',
      sideSign: sideSign,
      rmsErrorMm: solved.rmsMm,
      maxErrorMm: solved.maxMm,
    ));
  }

  return ExternalTriangulationResult(
    capisaldi: solvedCapisaldi,
    baselineLinks: baselineLinks,
    missingBaselinePairs: missingBaselinePairs,
    points: pointResults,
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

/// Generates a pure DXF R12 (AC1009) drawing containing solved capisaldi,
/// triangulated target points, measurement lines, and coordinate labels.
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

  // Baseline connections between capisaldi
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

  // Measurement lines from capisaldi to solved points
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
        '${lk.distanceM.toStringAsFixed(2)}',
        txtH * 0.62,
      );
    }
  }

  // Capisaldi triangular markers + labels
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
      '${c.label} (${x.toStringAsFixed(2)}, ${y.toStringAsFixed(2)})',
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
      '${p.label} (${x.toStringAsFixed(2)}, ${y.toStringAsFixed(2)})',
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
