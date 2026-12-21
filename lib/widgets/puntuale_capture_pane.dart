import 'dart:io';
import 'dart:ui' as ui;
import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';
import '../models/survey_models.dart';
import '../services/crosshair_renderer.dart';
import '../services/disto_ocr_service.dart';
import '../services/plan_resolver.dart';
import 'crosshair_editor_modal.dart';
import 'disto_model_toggle.dart';
import 'photo_preview_modal.dart';
import 'plan_point_modal.dart';

class PuntualeCapturePane extends StatefulWidget {
  final SurveyProject activeProject;
  final List<SurveyPoint> projectPoints;
  final PhotoSource photoSource;
  final ValueChanged<SurveyPoint> onAddPoint;
  final ValueChanged<int> onDeletePoint;
  final ValueChanged<DistoModel> onDistoModelChanged;
  final Future<void> Function(int planNumber, {ImageSource? sourceOverride})
      onCapturePlan;
  final ValueChanged<int> onRemovePlan;
  final void Function(int planNumber, String label) onRenamePlan;

  const PuntualeCapturePane({
    super.key,
    required this.activeProject,
    required this.projectPoints,
    required this.photoSource,
    required this.onAddPoint,
    required this.onDeletePoint,
    required this.onDistoModelChanged,
    required this.onCapturePlan,
    required this.onRemovePlan,
    required this.onRenamePlan,
  });

  @override
  State<PuntualeCapturePane> createState() => _PuntualeCapturePaneState();
}

class _PuntualeCapturePaneState extends State<PuntualeCapturePane> {
  final _measureCtrl = TextEditingController();
  final _fromCtrl = TextEditingController(text: '');
  final _toCtrl = TextEditingController(text: '');
  final _notesCtrl = TextEditingController();
  final _picker = ImagePicker();

  String? _screenImgPath;
  bool _isReadingOcr = false;
  int _planIndex = 1;
  CrosshairParams? _planParams;
  CrosshairParams? _planFromParams;

  String? _refDaImgPath;
  String? _refDaRawPath;
  CrosshairParams _refDaParams = CrosshairParams.defaults;

  String? _refAImgPath;
  String? _refARawPath;
  CrosshairParams _refAParams = CrosshairParams.defaults;

  @override
  void initState() {
    super.initState();
    DistoOcrService.instance.warmUp();
  }

  @override
  void dispose() {
    _measureCtrl.dispose();
    _fromCtrl.dispose();
    _toCtrl.dispose();
    _notesCtrl.dispose();
    super.dispose();
  }

  ImageSource get _pickerSource => widget.photoSource == PhotoSource.gallery
      ? ImageSource.gallery
      : ImageSource.camera;

