import 'dart:io';
import 'dart:typed_data';
import 'package:flutter/material.dart';
import '../models/survey_models.dart';
import '../services/crosshair_renderer.dart';
import '../services/export_service.dart';
import '../services/internal_geometry.dart';
import '../services/plan_resolver.dart';
import 'crosshair_editor_modal.dart';
import 'photo_preview_modal.dart';
import 'plan_point_modal.dart';

class ResultsExportPane extends StatefulWidget {
  final SurveyProject activeProject;
  final List<SurveyPoint> projectPoints;
  final ValueChanged<SurveyPoint>? onUpdatePoint;
  final ValueChanged<int>? onDeletePoint;
  final VoidCallback? onClearAll;

  const ResultsExportPane({
    super.key,
    required this.activeProject,
    required this.projectPoints,
    this.onUpdatePoint,
    this.onDeletePoint,
    this.onClearAll,
  });

  @override
  State<ResultsExportPane> createState() => _ResultsExportPaneState();
}

class _ResultsExportPaneState extends State<ResultsExportPane> {
  bool _isExporting = false;
  final Map<int, Uint8List> _planCompositeBytes = {};
  final Map<String, Uint8List> _roomSchematicBytes = {};
  String _lastCompositeSig = '';
  String _lastInternalSig = '';

  @override
  void initState() {
    super.initState();
    _refreshPreviews();
  }

  @override
  void didUpdateWidget(covariant ResultsExportPane oldWidget) {
    super.didUpdateWidget(oldWidget);
    _refreshPreviews();
  }

  Future<void> _refreshPreviews() async {
    final isInterno =
        widget.activeProject.surveyMode == SurveyMode.internoPlanimetrico;
    if (!isInterno) {
      final plans = widget.activeProject.activePlans;
      final plansSig =
          plans.map((p) => '${p.index}:${p.imgPath}').join('|');
      final sig =
          '${widget.activeProject.id}_${plansSig}_${widget.projectPoints.length}_${widget.activeProject.updatedAtMillis}';
      if (sig == _lastCompositeSig) return;
      _lastCompositeSig = sig;
      final nextComposites = <int, Uint8List>{};
      for (final plan in plans) {
        if (File(plan.imgPath).existsSync()) {
          final bytes = await renderCompositePlanPng(
            plan.imgPath,
            resolvePlanOverlayMarkers(widget.projectPoints, plan.index),
            resolvePlanQuotaSegments(widget.projectPoints, plan.index),
          );
          if (bytes != null) nextComposites[plan.index] = bytes;
        }
      }
      if (mounted) {
        setState(() {
          _planCompositeBytes
            ..clear()
            ..addAll(nextComposites);
        });
      }
    } else {
      final data =
          widget.activeProject.internalData ?? createDefaultInternalData();
      final sig =
          '${widget.activeProject.id}_${widget.activeProject.updatedAtMillis}_${data.rooms.length}_${data.passages.length}';
      if (sig == _lastInternalSig) return;
      _lastInternalSig = sig;
      final floorById = {for (final f in data.floors) f.id: f.name};
      final nextMap = <String, Uint8List>{};
      for (final room in data.rooms) {
        final png = await renderRoomSchematicPlanPng(
          room,
          floorById[room.floorId] ?? 'Piano',
          data.passages,
        );
        if (png != null) nextMap[room.id] = png;
      }
      if (mounted) {
        setState(() {
          _roomSchematicBytes
            ..clear()
            ..addAll(nextMap);
        });
      }
    }
  }

