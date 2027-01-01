import 'dart:io';
import 'dart:typed_data';
import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';
import '../models/survey_models.dart';
import '../services/crosshair_renderer.dart';
import '../services/disto_ocr_service.dart';
import '../services/export_service.dart';
import '../services/external_triangulation.dart';
import '../services/internal_geometry.dart';
import '../services/plan_resolver.dart';
import '../services/platform_capabilities.dart';
import 'camera_crosshair_modal.dart';
import 'crosshair_editor_modal.dart';
import 'disto_model_toggle.dart';
import 'opening_detail_photo_modal.dart';
import 'opening_jamb_grid_modal.dart';
import 'photo_preview_modal.dart';
import 'plan_point_modal.dart';
import 'scaled_plan_editor_modal.dart';

class ResultsExportPane extends StatefulWidget {
  final SurveyProject activeProject;
  final List<SurveyPoint> projectPoints;
  final PhotoSource photoSource;
  final VoidCallback? onUnlockProject;
  final Future<String?> Function(int planNumber, {ImageSource? sourceOverride})?
      onCapturePlan;
  final ValueChanged<int>? onEditPointInCapture;
  final ValueChanged<SurveyPoint>? onUpdatePoint;
  final ValueChanged<int>? onDeletePoint;
  final ValueChanged<InternalSurveyData>? onChangeInternalData;
  final void Function(String roomId, {String? wallId})? onEditInternalRoom;
  final void Function(String floorId, String roomId)? onOpenInternalPlanimetry;
  final VoidCallback? onClearAll;

  const ResultsExportPane({
    super.key,
    required this.activeProject,
    required this.projectPoints,
    this.photoSource = PhotoSource.camera,
    this.onUnlockProject,
    this.onCapturePlan,
    this.onEditPointInCapture,
    this.onUpdatePoint,
    this.onDeletePoint,
    this.onChangeInternalData,
    this.onEditInternalRoom,
    this.onOpenInternalPlanimetry,
    this.onClearAll,
  });

  @override
  State<ResultsExportPane> createState() => _ResultsExportPaneState();
}

