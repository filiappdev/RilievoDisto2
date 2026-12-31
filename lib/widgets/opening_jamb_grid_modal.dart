import 'dart:async';
import 'dart:math' as math;
import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';
import '../models/survey_models.dart';
import '../services/disto_ocr_service.dart';
import '../services/internal_geometry.dart';

class OpeningJambGridModal extends StatefulWidget {
  final WallOpening opening;
  final String wallCode;
  final DistoModel distoModel;
  final bool isClosed;

  const OpeningJambGridModal({
    super.key,
    required this.opening,
    required this.wallCode,
    this.distoModel = DistoModel.d5,
    this.isClosed = false,
  });

  @override
  State<OpeningJambGridModal> createState() => _OpeningJambGridModalState();
}

class _OpeningJambGridModalState extends State<OpeningJambGridModal> {
  static const Color _leftColor = Color(0xFF2563EB);
  static const Color _rightColor = Color(0xFFEA580C);
  static const Color _spanColor = Color(0xFF0F766E);

  final ImagePicker _picker = ImagePicker();
  late OpeningJambProfile _profile;
  late TextEditingController _notesCtrl;

  bool _activeIsLeft = true;
  bool _crossSpanMode = false;
  ({bool isLeft, int index})? _pendingCrossFirst;

  // Interactive pointer / loupe / long-press state
  Offset? _pointerDownLocal;
  bool _pointerMoved = false;
  ({bool isLeft, int index})? _dragVertex;
  bool _placingWithLoupe = false;
  OpeningGridPoint? _loupeSnappedGrid;
  Offset? _loupePointerLocal;
  ({bool isLeft, int segIndex})? _pendingSegmentTap;
  OpeningCrossSpan? _pendingCrossTap;
  Timer? _holdTimer;
  Timer? _deleteTimer;

  @override
  void initState() {
    super.initState();
    _profile = widget.opening.jambProfile ?? const OpeningJambProfile();
    _notesCtrl = TextEditingController(text: _profile.notes);
  }

  @override
  void dispose() {
    _holdTimer?.cancel();
    _deleteTimer?.cancel();
    _notesCtrl.dispose();
    super.dispose();
  }

  void _cancelTimers() {
    _holdTimer?.cancel();
    _holdTimer = null;
    _deleteTimer?.cancel();
    _deleteTimer = null;
  }

  ({
    int minGx,
    int maxGx,
    int minGy,
    int maxGy,
    double cellPx,
    Offset centerPx,
  }) _computeGridMetrics(Size size) {
    int minGx = -6, maxGx = 6, minGy = -7, maxGy = 7;
    for (final p in [..._profile.leftVertices, ..._profile.rightVertices]) {
      minGx = math.min(minGx, p.x.floor() - 2);
      maxGx = math.max(maxGx, p.x.ceil() + 2);
      minGy = math.min(minGy, p.y.floor() - 2);
      maxGy = math.max(maxGy, p.y.ceil() + 2);
    }
    final spanX = math.max(6, maxGx - minGx);
    final spanY = math.max(6, maxGy - minGy);
    final cellPx = math.min(
      (size.width - 36.0) / spanX,
      (size.height - 68.0) / spanY,
    );
    return (
      minGx: minGx,
      maxGx: maxGx,
      minGy: minGy,
      maxGy: maxGy,
      cellPx: math.max(12.0, cellPx),
      centerPx: Offset(size.width * 0.5, size.height * 0.5),
    );
  }

  Offset _gridToPx(
    OpeningGridPoint pt,
    ({
      int minGx,
      int maxGx,
      int minGy,
      int maxGy,
      double cellPx,
      Offset centerPx,
    }) g,
  ) {
    final midGx = (g.minGx + g.maxGx) * 0.5;
    final midGy = (g.minGy + g.maxGy) * 0.5;
    return Offset(
      g.centerPx.dx + (pt.x - midGx) * g.cellPx,
      g.centerPx.dy + (pt.y - midGy) * g.cellPx,
    );
  }

  OpeningGridPoint _snapPxToGrid(
    Offset localPx,
    ({
      int minGx,
      int maxGx,
      int minGy,
      int maxGy,
      double cellPx,
      Offset centerPx,
    }) g,
  ) {
    final midGx = (g.minGx + g.maxGx) * 0.5;
    final midGy = (g.minGy + g.maxGy) * 0.5;
    final gx = ((localPx.dx - g.centerPx.dx) / g.cellPx + midGx)
        .round()
        .clamp(g.minGx, g.maxGx)
        .toDouble();
    final gy = ((localPx.dy - g.centerPx.dy) / g.cellPx + midGy)
        .round()
        .clamp(g.minGy, g.maxGy)
        .toDouble();
    return OpeningGridPoint(gx, gy);
  }

  ({bool isLeft, int index})? _hitTestVertex(
    Offset localPx,
    ({
      int minGx,
      int maxGx,
      int minGy,
      int maxGy,
      double cellPx,
      Offset centerPx,
    }) g,
  ) {
    ({bool isLeft, int index})? best;
    double bestDist = 24.0;
    for (int i = 0; i < _profile.leftVertices.length; i++) {
      final d = (_gridToPx(_profile.leftVertices[i], g) - localPx).distance;
      if (d <= bestDist) {
        bestDist = d;
        best = (isLeft: true, index: i);
      }
    }
    for (int i = 0; i < _profile.rightVertices.length; i++) {
      final d = (_gridToPx(_profile.rightVertices[i], g) - localPx).distance;
      if (d <= bestDist) {
        bestDist = d;
        best = (isLeft: false, index: i);
      }
    }
    return best;
  }

  ({bool isLeft, int segIndex})? _hitTestSegment(
    Offset localPx,
    ({
      int minGx,
      int maxGx,
      int minGy,
      int maxGy,
      double cellPx,
      Offset centerPx,
    }) g,
  ) {
    ({bool isLeft, int segIndex})? best;
    double bestDist = 22.0;

    void scanSide(List<OpeningGridPoint> verts, bool isLeft) {
      for (int i = 0; i < verts.length - 1; i++) {
        final a = _gridToPx(verts[i], g);
        final b = _gridToPx(verts[i + 1], g);
        final proj = _distToSegment(localPx, a, b);
        if (proj <= bestDist) {
          bestDist = proj;
          best = (isLeft: isLeft, segIndex: i);
        }
      }
    }

    scanSide(_profile.leftVertices, true);
    scanSide(_profile.rightVertices, false);
    return best;
  }