  Future<void> _runOcrOnImage(
    String path, {
    bool showFeedback = true,
    DistoModel? modelOverride,
  }) async {
    if (_isReadingOcr || !mounted) return;
    final activeModel = modelOverride ?? widget.activeProject.distoModel;
    setState(() => _isReadingOcr = true);
    try {
      final res = await DistoOcrService.instance.readMeasure(
        path,
        model: activeModel,
      );
      if (!mounted) return;
      if (res.measure != null && res.measure!.isNotEmpty) {
        final clean = sanitizeDistoMeasureInput(res.measure!);
        if (clean.isNotEmpty) {
          setState(() {
            _measureCtrl.value = TextEditingValue(
              text: clean,
              selection: TextSelection.collapsed(offset: clean.length),
            );
          });
          if (showFeedback) {
            final passTag = res.usedFallbackCrop ? ' · crop' : '';
            ScaffoldMessenger.of(context).showSnackBar(
              SnackBar(
                content: Text(
                  'Misura rilevata: $clean m (${res.elapsedMs} ms$passTag)',
                ),
                duration: const Duration(seconds: 2),
              ),
            );
          }
          return;
        }
      }
      if (showFeedback) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              res.unsupportedPlatform
                  ? 'OCR locale attivo sull\'app Android/iOS: inserisci o incolla la misura.'
                  : 'Misura non letta con certezza: controlla riflessi o inserisci manualmente.',
            ),
            duration: const Duration(seconds: 3),
          ),
        );
      }
    } catch (_) {
      if (mounted && showFeedback) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('Errore durante la lettura OCR della foto.'),
            duration: Duration(seconds: 2),
          ),
        );
      }
    } finally {
      if (mounted) setState(() => _isReadingOcr = false);
    }
  }

  Future<void> _pickScreenPhoto() async {
    final picked =
        await _picker.pickImage(source: _pickerSource, imageQuality: 88);
    if (picked != null && mounted) {
      setState(() => _screenImgPath = picked.path);
      await _runOcrOnImage(picked.path);
    }
  }

  Future<void> _openMeasureExtractHelper() async {
    final ctrl = TextEditingController(text: _measureCtrl.text);
    bool triggerOcr = false;
    final extracted = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Leggi / Estrai misura'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            const Text(
              'Incolla testo o annotazione dal DISTO: il valore numerico in metri verrà estratto automaticamente.',
              style: TextStyle(fontSize: 12.5, color: Color(0xFF64748B)),
            ),
            if (_screenImgPath != null &&
                File(_screenImgPath!).existsSync()) ...[
              const SizedBox(height: 10),
              OutlinedButton.icon(
                onPressed: _isReadingOcr
                    ? null
                    : () {
                        triggerOcr = true;
                        Navigator.of(ctx).pop();
                      },
                icon: const Icon(Icons.refresh, size: 17),
                label: const Text('Rileggi foto OCR'),
              ),
            ],
            const SizedBox(height: 10),
            TextField(
              controller: ctrl,
              autofocus: true,
              keyboardType: TextInputType.text,
              decoration: const InputDecoration(
                labelText: 'Testo o numero (es. 12.4568 m)',
                border: OutlineInputBorder(),
              ),
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(),
            child: const Text('Annulla'),
          ),
          FilledButton(
            style: FilledButton.styleFrom(backgroundColor: const Color(0xFF6E8B6B)),
            onPressed: () {
              final clean = extractNumericMeasureFromText(ctrl.text);
              Navigator.of(ctx).pop((clean != null && clean.isNotEmpty)
                  ? clean
                  : sanitizeDistoMeasureInput(ctrl.text));
            },
            child: const Text('Applica'),
          ),
        ],
      ),
    );
    ctrl.dispose();
    if (triggerOcr && _screenImgPath != null && mounted) {
      await _runOcrOnImage(_screenImgPath!);
      return;
    }
    if (extracted != null && extracted.isNotEmpty && mounted) {
      setState(() => _measureCtrl.text = extracted);
    }
  }

  Future<void> _pickAndCalibrateRef({required bool isDa}) async {
    final picked =
        await _picker.pickImage(source: _pickerSource, imageQuality: 90);
    if (picked == null || !mounted) return;
    final initial = isDa ? _refDaParams : _refAParams;
    final ptLabel =
        isDa ? _fromCtrl.text.trim() : _toCtrl.text.trim();
    final measLabel = formatMeasureQuotaLabel(_measureCtrl.text);
    final result = await showCrosshairEditorModal(
      context,
      rawImgPath: picked.path,
      initialParams: initial,
      isDa: isDa,
      toPointLabel: _toCtrl.text.trim(),
      pointLabel: ptLabel,
      measureLabel: measLabel,
    );
    if (!mounted) return;
    if (result != null) {
      setState(() {
        if (isDa) {
          _refDaRawPath = picked.path;
          _refDaImgPath = result.burnedImgPath;
          _refDaParams = result.params;
        } else {
          _refARawPath = picked.path;
          _refAImgPath = result.burnedImgPath;
          _refAParams = result.params;
        }
      });
    } else {
      // Fallback: still keep raw image with pin burned if dismissed
      final burned = await saveBurnedCrosshairFile(
        picked.path,
        initial,
        isDa ? 'rif_DA' : 'rif_A',
        toPointLabel: ptLabel.isNotEmpty
            ? (isDa ? 'DA: $ptLabel' : 'A: $ptLabel')
            : (isDa ? 'DA' : 'A'),
        measureLabel: measLabel,
        isDa: isDa,
        showBadge: true,
      );
      if (!mounted) return;
      setState(() {
        if (isDa) {
          _refDaRawPath = picked.path;
          _refDaImgPath = burned ?? picked.path;
        } else {
          _refARawPath = picked.path;
          _refAImgPath = burned ?? picked.path;
        }
      });
    }
  }

  Future<void> _reEditRefCrosshair({required bool isDa}) async {
    final raw = isDa
        ? (_refDaRawPath ?? _refDaImgPath)
        : (_refARawPath ?? _refAImgPath);
    if (raw == null || !File(raw).existsSync()) return;
    final ptLabel =
        isDa ? _fromCtrl.text.trim() : _toCtrl.text.trim();
    final measLabel = formatMeasureQuotaLabel(_measureCtrl.text);
    final result = await showCrosshairEditorModal(
      context,
      rawImgPath: raw,
      initialParams: isDa ? _refDaParams : _refAParams,
      isDa: isDa,
      toPointLabel: _toCtrl.text.trim(),
      pointLabel: ptLabel,
      measureLabel: measLabel,
    );
    if (result == null || !mounted) return;
    setState(() {
      if (isDa) {
        _refDaRawPath ??= raw;
        _refDaParams = result.params;
        _refDaImgPath = result.burnedImgPath;
      } else {
        _refARawPath ??= raw;
        _refAParams = result.params;
        _refAImgPath = result.burnedImgPath;
      }
    });
  }

  int get _effectivePlanIndex {
    final plans = widget.activeProject.activePlans;
    if (plans.any((p) => p.index == _planIndex)) return _planIndex;
    if (plans.isNotEmpty) return plans.first.index;
    return 1;
  }

  Future<void> _openAddPlanSheet() async {
    final nextIdx = widget.activeProject.nextPlanIndex;
    final src = await showModalBottomSheet<ImageSource>(
      context: context,
      showDragHandle: true,
      builder: (ctx) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 4, 16, 8),
              child: Text(
                'Aggiungi Planimetria $nextIdx',
                style:
                    const TextStyle(fontSize: 15, fontWeight: FontWeight.w800),
              ),
            ),
            ListTile(
              leading:
                  const Icon(Icons.camera_alt_outlined, color: Color(0xFFEA580C)),
              title: const Text('Scatta foto planimetria'),
              onTap: () => Navigator.of(ctx).pop(ImageSource.camera),
            ),
            ListTile(
              leading:
                  const Icon(Icons.photo_library_outlined, color: Color(0xFFEA580C)),
              title: const Text('Scegli da galleria'),
              onTap: () => Navigator.of(ctx).pop(ImageSource.gallery),
            ),
            const SizedBox(height: 8),
          ],
        ),
      ),
    );
    if (src == null || !mounted) return;
    await widget.onCapturePlan(nextIdx, sourceOverride: src);
    if (!mounted) return;
    final newPath = widget.activeProject.getPlanImgPath(nextIdx);
    if (newPath != null && File(newPath).existsSync()) {
      setState(() {
        _planIndex = nextIdx;
        _planParams = null;
        _planFromParams = null;
      });
    }
  }

  Future<void> _renamePlanDialog(int planIndex) async {
    final currentLabel = widget.activeProject.getPlanLabel(planIndex);
    final ctrl = TextEditingController(
      text: currentLabel == 'PLAN $planIndex' ? '' : currentLabel,
    );
    final saved = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text('Rinomina PLAN $planIndex'),
        content: TextField(
          controller: ctrl,
          autofocus: true,
          decoration: InputDecoration(
            labelText: 'Nome planimetria',
            hintText: 'Es. Facciata Sud, Piano Terra',
            border: const OutlineInputBorder(),
            helperText: 'Lascia vuoto per tornare a "PLAN $planIndex".',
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
            onPressed: () => Navigator.of(ctx).pop(ctrl.text.trim()),
            child: const Text('Salva'),
          ),
        ],
      ),
    );
    ctrl.dispose();
    if (saved == null || !mounted) return;
    widget.onRenamePlan(planIndex, saved);
  }

  Future<void> _confirmDeletePlan(int planIndex) async {
    final label = widget.activeProject.getPlanLabel(planIndex);
    final refCount =
        widget.projectPoints.where((p) => p.planIndex == planIndex).length;
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text('Eliminare $label?'),
        content: Text(
          refCount > 0
              ? 'Questa planimetria è collegata a $refCount ${refCount == 1 ? "punto" : "punti"}. L\'immagine verrà rimossa (le misure in tabella restano intatte).'
              : 'L\'immagine della planimetria verrà rimossa dal progetto.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: const Text('Annulla'),
          ),
          FilledButton(
            style: FilledButton.styleFrom(
                backgroundColor: const Color(0xFFDC2626)),
            onPressed: () => Navigator.of(ctx).pop(true),
            child: const Text('Elimina'),
          ),
        ],
      ),
    );
    if (ok != true || !mounted) return;
    widget.onRemovePlan(planIndex);
    setState(() {
      if (_planIndex == planIndex) {
        _planParams = null;
        _planFromParams = null;
        final remaining = widget.activeProject.activePlans
            .where((p) => p.index != planIndex)
            .toList();
        _planIndex = remaining.isNotEmpty ? remaining.first.index : 1;
      }
    });
  }

  Future<void> _openManagePlanSheet(int planIndex) async {
    final label = widget.activeProject.getPlanLabel(planIndex);
    final path = widget.activeProject.getPlanImgPath(planIndex);
    final action = await showModalBottomSheet<String>(
      context: context,
      showDragHandle: true,
      builder: (ctx) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 4, 16, 8),
              child: Text(
                'Gestisci $label',
                style:
                    const TextStyle(fontSize: 15, fontWeight: FontWeight.w800),
              ),
            ),
            if (path != null && File(path).existsSync()) ...[
              ListTile(
                leading: const Icon(Icons.gps_fixed, color: Color(0xFF6E8B6B)),
                title: const Text('Posiziona / modifica pin'),
                onTap: () => Navigator.of(ctx).pop('PIN'),
              ),
              ListTile(
                leading: const Icon(Icons.fullscreen_outlined),
                title: const Text('Anteprima a schermo intero'),
                onTap: () => Navigator.of(ctx).pop('PREVIEW'),
              ),
            ],
            ListTile(
              leading: const Icon(Icons.edit_outlined),
              title: const Text('Rinomina planimetria'),
              onTap: () => Navigator.of(ctx).pop('RENAME'),
            ),
            ListTile(
              leading:
                  const Icon(Icons.camera_alt_outlined, color: Color(0xFFEA580C)),
              title: const Text('Sostituisci da fotocamera'),
              onTap: () => Navigator.of(ctx).pop('REPLACE_CAMERA'),
            ),
            ListTile(
              leading:
                  const Icon(Icons.photo_library_outlined, color: Color(0xFFEA580C)),
              title: const Text('Sostituisci da galleria'),
              onTap: () => Navigator.of(ctx).pop('REPLACE_GALLERY'),
            ),
            ListTile(
              leading:
                  const Icon(Icons.delete_outline, color: Color(0xFFDC2626)),
              title: const Text(
                'Elimina planimetria',
                style: TextStyle(color: Color(0xFFDC2626)),
              ),
              onTap: () => Navigator.of(ctx).pop('DELETE'),
            ),
            const SizedBox(height: 8),
          ],
        ),
      ),
    );
    if (action == null || !mounted) return;
    switch (action) {
      case 'PIN':
        await _openPlanMarkerEditor(planIndexOverride: planIndex);
        break;
      case 'PREVIEW':
        if (path != null && File(path).existsSync()) {
          showPhotoPreviewModal(context, imagePath: path, title: label);
        }
        break;
      case 'RENAME':
        await _renamePlanDialog(planIndex);
        break;
      case 'REPLACE_CAMERA':
        await widget.onCapturePlan(planIndex, sourceOverride: ImageSource.camera);
        break;
      case 'REPLACE_GALLERY':
        await widget.onCapturePlan(planIndex, sourceOverride: ImageSource.gallery);
        break;
      case 'DELETE':
        await _confirmDeletePlan(planIndex);
        break;
    }
  }

  Future<void> _openPlanMarkerEditor({int? planIndexOverride}) async {
    final targetIdx = planIndexOverride ?? _effectivePlanIndex;
    String? planPath = widget.activeProject.getPlanImgPath(targetIdx);
    if (planPath == null || !File(planPath).existsSync()) {
      await _openAddPlanSheet();
      return;
    }

    final existing = resolvePlanOverlayMarkers(widget.projectPoints, targetIdx);
    final res = await showPlanPointModal(
      context,
      planImgPath: planPath,
      planIndex: targetIdx,
      initialToParams: _planParams,
      initialFromParams: _planFromParams,
      fromLabelText: _fromCtrl.text.trim(),
      labelText: _toCtrl.text.trim(),
      measureText: formatMeasureQuotaLabel(_measureCtrl.text),
      existingMarkers: existing,
    );
    if (res == null || !mounted) return;
    setState(() {
      _planIndex = targetIdx;
      if (res.removed) {
        _planParams = null;
        _planFromParams = null;
      } else {
        _planParams = res.toParams;
        _planFromParams = res.fromParams;
      }
    });
  }

  void _copyLastToPoint() {
    if (widget.projectPoints.isEmpty) return;
    final last = widget.projectPoints.first;
    final val = last.toPoint.trim().isNotEmpty
        ? last.toPoint.trim()
        : last.fromPoint.trim();
    if (val.isNotEmpty) {
      setState(() => _fromCtrl.text = val);
    }
  }

  void _savePoint() {
    final m = sanitizeDistoMeasureInput(_measureCtrl.text);
    final hasAnyRef = _screenImgPath != null ||
        _refAImgPath != null ||
        _refDaImgPath != null ||
        _planParams != null ||
        _planFromParams != null ||
        _fromCtrl.text.trim().isNotEmpty ||
        _toCtrl.text.trim().isNotEmpty;
    if (m.isEmpty && !hasAnyRef) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Inserisci almeno una misura o un riferimento prima di salvare.'),
        ),
      );
      return;
    }
    final now = DateTime.now().millisecondsSinceEpoch;
    final pt = SurveyPoint(
      id: now,
      projectId: widget.activeProject.id,
      timestampMillis: now,
      distoModel: widget.activeProject.distoModel,
      measure: m,
      fromPoint: _fromCtrl.text.trim(),
      toPoint: _toCtrl.text.trim(),
      notes: _notesCtrl.text.trim(),
      planIndex: _effectivePlanIndex,
      planParams: _planParams,
      planFromParams: _planFromParams,
      screenImgPath: _screenImgPath,
      refDaImgPath: _refDaImgPath,
      refDaRawPath: _refDaRawPath,
      refDaParams: _refDaParams,
      refAImgPath: _refAImgPath,
      refARawPath: _refARawPath,
      refAParams: _refAParams,
    );
    widget.onAddPoint(pt);
    _measureCtrl.clear();
    _notesCtrl.clear();
    setState(() {
      _screenImgPath = null;
      _planParams = null;
      _planFromParams = null;
      _refDaImgPath = null;
      _refDaRawPath = null;
      _refDaParams = CrosshairParams.defaults;
      _refAImgPath = null;
      _refARawPath = null;
      _refAParams = CrosshairParams.defaults;
    });
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(content: Text('Punto aggiunto alla tabella del rilievo.')),
    );
  }

  @override
  Widget build(BuildContext context) {
    final isClosed = widget.activeProject.status == ProjectStatus.closed;
    final activeModel = widget.activeProject.distoModel;
    final plans = widget.activeProject.activePlans;
    final effectivePlanIndex = _effectivePlanIndex;
    final selectedPlanPath =
        widget.activeProject.getPlanImgPath(effectivePlanIndex);
    final hasPlanImg = selectedPlanPath != null &&
        selectedPlanPath.isNotEmpty &&
        File(selectedPlanPath).existsSync();

    final toTarget = _toCtrl.text.trim().isEmpty
        ? 'AL PUNTO'
        : _toCtrl.text.trim();
    final fromTarget = _fromCtrl.text.trim().isEmpty
        ? 'DA PUNTO'
        : _fromCtrl.text.trim();

    final baseTheme = Theme.of(context);
    final isDark = baseTheme.brightness == Brightness.dark;
    // Sage-green palette matching user color swatch (zero pink tint)
    final sageBg = isDark ? const Color(0xFF232A21) : const Color(0xFFACB9A6);
    final sageSubCard =
        isDark ? const Color(0xFF2E372B) : const Color(0xFFE9EEE7);
    final sageBorder =
        isDark ? const Color(0xFF424F3E) : const Color(0xFF8A9B83);
    final inputFill = isDark ? const Color(0xFF1B211A) : Colors.white;
    final sageScheme = ColorScheme.fromSeed(
      seedColor: const Color(0xFFACB9A6),
      brightness: baseTheme.brightness,
    ).copyWith(
      surface: sageBg,
      surfaceContainerLow: sageBg,
      surfaceContainerHighest: sageSubCard,
    );

    return Theme(
      data: baseTheme.copyWith(
        colorScheme: sageScheme,
        cardTheme: CardThemeData(
          color: sageBg,
          surfaceTintColor: Colors.transparent,
          elevation: 1,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(16),
            side: BorderSide(color: sageBorder.withAlpha(isDark ? 160 : 120)),
          ),
        ),
        inputDecorationTheme: baseTheme.inputDecorationTheme.copyWith(
          filled: true,
          fillColor: inputFill,
          border: OutlineInputBorder(
            borderRadius: BorderRadius.circular(10),
            borderSide: BorderSide(color: sageBorder),
          ),
          enabledBorder: OutlineInputBorder(
            borderRadius: BorderRadius.circular(10),
            borderSide: BorderSide(color: sageBorder),
          ),
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Card(
            color: sageBg,
            surfaceTintColor: Colors.transparent,
            margin: EdgeInsets.zero,
            child: Padding(
              padding: const EdgeInsets.all(12),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                // Header row + interactive DISTO Classic / D5 selector
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    const Expanded(
                      child: Text(
                        'Nuova battuta / punto',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                            fontSize: 13.5, fontWeight: FontWeight.w800),
                      ),
                    ),
                    const SizedBox(width: 8),
                    DistoModelToggle(
                      selectedModel: activeModel,
                      disabled: isClosed || _isReadingOcr,
                      backgroundColor: sageSubCard,
                      borderColor: sageBorder,
                      onChanged: (nextModel) {
                        if (nextModel == activeModel) return;
                        widget.onDistoModelChanged(nextModel);
                        if (_screenImgPath != null &&
                            File(_screenImgPath!).existsSync()) {
                          _runOcrOnImage(
                            _screenImgPath!,
                            modelOverride: nextModel,
                          );
                        }
                      },
                    ),
                  ],
                ),
                const SizedBox(height: 10),

                // ROW 1: Foto dello schermo + Misura (m)
                Container(
                  padding: const EdgeInsets.all(10),
                  decoration: BoxDecoration(
                    color: sageSubCard,
                    borderRadius: BorderRadius.circular(12),
                    border: Border.all(color: sageBorder),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Row(
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: [
                          const Text(
                            '1. Foto dello schermo',
                            style: TextStyle(
                                fontSize: 12, fontWeight: FontWeight.w700),
                          ),
                          if (_isReadingOcr)
                            const Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                SizedBox(
                                  width: 12,
                                  height: 12,
                                  child: CircularProgressIndicator(
                                    strokeWidth: 2,
                                    color: Color(0xFFEA580C),
                                  ),
                                ),
                                SizedBox(width: 6),
                                Text(
                                  'Lettura OCR…',
                                  style: TextStyle(
                                    fontSize: 11,
                                    fontWeight: FontWeight.w700,
                                    color: Color(0xFFEA580C),
                                  ),
                                ),
                              ],
                            )
                          else if (_screenImgPath != null)
                            const Text(
                              'Foto acquisita',
                              style: TextStyle(
                                fontSize: 11,
                                fontWeight: FontWeight.w700,
                                color: Color(0xFF15803D),
                              ),
                            ),
                        ],
                      ),
                      const SizedBox(height: 8),
                      Row(
                        children: [
                          Expanded(
                            child: TextField(
                              controller: _measureCtrl,
                              enabled: !isClosed,
                              keyboardType:
                                  const TextInputType.numberWithOptions(
                                      decimal: true),
                              style: const TextStyle(
                                fontFamily: 'monospace',
                                fontSize: 20,
                                fontWeight: FontWeight.w800,
                                color: Color(0xFFEA580C),
                              ),
                              decoration: const InputDecoration(
                                hintText: '0.000',
                                suffixText: 'm',
                                border: OutlineInputBorder(),
                                isDense: true,
                              ),
                              onChanged: (v) {
                                final clean = sanitizeDistoMeasureInput(v);
                                if (clean != v) {
                                  _measureCtrl.value = TextEditingValue(
                                    text: clean,
                                    selection: TextSelection.collapsed(
                                        offset: clean.length),
                                  );
                                }
                              },
                            ),
                          ),
                          if (_screenImgPath != null &&
                              File(_screenImgPath!).existsSync()) ...[
                            const SizedBox(width: 8),
                            Stack(
                              clipBehavior: Clip.none,
                              children: [
                                InkWell(
                                  onTap: () => showPhotoPreviewModal(
                                    context,
                                    imagePath: _screenImgPath!,
                                    title: '1. Foto schermo DISTO',
                                  ),
                                  child: ClipRRect(
                                    borderRadius: BorderRadius.circular(8),
                                    child: Image.file(
                                      File(_screenImgPath!),
                                      width: 44,
                                      height: 44,
                                      fit: BoxFit.cover,
                                    ),
                                  ),
                                ),
                                if (!isClosed)
                                  Positioned(
                                    right: -4,
                                    top: -4,
                                    child: InkWell(
                                      onTap: () =>
                                          setState(() => _screenImgPath = null),
                                      child: Container(
                                        width: 18,
                                        height: 18,
                                        decoration: const BoxDecoration(
                                          color: Color(0xFFDC2626),
                                          shape: BoxShape.circle,
                                        ),
                                        child: const Icon(Icons.close,
                                            size: 12, color: Colors.white),
                                      ),
                                    ),
                                  ),
                              ],
                            ),
                          ],
                          const SizedBox(width: 8),
                          FilledButton.icon(
                            style: FilledButton.styleFrom(
                              backgroundColor: const Color(0xFFEA580C),
                              padding: const EdgeInsets.symmetric(
                                  horizontal: 10, vertical: 12),
                              minimumSize: Size.zero,
                            ),
                            onPressed: isClosed ? null : _pickScreenPhoto,
                            icon: Icon(
                              widget.photoSource == PhotoSource.gallery
                                  ? Icons.image_outlined
                                  : Icons.camera_alt_outlined,
                              size: 16,
                            ),
                            label: const Text('Foto',
                                style: TextStyle(fontSize: 12)),
                          ),
                          const SizedBox(width: 6),
                          FilledButton.icon(
                            style: FilledButton.styleFrom(
                              backgroundColor: const Color(0xFF6E8B6B),
                              padding: const EdgeInsets.symmetric(
                                  horizontal: 10, vertical: 12),
                              minimumSize: Size.zero,
                            ),
                            onPressed:
                                isClosed ? null : _openMeasureExtractHelper,
                            icon: const Icon(Icons.document_scanner_outlined,
                                size: 16),
                            label: const Text('Estrai',
                                style: TextStyle(fontSize: 12)),
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 10),

                // ROW 2: Misura da punto + Copia ultimo A punto
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    const Text(
                      '2. Misura da punto',
                      style:
                          TextStyle(fontSize: 12, fontWeight: FontWeight.w700),
                    ),
                    if (widget.projectPoints.isNotEmpty && !isClosed)
                      InkWell(
                        onTap: _copyLastToPoint,
                        child: const Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Icon(Icons.copy,
                                size: 13, color: Color(0xFFEA580C)),
                            SizedBox(width: 4),
                            Text(
                              'Copia ultimo "A punto"',
                              style: TextStyle(
                                fontSize: 11.5,
                                fontWeight: FontWeight.w700,
                                color: Color(0xFFEA580C),
                              ),
                            ),
                          ],
                        ),
                      ),
                  ],
                ),
                const SizedBox(height: 4),
                TextField(
                  controller: _fromCtrl,
                  enabled: !isClosed,
                  decoration: const InputDecoration(
                    hintText: 'Es. Stazione 1 / Spigolo Nord',
                    border: OutlineInputBorder(),
                    isDense: true,
                  ),
                  onChanged: (_) => setState(() {}),
                ),
                const SizedBox(height: 8),

                // ROW 3: A punto
                const Text(
                  '3. A punto',
                  style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700),
                ),
                const SizedBox(height: 4),
                TextField(
                  controller: _toCtrl,
                  enabled: !isClosed,
                  decoration: const InputDecoration(
                    hintText: 'Es. Spigolo Sud / Stipite finestra',
                    border: OutlineInputBorder(),
                    isDense: true,
                  ),
                  onChanged: (_) => setState(() {}),
                ),
                const SizedBox(height: 8),

                // ROW 4: Note
                const Text(
                  '4. Note',
                  style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700),
                ),
                const SizedBox(height: 4),
                TextField(
                  controller: _notesCtrl,
                  enabled: !isClosed,
                  decoration: const InputDecoration(
                    hintText: 'Detta o scrivi una nota...',
                    border: OutlineInputBorder(),
                    isDense: true,
                  ),
                ),
                const SizedBox(height: 10),

                // Multi-planimetria card (+ photo/gallery, edit/replace/rename/delete)
                Container(
                  padding: const EdgeInsets.all(10),
                  decoration: BoxDecoration(
                    color: sageSubCard,
                    borderRadius: BorderRadius.circular(12),
                    border: Border.all(color: sageBorder),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Row(
                        children: [
                          const Text(
                            'Planimetria',
                            style: TextStyle(
                                fontSize: 12, fontWeight: FontWeight.w700),
                          ),
                          const SizedBox(width: 6),
                          if (plans.isNotEmpty)
                            Text(
                              '(${plans.length})',
                              style: const TextStyle(
                                fontSize: 11,
                                color: Color(0xFF64748B),
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                          const Spacer(),
                          if (hasPlanImg && !isClosed)
                            IconButton(
                              visualDensity: VisualDensity.compact,
                              padding: EdgeInsets.zero,
                              constraints: const BoxConstraints(
                                  minWidth: 32, minHeight: 32),
                              tooltip: 'Modifica planimetria',
                              onPressed: () =>
                                  _openManagePlanSheet(effectivePlanIndex),
                              icon: const Icon(Icons.edit_outlined, size: 17),
                            ),
                          const SizedBox(width: 4),
                          FilledButton.tonalIcon(
                            style: FilledButton.styleFrom(
                              padding: const EdgeInsets.symmetric(
                                  horizontal: 9, vertical: 6),
                              minimumSize: Size.zero,
                              visualDensity: VisualDensity.compact,
                            ),
                            onPressed: isClosed ? null : _openAddPlanSheet,
                            icon: const Icon(Icons.add, size: 16),
                            label: const Text('Aggiungi',
                                style: TextStyle(
                                    fontSize: 11, fontWeight: FontWeight.w700)),
                          ),
                        ],
                      ),
                      const SizedBox(height: 8),
                      if (plans.isEmpty)
                        Row(
                          children: [
                            const Expanded(
                              child: Text(
                                'Nessuna planimetria caricata. Premi + oppure aggiungi da foto o galleria.',
                                style: TextStyle(
                                    fontSize: 11, color: Color(0xFF64748B)),
                              ),
                            ),
                            const SizedBox(width: 6),
                            IconButton.filledTonal(
                              tooltip: 'Scatta foto',
                              onPressed: isClosed
                                  ? null
                                  : () => widget.onCapturePlan(
                                        widget.activeProject.nextPlanIndex,
                                        sourceOverride: ImageSource.camera,
                                      ),
                              icon: const Icon(Icons.camera_alt_outlined,
                                  size: 18),
                            ),
                            const SizedBox(width: 4),
                            IconButton.filledTonal(
                              tooltip: 'Scegli da galleria',
                              onPressed: isClosed
                                  ? null
                                  : () => widget.onCapturePlan(
                                        widget.activeProject.nextPlanIndex,
                                        sourceOverride: ImageSource.gallery,
                                      ),
                              icon: const Icon(Icons.photo_library_outlined,
                                  size: 18),
                            ),
                          ],
                        )
                      else
                        Row(
                          crossAxisAlignment: CrossAxisAlignment.center,
                          children: [
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Wrap(
                                    spacing: 6,
                                    runSpacing: 4,
                                    children: [
                                      for (final plan in plans)
                                        ChoiceChip(
                                          visualDensity: VisualDensity.compact,
                                          label: Text(
                                            plan.displayName,
                                            style:
                                                const TextStyle(fontSize: 11),
                                          ),
                                          selected:
                                              effectivePlanIndex == plan.index,
                                          onSelected: isClosed
                                              ? null
                                              : (_) => setState(() {
                                                    if (_planIndex !=
                                                        plan.index) {
                                                      _planIndex = plan.index;
                                                      _planParams = null;
                                                      _planFromParams = null;
                                                    }
                                                  }),
                                        ),
                                    ],
                                  ),
                                  const SizedBox(height: 5),
                                  Text(
                                    hasPlanImg
                                        ? (_planParams != null ||
                                                _planFromParams != null
                                            ? 'Quota: ${_fromCtrl.text.trim().isEmpty ? "DA" : _fromCtrl.text.trim()} → ${_toCtrl.text.trim().isEmpty ? "Punto" : _toCtrl.text.trim()}'
                                            : 'Tocca miniatura per mettere il pin')
                                        : 'Immagine mancante · usa Modifica',
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: const TextStyle(
                                        fontSize: 11, color: Color(0xFF64748B)),
                                  ),
                                ],
                              ),
                            ),
                            const SizedBox(width: 8),
                            if (hasPlanImg)
                              Stack(
                                clipBehavior: Clip.none,
                                children: [
                                  InkWell(
                                    onTap: isClosed
                                        ? null
                                        : () => _openPlanMarkerEditor(
                                            planIndexOverride:
                                                effectivePlanIndex),
                                    borderRadius: BorderRadius.circular(10),
                                    child: ClipRRect(
                                      borderRadius: BorderRadius.circular(10),
                                      child: SizedBox(
                                        width: 98,
                                        height: 66,
                                        child: Stack(
                                          fit: StackFit.expand,
                                          children: [
                                            _PlanThumbnailOverlay(
                                              planImgPath: selectedPlanPath,
                                              fromParams: _planFromParams,
                                              toParams: _planParams,
                                              fromLabelText: _fromCtrl.text
                                                      .trim()
                                                      .isEmpty
                                                  ? 'DA'
                                                  : _fromCtrl.text.trim(),
                                              labelText:
                                                  _toCtrl.text.trim().isEmpty
                                                      ? 'Punto'
                                                      : _toCtrl.text.trim(),
                                              measureText:
                                                  formatMeasureQuotaLabel(
                                                      _measureCtrl.text),
                                            ),
                                            Align(
                                              alignment: Alignment.bottomCenter,
                                              child: Container(
                                                width: double.infinity,
                                                color:
                                                    Colors.black.withAlpha(175),
                                                padding:
                                                    const EdgeInsets.symmetric(
                                                        vertical: 2),
                                                child: Text(
                                                  (_planParams != null ||
                                                          _planFromParams !=
                                                              null)
                                                      ? 'Modifica pin'
                                                      : 'Metti pin',
                                                  textAlign: TextAlign.center,
                                                  style: const TextStyle(
                                                    color: Colors.white,
                                                    fontSize: 9.5,
                                                    fontWeight: FontWeight.w700,
                                                  ),
                                                ),
                                              ),
                                            ),
                                          ],
                                        ),
                                      ),
                                    ),
                                  ),
                                  if ((_planParams != null ||
                                          _planFromParams != null) &&
                                      !isClosed)
                                    Positioned(
                                      right: -4,
                                      top: -4,
                                      child: InkWell(
                                        onTap: () => setState(() {
                                          _planParams = null;
                                          _planFromParams = null;
                                        }),
                                        child: Container(
                                          width: 18,
                                          height: 18,
                                          decoration: const BoxDecoration(
                                            color: Color(0xFFDC2626),
                                            shape: BoxShape.circle,
                                          ),
                                          child: const Icon(Icons.close,
                                              size: 12, color: Colors.white),
                                        ),
                                      ),
                                    ),
                                ],
                              ),
                          ],
                        ),
                    ],
                  ),
                ),
                const SizedBox(height: 10),

                // SECTION 5: Rif. punto DA (with draggable perspective pin)
                _ReferencePhotoCard(
                  title: '5. Rif. DA ($fromTarget)',
                  imagePath: _refDaImgPath,
                  photoSource: widget.photoSource,
                  canEdit: (_refDaRawPath != null || _refDaImgPath != null) &&
                      !isClosed,
                  disabled: isClosed,
                  pinCoordsText: _refDaImgPath != null
                      ? 'Pin ${_refDaParams.xPct.toStringAsFixed(0)}%, ${_refDaParams.yPct.toStringAsFixed(0)}%'
                      : null,
                  onCapture: () => _pickAndCalibrateRef(isDa: true),
                  onEdit: () => _reEditRefCrosshair(isDa: true),
                  onRemove: () => setState(() {
                    _refDaImgPath = null;
                    _refDaRawPath = null;
                    _refDaParams = CrosshairParams.defaults;
                  }),
                ),
                const SizedBox(height: 8),

                // SECTION 6: Rif. punto A (with draggable perspective pin)
                _ReferencePhotoCard(
                  title: '6. Rif. punto $toTarget',
                  imagePath: _refAImgPath,
                  photoSource: widget.photoSource,
                  canEdit: (_refARawPath != null || _refAImgPath != null) &&
                      !isClosed,
                  disabled: isClosed,
                  pinCoordsText: _refAImgPath != null
                      ? 'Pin ${_refAParams.xPct.toStringAsFixed(0)}%, ${_refAParams.yPct.toStringAsFixed(0)}%'
                      : null,
                  onCapture: () => _pickAndCalibrateRef(isDa: false),
                  onEdit: () => _reEditRefCrosshair(isDa: false),
                  onRemove: () => setState(() {
                    _refAImgPath = null;
                    _refARawPath = null;
                    _refAParams = CrosshairParams.defaults;
                  }),
                ),
                const SizedBox(height: 12),

                FilledButton.icon(
                  style: FilledButton.styleFrom(
                    backgroundColor: const Color(0xFF6E8B6B),
                    minimumSize: const Size.fromHeight(46),
                  ),
                  onPressed: isClosed ? null : _savePoint,
                  icon: const Icon(Icons.add_circle_outline),
                  label: Text(
                    isClosed
                        ? 'Progetto chiuso (riapri con Modifica)'
                        : 'Aggiungi punto a tabella',
                    style: const TextStyle(fontWeight: FontWeight.w700),
                  ),
                ),
              ],
            ),
          ),
        ),
        const SizedBox(height: 10),
        if (widget.projectPoints.isNotEmpty)
          Card(
            color: sageSubCard,
            surfaceTintColor: Colors.transparent,
            margin: EdgeInsets.zero,
            child: ListView.separated(
              shrinkWrap: true,
              physics: const NeverScrollableScrollPhysics(),
              itemCount: widget.projectPoints.length,
              separatorBuilder: (_, __) => const Divider(height: 1),
              itemBuilder: (_, idx) {
                final pt = widget.projectPoints[idx];
                return ListTile(
                  dense: true,
                  leading: CircleAvatar(
                    radius: 13,
                    backgroundColor: const Color(0xFFEA580C),
                    child: Text(
                      '${idx + 1}',
                      style: const TextStyle(
                          color: Colors.white,
                          fontSize: 11,
                          fontWeight: FontWeight.w700),
                    ),
                  ),
                  title: Text(
                    '${pt.measure.isEmpty ? "-" : "${pt.measure} m"} (${pt.fromPoint.isEmpty ? "-" : pt.fromPoint} → ${pt.toPoint.isEmpty ? "-" : pt.toPoint})',
                    style: const TextStyle(fontWeight: FontWeight.w600),
                  ),
                  subtitle: Text(
                    [
                      if (pt.notes.isNotEmpty) pt.notes,
                      '${widget.activeProject.getPlanLabel(pt.planIndex)}${pt.planParams != null || pt.planFromParams != null ? " ✓" : ""}',
                    ].join(' · '),
                  ),
                  trailing: IconButton(
                    icon: const Icon(Icons.delete_outline,
                        color: Color(0xFFDC2626)),
                    onPressed:
                        isClosed ? null : () => widget.onDeletePoint(pt.id),
                  ),
                );
              },
            ),
          ),
        ],
      ),
    );
  }
}