  Future<void> _doExport(String format) async {
    setState(() => _isExporting = true);
    try {
      await shareExportFormat(
          widget.activeProject, widget.projectPoints, format);
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Errore esportazione $format: $e')),
        );
      }
    } finally {
      if (mounted) setState(() => _isExporting = false);
    }
  }

  Future<void> _confirmClearAll({required bool isInterno}) async {
    if (widget.onClearAll == null) return;
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(
          isInterno
              ? 'Resettare i vani del rilievo interno?'
              : 'Svuotare tutta la tabella?',
        ),
        content: Text(
          isInterno
              ? 'Tutti i piani, le pareti, le diagonali, gli spessori e le relative foto interne di questo progetto saranno azzerati.'
              : 'Tutti i punti registrati e le relative foto di questo progetto verranno rimossi dal dispositivo.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: const Text('Annulla'),
          ),
          FilledButton(
            style:
                FilledButton.styleFrom(backgroundColor: const Color(0xFFDC2626)),
            onPressed: () => Navigator.of(ctx).pop(true),
            child: Text(isInterno ? 'Sì, resetta' : 'Sì, svuota'),
          ),
        ],
      ),
    );
    if (ok == true) {
      widget.onClearAll!();
    }
  }

  void _previewBytes(Uint8List bytes, String title) {
    showDialog<void>(
      context: context,
      builder: (ctx) => Dialog.fullscreen(
        backgroundColor: Colors.black,
        child: Scaffold(
          backgroundColor: Colors.black,
          appBar: AppBar(
            backgroundColor: const Color(0xFF1C1E22),
            foregroundColor: Colors.white,
            title: Text(title,
                style:
                    const TextStyle(fontSize: 15, fontWeight: FontWeight.w700)),
            leading: IconButton(
              icon: const Icon(Icons.close),
              onPressed: () => Navigator.of(ctx).pop(),
            ),
          ),
          body: InteractiveViewer(
            minScale: 0.5,
            maxScale: 5.0,
            child: Center(child: Image.memory(bytes, fit: BoxFit.contain)),
          ),
        ),
      ),
    );
  }

  Future<void> _editPointRefMarker(
    SurveyPoint pt, {
    required bool isDa,
  }) async {
    final rawPath = isDa
        ? (pt.refDaRawPath ?? pt.refDaImgPath)
        : (pt.refARawPath ?? pt.refAImgPath);
    if (rawPath == null || !File(rawPath).existsSync()) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            isDa
                ? 'Nessuna foto "5. Rif. DA" disponibile per questo punto.'
                : 'Nessuna foto "6. Rif. A" disponibile per questo punto.',
          ),
        ),
      );
      return;
    }
    final res = await showCrosshairEditorModal(
      context,
      rawImgPath: rawPath,
      initialParams: isDa ? pt.refDaParams : pt.refAParams,
      isDa: isDa,
      toPointLabel: pt.toPoint,
      pointLabel: isDa ? pt.fromPoint : pt.toPoint,
      measureLabel: formatMeasureQuotaLabel(pt.measure),
    );
    if (res == null || !mounted || widget.onUpdatePoint == null) return;
    widget.onUpdatePoint!(
      isDa
          ? pt.copyWith(
              refDaRawPath: pt.refDaRawPath ?? rawPath,
              refDaImgPath: res.burnedImgPath,
              refDaParams: res.params,
            )
          : pt.copyWith(
              refARawPath: pt.refARawPath ?? rawPath,
              refAImgPath: res.burnedImgPath,
              refAParams: res.params,
            ),
    );
  }

  Future<void> _editPointPlanMarker(SurveyPoint pt) async {
    final planPath = widget.activeProject.getPlanImgPath(pt.planIndex);
    final planLabel = widget.activeProject.getPlanLabel(pt.planIndex);
    if (planPath == null || !File(planPath).existsSync()) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
              'Carica prima "$planLabel" dalla sezione Planimetria.'),
        ),
      );
      return;
    }
    final existing = resolvePlanOverlayMarkers(
      widget.projectPoints,
      pt.planIndex,
      excludePointId: pt.id,
    );
    final res = await showPlanPointModal(
      context,
      planImgPath: planPath,
      planIndex: pt.planIndex,
      initialToParams: pt.planParams,
      initialFromParams: pt.planFromParams,
      fromLabelText: pt.fromPoint,
      labelText: pt.toPoint,
      measureText: formatMeasureQuotaLabel(pt.measure),
      existingMarkers: existing,
    );
    if (res == null || !mounted || widget.onUpdatePoint == null) return;
    widget.onUpdatePoint!(
      pt.copyWith(
        planParams: res.removed ? null : res.toParams,
        clearPlanParams: res.removed || res.toParams == null,
        planFromParams: res.removed ? null : res.fromParams,
        clearPlanFromParams: res.removed || res.fromParams == null,
      ),
    );
  }

  Future<void> _openEditPointDialog(SurveyPoint pt) async {
    final measureCtrl = TextEditingController(text: pt.measure);
    final fromCtrl = TextEditingController(text: pt.fromPoint);
    final toCtrl = TextEditingController(text: pt.toPoint);
    final notesCtrl = TextEditingController(text: pt.notes);
    int planIdx = pt.planIndex;
    CrosshairParams? pParams = pt.planParams;
    CrosshairParams? pFromParams = pt.planFromParams;

    final action = await showDialog<String>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setLocal) => AlertDialog(
          title: const Text('Modifica punto'),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                TextField(
                  controller: measureCtrl,
                  keyboardType:
                      const TextInputType.numberWithOptions(decimal: true),
                  decoration: const InputDecoration(
                    labelText: 'Misura (m)',
                    border: OutlineInputBorder(),
                    isDense: true,
                  ),
                ),
                const SizedBox(height: 8),
                TextField(
                  controller: fromCtrl,
                  decoration: const InputDecoration(
                    labelText: 'Misura da punto',
                    border: OutlineInputBorder(),
                    isDense: true,
                  ),
                ),
                const SizedBox(height: 8),
                TextField(
                  controller: toCtrl,
                  decoration: const InputDecoration(
                    labelText: 'A punto',
                    border: OutlineInputBorder(),
                    isDense: true,
                  ),
                ),
                const SizedBox(height: 8),
                TextField(
                  controller: notesCtrl,
                  maxLines: 2,
                  decoration: const InputDecoration(
                    labelText: 'Note',
                    border: OutlineInputBorder(),
                    isDense: true,
                  ),
                ),
                const SizedBox(height: 10),
                Builder(
                  builder: (_) {
                    final availableIndices = <int>{
                      for (final p in widget.activeProject.activePlans) p.index,
                      planIdx,
                    }.toList()
                      ..sort();
                    return Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Wrap(
                          spacing: 6,
                          runSpacing: 4,
                          children: [
                            for (final idx in availableIndices)
                              ChoiceChip(
                                visualDensity: VisualDensity.compact,
                                label: Text(
                                  widget.activeProject.getPlanLabel(idx),
                                  style: const TextStyle(fontSize: 11.5),
                                ),
                                selected: planIdx == idx,
                                onSelected: (_) => setLocal(() {
                                  if (planIdx != idx) {
                                    planIdx = idx;
                                    pParams = null;
                                    pFromParams = null;
                                  }
                                }),
                              ),
                          ],
                        ),
                        const SizedBox(height: 6),
                        Wrap(
                          spacing: 6,
                          runSpacing: 4,
                          alignment: WrapAlignment.end,
                          children: [
                            if ((pt.refDaRawPath ?? pt.refDaImgPath) != null)
                              OutlinedButton.icon(
                                onPressed: () => Navigator.of(ctx).pop('PIN_DA'),
                                icon: const Icon(Icons.open_with, size: 14),
                                label: const Text('Pin DA',
                                    style: TextStyle(fontSize: 11.5)),
                              ),
                            if ((pt.refARawPath ?? pt.refAImgPath) != null)
                              OutlinedButton.icon(
                                onPressed: () => Navigator.of(ctx).pop('PIN_A'),
                                icon: const Icon(Icons.open_with, size: 14),
                                label: const Text('Pin A',
                                    style: TextStyle(fontSize: 11.5)),
                              ),
                            FilledButton.tonalIcon(
                              onPressed: () => Navigator.of(ctx).pop('PLAN'),
                              icon: const Icon(Icons.gps_fixed, size: 15),
                              label: const Text('Posiziona'),
                            ),
                          ],
                        ),
                      ],
                    );
                  },
                ),
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(ctx).pop(),
              child: const Text('Annulla'),
            ),
            FilledButton(
              style: FilledButton.styleFrom(
                  backgroundColor: const Color(0xFFEA580C)),
              onPressed: () => Navigator.of(ctx).pop('SAVE'),
              child: const Text('Salva'),
            ),
          ],
        ),
      ),
    );

    final nextPt = pt.copyWith(
      measure: sanitizeDistoMeasureInput(measureCtrl.text),
      fromPoint: fromCtrl.text.trim(),
      toPoint: toCtrl.text.trim(),
      notes: notesCtrl.text.trim(),
      planIndex: planIdx,
      planParams: pParams,
      clearPlanParams: pParams == null,
      planFromParams: pFromParams,
      clearPlanFromParams: pFromParams == null,
    );
    measureCtrl.dispose();
    fromCtrl.dispose();
    toCtrl.dispose();
    notesCtrl.dispose();

    if (!mounted) return;
    if (action == 'SAVE') {
      widget.onUpdatePoint?.call(nextPt);
    } else if (action == 'PLAN') {
      widget.onUpdatePoint?.call(nextPt);
      await _editPointPlanMarker(nextPt);
    } else if (action == 'PIN_DA') {
      widget.onUpdatePoint?.call(nextPt);
      await _editPointRefMarker(nextPt, isDa: true);
    } else if (action == 'PIN_A') {
      widget.onUpdatePoint?.call(nextPt);
      await _editPointRefMarker(nextPt, isDa: false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final isInterno =
        widget.activeProject.surveyMode == SurveyMode.internoPlanimetrico;
    final isClosed = widget.activeProject.status == ProjectStatus.closed;
    final data =
        widget.activeProject.internalData ?? createDefaultInternalData();

    final hasExternalExportable = widget.projectPoints.isNotEmpty ||
        widget.activeProject.activePlans.isNotEmpty;

    final baseTheme = Theme.of(context);
    final isDark = baseTheme.brightness == Brightness.dark;
    final esternoSageBg =
        isDark ? const Color(0xFF232A21) : const Color(0xFFACB9A6);
    final esternoSubBg =
        isDark ? const Color(0xFF2E372B) : const Color(0xFFE9EEE7);
    final esternoBorder =
        isDark ? const Color(0xFF424F3E) : const Color(0xFF8A9B83);
    final body = Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        // EXPORT BAR CARD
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
                    Text(
                      isInterno
                          ? 'Esporta rilievo interno & planimetrie'
                          : 'Esporta dati e planimetrie',
                      style: const TextStyle(
                          fontSize: 13.5, fontWeight: FontWeight.w800),
                    ),
                    Text(
                      isInterno
                          ? '${data.rooms.length} ${data.rooms.length == 1 ? "vano" : "vani"}'
                          : '${widget.projectPoints.length} ${widget.projectPoints.length == 1 ? "punto" : "punti"}',
                      style: const TextStyle(
                        fontFamily: 'monospace',
                        fontSize: 12.5,
                        fontWeight: FontWeight.w800,
                        color: Color(0xFFEA580C),
                      ),
                    ),
                  ],
                ),
                if (_isExporting) ...[
                  const SizedBox(height: 8),
                  const LinearProgressIndicator(color: Color(0xFFEA580C)),
                ],
                const SizedBox(height: 10),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    if (isInterno)
                      FilledButton.icon(
                        style: FilledButton.styleFrom(
                            backgroundColor: const Color(0xFFE30613)),
                        onPressed:
                            _isExporting ? null : () => _doExport('DXF'),
                        icon: const Icon(Icons.architecture, size: 17),
                        label: const Text('DXF AutoCAD'),
                      ),
                    FilledButton.icon(
                      style: FilledButton.styleFrom(
                          backgroundColor: const Color(0xFF1D6F42)),
                      onPressed: (_isExporting ||
                              (!isInterno && !hasExternalExportable))
                          ? null
                          : () => _doExport('XLSX'),
                      icon: const Icon(Icons.table_view_outlined, size: 17),
                      label: const Text('Excel (.xlsx)'),
                    ),
                    FilledButton.icon(
                      style: FilledButton.styleFrom(
                          backgroundColor: const Color(0xFF44403C)),
                      onPressed: (_isExporting ||
                              (!isInterno && !hasExternalExportable))
                          ? null
                          : () => _doExport('CSV'),
                      icon: const Icon(Icons.description_outlined, size: 17),
                      label: const Text('CSV'),
                    ),
                    FilledButton.icon(
                      style: FilledButton.styleFrom(
                          backgroundColor: const Color(0xFF0F766E)),
                      onPressed: (_isExporting ||
                              (!isInterno && !hasExternalExportable))
                          ? null
                          : () => _doExport('JSON'),
                      icon: const Icon(Icons.code, size: 17),
                      label: const Text('JSON'),
                    ),
                    FilledButton.icon(
                      style: FilledButton.styleFrom(
                          backgroundColor: const Color(0xFF2563EB)),
                      onPressed: (_isExporting ||
                              (!isInterno && !hasExternalExportable))
                          ? null
                          : () => _doExport('PYTHON'),
                      icon: const Icon(Icons.terminal, size: 17),
                      label: const Text('Script (.py)'),
                    ),
                    FilledButton.icon(
                      style: FilledButton.styleFrom(
                          backgroundColor: const Color(0xFFEA580C)),
                      onPressed: (_isExporting ||
                              (!isInterno && !hasExternalExportable))
                          ? null
                          : () => _doExport('ZIP'),
                      icon: const Icon(Icons.folder_zip_outlined, size: 17),
                      label: Text(
                          isInterno ? 'ZIP + Schemi/Foto' : 'ZIP + Foto/Plan'),
                    ),
                    if (widget.onClearAll != null)
                      OutlinedButton.icon(
                        style: OutlinedButton.styleFrom(
                          foregroundColor: const Color(0xFFDC2626),
                          side: const BorderSide(color: Color(0xFFDC2626)),
                        ),
                        onPressed: (isClosed ||
                                _isExporting ||
                                (!isInterno && widget.projectPoints.isEmpty))
                            ? null
                            : () => _confirmClearAll(isInterno: isInterno),
                        icon: const Icon(Icons.delete_outline, size: 17),
                        label: Text(isInterno ? 'Reset vani' : 'Svuota'),
                      ),
                  ],
                ),

                // Annotated plans gallery (Esterno)
                if (!isInterno && _planCompositeBytes.isNotEmpty) ...[
                  const SizedBox(height: 10),
                  const Text(
                    'Planimetrie annotate incluse nell\'esportazione:',
                    style:
                        TextStyle(fontSize: 11.5, fontWeight: FontWeight.w700),
                  ),
                  const SizedBox(height: 6),
                  Builder(
                    builder: (_) {
                      final entries = _planCompositeBytes.entries.toList()
                        ..sort((a, b) => a.key.compareTo(b.key));
                      return SizedBox(
                        height: 96,
                        child: ListView.separated(
                          scrollDirection: Axis.horizontal,
                          itemCount: entries.length,
                          separatorBuilder: (_, __) =>
                              const SizedBox(width: 8),
                          itemBuilder: (_, i) {
                            final planIdx = entries[i].key;
                            final bytes = entries[i].value;
                            final label =
                                widget.activeProject.getPlanLabel(planIdx);
                            return InkWell(
                              onTap: () => _previewBytes(
                                bytes,
                                '$label annotata',
                              ),
                              child: ClipRRect(
                                borderRadius: BorderRadius.circular(10),
                                child: SizedBox(
                                  width: entries.length == 1 ? 220 : 148,
                                  child: Stack(
                                    fit: StackFit.expand,
                                    children: [
                                      Image.memory(bytes, fit: BoxFit.cover),
                                      Positioned(
                                        left: 6,
                                        bottom: 6,
                                        right: 6,
                                        child: Align(
                                          alignment: Alignment.bottomLeft,
                                          child: Container(
                                            padding: const EdgeInsets.symmetric(
                                                horizontal: 6, vertical: 2),
                                            decoration: BoxDecoration(
                                              color:
                                                  Colors.black.withAlpha(185),
                                              borderRadius:
                                                  BorderRadius.circular(6),
                                            ),
                                            child: Text(
                                              label,
                                              maxLines: 1,
                                              overflow: TextOverflow.ellipsis,
                                              style: const TextStyle(
                                                color: Colors.white,
                                                fontSize: 10.5,
                                                fontWeight: FontWeight.w700,
                                              ),
                                            ),
                                          ),
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                              ),
                            );
                          },
                        ),
                      );
                    },
                  ),
                ],

                // Room schematic thumbnails (Interno)
                if (isInterno && _roomSchematicBytes.isNotEmpty) ...[
                  const SizedBox(height: 10),
                  const Text(
                    'Planimetrie schematiche dei vani (incluse in Excel & ZIP):',
                    style:
                        TextStyle(fontSize: 11.5, fontWeight: FontWeight.w700),
                  ),
                  const SizedBox(height: 6),
                  SizedBox(
                    height: 96,
                    child: ListView.separated(
                      scrollDirection: Axis.horizontal,
                      itemCount: data.rooms.length,
                      separatorBuilder: (_, __) => const SizedBox(width: 8),
                      itemBuilder: (_, idx) {
                        final r = data.rooms[idx];
                        final bytes = _roomSchematicBytes[r.id];
                        if (bytes == null) return const SizedBox.shrink();
                        return InkWell(
                          onTap: () =>
                              _previewBytes(bytes, 'Schema ${r.name}'),
                          child: ClipRRect(
                            borderRadius: BorderRadius.circular(10),
                            child: SizedBox(
                              width: 132,
                              child: Stack(
                                fit: StackFit.expand,
                                children: [
                                  Image.memory(bytes, fit: BoxFit.cover),
                                  Align(
                                    alignment: Alignment.bottomCenter,
                                    child: Container(
                                      width: double.infinity,
                                      color: Colors.black.withAlpha(185),
                                      padding: const EdgeInsets.symmetric(
                                          horizontal: 6, vertical: 3),
                                      child: Text(
                                        r.name,
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                        style: const TextStyle(
                                            color: Colors.white,
                                            fontSize: 10.5,
                                            fontWeight: FontWeight.w700),
                                      ),
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ),
                        );
                      },
                    ),
                  ),
                ],
              ],
            ),
          ),
        ),
        const SizedBox(height: 10),

        if (isInterno) ...[
          ...data.rooms.map((room) {
            final floorName = data.floors
                    .cast<InternalFloor?>()
                    .firstWhere(
                      (f) => f?.id == room.floorId,
                      orElse: () => null,
                    )
                    ?.name ??
                'Piano';
            final solved = solveRoomPolygon(room);
            return Card(
              margin: const EdgeInsets.only(bottom: 10),
              child: Padding(
                padding: const EdgeInsets.all(12),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Row(
                      children: [
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                '$floorName → ${room.name}',
                                style: const TextStyle(
                                    fontSize: 15, fontWeight: FontWeight.w800),
                              ),
                              Text(
                                'Sup.: ${solved.areaSqm.toStringAsFixed(2)} m² · Perim.: ${solved.perimeterM.toStringAsFixed(2)} m'
                                '${room.ceilingHeightM.trim().isNotEmpty ? " · H: ${room.ceilingHeightM} m" : ""}',
                                style: const TextStyle(
                                    fontFamily: 'monospace',
                                    fontSize: 11.5,
                                    color: Color(0xFF64748B)),
                              ),
                            ],
                          ),
                        ),
                        Chip(
                          label: Text(
                            solved.squarenessTitle,
                            style: const TextStyle(
                                fontSize: 11, fontWeight: FontWeight.w700),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 6),
                    SingleChildScrollView(
                      scrollDirection: Axis.horizontal,
                      child: DataTable(
                        headingRowHeight: 34,
                        dataRowMinHeight: 36,
                        dataRowMaxHeight: 48,
                        columnSpacing: 14,
                        columns: const [
                          DataColumn(label: Text('Parete')),
                          DataColumn(label: Text('Totale (m)')),
                          DataColumn(label: Text('Parziali (m)')),
                          DataColumn(label: Text('Scarto')),
                          DataColumn(label: Text('Catena')),
                        ],
                        rows: room.walls.map((w) {
                          final ev = evaluateWallChain(w);
                          return DataRow(
                            cells: [
                              DataCell(Text(w.code,
                                  style: const TextStyle(
                                      fontWeight: FontWeight.w800))),
                              DataCell(Text(ev.totalM != null
                                  ? ev.totalM!.toStringAsFixed(3)
                                  : '—')),
                              DataCell(Text(ev.measuredPartialsCount > 0
                                  ? ev.partialsSumM.toStringAsFixed(3)
                                  : '—')),
                              DataCell(Text(
                                ev.deltaMm != null
                                    ? '${ev.deltaMm! >= 0 ? "+" : ""}${ev.deltaMm} mm'
                                    : '—',
                                style: TextStyle(
                                  fontWeight: FontWeight.w700,
                                  color: ev.status ==
                                          WallClosureStatus.outOfTolerance
                                      ? const Color(0xFFEA580C)
                                      : const Color(0xFF15803D),
                                ),
                              )),
                              DataCell(Text(
                                w.segments
                                    .map((s) =>
                                        '${s.label}:${s.lengthM.isEmpty ? "—" : "${s.lengthM}m"}')
                                    .join(' + '),
                                style: const TextStyle(fontSize: 11.5),
                              )),
                            ],
                          );
                        }).toList(),
                      ),
                    ),
                    if (solved.solverMethod == PolygonSolverMethod.leastSquares) ...[
                      const Divider(height: 16),
                      Text(
                        'Solver Minimi Quadrati${solved.usedDijkstraOrdering ? " + Dijkstra" : ""} (${solved.solverConstraintsCount} vincoli · ${solved.solverIterations} iter.) · '
                        'RMS ${solved.solverRmsErrorMm?.toStringAsFixed(1) ?? "—"} mm · Max ${solved.solverMaxErrorMm?.toStringAsFixed(1) ?? "—"} mm',
                        style: const TextStyle(
                            fontSize: 11.5, fontWeight: FontWeight.w700),
                      ),
                      const SizedBox(height: 6),
                      Wrap(
                        spacing: 6,
                        runSpacing: 6,
                        children:
                            List.generate(solved.vertices.length, (idx) {
                          final v = solved.vertices[idx];
                          final lbl = idx < room.sketchVertices.length
                              ? room.sketchVertices[idx].label
                              : String.fromCharCode(65 + idx);
                          final ang = idx < solved.anglesDeg.length
                              ? solved.anglesDeg[idx]
                              : 90.0;
                          return Container(
                            padding: const EdgeInsets.symmetric(
                                horizontal: 8, vertical: 4),
                            decoration: BoxDecoration(
                              color: Colors.grey.withAlpha(24),
                              borderRadius: BorderRadius.circular(8),
                            ),
                            child: Text(
                              '$lbl (${v.x.toStringAsFixed(2)}, ${v.y.toStringAsFixed(2)}) · ${ang.toStringAsFixed(1)}°',
                              style: const TextStyle(
                                  fontFamily: 'monospace', fontSize: 11),
                            ),
                          );
                        }),
                      ),
                    ],
                    if (room.walls.any((w) => w.openings.isNotEmpty)) ...[
                      const SizedBox(height: 8),
                      const Text(
                        'Serramenti & Spessori CAD:',
                        style: TextStyle(
                            fontSize: 11.5, fontWeight: FontWeight.w700),
                      ),
                      const SizedBox(height: 4),
                      Wrap(
                        spacing: 6,
                        runSpacing: 4,
                        children: [
                          for (final w in room.walls)
                            for (final op in w.openings)
                              Chip(
                                visualDensity: VisualDensity.compact,
                                label: Text(
                                  '${w.code} (sp.${w.thicknessM}m) · ${op.label} ${op.widthM}×${op.heightM}m',
                                  style: const TextStyle(fontSize: 11),
                                ),
                              ),
                        ],
                      ),
                    ],
                  ],
                ),
              ),
            );
          }),
          if (data.passages.isNotEmpty)
            Card(
              margin: const EdgeInsets.only(bottom: 10),
              child: Padding(
                padding: const EdgeInsets.all(12),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    const Text(
                      'Collegamenti & Spessori murari tra stanze',
                      style:
                          TextStyle(fontSize: 13, fontWeight: FontWeight.w800),
                    ),
                    const SizedBox(height: 6),
                    ...data.passages.map((p) {
                      final fromR = data.rooms
                              .cast<InternalRoom?>()
                              .firstWhere(
                                (r) => r?.id == p.fromRoomId,
                                orElse: () => null,
                              )
                              ?.name ??
                          p.fromRoomId;
                      final toR = data.rooms
                              .cast<InternalRoom?>()
                              .firstWhere(
                                (r) => r?.id == p.toRoomId,
                                orElse: () => null,
                              )
                              ?.name ??
                          p.toRoomId;
                      return ListTile(
                        dense: true,
                        contentPadding: EdgeInsets.zero,
                        title: Text('$fromR ↔ $toR (${p.openingLabel})'),
                        trailing: Text(
                          'Spessore: ${p.wallThicknessM} m',
                          style: const TextStyle(
                              fontFamily: 'monospace',
                              fontWeight: FontWeight.w800,
                              color: Color(0xFF15803D)),
                        ),
                      );
                    }),
                  ],
                ),
              ),
            ),
        ] else
          Card(
            margin: EdgeInsets.zero,
            child: Padding(
              padding: const EdgeInsets.all(12),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Text(
                    'Tabella rilievo (${widget.projectPoints.length})',
                    style: const TextStyle(
                        fontSize: 14, fontWeight: FontWeight.w800),
                  ),
                  const SizedBox(height: 8),
                  if (widget.projectPoints.isEmpty)
                    const Padding(
                      padding: EdgeInsets.symmetric(vertical: 20),
                      child: Column(
                        children: [
                          Icon(Icons.table_chart_outlined,
                              size: 40, color: Color(0xFF94A3B8)),
                          SizedBox(height: 8),
                          Text(
                            'Nessun punto registrato',
                            style: TextStyle(fontWeight: FontWeight.w700),
                          ),
                          SizedBox(height: 4),
                          Text(
                            'Acquisisci la misura dal display DISTO, inserisci i riferimenti e aggiungi il primo punto.',
                            textAlign: TextAlign.center,
                            style: TextStyle(
                                fontSize: 12, color: Color(0xFF64748B)),
                          ),
                        ],
                      ),
                    )
                  else
                    SingleChildScrollView(
                      scrollDirection: Axis.horizontal,
                      child: DataTable(
                        headingRowHeight: 36,
                        dataRowMinHeight: 46,
                        dataRowMaxHeight: 58,
                        columnSpacing: 14,
                        columns: const [
                          DataColumn(label: Text('#')),
                          DataColumn(label: Text('1. Schermo')),
                          DataColumn(label: Text('2. Da punto')),
                          DataColumn(label: Text('3. A punto')),
                          DataColumn(label: Text('4. Note')),
                          DataColumn(label: Text('Plan.')),
                          DataColumn(label: Text('5. Rif. DA')),
                          DataColumn(label: Text('6. Rif. A')),
                          DataColumn(label: Text('Azioni')),
                        ],
                        rows:
                            widget.projectPoints.asMap().entries.map((entry) {
                          final idx = entry.key;
                          final pt = entry.value;
                          return DataRow(
                            cells: [
                              DataCell(Text('${idx + 1}',
                                  style: const TextStyle(
                                      fontWeight: FontWeight.w800))),
                              DataCell(Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  Text(
                                    pt.measure.isEmpty
                                        ? '-'
                                        : '${pt.measure} m',
                                    style: const TextStyle(
                                      fontFamily: 'monospace',
                                      fontWeight: FontWeight.w800,
                                      color: Color(0xFFEA580C),
                                    ),
                                  ),
                                  if (pt.screenImgPath != null &&
                                      File(pt.screenImgPath!).existsSync()) ...[
                                    const SizedBox(width: 6),
                                    InkWell(
                                      onTap: () => showPhotoPreviewModal(
                                        context,
                                        imagePath: pt.screenImgPath!,
                                        title: 'Schermo #${idx + 1}',
                                      ),
                                      child: ClipRRect(
                                        borderRadius: BorderRadius.circular(6),
                                        child: Image.file(
                                          File(pt.screenImgPath!),
                                          width: 34,
                                          height: 34,
                                          fit: BoxFit.cover,
                                        ),
                                      ),
                                    ),
                                  ],
                                ],
                              )),
                              DataCell(Text(
                                  pt.fromPoint.isEmpty ? '-' : pt.fromPoint)),
                              DataCell(
                                  Text(pt.toPoint.isEmpty ? '-' : pt.toPoint)),
                              DataCell(Text(pt.notes.isEmpty ? '-' : pt.notes)),
                              DataCell(
                                InkWell(
                                  onTap: isClosed
                                      ? null
                                      : () => _editPointPlanMarker(pt),
                                  child: Row(
                                    mainAxisSize: MainAxisSize.min,
                                    children: [
                                      Text(
                                        widget.activeProject
                                            .getPlanLabel(pt.planIndex),
                                        style: const TextStyle(
                                          fontWeight: FontWeight.w700,
                                          color: Color(0xFFDC2626),
                                        ),
                                      ),
                                      if (pt.planParams != null ||
                                          pt.planFromParams != null) ...[
                                        const SizedBox(width: 4),
                                        const Icon(Icons.gps_fixed,
                                            size: 14, color: Color(0xFF1D6F42)),
                                      ],
                                    ],
                                  ),
                                ),
                              ),
                              DataCell(
                                (pt.refDaImgPath != null &&
                                        File(pt.refDaImgPath!).existsSync())
                                    ? InkWell(
                                        onTap: () => showPhotoPreviewModal(
                                          context,
                                          imagePath: pt.refDaImgPath!,
                                          title: '5. Rif. DA #${idx + 1}',
                                          onEditPin: isClosed
                                              ? null
                                              : () => _editPointRefMarker(
                                                    pt,
                                                    isDa: true,
                                                  ),
                                          editPinLabel: 'Sposta pin',
                                        ),
                                        child: ClipRRect(
                                          borderRadius:
                                              BorderRadius.circular(6),
                                          child: Image.file(
                                            File(pt.refDaImgPath!),
                                            width: 36,
                                            height: 36,
                                            fit: BoxFit.cover,
                                          ),
                                        ),
                                      )
                                    : const Text('-'),
                              ),
                              DataCell(
                                (pt.refAImgPath != null &&
                                        File(pt.refAImgPath!).existsSync())
                                    ? InkWell(
                                        onTap: () => showPhotoPreviewModal(
                                          context,
                                          imagePath: pt.refAImgPath!,
                                          title: '6. Rif. A #${idx + 1}',
                                          onEditPin: isClosed
                                              ? null
                                              : () => _editPointRefMarker(
                                                    pt,
                                                    isDa: false,
                                                  ),
                                          editPinLabel: 'Sposta pin',
                                        ),
                                        child: ClipRRect(
                                          borderRadius:
                                              BorderRadius.circular(6),
                                          child: Image.file(
                                            File(pt.refAImgPath!),
                                            width: 36,
                                            height: 36,
                                            fit: BoxFit.cover,
                                          ),
                                        ),
                                      )
                                    : const Text('-'),
                              ),
                              DataCell(Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  IconButton(
                                    onPressed: isClosed
                                        ? null
                                        : () => _openEditPointDialog(pt),
                                    icon: const Icon(Icons.edit_outlined,
                                        size: 18),
                                    tooltip: 'Modifica punto',
                                  ),
                                  IconButton(
                                    onPressed: isClosed
                                        ? null
                                        : () => widget.onDeletePoint?.call(pt.id),
                                    icon: const Icon(Icons.delete_outline,
                                        size: 18, color: Color(0xFFDC2626)),
                                    tooltip: 'Elimina punto',
                                  ),
                                ],
                              )),
                            ],
                          );
                        }).toList(),
                      ),
                    ),
                ],
              ),
            ),
          ),
      ],
    );

    if (isInterno) return body;

    final sageScheme = ColorScheme.fromSeed(
      seedColor: const Color(0xFFACB9A6),
      brightness: baseTheme.brightness,
    ).copyWith(
      surface: esternoSageBg,
      surfaceContainerLow: esternoSageBg,
      surfaceContainerHighest: esternoSubBg,
    );

    return Theme(
      data: baseTheme.copyWith(
        colorScheme: sageScheme,
        cardTheme: CardThemeData(
          color: esternoSageBg,
          surfaceTintColor: Colors.transparent,
          elevation: 1,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(16),
            side: BorderSide(color: esternoBorder.withAlpha(isDark ? 160 : 120)),
          ),
        ),
      ),
      child: body,
    );
  }
}
