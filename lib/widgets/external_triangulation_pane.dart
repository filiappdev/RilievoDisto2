import 'dart:math' as math;
import 'package:flutter/material.dart';
import '../models/survey_models.dart';
import '../services/external_triangulation.dart';
import '../services/internal_geometry.dart';

class ExternalTriangulationPane extends StatefulWidget {
  final SurveyProject activeProject;
  final List<SurveyPoint> projectPoints;
  final bool isDarkTheme;
  final bool isClosed;
  final VoidCallback onUnlockProject;
  final ValueChanged<ExternalTriangulationConfig> onChangeConfig;
  final VoidCallback onExportDxf;

  const ExternalTriangulationPane({
    super.key,
    required this.activeProject,
    required this.projectPoints,
    required this.isDarkTheme,
    required this.isClosed,
    required this.onUnlockProject,
    required this.onChangeConfig,
    required this.onExportDxf,
  });

  @override
  State<ExternalTriangulationPane> createState() =>
      _ExternalTriangulationPaneState();
}

class _ExternalTriangulationPaneState extends State<ExternalTriangulationPane> {
  final Map<String, TextEditingController> _labelCtrls = {};
  final Map<String, TextEditingController> _pointsCtrls = {};
  final Map<String, TextEditingController> _baseDistCtrls = {};
  bool _showAdvancedStationTable = false;
  String? _customPairFrom;
  String? _customPairTo;

  ExternalTriangulationConfig get _config {
    final saved = widget.activeProject.externalTriangulation;
    if (saved != null) {
      return saved.withCount(saved.capisaldiCount);
    }
    if (widget.projectPoints.isNotEmpty) {
      return autoInferExternalTriangulationConfig(widget.projectPoints);
    }
    return ExternalTriangulationConfig.defaults(count: 2);
  }

  @override
  void initState() {
    super.initState();
    _syncControllers(forceAll: true);
  }

  @override
  void didUpdateWidget(covariant ExternalTriangulationPane oldWidget) {
    super.didUpdateWidget(oldWidget);
    final switchedProject = oldWidget.activeProject.id != widget.activeProject.id;
    _syncControllers(forceAll: switchedProject);
  }

  void _syncControllers({bool forceAll = false}) {
    final cfg = _config;
    final activeCapIds = cfg.capisaldi.map((c) => c.id).toSet();

    final staleCapIds =
        _labelCtrls.keys.where((k) => !activeCapIds.contains(k)).toList();
    for (final k in staleCapIds) {
      final lc = _labelCtrls.remove(k);
      final pc = _pointsCtrls.remove(k);
      if (lc != null || pc != null) {
        WidgetsBinding.instance.addPostFrameCallback((_) {
          lc?.dispose();
          pc?.dispose();
        });
      }
    }

    for (final c in cfg.capisaldi) {
      final lc = _labelCtrls.putIfAbsent(
        c.id,
        () => TextEditingController(text: c.label),
      );
      if (forceAll || (lc.text != c.label && !lc.selection.isValid)) {
        lc.text = c.label;
      }
      final pc = _pointsCtrls.putIfAbsent(
        c.id,
        () => TextEditingController(text: c.associatedPointsText),
      );
      if (forceAll ||
          (pc.text != c.associatedPointsText && !pc.selection.isValid)) {
        pc.text = c.associatedPointsText;
      }
    }

    final activePairs = <String>{};
    for (int i = 0; i < cfg.capisaldi.length; i++) {
      for (int j = i + 1; j < cfg.capisaldi.length; j++) {
        activePairs
            .add(makePairKey(cfg.capisaldi[i].label, cfg.capisaldi[j].label));
      }
    }
    final stalePairs =
        _baseDistCtrls.keys.where((k) => !activePairs.contains(k)).toList();
    for (final k in stalePairs) {
      final dc = _baseDistCtrls.remove(k);
      if (dc != null) {
        WidgetsBinding.instance.addPostFrameCallback((_) {
          dc.dispose();
        });
      }
    }
    for (final pk in activePairs) {
      final manualVal = cfg.manualDistancesM[pk] ?? '';
      final dc = _baseDistCtrls.putIfAbsent(
        pk,
        () => TextEditingController(text: manualVal),
      );
      if (forceAll || (dc.text != manualVal && !dc.selection.isValid)) {
        dc.text = manualVal;
      }
    }
  }

  @override
  void dispose() {
    for (final c in _labelCtrls.values) {
      c.dispose();
    }
    for (final c in _pointsCtrls.values) {
      c.dispose();
    }
    for (final c in _baseDistCtrls.values) {
      c.dispose();
    }
    super.dispose();
  }