class _ReferencePhotoCard extends StatelessWidget {
  final String title;
  final String? imagePath;
  final PhotoSource photoSource;
  final bool canEdit;
  final bool disabled;
  final String? pinCoordsText;
  final VoidCallback onCapture;
  final VoidCallback onEdit;
  final VoidCallback onRemove;

  const _ReferencePhotoCard({
    required this.title,
    required this.imagePath,
    required this.photoSource,
    required this.canEdit,
    required this.disabled,
    this.pinCoordsText,
    required this.onCapture,
    required this.onEdit,
    required this.onRemove,
  });

  @override
  Widget build(BuildContext context) {
    final hasImg = imagePath != null &&
        imagePath!.isNotEmpty &&
        File(imagePath!).existsSync();
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final cardBg = isDark ? const Color(0xFF2E372B) : const Color(0xFFE9EEE7);
    final borderCol =
        isDark ? const Color(0xFF424F3E) : const Color(0xFF8A9B83);

    return Container(
      padding: const EdgeInsets.all(10),
      decoration: BoxDecoration(
        color: cardBg,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: borderCol),
      ),
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  title,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                      fontSize: 12, fontWeight: FontWeight.w700),
                ),
                if (hasImg && pinCoordsText != null)
                  Text(
                    '$pinCoordsText · tocca per spostare',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 10.5,
                      color: isDark
                          ? const Color(0xFFACB9A6)
                          : const Color(0xFF4B5D47),
                    ),
                  ),
              ],
            ),
          ),
          if (hasImg) ...[
            Stack(
              clipBehavior: Clip.none,
              children: [
                InkWell(
                  onTap: () => showPhotoPreviewModal(
                    context,
                    imagePath: imagePath!,
                    title: title,
                    onEditPin: canEdit ? onEdit : null,
                    editPinLabel: 'Sposta pin',
                  ),
                  borderRadius: BorderRadius.circular(8),
                  child: ClipRRect(
                    borderRadius: BorderRadius.circular(8),
                    child: SizedBox(
                      width: 60,
                      height: 44,
                      child: Stack(
                        fit: StackFit.expand,
                        children: [
                          Image.file(File(imagePath!), fit: BoxFit.cover),
                          if (canEdit)
                            Align(
                              alignment: Alignment.bottomCenter,
                              child: Container(
                                width: double.infinity,
                                color: Colors.black.withAlpha(170),
                                padding:
                                    const EdgeInsets.symmetric(vertical: 1.5),
                                child: const Text(
                                  'Pin',
                                  textAlign: TextAlign.center,
                                  style: TextStyle(
                                    color: Colors.white,
                                    fontSize: 9,
                                    fontWeight: FontWeight.w700,
                                  ),
                                ),
                              ),
                            ),
                        ],
                      ),
                    ),
                  ),
                ),
                if (!disabled)
                  Positioned(
                    right: -4,
                    top: -4,
                    child: InkWell(
                      onTap: onRemove,
                      child: Container(
                        width: 17,
                        height: 17,
                        decoration: const BoxDecoration(
                          color: Color(0xFFDC2626),
                          shape: BoxShape.circle,
                        ),
                        child: const Icon(Icons.close,
                            size: 11, color: Colors.white),
                      ),
                    ),
                  ),
              ],
            ),
            if (canEdit) ...[
              const SizedBox(width: 6),
              IconButton(
                style: IconButton.styleFrom(
                  backgroundColor: Colors.black87,
                  foregroundColor: Colors.white,
                  minimumSize: const Size(36, 36),
                ),
                onPressed: onEdit,
                tooltip: 'Sposta pin sul prospetto',
                icon: const Icon(Icons.open_with, size: 17),
              ),
            ],
            const SizedBox(width: 6),
          ],
          FilledButton.icon(
            style: FilledButton.styleFrom(
              backgroundColor: const Color(0xFFEA580C),
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 10),
              minimumSize: Size.zero,
            ),
            onPressed: disabled ? null : onCapture,
            icon: Icon(
              photoSource == PhotoSource.gallery
                  ? Icons.image_outlined
                  : Icons.gps_fixed,
              size: 15,
            ),
            label: Text(
              photoSource == PhotoSource.gallery ? 'Galleria' : 'Scatta',
              style: const TextStyle(fontSize: 12),
            ),
          ),
        ],
      ),
    );
  }
}

