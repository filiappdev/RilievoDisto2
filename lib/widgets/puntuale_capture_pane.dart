import 'dart:io';
import 'dart:ui' as ui;
import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';
import '../models/survey_models.dart';
import '../services/crosshair_renderer.dart';
import '../services/disto_ocr_service.dart';
import '../services/plan_resolver.dart';
import '../services/platform_capabilities.dart';
import 'camera_crosshair_modal.dart';
import 'crosshair_editor_modal.dart';
import 'disto_model_toggle.dart';
import 'photo_preview_modal.dart';
import 'plan_point_modal.dart';

class PuntualeCapturePane extends StatefulWidget {
  final SurveyProject activeProject;
  final List<SurveyPoint> projectPoints;
  final PhotoSource photoSource;
  final ValueChanged<SurveyPoint> onAddPoint;
  final ValueChanged<SurveyPoint> onUpdatePoint;
  final ValueChanged<int> onDeletePoint;
  final VoidCallback onUnlockProject;
  final int? editingPointId;
  final ValueChanged<int?>? onEditingPointIdChanged;
  final ValueChanged<DistoModel> onDistoModelChanged;
  final Future<String?> Function(int planNumber, {ImageSource? sourceOverride})
      onCapturePlan;
  final ValueChanged<int> onRemovePlan;
  final void Function(int planNumber, String label) onRenamePlan;

  const PuntualeCapturePane({
    super.key,
    required this.activeProject,
    required this.projectPoints,
    required this.photoSource,
    required this.onAddPoint,
    required this.onUpdatePoint,
    required this.onDeletePoint,
    required this.onUnlockProject,
    this.editingPointId,
    this.onEditingPointIdChanged,
    required this.onDistoModelChanged,
    required this.onCapturePlan,
    required this.onRemovePlan,
    required this.onRenamePlan,
  });

  @override
  State<PuntualeCapturePane> createState() => _PuntualeCapturePaneState();
}

class _PuntualeCapturePaneState extends State<PuntualeCapturePane> {
  final _formKey = GlobalKey();
  final _measureCtrl = TextEditingController();
  final _fromCtrl = TextEditingController(text: '');
  final _toCtrl = TextEditingController(text: '');
  final _notesCtrl = TextEditingController();
  final _picker = ImagePicker();

  int? _editingPointId;
  DistoModel? _editingDistoModel;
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

  SurveyPoint? _findPointById(int? id) {
    if (id == null) return null;
    for (final pt in widget.projectPoints) {
      if (pt.id == id) return pt;
    }
    return null;
  }

  int _pointDisplayNumber(int? id) {
    if (id == null) return 0;
    final idx = widget.projectPoints.indexWhere((p) => p.id == id);
    return idx >= 0 ? idx + 1 : 0;
  }

  DistoModel get _effectiveDistoModel => _editingPointId != null
      ? (_editingDistoModel ?? widget.activeProject.distoModel)
      : widget.activeProject.distoModel;

