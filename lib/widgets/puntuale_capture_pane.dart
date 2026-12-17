import 'dart:io';
import 'dart:ui' as ui;
import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';
import '../models/survey_models.dart';
import '../services/crosshair_renderer.dart';
import '../services/plan_resolver.dart';
import 'crosshair_editor_modal.dart';
import 'photo_preview_modal.dart';
import 'plan_point_modal.dart';
import 'package:flutter/foundation.dart';

class PuntualeCapturePane extends StatefulWidget {
  final SurveyProject activeProject;
  final List<SurveyPoint> projectPoints;
  final PhotoSource photoSource;
  final ValueChanged<SurveyPoint> onAddPoint;
  final ValueChanged<int> onDeletePoint;
  final Future<void> Function(int planNumber) onCapturePlan;

  const PuntualeCapturePane({
    super.key,
    required this.activeProject,
    required this.projectPoints,
    required this.photoSource,
    required this.onAddPoint,
    required this.onDeletePoint,
    required this.onCapturePlan,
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

  Future<void> _pickScreenPhoto() async {
    final picked =
        await _picker.pickImage(source: _pickerSource, imageQuality: 88);
    if (picked != null && mounted) {
      setState(() => _screenImgPath = picked.path);
    }
  }

  Future<void> _openMeasureExtractHelper() async {
    final ctrl = TextEditingController(text: _measureCtrl.text);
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
            const SizedBox(height: 10),
            TextField(
              controller: ctrl,
              autofocus: true,
              keyboardType: TextInputType.text,
              decoration: const InputDecoration(
                labelText: 'Testo o numero (es. 4.285 m)',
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
              Navigator.of(ctx).pop(
                  clean!.isNotEmpty ? clean : sanitizeDistoMeasureInput(ctrl.text));
            },
            child: const Text('Applica'),
          ),
        ],
      ),
    );
    ctrl.dispose();
    if (extracted != null && extracted.isNotEmpty && mounted) {
      setState(() => _measureCtrl.text = extracted);
    }
  }

  Future<void> _pickAndCalibrateRef({required bool isDa}) async {
    final picked =
        await _picker.pickImage(source: _pickerSource, imageQuality: 90);
    if (picked == null || !mounted) return;
    final initial = isDa ? _refDaParams : _refAParams;
    final result = await showCrosshairEditorModal(
      context,
      rawImgPath: picked.path,
      initialParams: initial,
      isDa: isDa,
      toPointLabel: _toCtrl.text.trim(),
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
      // Fallback: still keep raw image if dismissed
      final burned = kIsWeb
          ? null
          : await saveBurnedCrosshairFile(
        picked.path,
        initial,
        isDa ? 'ref_da' : 'ref_a', // <-- terzo parametro posizionale String prefix
        toPointLabel: _toCtrl.text.trim(),
      );

      if (!mounted) return;
      setState(() {
        if (isDa) {
          _refDaRawPath = picked.path;
          _refDaImgPath = burned;
        } else {
          _refARawPath = picked.path;
          _refAImgPath = burned;
        }
      });
    }
  }

  Future<void> _reEditRefCrosshair({required bool isDa}) async {
    final raw = isDa ? _refDaRawPath : _refARawPath;
    if (raw == null) return;
    final result = await showCrosshairEditorModal(
      context,
      rawImgPath: raw,
      initialParams: isDa ? _refDaParams : _refAParams,
      isDa: isDa,
      toPointLabel: _toCtrl.text.trim(),
    );
    if (result == null || !mounted) return;
    setState(() {
      if (isDa) {
        _refDaParams = result.params;
        _refDaImgPath = result.burnedImgPath;
      } else {
        _refAParams = result.params;
        _refAImgPath = result.burnedImgPath;
      }
    });
  }

  Future<void> _openPlanMarkerEditor() async {
    String? planPath = _planIndex == 1
        ? widget.activeProject.plan1ImgPath
        : widget.activeProject.plan2ImgPath;
    if (planPath == null || !File(planPath).existsSync()) {
      await widget.onCapturePlan(_planIndex);
      if (!mounted) return;
      planPath = _planIndex == 1
          ? widget.activeProject.plan1ImgPath
          : widget.activeProject.plan2ImgPath;
      if (planPath == null || !File(planPath).existsSync()) return;
    }

    final existing = resolvePlanOverlayMarkers(widget.projectPoints, _planIndex, excludePointId: 0);
    final res = await showPlanPointModal(
      context,
      planImgPath: planPath,
      planIndex: _planIndex,
      initialToParams: _planParams,
      initialFromParams: _planFromParams,
      fromLabelText: _fromCtrl.text.trim(),
      labelText: _toCtrl.text.trim(),
      measureText: formatMeasureQuotaLabel(_measureCtrl.text),
      existingMarkers: existing,
    );
    if (res == null || !mounted) return;
    setState(() {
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
      planIndex: _planIndex,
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
    final isClassic = widget.activeProject.distoModel == DistoModel.classic;
    final distoAsset =
        isClassic ? 'assets/disto_classic.png' : 'assets/disto_d5.png';
    final distoTitle =
        isClassic ? 'Leica DISTO Classic' : 'Leica DISTO D5';

    final selectedPlanPath = _planIndex == 1
        ? widget.activeProject.plan1ImgPath
        : widget.activeProject.plan2ImgPath;
    final hasPlanImg = selectedPlanPath != null &&
        selectedPlanPath.isNotEmpty &&
        File(selectedPlanPath).existsSync();

    final toTarget = _toCtrl.text.trim().isEmpty
        ? 'AL PUNTO'
        : _toCtrl.text.trim();
    final fromTarget = _fromCtrl.text.trim().isEmpty
        ? 'DA PUNTO'
        : _fromCtrl.text.trim();

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Card(
          margin: EdgeInsets.zero,
          child: Padding(
            padding: const EdgeInsets.all(12),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                // Header row + clickable DISTO thumb
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    const Text(
                      'Nuova battuta / punto',
                      style:
                          TextStyle(fontSize: 13.5, fontWeight: FontWeight.w800),
                    ),
                    InkWell(
                      borderRadius: BorderRadius.circular(8),
                      onTap: () => showDialog<void>(
                        context: context,
                        builder: (ctx) => Dialog(
                          backgroundColor: const Color(0xFF1C1917),
                          child: Padding(
                            padding: const EdgeInsets.all(16),
                            child: Column(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Text(
                                  distoTitle,
                                  style: const TextStyle(
                                    color: Colors.white,
                                    fontWeight: FontWeight.w700,
                                  ),
                                ),
                                const SizedBox(height: 12),
                                Image.asset(distoAsset,
                                    height: 220, fit: BoxFit.contain),
                                const SizedBox(height: 8),
                                TextButton(
                                  onPressed: () => Navigator.of(ctx).pop(),
                                  child: const Text('Chiudi'),
                                ),
                              ],
                            ),
                          ),
                        ),
                      ),
                      child: Container(
                        padding: const EdgeInsets.symmetric(
                            horizontal: 8, vertical: 4),
                        decoration: BoxDecoration(
                          borderRadius: BorderRadius.circular(8),
                          border:
                              Border.all(color: Theme.of(context).dividerColor),
                        ),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            ClipRRect(
                              borderRadius: BorderRadius.circular(3),
                              child: Image.asset(
                                distoAsset,
                                width: 13,
                                height: 18,
                                fit: BoxFit.cover,
                                errorBuilder: (_, __, ___) => const Icon(
                                    Icons.straighten,
                                    size: 14,
                                    color: Color(0xFFE30613)),
                              ),
                            ),
                            const SizedBox(width: 5),
                            Text(
                              isClassic ? 'Classic' : 'D5',
                              style: const TextStyle(
                                  fontSize: 11, fontWeight: FontWeight.w700),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 10),

                // ROW 1: Foto dello schermo + Misura (m)
                Container(
                  padding: const EdgeInsets.all(10),
                  decoration: BoxDecoration(
                    color: Theme.of(context)
                        .colorScheme
                        .surfaceContainerHighest
                        .withAlpha(110),
                    borderRadius: BorderRadius.circular(12),
                    border: Border.all(color: Theme.of(context).dividerColor),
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
                          if (_screenImgPath != null)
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

                // PLAN 1 / PLAN 2 card + live thumbnail preview
                Container(
                  padding: const EdgeInsets.all(10),
                  decoration: BoxDecoration(
                    color: Theme.of(context)
                        .colorScheme
                        .surfaceContainerHighest
                        .withAlpha(110),
                    borderRadius: BorderRadius.circular(12),
                    border: Border.all(color: Theme.of(context).dividerColor),
                  ),
                  child: Row(
                    children: [
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Wrap(
                              spacing: 6,
                              crossAxisAlignment: WrapCrossAlignment.center,
                              children: [
                                const Text(
                                  'Planimetria',
                                  style: TextStyle(
                                      fontSize: 12,
                                      fontWeight: FontWeight.w700),
                                ),
                                for (final idx in [1, 2])
                                  ChoiceChip(
                                    label: Text('PLAN $idx',
                                        style: const TextStyle(fontSize: 11)),
                                    selected: _planIndex == idx,
                                    onSelected: isClosed
                                        ? null
                                        : (_) => setState(() {
                                              if (_planIndex != idx) {
                                                _planIndex = idx;
                                                _planParams = null;
                                                _planFromParams = null;
                                              }
                                            }),
                                  ),
                              ],
                            ),
                            const SizedBox(height: 4),
                            Text(
                              hasPlanImg
                                  ? (_planParams != null ||
                                          _planFromParams != null
                                      ? 'Quota: ${_fromCtrl.text.trim().isEmpty ? "DA" : _fromCtrl.text.trim()} → ${_toCtrl.text.trim().isEmpty ? "Punto" : _toCtrl.text.trim()}'
                                      : 'Tocca miniatura per mettere reticolo')
                                  : 'Carica Plan $_planIndex o tocca a destra',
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
                              onTap:
                                  isClosed ? null : _openPlanMarkerEditor,
                              borderRadius: BorderRadius.circular(10),
                              child: ClipRRect(
                                borderRadius: BorderRadius.circular(10),
                                child: SizedBox(
                                  width: 96,
                                  height: 64,
                                  child: Stack(
                                    fit: StackFit.expand,
                                    children: [
                                      _PlanThumbnailOverlay(
                                        planImgPath: selectedPlanPath,
                                        fromParams: _planFromParams,
                                        toParams: _planParams,
                                        fromLabelText:
                                            _fromCtrl.text.trim().isEmpty
                                                ? 'DA'
                                                : _fromCtrl.text.trim(),
                                        labelText: _toCtrl.text.trim().isEmpty
                                            ? 'Punto'
                                            : _toCtrl.text.trim(),
                                        measureText: formatMeasureQuotaLabel(
                                            _measureCtrl.text),
                                      ),
                                      Align(
                                        alignment: Alignment.bottomCenter,
                                        child: Container(
                                          width: double.infinity,
                                          color: Colors.black.withAlpha(175),
                                          padding: const EdgeInsets.symmetric(
                                              vertical: 2),
                                          child: Text(
                                            (_planParams != null ||
                                                    _planFromParams != null)
                                                ? 'Modifica'
                                                : 'Reticolo',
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
                        )
                      else
                        OutlinedButton.icon(
                          onPressed: isClosed ? null : _openPlanMarkerEditor,
                          icon: const Icon(Icons.map_outlined, size: 16),
                          label: Text('Plan $_planIndex'),
                        ),
                    ],
                  ),
                ),
                const SizedBox(height: 10),

                // SECTION 5: Rif. punto DA (compact reference photo row)
                _ReferencePhotoCard(
                  title: '5. Rif. DA ($fromTarget)',
                  imagePath: _refDaImgPath,
                  photoSource: widget.photoSource,
                  canEdit: _refDaRawPath != null && !isClosed,
                  disabled: isClosed,
                  onCapture: () => _pickAndCalibrateRef(isDa: true),
                  onEdit: () => _reEditRefCrosshair(isDa: true),
                  onRemove: () => setState(() {
                    _refDaImgPath = null;
                    _refDaRawPath = null;
                    _refDaParams = CrosshairParams.defaults;
                  }),
                ),
                const SizedBox(height: 8),

                // SECTION 6: Rif. punto A
                _ReferencePhotoCard(
                  title: '6. Rif. punto $toTarget',
                  imagePath: _refAImgPath,
                  photoSource: widget.photoSource,
                  canEdit: _refARawPath != null && !isClosed,
                  disabled: isClosed,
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
                      'PLAN ${pt.planIndex}${pt.planParams != null || pt.planFromParams != null ? " ✓" : ""}',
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
    );
  }
}

class _ReferencePhotoCard extends StatelessWidget {
  final String title;
  final String? imagePath;
  final PhotoSource photoSource;
  final bool canEdit;
  final bool disabled;
  final VoidCallback onCapture;
  final VoidCallback onEdit;
  final VoidCallback onRemove;

  const _ReferencePhotoCard({
    required this.title,
    required this.imagePath,
    required this.photoSource,
    required this.canEdit,
    required this.disabled,
    required this.onCapture,
    required this.onEdit,
    required this.onRemove,
  });

  @override
  Widget build(BuildContext context) {
    final hasImg = imagePath != null &&
        imagePath!.isNotEmpty &&
        File(imagePath!).existsSync();

    return Container(
      padding: const EdgeInsets.all(10),
      decoration: BoxDecoration(
        color: Theme.of(context)
            .colorScheme
            .surfaceContainerHighest
            .withAlpha(110),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: Theme.of(context).dividerColor),
      ),
      child: Row(
        children: [
          Expanded(
            child: Text(
              title,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w700),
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
                  ),
                  child: ClipRRect(
                    borderRadius: BorderRadius.circular(8),
                    child: Image.file(
                      File(imagePath!),
                      width: 44,
                      height: 36,
                      fit: BoxFit.cover,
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
                tooltip: 'Regola mirino',
                icon: const Icon(Icons.tune, size: 17),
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
        // reticleImg: reticleImg,
        variant: 'DA',
      );
    }
    if (toParams != null) {
      drawPlanMarkerOverlay(
        canvas,
        size,
        toParams!,
        labelText,
        // reticleImg: reticleImg,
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