class _PlanThumbnailOverlay extends StatefulWidget {
  final String planImgPath;
  final CrosshairParams? fromParams;
  final CrosshairParams? toParams;
  final String fromLabelText;
  final String labelText;
  final String measureText;

  const _PlanThumbnailOverlay({
    required this.planImgPath,
    required this.fromParams,
    required this.toParams,
    required this.fromLabelText,
    required this.labelText,
    required this.measureText,
  });

  @override
  State<_PlanThumbnailOverlay> createState() => _PlanThumbnailOverlayState();
}

class _PlanThumbnailOverlayState extends State<_PlanThumbnailOverlay> {
  ui.Image? _reticleImg;

  @override
  void initState() {
    super.initState();
    loadTransparentReticleImage().then((img) {
      if (mounted) setState(() => _reticleImg = img);
    });
  }

  @override
  Widget build(BuildContext context) {
    return Stack(
      fit: StackFit.expand,
      children: [
        Image.file(File(widget.planImgPath), fit: BoxFit.cover),
        CustomPaint(
          painter: _PlanThumbPainter(
            reticleImg: _reticleImg,
            fromParams: widget.fromParams,
            toParams: widget.toParams,
            fromLabelText: widget.fromLabelText,
            labelText: widget.labelText,
            measureText: widget.measureText,
          ),
        ),
      ],
    );
  }
}