  OpeningCrossSpan? _hitTestCrossSpan(
    Offset localPx,
    ({
      int minGx,
      int maxGx,
      int minGy,
      int maxGy,
      double cellPx,
      Offset centerPx,
    }) g,
  ) {
    OpeningCrossSpan? best;
    double bestDist = 22.0;
    for (final sp in _profile.crossSpans) {
      if (sp.leftVertexIndex < 0 ||
          sp.leftVertexIndex >= _profile.leftVertices.length ||
          sp.rightVertexIndex < 0 ||
          sp.rightVertexIndex >= _profile.rightVertices.length) {
        continue;
      }
      final a = _gridToPx(_profile.leftVertices[sp.leftVertexIndex], g);
      final b = _gridToPx(_profile.rightVertices[sp.rightVertexIndex], g);
      final d = _distToSegment(localPx, a, b);
      if (d <= bestDist) {
        bestDist = d;
        best = sp;
      }
    }
    return best;
  }

  double _distToSegment(Offset p, Offset a, Offset b) {
    final dx = b.dx - a.dx;
    final dy = b.dy - a.dy;
    final lenSq = dx * dx + dy * dy;
    if (lenSq <= 1e-6) return (p - a).distance;
    final t = (((p.dx - a.dx) * dx + (p.dy - a.dy) * dy) / lenSq)
        .clamp(0.0, 1.0)
        .toDouble();
    final proj = Offset(a.dx + t * dx, a.dy + t * dy);
    return (p - proj).distance;
  }