  @override
  void initState() {
    super.initState();
    DistoOcrService.instance.warmUp();
    if (widget.editingPointId != null) {
      final pt = _findPointById(widget.editingPointId);
      if (pt != null) {
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (mounted) _loadPointIntoForm(pt, notifyParent: false);
        });
      }
    }
  }

  @override
  void didUpdateWidget(covariant PuntualeCapturePane oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.activeProject.id != widget.activeProject.id) {
      _clearForm(notifyParent: false);
      return;
    }
    if (widget.editingPointId != null &&
        widget.editingPointId != _editingPointId) {
      final pt = _findPointById(widget.editingPointId);
      if (pt != null) {
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (mounted) _loadPointIntoForm(pt, notifyParent: false);
        });
      }
    } else if (_editingPointId != null &&
        _findPointById(_editingPointId) == null) {
      _clearForm(notifyParent: false);
    }
  }

  @override
  void dispose() {
    _measureCtrl.dispose();
    _fromCtrl.dispose();
    _toCtrl.dispose();
    _notesCtrl.dispose();
    super.dispose();
  }

  void _clearForm({bool notifyParent = true}) {
    _measureCtrl.clear();
    _notesCtrl.clear();
    setState(() {
      _editingPointId = null;
      _editingDistoModel = null;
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
    if (notifyParent) {
      widget.onEditingPointIdChanged?.call(null);
    }
  }

  void _cancelEdit() {
    _fromCtrl.clear();
    _toCtrl.clear();
    _clearForm(notifyParent: true);
  }

  void _loadPointIntoForm(
    SurveyPoint pt, {
    bool notifyParent = true,
    bool scrollToForm = true,
  }) {
    _measureCtrl.text = pt.measure;
    _fromCtrl.text = pt.fromPoint;
    _toCtrl.text = pt.toPoint;
    _notesCtrl.text = pt.notes;
    setState(() {
      _editingPointId = pt.id;
      _editingDistoModel = pt.distoModel;
      _screenImgPath = pt.screenImgPath;
      _planIndex = pt.planIndex;
      _planParams = pt.planParams;
      _planFromParams = pt.planFromParams;
      _refDaImgPath = pt.refDaImgPath;
      _refDaRawPath = pt.refDaRawPath;
      _refDaParams = pt.refDaParams;
      _refAImgPath = pt.refAImgPath;
      _refARawPath = pt.refARawPath;
      _refAParams = pt.refAParams;
    });
    if (notifyParent) {
      widget.onEditingPointIdChanged?.call(pt.id);
    }
    if (scrollToForm) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        final ctx = _formKey.currentContext;
        if (ctx != null && ctx.mounted) {
          Scrollable.ensureVisible(
            ctx,
            duration: const Duration(milliseconds: 280),
            curve: Curves.easeOutCubic,
            alignment: 0.0,
          );
        }
      });
    }
  }

  Future<bool> _promptUnlockProject(String actionLabel) async {
    final unlock = await showDialog<bool>(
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
    if (unlock != true || !mounted) return false;
    widget.onUnlockProject();
    return true;
  }

  Future<void> _requestEditPoint(SurveyPoint pt) async {
    final isClosed = widget.activeProject.status == ProjectStatus.closed;
    if (isClosed) {
      final unlocked = await _promptUnlockProject('modificare questo punto');
      if (!unlocked || !mounted) return;
    }
    _loadPointIntoForm(pt);
    final numLabel = _pointDisplayNumber(pt.id);
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          'Punto ${numLabel > 0 ? "#$numLabel " : ""}caricato nel modulo: modifica i campi e premi "Salva modifiche".',
        ),
        duration: const Duration(seconds: 2),
      ),
    );
  }

  Future<void> _confirmDeletePoint(SurveyPoint pt, int displayNumber) async {
    final isClosed = widget.activeProject.status == ProjectStatus.closed;
    if (isClosed) {
      final unlocked = await _promptUnlockProject('eliminare questo punto');
      if (!unlocked || !mounted) return;
    }
    if (!mounted) return;
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text('Eliminare il punto #$displayNumber?'),
        content: Text(
          'Misura: ${pt.measure.isEmpty ? "-" : "${pt.measure} m"} (${pt.fromPoint.isEmpty ? "-" : pt.fromPoint} → ${pt.toPoint.isEmpty ? "-" : pt.toPoint}).',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: const Text('Annulla'),
          ),
          FilledButton(
            style: FilledButton.styleFrom(
              backgroundColor: const Color(0xFFDC2626),
            ),
            onPressed: () => Navigator.of(ctx).pop(true),
            child: const Text('Elimina'),
          ),
        ],
      ),
    );
    if (ok != true || !mounted) return;
    if (_editingPointId == pt.id) {
      _cancelEdit();
    }
    widget.onDeletePoint(pt.id);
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
    final activeModel = modelOverride ?? _effectiveDistoModel;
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

  Future<void> _pickScreenPhoto({ImageSource? sourceOverride}) async {
    final picked = await pickSurveyImage(
      _picker,
      preferredSource: sourceOverride ?? _pickerSource,
      imageQuality: 88,
    );
    if (picked != null && mounted) {
      setState(() => _screenImgPath = picked.path);
      await _runOcrOnImage(picked.path);
    }
  }

  Future<void> _openMeasureExtractHelper() async {
    final ctrl = TextEditingController(text: _measureCtrl.text);
    String? helperAction;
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
                        helperAction = 'OCR';
                        Navigator.of(ctx).pop();
                      },
                icon: const Icon(Icons.refresh, size: 17),
                label: const Text('Rileggi foto OCR'),
              ),
            ],
            const SizedBox(height: 8),
            Wrap(
              spacing: 6,
              runSpacing: 6,
              children: [
                OutlinedButton.icon(
                  onPressed: () {
                    helperAction = 'CAMERA';
                    Navigator.of(ctx).pop();
                  },
                  icon: const Icon(Icons.camera_alt_outlined, size: 16),
                  label: const Text('Camera', style: TextStyle(fontSize: 12)),
                ),
                OutlinedButton.icon(
                  onPressed: () {
                    helperAction = 'GALLERY';
                    Navigator.of(ctx).pop();
                  },
                  icon: const Icon(Icons.photo_library_outlined, size: 16),
                  label: const Text('Galleria', style: TextStyle(fontSize: 12)),
                ),
              ],
            ),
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
    Future<void>.delayed(const Duration(milliseconds: 350), ctrl.dispose);
    if (helperAction == 'OCR' && _screenImgPath != null && mounted) {
      await _runOcrOnImage(_screenImgPath!);
      return;
    }
    if (helperAction == 'CAMERA' && mounted) {
      await _pickScreenPhoto(sourceOverride: ImageSource.camera);
      return;
    }
    if (helperAction == 'GALLERY' && mounted) {
      await _pickScreenPhoto(sourceOverride: ImageSource.gallery);
      return;
    }
    if (extracted != null && extracted.isNotEmpty && mounted) {
      setState(() => _measureCtrl.text = extracted);
    }
  }

  bool _hasBurnedRefPin({required bool isDa}) {
    final img = isDa ? _refDaImgPath : _refAImgPath;
    final raw = isDa ? _refDaRawPath : _refARawPath;
    if (img == null || img.isEmpty) return false;
    // If raw is null (legacy point) or differs from burned img, a crosshair was burned.
    return raw == null || img != raw;
  }

  Future<void> _captureRefWithLiveCrosshair({required bool isDa}) async {
    final initial = isDa ? _refDaParams : _refAParams;
    final ptLabel = isDa ? _fromCtrl.text.trim() : _toCtrl.text.trim();
    final measLabel = formatMeasureQuotaLabel(_measureCtrl.text);
    final res = await showLiveCameraCrosshairModal(
      context,
      initialParams: initial,
      isDa: isDa,
      toPointLabel: _toCtrl.text.trim(),
      pointLabel: ptLabel,
      measureLabel: measLabel,
    );
    if (res == null || !mounted) return;
    setState(() {
      if (isDa) {
        _refDaRawPath = res.rawImgPath;
        _refDaImgPath = res.burnedImgPath;
        _refDaParams = res.params;
      } else {
        _refARawPath = res.rawImgPath;
        _refAImgPath = res.burnedImgPath;
        _refAParams = res.params;
      }
    });
    if (!res.hasPinBurned) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text(
            'Foto caricata da galleria. Tocca "Metti pin" quando vuoi posizionare il reticolo.',
          ),
          duration: Duration(seconds: 2),
        ),
      );
    }
  }

  Future<void> _pickRefFromGallery({required bool isDa}) async {
    final picked = await pickSurveyImage(
      _picker,
      preferredSource: ImageSource.gallery,
      imageQuality: 90,
    );
    if (picked == null || !mounted) return;
    setState(() {
      if (isDa) {
        _refDaRawPath = picked.path;
        _refDaImgPath = picked.path;
        _refDaParams = CrosshairParams.defaults;
      } else {
        _refARawPath = picked.path;
        _refAImgPath = picked.path;
        _refAParams = CrosshairParams.defaults;
      }
    });
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(
        content: Text(
          'Foto caricata da galleria. Tocca "Metti pin" per aggiungere il reticolo.',
        ),
        duration: Duration(seconds: 2),
      ),
    );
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
    if (_editingPointId != null) return _planIndex;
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
    final newPath = await widget.onCapturePlan(nextIdx, sourceOverride: src);
    if (!mounted) return;
    if (newPath != null && newPath.isNotEmpty) {
      setState(() {
        _planIndex = nextIdx;
        _planParams = null;
        _planFromParams = null;
      });
    }
  }

  Future<void> _captureNewPlan(ImageSource source) async {
    final nextIdx = widget.activeProject.nextPlanIndex;
    final newPath = await widget.onCapturePlan(nextIdx, sourceOverride: source);
    if (!mounted) return;
    if (newPath != null && newPath.isNotEmpty) {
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
    Future<void>.delayed(const Duration(milliseconds: 350), ctrl.dispose);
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

    final existing = resolvePlanOverlayMarkers(
      widget.projectPoints,
      targetIdx,
      excludePointId: _editingPointId,
    );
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
    final existing = _findPointById(_editingPointId);
    if (existing != null) {
      final ptNum = _pointDisplayNumber(existing.id);
      final updated = existing.copyWith(
        distoModel: _effectiveDistoModel,
        measure: m,
        fromPoint: _fromCtrl.text.trim(),
        toPoint: _toCtrl.text.trim(),
        notes: _notesCtrl.text.trim(),
        planIndex: _effectivePlanIndex,
        planParams: _planParams,
        clearPlanParams: _planParams == null,
        planFromParams: _planFromParams,
        clearPlanFromParams: _planFromParams == null,
        screenImgPath: _screenImgPath,
        clearScreenImgPath: _screenImgPath == null,
        refDaImgPath: _refDaImgPath,
        clearRefDaImgPath: _refDaImgPath == null,
        refDaRawPath: _refDaRawPath,
        clearRefDaRawPath: _refDaRawPath == null,
        refDaParams: _refDaParams,
        refAImgPath: _refAImgPath,
        clearRefAImgPath: _refAImgPath == null,
        refARawPath: _refARawPath,
        clearRefARawPath: _refARawPath == null,
        refAParams: _refAParams,
      );
      widget.onUpdatePoint(updated);
      _fromCtrl.clear();
      _toCtrl.clear();
      _clearForm(notifyParent: true);
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            'Punto ${ptNum > 0 ? "#$ptNum " : ""}aggiornato con successo.',
          ),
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
    _clearForm(notifyParent: true);
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(content: Text('Punto aggiunto alla tabella del rilievo.')),
    );
  }

  @override
  Widget build(BuildContext context) {
    final isClosed = widget.activeProject.status == ProjectStatus.closed;
    final isEditing = _editingPointId != null && _findPointById(_editingPointId) != null;
    final editingNum = isEditing ? _pointDisplayNumber(_editingPointId) : 0;
    final activeModel = _effectiveDistoModel;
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
    // High-contrast sage-green palette for outdoor sunlight readability
    final sageBg = isDark ? const Color(0xFF1F261D) : const Color(0xFFBCC7B7);
    final sageSubCard =
        isDark ? const Color(0xFF2D3629) : const Color(0xFFF6F8F4);
    final sageBorder =
        isDark ? const Color(0xFF6B7F66) : const Color(0xFF4B5E46);
    final inputFill = isDark ? const Color(0xFF141913) : Colors.white;
    final labelColor =
        isDark ? const Color(0xFFF3F7F1) : const Color(0xFF121A11);
    final mutedColor =
        isDark ? const Color(0xFFD2DDD0) : const Color(0xFF2E3C2B);
    final railColor =
        isDark ? const Color(0xFF8FA38A) : const Color(0xFF3E503A);
    final sageScheme = ColorScheme.fromSeed(
      seedColor: const Color(0xFF566B50),
      brightness: baseTheme.brightness,
    ).copyWith(
      surface: sageBg,
      surfaceContainerLow: sageBg,
      surfaceContainerHighest: sageSubCard,
      onSurface: labelColor,
    );

    final hasScreenCaptured =
        _screenImgPath != null && File(_screenImgPath!).existsSync();
    final hasFromVal = _fromCtrl.text.trim().isNotEmpty;
    final hasToVal = _toCtrl.text.trim().isNotEmpty;
    final hasNoteVal = _notesCtrl.text.trim().isNotEmpty;
    final hasRefDaCaptured =
        _refDaImgPath != null && File(_refDaImgPath!).existsSync();
    final hasRefACaptured =
        _refAImgPath != null && File(_refAImgPath!).existsSync();

    return Theme(
      data: baseTheme.copyWith(
        colorScheme: sageScheme,
        cardTheme: CardThemeData(
          color: sageBg,
          surfaceTintColor: Colors.transparent,
          elevation: 1.5,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(16),
            side: BorderSide(color: sageBorder, width: 1.2),
          ),
        ),
        inputDecorationTheme: baseTheme.inputDecorationTheme.copyWith(
          filled: true,
          fillColor: inputFill,
          hintStyle: TextStyle(
            color: isDark
                ? const Color(0xFF9FB09B)
                : const Color(0xFF4F5E4C),
            fontSize: 13,
            fontWeight: FontWeight.w500,
          ),
          border: OutlineInputBorder(
            borderRadius: BorderRadius.circular(10),
            borderSide: BorderSide(color: sageBorder, width: 1.2),
          ),
          enabledBorder: OutlineInputBorder(
            borderRadius: BorderRadius.circular(10),
            borderSide: BorderSide(color: sageBorder, width: 1.2),
          ),
          focusedBorder: OutlineInputBorder(
            borderRadius: BorderRadius.circular(10),
            borderSide: const BorderSide(color: Color(0xFFEA580C), width: 1.8),
          ),
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Card(
            key: _formKey,
            color: sageBg,
            surfaceTintColor: Colors.transparent,
            margin: EdgeInsets.zero,
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(16),
              side: BorderSide(
                color: isEditing ? const Color(0xFFEA580C) : sageBorder,
                width: isEditing ? 2.2 : 1.3,
              ),
            ),
            child: Padding(
              padding: const EdgeInsets.all(12),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                if (isClosed) ...[
                  Container(
                    padding: const EdgeInsets.symmetric(
                        horizontal: 10, vertical: 8),
                    decoration: BoxDecoration(
                      color: const Color(0xFFDC2626).withAlpha(28),
                      borderRadius: BorderRadius.circular(10),
                      border: Border.all(
                        color: const Color(0xFFDC2626).withAlpha(160),
                      ),
                    ),
                    child: Row(
                      children: [
                        const Icon(Icons.lock_outline,
                            size: 18, color: Color(0xFFB91C1C)),
                        const SizedBox(width: 8),
                        const Expanded(
                          child: Text(
                            'Progetto chiuso. Riaprilo per modificare misure, foto e planimetrie.',
                            style: TextStyle(
                              fontSize: 11.5,
                              fontWeight: FontWeight.w800,
                              color: Color(0xFFB91C1C),
                            ),
                          ),
                        ),
                        const SizedBox(width: 6),
                        FilledButton.icon(
                          style: FilledButton.styleFrom(
                            backgroundColor: const Color(0xFFDC2626),
                            foregroundColor: Colors.white,
                            padding: const EdgeInsets.symmetric(
                                horizontal: 10, vertical: 6),
                            minimumSize: Size.zero,
                          ),
                          onPressed: widget.onUnlockProject,
                          icon: const Icon(Icons.lock_open, size: 14),
                          label: const Text('Riapri',
                              style: TextStyle(
                                  fontSize: 11.5, fontWeight: FontWeight.w800)),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 10),
                ],
                if (isEditing && !isClosed) ...[
                  Container(
                    padding: const EdgeInsets.symmetric(
                        horizontal: 10, vertical: 8),
                    decoration: BoxDecoration(
                      color: const Color(0xFFEA580C).withAlpha(32),
                      borderRadius: BorderRadius.circular(10),
                      border: Border.all(
                          color: const Color(0xFFEA580C), width: 1.4),
                    ),
                    child: Row(
                      children: [
                        const Icon(Icons.edit_outlined,
                            size: 17, color: Color(0xFFC2410C)),
                        const SizedBox(width: 8),
                        Expanded(
                          child: Text(
                            'Modifica punto #$editingNum (puoi cambiare misura, foto, planimetria e mirini)',
                            style: TextStyle(
                              fontSize: 11.5,
                              fontWeight: FontWeight.w800,
                              color: isDark
                                  ? const Color(0xFFFED7AA)
                                  : const Color(0xFF7C2D12),
                            ),
                          ),
                        ),
                        TextButton(
                          style: TextButton.styleFrom(
                            padding: const EdgeInsets.symmetric(
                                horizontal: 8, vertical: 4),
                            minimumSize: Size.zero,
                            tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                          ),
                          onPressed: _cancelEdit,
                          child: const Text(
                            'Annulla',
                            style: TextStyle(
                              fontSize: 11.5,
                              fontWeight: FontWeight.w800,
                              color: Color(0xFFDC2626),
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 10),
                ],
                // Header row + interactive DISTO Classic / D5 selector
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Expanded(
                      child: Text(
                        isEditing
                            ? 'Modifica punto #$editingNum'
                            : 'Nuova battuta / punto',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 14,
                          fontWeight: FontWeight.w800,
                          color: labelColor,
                        ),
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
                        if (isEditing) {
                          setState(() => _editingDistoModel = nextModel);
                        } else {
                          widget.onDistoModelChanged(nextModel);
                        }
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

                // Foto dello schermo + Misura (m)
                _FlowStepRow(
                  isFirst: true,
                  isLast: false,
                  isDone: hasScreenCaptured ||
                      _measureCtrl.text.trim().isNotEmpty,
                  lineColor: railColor,
                  bottomSpacing: 10,
                  child: Container(
                    padding: const EdgeInsets.all(10),
                    decoration: BoxDecoration(
                      color: sageSubCard,
                      borderRadius: BorderRadius.circular(12),
                      border: Border.all(color: sageBorder, width: 1.25),
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Row(
                          mainAxisAlignment: MainAxisAlignment.spaceBetween,
                          children: [
                            Text(
                              'Foto dello schermo',
                              style: TextStyle(
                                fontSize: 12.5,
                                fontWeight: FontWeight.w800,
                                color: labelColor,
                              ),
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
                                      fontWeight: FontWeight.w800,
                                      color: Color(0xFFC2410C),
                                    ),
                                  ),
                                ],
                              )
                            else if (_screenImgPath != null)
                              const Text(
                                'Foto acquisita',
                                style: TextStyle(
                                  fontSize: 11,
                                  fontWeight: FontWeight.w800,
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
                                style: TextStyle(
                                  fontFamily: 'monospace',
                                  fontSize: 20,
                                  fontWeight: FontWeight.w900,
                                  color: isDark
                                      ? const Color(0xFFFB923C)
                                      : const Color(0xFFC2410C),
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
                                      title: 'Foto schermo DISTO',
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
                                        onTap: () => setState(
                                            () => _screenImgPath = null),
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
                                foregroundColor: Colors.white,
                                padding: const EdgeInsets.symmetric(
                                    horizontal: 8, vertical: 11),
                                minimumSize: Size.zero,
                              ),
                              onPressed: isClosed ? null : _pickScreenPhoto,
                              icon: Icon(
                                widget.photoSource == PhotoSource.gallery
                                    ? Icons.image_outlined
                                    : Icons.camera_alt_outlined,
                                size: 16,
                              ),
                              label: const Text(
                                'Foto',
                                style: TextStyle(
                                    fontSize: 11.5, fontWeight: FontWeight.w800),
                              ),
                            ),
                            const SizedBox(width: 5),
                            FilledButton.icon(
                              style: FilledButton.styleFrom(
                                backgroundColor: const Color(0xFF3E5B3A),
                                foregroundColor: Colors.white,
                                padding: const EdgeInsets.symmetric(
                                    horizontal: 8, vertical: 11),
                                minimumSize: Size.zero,
                              ),
                              onPressed:
                                  isClosed ? null : _openMeasureExtractHelper,
                              icon: const Icon(Icons.document_scanner_outlined,
                                  size: 16),
                              label: const Text(
                                'Estrai',
                                style: TextStyle(
                                    fontSize: 11.5, fontWeight: FontWeight.w800),
                              ),
                            ),
                          ],
                        ),
                      ],
                    ),
                  ),
                ),

                // Misura da punto + Copia ultimo A punto
                _FlowStepRow(
                  isFirst: false,
                  isLast: false,
                  isDone: hasFromVal,
                  lineColor: railColor,
                  bottomSpacing: 8,
                  child: Container(
                    padding: const EdgeInsets.fromLTRB(10, 8, 10, 10),
                    decoration: BoxDecoration(
                      color: sageSubCard,
                      borderRadius: BorderRadius.circular(12),
                      border: Border.all(color: sageBorder, width: 1.25),
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Row(
                          mainAxisAlignment: MainAxisAlignment.spaceBetween,
                          children: [
                            Text(
                              'Misura da punto',
                              style: TextStyle(
                                fontSize: 12.5,
                                fontWeight: FontWeight.w800,
                                color: labelColor,
                              ),
                            ),
                            if (widget.projectPoints.isNotEmpty && !isClosed)
                              InkWell(
                                onTap: _copyLastToPoint,
                                child: Row(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    Icon(
                                      Icons.copy,
                                      size: 13,
                                      color: isDark
                                          ? const Color(0xFFFB923C)
                                          : const Color(0xFFC2410C),
                                    ),
                                    const SizedBox(width: 4),
                                    Text(
                                      'Copia ultimo "A punto"',
                                      style: TextStyle(
                                        fontSize: 11.5,
                                        fontWeight: FontWeight.w800,
                                        color: isDark
                                            ? const Color(0xFFFB923C)
                                            : const Color(0xFFC2410C),
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                          ],
                        ),
                        const SizedBox(height: 5),
                        TextField(
                          controller: _fromCtrl,
                          enabled: !isClosed,
                          style: TextStyle(
                            color: labelColor,
                            fontWeight: FontWeight.w700,
                          ),
                          decoration: const InputDecoration(
                            hintText: 'Es. Stazione A / Spigolo Nord',
                            border: OutlineInputBorder(),
                            isDense: true,
                          ),
                          onChanged: (_) => setState(() {}),
                        ),
                      ],
                    ),
                  ),
                ),

                // A punto
                _FlowStepRow(
                  isFirst: false,
                  isLast: false,
                  isDone: hasToVal,
                  lineColor: railColor,
                  bottomSpacing: 8,
                  child: Container(
                    padding: const EdgeInsets.fromLTRB(10, 8, 10, 10),
                    decoration: BoxDecoration(
                      color: sageSubCard,
                      borderRadius: BorderRadius.circular(12),
                      border: Border.all(color: sageBorder, width: 1.25),
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Text(
                          'A punto',
                          style: TextStyle(
                            fontSize: 12.5,
                            fontWeight: FontWeight.w800,
                            color: labelColor,
                          ),
                        ),
                        const SizedBox(height: 5),
                        TextField(
                          controller: _toCtrl,
                          enabled: !isClosed,
                          style: TextStyle(
                            color: labelColor,
                            fontWeight: FontWeight.w700,
                          ),
                          decoration: const InputDecoration(
                            hintText: 'Es. 100 / Spigolo Sud / Stipite finestra',
                            border: OutlineInputBorder(),
                            isDense: true,
                          ),
                          onChanged: (_) => setState(() {}),
                        ),
                      ],
                    ),
                  ),
                ),

                // Note
                _FlowStepRow(
                  isFirst: false,
                  isLast: false,
                  isDone: hasNoteVal,
                  lineColor: railColor,
                  bottomSpacing: 10,
                  child: Container(
                    padding: const EdgeInsets.fromLTRB(10, 8, 10, 10),
                    decoration: BoxDecoration(
                      color: sageSubCard,
                      borderRadius: BorderRadius.circular(12),
                      border: Border.all(color: sageBorder, width: 1.25),
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Text(
                          'Note',
                          style: TextStyle(
                            fontSize: 12.5,
                            fontWeight: FontWeight.w800,
                            color: labelColor,
                          ),
                        ),
                        const SizedBox(height: 5),
                        TextField(
                          controller: _notesCtrl,
                          enabled: !isClosed,
                          style: TextStyle(
                            color: labelColor,
                            fontWeight: FontWeight.w600,
                          ),
                          decoration: const InputDecoration(
                            hintText: 'Detta o scrivi una nota...',
                            border: OutlineInputBorder(),
                            isDense: true,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),

                // Planimetria card with full-card plan_bg.jpg background, NO |+ Aggiungi, enlarged + camera/gallery buttons
                _FlowStepRow(
                  isFirst: false,
                  isLast: false,
                  isDone: hasPlanImg &&
                      (_planParams != null || _planFromParams != null),
                  lineColor: railColor,
                  bottomSpacing: 10,
                  child: Container(
                    padding: const EdgeInsets.all(11),
                    decoration: BoxDecoration(
                      color: const Color(0xFF1B1F18),
                      borderRadius: BorderRadius.circular(12),
                      border: Border.all(
                        color: isDark
                            ? const Color(0xFF8CA087)
                            : const Color(0xFF2D3829),
                        width: 1.4,
                      ),
                      image: DecorationImage(
                        image: const AssetImage('assets/plan_bg.jpg'),
                        fit: BoxFit.cover,
                        colorFilter: ColorFilter.mode(
                          Colors.black.withAlpha(plans.isEmpty ? 128 : 165),
                          BlendMode.srcATop,
                        ),
                      ),
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Row(
                          children: [
                            const Icon(
                              Icons.map_outlined,
                              size: 16,
                              color: Colors.white,
                            ),
                            const SizedBox(width: 6),
                            const Text(
                              'Planimetria',
                              style: TextStyle(
                                fontSize: 13,
                                fontWeight: FontWeight.w900,
                                color: Colors.white,
                                shadows: [
                                  Shadow(
                                    color: Colors.black87,
                                    blurRadius: 4,
                                  ),
                                ],
                              ),
                            ),
                            const SizedBox(width: 6),
                            if (plans.isNotEmpty)
                              Container(
                                padding: const EdgeInsets.symmetric(
                                    horizontal: 6, vertical: 1),
                                decoration: BoxDecoration(
                                  color: Colors.white.withAlpha(220),
                                  borderRadius: BorderRadius.circular(99),
                                ),
                                child: Text(
                                  '${plans.length}',
                                  style: const TextStyle(
                                    fontSize: 10.5,
                                    color: Color(0xFF111810),
                                    fontWeight: FontWeight.w900,
                                  ),
                                ),
                              ),
                            const Spacer(),
                            if (plans.isNotEmpty && !isClosed)
                              Material(
                                color: Colors.black.withAlpha(155),
                                shape: RoundedRectangleBorder(
                                  borderRadius: BorderRadius.circular(8),
                                  side: BorderSide(
                                      color: Colors.white.withAlpha(140)),
                                ),
                                child: InkWell(
                                  borderRadius: BorderRadius.circular(8),
                                  onTap: () =>
                                      _openManagePlanSheet(effectivePlanIndex),
                                  child: const Padding(
                                    padding: EdgeInsets.symmetric(
                                        horizontal: 8, vertical: 5),
                                    child: Row(
                                      mainAxisSize: MainAxisSize.min,
                                      children: [
                                        Icon(Icons.edit_outlined,
                                            size: 15, color: Colors.white),
                                        SizedBox(width: 4),
                                        Text(
                                          'Gestisci',
                                          style: TextStyle(
                                            fontSize: 11,
                                            fontWeight: FontWeight.w800,
                                            color: Colors.white,
                                          ),
                                        ),
                                      ],
                                    ),
                                  ),
                                ),
                              ),
                          ],
                        ),
                        const SizedBox(height: 8),
                        if (plans.isEmpty) ...[
                          const Text(
                            'Nessuna planimetria caricata. Scatta o scegli una mappa di sfondo:',
                            style: TextStyle(
                              fontSize: 11.5,
                              fontWeight: FontWeight.w700,
                              color: Colors.white,
                              shadows: [
                                Shadow(color: Colors.black, blurRadius: 4),
                              ],
                            ),
                          ),
                          const SizedBox(height: 8),
                          Row(
                            children: [
                              Expanded(
                                child: _PlusMediaActionButton(
                                  icon: Icons.camera_alt_rounded,
                                  label: 'Fotocamera',
                                  backgroundColor: const Color(0xFFEA580C),
                                  foregroundColor: Colors.white,
                                  disabled: isClosed,
                                  onPressed: isClosed
                                      ? null
                                      : () => _captureNewPlan(ImageSource.camera),
                                ),
                              ),
                              const SizedBox(width: 8),
                              Expanded(
                                child: _PlusMediaActionButton(
                                  icon: Icons.photo_library_rounded,
                                  label: 'Galleria',
                                  backgroundColor: const Color(0xFF15803D),
                                  foregroundColor: Colors.white,
                                  disabled: isClosed,
                                  onPressed: isClosed
                                      ? null
                                      : () => _captureNewPlan(ImageSource.gallery),
                                ),
                              ),
                            ],
                          ),
                        ] else ...[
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
                                            visualDensity:
                                                VisualDensity.compact,
                                            backgroundColor:
                                                Colors.white.withAlpha(228),
                                            selectedColor:
                                                const Color(0xFFEA580C),
                                            checkmarkColor: Colors.white,
                                            label: Text(
                                              plan.displayName,
                                              style: TextStyle(
                                                fontSize: 11,
                                                fontWeight: FontWeight.w800,
                                                color: effectivePlanIndex ==
                                                        plan.index
                                                    ? Colors.white
                                                    : const Color(0xFF121A11),
                                              ),
                                            ),
                                            selected: effectivePlanIndex ==
                                                plan.index,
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
                                        if (!plans.any((p) =>
                                            p.index == effectivePlanIndex))
                                          ChoiceChip(
                                            visualDensity:
                                                VisualDensity.compact,
                                            label: Text(
                                              '${widget.activeProject.getPlanLabel(effectivePlanIndex)} (mancante)',
                                              style: const TextStyle(
                                                fontSize: 11,
                                                fontWeight: FontWeight.w700,
                                              ),
                                            ),
                                            selected: true,
                                            onSelected: null,
                                          ),
                                      ],
                                    ),
                                    const SizedBox(height: 6),
                                    Text(
                                      hasPlanImg
                                          ? (_planParams != null ||
                                                  _planFromParams != null
                                              ? 'Quota: ${_fromCtrl.text.trim().isEmpty ? "DA" : _fromCtrl.text.trim()} → ${_toCtrl.text.trim().isEmpty ? "Punto" : _toCtrl.text.trim()}'
                                              : 'Tocca miniatura per mettere il pin')
                                          : 'Immagine mancante · usa Gestisci',
                                      maxLines: 2,
                                      overflow: TextOverflow.ellipsis,
                                      style: const TextStyle(
                                        fontSize: 11.5,
                                        fontWeight: FontWeight.w700,
                                        color: Colors.white,
                                        shadows: [
                                          Shadow(
                                            color: Colors.black,
                                            blurRadius: 4,
                                          ),
                                        ],
                                      ),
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
                                      child: Container(
                                        decoration: BoxDecoration(
                                          borderRadius:
                                              BorderRadius.circular(10),
                                          border: Border.all(
                                            color: Colors.white,
                                            width: 1.5,
                                          ),
                                        ),
                                        child: ClipRRect(
                                          borderRadius:
                                              BorderRadius.circular(8.5),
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
                                                  labelText: _toCtrl.text
                                                          .trim()
                                                          .isEmpty
                                                      ? 'Punto'
                                                      : _toCtrl.text.trim(),
                                                  measureText:
                                                      formatMeasureQuotaLabel(
                                                          _measureCtrl.text),
                                                ),
                                                Align(
                                                  alignment:
                                                      Alignment.bottomCenter,
                                                  child: Container(
                                                    width: double.infinity,
                                                    color: Colors.black
                                                        .withAlpha(195),
                                                    padding: const EdgeInsets
                                                        .symmetric(vertical: 2),
                                                    child: Text(
                                                      (_planParams != null ||
                                                              _planFromParams !=
                                                                  null)
                                                          ? 'Modifica pin'
                                                          : 'Metti pin',
                                                      textAlign:
                                                          TextAlign.center,
                                                      style: const TextStyle(
                                                        color: Colors.white,
                                                        fontSize: 9.5,
                                                        fontWeight:
                                                            FontWeight.w800,
                                                      ),
                                                    ),
                                                  ),
                                                ),
                                              ],
                                            ),
                                          ),
                                        ),
                                      ),
                                    ),
                                    if ((_planParams != null ||
                                            _planFromParams != null) &&
                                        !isClosed)
                                      Positioned(
                                        right: -5,
                                        top: -5,
                                        child: InkWell(
                                          onTap: () => setState(() {
                                            _planParams = null;
                                            _planFromParams = null;
                                          }),
                                          child: Container(
                                            width: 20,
                                            height: 20,
                                            decoration: const BoxDecoration(
                                              color: Color(0xFFDC2626),
                                              shape: BoxShape.circle,
                                            ),
                                            child: const Icon(Icons.close,
                                                size: 13, color: Colors.white),
                                          ),
                                        ),
                                      ),
                                  ],
                                ),
                            ],
                          ),
                          if (!isClosed) ...[
                            const SizedBox(height: 8),
                            Row(
                              children: [
                                Expanded(
                                  child: _PlusMediaActionButton(
                                    icon: Icons.camera_alt_rounded,
                                    label: 'Nuova foto',
                                    backgroundColor: const Color(0xFFEA580C),
                                    foregroundColor: Colors.white,
                                    disabled: false,
                                    compact: true,
                                    onPressed: () =>
                                        _captureNewPlan(ImageSource.camera),
                                  ),
                                ),
                                const SizedBox(width: 8),
                                Expanded(
                                  child: _PlusMediaActionButton(
                                    icon: Icons.photo_library_rounded,
                                    label: 'Nuovo file',
                                    backgroundColor: const Color(0xFF15803D),
                                    foregroundColor: Colors.white,
                                    disabled: false,
                                    compact: true,
                                    onPressed: () =>
                                        _captureNewPlan(ImageSource.gallery),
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

                // Rif. punto DA (live camera crosshair + deferred gallery pin)
                _FlowStepRow(
                  isFirst: false,
                  isLast: false,
                  isDone: hasRefDaCaptured,
                  lineColor: railColor,
                  bottomSpacing: 8,
                  child: _ReferencePhotoCard(
                    title: 'Rif. DA ($fromTarget)',
                    titlePrefix: 'Rif. DA',
                    highlightedTarget: fromTarget,
                    highlightIsDa: true,
                    imagePath: _refDaImgPath,
                    photoSource: widget.photoSource,
                    hasBurnedPin: _hasBurnedRefPin(isDa: true),
                    canEdit: (_refDaRawPath != null || _refDaImgPath != null) &&
                        !isClosed,
                    disabled: isClosed,
                    pinCoordsText: _refDaImgPath != null
                        ? (_hasBurnedRefPin(isDa: true)
                            ? 'Pin ${_refDaParams.xPct.toStringAsFixed(0)}%, ${_refDaParams.yPct.toStringAsFixed(0)}%'
                            : 'Nessun reticolo')
                        : null,
                    onCaptureCamera: () =>
                        _captureRefWithLiveCrosshair(isDa: true),
                    onPickGallery: () => _pickRefFromGallery(isDa: true),
                    onEdit: () => _reEditRefCrosshair(isDa: true),
                    onRemove: () => setState(() {
                      _refDaImgPath = null;
                      _refDaRawPath = null;
                      _refDaParams = CrosshairParams.defaults;
                    }),
                  ),
                ),

                // Rif. punto A (live camera crosshair + deferred gallery pin)
                _FlowStepRow(
                  isFirst: false,
                  isLast: true,
                  isDone: hasRefACaptured,
                  lineColor: railColor,
                  bottomSpacing: 0,
                  child: _ReferencePhotoCard(
                    title: 'Rif. A ($toTarget)',
                    titlePrefix: 'Rif. A',
                    highlightedTarget: toTarget,
                    highlightIsDa: false,
                    imagePath: _refAImgPath,
                    photoSource: widget.photoSource,
                    hasBurnedPin: _hasBurnedRefPin(isDa: false),
                    canEdit: (_refARawPath != null || _refAImgPath != null) &&
                        !isClosed,
                    disabled: isClosed,
                    pinCoordsText: _refAImgPath != null
                        ? (_hasBurnedRefPin(isDa: false)
                            ? 'Pin ${_refAParams.xPct.toStringAsFixed(0)}%, ${_refAParams.yPct.toStringAsFixed(0)}%'
                            : 'Nessun reticolo')
                        : null,
                    onCaptureCamera: () =>
                        _captureRefWithLiveCrosshair(isDa: false),
                    onPickGallery: () => _pickRefFromGallery(isDa: false),
                    onEdit: () => _reEditRefCrosshair(isDa: false),
                    onRemove: () => setState(() {
                      _refAImgPath = null;
                      _refARawPath = null;
                      _refAParams = CrosshairParams.defaults;
                    }),
                  ),
                ),
                const SizedBox(height: 12),

                if (isEditing && !isClosed) ...[
                  Row(
                    children: [
                      Expanded(
                        child: OutlinedButton(
                          style: OutlinedButton.styleFrom(
                            backgroundColor: sageSubCard,
                            foregroundColor: labelColor,
                            side: BorderSide(color: sageBorder, width: 1.4),
                            minimumSize: const Size.fromHeight(48),
                          ),
                          onPressed: _cancelEdit,
                          child: const Text('Annulla',
                              style: TextStyle(fontWeight: FontWeight.w800)),
                        ),
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        flex: 2,
                        child: FilledButton.icon(
                          style: FilledButton.styleFrom(
                            backgroundColor: const Color(0xFFEA580C),
                            foregroundColor: Colors.white,
                            minimumSize: const Size.fromHeight(48),
                          ),
                          onPressed: _savePoint,
                          icon: const Icon(Icons.save_outlined),
                          label: Text(
                            'Salva modifiche #$editingNum',
                            style: const TextStyle(fontWeight: FontWeight.w800),
                          ),
                        ),
                      ),
                    ],
                  ),
                ] else
                  FilledButton.icon(
                    style: FilledButton.styleFrom(
                      backgroundColor: isClosed
                          ? const Color(0xFFDC2626)
                          : const Color(0xFF3E5B3A),
                      foregroundColor: Colors.white,
                      minimumSize: const Size.fromHeight(48),
                    ),
                    onPressed:
                        isClosed ? widget.onUnlockProject : _savePoint,
                    icon: Icon(
                      isClosed
                          ? Icons.lock_open
                          : Icons.add_circle_outline,
                    ),
                    label: Text(
                      isClosed
                          ? 'Riapri progetto per modificare'
                          : 'Aggiungi punto a tabella',
                      style: const TextStyle(
                        fontWeight: FontWeight.w800,
                        fontSize: 13.5,
                      ),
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
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(14),
              side: BorderSide(color: sageBorder, width: 1.3),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(12, 10, 12, 6),
                  child: Text(
                    isClosed
                        ? 'Punti salvati (${widget.projectPoints.length}) · tocca un punto per riaprire e modificare'
                        : 'Punti salvati (${widget.projectPoints.length}) · tocca un punto o la matita per modificare',
                    style: TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.w800,
                      color: mutedColor,
                    ),
                  ),
                ),
                ListView.separated(
                  shrinkWrap: true,
                  physics: const NeverScrollableScrollPhysics(),
                  itemCount: widget.projectPoints.length,
                  separatorBuilder: (_, __) =>
                      Divider(height: 1, color: sageBorder.withAlpha(110)),
                  itemBuilder: (_, idx) {
                    final pt = widget.projectPoints[idx];
                    final isCurrentEdit = isEditing && _editingPointId == pt.id;
                    final hasScreen = pt.screenImgPath != null &&
                        File(pt.screenImgPath!).existsSync();
                    final hasRefDa = pt.refDaImgPath != null &&
                        File(pt.refDaImgPath!).existsSync();
                    final hasRefA = pt.refAImgPath != null &&
                        File(pt.refAImgPath!).existsSync();
                    final hasPlanPin =
                        pt.planParams != null || pt.planFromParams != null;
                    return Container(
                      decoration: isCurrentEdit
                          ? BoxDecoration(
                              color: const Color(0xFFEA580C).withAlpha(28),
                              border: Border.all(
                                color: const Color(0xFFEA580C),
                                width: 1.6,
                              ),
                              borderRadius: BorderRadius.circular(10),
                            )
                          : null,
                      child: ListTile(
                        dense: true,
                        onTap: () => _requestEditPoint(pt),
                        leading: CircleAvatar(
                          radius: 13.5,
                          backgroundColor: isCurrentEdit
                              ? const Color(0xFF15803D)
                              : const Color(0xFFEA580C),
                          child: Text(
                            '${idx + 1}',
                            style: const TextStyle(
                                color: Colors.white,
                                fontSize: 11.5,
                                fontWeight: FontWeight.w800),
                          ),
                        ),
                        title: Text(
                          '${pt.measure.isEmpty ? "-" : "${pt.measure} m"} (${pt.fromPoint.isEmpty ? "-" : pt.fromPoint} → ${pt.toPoint.isEmpty ? "-" : pt.toPoint})',
                          style: TextStyle(
                            fontWeight: FontWeight.w800,
                            color: labelColor,
                          ),
                        ),
                        subtitle: Text(
                          [
                            if (isCurrentEdit) 'IN MODIFICA',
                            if (pt.notes.isNotEmpty) pt.notes,
                            '${widget.activeProject.getPlanLabel(pt.planIndex)}${hasPlanPin ? " ✓" : ""}',
                            if (hasScreen) 'Schermo',
                            if (hasRefDa) 'DA',
                            if (hasRefA) 'A',
                          ].join(' · '),
                          style: TextStyle(
                            color: mutedColor,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                        trailing: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            IconButton(
                              visualDensity: VisualDensity.compact,
                              tooltip: isClosed
                                  ? 'Riapri e modifica punto'
                                  : 'Modifica punto',
                              icon: Icon(
                                Icons.edit_outlined,
                                size: 19,
                                color: labelColor,
                              ),
                              onPressed: () => _requestEditPoint(pt),
                            ),
                            IconButton(
                              visualDensity: VisualDensity.compact,
                              tooltip: 'Elimina punto',
                              icon: const Icon(Icons.delete_outline,
                                  color: Color(0xFFDC2626), size: 19),
                              onPressed: () =>
                                  _confirmDeletePoint(pt, idx + 1),
                            ),
                          ],
                        ),
                      ),
                    );
                  },
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _FlowStepRow extends StatelessWidget {
  final bool isFirst;
  final bool isLast;
  final bool isDone;
  final Color lineColor;
  final double bottomSpacing;
  final Widget child;

  const _FlowStepRow({
    required this.isFirst,
    required this.isLast,
    required this.isDone,
    required this.lineColor,
    required this.bottomSpacing,
    required this.child,
  });

  @override
  Widget build(BuildContext context) {
    final dotColor =
        isDone ? const Color(0xFF15803D) : const Color(0xFFEA580C);
    return Stack(
      children: [
        Positioned(
          left: 0,
          top: 0,
          bottom: 0,
          width: 18,
          child: CustomPaint(
            painter: _FlowRailPainter(
              isFirst: isFirst,
              isLast: isLast,
              lineColor: lineColor,
              dotColor: dotColor,
              isDone: isDone,
            ),
          ),
        ),
        Padding(
          padding: EdgeInsets.only(left: 22, bottom: bottomSpacing),
          child: child,
        ),
      ],
    );
  }
}

class _FlowRailPainter extends CustomPainter {
  final bool isFirst;
  final bool isLast;
  final Color lineColor;
  final Color dotColor;
  final bool isDone;

  const _FlowRailPainter({
    required this.isFirst,
    required this.isLast,
    required this.lineColor,
    required this.dotColor,
    required this.isDone,
  });

  @override
  void paint(Canvas canvas, Size size) {
    final cx = size.width / 2;
    const nodeY = 22.0;
    final linePaint = Paint()
      ..color = lineColor
      ..strokeWidth = 2.2
      ..strokeCap = StrokeCap.round;

    if (!isFirst) {
      canvas.drawLine(Offset(cx, 0), Offset(cx, nodeY - 6), linePaint);
    }
    if (!isLast) {
      canvas.drawLine(Offset(cx, nodeY + 6), Offset(cx, size.height), linePaint);
    }

    // Small horizontal tick connecting rail node to the card
    canvas.drawLine(
      Offset(cx + 5, nodeY),
      Offset(size.width, nodeY),
      linePaint,
    );

    if (isDone) {
      canvas.drawCircle(
        Offset(cx, nodeY),
        5.5,
        Paint()..color = dotColor,
      );
      canvas.drawCircle(
        Offset(cx, nodeY),
        5.5,
        Paint()
          ..color = Colors.white
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1.6,
      );
    } else {
      canvas.drawCircle(
        Offset(cx, nodeY),
        5.2,
        Paint()..color = Colors.white,
      );
      canvas.drawCircle(
        Offset(cx, nodeY),
        5.2,
        Paint()
          ..color = dotColor
          ..style = PaintingStyle.stroke
          ..strokeWidth = 2.2,
      );
    }
  }

  @override
  bool shouldRepaint(covariant _FlowRailPainter oldDelegate) {
    return oldDelegate.isFirst != isFirst ||
        oldDelegate.isLast != isLast ||
        oldDelegate.isDone != isDone ||
        oldDelegate.lineColor != lineColor ||
        oldDelegate.dotColor != dotColor;
  }
}

class _PlusMediaActionButton extends StatelessWidget {
  final IconData icon;
  final String label;
  final Color backgroundColor;
  final Color foregroundColor;
  final bool disabled;
  final bool compact;
  final VoidCallback? onPressed;

  const _PlusMediaActionButton({
    required this.icon,
    required this.label,
    required this.backgroundColor,
    required this.foregroundColor,
    required this.disabled,
    this.compact = false,
    required this.onPressed,
  });

  @override
  Widget build(BuildContext context) {
    final bg = disabled ? Colors.grey.shade500 : backgroundColor;
    final vPad = compact ? 9.0 : 12.0;
    final iconSize = compact ? 22.0 : 25.0;

    return Material(
      color: bg,
      borderRadius: BorderRadius.circular(11),
      elevation: disabled ? 0 : 2,
      child: InkWell(
        borderRadius: BorderRadius.circular(11),
        onTap: onPressed,
        child: Container(
          padding: EdgeInsets.symmetric(horizontal: 10, vertical: vPad),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(11),
            border: Border.all(
              color: Colors.white.withAlpha(190),
              width: 1.2,
            ),
          ),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              SizedBox(
                width: iconSize + 9,
                height: iconSize + 6,
                child: Stack(
                  clipBehavior: Clip.none,
                  children: [
                    Align(
                      alignment: Alignment.centerLeft,
                      child: Icon(icon, size: iconSize, color: foregroundColor),
                    ),
                    Positioned(
                      right: 0,
                      top: -1,
                      child: Container(
                        width: 16,
                        height: 16,
                        decoration: BoxDecoration(
                          color: Colors.white,
                          shape: BoxShape.circle,
                          border: Border.all(color: bg, width: 1.4),
                        ),
                        child: Icon(
                          Icons.add_rounded,
                          size: 12,
                          color: bg,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 6),
              Flexible(
                child: Text(
                  label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: compact ? 12.5 : 13,
                    fontWeight: FontWeight.w900,
                    color: foregroundColor,
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}


class _ReferencePhotoCard extends StatelessWidget {
  final String title;
  final String? titlePrefix;
  final String? highlightedTarget;
  final bool highlightIsDa;
  final String? imagePath;
  final PhotoSource photoSource;
  final bool hasBurnedPin;
  final bool canEdit;
  final bool disabled;
  final String? pinCoordsText;
  final VoidCallback onCaptureCamera;
  final VoidCallback onPickGallery;
  final VoidCallback onEdit;
  final VoidCallback onRemove;

  const _ReferencePhotoCard({
    required this.title,
    this.titlePrefix,
    this.highlightedTarget,
    this.highlightIsDa = true,
    required this.imagePath,
    required this.photoSource,
    this.hasBurnedPin = true,
    required this.canEdit,
    required this.disabled,
    this.pinCoordsText,
    required this.onCaptureCamera,
    required this.onPickGallery,
    required this.onEdit,
    required this.onRemove,
  });

  @override
  Widget build(BuildContext context) {
    final hasImg = imagePath != null &&
        imagePath!.isNotEmpty &&
        File(imagePath!).existsSync();
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final cardBg = isDark ? const Color(0xFF2D3629) : const Color(0xFFF6F8F4);
    final borderCol =
        isDark ? const Color(0xFF7D9277) : const Color(0xFF3E503A);
    final titleColor = !hasImg
        ? Colors.white
        : (isDark ? const Color(0xFFF3F7F1) : const Color(0xFF121A11));
    final subtitleColor = !hasImg
        ? const Color(0xFFF3F4F6)
        : (isDark ? const Color(0xFFD2DDD0) : const Color(0xFF2E3C2B));
    final targetTextColor = highlightIsDa
        ? const Color(0xFF1D4ED8)
        : const Color(0xFF374151);
    final targetBgColor = highlightIsDa
        ? ((!hasImg || isDark)
            ? const Color(0xFFEFF6FF)
            : const Color(0xFFDBEAFE).withAlpha(190))
        : ((!hasImg || isDark)
            ? const Color(0xFFF1F5F9)
            : const Color(0xFFE2E8F0).withAlpha(210));
    final targetBorderColor = highlightIsDa
        ? const Color(0xFF2563EB).withAlpha((!hasImg || isDark) ? 190 : 120)
        : const Color(0xFF4B5563).withAlpha((!hasImg || isDark) ? 190 : 120);

    return Container(
      padding: const EdgeInsets.all(11),
      decoration: BoxDecoration(
        color: hasImg ? cardBg : const Color(0xFF1E1B16),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(
          color: hasImg
              ? borderCol
              : (isDark ? const Color(0xFF94A88F) : const Color(0xFF2E382B)),
          width: 1.35,
        ),
        image: !hasImg
            ? DecorationImage(
                image: const AssetImage('assets/ref_camera_sony.png'),
                fit: BoxFit.cover,
                alignment: Alignment.center,
                colorFilter: ColorFilter.mode(
                  Colors.black.withAlpha(isDark ? 128 : 108),
                  BlendMode.srcATop,
                ),
              )
            : null,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    if (titlePrefix != null && highlightedTarget != null)
                      Text.rich(
                        TextSpan(
                          style: TextStyle(
                            fontSize: 12.5,
                            fontWeight: FontWeight.w800,
                            color: titleColor,
                            shadows: !hasImg
                                ? const [
                                    Shadow(color: Colors.black, blurRadius: 5),
                                  ]
                                : null,
                          ),
                          children: [
                            TextSpan(text: '$titlePrefix ('),
                            WidgetSpan(
                              alignment: PlaceholderAlignment.middle,
                              child: Container(
                                margin:
                                    const EdgeInsets.symmetric(horizontal: 2),
                                padding: const EdgeInsets.symmetric(
                                    horizontal: 6, vertical: 1.5),
                                decoration: BoxDecoration(
                                  color: targetBgColor,
                                  borderRadius: BorderRadius.circular(5),
                                  border: Border.all(
                                    color: targetBorderColor,
                                    width: 1.0,
                                  ),
                                ),
                                child: Text(
                                  highlightedTarget!,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: TextStyle(
                                    fontSize: 15.5,
                                    fontWeight: FontWeight.w900,
                                    letterSpacing: 0.25,
                                    height: 1.1,
                                    color: targetTextColor,
                                  ),
                                ),
                              ),
                            ),
                            const TextSpan(text: ')'),
                          ],
                        ),
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                      )
                    else
                      Text(
                        title,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 13,
                          fontWeight: FontWeight.w900,
                          color: titleColor,
                          shadows: !hasImg
                              ? const [
                                  Shadow(color: Colors.black, blurRadius: 5),
                                ]
                              : null,
                        ),
                      ),
                    const SizedBox(height: 1),
                    if (hasImg && pinCoordsText != null)
                      Text(
                        hasBurnedPin
                            ? '$pinCoordsText · tocca per spostare'
                            : '$pinCoordsText · tocca "Metti pin"',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 11,
                          fontWeight:
                              hasBurnedPin ? FontWeight.w700 : FontWeight.w800,
                          color: hasBurnedPin
                              ? subtitleColor
                              : const Color(0xFFC2410C),
                        ),
                      )
                    else if (!hasImg)
                      Text(
                        'Scatta con reticolo di riferimento o carica da file',
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 11,
                          fontWeight: FontWeight.w700,
                          color: subtitleColor,
                          shadows: const [
                            Shadow(color: Colors.black, blurRadius: 5),
                          ],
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
                        editPinLabel:
                            hasBurnedPin ? 'Sposta pin' : 'Metti pin',
                      ),
                      borderRadius: BorderRadius.circular(8),
                      child: Container(
                        decoration: BoxDecoration(
                          borderRadius: BorderRadius.circular(8),
                          border: Border.all(color: borderCol, width: 1.2),
                        ),
                        child: ClipRRect(
                          borderRadius: BorderRadius.circular(6.8),
                          child: SizedBox(
                            width: 64,
                            height: 46,
                            child: Stack(
                              fit: StackFit.expand,
                              children: [
                                Image.file(File(imagePath!), fit: BoxFit.cover),
                                if (canEdit)
                                  Align(
                                    alignment: Alignment.bottomCenter,
                                    child: Container(
                                      width: double.infinity,
                                      color: hasBurnedPin
                                          ? Colors.black.withAlpha(190)
                                          : const Color(0xFFEA580C)
                                              .withAlpha(235),
                                      padding: const EdgeInsets.symmetric(
                                          vertical: 1.5),
                                      child: Text(
                                        hasBurnedPin ? 'Pin' : 'Metti pin',
                                        textAlign: TextAlign.center,
                                        style: const TextStyle(
                                          color: Colors.white,
                                          fontSize: 8.5,
                                          fontWeight: FontWeight.w800,
                                        ),
                                      ),
                                    ),
                                  ),
                              ],
                            ),
                          ),
                        ),
                      ),
                    ),
                    if (!disabled)
                      Positioned(
                        right: -5,
                        top: -5,
                        child: InkWell(
                          onTap: onRemove,
                          child: Container(
                            width: 19,
                            height: 19,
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
                if (canEdit) ...[
                  const SizedBox(width: 6),
                  IconButton(
                    style: IconButton.styleFrom(
                      backgroundColor: hasBurnedPin
                          ? Colors.black87
                          : const Color(0xFFEA580C),
                      foregroundColor: Colors.white,
                      minimumSize: const Size(38, 38),
                    ),
                    onPressed: onEdit,
                    tooltip: hasBurnedPin
                        ? 'Sposta pin sul prospetto'
                        : 'Metti reticolo sulla foto',
                    icon: Icon(
                      hasBurnedPin ? Icons.open_with : Icons.gps_fixed,
                      size: 18,
                    ),
                  ),
                ],
              ],
            ],
          ),
          const SizedBox(height: 10),
          Row(
            children: [
              Expanded(
                child: _PlusMediaActionButton(
                  icon: Icons.camera_alt_rounded,
                  label: 'Fotocamera',
                  backgroundColor: const Color(0xFFEA580C),
                  foregroundColor: Colors.white,
                  disabled: disabled,
                  compact: hasImg,
                  onPressed: disabled ? null : onCaptureCamera,
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: _PlusMediaActionButton(
                  icon: Icons.photo_library_rounded,
                  label: 'Galleria',
                  backgroundColor: hasImg
                      ? (isDark
                          ? const Color(0xFF3E5B3A)
                          : const Color(0xFF1F2A1D))
                      : const Color(0xFF15803D),
                  foregroundColor: Colors.white,
                  disabled: disabled,
                  compact: hasImg,
                  onPressed: disabled ? null : onPickGallery,
                ),
              ),
            ],
          ),
          if (hasImg && canEdit && !hasBurnedPin) ...[
            const SizedBox(height: 6),
            FilledButton.tonalIcon(
              style: FilledButton.styleFrom(
                backgroundColor: const Color(0xFFFED7AA),
                foregroundColor: const Color(0xFF7C2D12),
                padding:
                    const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
                minimumSize: const Size.fromHeight(36),
              ),
              onPressed: onEdit,
              icon: const Icon(Icons.gps_fixed, size: 15),
              label: const Text(
                'Metti reticolo sulla foto',
                style: TextStyle(fontSize: 12, fontWeight: FontWeight.w800),
              ),
            ),
          ],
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