class _PlanThumbPainter extends CustomPainter {
  final ui.Image? reticleImg;
  final CrosshairParams? fromParams;
  final CrosshairParams? toParams;
  final String fromLabelText;
  final String labelText;
  final String measureText;

  const _PlanThumbPainter({
    required this.reticleImg,
    required this.fromParams,
    required this.toParams,
    required this.fromLabelText,
    required this.labelText,
    required this.measureText,
  });

  @override
  void paint(Canvas canvas, Size size) {
    if (fromParams != null && toParams != null) {
      drawPlanQuotaSegmentOverlay(
        canvas,
        size,
        fromParams: fromParams!,
        toParams: toParams!,
        measureLabel: measureText,
      );
    }
    if (fromParams != null) {
      drawPlanMarkerOverlay(
        canvas,
        size,
        fromParams!,
        fromLabelText,
        reticle: reticleImg,
        variant: 'DA',
      );
    }
    if (toParams != null) {
      drawPlanMarkerOverlay(
        canvas,
        size,
        toParams!,
        labelText,
        reticle: reticleImg,
        variant: 'A',
      );
    }
  }

  @override
  bool shouldRepaint(covariant _PlanThumbPainter oldDelegate) =>
      oldDelegate.fromParams != fromParams ||
      oldDelegate.toParams != toParams ||
      oldDelegate.fromLabelText != fromLabelText ||
      oldDelegate.labelText != labelText ||
      oldDelegate.measureText != measureText ||
      oldDelegate.reticleImg != reticleImg;
}
