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

  ExternalTriangulationConfig get _config {
    final raw = widget.activeProject.externalTriangulation ??
        ExternalTriangulationConfig.defaults(count: 2);
    return raw.withCount(raw.capisaldiCount);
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
      if (forceAll || (pc.text != c.associatedPointsText && !pc.selection.isValid)) {
        pc.text = c.associatedPointsText;
      }
    }

    final activePairs = <String>{};
    for (int i = 0; i < cfg.capisaldi.length; i++) {
      for (int j = i + 1; j < cfg.capisaldi.length; j++) {
        activePairs.add(makePairKey(cfg.capisaldi[i].label, cfg.capisaldi[j].label));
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

  void _autoDetectFromMeasures() {
    if (widget.isClosed) return;
    final next = detectTriangulationFromSurveyPoints(_config, widget.projectPoints);
    for (final c in next.capisaldi) {
      _pointsCtrls[c.id]?.text = c.associatedPointsText;
    }
    _updateConfig(next);
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(
        content: Text('Associazione capisaldi/punti aggiornata dalle misure.'),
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
      final oldCollision = cfg.capisaldi
          .asMap()
          .entries
          .any((e) => e.key != index && normalizeTriangulationLabel(e.value.label) == oldNorm);
      final newCollision = cfg.capisaldi
          .asMap()
          .entries
          .any((e) => e.key != index && normalizeTriangulationLabel(e.value.label) == newNorm);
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
        title: Text('Coordinate caposaldo ${cap.label}'),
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
                  labelText: 'Da caposaldo',
                  isDense: true,
                  border: OutlineInputBorder(),
                ),
                items: availableCaps
                    .map((c) => DropdownMenuItem(
                          value: c.label,
                          child: Text('Caposaldo ${c.label}'),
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
        // Also ensure target is listed under selectedCap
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
    final isDark = widget.isDarkTheme;
    final sageBg = isDark ? const Color(0xFF232A21) : const Color(0xFFACB9A6);
    final subBg = isDark ? const Color(0xFF2E372B) : const Color(0xFFE9EEE7);
    final borderCol = isDark ? const Color(0xFF424F3E) : const Color(0xFF8A9B83);

    final solvedCapsCount = res.capisaldi.where((c) => c.isSolved).length;
    final hasAnyIssue = res.missingPointsCount > 0 ||
        res.impossiblePointsCount > 0 ||
        res.missingBaselinePairs.isNotEmpty;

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
          // 1. HEADER & VERIFICA RAPIDA
          Card(
            margin: EdgeInsets.zero,
            child: Padding(
              padding: const EdgeInsets.all(12),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Row(
                    children: [
                      const Icon(Icons.radar, size: 20, color: Color(0xFFE30613)),
                      const SizedBox(width: 8),
                      const Expanded(
                        child: Text(
                          'Capisaldi e triangolazione',
                          style: TextStyle(
                            fontSize: 15,
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                      ),
                      FilledButton.icon(
                        style: FilledButton.styleFrom(
                          backgroundColor: const Color(0xFFE30613),
                          padding: const EdgeInsets.symmetric(
                            horizontal: 10,
                            vertical: 7,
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
                              'Progetto chiuso. Riaprilo per modificare capisaldi e misure.',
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
                    spacing: 6,
                    runSpacing: 6,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    children: [
                      const Text(
                        'Capisaldi:',
                        style: TextStyle(
                          fontSize: 12.5,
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
                          onSelected: widget.isClosed ? null : (_) => _setCount(n),
                        ),
                    ],
                  ),
                  const SizedBox(height: 8),
                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: [
                      OutlinedButton.icon(
                        style: OutlinedButton.styleFrom(
                          backgroundColor: subBg,
                          padding: const EdgeInsets.symmetric(
                            horizontal: 10,
                            vertical: 7,
                          ),
                          minimumSize: Size.zero,
                        ),
                        onPressed:
                            widget.isClosed ? null : _autoDetectFromMeasures,
                        icon: const Icon(Icons.auto_fix_high, size: 16),
                        label: const Text(
                          'Rileva dalle misure',
                          style: TextStyle(
                            fontSize: 12,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ),
                      _SummaryBadge(
                        label: 'Capisaldi $solvedCapsCount/${cfg.capisaldiCount}',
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
                  if (res.missingBaselinePairs.isNotEmpty) ...[
                    const SizedBox(height: 8),
                    Container(
                      padding: const EdgeInsets.all(8),
                      decoration: BoxDecoration(
                        color: const Color(0xFFF59E0B).withAlpha(32),
                        borderRadius: BorderRadius.circular(8),
                        border: Border.all(
                          color: const Color(0xFFB45309).withAlpha(130),
                        ),
                      ),
                      child: Row(
                        children: [
                          const Icon(
                            Icons.warning_amber_rounded,
                            size: 18,
                            color: Color(0xFFB45309),
                          ),
                          const SizedBox(width: 6),
                          Expanded(
                            child: Text(
                              'Verifica basi: mancano misure per ${res.missingBaselinePairs.join(", ")}. Inseriscile nella sezione "Distanze tra capisaldi" o in Acquisizione.',
                              style: const TextStyle(
                                fontSize: 11.5,
                                fontWeight: FontWeight.w700,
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

          // 2. TABELLA 2 COLONNE: CAPISALDO | PUNTI ASSOCIATI
          Card(
            margin: EdgeInsets.zero,
            child: Padding(
              padding: const EdgeInsets.all(12),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  const Text(
                    'Tabella capisaldi e punti associati',
                    style: TextStyle(fontSize: 14, fontWeight: FontWeight.w800),
                  ),
                  const SizedBox(height: 3),
                  const Text(
                    'Scrivi nella colonna di destra i punti misurati da ciascun caposaldo separati da spazio (es. "1 4"). Ogni punto richiede almeno 2 capisaldi.',
                    style: TextStyle(fontSize: 11.5, height: 1.3),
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
                            'Caposaldo',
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
                            'Punti associati (es. 1 4)',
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
                ],
              ),
            ),
          ),
          const SizedBox(height: 10),

          // 3. DISTANZE TRA CAPISALDI (BASI)
          Card(
            margin: EdgeInsets.zero,
            child: Padding(
              padding: const EdgeInsets.all(12),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  const Text(
                    'Distanze tra capisaldi (basi)',
                    style: TextStyle(fontSize: 14, fontWeight: FontWeight.w800),
                  ),
                  const SizedBox(height: 3),
                  const Text(
                    'Lette automaticamente dalle misure se DA/A corrispondono ai capisaldi; puoi inserirle o correggerle anche qui.',
                    style: TextStyle(fontSize: 11.5),
                  ),
                  const SizedBox(height: 8),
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
              ),
            ),
          ),
          const SizedBox(height: 10),

          // 4. ANTEPRIMA GRAFICA RETE DI TRIANGOLAZIONE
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
                      const Text(
                        'Schema punti triangolati',
                        style: TextStyle(
                          fontSize: 14,
                          fontWeight: FontWeight.w800,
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
                    height: 270,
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
                                'Inserisci la distanza base A-B e almeno 2 misure per punto per vedere la pianta.',
                                textAlign: TextAlign.center,
                                style: TextStyle(fontSize: 12.5),
                              ),
                            ),
                          )
                        : InteractiveViewer(
                            minScale: 0.7,
                            maxScale: 6.0,
                            child: CustomPaint(
                              size: Size.infinite,
                              painter: _TriangulationPlotPainter(
                                result: res,
                                isDark: isDark,
                              ),
                            ),
                          ),
                  ),
                  const SizedBox(height: 6),
                  const Wrap(
                    spacing: 12,
                    runSpacing: 4,
                    children: [
                      _LegendItem(color: Color(0xFFDC2626), text: 'Capisaldi (▲)'),
                      _LegendItem(color: Color(0xFF0284C7), text: 'Punti OK (●)'),
                      _LegendItem(color: Color(0xFF64748B), text: 'Raggi misura'),
                    ],
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 10),

          // 5. VERIFICA E COORDINATE CALCOLATE
          Card(
            margin: EdgeInsets.zero,
            child: Padding(
              padding: const EdgeInsets.all(12),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Text(
                    'Verifica e coordinate punti (${res.points.length})',
                    style: const TextStyle(
                      fontSize: 14,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                  const SizedBox(height: 8),
                  if (res.points.isEmpty)
                    const Padding(
                      padding: EdgeInsets.symmetric(vertical: 14),
                      child: Text(
                        'Nessun punto associato ancora. Compila la colonna "Punti associati" oppure premi "Rileva dalle misure".',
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
                    hintText: 'es. 1 4 7',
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
                  tooltip: 'Ribalta lato caposaldo ${cap.label}',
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
              if (!pt.isSolved &&
                  res.capisaldi.length > pt.links.length &&
                  !widget.isClosed)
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
            'Misure: $linksSummary',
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
    const pad = 34.0;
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
              .withAlpha(220),
      );
      tp.paint(canvas, Offset(pos.dx - tp.width / 2, pos.dy - tp.height / 2));
    }

    // Measurement rays
    final rayPaint = Paint()
      ..color = const Color(0xFF64748B).withAlpha(155)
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

    // Baseline segments between capisaldi
    final basePaint = Paint()
      ..color = const Color(0xFFDC2626).withAlpha(190)
      ..strokeWidth = 2.0;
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

    // Target points
    for (final p in result.points) {
      if (!p.isSolved) continue;
      final pp = toPx(p.x!, p.y!);
      canvas.drawCircle(pp, 6, Paint()..color = const Color(0xFF0284C7));
      canvas.drawCircle(
        pp,
        6,
        Paint()
          ..color = Colors.white
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1.5,
      );
      paintLabel(
        p.label,
        Offset(pp.dx, pp.dy + 13),
        isDark ? const Color(0xFF38BDF8) : const Color(0xFF0369A1),
      );
    }

    // Capisaldi triangles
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