  void _updateConfig(ExternalTriangulationConfig next) {
    if (widget.isClosed) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Progetto chiuso. Premi "Riapri" per modificare.'),
        ),
      );
      return;
    }
    widget.onChangeConfig(next);
  }

  void _setCount(int count) {
    _updateConfig(_config.withCount(count));
  }

  void _toggleStationChip(String label) {
    if (widget.isClosed) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Progetto chiuso. Premi "Riapri" per modificare.'),
        ),
      );
      return;
    }
    final next = toggleStationInConfig(_config, label, widget.projectPoints);
    if (next == null) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Servono almeno 2 stazioni per eseguire la triangolazione.'),
        ),
      );
      return;
    }
    for (final c in next.capisaldi) {
      _labelCtrls[c.id]?.text = c.label;
      _pointsCtrls[c.id]?.text = c.associatedPointsText;
    }
    _updateConfig(next);
  }

  void _autoDetectFromMeasures() {
    if (widget.isClosed) return;
    final next = widget.projectPoints.isNotEmpty
        ? autoInferExternalTriangulationConfig(widget.projectPoints)
        : detectTriangulationFromSurveyPoints(_config, widget.projectPoints);
    for (final c in next.capisaldi) {
      _labelCtrls[c.id]?.text = c.label;
      _pointsCtrls[c.id]?.text = c.associatedPointsText;
    }
    _updateConfig(next);
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(
        content: Text('Stazioni e associazioni aggiornate dalle misure acquisite.'),
      ),
    );
  }

  void _updateCaposaldo(int index, ExternalCaposaldo updated) {
    final cfg = _config;
    if (index < 0 || index >= cfg.capisaldi.length) return;
    final prev = cfg.capisaldi[index];
    final list = [...cfg.capisaldi];
    list[index] = updated;

    final oldNorm = normalizeTriangulationLabel(prev.label);
    final newNorm = normalizeTriangulationLabel(updated.label);
    Map<String, String>? migratedDistances;
    if (oldNorm != newNorm && oldNorm.isNotEmpty && newNorm.isNotEmpty) {
      final oldCollision = cfg.capisaldi.asMap().entries.any((e) =>
          e.key != index && normalizeTriangulationLabel(e.value.label) == oldNorm);
      final newCollision = cfg.capisaldi.asMap().entries.any((e) =>
          e.key != index && normalizeTriangulationLabel(e.value.label) == newNorm);
      if (!oldCollision && !newCollision && cfg.manualDistancesM.isNotEmpty) {
        final nextDist = <String, String>{};
        cfg.manualDistancesM.forEach((key, val) {
          final parts = key.split('|');
          if (parts.length == 2) {
            final p0 = parts[0] == oldNorm ? newNorm : parts[0];
            final p1 = parts[1] == oldNorm ? newNorm : parts[1];
            nextDist[makePairKey(p0, p1)] = val;
          } else {
            nextDist[key] = val;
          }
        });
        migratedDistances = nextDist;
      }
    }

    _updateConfig(
      cfg.copyWith(
        capisaldi: list,
        manualDistancesM: migratedDistances,
      ),
    );
  }

  void _setManualDistance(String a, String b, String rawVal) {
    final cfg = _config;
    final key = makePairKey(a, b);
    final nextMap = Map<String, String>.from(cfg.manualDistancesM);
    final cleaned = rawVal.trim();
    if (cleaned.isEmpty) {
      nextMap.remove(key);
    } else {
      nextMap[key] = cleaned;
    }
    _updateConfig(cfg.copyWith(manualDistancesM: nextMap));
  }

  void _flipPointSide(String pointLabel) {
    final cfg = _config;
    final norm = normalizeTriangulationLabel(pointLabel);
    final nextSigns = Map<String, int>.from(cfg.pointSideSigns);
    final current = nextSigns[norm] ?? 1;
    nextSigns[norm] = -current;
    _updateConfig(cfg.copyWith(pointSideSigns: nextSigns));
  }

  Future<void> _promptAddManualDistance({
    String? prefillFrom,
    String? prefillTo,
  }) async {
    if (widget.isClosed) return;
    final cfg = _config;
    final suggestions = <String>{
      ...cfg.capisaldi.map((c) => c.label.trim().toUpperCase()),
      ...extractUniqueSurveyLabels(widget.projectPoints),
    }.where((s) => s.isNotEmpty).toList();

    final fromCtrl = TextEditingController(text: prefillFrom ?? '');
    final toCtrl = TextEditingController(text: prefillTo ?? '');
    final distCtrl = TextEditingController();

    final saved = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Aggiungi distanza di collegamento'),
        content: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              const Text(
                'Utile per aggiungere una distanza base tra stazioni (es. A ↔ B, C ↔ D) oppure un lato misurato tra punti (es. 100 ↔ 200).',
                style: TextStyle(fontSize: 12),
              ),
              if (suggestions.isNotEmpty) ...[
                const SizedBox(height: 8),
                Wrap(
                  spacing: 6,
                  runSpacing: 4,
                  children: [
                    for (final s in suggestions)
                      ActionChip(
                        visualDensity: VisualDensity.compact,
                        label: Text(
                          s,
                          style: const TextStyle(
                            fontSize: 11,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                        onPressed: () {
                          if (fromCtrl.text.trim().isEmpty) {
                            fromCtrl.text = s;
                          } else {
                            toCtrl.text = s;
                          }
                        },
                      ),
                  ],
                ),
              ],
              const SizedBox(height: 10),
              Row(
                children: [
                  Expanded(
                    child: TextField(
                      controller: fromCtrl,
                      textCapitalization: TextCapitalization.characters,
                      decoration: const InputDecoration(
                        labelText: 'Da (es. A)',
                        isDense: true,
                        border: OutlineInputBorder(),
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: TextField(
                      controller: toCtrl,
                      textCapitalization: TextCapitalization.characters,
                      decoration: const InputDecoration(
                        labelText: 'A (es. B)',
                        isDense: true,
                        border: OutlineInputBorder(),
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 10),
              TextField(
                controller: distCtrl,
                autofocus: prefillFrom != null && prefillTo != null,
                keyboardType: const TextInputType.numberWithOptions(decimal: true),
                decoration: const InputDecoration(
                  labelText: 'Distanza misurata (m)',
                  hintText: 'es. 12.450',
                  isDense: true,
                  border: OutlineInputBorder(),
                ),
              ),
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: const Text('Annulla'),
          ),
          FilledButton(
            style: FilledButton.styleFrom(
              backgroundColor: const Color(0xFFE30613),
            ),
            onPressed: () => Navigator.of(ctx).pop(true),
            child: const Text('Salva distanza'),
          ),
        ],
      ),
    );

    final fTxt = fromCtrl.text.trim().toUpperCase();
    final tTxt = toCtrl.text.trim().toUpperCase();
    final dTxt = distCtrl.text;
    Future<void>.delayed(const Duration(milliseconds: 350), () {
      fromCtrl.dispose();
      toCtrl.dispose();
      distCtrl.dispose();
    });

    if (saved == true) {
      final parsed = parseNumericMeasureM(dTxt);
      if (fTxt.isNotEmpty &&
          tTxt.isNotEmpty &&
          normalizeTriangulationLabel(fTxt) != normalizeTriangulationLabel(tTxt) &&
          parsed != null &&
          parsed > 0) {
        _setManualDistance(fTxt, tTxt, parsed.toStringAsFixed(3));
      }
    }
  }

  Future<void> _editManualCapCoords(int idx, SolvedCaposaldo solved) async {
    if (widget.isClosed) return;
    final cfg = _config;
    final cap = cfg.capisaldi[idx];
    final xCtrl = TextEditingController(
      text: cap.manualX?.toStringAsFixed(3) ??
          (solved.x?.toStringAsFixed(3) ?? ''),
    );
    final yCtrl = TextEditingController(
      text: cap.manualY?.toStringAsFixed(3) ??
          (solved.y?.toStringAsFixed(3) ?? ''),
    );
    final action = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text('Coordinate stazione ${cap.label}'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            const Text(
              'Lascia vuoto e premi "Automatiche" per calcolarle dalla rete.',
              style: TextStyle(fontSize: 12),
            ),
            const SizedBox(height: 10),
            TextField(
              controller: xCtrl,
              keyboardType: const TextInputType.numberWithOptions(
                decimal: true,
                signed: true,
              ),
              decoration: const InputDecoration(
                labelText: 'Coordinata X (m)',
                isDense: true,
                border: OutlineInputBorder(),
              ),
            ),
            const SizedBox(height: 10),
            TextField(
              controller: yCtrl,
              keyboardType: const TextInputType.numberWithOptions(
                decimal: true,
                signed: true,
              ),
              decoration: const InputDecoration(
                labelText: 'Coordinata Y (m)',
                isDense: true,
                border: OutlineInputBorder(),
              ),
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop('auto'),
            child: const Text('Automatiche'),
          ),
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(),
            child: const Text('Annulla'),
          ),
          FilledButton(
            style:
                FilledButton.styleFrom(backgroundColor: const Color(0xFFE30613)),
            onPressed: () => Navigator.of(ctx).pop('save'),
            child: const Text('Salva'),
          ),
        ],
      ),
    );
    final xText = xCtrl.text;
    final yText = yCtrl.text;
    Future<void>.delayed(const Duration(milliseconds: 350), () {
      xCtrl.dispose();
      yCtrl.dispose();
    });
    if (action == 'auto') {
      _updateCaposaldo(
        idx,
        cap.copyWith(clearManualX: true, clearManualY: true),
      );
    } else if (action == 'save') {
      final mx = double.tryParse(xText.trim().replaceAll(',', '.'));
      final my = double.tryParse(yText.trim().replaceAll(',', '.'));
      if (mx != null && mx.isFinite && my != null && my.isFinite) {
        _updateCaposaldo(idx, cap.copyWith(manualX: mx, manualY: my));
      }
    }
  }

  Future<void> _promptMissingPointDistance(
    String targetLabel,
    List<SolvedCaposaldo> capisaldi,
    List<TriangulationLink> existingLinks,
  ) async {
    if (widget.isClosed) return;
    final usedCaps = existingLinks
        .map((l) => normalizeTriangulationLabel(l.caposaldoLabel))
        .toSet();
    final availableCaps = capisaldi
        .where((c) => !usedCaps.contains(normalizeTriangulationLabel(c.label)))
        .toList();
    if (availableCaps.isEmpty) return;

    String selectedCap = availableCaps.first.label;
    final distCtrl = TextEditingController();

    final saved = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx2, setLocal) => AlertDialog(
          title: Text('Aggiungi misura per punto $targetLabel'),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              DropdownButtonFormField<String>(
                initialValue: selectedCap,
                decoration: const InputDecoration(
                  labelText: 'Da stazione',
                  isDense: true,
                  border: OutlineInputBorder(),
                ),
                items: availableCaps
                    .map((c) => DropdownMenuItem(
                          value: c.label,
                          child: Text('Stazione ${c.label}'),
                        ))
                    .toList(),
                onChanged: (v) {
                  if (v != null) setLocal(() => selectedCap = v);
                },
              ),
              const SizedBox(height: 10),
              TextField(
                controller: distCtrl,
                autofocus: true,
                keyboardType: const TextInputType.numberWithOptions(decimal: true),
                decoration: InputDecoration(
                  labelText: 'Distanza $selectedCap → $targetLabel (m)',
                  hintText: 'es. 5.420',
                  isDense: true,
                  border: const OutlineInputBorder(),
                ),
              ),
            ],
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(ctx2).pop(false),
              child: const Text('Annulla'),
            ),
            FilledButton(
              style: FilledButton.styleFrom(
                backgroundColor: const Color(0xFFE30613),
              ),
              onPressed: () => Navigator.of(ctx2).pop(true),
              child: const Text('Salva misura'),
            ),
          ],
        ),
      ),
    );
    final rawVal = distCtrl.text;
    Future<void>.delayed(const Duration(milliseconds: 350), distCtrl.dispose);

    if (saved == true) {
      final parsed = parseNumericMeasureM(rawVal);
      if (parsed != null && parsed > 0) {
        final cfg = _config;
        final nextDist = Map<String, String>.from(cfg.manualDistancesM);
        nextDist[makePairKey(selectedCap, targetLabel)] =
            parsed.toStringAsFixed(3);
        final nextCaps = cfg.capisaldi.map((c) {
          if (normalizeTriangulationLabel(c.label) !=
              normalizeTriangulationLabel(selectedCap)) {
            return c;
          }
          final tokens = parseAssociatedPointTokens(c.associatedPointsText);
          if (!tokens.any((t) =>
              normalizeTriangulationLabel(t) ==
              normalizeTriangulationLabel(targetLabel))) {
            tokens.add(targetLabel.toUpperCase());
          }
          return c.copyWith(associatedPointsText: tokens.join(' '));
        }).toList();
        for (final c in nextCaps) {
          if (normalizeTriangulationLabel(c.label) ==
              normalizeTriangulationLabel(selectedCap)) {
            _pointsCtrls[c.id]?.text = c.associatedPointsText;
          }
        }
        _updateConfig(
          cfg.copyWith(manualDistancesM: nextDist, capisaldi: nextCaps),
        );
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final cfg = _config;
    final res = solveExternalTriangulation(cfg, widget.projectPoints);
    final allMeasured = extractAllMeasuredDistances(cfg, widget.projectPoints);
    final allSurveyLabels = extractUniqueSurveyLabels(widget.projectPoints);
    final stationNormSet = cfg.capisaldi
        .map((c) => normalizeTriangulationLabel(c.label))
        .where((s) => s.isNotEmpty)
        .toSet();
    final chipLabels = <String>[
      ...allSurveyLabels,
      for (final c in cfg.capisaldi)
        if (!allSurveyLabels.any((s) =>
            normalizeTriangulationLabel(s) ==
            normalizeTriangulationLabel(c.label)))
          c.label.trim().toUpperCase(),
    ];

    final isDark = widget.isDarkTheme;
    final sageBg = isDark ? const Color(0xFF232A21) : const Color(0xFFACB9A6);
    final subBg = isDark ? const Color(0xFF2E372B) : const Color(0xFFE9EEE7);
    final borderCol = isDark ? const Color(0xFF424F3E) : const Color(0xFF8A9B83);

    final solvedCapsCount = res.capisaldi.where((c) => c.isSolved).length;
    final hasAnyIssue = res.missingPointsCount > 0 ||
        res.impossiblePointsCount > 0 ||
        res.missingBaselinePairs.isNotEmpty;

    final solvedTargetPoints = res.points.where((p) => p.isSolved).toList();
    String? customFrom = _customPairFrom;
    String? customTo = _customPairTo;
    if (solvedTargetPoints.length >= 2) {
      if (customFrom == null ||
          !solvedTargetPoints.any((p) => p.label == customFrom)) {
        customFrom = solvedTargetPoints.first.label;
      }
      if (customTo == null ||
          !solvedTargetPoints.any((p) => p.label == customTo) ||
          customTo == customFrom) {
        customTo = solvedTargetPoints
            .firstWhere((p) => p.label != customFrom,
                orElse: () => solvedTargetPoints.last)
            .label;
      }
    }

    double? customPairDistM;
    if (customFrom != null && customTo != null && customFrom != customTo) {
      final p1 = solvedTargetPoints.firstWhere((p) => p.label == customFrom);
      final p2 = solvedTargetPoints.firstWhere((p) => p.label == customTo);
      customPairDistM = math.sqrt(
        math.pow(p2.x! - p1.x!, 2) + math.pow(p2.y! - p1.y!, 2),
      );
    }

    final baseTheme = Theme.of(context);
    return Theme(
      data: baseTheme.copyWith(
        cardTheme: CardThemeData(
          color: sageBg,
          elevation: 2,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(14),
            side: BorderSide(color: borderCol),
          ),
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          // 1. HEADER & RIEPILOGO
          Card(
            margin: EdgeInsets.zero,
            child: Padding(
              padding: const EdgeInsets.all(12),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Row(
                    children: [
                      const Icon(Icons.radar, size: 22, color: Color(0xFFE30613)),
                      const SizedBox(width: 8),
                      const Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              'Triangolazioni (Trilaterazione)',
                              style: TextStyle(
                                fontSize: 15.5,
                                fontWeight: FontWeight.w800,
                              ),
                            ),
                            Text(
                              'Scegli le stazioni (A, B, C...) e verifica le 2+ misure per punto',
                              style: TextStyle(fontSize: 11),
                            ),
                          ],
                        ),
                      ),
                      FilledButton.icon(
                        style: FilledButton.styleFrom(
                          backgroundColor: const Color(0xFFE30613),
                          padding: const EdgeInsets.symmetric(
                            horizontal: 11,
                            vertical: 8,
                          ),
                          minimumSize: Size.zero,
                        ),
                        onPressed:
                            (solvedCapsCount == 0 && res.okPointsCount == 0)
                                ? null
                                : widget.onExportDxf,
                        icon: const Icon(Icons.architecture, size: 16),
                        label: const Text(
                          'DXF',
                          style: TextStyle(
                            fontSize: 12,
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                      ),
                    ],
                  ),
                  if (widget.isClosed) ...[
                    const SizedBox(height: 8),
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 10,
                        vertical: 7,
                      ),
                      decoration: BoxDecoration(
                        color: const Color(0xFFDC2626).withAlpha(24),
                        borderRadius: BorderRadius.circular(10),
                        border: Border.all(
                          color: const Color(0xFFDC2626).withAlpha(120),
                        ),
                      ),
                      child: Row(
                        children: [
                          const Icon(Icons.lock_outline,
                              size: 16, color: Color(0xFFDC2626)),
                          const SizedBox(width: 6),
                          const Expanded(
                            child: Text(
                              'Progetto chiuso. Riaprilo per modificare stazioni e misure.',
                              style: TextStyle(
                                fontSize: 11.5,
                                fontWeight: FontWeight.w700,
                                color: Color(0xFFDC2626),
                              ),
                            ),
                          ),
                          FilledButton(
                            style: FilledButton.styleFrom(
                              backgroundColor: const Color(0xFFDC2626),
                              padding: const EdgeInsets.symmetric(
                                horizontal: 10,
                                vertical: 5,
                              ),
                              minimumSize: Size.zero,
                            ),
                            onPressed: widget.onUnlockProject,
                            child: const Text(
                              'Riapri',
                              style: TextStyle(fontSize: 11.5),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                  const SizedBox(height: 10),
                  Wrap(
                    spacing: 8,
                    runSpacing: 6,
                    children: [
                      _SummaryBadge(
                        label: 'Misure: ${allMeasured.length}',
                        color: const Color(0xFF334155),
                      ),
                      _SummaryBadge(
                        label:
                            'Stazioni $solvedCapsCount/${cfg.capisaldiCount}',
                        color: solvedCapsCount == cfg.capisaldiCount
                            ? const Color(0xFF15803D)
                            : const Color(0xFFB45309),
                      ),
                      _SummaryBadge(
                        label: 'Punti OK ${res.okPointsCount}/${res.points.length}',
                        color: res.okPointsCount > 0 && !hasAnyIssue
                            ? const Color(0xFF15803D)
                            : const Color(0xFF0284C7),
                      ),
                      if (res.missingPointsCount > 0)
                        _SummaryBadge(
                          label: 'Mancanti: ${res.missingPointsCount}',
                          color: const Color(0xFFDC2626),
                        ),
                      if (res.impossiblePointsCount > 0)
                        _SummaryBadge(
                          label: 'Errori: ${res.impossiblePointsCount}',
                          color: const Color(0xFFDC2626),
                        ),
                    ],
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 10),

          // 2. SELEZIONE RAPIDA STAZIONI (A, B, C, D...)
          Card(
            margin: EdgeInsets.zero,
            child: Padding(
              padding: const EdgeInsets.all(12),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Row(
                    children: [
                      const Expanded(
                        child: Text(
                          '1. Seleziona le Stazioni (es. A, B, C, D)',
                          style: TextStyle(
                            fontSize: 14,
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                      ),
                      OutlinedButton.icon(
                        style: OutlinedButton.styleFrom(
                          backgroundColor: subBg,
                          padding: const EdgeInsets.symmetric(
                            horizontal: 8,
                            vertical: 5,
                          ),
                          minimumSize: Size.zero,
                        ),
                        onPressed:
                            widget.isClosed ? null : _autoDetectFromMeasures,
                        icon: const Icon(Icons.auto_fix_high, size: 15),
                        label: const Text(
                          'Auto-rileva',
                          style: TextStyle(
                            fontSize: 11.5,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 4),
                  const Text(
                    'Tocca le etichette che fungono da stazione di rilievo; tutti gli altri punti (es. 100, 200, 300) verranno calcolati automaticamente.',
                    style: TextStyle(fontSize: 11.5, height: 1.3),
                  ),
                  const SizedBox(height: 8),
                  if (chipLabels.isNotEmpty) ...[
                    Wrap(
                      spacing: 6,
                      runSpacing: 6,
                      children: [
                        for (final lbl in chipLabels)
                          Builder(builder: (_) {
                            final isStation = stationNormSet
                                .contains(normalizeTriangulationLabel(lbl));
                            return FilterChip(
                              selected: isStation,
                              checkmarkColor: Colors.white,
                              selectedColor: const Color(0xFFDC2626),
                              backgroundColor: subBg,
                              visualDensity: VisualDensity.compact,
                              label: Text(
                                isStation ? '▲ $lbl (Staz.)' : '● $lbl',
                                style: TextStyle(
                                  fontSize: 12,
                                  fontWeight: FontWeight.w800,
                                  color: isStation ? Colors.white : null,
                                ),
                              ),
                              onSelected: widget.isClosed
                                  ? null
                                  : (_) => _toggleStationChip(lbl),
                            );
                          }),
                      ],
                    ),
                  ] else
                    Container(
                      padding: const EdgeInsets.all(10),
                      decoration: BoxDecoration(
                        color: subBg,
                        borderRadius: BorderRadius.circular(8),
                        border: Border.all(color: borderCol),
                      ),
                      child: const Text(
                        'Nessun punto acquisito ancora nella scheda Acquisizione. Inserisci i punti con "Da punto" (es. A) e "A punto" (es. 100), oppure configura le stazioni manualmente qui sotto.',
                        style: TextStyle(fontSize: 11.5),
                      ),
                    ),
                  if (res.missingBaselinePairs.isNotEmpty) ...[
                    const SizedBox(height: 8),
                    Container(
                      padding: const EdgeInsets.all(8),
                      decoration: BoxDecoration(
                        color: const Color(0xFFF59E0B).withAlpha(32),
                        borderRadius: BorderRadius.circular(8),
                        border: Border.all(
                          color: const Color(0xFFB45309).withAlpha(140),
                        ),
                      ),
                      child: Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          const Icon(
                            Icons.warning_amber_rounded,
                            size: 18,
                            color: Color(0xFFB45309),
                          ),
                          const SizedBox(width: 6),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  'Distanza base mancante per orientare la rete (${res.missingBaselinePairs.join(", ")}).',
                                  style: const TextStyle(
                                    fontSize: 11.5,
                                    fontWeight: FontWeight.w800,
                                  ),
                                ),
                                const SizedBox(height: 2),
                                const Text(
                                  'Per fissare posizione e angoli tra le stazioni misura almeno una base (es. A-B, B-C, C-D) o un lato tra punti (es. 100-200).',
                                  style: TextStyle(fontSize: 11),
                                ),
                              ],
                            ),
                          ),
                          if (!widget.isClosed)
                            TextButton(
                              style: TextButton.styleFrom(
                                padding: const EdgeInsets.symmetric(
                                    horizontal: 6, vertical: 2),
                                minimumSize: Size.zero,
                              ),
                              onPressed: () => _promptAddManualDistance(
                                prefillFrom: cfg.capisaldi.isNotEmpty
                                    ? cfg.capisaldi[0].label
                                    : 'A',
                                prefillTo: cfg.capisaldi.length > 1
                                    ? cfg.capisaldi[1].label
                                    : 'B',
                              ),
                              child: const Text(
                                '+ Base',
                                style: TextStyle(
                                  fontSize: 11.5,
                                  fontWeight: FontWeight.w800,
                                  color: Color(0xFFB45309),
                                ),
                              ),
                            ),
                        ],
                      ),
                    ),
                  ],
                ],
              ),
            ),
          ),
          const SizedBox(height: 10),

          // 3. TUTTE LE DISTANZE MISURATE
          Card(
            margin: EdgeInsets.zero,
            child: Padding(
              padding: const EdgeInsets.all(12),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Row(
                    children: [
                      Expanded(
                        child: Text(
                          '2. Tutte le distanze misurate (${allMeasured.length})',
                          style: const TextStyle(
                            fontSize: 14,
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                      ),
                      if (!widget.isClosed)
                        OutlinedButton.icon(
                          style: OutlinedButton.styleFrom(
                            backgroundColor: subBg,
                            padding: const EdgeInsets.symmetric(
                              horizontal: 8,
                              vertical: 5,
                            ),
                            minimumSize: Size.zero,
                          ),
                          onPressed: () => _promptAddManualDistance(),
                          icon: const Icon(Icons.add, size: 16),
                          label: const Text(
                            'Aggiungi',
                            style: TextStyle(
                              fontSize: 11.5,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                        ),
                    ],
                  ),
                  const SizedBox(height: 6),
                  if (allMeasured.isEmpty)
                    Container(
                      padding: const EdgeInsets.all(12),
                      decoration: BoxDecoration(
                        color: subBg,
                        borderRadius: BorderRadius.circular(8),
                        border: Border.all(color: borderCol),
                      ),
                      child: const Text(
                        'Nessuna distanza valida trovata. Acquisisci le misure in Acquisizione (DA → A) o premi Aggiungi.',
                        style: TextStyle(fontSize: 12),
                        textAlign: TextAlign.center,
                      ),
                    )
                  else
                    Container(
                      decoration: BoxDecoration(
                        color: subBg,
                        borderRadius: BorderRadius.circular(8),
                        border: Border.all(color: borderCol),
                      ),
                      child: Column(
                        children: [
                          for (int i = 0; i < allMeasured.length; i++) ...[
                            if (i > 0) Divider(height: 1, color: borderCol),
                            _buildMeasuredDistanceRow(allMeasured[i]),
                          ],
                        ],
                      ),
                    ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 10),

          // 4. VERIFICA PUNTI (ALMENO 2 MISURE) & COORDINATE
          Card(
            margin: EdgeInsets.zero,
            child: Padding(
              padding: const EdgeInsets.all(12),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Text(
                    '3. Verifica punti (${res.points.length} · min. 2 misure)',
                    style: const TextStyle(
                      fontSize: 14,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                  const SizedBox(height: 8),
                  if (res.points.isEmpty)
                    const Padding(
                      padding: EdgeInsets.symmetric(vertical: 10),
                      child: Text(
                        'Nessun punto obiettivo rilevato. Seleziona le stazioni sopra o inserisci le misure da ciascuna stazione.',
                        textAlign: TextAlign.center,
                        style: TextStyle(fontSize: 12),
                      ),
                    )
                  else
                    for (final pt in res.points) ...[
                      _buildPointVerificationTile(pt, res, subBg, borderCol),
                      const SizedBox(height: 6),
                    ],
                ],
              ),
            ),
          ),
          const SizedBox(height: 10),

          // 5. DISTANZE RICAVATE PER TRILATERAZIONE (100-200, 200-300, ...)
          Card(
            margin: EdgeInsets.zero,
            child: Padding(
              padding: const EdgeInsets.all(12),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  const Text(
                    '4. Distanze ricavate per trilaterazione',
                    style: TextStyle(
                      fontSize: 14,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                  const SizedBox(height: 3),
                  const Text(
                    'Distanze tra i punti obiettivo (es. 100 ↔ 200, 200 ↔ 300) calcolate automaticamente dalle stazioni.',
                    style: TextStyle(fontSize: 11.5),
                  ),
                  const SizedBox(height: 8),
                  if (res.derivedDistances.isEmpty)
                    Container(
                      padding: const EdgeInsets.all(10),
                      decoration: BoxDecoration(
                        color: subBg,
                        borderRadius: BorderRadius.circular(8),
                        border: Border.all(color: borderCol),
                      ),
                      child: const Text(
                        'Risolvi almeno 2 punti obiettivo (con 2 misure da stazioni + distanza base) per ottenere le distanze 100-200, 200-300...',
                        style: TextStyle(fontSize: 11.5),
                      ),
                    )
                  else ...[
                    for (final dd in res.derivedDistances)
                      Container(
                        margin: const EdgeInsets.only(bottom: 6),
                        padding: const EdgeInsets.symmetric(
                          horizontal: 10,
                          vertical: 8,
                        ),
                        decoration: BoxDecoration(
                          color: subBg,
                          borderRadius: BorderRadius.circular(8),
                          border: Border.all(
                            color: dd.isClosingEdge
                                ? borderCol
                                : const Color(0xFF0284C7).withAlpha(140),
                          ),
                        ),
                        child: Row(
                          children: [
                            Icon(
                              dd.isClosingEdge
                                  ? Icons.compare_arrows
                                  : Icons.straighten,
                              size: 18,
                              color: dd.isClosingEdge
                                  ? const Color(0xFF64748B)
                                  : const Color(0xFF0284C7),
                            ),
                            const SizedBox(width: 8),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    '${dd.fromLabel} ↔ ${dd.toLabel}${dd.isClosingEdge ? " (chiusura)" : ""}',
                                    style: const TextStyle(
                                      fontSize: 13,
                                      fontWeight: FontWeight.w800,
                                    ),
                                  ),
                                  if (dd.directMeasuredM != null)
                                    Text(
                                      'Misura diretta: ${dd.directMeasuredM!.toStringAsFixed(3)} m (Δ ${dd.deltaMm! >= 0 ? "+" : ""}${dd.deltaMm!.toStringAsFixed(1)} mm)',
                                      style: const TextStyle(fontSize: 11),
                                    ),
                                ],
                              ),
                            ),
                            Text(
                              '${dd.distanceM.toStringAsFixed(3)} m',
                              style: TextStyle(
                                fontFamily: 'monospace',
                                fontSize: 14,
                                fontWeight: FontWeight.w900,
                                color: dd.isClosingEdge
                                    ? null
                                    : const Color(0xFF0284C7),
                              ),
                            ),
                          ],
                        ),
                      ),
                    if (solvedTargetPoints.length >= 3 &&
                        customFrom != null &&
                        customTo != null) ...[
                      const Divider(height: 16),
                      const Text(
                        'Calcola distanza tra due punti qualsiasi:',
                        style: TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      const SizedBox(height: 6),
                      Row(
                        children: [
                          Expanded(
                            child: DropdownButtonFormField<String>(
                              initialValue: customFrom,
                              isDense: true,
                              decoration: InputDecoration(
                                filled: true,
                                fillColor: subBg,
                                contentPadding: const EdgeInsets.symmetric(
                                    horizontal: 10, vertical: 8),
                                border: const OutlineInputBorder(),
                              ),
                              items: solvedTargetPoints
                                  .map((p) => DropdownMenuItem(
                                        value: p.label,
                                        child: Text('Da ${p.label}'),
                                      ))
                                  .toList(),
                              onChanged: (v) {
                                if (v != null) {
                                  setState(() => _customPairFrom = v);
                                }
                              },
                            ),
                          ),
                          const SizedBox(width: 8),
                          Expanded(
                            child: DropdownButtonFormField<String>(
                              initialValue: customTo,
                              isDense: true,
                              decoration: InputDecoration(
                                filled: true,
                                fillColor: subBg,
                                contentPadding: const EdgeInsets.symmetric(
                                    horizontal: 10, vertical: 8),
                                border: const OutlineInputBorder(),
                              ),
                              items: solvedTargetPoints
                                  .map((p) => DropdownMenuItem(
                                        value: p.label,
                                        child: Text('A ${p.label}'),
                                      ))
                                  .toList(),
                              onChanged: (v) {
                                if (v != null) {
                                  setState(() => _customPairTo = v);
                                }
                              },
                            ),
                          ),
                          const SizedBox(width: 10),
                          Text(
                            customPairDistM != null
                                ? '${customPairDistM.toStringAsFixed(3)} m'
                                : '—',
                            style: const TextStyle(
                              fontFamily: 'monospace',
                              fontSize: 13.5,
                              fontWeight: FontWeight.w900,
                              color: Color(0xFF15803D),
                            ),
                          ),
                        ],
                      ),
                    ],
                  ],
                ],
              ),
            ),
          ),
          const SizedBox(height: 10),

          // 6. ANTEPRIMA DISEGNO & DXF
          Card(
            margin: EdgeInsets.zero,
            child: Padding(
              padding: const EdgeInsets.all(12),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      const Expanded(
                        child: Text(
                          '5. Anteprima disegno CAD',
                          style: TextStyle(
                            fontSize: 14,
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                      ),
                      const Text(
                        'Pizzica per zoom',
                        style: TextStyle(
                          fontSize: 11,
                          fontStyle: FontStyle.italic,
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 8),
                  Container(
                    height: 300,
                    decoration: BoxDecoration(
                      color: isDark ? const Color(0xFF161915) : Colors.white,
                      borderRadius: BorderRadius.circular(10),
                      border: Border.all(color: borderCol),
                    ),
                    clipBehavior: Clip.antiAlias,
                    child: (solvedCapsCount == 0 && res.okPointsCount == 0)
                        ? const Center(
                            child: Padding(
                              padding: EdgeInsets.all(16),
                              child: Text(
                                'Inserisci una distanza base tra stazioni (es. A-B) e almeno 2 misure per punto per vedere il disegno.',
                                textAlign: TextAlign.center,
                                style: TextStyle(fontSize: 12.5),
                              ),
                            ),
                          )
                        : InteractiveViewer(
                            minScale: 0.6,
                            maxScale: 7.0,
                            child: CustomPaint(
                              size: Size.infinite,
                              painter: _TriangulationPlotPainter(
                                result: res,
                                isDark: isDark,
                              ),
                            ),
                          ),
                  ),
                  const SizedBox(height: 8),
                  const Wrap(
                    spacing: 12,
                    runSpacing: 4,
                    children: [
                      _LegendItem(color: Color(0xFFDC2626), text: 'Stazioni (▲)'),
                      _LegendItem(color: Color(0xFF0284C7), text: 'Punti (●)'),
                      _LegendItem(
                          color: Color(0xFF0EA5E9), text: 'Contorno ricavato'),
                      _LegendItem(
                          color: Color(0xFF64748B), text: 'Raggi misura'),
                    ],
                  ),
                  const SizedBox(height: 10),
                  FilledButton.icon(
                    style: FilledButton.styleFrom(
                      backgroundColor: const Color(0xFFE30613),
                      padding: const EdgeInsets.symmetric(vertical: 12),
                    ),
                    onPressed: (solvedCapsCount == 0 && res.okPointsCount == 0)
                        ? null
                        : widget.onExportDxf,
                    icon: const Icon(Icons.architecture),
                    label: const Text(
                      'Scarica DXF AutoCAD della triangolazione',
                      style: TextStyle(fontWeight: FontWeight.w800),
                    ),
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 10),

          // 7. CONFIGURAZIONE AVANZATA STAZIONI E BASI (TABELLA / COORDINATE)
          Card(
            margin: EdgeInsets.zero,
            child: Padding(
              padding: const EdgeInsets.all(12),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  InkWell(
                    borderRadius: BorderRadius.circular(8),
                    onTap: () => setState(() =>
                        _showAdvancedStationTable = !_showAdvancedStationTable),
                    child: Padding(
                      padding: const EdgeInsets.symmetric(vertical: 4),
                      child: Row(
                        children: [
                          const Icon(Icons.tune, size: 18),
                          const SizedBox(width: 8),
                          const Expanded(
                            child: Text(
                              'Configurazione avanzata stazioni, basi e coordinate',
                              style: TextStyle(
                                fontSize: 13.5,
                                fontWeight: FontWeight.w800,
                              ),
                            ),
                          ),
                          Icon(
                            _showAdvancedStationTable
                                ? Icons.expand_less
                                : Icons.expand_more,
                          ),
                        ],
                      ),
                    ),
                  ),
                  if (_showAdvancedStationTable) ...[
                    const SizedBox(height: 8),
                    Wrap(
                      spacing: 6,
                      runSpacing: 6,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: [
                        const Text(
                          'Numero stazioni:',
                          style: TextStyle(
                            fontSize: 12,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                        for (final n in const [2, 3, 4, 5])
                          ChoiceChip(
                            label: Text(
                              '$n',
                              style: const TextStyle(
                                fontSize: 12,
                                fontWeight: FontWeight.w800,
                              ),
                            ),
                            visualDensity: VisualDensity.compact,
                            selected: cfg.capisaldiCount == n,
                            onSelected:
                                widget.isClosed ? null : (_) => _setCount(n),
                          ),
                      ],
                    ),
                    const SizedBox(height: 10),
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 8,
                        vertical: 6,
                      ),
                      decoration: BoxDecoration(
                        color: isDark
                            ? const Color(0xFF1A2018)
                            : const Color(0xFF3A4438),
                        borderRadius: const BorderRadius.vertical(
                          top: Radius.circular(8),
                        ),
                      ),
                      child: const Row(
                        children: [
                          SizedBox(
                            width: 96,
                            child: Text(
                              'Stazione',
                              style: TextStyle(
                                color: Colors.white,
                                fontSize: 12,
                                fontWeight: FontWeight.w800,
                              ),
                            ),
                          ),
                          SizedBox(width: 8),
                          Expanded(
                            child: Text(
                              'Punti associati (es. 100 200)',
                              style: TextStyle(
                                color: Colors.white,
                                fontSize: 12,
                                fontWeight: FontWeight.w800,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                    Container(
                      decoration: BoxDecoration(
                        color: subBg,
                        border: Border.all(color: borderCol),
                        borderRadius: const BorderRadius.vertical(
                          bottom: Radius.circular(8),
                        ),
                      ),
                      child: Column(
                        children: [
                          for (int i = 0; i < cfg.capisaldi.length; i++) ...[
                            if (i > 0) Divider(height: 1, color: borderCol),
                            _buildCaposaldoRow(
                              i,
                              cfg.capisaldi[i],
                              res.capisaldi[i],
                              borderCol,
                            ),
                          ],
                        ],
                      ),
                    ),
                    const SizedBox(height: 10),
                    const Text(
                      'Distanze tra stazioni (basi)',
                      style: TextStyle(
                        fontSize: 13,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                    const SizedBox(height: 6),
                    for (int i = 0; i < cfg.capisaldi.length; i++)
                      for (int j = i + 1; j < cfg.capisaldi.length; j++)
                        _buildBaselineRow(
                          cfg.capisaldi[i],
                          cfg.capisaldi[j],
                          res,
                          subBg,
                          borderCol,
                        ),
                  ],
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildMeasuredDistanceRow(MeasuredDistanceRecord rec) {
    final badgeColor = (rec.fromIsStation && rec.toIsStation)
        ? const Color(0xFFDC2626)
        : ((rec.fromIsStation || rec.toIsStation)
            ? const Color(0xFF15803D)
            : const Color(0xFF0284C7));

    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
      child: Row(
        children: [
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
            decoration: BoxDecoration(
              color: badgeColor.withAlpha(26),
              borderRadius: BorderRadius.circular(5),
              border: Border.all(color: badgeColor.withAlpha(110)),
            ),
            child: Text(
              rec.code,
              style: TextStyle(
                fontFamily: 'monospace',
                fontSize: 11,
                fontWeight: FontWeight.w800,
                color: badgeColor,
              ),
            ),
          ),
          const SizedBox(width: 8),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  '${rec.fromLabel}  →  ${rec.toLabel}',
                  style: const TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.w800,
                  ),
                ),
                Text(
                  '${rec.categoryLabel}${rec.notes.isNotEmpty ? " · ${rec.notes}" : ""}',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(fontSize: 10.5),
                ),
              ],
            ),
          ),
          Text(
            '${rec.distanceM.toStringAsFixed(3)} m',
            style: const TextStyle(
              fontFamily: 'monospace',
              fontSize: 13,
              fontWeight: FontWeight.w900,
              color: Color(0xFFEA580C),
            ),
          ),
          if (rec.isManual && !widget.isClosed)
            IconButton(
              visualDensity: VisualDensity.compact,
              tooltip: 'Rimuovi misura manuale',
              icon: const Icon(Icons.close, size: 16),
              onPressed: () =>
                  _setManualDistance(rec.fromLabel, rec.toLabel, ''),
            ),
        ],
      ),
    );
  }

  Widget _buildCaposaldoRow(
    int idx,
    ExternalCaposaldo cap,
    SolvedCaposaldo solved,
    Color borderCol,
  ) {
    final lCtrl = _labelCtrls[cap.id];
    final pCtrl = _pointsCtrls[cap.id];
    final coordLabel = solved.isSolved
        ? '(${solved.x!.toStringAsFixed(2)}, ${solved.y!.toStringAsFixed(2)})'
        : 'coord. n/d';

    return Padding(
      padding: const EdgeInsets.all(8),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.center,
            children: [
              SizedBox(
                width: 96,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    TextField(
                      key: ValueKey('cap_lbl_${cap.id}'),
                      controller: lCtrl,
                      enabled: !widget.isClosed,
                      textCapitalization: TextCapitalization.characters,
                      style: const TextStyle(
                        fontSize: 13.5,
                        fontWeight: FontWeight.w800,
                      ),
                      decoration: const InputDecoration(
                        isDense: true,
                        contentPadding: EdgeInsets.symmetric(
                          horizontal: 8,
                          vertical: 8,
                        ),
                        border: OutlineInputBorder(),
                      ),
                      onChanged: (v) {
                        _updateCaposaldo(idx, cap.copyWith(label: v.trim()));
                      },
                    ),
                    const SizedBox(height: 3),
                    Text(
                      coordLabel,
                      style: TextStyle(
                        fontFamily: 'monospace',
                        fontSize: 10,
                        fontWeight: FontWeight.w700,
                        color: solved.isSolved
                            ? const Color(0xFF15803D)
                            : const Color(0xFFDC2626),
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: TextField(
                  key: ValueKey('cap_pts_${cap.id}'),
                  controller: pCtrl,
                  enabled: !widget.isClosed,
                  textCapitalization: TextCapitalization.characters,
                  style: const TextStyle(
                    fontFamily: 'monospace',
                    fontSize: 13.5,
                    fontWeight: FontWeight.w700,
                  ),
                  decoration: const InputDecoration(
                    hintText: 'es. 100 200',
                    isDense: true,
                    contentPadding: EdgeInsets.symmetric(
                      horizontal: 10,
                      vertical: 10,
                    ),
                    border: OutlineInputBorder(),
                  ),
                  onChanged: (v) {
                    _updateCaposaldo(
                      idx,
                      cap.copyWith(associatedPointsText: v),
                    );
                  },
                ),
              ),
              const SizedBox(width: 2),
              if (idx >= 2)
                IconButton(
                  visualDensity: VisualDensity.compact,
                  tooltip: 'Ribalta lato stazione ${cap.label}',
                  onPressed: widget.isClosed
                      ? null
                      : () => _updateCaposaldo(
                            idx,
                            cap.copyWith(sideSign: -cap.sideSign),
                          ),
                  icon: const Icon(Icons.swap_horiz, size: 19),
                ),
              IconButton(
                visualDensity: VisualDensity.compact,
                tooltip: 'Coordinate manuali ${cap.label}',
                onPressed: widget.isClosed
                    ? null
                    : () => _editManualCapCoords(idx, solved),
                icon: Icon(
                  Icons.tune,
                  size: 18,
                  color: solved.isManual ? const Color(0xFFE30613) : null,
                ),
              ),
            ],
          ),
          if (!solved.isSolved)
            Padding(
              padding: const EdgeInsets.only(top: 4),
              child: Text(
                '⚠ ${solved.statusNote}',
                style: const TextStyle(
                  fontSize: 11,
                  fontWeight: FontWeight.w700,
                  color: Color(0xFFB45309),
                ),
              ),
            ),
        ],
      ),
    );
  }

  Widget _buildBaselineRow(
    ExternalCaposaldo a,
    ExternalCaposaldo b,
    ExternalTriangulationResult res,
    Color subBg,
    Color borderCol,
  ) {
    final pairKey = makePairKey(a.label, b.label);
    final ctrl = _baseDistCtrls[pairKey];
    final link = res.baselineLinks.cast<TriangulationLink?>().firstWhere(
          (l) =>
              l != null &&
              makePairKey(l.caposaldoLabel, l.targetLabel) == pairKey,
          orElse: () => null,
        );
    final isPrimary =
        pairKey == makePairKey(_config.capisaldi[0].label, _config.capisaldi[1].label);

    return Padding(
      padding: const EdgeInsets.only(bottom: 6),
      child: Row(
        children: [
          SizedBox(
            width: 82,
            child: Row(
              children: [
                Text(
                  '${a.label} - ${b.label}',
                  style: const TextStyle(
                    fontFamily: 'monospace',
                    fontSize: 12.5,
                    fontWeight: FontWeight.w800,
                  ),
                ),
                if (isPrimary) ...[
                  const SizedBox(width: 4),
                  const Text(
                    '*',
                    style: TextStyle(
                      color: Color(0xFFE30613),
                      fontWeight: FontWeight.w900,
                    ),
                  ),
                ],
              ],
            ),
          ),
          Expanded(
            child: TextField(
              key: ValueKey('cap_base_$pairKey'),
              controller: ctrl,
              enabled: !widget.isClosed,
              keyboardType: const TextInputType.numberWithOptions(decimal: true),
              style: const TextStyle(
                fontFamily: 'monospace',
                fontSize: 12.5,
                fontWeight: FontWeight.w700,
              ),
              decoration: InputDecoration(
                isDense: true,
                filled: true,
                fillColor: subBg,
                hintText: link != null && !link.isManual
                    ? 'Da misure: ${link.distanceM.toStringAsFixed(3)} m'
                    : 'Distanza in metri',
                contentPadding: const EdgeInsets.symmetric(
                  horizontal: 10,
                  vertical: 8,
                ),
                border: OutlineInputBorder(
                  borderSide: BorderSide(color: borderCol),
                ),
              ),
              onChanged: (v) => _setManualDistance(a.label, b.label, v),
            ),
          ),
          const SizedBox(width: 6),
          Icon(
            link != null ? Icons.check_circle : Icons.error_outline,
            size: 18,
            color: link != null
                ? const Color(0xFF15803D)
                : (isPrimary ? const Color(0xFFDC2626) : const Color(0xFF94A3B8)),
          ),
        ],
      ),
    );
  }

  Widget _buildPointVerificationTile(
    TriangulatedPointResult pt,
    ExternalTriangulationResult res,
    Color subBg,
    Color borderCol,
  ) {
    final Color statusColor;
    final IconData statusIcon;
    switch (pt.status) {
      case TriangulatedPointStatus.ok:
      case TriangulatedPointStatus.okRedundant:
        statusColor = const Color(0xFF15803D);
        statusIcon = Icons.check_circle;
      case TriangulatedPointStatus.needsSecondCaposaldo:
      case TriangulatedPointStatus.missingMeasures:
      case TriangulatedPointStatus.unsolvedCaposaldo:
        statusColor = const Color(0xFFB45309);
        statusIcon = Icons.warning_amber_rounded;
      case TriangulatedPointStatus.impossibleTriangle:
        statusColor = const Color(0xFFDC2626);
        statusIcon = Icons.cancel;
    }

    final linksSummary = pt.links.isEmpty
        ? 'nessuna distanza trovata'
        : pt.links
            .map((l) => '${l.caposaldoLabel}: ${l.distanceM.toStringAsFixed(3)} m')
            .join(' · ');

    return Container(
      padding: const EdgeInsets.all(10),
      decoration: BoxDecoration(
        color: subBg,
        borderRadius: BorderRadius.circular(10),
        border: Border.all(
          color: pt.isSolved ? borderCol : statusColor.withAlpha(150),
          width: pt.isSolved ? 1.0 : 1.4,
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Icon(statusIcon, size: 18, color: statusColor),
              const SizedBox(width: 6),
              Text(
                'Punto ${pt.label}',
                style: const TextStyle(
                  fontSize: 13.5,
                  fontWeight: FontWeight.w800,
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  pt.statusMessage,
                  style: TextStyle(
                    fontSize: 11.5,
                    fontWeight: FontWeight.w700,
                    color: statusColor,
                  ),
                ),
              ),
              if (pt.links.length == 2 && pt.isSolved)
                IconButton(
                  visualDensity: VisualDensity.compact,
                  tooltip: 'Ribalta lato rispetto alla base',
                  onPressed: widget.isClosed
                      ? null
                      : () => _flipPointSide(pt.label),
                  icon: const Icon(Icons.swap_vert, size: 19),
                ),
              if (res.capisaldi.length > pt.links.length && !widget.isClosed)
                TextButton.icon(
                  style: TextButton.styleFrom(
                    padding: const EdgeInsets.symmetric(horizontal: 6),
                    minimumSize: Size.zero,
                  ),
                  onPressed: () => _promptMissingPointDistance(
                    pt.label,
                    res.capisaldi,
                    pt.links,
                  ),
                  icon: const Icon(Icons.add_circle_outline, size: 15),
                  label: const Text(
                    'Misura',
                    style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.w800),
                  ),
                ),
            ],
          ),
          const SizedBox(height: 4),
          Text(
            'Misure stazioni (${pt.links.length}/2 min): $linksSummary',
            style: const TextStyle(fontSize: 11.5),
          ),
          if (pt.missingFromCapisaldi.isNotEmpty)
            Padding(
              padding: const EdgeInsets.only(top: 2),
              child: Text(
                'Associato ma senza distanza numerica da: ${pt.missingFromCapisaldi.join(", ")}',
                style: const TextStyle(
                  fontSize: 11,
                  color: Color(0xFFDC2626),
                  fontWeight: FontWeight.w700,
                ),
              ),
            ),
          if (pt.angleWarning != null)
            Padding(
              padding: const EdgeInsets.only(top: 4),
              child: Container(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                decoration: BoxDecoration(
                  color: const Color(0xFFF59E0B).withAlpha(32),
                  borderRadius: BorderRadius.circular(6),
                  border: Border.all(
                    color: const Color(0xFFB45309).withAlpha(150),
                  ),
                ),
                child: Row(
                  children: [
                    const Icon(
                      Icons.warning_amber_rounded,
                      size: 15,
                      color: Color(0xFFB45309),
                    ),
                    const SizedBox(width: 5),
                    Expanded(
                      child: Text(
                        pt.angleWarning!,
                        style: const TextStyle(
                          fontSize: 11,
                          fontWeight: FontWeight.w700,
                          color: Color(0xFF92400E),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          if (pt.isSolved) ...[
            const SizedBox(height: 5),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 5),
              decoration: BoxDecoration(
                color: statusColor.withAlpha(20),
                borderRadius: BorderRadius.circular(6),
              ),
              child: Text(
                'X = ${pt.x!.toStringAsFixed(3)} m    Y = ${pt.y!.toStringAsFixed(3)} m',
                style: const TextStyle(
                  fontFamily: 'monospace',
                  fontSize: 12.5,
                  fontWeight: FontWeight.w800,
                ),
              ),
            ),
          ],
        ],
      ),
    );
  }
}

class _SummaryBadge extends StatelessWidget {
  final String label;
  final Color color;

  const _SummaryBadge({required this.label, required this.color});

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 5),
      decoration: BoxDecoration(
        color: color.withAlpha(24),
        borderRadius: BorderRadius.circular(8),
        border: Border.all(color: color.withAlpha(110)),
      ),
      child: Text(
        label,
        style: TextStyle(
          fontSize: 11.5,
          fontWeight: FontWeight.w800,
          color: color,
        ),
      ),
    );
  }
}

class _LegendItem extends StatelessWidget {
  final Color color;
  final String text;

  const _LegendItem({required this.color, required this.text});

  @override
  Widget build(BuildContext context) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Container(
          width: 10,
          height: 10,
          decoration: BoxDecoration(color: color, shape: BoxShape.circle),
        ),
        const SizedBox(width: 4),
        Text(text, style: const TextStyle(fontSize: 11, fontWeight: FontWeight.w600)),
      ],
    );
  }
}

class _TriangulationPlotPainter extends CustomPainter {
  final ExternalTriangulationResult result;
  final bool isDark;

  const _TriangulationPlotPainter({
    required this.result,
    required this.isDark,
  });

  @override
  void paint(Canvas canvas, Size size) {
    final pts = <Point2D>[];
    for (final c in result.capisaldi) {
      if (c.isSolved) pts.add(Point2D(c.x!, c.y!));
    }
    for (final p in result.points) {
      if (p.isSolved) pts.add(Point2D(p.x!, p.y!));
    }
    if (pts.isEmpty) return;

    double minX = double.infinity, maxX = double.negativeInfinity;
    double minY = double.infinity, maxY = double.negativeInfinity;
    for (final p in pts) {
      if (p.x < minX) minX = p.x;
      if (p.x > maxX) maxX = p.x;
      if (p.y < minY) minY = p.y;
      if (p.y > maxY) maxY = p.y;
    }
    final spanX = math.max(1.0, maxX - minX);
    final spanY = math.max(1.0, maxY - minY);
    const pad = 38.0;
    final availW = math.max(20.0, size.width - pad * 2);
    final availH = math.max(20.0, size.height - pad * 2);
    final scale = math.min(availW / spanX, availH / spanY);
    final cx = (minX + maxX) / 2.0;
    final cy = (minY + maxY) / 2.0;

    Offset toPx(double x, double y) => Offset(
          size.width / 2.0 + (x - cx) * scale,
          size.height / 2.0 - (y - cy) * scale,
        );

    // Metric grid
    final gridStepM = math.max(spanX, spanY) > 25
        ? 5.0
        : (math.max(spanX, spanY) > 10 ? 2.0 : 1.0);
    final gridPaint = Paint()
      ..color = isDark
          ? Colors.white.withAlpha(20)
          : const Color(0xFF94A3B8).withAlpha(55)
      ..strokeWidth = 0.8;
    final gxStart = ((minX - spanX) / gridStepM).floor() * gridStepM;
    final gxEnd = ((maxX + spanX) / gridStepM).ceil() * gridStepM;
    for (double gx = gxStart; gx <= gxEnd; gx += gridStepM) {
      final p = toPx(gx, 0);
      if (p.dx >= 0 && p.dx <= size.width) {
        canvas.drawLine(Offset(p.dx, 0), Offset(p.dx, size.height), gridPaint);
      }
    }
    final gyStart = ((minY - spanY) / gridStepM).floor() * gridStepM;
    final gyEnd = ((maxY + spanY) / gridStepM).ceil() * gridStepM;
    for (double gy = gyStart; gy <= gyEnd; gy += gridStepM) {
      final p = toPx(0, gy);
      if (p.dy >= 0 && p.dy <= size.height) {
        canvas.drawLine(Offset(0, p.dy), Offset(size.width, p.dy), gridPaint);
      }
    }

    final capMap = <String, SolvedCaposaldo>{
      for (final c in result.capisaldi) normalizeTriangulationLabel(c.label): c,
    };
    final targetMap = <String, TriangulatedPointResult>{
      for (final p in result.points)
        if (p.isSolved) normalizeTriangulationLabel(p.label): p,
    };

    void paintLabel(String text, Offset pos, Color color, {bool bold = true}) {
      final tp = TextPainter(
        text: TextSpan(
          text: text,
          style: TextStyle(
            color: color,
            fontSize: 10.5,
            fontWeight: bold ? FontWeight.w800 : FontWeight.w600,
          ),
        ),
        textDirection: TextDirection.ltr,
      )..layout();
      final bgRect = Rect.fromCenter(
        center: pos,
        width: tp.width + 6,
        height: tp.height + 2,
      );
      canvas.drawRRect(
        RRect.fromRectAndRadius(bgRect, const Radius.circular(3)),
        Paint()
          ..color = (isDark ? const Color(0xFF161915) : Colors.white)
              .withAlpha(225),
      );
      tp.paint(canvas, Offset(pos.dx - tp.width / 2, pos.dy - tp.height / 2));
    }

    // Measurement rays (dashed look via thin subtle segments)
    final rayPaint = Paint()
      ..color = const Color(0xFF64748B).withAlpha(140)
      ..strokeWidth = 1.1;
    for (final p in result.points) {
      if (!p.isSolved) continue;
      final pp = toPx(p.x!, p.y!);
      for (final lk in p.links) {
        final c = capMap[normalizeTriangulationLabel(lk.caposaldoLabel)];
        if (c == null || !c.isSolved) continue;
        final cp = toPx(c.x!, c.y!);
        canvas.drawLine(cp, pp, rayPaint);
      }
    }

    // Baseline segments between stations
    final basePaint = Paint()
      ..color = const Color(0xFFDC2626).withAlpha(175)
      ..strokeWidth = 1.8;
    for (final bl in result.baselineLinks) {
      final c1 = capMap[normalizeTriangulationLabel(bl.caposaldoLabel)];
      final c2 = capMap[normalizeTriangulationLabel(bl.targetLabel)];
      if (c1 == null || c2 == null || !c1.isSolved || !c2.isSolved) continue;
      final p1 = toPx(c1.x!, c1.y!);
      final p2 = toPx(c2.x!, c2.y!);
      canvas.drawLine(p1, p2, basePaint);
      paintLabel(
        '${bl.distanceM.toStringAsFixed(2)}m',
        Offset((p1.dx + p2.dx) / 2, (p1.dy + p2.dy) / 2 - 9),
        const Color(0xFFB91C1C),
        bold: false,
      );
    }

    // Derived contour segments between target points (100-200, 200-300, ...)
    final contourPaint = Paint()
      ..color = const Color(0xFF0EA5E9)
      ..strokeWidth = 3.0
      ..strokeCap = StrokeCap.round;
    for (final dd in result.derivedDistances) {
      if (dd.isClosingEdge) continue;
      final t1 = targetMap[normalizeTriangulationLabel(dd.fromLabel)];
      final t2 = targetMap[normalizeTriangulationLabel(dd.toLabel)];
      if (t1 == null || t2 == null || !t1.isSolved || !t2.isSolved) continue;
      final p1 = toPx(t1.x!, t1.y!);
      final p2 = toPx(t2.x!, t2.y!);
      canvas.drawLine(p1, p2, contourPaint);
      paintLabel(
        '${dd.distanceM.toStringAsFixed(3)}m',
        Offset((p1.dx + p2.dx) / 2, (p1.dy + p2.dy) / 2 - 11),
        isDark ? const Color(0xFF38BDF8) : const Color(0xFF0369A1),
      );
    }

    // Target points
    for (final p in result.points) {
      if (!p.isSolved) continue;
      final pp = toPx(p.x!, p.y!);
      canvas.drawCircle(pp, 6.2, Paint()..color = const Color(0xFF0284C7));
      canvas.drawCircle(
        pp,
        6.2,
        Paint()
          ..color = Colors.white
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1.6,
      );
      paintLabel(
        p.label,
        Offset(pp.dx, pp.dy + 13),
        isDark ? const Color(0xFF38BDF8) : const Color(0xFF0369A1),
      );
    }

    // Station triangles
    for (final c in result.capisaldi) {
      if (!c.isSolved) continue;
      final cp = toPx(c.x!, c.y!);
      const r = 8.5;
      final tri = Path()
        ..moveTo(cp.dx, cp.dy - r)
        ..lineTo(cp.dx - r * 0.866, cp.dy + r * 0.5)
        ..lineTo(cp.dx + r * 0.866, cp.dy + r * 0.5)
        ..close();
      canvas.drawPath(tri, Paint()..color = const Color(0xFFDC2626));
      canvas.drawPath(
        tri,
        Paint()
          ..color = Colors.white
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1.5,
      );
      paintLabel(
        c.label,
        Offset(cp.dx, cp.dy - 16),
        const Color(0xFFDC2626),
      );
    }
  }

  @override
  bool shouldRepaint(covariant _TriangulationPlotPainter oldDelegate) =>
      oldDelegate.result != result || oldDelegate.isDark != isDark;
}