class _ResultsExportPaneState extends State<ResultsExportPane> {
  final _picker = ImagePicker();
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
      final pointsSig = widget.projectPoints.map((pt) {
        final f = pt.planFromParams;
        final t = pt.planParams;
        return '${pt.id}:${pt.planIndex}:${pt.measure}:${pt.fromPoint}:${pt.toPoint}:'
            '${f != null ? "${f.xPct.toStringAsFixed(1)},${f.yPct.toStringAsFixed(1)}" : ""}:'
            '${t != null ? "${t.xPct.toStringAsFixed(1)},${t.yPct.toStringAsFixed(1)}" : ""}';
      }).join('|');
      final sig =
          '${widget.activeProject.id}_${plansSig}_${pointsSig}_${widget.activeProject.updatedAtMillis}';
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
      final floorsSig = data.floors.map((f) => '${f.id}:${f.name}').join('|');
      final roomsSig = data.rooms.map((r) {
        final wallsSig = r.walls.map((w) {
          final segSig = w.segments
              .map((s) => '${s.id}:${s.label}:${s.lengthM}:${s.kind.name}')
              .join(',');
          final opSig = w.openings
              .map((o) =>
                  '${o.id}:${o.kind.name}:${o.label}:${o.offsetM.toStringAsFixed(2)}:${o.widthM}:${o.heightM}:${o.sillHeightM}:${o.hingeSide.name}:${o.swingSide.name}:${o.detailPhotoPath ?? ""}:${o.photoQuotes.length}:${o.jambProfile?.leftVertices.length ?? 0}-${o.jambProfile?.rightVertices.length ?? 0}-${o.jambProfile?.crossSpans.length ?? 0}')
              .join(',');
          return '${w.id}:${w.code}:${w.totalLengthM}:${w.thicknessM}:${w.effectiveEndThicknessM}:[$segSig]:[$opSig]';
        }).join(';');
        final diagSig =
            r.diagonals.map((d) => '${d.id}:${d.code}:${d.lengthM}').join(',');
        final vSig = r.sketchVertices
            .map((v) => '${v.label}:${v.xPct.toStringAsFixed(1)},${v.yPct.toStringAsFixed(1)}')
            .join(',');
        return '${r.id}:${r.floorId}:${r.name}:${r.ceilingHeightM}:${r.updatedAtMillis}:{$wallsSig}:{$diagSig}:{$vSig}';
      }).join('||');
      final passSig = data.passages
          .map((p) =>
              '${p.id}:${p.fromRoomId}:${p.toRoomId}:${p.openingLabel}:${p.wallThicknessM}')
          .join('|');
      final quoteSig = data.quotes
          .map((q) =>
              '${q.id}:${q.floorId}:${q.labelOverride ?? ""}:${q.x1M.toStringAsFixed(2)},${q.y1M.toStringAsFixed(2)}-${q.x2M.toStringAsFixed(2)},${q.y2M.toStringAsFixed(2)}')
          .join('|');
      final sig =
          '${widget.activeProject.id}_${widget.activeProject.updatedAtMillis}_${floorsSig}_${roomsSig}_${passSig}_$quoteSig';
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
      final res = await shareExportFormat(
          widget.activeProject, widget.projectPoints, format);
      if (res.delivered &&
          res.savedPath != null &&
          isDesktopPlatform &&
          mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('File salvato: ${res.savedPath}')),
        );
      }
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

  bool _hasBurnedPin(String? imgPath, String? rawPath) {
    if (imgPath == null || imgPath.isEmpty) return false;
    return rawPath == null || imgPath != rawPath;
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

  Future<bool> _ensureUnlockedForInternal(String actionLabel) async {
    if (widget.activeProject.status != ProjectStatus.closed) return true;
    return _promptUnlockProject(actionLabel);
  }

  void _updateInternalRoom(InternalRoom updated) {
    final data =
        widget.activeProject.internalData ?? createDefaultInternalData();
    final now = DateTime.now().millisecondsSinceEpoch;
    final stamped = updated.copyWith(updatedAtMillis: now);
    final nextRooms = data.rooms
        .map((r) => r.id == stamped.id ? stamped : r)
        .toList();
    widget.onChangeInternalData?.call(data.copyWith(rooms: nextRooms));
  }

  Future<void> _openRoomCadEditor(InternalRoom room) async {
    final rooms = widget.activeProject.internalData?.rooms ?? const <InternalRoom>[];
    await Navigator.of(context).push<void>(
      MaterialPageRoute(
        fullscreenDialog: true,
        builder: (_) => ScaledPlanEditorModal(
          room: room,
          allRooms: rooms,
          isClosed: widget.activeProject.status == ProjectStatus.closed,
          distoModel: widget.activeProject.distoModel,
          onUnlockProject: widget.onUnlockProject,
          onSaveRoom: _updateInternalRoom,
        ),
      ),
    );
  }

  Future<void> _openEditInternalWallDialog(
    InternalRoom room,
    InternalWall wall,
  ) async {
    if (!await _ensureUnlockedForInternal('modificare questa parete')) return;
    if (!mounted) return;

    final totalCtrl = TextEditingController(text: wall.totalLengthM);
    final thickCtrl = TextEditingController(text: wall.thicknessM);
    final thickEndCtrl = TextEditingController(text: wall.effectiveEndThicknessM);
    final tolCtrl = TextEditingController(text: '${wall.toleranceMm}');
    final notesCtrl = TextEditingController(text: wall.notes);
    bool isVariableThick = wall.hasVariableThickness;
    String? totalImgPath = wall.totalScreenImgPath;
    bool readingOcr = false;

    final action = await showDialog<String>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setLocal) {
          final hasImg = totalImgPath != null &&
              totalImgPath!.isNotEmpty &&
              File(totalImgPath!).existsSync();

          Future<void> pickTotalPhoto(ImageSource src) async {
            final picked = await pickSurveyImage(
              _picker,
              preferredSource: src,
              imageQuality: 88,
            );
            if (picked == null || !ctx.mounted) return;
            setLocal(() {
              totalImgPath = picked.path;
              readingOcr = true;
            });
            try {
              final res = await DistoOcrService.instance.readMeasure(
                picked.path,
                model: widget.activeProject.distoModel,
              );
              if (res.measure != null && res.measure!.isNotEmpty) {
                final clean = sanitizeDistoMeasureInput(res.measure!);
                if (clean.isNotEmpty && ctx.mounted) {
                  totalCtrl.text = clean;
                }
              }
            } finally {
              if (ctx.mounted) setLocal(() => readingOcr = false);
            }
          }

          return AlertDialog(
            title: Text('Modifica parete ${wall.code} (${room.name})'),
            content: SizedBox(
              width: 400,
              child: SingleChildScrollView(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    if (widget.onEditInternalRoom != null) ...[
                      OutlinedButton.icon(
                        onPressed: () => Navigator.of(ctx).pop('OPEN_CAPTURE'),
                        icon: const Icon(Icons.open_in_new, size: 16),
                        label: const Text(
                          'Modifica tratti / foto parziali',
                          style: TextStyle(fontSize: 12),
                        ),
                      ),
                      const SizedBox(height: 10),
                    ],
                    TextField(
                      controller: totalCtrl,
                      keyboardType:
                          const TextInputType.numberWithOptions(decimal: true),
                      decoration: const InputDecoration(
                        labelText: 'Lunghezza totale parete (m)',
                        border: OutlineInputBorder(),
                        isDense: true,
                      ),
                    ),
                    const SizedBox(height: 8),
                    SwitchListTile(
                      contentPadding: EdgeInsets.zero,
                      dense: true,
                      value: isVariableThick,
                      title: const Text(
                        'Spessore variabile inizio → fine',
                        style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700),
                      ),
                      onChanged: (val) => setLocal(() {
                        isVariableThick = val;
                        if (val && thickEndCtrl.text.trim().isEmpty) {
                          thickEndCtrl.text = thickCtrl.text.trim().isEmpty
                              ? '0.30'
                              : thickCtrl.text.trim();
                        }
                      }),
                    ),
                    Row(
                      children: [
                        Expanded(
                          child: TextField(
                            controller: thickCtrl,
                            keyboardType: const TextInputType.numberWithOptions(
                                decimal: true),
                            decoration: InputDecoration(
                              labelText: isVariableThick
                                  ? 'Spessore inizio (m)'
                                  : 'Spessore muro (m)',
                              border: const OutlineInputBorder(),
                              isDense: true,
                            ),
                          ),
                        ),
                        if (isVariableThick) ...[
                          const SizedBox(width: 8),
                          Expanded(
                            child: TextField(
                              controller: thickEndCtrl,
                              keyboardType:
                                  const TextInputType.numberWithOptions(
                                      decimal: true),
                              decoration: const InputDecoration(
                                labelText: 'Spessore fine (m)',
                                border: OutlineInputBorder(),
                                isDense: true,
                              ),
                            ),
                          ),
                        ],
                        const SizedBox(width: 8),
                        Expanded(
                          child: TextField(
                            controller: tolCtrl,
                            keyboardType: TextInputType.number,
                            decoration: const InputDecoration(
                              labelText: 'Tolleranza (mm)',
                              border: OutlineInputBorder(),
                              isDense: true,
                            ),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 8),
                    TextField(
                      controller: notesCtrl,
                      maxLines: 2,
                      decoration: const InputDecoration(
                        labelText: 'Note parete',
                        border: OutlineInputBorder(),
                        isDense: true,
                      ),
                    ),
                    const SizedBox(height: 10),
                    const Text(
                      'Foto display DISTO (totale parete)',
                      style: TextStyle(
                          fontSize: 11.5, fontWeight: FontWeight.w700),
                    ),
                    const SizedBox(height: 6),
                    Wrap(
                      spacing: 6,
                      runSpacing: 6,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: [
                        if (hasImg)
                          InkWell(
                            onTap: () => showPhotoPreviewModal(
                              ctx,
                              imagePath: totalImgPath!,
                              title: 'Parete ${wall.code} (${room.name})',
                            ),
                            child: ClipRRect(
                              borderRadius: BorderRadius.circular(6),
                              child: Image.file(
                                File(totalImgPath!),
                                width: 44,
                                height: 44,
                                fit: BoxFit.cover,
                              ),
                            ),
                          ),
                        OutlinedButton.icon(
                          onPressed: readingOcr
                              ? null
                              : () => pickTotalPhoto(ImageSource.camera),
                          icon: const Icon(Icons.camera_alt_outlined, size: 14),
                          label: const Text('Camera',
                              style: TextStyle(fontSize: 11)),
                        ),
                        OutlinedButton.icon(
                          onPressed: readingOcr
                              ? null
                              : () => pickTotalPhoto(ImageSource.gallery),
                          icon: const Icon(Icons.photo_library_outlined,
                              size: 14),
                          label: const Text('Galleria',
                              style: TextStyle(fontSize: 11)),
                        ),
                        if (hasImg) ...[
                          OutlinedButton.icon(
                            onPressed: readingOcr
                                ? null
                                : () async {
                                    setLocal(() => readingOcr = true);
                                    try {
                                      final res = await DistoOcrService.instance
                                          .readMeasure(
                                        totalImgPath!,
                                        model: widget.activeProject.distoModel,
                                      );
                                      if (res.measure != null &&
                                          res.measure!.isNotEmpty) {
                                        final clean = sanitizeDistoMeasureInput(
                                            res.measure!);
                                        if (clean.isNotEmpty && ctx.mounted) {
                                          totalCtrl.text = clean;
                                        }
                                      }
                                    } finally {
                                      if (ctx.mounted) {
                                        setLocal(() => readingOcr = false);
                                      }
                                    }
                                  },
                            icon: const Icon(Icons.document_scanner_outlined,
                                size: 14),
                            label: const Text('OCR',
                                style: TextStyle(fontSize: 11)),
                          ),
                          IconButton(
                            visualDensity: VisualDensity.compact,
                            tooltip: 'Rimuovi foto',
                            onPressed: () =>
                                setLocal(() => totalImgPath = null),
                            icon: const Icon(Icons.delete_outline,
                                size: 18, color: Color(0xFFDC2626)),
                          ),
                        ],
                        if (readingOcr)
                          const SizedBox(
                            width: 16,
                            height: 16,
                            child: CircularProgressIndicator(
                                strokeWidth: 2, color: Color(0xFFEA580C)),
                          ),
                      ],
                    ),
                  ],
                ),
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
          );
        },
      ),
    );

    final nextStartThick = sanitizeDistoMeasureInput(thickCtrl.text);
    final nextEndThick = sanitizeDistoMeasureInput(thickEndCtrl.text);
    final effStart = nextStartThick.isEmpty ? wall.thicknessM : nextStartThick;
    final nextWall = wall.copyWith(
      totalLengthM: sanitizeDistoMeasureInput(totalCtrl.text),
      thicknessM: effStart,
      endThicknessM: isVariableThick
          ? (nextEndThick.isEmpty ? effStart : nextEndThick)
          : null,
      clearEndThicknessM: !isVariableThick ||
          (parseNumericMeasureM(nextEndThick) != null &&
              parseNumericMeasureM(effStart) != null &&
              (parseNumericMeasureM(nextEndThick)! -
                          parseNumericMeasureM(effStart)!)
                      .abs() <=
                  1e-4),
      toleranceMm: int.tryParse(tolCtrl.text.trim()) ?? wall.toleranceMm,
      notes: notesCtrl.text.trim(),
      totalScreenImgPath: totalImgPath,
      clearTotalScreenImgPath: totalImgPath == null,
    );
    Future<void>.delayed(const Duration(milliseconds: 350), () {
      totalCtrl.dispose();
      thickCtrl.dispose();
      thickEndCtrl.dispose();
      tolCtrl.dispose();
      notesCtrl.dispose();
    });

    if (!mounted) return;
    if (action == 'OPEN_CAPTURE') {
      widget.onEditInternalRoom?.call(room.id, wallId: wall.id);
    } else if (action == 'SAVE') {
      final nextWalls = room.walls
          .map((w) => w.id == wall.id ? nextWall : w)
          .toList();
      _updateInternalRoom(room.copyWith(walls: nextWalls));
    }
  }

  Future<void> _openEditInternalOpeningDialog(
    InternalRoom room,
    InternalWall wall,
    WallOpening opening,
  ) async {
    if (!await _ensureUnlockedForInternal('modificare questo serramento')) return;
    if (!mounted) return;

    OpeningKind kind = opening.kind;
    OpeningHingeSide hingeSide = opening.hingeSide;
    OpeningSwingSide swingSide = opening.swingSide;
    WallOpening draftOp = opening;
    final labelCtrl = TextEditingController(text: opening.label);
    final offsetCtrl =
        TextEditingController(text: opening.offsetM.toStringAsFixed(2));
    final widthCtrl = TextEditingController(text: opening.widthM);
    final heightCtrl = TextEditingController(text: opening.heightM);
    final sillCtrl = TextEditingController(text: opening.sillHeightM);

    final action = await showDialog<String>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setLocal) => AlertDialog(
          title: Text('Modifica serramento ${opening.label} (${wall.code})'),
          content: SizedBox(
            width: 390,
            child: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Wrap(
                    spacing: 6,
                    children: [
                      ChoiceChip(
                        label: const Text('Porta'),
                        selected: kind == OpeningKind.porta,
                        onSelected: (_) =>
                            setLocal(() => kind = OpeningKind.porta),
                      ),
                      ChoiceChip(
                        label: const Text('Finestra'),
                        selected: kind == OpeningKind.finestra,
                        onSelected: (_) =>
                            setLocal(() => kind = OpeningKind.finestra),
                      ),
                    ],
                  ),
                  const SizedBox(height: 8),
                  Row(
                    children: [
                      Expanded(
                        child: TextField(
                          controller: labelCtrl,
                          decoration: const InputDecoration(
                            labelText: 'Sigla',
                            border: OutlineInputBorder(),
                            isDense: true,
                          ),
                        ),
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: TextField(
                          controller: offsetCtrl,
                          keyboardType: const TextInputType.numberWithOptions(
                              decimal: true),
                          decoration: const InputDecoration(
                            labelText: 'Offset da inizio (m)',
                            border: OutlineInputBorder(),
                            isDense: true,
                          ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 8),
                  Row(
                    children: [
                      Expanded(
                        child: TextField(
                          controller: widthCtrl,
                          keyboardType: const TextInputType.numberWithOptions(
                              decimal: true),
                          decoration: const InputDecoration(
                            labelText: 'Larghezza (m)',
                            border: OutlineInputBorder(),
                            isDense: true,
                          ),
                        ),
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: TextField(
                          controller: heightCtrl,
                          keyboardType: const TextInputType.numberWithOptions(
                              decimal: true),
                          decoration: const InputDecoration(
                            labelText: 'Altezza (m)',
                            border: OutlineInputBorder(),
                            isDense: true,
                          ),
                        ),
                      ),
                    ],
                  ),
                  if (kind == OpeningKind.finestra) ...[
                    const SizedBox(height: 8),
                    TextField(
                      controller: sillCtrl,
                      keyboardType:
                          const TextInputType.numberWithOptions(decimal: true),
                      decoration: const InputDecoration(
                        labelText: 'Altezza parapetto (m)',
                        border: OutlineInputBorder(),
                        isDense: true,
                      ),
                    ),
                  ],
                  const SizedBox(height: 8),
                  Wrap(
                    spacing: 6,
                    runSpacing: 4,
                    children: [
                      ChoiceChip(
                        visualDensity: VisualDensity.compact,
                        label: const Text('Cern. SX'),
                        selected: hingeSide == OpeningHingeSide.left,
                        onSelected: (_) =>
                            setLocal(() => hingeSide = OpeningHingeSide.left),
                      ),
                      ChoiceChip(
                        visualDensity: VisualDensity.compact,
                        label: const Text('Cern. DX'),
                        selected: hingeSide == OpeningHingeSide.right,
                        onSelected: (_) =>
                            setLocal(() => hingeSide = OpeningHingeSide.right),
                      ),
                      ChoiceChip(
                        visualDensity: VisualDensity.compact,
                        label: const Text('Apert. Int.'),
                        selected: swingSide == OpeningSwingSide.inward,
                        onSelected: (_) =>
                            setLocal(() => swingSide = OpeningSwingSide.inward),
                      ),
                      ChoiceChip(
                        visualDensity: VisualDensity.compact,
                        label: const Text('Apert. Est.'),
                        selected: swingSide == OpeningSwingSide.outward,
                        onSelected: (_) =>
                            setLocal(() => swingSide = OpeningSwingSide.outward),
                      ),
                    ],
                  ),
                  const SizedBox(height: 10),
                  Row(
                    children: [
                      Expanded(
                        child: FilledButton.tonalIcon(
                          style: FilledButton.styleFrom(
                            visualDensity: VisualDensity.compact,
                          ),
                          onPressed: () async {
                            final res = await showDialog<WallOpening>(
                              context: ctx,
                              builder: (_) => OpeningDetailPhotoModal(
                                opening: draftOp,
                                wallCode: wall.code,
                                distoModel: widget.activeProject.distoModel,
                              ),
                            );
                            if (res != null && ctx.mounted) {
                              setLocal(() => draftOp = res);
                            }
                          },
                          icon: const Icon(Icons.photo_camera_outlined, size: 15),
                          label: Text(
                            draftOp.hasDetailPhoto
                                ? 'Foto (${draftOp.photoQuotes.length} quote)'
                                : 'Foto & Quote',
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(fontSize: 11.5),
                          ),
                        ),
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: FilledButton.tonalIcon(
                          style: FilledButton.styleFrom(
                            visualDensity: VisualDensity.compact,
                          ),
                          onPressed: () async {
                            final res = await showDialog<OpeningJambProfile>(
                              context: ctx,
                              builder: (_) => OpeningJambGridModal(
                                opening: draftOp,
                                wallCode: wall.code,
                                distoModel: widget.activeProject.distoModel,
                                availableTemplates: collectJambTemplates(
                                  widget.activeProject.internalData,
                                  excludeOpeningId: draftOp.id,
                                ),
                              ),
                            );
                            if (res != null && ctx.mounted) {
                              setLocal(
                                () => draftOp = draftOp.copyWith(
                                  jambProfile: res,
                                  clearJambProfile: !res.isNotEmpty,
                                ),
                              );
                            }
                          },
                          icon: const Icon(Icons.grid_on, size: 15),
                          label: Text(
                            draftOp.hasJambProfile
                                ? 'SPALLA LUCI (${draftOp.jambProfile!.leftVertices.length}+${draftOp.jambProfile!.rightVertices.length})'
                                : 'SPALLA LUCI',
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(fontSize: 11.5),
                          ),
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(ctx).pop('DELETE'),
              style: TextButton.styleFrom(
                foregroundColor: const Color(0xFFDC2626),
              ),
              child: const Text('Elimina'),
            ),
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

    final nextOp = draftOp.copyWith(
      kind: kind,
      label: labelCtrl.text.trim().isEmpty
          ? opening.label
          : labelCtrl.text.trim(),
      offsetM: (double.tryParse(offsetCtrl.text.trim().replaceAll(',', '.')) ??
              opening.offsetM)
          .clamp(0.0, 999.0),
      widthM: sanitizeDistoMeasureInput(widthCtrl.text).isEmpty
          ? opening.widthM
          : sanitizeDistoMeasureInput(widthCtrl.text),
      heightM: sanitizeDistoMeasureInput(heightCtrl.text).isEmpty
          ? opening.heightM
          : sanitizeDistoMeasureInput(heightCtrl.text),
      sillHeightM: kind == OpeningKind.porta
          ? '0.00'
          : (sanitizeDistoMeasureInput(sillCtrl.text).isEmpty
              ? opening.sillHeightM
              : sanitizeDistoMeasureInput(sillCtrl.text)),
      hingeSide: hingeSide,
      swingSide: swingSide,
    );
    Future<void>.delayed(const Duration(milliseconds: 350), () {
      labelCtrl.dispose();
      offsetCtrl.dispose();
      widthCtrl.dispose();
      heightCtrl.dispose();
      sillCtrl.dispose();
    });

    if (!mounted) return;
    if (action == 'DELETE') {
      final nextWalls = room.walls.map((w) {
        if (w.id != wall.id) return w;
        final updated = w.copyWith(
          openings: w.openings.where((o) => o.id != opening.id).toList(),
        );
        return updated.copyWith(
          segments: syncWallSegmentsFromOpenings(updated),
        );
      }).toList();
      _updateInternalRoom(room.copyWith(walls: nextWalls));
    } else if (action == 'SAVE') {
      final nextWalls = room.walls.map((w) {
        if (w.id != wall.id) return w;
        final updated = w.copyWith(
          openings:
              w.openings.map((o) => o.id == opening.id ? nextOp : o).toList(),
        );
        return updated.copyWith(
          segments: syncWallSegmentsFromOpenings(updated),
        );
      }).toList();
      _updateInternalRoom(room.copyWith(walls: nextWalls));
    }
  }

  Future<void> _openEditInternalDiagonalDialog(
    InternalRoom room,
    RoomDiagonal diag,
  ) async {
    if (!await _ensureUnlockedForInternal('modificare questa diagonale')) return;
    if (!mounted) return;

    final lenCtrl = TextEditingController(text: diag.lengthM);
    final notesCtrl = TextEditingController(text: diag.notes);
    String? imgPath = diag.screenImgPath;
    bool readingOcr = false;

    final action = await showDialog<String>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setLocal) {
          final hasImg = imgPath != null &&
              imgPath!.isNotEmpty &&
              File(imgPath!).existsSync();

          Future<void> pickPhoto(ImageSource src) async {
            final picked = await pickSurveyImage(
              _picker,
              preferredSource: src,
              imageQuality: 88,
            );
            if (picked == null || !ctx.mounted) return;
            setLocal(() {
              imgPath = picked.path;
              readingOcr = true;
            });
            try {
              final res = await DistoOcrService.instance.readMeasure(
                picked.path,
                model: widget.activeProject.distoModel,
              );
              if (res.measure != null && res.measure!.isNotEmpty) {
                final clean = sanitizeDistoMeasureInput(res.measure!);
                if (clean.isNotEmpty && ctx.mounted) {
                  lenCtrl.text = clean;
                }
              }
            } finally {
              if (ctx.mounted) setLocal(() => readingOcr = false);
            }
          }

          return AlertDialog(
            title: Text('Diagonale ${diag.code} (${room.name})'),
            content: SizedBox(
              width: 390,
              child: SingleChildScrollView(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    TextField(
                      controller: lenCtrl,
                      keyboardType:
                          const TextInputType.numberWithOptions(decimal: true),
                      decoration: const InputDecoration(
                        labelText: 'Lunghezza diagonale (m)',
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
                    Wrap(
                      spacing: 6,
                      runSpacing: 6,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: [
                        if (hasImg)
                          InkWell(
                            onTap: () => showPhotoPreviewModal(
                              ctx,
                              imagePath: imgPath!,
                              title: 'Diagonale ${diag.code} (${room.name})',
                            ),
                            child: ClipRRect(
                              borderRadius: BorderRadius.circular(6),
                              child: Image.file(
                                File(imgPath!),
                                width: 44,
                                height: 44,
                                fit: BoxFit.cover,
                              ),
                            ),
                          ),
                        OutlinedButton.icon(
                          onPressed: readingOcr
                              ? null
                              : () => pickPhoto(ImageSource.camera),
                          icon: const Icon(Icons.camera_alt_outlined, size: 14),
                          label: const Text('Camera',
                              style: TextStyle(fontSize: 11)),
                        ),
                        OutlinedButton.icon(
                          onPressed: readingOcr
                              ? null
                              : () => pickPhoto(ImageSource.gallery),
                          icon: const Icon(Icons.photo_library_outlined,
                              size: 14),
                          label: const Text('Galleria',
                              style: TextStyle(fontSize: 11)),
                        ),
                        if (hasImg) ...[
                          OutlinedButton.icon(
                            onPressed: readingOcr
                                ? null
                                : () async {
                                    setLocal(() => readingOcr = true);
                                    try {
                                      final res = await DistoOcrService.instance
                                          .readMeasure(
                                        imgPath!,
                                        model: widget.activeProject.distoModel,
                                      );
                                      if (res.measure != null &&
                                          res.measure!.isNotEmpty) {
                                        final clean = sanitizeDistoMeasureInput(
                                            res.measure!);
                                        if (clean.isNotEmpty && ctx.mounted) {
                                          lenCtrl.text = clean;
                                        }
                                      }
                                    } finally {
                                      if (ctx.mounted) {
                                        setLocal(() => readingOcr = false);
                                      }
                                    }
                                  },
                            icon: const Icon(Icons.document_scanner_outlined,
                                size: 14),
                            label: const Text('OCR',
                                style: TextStyle(fontSize: 11)),
                          ),
                          IconButton(
                            visualDensity: VisualDensity.compact,
                            onPressed: () => setLocal(() => imgPath = null),
                            icon: const Icon(Icons.delete_outline,
                                size: 18, color: Color(0xFFDC2626)),
                          ),
                        ],
                        if (readingOcr)
                          const SizedBox(
                            width: 16,
                            height: 16,
                            child: CircularProgressIndicator(
                                strokeWidth: 2, color: Color(0xFFEA580C)),
                          ),
                      ],
                    ),
                  ],
                ),
              ),
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.of(ctx).pop('DELETE'),
                style: TextButton.styleFrom(
                    foregroundColor: const Color(0xFFDC2626)),
                child: const Text('Elimina'),
              ),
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
          );
        },
      ),
    );

    final nextDiag = diag.copyWith(
      lengthM: sanitizeDistoMeasureInput(lenCtrl.text),
      notes: notesCtrl.text.trim(),
      screenImgPath: imgPath,
      clearScreenImgPath: imgPath == null,
      timestampMillis: DateTime.now().millisecondsSinceEpoch,
    );
    Future<void>.delayed(const Duration(milliseconds: 350), () {
      lenCtrl.dispose();
      notesCtrl.dispose();
    });

    if (!mounted) return;
    if (action == 'DELETE') {
      _updateInternalRoom(room.copyWith(
        diagonals: room.diagonals.where((d) => d.id != diag.id).toList(),
      ));
    } else if (action == 'SAVE') {
      _updateInternalRoom(room.copyWith(
        diagonals: room.diagonals
            .map((d) => d.id == diag.id ? nextDiag : d)
            .toList(),
      ));
    }
  }

  Future<void> _openEditPassageDialog({RoomPassage? existing}) async {
    if (!await _ensureUnlockedForInternal('modificare i collegamenti')) return;
    if (!mounted) return;

    final data =
        widget.activeProject.internalData ?? createDefaultInternalData();
    if (data.rooms.length < 2) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Servono almeno 2 vani per creare un collegamento.'),
        ),
      );
      return;
    }

    String fromId = existing?.fromRoomId ?? data.rooms.first.id;
    String toId = existing?.toRoomId ??
        data.rooms.firstWhere((r) => r.id != fromId, orElse: () => data.rooms.last).id;
    final labelCtrl =
        TextEditingController(text: existing?.openingLabel ?? 'Porta');
    final thickCtrl =
        TextEditingController(text: existing?.wallThicknessM ?? '0.15');
    final notesCtrl = TextEditingController(text: existing?.notes ?? '');

    final action = await showDialog<String>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setLocal) => AlertDialog(
          title: Text(existing == null
              ? 'Nuovo collegamento tra vani'
              : 'Modifica collegamento'),
          content: SizedBox(
            width: 390,
            child: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  DropdownButtonFormField<String>(
                    initialValue: data.rooms.any((r) => r.id == fromId)
                        ? fromId
                        : data.rooms.first.id,
                    decoration: const InputDecoration(
                      labelText: 'Da vano',
                      border: OutlineInputBorder(),
                      isDense: true,
                    ),
                    items: data.rooms
                        .map((r) => DropdownMenuItem(
                              value: r.id,
                              child: Text(r.name),
                            ))
                        .toList(),
                    onChanged: (v) {
                      if (v != null) setLocal(() => fromId = v);
                    },
                  ),
                  const SizedBox(height: 8),
                  DropdownButtonFormField<String>(
                    initialValue: data.rooms.any((r) => r.id == toId)
                        ? toId
                        : data.rooms.last.id,
                    decoration: const InputDecoration(
                      labelText: 'A vano',
                      border: OutlineInputBorder(),
                      isDense: true,
                    ),
                    items: data.rooms
                        .map((r) => DropdownMenuItem(
                              value: r.id,
                              child: Text(r.name),
                            ))
                        .toList(),
                    onChanged: (v) {
                      if (v != null) setLocal(() => toId = v);
                    },
                  ),
                  const SizedBox(height: 8),
                  TextField(
                    controller: labelCtrl,
                    decoration: const InputDecoration(
                      labelText: 'Tipo / etichetta apertura',
                      border: OutlineInputBorder(),
                      isDense: true,
                    ),
                  ),
                  const SizedBox(height: 8),
                  TextField(
                    controller: thickCtrl,
                    keyboardType:
                        const TextInputType.numberWithOptions(decimal: true),
                    decoration: const InputDecoration(
                      labelText: 'Spessore muro (m)',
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
                ],
              ),
            ),
          ),
          actions: [
            if (existing != null)
              TextButton(
                onPressed: () => Navigator.of(ctx).pop('DELETE'),
                style: TextButton.styleFrom(
                    foregroundColor: const Color(0xFFDC2626)),
                child: const Text('Elimina'),
              ),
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

    final nextLabel = labelCtrl.text.trim().isEmpty
        ? 'Porta'
        : labelCtrl.text.trim();
    final nextThick = sanitizeDistoMeasureInput(thickCtrl.text);
    final nextNotes = notesCtrl.text.trim();
    Future<void>.delayed(const Duration(milliseconds: 350), () {
      labelCtrl.dispose();
      thickCtrl.dispose();
      notesCtrl.dispose();
    });

    if (!mounted) return;
    if (action == 'DELETE' && existing != null) {
      widget.onChangeInternalData?.call(
        data.copyWith(
          passages: data.passages.where((p) => p.id != existing.id).toList(),
        ),
      );
    } else if (action == 'SAVE') {
      final fromRoom = data.rooms.cast<InternalRoom?>().firstWhere(
            (r) => r?.id == fromId,
            orElse: () => null,
          );
      final passage = RoomPassage(
        id: existing?.id ?? 'psg_${DateTime.now().millisecondsSinceEpoch}',
        floorId: fromRoom?.floorId ?? existing?.floorId ?? data.floors.first.id,
        fromRoomId: fromId,
        toRoomId: toId,
        openingLabel: nextLabel,
        wallThicknessM: nextThick.isEmpty ? '0.15' : nextThick,
        notes: nextNotes,
        timestampMillis: DateTime.now().millisecondsSinceEpoch,
      );
      final nextPassages = existing == null
          ? [...data.passages, passage]
          : data.passages
              .map((p) => p.id == existing.id ? passage : p)
              .toList();
      widget.onChangeInternalData?.call(data.copyWith(passages: nextPassages));
    }
  }

  Future<void> _openEditQuoteDialog(FloorPlanQuote quote) async {
    if (!await _ensureUnlockedForInternal('modificare questa quota')) return;
    if (!mounted) return;

    final data =
        widget.activeProject.internalData ?? createDefaultInternalData();
    final labelCtrl = TextEditingController(text: quote.labelOverride ?? '');
    final action = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Modifica quota planimetria'),
        content: TextField(
          controller: labelCtrl,
          decoration: InputDecoration(
            labelText: 'Etichetta personalizzata (vuoto = ${quote.distanceM.toStringAsFixed(2)} m)',
            border: const OutlineInputBorder(),
            isDense: true,
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop('DELETE'),
            style: TextButton.styleFrom(
                foregroundColor: const Color(0xFFDC2626)),
            child: const Text('Elimina'),
          ),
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
    );
    final nextOv = labelCtrl.text.trim();
    Future<void>.delayed(const Duration(milliseconds: 350), labelCtrl.dispose);
    if (!mounted) return;
    if (action == 'DELETE') {
      widget.onChangeInternalData?.call(
        data.copyWith(
          quotes: data.quotes.where((q) => q.id != quote.id).toList(),
        ),
      );
    } else if (action == 'SAVE') {
      widget.onChangeInternalData?.call(
        data.copyWith(
          quotes: data.quotes
              .map((q) => q.id == quote.id
                  ? q.copyWith(
                      labelOverride: nextOv.isEmpty ? null : nextOv,
                      clearLabelOverride: nextOv.isEmpty,
                    )
                  : q)
              .toList(),
        ),
      );
    }
  }

  Future<void> _editPointPlanMarker(SurveyPoint pt) async {
    final planPath = widget.activeProject.getPlanImgPath(pt.planIndex);
    final planLabel = widget.activeProject.getPlanLabel(pt.planIndex);
    if (planPath == null || !File(planPath).existsSync()) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
              'Carica prima "$planLabel" dalla sezione Acquisizione (Planimetria) o da "Dati" in alto.'),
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

  Future<bool> _promptUnlockProject(String actionLabel) async {
    if (widget.onUnlockProject == null) return false;
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Progetto chiuso'),
        content: Text(
          'Questo progetto è chiuso. Vuoi riaprirlo ora per $actionLabel?',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: const Text('Annulla'),
          ),
          FilledButton.icon(
            style: FilledButton.styleFrom(
              backgroundColor: const Color(0xFFDC2626),
            ),
            onPressed: () => Navigator.of(ctx).pop(true),
            icon: const Icon(Icons.lock_open, size: 16),
            label: const Text('Riapri e modifica'),
          ),
        ],
      ),
    );
    if (ok != true || !mounted) return false;
    widget.onUnlockProject!();
    return true;
  }

  Future<void> _openEditPointDialog(SurveyPoint pt) async {
    if (widget.activeProject.status == ProjectStatus.closed) {
      final unlocked = await _promptUnlockProject('modificare questo punto');
      if (!unlocked || !mounted) return;
    }

    final measureCtrl = TextEditingController(text: pt.measure);
    final fromCtrl = TextEditingController(text: pt.fromPoint);
    final toCtrl = TextEditingController(text: pt.toPoint);
    final notesCtrl = TextEditingController(text: pt.notes);
    DistoModel distoModel = pt.distoModel;
    String? screenImgPath = pt.screenImgPath;
    int planIdx = pt.planIndex;
    CrosshairParams? pParams = pt.planParams;
    CrosshairParams? pFromParams = pt.planFromParams;
    String? refDaImgPath = pt.refDaImgPath;
    String? refDaRawPath = pt.refDaRawPath;
    CrosshairParams refDaParams = pt.refDaParams;
    String? refAImgPath = pt.refAImgPath;
    String? refARawPath = pt.refARawPath;
    CrosshairParams refAParams = pt.refAParams;
    bool readingOcr = false;

    final defaultSrc = widget.photoSource == PhotoSource.gallery
        ? ImageSource.gallery
        : ImageSource.camera;

    final action = await showDialog<String>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setLocal) {
          final hasScreenImg = screenImgPath != null &&
              screenImgPath!.isNotEmpty &&
              File(screenImgPath!).existsSync();
          final hasRefDa = refDaImgPath != null &&
              refDaImgPath!.isNotEmpty &&
              File(refDaImgPath!).existsSync();
          final hasRefA = refAImgPath != null &&
              refAImgPath!.isNotEmpty &&
              File(refAImgPath!).existsSync();
          final selectedPlanPath = widget.activeProject.getPlanImgPath(planIdx);
          final hasSelectedPlan = selectedPlanPath != null &&
              selectedPlanPath.isNotEmpty &&
              File(selectedPlanPath).existsSync();
          final availableIndices = <int>{
            for (final p in widget.activeProject.activePlans) p.index,
            planIdx,
          }.toList()
            ..sort();

          Future<void> pickScreen(ImageSource src) async {
            final picked = await pickSurveyImage(
              _picker,
              preferredSource: src,
              imageQuality: 88,
            );
            if (picked == null || !ctx.mounted) return;
            setLocal(() {
              screenImgPath = picked.path;
              readingOcr = true;
            });
            try {
              final res = await DistoOcrService.instance.readMeasure(
                picked.path,
                model: distoModel,
              );
              if (res.measure != null && res.measure!.isNotEmpty) {
                final clean = sanitizeDistoMeasureInput(res.measure!);
                if (clean.isNotEmpty && ctx.mounted) {
                  measureCtrl.text = clean;
                }
              }
            } finally {
              if (ctx.mounted) setLocal(() => readingOcr = false);
            }
          }

          Future<void> captureRefWithLiveCrosshair({required bool isDa}) async {
            final ptLabel = isDa ? fromCtrl.text.trim() : toCtrl.text.trim();
            final measLabel = formatMeasureQuotaLabel(measureCtrl.text);
            final initial = isDa ? refDaParams : refAParams;
            final res = await showLiveCameraCrosshairModal(
              ctx,
              initialParams: initial,
              isDa: isDa,
              toPointLabel: toCtrl.text.trim(),
              pointLabel: ptLabel,
              measureLabel: measLabel,
            );
            if (res == null || !ctx.mounted) return;
            setLocal(() {
              if (isDa) {
                refDaRawPath = res.rawImgPath;
                refDaImgPath = res.hasPinBurned
                    ? res.burnedImgPath
                    : res.rawImgPath;
                refDaParams = res.params;
              } else {
                refARawPath = res.rawImgPath;
                refAImgPath = res.hasPinBurned
                    ? res.burnedImgPath
                    : res.rawImgPath;
                refAParams = res.params;
              }
            });
          }

          Future<void> pickRefFromGallery({required bool isDa}) async {
            final picked = await pickSurveyImage(
              _picker,
              preferredSource: ImageSource.gallery,
              imageQuality: 90,
            );
            if (picked == null || !ctx.mounted) return;
            setLocal(() {
              if (isDa) {
                refDaRawPath = picked.path;
                refDaImgPath = picked.path;
                refDaParams = CrosshairParams.defaults;
              } else {
                refARawPath = picked.path;
                refAImgPath = picked.path;
                refAParams = CrosshairParams.defaults;
              }
            });
          }

          return AlertDialog(
            title: const Text('Modifica completa punto'),
            content: SizedBox(
              width: 440,
              child: SingleChildScrollView(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    if (widget.onEditPointInCapture != null) ...[
                      OutlinedButton.icon(
                        onPressed: () => Navigator.of(ctx).pop('OPEN_CAPTURE'),
                        icon: const Icon(Icons.open_in_new, size: 16),
                        label: const Text(
                          'Apri nel modulo Acquisizione',
                          style: TextStyle(fontSize: 12),
                        ),
                      ),
                      const SizedBox(height: 10),
                    ],
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        const Text(
                          'Strumento DISTO',
                          style: TextStyle(
                              fontSize: 11.5, fontWeight: FontWeight.w700),
                        ),
                        DistoModelToggle(
                          selectedModel: distoModel,
                          disabled: readingOcr,
                          onChanged: (m) => setLocal(() => distoModel = m),
                        ),
                      ],
                    ),
                    const SizedBox(height: 10),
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
                    // 1. Foto dello schermo
                    Container(
                      padding: const EdgeInsets.all(8),
                      decoration: BoxDecoration(
                        border: Border.all(
                            color: Colors.grey.withAlpha(90)),
                        borderRadius: BorderRadius.circular(10),
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            children: [
                              const Expanded(
                                child: Text(
                                  'Foto dello schermo',
                                  style: TextStyle(
                                      fontSize: 11.5,
                                      fontWeight: FontWeight.w700),
                                ),
                              ),
                              if (readingOcr)
                                const SizedBox(
                                  width: 14,
                                  height: 14,
                                  child: CircularProgressIndicator(
                                    strokeWidth: 2,
                                    color: Color(0xFFEA580C),
                                  ),
                                ),
                            ],
                          ),
                          const SizedBox(height: 6),
                          Wrap(
                            spacing: 6,
                            runSpacing: 6,
                            crossAxisAlignment: WrapCrossAlignment.center,
                            children: [
                              if (hasScreenImg)
                                InkWell(
                                  onTap: () => showPhotoPreviewModal(
                                    ctx,
                                    imagePath: screenImgPath!,
                                    title: 'Foto schermo DISTO',
                                  ),
                                  child: ClipRRect(
                                    borderRadius: BorderRadius.circular(6),
                                    child: Image.file(
                                      File(screenImgPath!),
                                      width: 44,
                                      height: 44,
                                      fit: BoxFit.cover,
                                    ),
                                  ),
                                ),
                              OutlinedButton.icon(
                                onPressed: () => pickScreen(defaultSrc),
                                icon: Icon(
                                  defaultSrc == ImageSource.gallery
                                      ? Icons.photo_library_outlined
                                      : Icons.camera_alt_outlined,
                                  size: 14,
                                ),
                                label: Text(
                                  hasScreenImg ? 'Sostituisci' : 'Foto',
                                  style: const TextStyle(fontSize: 11),
                                ),
                              ),
                              OutlinedButton.icon(
                                onPressed: () => pickScreen(
                                  defaultSrc == ImageSource.gallery
                                      ? ImageSource.camera
                                      : ImageSource.gallery,
                                ),
                                icon: Icon(
                                  defaultSrc == ImageSource.gallery
                                      ? Icons.camera_alt_outlined
                                      : Icons.photo_library_outlined,
                                  size: 14,
                                ),
                                label: Text(
                                  defaultSrc == ImageSource.gallery
                                      ? 'Camera'
                                      : 'Galleria',
                                  style: const TextStyle(fontSize: 11),
                                ),
                              ),
                              if (hasScreenImg) ...[
                                OutlinedButton.icon(
                                  onPressed: readingOcr
                                      ? null
                                      : () async {
                                          setLocal(() => readingOcr = true);
                                          try {
                                            final res = await DistoOcrService
                                                .instance
                                                .readMeasure(
                                              screenImgPath!,
                                              model: distoModel,
                                            );
                                            if (res.measure != null &&
                                                res.measure!.isNotEmpty) {
                                              final clean =
                                                  sanitizeDistoMeasureInput(
                                                      res.measure!);
                                              if (clean.isNotEmpty &&
                                                  ctx.mounted) {
                                                measureCtrl.text = clean;
                                              }
                                            }
                                          } finally {
                                            if (ctx.mounted) {
                                              setLocal(() => readingOcr = false);
                                            }
                                          }
                                        },
                                  icon: const Icon(Icons.document_scanner_outlined,
                                      size: 14),
                                  label: const Text('OCR',
                                      style: TextStyle(fontSize: 11)),
                                ),
                                IconButton(
                                  visualDensity: VisualDensity.compact,
                                  tooltip: 'Rimuovi foto schermo',
                                  onPressed: () =>
                                      setLocal(() => screenImgPath = null),
                                  icon: const Icon(Icons.delete_outline,
                                      size: 18, color: Color(0xFFDC2626)),
                                ),
                              ],
                            ],
                          ),
                        ],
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
                    // Planimetria
                    Container(
                      padding: const EdgeInsets.all(8),
                      decoration: BoxDecoration(
                        border: Border.all(color: Colors.grey.withAlpha(90)),
                        borderRadius: BorderRadius.circular(10),
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          const Text(
                            'Planimetria',
                            style: TextStyle(
                                fontSize: 11.5, fontWeight: FontWeight.w700),
                          ),
                          const SizedBox(height: 6),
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
                            runSpacing: 6,
                            children: [
                              FilledButton.tonalIcon(
                                onPressed: hasSelectedPlan
                                    ? () => Navigator.of(ctx).pop('PLAN')
                                    : null,
                                icon: const Icon(Icons.gps_fixed, size: 15),
                                label: Text(
                                  (pParams != null || pFromParams != null)
                                      ? 'Modifica pin'
                                      : 'Posiziona pin',
                                  style: const TextStyle(fontSize: 11.5),
                                ),
                              ),
                              if (pParams != null || pFromParams != null)
                                OutlinedButton.icon(
                                  onPressed: () => setLocal(() {
                                    pParams = null;
                                    pFromParams = null;
                                  }),
                                  icon: const Icon(Icons.clear,
                                      size: 14, color: Color(0xFFDC2626)),
                                  label: const Text('Rimuovi pin',
                                      style: TextStyle(
                                          fontSize: 11.5,
                                          color: Color(0xFFDC2626))),
                                ),
                              if (!hasSelectedPlan &&
                                  widget.onCapturePlan != null)
                                OutlinedButton.icon(
                                  onPressed: () =>
                                      Navigator.of(ctx).pop('ADD_PLAN'),
                                  icon: const Icon(Icons.add_photo_alternate_outlined,
                                      size: 15),
                                  label: const Text('Carica planimetria',
                                      style: TextStyle(fontSize: 11.5)),
                                ),
                            ],
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 8),
                    // Rif. DA
                    Container(
                      padding: const EdgeInsets.all(8),
                      decoration: BoxDecoration(
                        border: Border.all(color: Colors.grey.withAlpha(90)),
                        borderRadius: BorderRadius.circular(10),
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          const Text(
                            'Rif. DA',
                            style: TextStyle(
                                fontSize: 11.5, fontWeight: FontWeight.w700),
                          ),
                          if (hasRefDa &&
                              !_hasBurnedPin(refDaImgPath, refDaRawPath))
                            const Padding(
                              padding: EdgeInsets.only(top: 2),
                              child: Text(
                                'Nessun reticolo · tocca "Metti pin"',
                                style: TextStyle(
                                  fontSize: 10.5,
                                  color: Color(0xFFEA580C),
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                            ),
                          const SizedBox(height: 6),
                          Wrap(
                            spacing: 6,
                            runSpacing: 6,
                            crossAxisAlignment: WrapCrossAlignment.center,
                            children: [
                              if (hasRefDa)
                                InkWell(
                                  onTap: () => showPhotoPreviewModal(
                                    ctx,
                                    imagePath: refDaImgPath!,
                                    title: 'Rif. DA',
                                  ),
                                  child: ClipRRect(
                                    borderRadius: BorderRadius.circular(6),
                                    child: Image.file(
                                      File(refDaImgPath!),
                                      width: 44,
                                      height: 44,
                                      fit: BoxFit.cover,
                                    ),
                                  ),
                                ),
                              OutlinedButton.icon(
                                onPressed: () =>
                                    captureRefWithLiveCrosshair(isDa: true),
                                icon: const Icon(Icons.gps_fixed, size: 14),
                                label: const Text(
                                  'Scatta',
                                  style: TextStyle(fontSize: 11),
                                ),
                              ),
                              OutlinedButton.icon(
                                onPressed: () =>
                                    pickRefFromGallery(isDa: true),
                                icon: const Icon(Icons.photo_library_outlined,
                                    size: 14),
                                label: const Text(
                                  'Galleria',
                                  style: TextStyle(fontSize: 11),
                                ),
                              ),
                              if (hasRefDa) ...[
                                OutlinedButton.icon(
                                  onPressed: () =>
                                      Navigator.of(ctx).pop('PIN_DA'),
                                  icon: Icon(
                                    _hasBurnedPin(refDaImgPath, refDaRawPath)
                                        ? Icons.open_with
                                        : Icons.gps_fixed,
                                    size: 14,
                                  ),
                                  label: Text(
                                    _hasBurnedPin(refDaImgPath, refDaRawPath)
                                        ? 'Pin DA'
                                        : 'Metti pin',
                                    style: const TextStyle(fontSize: 11),
                                  ),
                                ),
                                IconButton(
                                  visualDensity: VisualDensity.compact,
                                  tooltip: 'Rimuovi foto Rif. DA',
                                  onPressed: () => setLocal(() {
                                    refDaImgPath = null;
                                    refDaRawPath = null;
                                    refDaParams = CrosshairParams.defaults;
                                  }),
                                  icon: const Icon(Icons.delete_outline,
                                      size: 18, color: Color(0xFFDC2626)),
                                ),
                              ],
                            ],
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 8),
                    // Rif. A
                    Container(
                      padding: const EdgeInsets.all(8),
                      decoration: BoxDecoration(
                        border: Border.all(color: Colors.grey.withAlpha(90)),
                        borderRadius: BorderRadius.circular(10),
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          const Text(
                            'Rif. A',
                            style: TextStyle(
                                fontSize: 11.5, fontWeight: FontWeight.w700),
                          ),
                          if (hasRefA &&
                              !_hasBurnedPin(refAImgPath, refARawPath))
                            const Padding(
                              padding: EdgeInsets.only(top: 2),
                              child: Text(
                                'Nessun reticolo · tocca "Metti pin"',
                                style: TextStyle(
                                  fontSize: 10.5,
                                  color: Color(0xFFEA580C),
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                            ),
                          const SizedBox(height: 6),
                          Wrap(
                            spacing: 6,
                            runSpacing: 6,
                            crossAxisAlignment: WrapCrossAlignment.center,
                            children: [
                              if (hasRefA)
                                InkWell(
                                  onTap: () => showPhotoPreviewModal(
                                    ctx,
                                    imagePath: refAImgPath!,
                                    title: 'Rif. A',
                                  ),
                                  child: ClipRRect(
                                    borderRadius: BorderRadius.circular(6),
                                    child: Image.file(
                                      File(refAImgPath!),
                                      width: 44,
                                      height: 44,
                                      fit: BoxFit.cover,
                                    ),
                                  ),
                                ),
                              OutlinedButton.icon(
                                onPressed: () =>
                                    captureRefWithLiveCrosshair(isDa: false),
                                icon: const Icon(Icons.gps_fixed, size: 14),
                                label: const Text(
                                  'Scatta',
                                  style: TextStyle(fontSize: 11),
                                ),
                              ),
                              OutlinedButton.icon(
                                onPressed: () =>
                                    pickRefFromGallery(isDa: false),
                                icon: const Icon(Icons.photo_library_outlined,
                                    size: 14),
                                label: const Text(
                                  'Galleria',
                                  style: TextStyle(fontSize: 11),
                                ),
                              ),
                              if (hasRefA) ...[
                                OutlinedButton.icon(
                                  onPressed: () =>
                                      Navigator.of(ctx).pop('PIN_A'),
                                  icon: Icon(
                                    _hasBurnedPin(refAImgPath, refARawPath)
                                        ? Icons.open_with
                                        : Icons.gps_fixed,
                                    size: 14,
                                  ),
                                  label: Text(
                                    _hasBurnedPin(refAImgPath, refARawPath)
                                        ? 'Pin A'
                                        : 'Metti pin',
                                    style: const TextStyle(fontSize: 11),
                                  ),
                                ),
                                IconButton(
                                  visualDensity: VisualDensity.compact,
                                  tooltip: 'Rimuovi foto Rif. A',
                                  onPressed: () => setLocal(() {
                                    refAImgPath = null;
                                    refARawPath = null;
                                    refAParams = CrosshairParams.defaults;
                                  }),
                                  icon: const Icon(Icons.delete_outline,
                                      size: 18, color: Color(0xFFDC2626)),
                                ),
                              ],
                            ],
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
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
          );
        },
      ),
    );

    final nextPt = pt.copyWith(
      distoModel: distoModel,
      measure: sanitizeDistoMeasureInput(measureCtrl.text),
      screenImgPath: screenImgPath,
      clearScreenImgPath: screenImgPath == null,
      fromPoint: fromCtrl.text.trim(),
      toPoint: toCtrl.text.trim(),
      notes: notesCtrl.text.trim(),
      planIndex: planIdx,
      planParams: pParams,
      clearPlanParams: pParams == null,
      planFromParams: pFromParams,
      clearPlanFromParams: pFromParams == null,
      refDaImgPath: refDaImgPath,
      clearRefDaImgPath: refDaImgPath == null,
      refDaRawPath: refDaRawPath,
      clearRefDaRawPath: refDaRawPath == null,
      refDaParams: refDaParams,
      refAImgPath: refAImgPath,
      clearRefAImgPath: refAImgPath == null,
      refARawPath: refARawPath,
      clearRefARawPath: refARawPath == null,
      refAParams: refAParams,
    );
    Future<void>.delayed(const Duration(milliseconds: 350), () {
      measureCtrl.dispose();
      fromCtrl.dispose();
      toCtrl.dispose();
      notesCtrl.dispose();
    });

    if (!mounted) return;
    if (action == 'OPEN_CAPTURE') {
      widget.onEditPointInCapture?.call(pt.id);
    } else if (action == 'SAVE') {
      widget.onUpdatePoint?.call(nextPt);
    } else if (action == 'PLAN') {
      widget.onUpdatePoint?.call(nextPt);
      await _editPointPlanMarker(nextPt);
    } else if (action == 'ADD_PLAN' && widget.onCapturePlan != null) {
      widget.onUpdatePoint?.call(nextPt);
      await widget.onCapturePlan!(planIdx);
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

    final effectiveExtTriCfg = !isInterno
        ? (widget.activeProject.externalTriangulation ??
            (widget.projectPoints.isNotEmpty
                ? autoInferExternalTriangulationConfig(widget.projectPoints)
                : null))
        : null;
    final extTri = effectiveExtTriCfg != null
        ? solveExternalTriangulation(
            effectiveExtTriCfg,
            widget.projectPoints,
          )
        : null;
    final hasExtTriData = extTri != null &&
        (extTri.points.isNotEmpty || extTri.capisaldi.any((c) => c.isSolved));

    final hasExternalExportable = widget.projectPoints.isNotEmpty ||
        widget.activeProject.activePlans.isNotEmpty ||
        hasExtTriData;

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
                    if (isInterno || hasExtTriData)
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
                    FilledButton.icon(
                      style: FilledButton.styleFrom(
                          backgroundColor: const Color(0xFF7C3AED)),
                      onPressed:
                          _isExporting ? null : () => _doExport('PROJECTZIP'),
                      icon: const Icon(Icons.sync_alt, size: 17),
                      label: const Text('Progetto PC/Tablet (.zip)'),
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
          if (isClosed && widget.onUnlockProject != null) ...[
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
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
                      size: 18, color: Color(0xFFDC2626)),
                  const SizedBox(width: 8),
                  const Expanded(
                    child: Text(
                      'Progetto chiuso. Riaprilo per modificare misure, foto, pareti, serramenti, diagonali e planimetrie.',
                      style: TextStyle(
                        fontSize: 11.5,
                        fontWeight: FontWeight.w700,
                        color: Color(0xFFDC2626),
                      ),
                    ),
                  ),
                  const SizedBox(width: 6),
                  FilledButton.icon(
                    style: FilledButton.styleFrom(
                      backgroundColor: const Color(0xFFDC2626),
                      padding: const EdgeInsets.symmetric(
                          horizontal: 10, vertical: 6),
                      minimumSize: Size.zero,
                    ),
                    onPressed: widget.onUnlockProject,
                    icon: const Icon(Icons.lock_open, size: 14),
                    label: const Text('Riapri',
                        style: TextStyle(
                            fontSize: 11.5, fontWeight: FontWeight.w700)),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 10),
          ],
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
                    Wrap(
                      spacing: 6,
                      runSpacing: 6,
                      children: [
                        if (widget.onEditInternalRoom != null)
                          OutlinedButton.icon(
                            style: OutlinedButton.styleFrom(
                              visualDensity: VisualDensity.compact,
                              padding: const EdgeInsets.symmetric(
                                  horizontal: 10, vertical: 6),
                            ),
                            onPressed: () =>
                                widget.onEditInternalRoom!(room.id),
                            icon: const Icon(Icons.edit_outlined, size: 15),
                            label: const Text('Modifica',
                                style: TextStyle(fontSize: 11.5)),
                          ),
                        OutlinedButton.icon(
                          style: OutlinedButton.styleFrom(
                            visualDensity: VisualDensity.compact,
                            padding: const EdgeInsets.symmetric(
                                horizontal: 10, vertical: 6),
                          ),
                          onPressed: () => _openRoomCadEditor(room),
                          icon: const Icon(Icons.architecture, size: 15),
                          label: const Text('Pianta CAD',
                              style: TextStyle(fontSize: 11.5)),
                        ),
                        if (widget.onOpenInternalPlanimetry != null)
                          OutlinedButton.icon(
                            style: OutlinedButton.styleFrom(
                              visualDensity: VisualDensity.compact,
                              padding: const EdgeInsets.symmetric(
                                  horizontal: 10, vertical: 6),
                            ),
                            onPressed: () => widget.onOpenInternalPlanimetry!(
                                room.floorId, room.id),
                            icon: const Icon(Icons.layers_outlined, size: 15),
                            label: const Text('Planimetria',
                                style: TextStyle(fontSize: 11.5)),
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
                          DataColumn(label: Text('Modifica')),
                        ],
                        rows: room.walls.map((w) {
                          final ev = evaluateWallChain(w);
                          return DataRow(
                            cells: [
                              DataCell(
                                Text(w.code,
                                    style: const TextStyle(
                                        fontWeight: FontWeight.w800)),
                                onTap: () =>
                                    _openEditInternalWallDialog(room, w),
                              ),
                              DataCell(
                                Text(ev.totalM != null
                                    ? ev.totalM!.toStringAsFixed(3)
                                    : '—'),
                                onTap: () =>
                                    _openEditInternalWallDialog(room, w),
                              ),
                              DataCell(
                                Text(ev.measuredPartialsCount > 0
                                    ? ev.partialsSumM.toStringAsFixed(3)
                                    : '—'),
                                onTap: () =>
                                    _openEditInternalWallDialog(room, w),
                              ),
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
                              DataCell(
                                Text(
                                  w.segments
                                      .map((s) =>
                                          '${s.label}:${s.lengthM.isEmpty ? "—" : "${s.lengthM}m"}')
                                      .join(' + '),
                                  style: const TextStyle(fontSize: 11.5),
                                ),
                                onTap: () =>
                                    _openEditInternalWallDialog(room, w),
                              ),
                              DataCell(
                                IconButton(
                                  visualDensity: VisualDensity.compact,
                                  tooltip: 'Modifica parete ${w.code}',
                                  onPressed: () =>
                                      _openEditInternalWallDialog(room, w),
                                  icon: const Icon(Icons.edit_outlined,
                                      size: 16),
                                ),
                              ),
                            ],
                          );
                        }).toList(),
                      ),
                    ),
                    if (room.diagonals.isNotEmpty) ...[
                      const SizedBox(height: 8),
                      const Text(
                        'Diagonali:',
                        style: TextStyle(
                            fontSize: 11.5, fontWeight: FontWeight.w700),
                      ),
                      const SizedBox(height: 4),
                      Wrap(
                        spacing: 6,
                        runSpacing: 4,
                        children: room.diagonals.map((d) {
                          final hasPhoto = d.screenImgPath != null &&
                              d.screenImgPath!.isNotEmpty &&
                              File(d.screenImgPath!).existsSync();
                          return ActionChip(
                            visualDensity: VisualDensity.compact,
                            avatar: hasPhoto
                                ? const Icon(Icons.photo_outlined, size: 14)
                                : const Icon(Icons.straighten, size: 14),
                            label: Text(
                              '${d.code}: ${d.lengthM.isEmpty ? "—" : "${d.lengthM} m"}',
                              style: const TextStyle(fontSize: 11),
                            ),
                            onPressed: () =>
                                _openEditInternalDiagonalDialog(room, d),
                          );
                        }).toList(),
                      ),
                    ],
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
                        'Serramenti & Spessori CAD (tocca per modificare):',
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
                              ActionChip(
                                visualDensity: VisualDensity.compact,
                                avatar: const Icon(Icons.edit_outlined, size: 13),
                                label: Text(
                                  '${w.code} (sp.${w.thicknessSummaryLabel}m) · ${op.label} ${op.widthM}×${op.heightM}m',
                                  style: const TextStyle(fontSize: 11),
                                ),
                                onPressed: () =>
                                    _openEditInternalOpeningDialog(room, w, op),
                              ),
                        ],
                      ),
                    ],
                  ],
                ),
              ),
            );
          }),
          Card(
            margin: const EdgeInsets.only(bottom: 10),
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
                          'Collegamenti & Spessori murari tra stanze',
                          style: TextStyle(
                              fontSize: 13, fontWeight: FontWeight.w800),
                        ),
                      ),
                      TextButton.icon(
                        onPressed: () => _openEditPassageDialog(),
                        icon: const Icon(Icons.add, size: 16),
                        label: const Text('Aggiungi',
                            style: TextStyle(fontSize: 11.5)),
                      ),
                    ],
                  ),
                  if (data.passages.isEmpty)
                    const Text(
                      'Nessun collegamento registrato tra i vani.',
                      style: TextStyle(fontSize: 11.5, color: Color(0xFF64748B)),
                    )
                  else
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
                        onTap: () => _openEditPassageDialog(existing: p),
                        title: Text('$fromR ↔ $toR (${p.openingLabel})'),
                        subtitle: p.notes.trim().isNotEmpty
                            ? Text(p.notes,
                                style: const TextStyle(fontSize: 11))
                            : null,
                        trailing: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Text(
                              'Sp.: ${p.wallThicknessM} m',
                              style: const TextStyle(
                                  fontFamily: 'monospace',
                                  fontWeight: FontWeight.w800,
                                  color: Color(0xFF15803D)),
                            ),
                            const SizedBox(width: 4),
                            const Icon(Icons.edit_outlined, size: 15),
                          ],
                        ),
                      );
                    }),
                ],
              ),
            ),
          ),
          if (data.quotes.isNotEmpty)
            Card(
              margin: const EdgeInsets.only(bottom: 10),
              child: Padding(
                padding: const EdgeInsets.all(12),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    const Text(
                      'Quote personalizzate in planimetria',
                      style:
                          TextStyle(fontSize: 13, fontWeight: FontWeight.w800),
                    ),
                    const SizedBox(height: 6),
                    ...data.quotes.map((q) {
                      final flName = data.floors
                              .cast<InternalFloor?>()
                              .firstWhere(
                                (f) => f?.id == q.floorId,
                                orElse: () => null,
                              )
                              ?.name ??
                          q.floorId;
                      return ListTile(
                        dense: true,
                        contentPadding: EdgeInsets.zero,
                        onTap: () => _openEditQuoteDialog(q),
                        title: Text('$flName · ${q.displayText}'),
                        subtitle: Text(
                          '(${q.x1M.toStringAsFixed(2)}, ${q.y1M.toStringAsFixed(2)}) → (${q.x2M.toStringAsFixed(2)}, ${q.y2M.toStringAsFixed(2)})',
                          style: const TextStyle(
                              fontFamily: 'monospace', fontSize: 10.5),
                        ),
                        trailing: const Icon(Icons.edit_outlined, size: 15),
                      );
                    }),
                  ],
                ),
              ),
            ),
        ] else ...[
          if (extTri != null && hasExtTriData) ...[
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
                            'Triangolazioni (stazioni, coordinate e distanze)',
                            style: TextStyle(
                              fontSize: 13.5,
                              fontWeight: FontWeight.w800,
                            ),
                          ),
                        ),
                        Text(
                          '${extTri.okPointsCount}/${extTri.points.length} OK',
                          style: TextStyle(
                            fontFamily: 'monospace',
                            fontSize: 12,
                            fontWeight: FontWeight.w800,
                            color: extTri.missingPointsCount > 0 ||
                                    extTri.impossiblePointsCount > 0
                                ? const Color(0xFFDC2626)
                                : const Color(0xFF15803D),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 8),
                    for (final c in extTri.capisaldi)
                      Padding(
                        padding: const EdgeInsets.only(bottom: 3),
                        child: Row(
                          children: [
                            const Icon(
                              Icons.change_history,
                              size: 14,
                              color: Color(0xFFDC2626),
                            ),
                            const SizedBox(width: 6),
                            SizedBox(
                              width: 48,
                              child: Text(
                                c.label,
                                style: const TextStyle(
                                  fontWeight: FontWeight.w800,
                                  fontSize: 12,
                                ),
                              ),
                            ),
                            Expanded(
                              child: Text(
                                c.isSolved
                                    ? 'X=${c.x!.toStringAsFixed(3)} m  Y=${c.y!.toStringAsFixed(3)} m'
                                    : c.statusNote,
                                style: TextStyle(
                                  fontFamily: c.isSolved ? 'monospace' : null,
                                  fontSize: 11.5,
                                  fontWeight: FontWeight.w600,
                                  color: c.isSolved
                                      ? null
                                      : const Color(0xFFB45309),
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                    if (extTri.points.isNotEmpty) ...[
                      const Divider(height: 14),
                      for (final p in extTri.points)
                        Padding(
                          padding: const EdgeInsets.only(bottom: 4),
                          child: Row(
                            children: [
                              Icon(
                                p.isSolved
                                    ? Icons.check_circle
                                    : Icons.warning_amber_rounded,
                                size: 15,
                                color: p.isSolved
                                    ? const Color(0xFF15803D)
                                    : const Color(0xFFB45309),
                              ),
                              const SizedBox(width: 6),
                              SizedBox(
                                width: 48,
                                child: Text(
                                  p.label,
                                  style: const TextStyle(
                                    fontWeight: FontWeight.w800,
                                    fontSize: 12,
                                  ),
                                ),
                              ),
                              Expanded(
                                child: Text(
                                  p.isSolved
                                      ? 'X=${p.x!.toStringAsFixed(3)} m  Y=${p.y!.toStringAsFixed(3)} m'
                                      : p.statusMessage,
                                  style: TextStyle(
                                    fontFamily: p.isSolved ? 'monospace' : null,
                                    fontSize: 11.5,
                                    fontWeight: FontWeight.w700,
                                    color: p.isSolved
                                        ? null
                                        : const Color(0xFFB45309),
                                  ),
                                ),
                              ),
                              if (p.rmsErrorMm != null && p.links.length >= 3)
                                Text(
                                  '±${p.rmsErrorMm!.toStringAsFixed(1)} mm',
                                  style: const TextStyle(
                                    fontSize: 10.5,
                                    fontFamily: 'monospace',
                                    color: Color(0xFF0284C7),
                                    fontWeight: FontWeight.w700,
                                  ),
                                ),
                            ],
                          ),
                        ),
                    ],
                    if (extTri.derivedDistances.isNotEmpty) ...[
                      const Divider(height: 14),
                      const Text(
                        'Distanze ricavate per trilaterazione:',
                        style: TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                      const SizedBox(height: 4),
                      for (final dd in extTri.derivedDistances)
                        Padding(
                          padding: const EdgeInsets.only(bottom: 3),
                          child: Row(
                            children: [
                              const Icon(
                                Icons.straighten,
                                size: 14,
                                color: Color(0xFF0284C7),
                              ),
                              const SizedBox(width: 6),
                              Expanded(
                                child: Text(
                                  '${dd.fromLabel} ↔ ${dd.toLabel}${dd.isClosingEdge ? " (chiusura)" : ""}',
                                  style: const TextStyle(
                                    fontSize: 12,
                                    fontWeight: FontWeight.w700,
                                  ),
                                ),
                              ),
                              Text(
                                '${dd.distanceM.toStringAsFixed(3)} m',
                                style: const TextStyle(
                                  fontFamily: 'monospace',
                                  fontSize: 12,
                                  fontWeight: FontWeight.w800,
                                  color: Color(0xFF0284C7),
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
          ],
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
                  if (isClosed && widget.onUnlockProject != null) ...[
                    const SizedBox(height: 8),
                    Container(
                      padding: const EdgeInsets.symmetric(
                          horizontal: 10, vertical: 8),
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
                              size: 18, color: Color(0xFFDC2626)),
                          const SizedBox(width: 8),
                          const Expanded(
                            child: Text(
                              'Progetto chiuso. Riaprilo per modificare misure, foto, planimetrie e punti.',
                              style: TextStyle(
                                fontSize: 11.5,
                                fontWeight: FontWeight.w700,
                                color: Color(0xFFDC2626),
                              ),
                            ),
                          ),
                          const SizedBox(width: 6),
                          FilledButton.icon(
                            style: FilledButton.styleFrom(
                              backgroundColor: const Color(0xFFDC2626),
                              padding: const EdgeInsets.symmetric(
                                  horizontal: 10, vertical: 6),
                              minimumSize: Size.zero,
                            ),
                            onPressed: widget.onUnlockProject,
                            icon: const Icon(Icons.lock_open, size: 14),
                            label: const Text('Riapri',
                                style: TextStyle(
                                    fontSize: 11.5,
                                    fontWeight: FontWeight.w700)),
                          ),
                        ],
                      ),
                    ),
                  ],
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
                          DataColumn(label: Text('Schermo')),
                          DataColumn(label: Text('Da punto')),
                          DataColumn(label: Text('A punto')),
                          DataColumn(label: Text('Note')),
                          DataColumn(label: Text('Plan.')),
                          DataColumn(label: Text('Rif. DA')),
                          DataColumn(label: Text('Rif. A')),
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
                                  onTap: () async {
                                    if (isClosed) {
                                      final unlocked = await _promptUnlockProject(
                                          'modificare la planimetria di questo punto');
                                      if (!unlocked || !mounted) return;
                                    }
                                    await _editPointPlanMarker(pt);
                                  },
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
                                          title: 'Rif. DA #${idx + 1}',
                                          onEditPin: isClosed
                                              ? null
                                              : () => _editPointRefMarker(
                                                    pt,
                                                    isDa: true,
                                                  ),
                                          editPinLabel: _hasBurnedPin(
                                                  pt.refDaImgPath,
                                                  pt.refDaRawPath)
                                              ? 'Sposta pin'
                                              : 'Metti pin',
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
                                    : InkWell(
                                        onTap: () => _openEditPointDialog(pt),
                                        child: const Padding(
                                          padding: EdgeInsets.all(6),
                                          child: Text('+ Foto',
                                              style: TextStyle(
                                                fontSize: 11,
                                                color: Color(0xFFEA580C),
                                                fontWeight: FontWeight.w700,
                                              )),
                                        ),
                                      ),
                              ),
                              DataCell(
                                (pt.refAImgPath != null &&
                                        File(pt.refAImgPath!).existsSync())
                                    ? InkWell(
                                        onTap: () => showPhotoPreviewModal(
                                          context,
                                          imagePath: pt.refAImgPath!,
                                          title: 'Rif. A #${idx + 1}',
                                          onEditPin: isClosed
                                              ? null
                                              : () => _editPointRefMarker(
                                                    pt,
                                                    isDa: false,
                                                  ),
                                          editPinLabel: _hasBurnedPin(
                                                  pt.refAImgPath,
                                                  pt.refARawPath)
                                              ? 'Sposta pin'
                                              : 'Metti pin',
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
                                    : InkWell(
                                        onTap: () => _openEditPointDialog(pt),
                                        child: const Padding(
                                          padding: EdgeInsets.all(6),
                                          child: Text('+ Foto',
                                              style: TextStyle(
                                                fontSize: 11,
                                                color: Color(0xFFEA580C),
                                                fontWeight: FontWeight.w700,
                                              )),
                                        ),
                                      ),
                              ),
                              DataCell(Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  IconButton(
                                    onPressed: () => _openEditPointDialog(pt),
                                    icon: const Icon(Icons.edit_outlined,
                                        size: 18),
                                    tooltip: isClosed
                                        ? 'Riapri e modifica punto'
                                        : 'Modifica punto',
                                  ),
                                  IconButton(
                                    onPressed: isClosed
                                        ? () => _promptUnlockProject(
                                            'eliminare questo punto')
                                        : () async {
                                            final ok = await showDialog<bool>(
                                              context: context,
                                              builder: (ctx) => AlertDialog(
                                                title: Text(
                                                    'Eliminare il punto #${idx + 1}?'),
                                                content: Text(
                                                  'Misura: ${pt.measure.isEmpty ? "-" : "${pt.measure} m"} (${pt.fromPoint.isEmpty ? "-" : pt.fromPoint} → ${pt.toPoint.isEmpty ? "-" : pt.toPoint}).',
                                                ),
                                                actions: [
                                                  TextButton(
                                                    onPressed: () =>
                                                        Navigator.of(ctx)
                                                            .pop(false),
                                                    child:
                                                        const Text('Annulla'),
                                                  ),
                                                  FilledButton(
                                                    style: FilledButton
                                                        .styleFrom(
                                                      backgroundColor:
                                                          const Color(
                                                              0xFFDC2626),
                                                    ),
                                                    onPressed: () =>
                                                        Navigator.of(ctx)
                                                            .pop(true),
                                                    child:
                                                        const Text('Elimina'),
                                                  ),
                                                ],
                                              ),
                                            );
                                            if (ok == true) {
                                              widget.onDeletePoint
                                                  ?.call(pt.id);
                                            }
                                          },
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