  Future<String?> _readDistoOcrMeasure() async {
    final src = await showModalBottomSheet<ImageSource>(
      context: context,
      showDragHandle: true,
      builder: (sCtx) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const ListTile(
              title: Text(
                'Leggi misura da foto DISTO',
                style: TextStyle(fontWeight: FontWeight.w800),
              ),
            ),
            ListTile(
              leading: const Icon(Icons.camera_alt_outlined,
                  color: Color(0xFFE30613)),
              title: const Text('Fotocamera'),
              onTap: () => Navigator.of(sCtx).pop(ImageSource.camera),
            ),
            ListTile(
              leading: const Icon(Icons.photo_library_outlined,
                  color: Color(0xFFE30613)),
              title: const Text('Galleria'),
              onTap: () => Navigator.of(sCtx).pop(ImageSource.gallery),
            ),
            const SizedBox(height: 8),
          ],
        ),
      ),
    );
    if (src == null) return null;
    final picked = await _picker.pickImage(source: src, imageQuality: 90);
    if (picked == null) return null;
    final res = await DistoOcrService.instance.readMeasure(
      picked.path,
      model: widget.distoModel,
    );
    if (res.measure == null || res.measure!.isEmpty) return null;
    return sanitizeDistoMeasureInput(res.measure!);
  }

  Future<void> _openSegmentMeasureDialog(bool isLeft, int segIndex) async {
    if (widget.isClosed) return;
    final existing = isLeft
        ? (_profile.leftSegmentMeasures['$segIndex'] ?? '')
        : (_profile.rightSegmentMeasures['$segIndex'] ?? '');
    final ctrl = TextEditingController(text: existing);
    String unit = _profile.unit;
    bool readingOcr = false;

    final action = await showDialog<String>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setLocal) => AlertDialog(
          title: Text(
            'Misura segmento ${isLeft ? "Sagoma SX" : "Sagoma DX"} (P${segIndex + 1}→P${segIndex + 2})',
            style: const TextStyle(fontSize: 15.5, fontWeight: FontWeight.w800),
          ),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  Expanded(
                    child: TextField(
                      controller: ctrl,
                      autofocus: true,
                      keyboardType:
                          const TextInputType.numberWithOptions(decimal: true),
                      decoration: InputDecoration(
                        labelText: 'Lunghezza ($unit)',
                        hintText: unit == 'cm' ? 'es. 14.5' : 'es. 0.145',
                        isDense: true,
                        border: const OutlineInputBorder(),
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                  SegmentedButton<String>(
                    showSelectedIcon: false,
                    segments: const [
                      ButtonSegment(value: 'cm', label: Text('cm')),
                      ButtonSegment(value: 'm', label: Text('m')),
                    ],
                    selected: {unit},
                    onSelectionChanged: (s) => setLocal(() => unit = s.first),
                  ),
                ],
              ),
              const SizedBox(height: 8),
              OutlinedButton.icon(
                onPressed: readingOcr
                    ? null
                    : () async {
                        setLocal(() => readingOcr = true);
                        try {
                          final m = await _readDistoOcrMeasure();
                          if (m != null && ctx.mounted) {
                            final mVal = double.tryParse(m.replaceAll(',', '.'));
                            setLocal(() {
                              if (unit == 'cm' && mVal != null) {
                                ctrl.text =
                                    (mVal * 100.0).toStringAsFixed(1);
                              } else {
                                ctrl.text = m;
                              }
                            });
                          }
                        } finally {
                          if (ctx.mounted) setLocal(() => readingOcr = false);
                        }
                      },
                icon: readingOcr
                    ? const SizedBox(
                        width: 14,
                        height: 14,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      )
                    : const Icon(Icons.camera_alt_outlined, size: 16),
                label: Text(
                  readingOcr
                      ? 'Lettura DISTO...'
                      : 'Leggi misura da DISTO (OCR)',
                  style: const TextStyle(fontSize: 12),
                ),
              ),
            ],
          ),
          actions: [
            if (existing.isNotEmpty)
              TextButton(
                onPressed: () => Navigator.of(ctx).pop('CLEAR'),
                style: TextButton.styleFrom(
                  foregroundColor: const Color(0xFFDC2626),
                ),
                child: const Text('Cancella quota'),
              ),
            TextButton(
              onPressed: () => Navigator.of(ctx).pop(),
              child: const Text('Annulla'),
            ),
            FilledButton(
              style: FilledButton.styleFrom(
                backgroundColor: isLeft ? _leftColor : _rightColor,
              ),
              onPressed: () => Navigator.of(ctx).pop('SAVE'),
              child: const Text('Salva'),
            ),
          ],
        ),
      ),
    );

    final nextVal = sanitizeDistoMeasureInput(ctrl.text);
    ctrl.dispose();
    if (!mounted) return;
    if (action == 'CLEAR') {
      setState(() {
        _profile = setJambSegmentMeasure(_profile, isLeft, segIndex, '');
      });
    } else if (action == 'SAVE') {
      setState(() {
        _profile = setJambSegmentMeasure(
          _profile.copyWith(unit: unit),
          isLeft,
          segIndex,
          nextVal,
        );
      });
    }
  }

  Future<void> _openCrossSpanDialog({
    required int leftIdx,
    required int rightIdx,
    OpeningCrossSpan? existing,
  }) async {
    if (widget.isClosed) return;
    final defaultLabel = existing?.label ??
        (_profile.crossSpans.isEmpty
            ? 'L_int'
            : _profile.crossSpans.length == 1
                ? 'L_est'
                : 'Diag.${_profile.crossSpans.length - 1}');
    final labelCtrl = TextEditingController(text: defaultLabel);
    final measureCtrl = TextEditingController(text: existing?.measure ?? '');
    String unit = existing?.unit ?? _profile.unit;
    bool readingOcr = false;

    final action = await showDialog<String>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setLocal) => AlertDialog(
          title: Text(
            'Quota Luce / Diagonale (SX P${leftIdx + 1} ↔ DX P${rightIdx + 1})',
            style: const TextStyle(fontSize: 15.5, fontWeight: FontWeight.w800),
          ),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Wrap(
                  spacing: 6,
                  runSpacing: 4,
                  children: ['L_int', 'L_est', 'Diagonale 1', 'Diagonale 2']
                      .map(
                        (preset) => ActionChip(
                          visualDensity: VisualDensity.compact,
                          label: Text(preset,
                              style: const TextStyle(fontSize: 11.5)),
                          onPressed: () =>
                              setLocal(() => labelCtrl.text = preset),
                        ),
                      )
                      .toList(),
                ),
                const SizedBox(height: 8),
                TextField(
                  controller: labelCtrl,
                  decoration: const InputDecoration(
                    labelText: 'Etichetta collegamento',
                    isDense: true,
                    border: OutlineInputBorder(),
                  ),
                ),
                const SizedBox(height: 8),
                Row(
                  children: [
                    Expanded(
                      child: TextField(
                        controller: measureCtrl,
                        autofocus: true,
                        keyboardType: const TextInputType.numberWithOptions(
                            decimal: true),
                        decoration: InputDecoration(
                          labelText: 'Misura ($unit)',
                          hintText: unit == 'cm' ? 'es. 91.2' : 'es. 0.912',
                          isDense: true,
                          border: const OutlineInputBorder(),
                        ),
                      ),
                    ),
                    const SizedBox(width: 8),
                    SegmentedButton<String>(
                      showSelectedIcon: false,
                      segments: const [
                        ButtonSegment(value: 'cm', label: Text('cm')),
                        ButtonSegment(value: 'm', label: Text('m')),
                      ],
                      selected: {unit},
                      onSelectionChanged: (s) => setLocal(() => unit = s.first),
                    ),
                  ],
                ),
                const SizedBox(height: 8),
                OutlinedButton.icon(
                  onPressed: readingOcr
                      ? null
                      : () async {
                          setLocal(() => readingOcr = true);
                          try {
                            final m = await _readDistoOcrMeasure();
                            if (m != null && ctx.mounted) {
                              final mVal =
                                  double.tryParse(m.replaceAll(',', '.'));
                              setLocal(() {
                                if (unit == 'cm' && mVal != null) {
                                  measureCtrl.text =
                                      (mVal * 100.0).toStringAsFixed(1);
                                } else {
                                  measureCtrl.text = m;
                                }
                              });
                            }
                          } finally {
                            if (ctx.mounted) setLocal(() => readingOcr = false);
                          }
                        },
                  icon: readingOcr
                      ? const SizedBox(
                          width: 14,
                          height: 14,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        )
                      : const Icon(Icons.camera_alt_outlined, size: 16),
                  label: Text(
                    readingOcr
                        ? 'Lettura DISTO...'
                        : 'Leggi misura da DISTO (OCR)',
                    style: const TextStyle(fontSize: 12),
                  ),
                ),
              ],
            ),
          ),
          actions: [
            if (existing != null)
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
              style: FilledButton.styleFrom(backgroundColor: _spanColor),
              onPressed: () => Navigator.of(ctx).pop('SAVE'),
              child: const Text('Salva collegamento'),
            ),
          ],
        ),
      ),
    );

    final lbl = labelCtrl.text.trim().isEmpty ? 'Luce' : labelCtrl.text.trim();
    final meas = sanitizeDistoMeasureInput(measureCtrl.text);
    labelCtrl.dispose();
    measureCtrl.dispose();
    if (!mounted) return;

    if (action == 'DELETE' && existing != null) {
      setState(() {
        _profile = removeJambCrossSpan(_profile, existing.id);
      });
    } else if (action == 'SAVE') {
      final span = (existing ??
              OpeningCrossSpan(
                id: makeInternalId('cs'),
                leftVertexIndex: leftIdx,
                rightVertexIndex: rightIdx,
                label: lbl,
              ))
          .copyWith(
        label: lbl,
        measure: meas,
        unit: unit,
      );
      setState(() {
        _profile = upsertJambCrossSpan(_profile, span);
      });
    }
  }

  void _handleVertexTapInCrossMode(({bool isLeft, int index}) hit) {
    if (_pendingCrossFirst == null) {
      setState(() => _pendingCrossFirst = hit);
      return;
    }
    final first = _pendingCrossFirst!;
    if (first.isLeft == hit.isLeft) {
      // Switch starting side vertex
      setState(() => _pendingCrossFirst = hit);
      return;
    }
    final leftIdx = first.isLeft ? first.index : hit.index;
    final rightIdx = first.isLeft ? hit.index : first.index;
    setState(() {
      _pendingCrossFirst = null;
      _crossSpanMode = false;
    });
    _openCrossSpanDialog(leftIdx: leftIdx, rightIdx: rightIdx);
  }

  void _removeVertex(({bool isLeft, int index}) target) {
    setState(() {
      _profile = removeJambVertexAt(_profile, target.isLeft, target.index);
      _dragVertex = null;
      _loupePointerLocal = null;
      _loupeSnappedGrid = null;
    });
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          'Rimosso vertice P${target.index + 1} (${target.isLeft ? "Sagoma Sinistra" : "Sagoma Destra"})',
        ),
        duration: const Duration(seconds: 2),
      ),
    );
  }

  void _saveAndClose() {
    Navigator.of(context).pop(
      _profile.copyWith(notes: _notesCtrl.text.trim()),
    );
  }

  @override
  Widget build(BuildContext context) {
    final isDoor = widget.opening.kind == OpeningKind.porta;
    final activeVerts =
        _activeIsLeft ? _profile.leftVertices : _profile.rightVertices;

    return Dialog.fullscreen(
      child: Scaffold(
        appBar: AppBar(
          title: Text(
            'Sagoma Griglia — ${isDoor ? "Porta" : "Finestra"} ${widget.opening.label} (${widget.wallCode})',
            style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w800),
          ),
          actions: [
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 8),
              child: SegmentedButton<String>(
                showSelectedIcon: false,
                style: SegmentedButton.styleFrom(
                  visualDensity: VisualDensity.compact,
                ),
                segments: const [
                  ButtonSegment(value: 'cm', label: Text('cm')),
                  ButtonSegment(value: 'm', label: Text('m')),
                ],
                selected: {_profile.unit},
                onSelectionChanged: widget.isClosed
                    ? null
                    : (s) => setState(
                        () => _profile = _profile.copyWith(unit: s.first)),
              ),
            ),
            const SizedBox(width: 6),
            if (!widget.isClosed)
              FilledButton.icon(
                style: FilledButton.styleFrom(
                  backgroundColor: const Color(0xFFEA580C),
                ),
                onPressed: _saveAndClose,
                icon: const Icon(Icons.check, size: 17),
                label: const Text('Salva'),
              ),
            const SizedBox(width: 8),
          ],
        ),
        body: SafeArea(
          child: Column(
            children: [
              // Distinct top mode selector: Sagoma Sinistra vs Sagoma Destra
              Container(
                padding: const EdgeInsets.fromLTRB(12, 8, 12, 8),
                decoration: BoxDecoration(
                  color: Theme.of(context).colorScheme.surfaceContainerLowest,
                  border: Border(
                    bottom: BorderSide(color: Theme.of(context).dividerColor),
                  ),
                ),
                child: Column(
                  children: [
                    Row(
                      children: [
                        Expanded(
                          child: _SideModeButton(
                            selected: !_crossSpanMode && _activeIsLeft,
                            color: _leftColor,
                            label: 'Sagoma Sinistra',
                            countText: '${_profile.leftVertices.length} pt',
                            onTap: () => setState(() {
                              _crossSpanMode = false;
                              _pendingCrossFirst = null;
                              _activeIsLeft = true;
                            }),
                          ),
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: _SideModeButton(
                            selected: !_crossSpanMode && !_activeIsLeft,
                            color: _rightColor,
                            label: 'Sagoma Destra',
                            countText: '${_profile.rightVertices.length} pt',
                            onTap: () => setState(() {
                              _crossSpanMode = false;
                              _pendingCrossFirst = null;
                              _activeIsLeft = false;
                            }),
                          ),
                        ),
                      ],
                    ),
                    if (!widget.isClosed) ...[
                      const SizedBox(height: 8),
                      SingleChildScrollView(
                        scrollDirection: Axis.horizontal,
                        child: Row(
                          children: [
                            OutlinedButton.icon(
                              style: OutlinedButton.styleFrom(
                                visualDensity: VisualDensity.compact,
                              ),
                              onPressed: activeVerts.isEmpty
                                  ? null
                                  : () => setState(() {
                                        _profile = undoLastJambVertex(
                                            _profile, _activeIsLeft);
                                      }),
                              icon: const Icon(Icons.undo, size: 16),
                              label: const Text('Annulla ultimo punto'),
                            ),
                            const SizedBox(width: 8),
                            FilledButton.tonalIcon(
                              style: FilledButton.styleFrom(
                                visualDensity: VisualDensity.compact,
                                backgroundColor: _crossSpanMode
                                    ? _spanColor
                                    : _spanColor.withAlpha(24),
                                foregroundColor:
                                    _crossSpanMode ? Colors.white : _spanColor,
                              ),
                              onPressed: (_profile.leftVertices.isEmpty ||
                                      _profile.rightVertices.isEmpty)
                                  ? null
                                  : () => setState(() {
                                        _crossSpanMode = !_crossSpanMode;
                                        _pendingCrossFirst = null;
                                      }),
                              icon: const Icon(Icons.linear_scale, size: 16),
                              label: Text(
                                _crossSpanMode
                                    ? 'Annulla Quota Luce / Diagonale'
                                    : 'Quota Luce / Diagonale',
                              ),
                            ),
                            const SizedBox(width: 8),
                            if (activeVerts.isNotEmpty)
                              TextButton.icon(
                                style: TextButton.styleFrom(
                                  visualDensity: VisualDensity.compact,
                                  foregroundColor: const Color(0xFFDC2626),
                                ),
                                onPressed: () => setState(() {
                                  if (_activeIsLeft) {
                                    _profile = _profile.copyWith(
                                      leftVertices: const [],
                                      leftSegmentMeasures: const {},
                                      crossSpans: const [],
                                    );
                                  } else {
                                    _profile = _profile.copyWith(
                                      rightVertices: const [],
                                      rightSegmentMeasures: const {},
                                      crossSpans: const [],
                                    );
                                  }
                                }),
                                icon: const Icon(Icons.delete_sweep_outlined,
                                    size: 16),
                                label: Text(
                                  'Svuota ${_activeIsLeft ? "SX" : "DX"}',
                                ),
                              ),
                          ],
                        ),
                      ),
                    ],
                    if (_crossSpanMode)
                      Padding(
                        padding: const EdgeInsets.only(top: 6),
                        child: Container(
                          width: double.infinity,
                          padding: const EdgeInsets.symmetric(
                              horizontal: 10, vertical: 6),
                          decoration: BoxDecoration(
                            color: _spanColor.withAlpha(22),
                            borderRadius: BorderRadius.circular(8),
                            border: Border.all(color: _spanColor.withAlpha(90)),
                          ),
                          child: Text(
                            _pendingCrossFirst == null
                                ? 'Collegamento: tocca un vertice Blu (SX) o Arancio (DX)'
                                : 'Ora tocca un vertice dell\'altro lato per collegarlo a ${_pendingCrossFirst!.isLeft ? "SX" : "DX"} P${_pendingCrossFirst!.index + 1}',
                            style: const TextStyle(
                              fontSize: 12,
                              fontWeight: FontWeight.w700,
                              color: _spanColor,
                            ),
                          ),
                        ),
                      ),
                  ],
                ),
              ),

              // Squared grid interactive area
              Expanded(
                child: LayoutBuilder(
                  builder: (ctx, constraints) {
                    final size =
                        Size(constraints.maxWidth, constraints.maxHeight);
                    final g = _computeGridMetrics(size);

                    return Listener(
                      behavior: HitTestBehavior.opaque,
                      onPointerDown: (ev) {
                        if (widget.isClosed) {
                          final crossHit =
                              _hitTestCrossSpan(ev.localPosition, g);
                          if (crossHit != null) {
                            ScaffoldMessenger.of(context).showSnackBar(
                              SnackBar(
                                content: Text(
                                    '${crossHit.label}: ${crossHit.measure} ${crossHit.unit}'),
                              ),
                            );
                          }
                          return;
                        }
                        _cancelTimers();
                        _pointerDownLocal = ev.localPosition;
                        _pointerMoved = false;
                        _pendingSegmentTap = null;
                        _pendingCrossTap = null;
                        _placingWithLoupe = false;

                        final vHit = _hitTestVertex(ev.localPosition, g);
                        if (_crossSpanMode) {
                          if (vHit != null) {
                            _handleVertexTapInCrossMode(vHit);
                          }
                          return;
                        }

                        if (vHit != null) {
                          setState(() {
                            _activeIsLeft = vHit.isLeft;
                            _dragVertex = vHit;
                            _loupePointerLocal = ev.localPosition;
                            _loupeSnappedGrid =
                                _snapPxToGrid(ev.localPosition, g);
                          });
                          _deleteTimer = Timer(
                            const Duration(milliseconds: 520),
                            () {
                              if (!mounted || _pointerMoved) return;
                              _removeVertex(vHit);
                            },
                          );
                          return;
                        }

                        final segHit = _hitTestSegment(ev.localPosition, g);
                        final crossHit =
                            _hitTestCrossSpan(ev.localPosition, g);
                        if (segHit != null) {
                          _pendingSegmentTap = segHit;
                          return;
                        }
                        if (crossHit != null) {
                          _pendingCrossTap = crossHit;
                          return;
                        }

                        // Empty grid intersection: hold >= 220ms or drag shows loupe before dropping
                        _holdTimer = Timer(
                          const Duration(milliseconds: 220),
                          () {
                            if (!mounted || _pointerDownLocal == null) return;
                            setState(() {
                              _placingWithLoupe = true;
                              _loupePointerLocal = _pointerDownLocal;
                              _loupeSnappedGrid =
                                  _snapPxToGrid(_pointerDownLocal!, g);
                            });
                          },
                        );
                      },
                      onPointerMove: (ev) {
                        if (widget.isClosed || _crossSpanMode) return;
                        if (_pointerDownLocal != null &&
                            (ev.localPosition - _pointerDownLocal!).distance >
                                9.0) {
                          _pointerMoved = true;
                          _deleteTimer?.cancel();
                        }

                        if (_dragVertex != null) {
                          final snapped = _snapPxToGrid(ev.localPosition, g);
                          setState(() {
                            _loupePointerLocal = ev.localPosition;
                            _loupeSnappedGrid = snapped;
                            _profile = moveJambVertex(
                              _profile,
                              _dragVertex!.isLeft,
                              _dragVertex!.index,
                              snapped,
                            );
                          });
                          return;
                        }

                        if (_pendingSegmentTap == null &&
                            _pendingCrossTap == null &&
                            _pointerMoved) {
                          _holdTimer?.cancel();
                          setState(() {
                            _placingWithLoupe = true;
                            _loupePointerLocal = ev.localPosition;
                            _loupeSnappedGrid =
                                _snapPxToGrid(ev.localPosition, g);
                          });
                        }
                      },
                      onPointerUp: (ev) {
                        _cancelTimers();
                        if (widget.isClosed || _crossSpanMode) {
                          _pointerDownLocal = null;
                          return;
                        }

                        if (_dragVertex != null) {
                          setState(() {
                            _dragVertex = null;
                            _loupePointerLocal = null;
                            _loupeSnappedGrid = null;
                          });
                          _pointerDownLocal = null;
                          return;
                        }

                        if (!_pointerMoved && _pendingSegmentTap != null) {
                          final seg = _pendingSegmentTap!;
                          _pendingSegmentTap = null;
                          _pointerDownLocal = null;
                          _openSegmentMeasureDialog(seg.isLeft, seg.segIndex);
                          return;
                        }

                        if (!_pointerMoved && _pendingCrossTap != null) {
                          final cs = _pendingCrossTap!;
                          _pendingCrossTap = null;
                          _pointerDownLocal = null;
                          _openCrossSpanDialog(
                            leftIdx: cs.leftVertexIndex,
                            rightIdx: cs.rightVertexIndex,
                            existing: cs,
                          );
                          return;
                        }

                        if (_placingWithLoupe ||
                            (!_pointerMoved &&
                                _pointerDownLocal != null &&
                                _pendingSegmentTap == null &&
                                _pendingCrossTap == null)) {
                          final pt = _loupeSnappedGrid ??
                              _snapPxToGrid(ev.localPosition, g);
                          setState(() {
                            _profile =
                                addJambVertex(_profile, _activeIsLeft, pt);
                            _placingWithLoupe = false;
                            _loupePointerLocal = null;
                            _loupeSnappedGrid = null;
                          });
                        }
                        _pointerDownLocal = null;
                      },
                      onPointerCancel: (_) {
                        _cancelTimers();
                        setState(() {
                          _dragVertex = null;
                          _placingWithLoupe = false;
                          _loupePointerLocal = null;
                          _loupeSnappedGrid = null;
                          _pendingSegmentTap = null;
                          _pendingCrossTap = null;
                          _pointerDownLocal = null;
                        });
                      },
                      child: Stack(
                        fit: StackFit.expand,
                        children: [
                          CustomPaint(
                            painter: _JambGridPainter(
                              profile: _profile,
                              activeIsLeft: _activeIsLeft,
                              minGx: g.minGx,
                              maxGx: g.maxGx,
                              minGy: g.minGy,
                              maxGy: g.maxGy,
                              cellPx: g.cellPx,
                              centerPx: g.centerPx,
                              pendingCrossFirst: _pendingCrossFirst,
                              previewGridPoint:
                                  _placingWithLoupe ? _loupeSnappedGrid : null,
                              loupePointer: _loupePointerLocal,
                              loupeSnapped: _loupeSnappedGrid,
                              loupeColor:
                                  (_dragVertex?.isLeft ?? _activeIsLeft)
                                      ? _leftColor
                                      : _rightColor,
                              loupeLabel: _dragVertex != null
                                  ? 'P${_dragVertex!.index + 1}'
                                  : 'P${activeVerts.length + 1}',
                            ),
                            child: const SizedBox.expand(),
                          ),
                          // Top orientation label: INTERNO
                          Positioned(
                            top: 8,
                            left: 0,
                            right: 0,
                            child: IgnorePointer(
                              child: Center(
                                child: Container(
                                  padding: const EdgeInsets.symmetric(
                                      horizontal: 12, vertical: 3),
                                  decoration: BoxDecoration(
                                    color: Theme.of(context)
                                        .colorScheme
                                        .surface
                                        .withAlpha(220),
                                    borderRadius: BorderRadius.circular(12),
                                    border: Border.all(
                                      color: Colors.blueGrey.withAlpha(80),
                                    ),
                                  ),
                                  child: const Text(
                                    'INTERNO',
                                    style: TextStyle(
                                      fontSize: 11,
                                      fontWeight: FontWeight.w800,
                                      letterSpacing: 1.6,
                                      color: Color(0xFF475569),
                                    ),
                                  ),
                                ),
                              ),
                            ),
                          ),
                          // Bottom orientation label: ESTERNO
                          Positioned(
                            bottom: 8,
                            left: 0,
                            right: 0,
                            child: IgnorePointer(
                              child: Center(
                                child: Container(
                                  padding: const EdgeInsets.symmetric(
                                      horizontal: 12, vertical: 3),
                                  decoration: BoxDecoration(
                                    color: Theme.of(context)
                                        .colorScheme
                                        .surface
                                        .withAlpha(220),
                                    borderRadius: BorderRadius.circular(12),
                                    border: Border.all(
                                      color: Colors.blueGrey.withAlpha(80),
                                    ),
                                  ),
                                  child: const Text(
                                    'ESTERNO',
                                    style: TextStyle(
                                      fontSize: 11,
                                      fontWeight: FontWeight.w800,
                                      letterSpacing: 1.6,
                                      color: Color(0xFF475569),
                                    ),
                                  ),
                                ),
                              ),
                            ),
                          ),
                        ],
                      ),
                    );
                  },
                ),
              ),

              // Bottom notes & quick hint bar
              Container(
                padding: const EdgeInsets.fromLTRB(12, 8, 12, 10),
                decoration: BoxDecoration(
                  color: Theme.of(context).colorScheme.surface,
                  border: Border(
                    top: BorderSide(color: Theme.of(context).dividerColor),
                  ),
                ),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    const Text(
                      'Tocca incroci per aggiungere vertici · Tieni premuto o trascina per usare la lente · Tocco lungo su vertice per eliminarlo · Tocca un lato per la misura',
                      style: TextStyle(fontSize: 11, color: Color(0xFF64748B)),
                    ),
                    const SizedBox(height: 6),
                    TextField(
                      controller: _notesCtrl,
                      readOnly: widget.isClosed,
                      decoration: const InputDecoration(
                        labelText: 'Note sagoma / spalle / trombature',
                        hintText: 'es. Sguincio lato SX, mazzetta muraria 12 cm',
                        isDense: true,
                        border: OutlineInputBorder(),
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _SideModeButton extends StatelessWidget {
  final bool selected;
  final Color color;
  final String label;
  final String countText;
  final VoidCallback onTap;

  const _SideModeButton({
    required this.selected,
    required this.color,
    required this.label,
    required this.countText,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return Material(
      color: selected ? color : color.withAlpha(18),
      borderRadius: BorderRadius.circular(10),
      child: InkWell(
        borderRadius: BorderRadius.circular(10),
        onTap: onTap,
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 10),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(10),
            border: Border.all(
              color: selected ? color : color.withAlpha(120),
              width: selected ? 2.0 : 1.2,
            ),
          ),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Container(
                width: 10,
                height: 10,
                decoration: BoxDecoration(
                  color: selected ? Colors.white : color,
                  shape: BoxShape.circle,
                ),
              ),
              const SizedBox(width: 6),
              Flexible(
                child: Text(
                  label,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.w800,
                    color: selected ? Colors.white : color,
                  ),
                ),
              ),
              const SizedBox(width: 6),
              Container(
                padding:
                    const EdgeInsets.symmetric(horizontal: 6, vertical: 1),
                decoration: BoxDecoration(
                  color: selected
                      ? Colors.white.withAlpha(45)
                      : color.withAlpha(28),
                  borderRadius: BorderRadius.circular(8),
                ),
                child: Text(
                  countText,
                  style: TextStyle(
                    fontSize: 10.5,
                    fontWeight: FontWeight.w700,
                    color: selected ? Colors.white : color,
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

class _JambGridPainter extends CustomPainter {
  static const Color _leftColor = Color(0xFF2563EB);
  static const Color _rightColor = Color(0xFFEA580C);
  static const Color _spanColor = Color(0xFF0F766E);

  final OpeningJambProfile profile;
  final bool activeIsLeft;
  final int minGx;
  final int maxGx;
  final int minGy;
  final int maxGy;
  final double cellPx;
  final Offset centerPx;
  final ({bool isLeft, int index})? pendingCrossFirst;
  final OpeningGridPoint? previewGridPoint;
  final Offset? loupePointer;
  final OpeningGridPoint? loupeSnapped;
  final Color loupeColor;
  final String loupeLabel;

  _JambGridPainter({
    required this.profile,
    required this.activeIsLeft,
    required this.minGx,
    required this.maxGx,
    required this.minGy,
    required this.maxGy,
    required this.cellPx,
    required this.centerPx,
    required this.pendingCrossFirst,
    required this.previewGridPoint,
    required this.loupePointer,
    required this.loupeSnapped,
    required this.loupeColor,
    required this.loupeLabel,
  });

  Offset _toPx(OpeningGridPoint p) {
    final midGx = (minGx + maxGx) * 0.5;
    final midGy = (minGy + maxGy) * 0.5;
    return Offset(
      centerPx.dx + (p.x - midGx) * cellPx,
      centerPx.dy + (p.y - midGy) * cellPx,
    );
  }

  void _paintScene(Canvas canvas, Size size, {double badgeScale = 1.0}) {
    // Grid background
    final gridPaint = Paint()
      ..color = const Color(0xFF94A3B8).withAlpha(65)
      ..strokeWidth = 0.85;
    final majorPaint = Paint()
      ..color = const Color(0xFF64748B).withAlpha(90)
      ..strokeWidth = 1.15;

    final topLeft = _toPx(OpeningGridPoint(minGx.toDouble(), minGy.toDouble()));
    final botRight = _toPx(OpeningGridPoint(maxGx.toDouble(), maxGy.toDouble()));

    for (int gx = minGx; gx <= maxGx; gx++) {
      final x = _toPx(OpeningGridPoint(gx.toDouble(), 0)).dx;
      canvas.drawLine(
        Offset(x, topLeft.dy),
        Offset(x, botRight.dy),
        gx == 0 ? majorPaint : gridPaint,
      );
    }
    for (int gy = minGy; gy <= maxGy; gy++) {
      final y = _toPx(OpeningGridPoint(0, gy.toDouble())).dy;
      canvas.drawLine(
        Offset(topLeft.dx, y),
        Offset(botRight.dx, y),
        gy == 0 ? majorPaint : gridPaint,
      );
    }

    // Subtle intersection dots so snap targets are immediately clear
    final dotPaint = Paint()..color = const Color(0xFF94A3B8).withAlpha(110);
    for (int gx = minGx; gx <= maxGx; gx++) {
      for (int gy = minGy; gy <= maxGy; gy++) {
        canvas.drawCircle(
          _toPx(OpeningGridPoint(gx.toDouble(), gy.toDouble())),
          1.4,
          dotPaint,
        );
      }
    }

    void drawTag(Offset pos, String txt, Color col, {bool faint = false}) {
      final tp = TextPainter(
        text: TextSpan(
          text: txt,
          style: TextStyle(
            color: faint ? const Color(0xFF64748B) : col,
            fontSize: (faint ? 10.0 : 11.5) / badgeScale,
            fontWeight: FontWeight.w800,
          ),
        ),
        textDirection: TextDirection.ltr,
      )..layout();
      final rect = Rect.fromCenter(
        center: pos,
        width: tp.width + 10.0 / badgeScale,
        height: tp.height + 5.0 / badgeScale,
      );
      canvas.drawRRect(
        RRect.fromRectAndRadius(rect, Radius.circular(5.0 / badgeScale)),
        Paint()..color = Colors.white.withAlpha(235),
      );
      canvas.drawRRect(
        RRect.fromRectAndRadius(rect, Radius.circular(5.0 / badgeScale)),
        Paint()
          ..color = (faint ? const Color(0xFFCBD5E1) : col)
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1.1 / badgeScale,
      );
      tp.paint(canvas, Offset(pos.dx - tp.width / 2, pos.dy - tp.height / 2));
    }

    // Dashed cross spans (SX <-> DX)
    final dashPaint = Paint()
      ..color = _spanColor
      ..strokeWidth = 2.0
      ..style = PaintingStyle.stroke;
    for (final sp in profile.crossSpans) {
      if (sp.leftVertexIndex < 0 ||
          sp.leftVertexIndex >= profile.leftVertices.length ||
          sp.rightVertexIndex < 0 ||
          sp.rightVertexIndex >= profile.rightVertices.length) {
        continue;
      }
      final a = _toPx(profile.leftVertices[sp.leftVertexIndex]);
      final b = _toPx(profile.rightVertices[sp.rightVertexIndex]);
      final delta = b - a;
      final d = delta.distance;
      if (d > 2) {
        final dir = delta / d;
        double cur = 0.0;
        while (cur < d) {
          final end = math.min(d, cur + 7.0);
          canvas.drawLine(a + dir * cur, a + dir * end, dashPaint);
          cur += 12.0;
        }
        final mid = Offset((a.dx + b.dx) * 0.5, (a.dy + b.dy) * 0.5);
        final txt = sp.measure.trim().isNotEmpty
            ? '${sp.label}: ${sp.measure} ${sp.unit}'
            : '${sp.label} (+ quota)';
        drawTag(mid, txt, _spanColor);
      }
    }

    void drawPolyline({
      required List<OpeningGridPoint> verts,
      required Map<String, String> segs,
      required Color color,
      required bool isLeftSide,
    }) {
      if (verts.isNotEmpty) {
        final linePaint = Paint()
          ..color = color
          ..strokeWidth = (activeIsLeft == isLeftSide) ? 3.2 : 2.5
          ..strokeCap = StrokeCap.round
          ..strokeJoin = StrokeJoin.round
          ..style = PaintingStyle.stroke;
        for (int i = 0; i < verts.length - 1; i++) {
          final a = _toPx(verts[i]);
          final b = _toPx(verts[i + 1]);
          canvas.drawLine(a, b, linePaint);
          final mid = Offset((a.dx + b.dx) * 0.5, (a.dy + b.dy) * 0.5);
          final val = segs['$i']?.trim() ?? '';
          if (val.isNotEmpty) {
            drawTag(mid, '$val ${profile.unit}', color);
          } else {
            drawTag(mid, '+ quota', color, faint: true);
          }
        }
      }

      // Preview segment when dragging a new vertex with loupe
      if (previewGridPoint != null && activeIsLeft == isLeftSide) {
        final previewPx = _toPx(previewGridPoint!);
        if (verts.isNotEmpty) {
          canvas.drawLine(
            _toPx(verts.last),
            previewPx,
            Paint()
              ..color = color.withAlpha(140)
              ..strokeWidth = 2.2
              ..strokeCap = StrokeCap.round,
          );
        }
        canvas.drawCircle(
          previewPx,
          8.5,
          Paint()..color = color.withAlpha(180),
        );
      }

      for (int i = 0; i < verts.length; i++) {
        final p = _toPx(verts[i]);
        final isCrossStart = pendingCrossFirst != null &&
            pendingCrossFirst!.isLeft == isLeftSide &&
            pendingCrossFirst!.index == i;
        if (isCrossStart) {
          canvas.drawCircle(
            p,
            14.5,
            Paint()..color = _spanColor.withAlpha(70),
          );
        }
        canvas.drawCircle(p, 8.5, Paint()..color = color);
        canvas.drawCircle(
          p,
          8.5,
          Paint()
            ..color = Colors.white
            ..style = PaintingStyle.stroke
            ..strokeWidth = 2.0,
        );

        final tp = TextPainter(
          text: TextSpan(
            text: 'P${i + 1}',
            style: TextStyle(
              color: color,
              fontSize: 10.5 / badgeScale,
              fontWeight: FontWeight.w900,
            ),
          ),
          textDirection: TextDirection.ltr,
        )..layout();
        tp.paint(canvas, Offset(p.dx - tp.width / 2, p.dy - 21.0 / badgeScale));
      }
    }

    drawPolyline(
      verts: profile.leftVertices,
      segs: profile.leftSegmentMeasures,
      color: _leftColor,
      isLeftSide: true,
    );
    drawPolyline(
      verts: profile.rightVertices,
      segs: profile.rightSegmentMeasures,
      color: _rightColor,
      isLeftSide: false,
    );

    if (loupeSnapped != null) {
      final spx = _toPx(loupeSnapped!);
      canvas.drawCircle(
        spx,
        13.0 / badgeScale,
        Paint()
          ..color = loupeColor
          ..style = PaintingStyle.stroke
          ..strokeWidth = 2.0 / badgeScale,
      );
    }
  }

  @override
  void paint(Canvas canvas, Size size) {
    _paintScene(canvas, size, badgeScale: 1.0);

    // Floating Magnifying Glass (Loupe) above the finger when placing or moving
    if (loupePointer != null && loupeSnapped != null) {
      const double loupeRadius = 56.0;
      const double zoom = 2.4;
      final cx = loupePointer!.dx
          .clamp(loupeRadius + 8.0, size.width - loupeRadius - 8.0);
      final aboveY = loupePointer!.dy - 98.0;
      final cy = (aboveY >= loupeRadius + 10.0)
          ? aboveY
          : (loupePointer!.dy + 98.0)
              .clamp(loupeRadius + 8.0, size.height - loupeRadius - 8.0);
      final loupeCenter = Offset(cx, cy);
      final focusPx = _toPx(loupeSnapped!);

      // Shadow
      canvas.drawCircle(
        loupeCenter + const Offset(0, 4),
        loupeRadius + 2,
        Paint()..color = Colors.black.withAlpha(65),
      );

      final clip = Path()
        ..addOval(Rect.fromCircle(center: loupeCenter, radius: loupeRadius));
      canvas.save();
      canvas.clipPath(clip);
      canvas.drawRect(
        Rect.fromCircle(center: loupeCenter, radius: loupeRadius),
        Paint()..color = Colors.white,
      );
      canvas.translate(loupeCenter.dx, loupeCenter.dy);
      canvas.scale(zoom);
      canvas.translate(-focusPx.dx, -focusPx.dy);
      _paintScene(canvas, size, badgeScale: zoom);
      canvas.restore();

      // Central reticle crosshair inside loupe
      final crossPaint = Paint()
        ..color = loupeColor.withAlpha(200)
        ..strokeWidth = 1.2;
      canvas.drawLine(
        Offset(loupeCenter.dx - 16, loupeCenter.dy),
        Offset(loupeCenter.dx + 16, loupeCenter.dy),
        crossPaint,
      );
      canvas.drawLine(
        Offset(loupeCenter.dx, loupeCenter.dy - 16),
        Offset(loupeCenter.dx, loupeCenter.dy + 16),
        crossPaint,
      );

      // Loupe outer ring
      canvas.drawCircle(
        loupeCenter,
        loupeRadius,
        Paint()
          ..color = loupeColor
          ..style = PaintingStyle.stroke
          ..strokeWidth = 3.0,
      );

      // Compact coordinate pill at bottom of loupe
      final tp = TextPainter(
        text: TextSpan(
          text:
              '$loupeLabel (${loupeSnapped!.x.round()}, ${loupeSnapped!.y.round()})',
          style: const TextStyle(
            color: Colors.white,
            fontSize: 10.5,
            fontWeight: FontWeight.w800,
          ),
        ),
        textDirection: TextDirection.ltr,
      )..layout();
      final pillPos = Offset(loupeCenter.dx, loupeCenter.dy + loupeRadius - 12);
      final pillRect = Rect.fromCenter(
        center: pillPos,
        width: tp.width + 12,
        height: tp.height + 4,
      );
      canvas.drawRRect(
        RRect.fromRectAndRadius(pillRect, const Radius.circular(8)),
        Paint()..color = loupeColor,
      );
      tp.paint(
        canvas,
        Offset(pillPos.dx - tp.width / 2, pillPos.dy - tp.height / 2),
      );
    }
  }

  @override
  bool shouldRepaint(covariant _JambGridPainter old) =>
      old.profile != profile ||
      old.activeIsLeft != activeIsLeft ||
      old.pendingCrossFirst != pendingCrossFirst ||
      old.previewGridPoint != previewGridPoint ||
      old.loupePointer != loupePointer ||
      old.loupeSnapped != loupeSnapped ||
      old.cellPx != cellPx;
}
