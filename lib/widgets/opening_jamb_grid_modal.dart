import 'dart:async';
import 'dart:math' as math;
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';
import '../models/survey_models.dart';
import '../services/disto_ocr_service.dart';
import '../services/internal_geometry.dart';
import '../services/platform_capabilities.dart';

class OpeningJambTemplate {
  final String openingId;
  final String label;
  final OpeningJambProfile profile;

  const OpeningJambTemplate({
    required this.openingId,
    required this.label,
    required this.profile,
  });
}

List<OpeningJambTemplate> collectJambTemplates(
  InternalSurveyData? data, {
  List<InternalRoom> fallbackRooms = const [],
  String? excludeOpeningId,
}) {
  final rooms = (data != null && data.rooms.isNotEmpty)
      ? data.rooms
      : fallbackRooms;
  final out = <OpeningJambTemplate>[];
  for (final room in rooms) {
    for (final wall in room.walls) {
      for (final op in wall.openings) {
        if (op.id == excludeOpeningId) continue;
        final jp = op.jambProfile;
        if (jp == null || !jp.isNotEmpty) continue;
        if (jp.leftVertices.isEmpty && jp.rightVertices.isEmpty) continue;
        out.add(
          OpeningJambTemplate(
            openingId: op.id,
            label:
                '${room.name} · ${wall.code} · ${op.label} (${jp.leftVertices.length}+${jp.rightVertices.length} pt)',
            profile: jp,
          ),
        );
      }
    }
  }
  return out;
}

class OpeningJambGridModal extends StatefulWidget {
  final WallOpening opening;
  final String wallCode;
  final DistoModel distoModel;
  final bool isClosed;
  final List<OpeningJambTemplate> availableTemplates;

  const OpeningJambGridModal({
    super.key,
    required this.opening,
    required this.wallCode,
    this.distoModel = DistoModel.d5,
    this.isClosed = false,
    this.availableTemplates = const [],
  });

  @override
  State<OpeningJambGridModal> createState() => _OpeningJambGridModalState();
}

class _OpeningJambGridModalState extends State<OpeningJambGridModal> {
  static const Color _leftColor = Color(0xFF2563EB);
  static const Color _rightColor = Color(0xFFEA580C);
  static const Color _spanColor = Color(0xFF0F766E);
  static const Color _copyColor = Color(0xFF7C3AED);

  static ({String label, OpeningJambProfile profile})? _copiedClipboard;

  final ImagePicker _picker = ImagePicker();
  late OpeningJambProfile _profile;
  late TextEditingController _notesCtrl;

  bool _activeIsLeft = true;
  bool _prependMode = false;
  bool _crossSpanMode = false;
  bool _panMode = false;
  ({bool isLeft, int index})? _pendingCrossFirst;

  // Viewport zoom / pan state (stable origin — adding points never shifts/jumps the grid)
  double _zoom = 1.0;
  Offset _panOffset = Offset.zero;
  bool _initialFitDone = false;
  Size? _lastGridSize;

  // Multi-touch pinch-to-zoom / two-finger pan tracking
  final Map<int, Offset> _activePointers = {};
  double? _pinchStartDist;
  double? _pinchStartZoom;
  Offset? _pinchStartMid;
  Offset? _pinchStartPan;
  Offset? _singlePanLast;

  // Interactive pointer / loupe / long-press state
  Offset? _pointerDownLocal;
  bool _pointerMoved = false;
  bool _deletedByLongPress = false;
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

  double _baseCellPx(Size size) {
    final minDim = math.max(120.0, math.min(size.width, size.height));
    return (minDim / 13.5).clamp(22.0, 44.0).toDouble();
  }

  ({
    int minGx,
    int maxGx,
    int minGy,
    int maxGy,
    double cellPx,
    Offset centerPx,
  }) _computeGridMetrics(Size size) {
    final cellPx =
        (_baseCellPx(size) * _zoom).clamp(7.0, 180.0).toDouble();
    final originPx = Offset(
      size.width * 0.5 + _panOffset.dx,
      size.height * 0.5 + _panOffset.dy,
    );
    final minGx = ((0.0 - originPx.dx) / cellPx).floor() - 1;
    final maxGx = ((size.width - originPx.dx) / cellPx).ceil() + 1;
    final minGy = ((0.0 - originPx.dy) / cellPx).floor() - 1;
    final maxGy = ((size.height - originPx.dy) / cellPx).ceil() + 1;
    return (
      minGx: minGx,
      maxGx: maxGx,
      minGy: minGy,
      maxGy: maxGy,
      cellPx: cellPx,
      centerPx: originPx,
    );
  }

  void _fitAllVertices(Size size) {
    final allPts = [..._profile.leftVertices, ..._profile.rightVertices];
    final baseCell = _baseCellPx(size);
    if (allPts.isEmpty) {
      setState(() {
        _zoom = 1.0;
        _panOffset = Offset.zero;
      });
      return;
    }
    double minX = allPts.first.x, maxX = allPts.first.x;
    double minY = allPts.first.y, maxY = allPts.first.y;
    for (final p in allPts) {
      if (p.x < minX) minX = p.x;
      if (p.x > maxX) maxX = p.x;
      if (p.y < minY) minY = p.y;
      if (p.y > maxY) maxY = p.y;
    }
    final spanX = math.max(8.0, (maxX - minX) + 4.0);
    final spanY = math.max(8.0, (maxY - minY) + 5.0);
    final targetCell = math.min(
      math.max(40.0, size.width - 44.0) / spanX,
      math.max(40.0, size.height - 88.0) / spanY,
    );
    final nextZoom = (targetCell / baseCell).clamp(0.25, 3.0).toDouble();
    final effCell = (baseCell * nextZoom).clamp(7.0, 180.0).toDouble();
    final midX = (minX + maxX) * 0.5;
    final midY = (minY + maxY) * 0.5;
    setState(() {
      _zoom = nextZoom;
      _panOffset = Offset(-midX * effCell, -midY * effCell);
    });
  }

  void _zoomAround(Offset focalPx, Size size, double factor) {
    final baseCell = _baseCellPx(size);
    final oldCell = (baseCell * _zoom).clamp(7.0, 180.0).toDouble();
    final nextZoom = (_zoom * factor).clamp(0.25, 4.5).toDouble();
    final newCell = (baseCell * nextZoom).clamp(7.0, 180.0).toDouble();
    final oldOrigin = Offset(
      size.width * 0.5 + _panOffset.dx,
      size.height * 0.5 + _panOffset.dy,
    );
    final worldX = (focalPx.dx - oldOrigin.dx) / oldCell;
    final worldY = (focalPx.dy - oldOrigin.dy) / oldCell;
    final newOriginX = focalPx.dx - worldX * newCell;
    final newOriginY = focalPx.dy - worldY * newCell;
    setState(() {
      _zoom = nextZoom;
      _panOffset = Offset(
        newOriginX - size.width * 0.5,
        newOriginY - size.height * 0.5,
      );
    });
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
    return Offset(
      g.centerPx.dx + pt.x * g.cellPx,
      g.centerPx.dy + pt.y * g.cellPx,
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
    final gx = ((localPx.dx - g.centerPx.dx) / g.cellPx).roundToDouble();
    final gy = ((localPx.dy - g.centerPx.dy) / g.cellPx).roundToDouble();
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
    double bestDist = math.max(11.0, math.min(20.0, g.cellPx * 0.42));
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
    double bestDist = math.max(9.0, math.min(15.0, g.cellPx * 0.35));

    void scanSide(List<OpeningGridPoint> verts, bool isLeft) {
      for (int i = 0; i < verts.length - 1; i++) {
        final a = _gridToPx(verts[i], g);
        final b = _gridToPx(verts[i + 1], g);
        final dx = b.dx - a.dx;
        final dy = b.dy - a.dy;
        final lenSq = dx * dx + dy * dy;
        if (lenSq <= 1e-6) continue;
        final t = (((localPx.dx - a.dx) * dx + (localPx.dy - a.dy) * dy) /
                lenSq)
            .clamp(0.0, 1.0)
            .toDouble();
        if (t < 0.18 || t > 0.82) continue;
        final proj = Offset(a.dx + t * dx, a.dy + t * dy);
        final d = (localPx - proj).distance;
        if (d <= bestDist) {
          bestDist = d;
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
    double bestDist = math.max(11.0, math.min(18.0, g.cellPx * 0.40));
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
    final picked = await pickSurveyImage(
      _picker,
      preferredSource: src,
      imageQuality: 90,
    );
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
              const SizedBox(height: 8),
              OutlinedButton.icon(
                style: OutlinedButton.styleFrom(
                  visualDensity: VisualDensity.compact,
                ),
                onPressed: () => Navigator.of(ctx).pop('SPLIT'),
                icon: const Icon(Icons.add_location_alt_outlined, size: 16),
                label: Text(
                  'Inserisci punto tra P${segIndex + 1} e P${segIndex + 2}',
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
    if (action == 'SPLIT') {
      _splitSegmentWithVertex(isLeft, segIndex);
    } else if (action == 'CLEAR') {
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

  void _splitSegmentWithVertex(bool isLeft, int segIndex) {
    final verts = isLeft ? _profile.leftVertices : _profile.rightVertices;
    if (segIndex < 0 || segIndex >= verts.length - 1) return;
    final a = verts[segIndex];
    final b = verts[segIndex + 1];
    final midX = (a.x + b.x) * 0.5;
    final midY = (a.y + b.y) * 0.5;
    final roundX = midX.roundToDouble();
    final roundY = midY.roundToDouble();
    final sameA = (roundX - a.x).abs() < 1e-4 && (roundY - a.y).abs() < 1e-4;
    final sameB = (roundX - b.x).abs() < 1e-4 && (roundY - b.y).abs() < 1e-4;
    final midPt = (!sameA && !sameB)
        ? OpeningGridPoint(roundX, roundY)
        : OpeningGridPoint(midX, midY);

    setState(() {
      _activeIsLeft = isLeft;
      _profile = insertJambVertexAt(_profile, isLeft, segIndex + 1, midPt);
    });
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          'Nuovo punto P${segIndex + 2} inserito su lato — trascinalo per posizionarlo',
        ),
        duration: const Duration(seconds: 2),
      ),
    );
  }

  void _insertRelativeVertex({
    required bool isLeft,
    required int index,
    required bool before,
  }) {
    final verts = isLeft ? _profile.leftVertices : _profile.rightVertices;
    if (index < 0 || index >= verts.length) return;

    if (before && index > 0) {
      _splitSegmentWithVertex(isLeft, index - 1);
      return;
    }
    if (!before && index < verts.length - 1) {
      _splitSegmentWithVertex(isLeft, index);
      return;
    }

    final anchor = verts[index];
    double stepX = isLeft ? -1.0 : 1.0;
    double stepY = 0.0;
    if (verts.length >= 2) {
      final other = before ? verts[1] : verts[verts.length - 2];
      final dx = anchor.x - other.x;
      final dy = anchor.y - other.y;
      if (dx.abs() >= dy.abs() && dx.abs() > 1e-4) {
        stepX = dx > 0 ? 1.0 : -1.0;
        stepY = 0.0;
      } else if (dy.abs() > 1e-4) {
        stepX = 0.0;
        stepY = dy > 0 ? 1.0 : -1.0;
      }
    }

    bool isOccupied(OpeningGridPoint candidate) => verts.any(
          (v) =>
              (v.x - candidate.x).abs() < 1e-4 &&
              (v.y - candidate.y).abs() < 1e-4,
        );

    OpeningGridPoint newPt = OpeningGridPoint(anchor.x + stepX, anchor.y + stepY);
    if (isOccupied(newPt)) {
      final alternatives = [
        OpeningGridPoint(anchor.x, anchor.y - 1),
        OpeningGridPoint(anchor.x, anchor.y + 1),
        OpeningGridPoint(anchor.x - 1, anchor.y),
        OpeningGridPoint(anchor.x + 1, anchor.y),
      ];
      for (final alt in alternatives) {
        if (!isOccupied(alt)) {
          newPt = alt;
          break;
        }
      }
    }

    final targetIdx = before ? 0 : verts.length;

    setState(() {
      _activeIsLeft = isLeft;
      _prependMode = before;
      _profile = insertJambVertexAt(_profile, isLeft, targetIdx, newPt);
    });
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          before
              ? 'Aggiunto nuovo P1 a monte — trascinalo sulla griglia'
              : 'Aggiunto nuovo P${verts.length + 1} a valle — trascinalo sulla griglia',
        ),
        duration: const Duration(seconds: 2),
      ),
    );
  }

  Future<void> _openVertexQuickMenu(({bool isLeft, int index}) target) async {
    if (widget.isClosed) return;
    final verts =
        target.isLeft ? _profile.leftVertices : _profile.rightVertices;
    if (target.index < 0 || target.index >= verts.length) return;
    final sideName = target.isLeft ? 'Sagoma Sinistra' : 'Sagoma Destra';
    final ptLabel = 'P${target.index + 1}';

    final action = await showModalBottomSheet<String>(
      context: context,
      builder: (bCtx) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(12, 10, 12, 12),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                'Vertice $ptLabel — $sideName',
                style:
                    const TextStyle(fontSize: 15, fontWeight: FontWeight.w800),
              ),
              const SizedBox(height: 6),
              ListTile(
                dense: true,
                leading: const Icon(Icons.arrow_upward, color: Color(0xFF0F766E)),
                title: Text(target.index == 0
                    ? 'Aggiungi punto a monte (prima di $ptLabel)'
                    : 'Inserisci punto prima di $ptLabel'),
                onTap: () => Navigator.of(bCtx).pop('BEFORE'),
              ),
              ListTile(
                dense: true,
                leading:
                    const Icon(Icons.arrow_downward, color: Color(0xFF2563EB)),
                title: Text(target.index == verts.length - 1
                    ? 'Aggiungi punto a valle (dopo $ptLabel)'
                    : 'Inserisci punto dopo $ptLabel'),
                onTap: () => Navigator.of(bCtx).pop('AFTER'),
              ),
              ListTile(
                dense: true,
                leading:
                    const Icon(Icons.delete_outline, color: Color(0xFFDC2626)),
                title: Text(
                  'Elimina vertice $ptLabel',
                  style: const TextStyle(color: Color(0xFFDC2626)),
                ),
                onTap: () => Navigator.of(bCtx).pop('DELETE'),
              ),
            ],
          ),
        ),
      ),
    );

    if (!mounted || action == null) return;
    if (action == 'BEFORE') {
      _insertRelativeVertex(
          isLeft: target.isLeft, index: target.index, before: true);
    } else if (action == 'AFTER') {
      _insertRelativeVertex(
          isLeft: target.isLeft, index: target.index, before: false);
    } else if (action == 'DELETE') {
      _removeVertex(target);
    }
  }

  OpeningJambProfile _cloneJambProfile(
    OpeningJambProfile src, {
    required bool keepMeasures,
  }) {
    final now = DateTime.now().microsecondsSinceEpoch;
    return OpeningJambProfile(
      leftVertices: src.leftVertices
          .map((p) => OpeningGridPoint(p.x, p.y))
          .toList(),
      rightVertices: src.rightVertices
          .map((p) => OpeningGridPoint(p.x, p.y))
          .toList(),
      leftSegmentMeasures: keepMeasures
          ? Map<String, String>.from(src.leftSegmentMeasures)
          : const {},
      rightSegmentMeasures: keepMeasures
          ? Map<String, String>.from(src.rightSegmentMeasures)
          : const {},
      unit: src.unit,
      crossSpans: [
        for (int i = 0; i < src.crossSpans.length; i++)
          OpeningCrossSpan(
            id: 'cs_${now}_$i',
            leftVertexIndex: src.crossSpans[i].leftVertexIndex,
            rightVertexIndex: src.crossSpans[i].rightVertexIndex,
            label: src.crossSpans[i].label,
            measure: keepMeasures ? src.crossSpans[i].measure : '',
            unit: src.crossSpans[i].unit,
          ),
      ],
      notes: keepMeasures ? src.notes : '',
    );
  }

  void _applyCopiedProfile(
    OpeningJambProfile src, {
    required bool keepMeasures,
    required String sourceLabel,
  }) {
    final cloned = _cloneJambProfile(src, keepMeasures: keepMeasures);
    setState(() {
      _profile = cloned;
      _crossSpanMode = false;
      _pendingCrossFirst = null;
      if (keepMeasures && cloned.notes.isNotEmpty) {
        _notesCtrl.text = cloned.notes;
      } else if (!keepMeasures) {
        _notesCtrl.text = '';
      }
    });
    if (_lastGridSize != null) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted && _lastGridSize != null) {
          _fitAllVertices(_lastGridSize!);
        }
      });
    }
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          keepMeasures
              ? 'Spalla "$sourceLabel" ricopiata con le misure: modifica solo i valori diversi.'
              : 'Forma "$sourceLabel" ricopiata senza misure: inserisci i nuovi valori.',
        ),
      ),
    );
  }

  void _mirrorSideToOpposite({
    required bool fromLeft,
    required bool keepMeasures,
  }) {
    final srcVerts = fromLeft ? _profile.leftVertices : _profile.rightVertices;
    if (srcVerts.isEmpty) return;

    double minX = srcVerts.first.x;
    double maxX = srcVerts.first.x;
    for (final p in srcVerts) {
      if (p.x < minX) minX = p.x;
      if (p.x > maxX) maxX = p.x;
    }
    final double mirrorAxis;
    if ((fromLeft && maxX <= 0) || (!fromLeft && minX >= 0)) {
      mirrorAxis = 0.0;
    } else if (fromLeft) {
      mirrorAxis = maxX + 2.0;
    } else {
      mirrorAxis = minX - 2.0;
    }
    final mirroredVerts = [
      for (final p in srcVerts)
        OpeningGridPoint((2 * mirrorAxis - p.x).roundToDouble(), p.y),
    ];
    final srcMeasures =
        fromLeft ? _profile.leftSegmentMeasures : _profile.rightSegmentMeasures;
    final nextMeasures =
        keepMeasures ? Map<String, String>.from(srcMeasures) : <String, String>{};

    setState(() {
      _profile = fromLeft
          ? _profile.copyWith(
              rightVertices: mirroredVerts,
              rightSegmentMeasures: nextMeasures,
              crossSpans: const [],
            )
          : _profile.copyWith(
              leftVertices: mirroredVerts,
              leftSegmentMeasures: nextMeasures,
              crossSpans: const [],
            );
      _activeIsLeft = !fromLeft;
    });
    if (_lastGridSize != null) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted && _lastGridSize != null) {
          _fitAllVertices(_lastGridSize!);
        }
      });
    }
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          fromLeft
              ? 'Sagoma SX specchiata su DX (${mirroredVerts.length} vertici).'
              : 'Sagoma DX specchiata su SX (${mirroredVerts.length} vertici).',
        ),
      ),
    );
  }

  String _summarizeProfileMeasures(OpeningJambProfile jp) {
    final sx = jp.leftSegmentMeasures.values
        .where((v) => v.trim().isNotEmpty)
        .take(3)
        .join(', ');
    final dx = jp.rightSegmentMeasures.values
        .where((v) => v.trim().isNotEmpty)
        .take(3)
        .join(', ');
    final parts = <String>[
      if (sx.isNotEmpty) 'SX: $sx ${jp.unit}',
      if (dx.isNotEmpty) 'DX: $dx ${jp.unit}',
      if (jp.crossSpans.isNotEmpty) '${jp.crossSpans.length} luci',
    ];
    return parts.isEmpty ? 'Solo geometria (nessuna misura)' : parts.join(' · ');
  }

  Future<void> _openRicopiaSpallaSheet() async {
    if (widget.isClosed) return;
    bool keepMeasures = true;
    final hasCurrent = _profile.leftVertices.isNotEmpty ||
        _profile.rightVertices.isNotEmpty;
    final canMirrorLeft = _profile.leftVertices.isNotEmpty;
    final canMirrorRight = _profile.rightVertices.isNotEmpty;
    final clipboard = _copiedClipboard;
    final templates = widget.availableTemplates;

    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (sCtx) => StatefulBuilder(
        builder: (sCtx, setLocal) => SafeArea(
          child: ConstrainedBox(
            constraints: BoxConstraints(
              maxHeight: MediaQuery.sizeOf(sCtx).height * 0.78,
            ),
            child: SingleChildScrollView(
              padding: const EdgeInsets.fromLTRB(16, 4, 16, 16),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  const Row(
                    children: [
                      Icon(Icons.copy_all, color: _copyColor, size: 22),
                      SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          'RICOPIA SPALLA',
                          style: TextStyle(
                            fontSize: 16,
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 6),
                  SwitchListTile.adaptive(
                    contentPadding: EdgeInsets.zero,
                    dense: true,
                    activeTrackColor: _copyColor,
                    title: const Text(
                      'Mantieni anche le misure attuali',
                      style:
                          TextStyle(fontSize: 13, fontWeight: FontWeight.w700),
                    ),
                    subtitle: Text(
                      keepMeasures
                          ? 'Copia forma + misure: poi tocchi e modifichi solo le quote diverse.'
                          : 'Copia solo la forma della spalla con tutte le misure vuote.',
                      style: const TextStyle(fontSize: 11.5),
                    ),
                    value: keepMeasures,
                    onChanged: (v) => setLocal(() => keepMeasures = v),
                  ),
                  const Divider(height: 16),
                  if (hasCurrent)
                    Padding(
                      padding: const EdgeInsets.only(bottom: 8),
                      child: OutlinedButton.icon(
                        style: OutlinedButton.styleFrom(
                          foregroundColor: _copyColor,
                          side: const BorderSide(color: _copyColor),
                        ),
                        onPressed: () {
                          _copiedClipboard = (
                            label: '${widget.wallCode} · ${widget.opening.label}',
                            profile: _cloneJambProfile(_profile,
                                keepMeasures: true),
                          );
                          Navigator.of(sCtx).pop();
                          ScaffoldMessenger.of(context).showSnackBar(
                            const SnackBar(
                              content: Text(
                                'Spalla attuale copiata negli appunti: aprila in un\'altra luce e premi RICOPIA SPALLA.',
                              ),
                            ),
                          );
                        },
                        icon: const Icon(Icons.content_copy, size: 17),
                        label: const Text('Copia questa spalla negli appunti'),
                      ),
                    ),
                  if (canMirrorLeft || canMirrorRight) ...[
                    const Text(
                      'Specchia lato opposto (stessa luce):',
                      style: TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.w700,
                          color: Color(0xFF475569)),
                    ),
                    const SizedBox(height: 6),
                    Wrap(
                      spacing: 8,
                      runSpacing: 6,
                      children: [
                        if (canMirrorLeft)
                          FilledButton.tonalIcon(
                            onPressed: () {
                              Navigator.of(sCtx).pop();
                              _mirrorSideToOpposite(
                                fromLeft: true,
                                keepMeasures: keepMeasures,
                              );
                            },
                            icon: const Icon(Icons.flip, size: 16),
                            label: const Text('Specchia SX -> DX'),
                          ),
                        if (canMirrorRight)
                          FilledButton.tonalIcon(
                            onPressed: () {
                              Navigator.of(sCtx).pop();
                              _mirrorSideToOpposite(
                                fromLeft: false,
                                keepMeasures: keepMeasures,
                              );
                            },
                            icon: const Icon(Icons.flip, size: 16),
                            label: const Text('Specchia DX -> SX'),
                          ),
                      ],
                    ),
                    const Divider(height: 18),
                  ],
                  if (clipboard != null) ...[
                    const Text(
                      'Appunti sessione:',
                      style: TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.w700,
                          color: Color(0xFF475569)),
                    ),
                    const SizedBox(height: 4),
                    Card(
                      margin: const EdgeInsets.only(bottom: 10),
                      child: ListTile(
                        dense: true,
                        leading:
                            const Icon(Icons.content_paste, color: _copyColor),
                        title: Text(
                          'Incolla da ${clipboard.label}',
                          style: const TextStyle(fontWeight: FontWeight.w700),
                        ),
                        subtitle: Text(
                          '${clipboard.profile.leftVertices.length}+${clipboard.profile.rightVertices.length} pt · ${_summarizeProfileMeasures(clipboard.profile)}',
                          style: const TextStyle(fontSize: 11.5),
                        ),
                        trailing: const Icon(Icons.arrow_forward_ios, size: 14),
                        onTap: () {
                          Navigator.of(sCtx).pop();
                          _applyCopiedProfile(
                            clipboard.profile,
                            keepMeasures: keepMeasures,
                            sourceLabel: clipboard.label,
                          );
                        },
                      ),
                    ),
                  ],
                  if (templates.isNotEmpty) ...[
                    const Text(
                      'Spalle già disegnate nel rilievo:',
                      style: TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.w700,
                          color: Color(0xFF475569)),
                    ),
                    const SizedBox(height: 6),
                    for (final tpl in templates)
                      Card(
                        margin: const EdgeInsets.only(bottom: 6),
                        child: ListTile(
                          dense: true,
                          leading:
                              const Icon(Icons.grid_on, color: _copyColor),
                          title: Text(
                            tpl.label,
                            style: const TextStyle(fontWeight: FontWeight.w700),
                          ),
                          subtitle: Text(
                            _summarizeProfileMeasures(tpl.profile),
                            style: const TextStyle(fontSize: 11.5),
                          ),
                          trailing:
                              const Icon(Icons.arrow_forward_ios, size: 14),
                          onTap: () {
                            Navigator.of(sCtx).pop();
                            _applyCopiedProfile(
                              tpl.profile,
                              keepMeasures: keepMeasures,
                              sourceLabel: tpl.label,
                            );
                          },
                        ),
                      ),
                  ] else if (clipboard == null &&
                      !canMirrorLeft &&
                      !canMirrorRight) ...[
                    Container(
                      padding: const EdgeInsets.all(12),
                      decoration: BoxDecoration(
                        color: _copyColor.withAlpha(18),
                        borderRadius: BorderRadius.circular(10),
                        border: Border.all(color: _copyColor.withAlpha(70)),
                      ),
                      child: const Text(
                        'Nessun\'altra spalla ancora salvata in questo rilievo.\nDisegna la sagoma su una prima finestra/porta e premi Salva (o "Copia questa spalla"), poi potrai ricopiarla qui sulle aperture simili.',
                        style: TextStyle(fontSize: 12),
                      ),
                    ),
                  ],
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  void _saveAndClose() {
    final finalized = _profile.copyWith(notes: _notesCtrl.text.trim());
    if (finalized.isNotEmpty) {
      _copiedClipboard = (
        label: '${widget.wallCode} · ${widget.opening.label}',
        profile: _cloneJambProfile(finalized, keepMeasures: true),
      );
    }
    Navigator.of(context).pop(finalized);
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
            'SPALLA LUCI — ${isDoor ? "Porta" : "Finestra"} ${widget.opening.label} (${widget.wallCode})',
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
                      Wrap(
                        spacing: 6,
                        runSpacing: 6,
                        crossAxisAlignment: WrapCrossAlignment.center,
                        children: [
                          ChoiceChip(
                            visualDensity: VisualDensity.compact,
                            avatar: const Icon(Icons.first_page, size: 15),
                            label: const Text('A monte (prima di P1)',
                                style: TextStyle(fontSize: 11.5)),
                            selected: _prependMode,
                            onSelected: (_) =>
                                setState(() => _prependMode = true),
                          ),
                          ChoiceChip(
                            visualDensity: VisualDensity.compact,
                            avatar: const Icon(Icons.last_page, size: 15),
                            label: Text(
                              activeVerts.isEmpty
                                  ? 'A valle (dopo ultimo)'
                                  : 'A valle (dopo P${activeVerts.length})',
                              style: const TextStyle(fontSize: 11.5),
                            ),
                            selected: !_prependMode,
                            onSelected: (_) =>
                                setState(() => _prependMode = false),
                          ),
                          if (activeVerts.isNotEmpty)
                            OutlinedButton.icon(
                              style: OutlinedButton.styleFrom(
                                visualDensity: VisualDensity.compact,
                              ),
                              onPressed: () =>
                                  _removeVertex((isLeft: _activeIsLeft, index: 0)),
                              icon: const Icon(Icons.backspace_outlined, size: 14),
                              label: const Text(
                                'Elimina P1',
                                style: TextStyle(fontSize: 11.5),
                              ),
                            ),
                          if (activeVerts.length >= 2)
                            OutlinedButton.icon(
                              style: OutlinedButton.styleFrom(
                                visualDensity: VisualDensity.compact,
                              ),
                              onPressed: () => _removeVertex((
                                isLeft: _activeIsLeft,
                                index: activeVerts.length - 1,
                              )),
                              icon: const Icon(Icons.undo, size: 14),
                              label: Text(
                                'Elimina P${activeVerts.length}',
                                style: const TextStyle(fontSize: 11.5),
                              ),
                            ),
                          if (activeVerts.length >= 2)
                            OutlinedButton.icon(
                              style: OutlinedButton.styleFrom(
                                visualDensity: VisualDensity.compact,
                              ),
                              onPressed: () => setState(() {
                                _profile = reverseJambVertices(
                                    _profile, _activeIsLeft);
                              }),
                              icon: const Icon(Icons.swap_vert, size: 15),
                              label: const Text('Inverti verso',
                                  style: TextStyle(fontSize: 11.5)),
                            ),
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
                            icon: const Icon(Icons.linear_scale, size: 15),
                            label: Text(
                              _crossSpanMode
                                  ? 'Annulla Quota Luce / Diagonale'
                                  : 'Quota Luce / Diagonale',
                              style: const TextStyle(fontSize: 11.5),
                            ),
                          ),
                          FilledButton.tonalIcon(
                            style: FilledButton.styleFrom(
                              visualDensity: VisualDensity.compact,
                              backgroundColor: _copyColor.withAlpha(24),
                              foregroundColor: _copyColor,
                            ),
                            onPressed: _openRicopiaSpallaSheet,
                            icon: const Icon(Icons.copy_all, size: 15),
                            label: const Text(
                              'RICOPIA SPALLA',
                              style: TextStyle(
                                fontSize: 11.5,
                                fontWeight: FontWeight.w800,
                              ),
                            ),
                          ),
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
                                  size: 15),
                              label: Text(
                                'Svuota ${_activeIsLeft ? "SX" : "DX"}',
                                style: const TextStyle(fontSize: 11.5),
                              ),
                            ),
                        ],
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

              // Infinite full-bleed squared grid with zoom, pan & pinch
              Expanded(
                child: LayoutBuilder(
                  builder: (ctx, constraints) {
                    final size =
                        Size(constraints.maxWidth, constraints.maxHeight);
                    _lastGridSize = size;
                    if (!_initialFitDone && size.width > 0 && size.height > 0) {
                      _initialFitDone = true;
                      if (_profile.leftVertices.isNotEmpty ||
                          _profile.rightVertices.isNotEmpty) {
                        WidgetsBinding.instance.addPostFrameCallback((_) {
                          if (mounted) _fitAllVertices(size);
                        });
                      }
                    }
                    final g = _computeGridMetrics(size);

                    return Listener(
                      behavior: HitTestBehavior.opaque,
                      onPointerSignal: (signal) {
                        if (signal is PointerScrollEvent) {
                          final factor = signal.scrollDelta.dy < 0 ? 1.16 : 0.86;
                          _zoomAround(signal.localPosition, size, factor);
                        }
                      },
                      onPointerDown: (ev) {
                        _activePointers[ev.pointer] = ev.localPosition;
                        if (_activePointers.length >= 2) {
                          _cancelTimers();
                          final pts = _activePointers.values.toList();
                          _pinchStartDist =
                              math.max(12.0, (pts[0] - pts[1]).distance);
                          _pinchStartZoom = _zoom;
                          _pinchStartMid = Offset(
                            (pts[0].dx + pts[1].dx) * 0.5,
                            (pts[0].dy + pts[1].dy) * 0.5,
                          );
                          _pinchStartPan = _panOffset;
                          _singlePanLast = null;
                          _pointerMoved = false;
                          _deletedByLongPress = false;
                          setState(() {
                            _dragVertex = null;
                            _placingWithLoupe = false;
                            _loupePointerLocal = null;
                            _loupeSnappedGrid = null;
                            _pendingSegmentTap = null;
                            _pendingCrossTap = null;
                            _pointerDownLocal = null;
                          });
                          return;
                        }

                        if (_panMode) {
                          _singlePanLast = ev.localPosition;
                          return;
                        }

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
                          } else {
                            _singlePanLast = ev.localPosition;
                          }
                          return;
                        }
                        _cancelTimers();
                        _pointerDownLocal = ev.localPosition;
                        _pointerMoved = false;
                        _deletedByLongPress = false;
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
                              _deletedByLongPress = true;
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
                        if (_activePointers.containsKey(ev.pointer)) {
                          _activePointers[ev.pointer] = ev.localPosition;
                        }
                        // 2-finger pinch-to-zoom & pan
                        if (_activePointers.length >= 2 &&
                            _pinchStartDist != null &&
                            _pinchStartZoom != null &&
                            _pinchStartMid != null &&
                            _pinchStartPan != null) {
                          final pts = _activePointers.values.toList();
                          final curDist =
                              math.max(12.0, (pts[0] - pts[1]).distance);
                          final curMid = Offset(
                            (pts[0].dx + pts[1].dx) * 0.5,
                            (pts[0].dy + pts[1].dy) * 0.5,
                          );
                          final baseCell = _baseCellPx(size);
                          final oldCell = (baseCell * _pinchStartZoom!)
                              .clamp(7.0, 180.0)
                              .toDouble();
                          final nextZoom = (_pinchStartZoom! *
                                  (curDist / _pinchStartDist!))
                              .clamp(0.25, 4.5)
                              .toDouble();
                          final newCell = (baseCell * nextZoom)
                              .clamp(7.0, 180.0)
                              .toDouble();
                          final oldOrigin = Offset(
                            size.width * 0.5 + _pinchStartPan!.dx,
                            size.height * 0.5 + _pinchStartPan!.dy,
                          );
                          final worldX =
                              (_pinchStartMid!.dx - oldOrigin.dx) / oldCell;
                          final worldY =
                              (_pinchStartMid!.dy - oldOrigin.dy) / oldCell;
                          setState(() {
                            _zoom = nextZoom;
                            _panOffset = Offset(
                              curMid.dx - worldX * newCell - size.width * 0.5,
                              curMid.dy - worldY * newCell - size.height * 0.5,
                            );
                          });
                          return;
                        }

                        if (_pinchStartDist != null) {
                          return;
                        }

                        if (_singlePanLast != null) {
                          final delta = ev.localPosition - _singlePanLast!;
                          setState(() {
                            _panOffset += delta;
                            _singlePanLast = ev.localPosition;
                          });
                          return;
                        }

                        if (widget.isClosed ||
                            _crossSpanMode ||
                            _panMode ||
                            _deletedByLongPress) {
                          return;
                        }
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
                        final wasPinchGesture =
                            _activePointers.length >= 2 ||
                                _pinchStartDist != null;
                        _activePointers.remove(ev.pointer);
                        if (_activePointers.isEmpty) {
                          _pinchStartDist = null;
                          _pinchStartZoom = null;
                          _pinchStartMid = null;
                          _pinchStartPan = null;
                        }
                        if (_singlePanLast != null) {
                          _singlePanLast = null;
                          return;
                        }
                        if (wasPinchGesture) {
                          _cancelTimers();
                          _pointerDownLocal = null;
                          _pointerMoved = false;
                          return;
                        }

                        _cancelTimers();
                        if (_deletedByLongPress) {
                          _deletedByLongPress = false;
                          _pointerDownLocal = null;
                          return;
                        }
                        if (widget.isClosed || _crossSpanMode || _panMode) {
                          _pointerDownLocal = null;
                          return;
                        }

                        if (_dragVertex != null) {
                          final tappedVertex =
                              (!_pointerMoved && !_deletedByLongPress)
                                  ? _dragVertex
                                  : null;
                          setState(() {
                            _dragVertex = null;
                            _loupePointerLocal = null;
                            _loupeSnappedGrid = null;
                          });
                          _pointerDownLocal = null;
                          if (tappedVertex != null) {
                            _openVertexQuickMenu(tappedVertex);
                          }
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
                            _profile = addJambVertex(
                              _profile,
                              _activeIsLeft,
                              pt,
                              atStart: _prependMode,
                            );
                            _placingWithLoupe = false;
                            _loupePointerLocal = null;
                            _loupeSnappedGrid = null;
                          });
                        }
                        _pointerDownLocal = null;
                      },
                      onPointerCancel: (ev) {
                        _activePointers.remove(ev.pointer);
                        if (_activePointers.isEmpty) {
                          _pinchStartDist = null;
                          _pinchStartZoom = null;
                          _pinchStartMid = null;
                          _pinchStartPan = null;
                        }
                        _singlePanLast = null;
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
                          ClipRect(
                            child: CustomPaint(
                              painter: _JambGridPainter(
                                profile: _profile,
                                activeIsLeft: _activeIsLeft,
                                prependMode: _prependMode,
                                minGx: g.minGx,
                                maxGx: g.maxGx,
                                minGy: g.minGy,
                                maxGy: g.maxGy,
                                cellPx: g.cellPx,
                                centerPx: g.centerPx,
                                pendingCrossFirst: _pendingCrossFirst,
                                previewGridPoint: _placingWithLoupe
                                    ? _loupeSnappedGrid
                                    : null,
                                loupePointer: _loupePointerLocal,
                                loupeSnapped: _loupeSnappedGrid,
                                loupeColor:
                                    (_dragVertex?.isLeft ?? _activeIsLeft)
                                        ? _leftColor
                                        : _rightColor,
                                loupeLabel: _dragVertex != null
                                    ? 'P${_dragVertex!.index + 1}'
                                    : (_prependMode && activeVerts.isNotEmpty
                                        ? 'Monte'
                                        : 'P${activeVerts.length + 1}'),
                              ),
                              child: const SizedBox.expand(),
                            ),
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
                          // Floating zoom & pan controls (right side)
                          Positioned(
                            right: 10,
                            top: 10,
                            child: Card(
                              elevation: 3,
                              color: Theme.of(context)
                                  .colorScheme
                                  .surface
                                  .withAlpha(242),
                              margin: EdgeInsets.zero,
                              shape: RoundedRectangleBorder(
                                borderRadius: BorderRadius.circular(12),
                                side: BorderSide(
                                    color: Theme.of(context).dividerColor),
                              ),
                              child: Column(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  IconButton(
                                    visualDensity: VisualDensity.compact,
                                    tooltip: 'Zoom avanti',
                                    icon: const Icon(Icons.add, size: 19),
                                    onPressed: () => _zoomAround(
                                      Offset(
                                          size.width * 0.5, size.height * 0.5),
                                      size,
                                      1.28,
                                    ),
                                  ),
                                  Text(
                                    '${(_zoom * 100).round()}%',
                                    style: const TextStyle(
                                      fontSize: 10,
                                      fontWeight: FontWeight.w800,
                                      color: Color(0xFF475569),
                                    ),
                                  ),
                                  IconButton(
                                    visualDensity: VisualDensity.compact,
                                    tooltip: 'Zoom indietro',
                                    icon: const Icon(Icons.remove, size: 19),
                                    onPressed: () => _zoomAround(
                                      Offset(
                                          size.width * 0.5, size.height * 0.5),
                                      size,
                                      0.78,
                                    ),
                                  ),
                                  const Divider(height: 1, indent: 6, endIndent: 6),
                                  IconButton(
                                    visualDensity: VisualDensity.compact,
                                    tooltip: 'Adatta e centra tutto',
                                    icon: const Icon(
                                        Icons.center_focus_strong,
                                        size: 18),
                                    onPressed: () => _fitAllVertices(size),
                                  ),
                                  if (!widget.isClosed)
                                    IconButton(
                                      visualDensity: VisualDensity.compact,
                                      tooltip: _panMode
                                          ? 'Torna a disegno'
                                          : 'Sposta vista (1 dito)',
                                      color: _panMode
                                          ? const Color(0xFFEA580C)
                                          : null,
                                      icon: Icon(
                                        _panMode
                                            ? Icons.pan_tool
                                            : Icons.pan_tool_outlined,
                                        size: 18,
                                      ),
                                      onPressed: () =>
                                          setState(() => _panMode = !_panMode),
                                    ),
                                ],
                              ),
                            ),
                          ),
                          if (_panMode)
                            Positioned(
                              left: 10,
                              top: 10,
                              child: IgnorePointer(
                                child: Container(
                                  padding: const EdgeInsets.symmetric(
                                      horizontal: 10, vertical: 5),
                                  decoration: BoxDecoration(
                                    color: const Color(0xFFEA580C)
                                        .withAlpha(230),
                                    borderRadius: BorderRadius.circular(10),
                                  ),
                                  child: const Text(
                                    'Modalità sposta vista',
                                    style: TextStyle(
                                      color: Colors.white,
                                      fontSize: 11,
                                      fontWeight: FontWeight.w700,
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
                      'Tocca incroci per aggiungere a monte (Prima di P1) o a valle (Dopo ultimo) · Tocca un vertice per menu rapido o tienilo premuto per eliminarlo · Tocca un lato per quota o per inserire un punto',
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
  final bool prependMode;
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
    required this.prependMode,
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
    return Offset(
      centerPx.dx + p.x * cellPx,
      centerPx.dy + p.y * cellPx,
    );
  }

  void _paintScene(Canvas canvas, Size size, {double badgeScale = 1.0}) {
    // Full-viewport squared grid background extending infinitely in every direction
    final gridPaint = Paint()
      ..color = const Color(0xFF94A3B8).withAlpha(cellPx >= 18 ? 62 : 42)
      ..strokeWidth = 0.8 / badgeScale;
    final majorPaint = Paint()
      ..color = const Color(0xFF64748B).withAlpha(110)
      ..strokeWidth = 1.15 / badgeScale;
    final axisPaint = Paint()
      ..color = const Color(0xFF475569).withAlpha(145)
      ..strokeWidth = 1.45 / badgeScale;

    final drawMinor = cellPx >= 12.0;
    for (int gx = minGx; gx <= maxGx; gx++) {
      final isAxis = gx == 0;
      final isMajor = gx % 5 == 0;
      if (!drawMinor && !isMajor && !isAxis) continue;
      final x = _toPx(OpeningGridPoint(gx.toDouble(), 0)).dx;
      if (x < -2 || x > size.width + 2) continue;
      canvas.drawLine(
        Offset(x, 0),
        Offset(x, size.height),
        isAxis ? axisPaint : (isMajor ? majorPaint : gridPaint),
      );
    }
    for (int gy = minGy; gy <= maxGy; gy++) {
      final isAxis = gy == 0;
      final isMajor = gy % 5 == 0;
      if (!drawMinor && !isMajor && !isAxis) continue;
      final y = _toPx(OpeningGridPoint(0, gy.toDouble())).dy;
      if (y < -2 || y > size.height + 2) continue;
      canvas.drawLine(
        Offset(0, y),
        Offset(size.width, y),
        isAxis ? axisPaint : (isMajor ? majorPaint : gridPaint),
      );
    }

    // Subtle intersection dots when zoomed comfortably
    if (cellPx >= 16.0) {
      final dotPaint = Paint()..color = const Color(0xFF94A3B8).withAlpha(110);
      for (int gx = minGx; gx <= maxGx; gx++) {
        final x = centerPx.dx + gx * cellPx;
        if (x < -2 || x > size.width + 2) continue;
        for (int gy = minGy; gy <= maxGy; gy++) {
          final y = centerPx.dy + gy * cellPx;
          if (y < -2 || y > size.height + 2) continue;
          canvas.drawCircle(Offset(x, y), 1.35 / badgeScale, dotPaint);
        }
      }
    }

    // Subtle coordinate ruler ticks on top & left edges (only on main canvas, not inside loupe)
    if (badgeScale == 1.0) {
      final labelStep = cellPx >= 30 ? 2 : (cellPx >= 15 ? 5 : 10);
      const tickStyle = TextStyle(
        color: Color(0xFF94A3B8),
        fontSize: 9.5,
        fontWeight: FontWeight.w600,
      );
      for (int gx = minGx; gx <= maxGx; gx++) {
        if (gx % labelStep != 0) continue;
        final x = centerPx.dx + gx * cellPx;
        if (x < 24 || x > size.width - 52) continue;
        final tp = TextPainter(
          text: TextSpan(text: '$gx', style: tickStyle),
          textDirection: TextDirection.ltr,
        )..layout();
        tp.paint(canvas, Offset(x - tp.width / 2, 2));
      }
      for (int gy = minGy; gy <= maxGy; gy++) {
        if (gy % labelStep != 0) continue;
        final y = centerPx.dy + gy * cellPx;
        if (y < 20 || y > size.height - 20) continue;
        final tp = TextPainter(
          text: TextSpan(text: '$gy', style: tickStyle),
          textDirection: TextDirection.ltr,
        )..layout();
        tp.paint(canvas, Offset(3, y - tp.height / 2));
      }
    }

    void drawTag(Offset pos, String txt, Color col, {bool faint = false}) {
      if (faint && txt == '+') {
        final r = 7.5 / badgeScale;
        canvas.drawCircle(
          pos,
          r,
          Paint()..color = Colors.white.withAlpha(235),
        );
        canvas.drawCircle(
          pos,
          r,
          Paint()
            ..color = col.withAlpha(145)
            ..style = PaintingStyle.stroke
            ..strokeWidth = 1.1 / badgeScale,
        );
        final arm = 3.2 / badgeScale;
        final plusPaint = Paint()
          ..color = col.withAlpha(210)
          ..strokeWidth = 1.4 / badgeScale
          ..strokeCap = StrokeCap.round;
        canvas.drawLine(
            Offset(pos.dx - arm, pos.dy), Offset(pos.dx + arm, pos.dy), plusPaint);
        canvas.drawLine(
            Offset(pos.dx, pos.dy - arm), Offset(pos.dx, pos.dy + arm), plusPaint);
        return;
      }

      final tp = TextPainter(
        text: TextSpan(
          text: txt,
          style: TextStyle(
            color: faint ? const Color(0xFF64748B) : col,
            fontSize: (faint ? 10.0 : 11.0) / badgeScale,
            fontWeight: FontWeight.w800,
          ),
        ),
        textDirection: TextDirection.ltr,
      )..layout();
      final rect = Rect.fromCenter(
        center: pos,
        width: tp.width + 9.0 / badgeScale,
        height: tp.height + 4.0 / badgeScale,
      );
      canvas.drawRRect(
        RRect.fromRectAndRadius(rect, Radius.circular(5.0 / badgeScale)),
        Paint()..color = Colors.white.withAlpha(238),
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
      ..strokeWidth = 2.0 / badgeScale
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
          ..strokeWidth = ((activeIsLeft == isLeftSide) ? 3.2 : 2.5) / badgeScale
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
            drawTag(mid, '+', color, faint: true);
          }
        }
      }

      // Preview segment when dragging a new vertex with loupe
      if (previewGridPoint != null && activeIsLeft == isLeftSide) {
        final previewPx = _toPx(previewGridPoint!);
        if (verts.isNotEmpty) {
          final anchorPx = _toPx(prependMode ? verts.first : verts.last);
          canvas.drawLine(
            anchorPx,
            previewPx,
            Paint()
              ..color = color.withAlpha(155)
              ..strokeWidth = 2.4 / badgeScale
              ..strokeCap = StrokeCap.round,
          );
        }
        canvas.drawCircle(
          previewPx,
          8.5 / badgeScale,
          Paint()..color = color.withAlpha(185),
        );
      }

      // Active insertion endpoint halo (shows whether next tap adds at P1 or last point)
      if (activeIsLeft == isLeftSide && verts.isNotEmpty) {
        final activeEndIdx = prependMode ? 0 : verts.length - 1;
        final endPx = _toPx(verts[activeEndIdx]);
        canvas.drawCircle(
          endPx,
          12.5 / badgeScale,
          Paint()
            ..color = color.withAlpha(90)
            ..style = PaintingStyle.stroke
            ..strokeWidth = 2.0 / badgeScale,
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
            14.5 / badgeScale,
            Paint()..color = _spanColor.withAlpha(70),
          );
        }
        canvas.drawCircle(p, 8.2 / badgeScale, Paint()..color = color);
        canvas.drawCircle(
          p,
          8.2 / badgeScale,
          Paint()
            ..color = Colors.white
            ..style = PaintingStyle.stroke
            ..strokeWidth = 2.0 / badgeScale,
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
        tp.paint(canvas, Offset(p.dx - tp.width / 2, p.dy - 20.0 / badgeScale));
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
      final double zoom = cellPx < 24.0
          ? (56.0 / math.max(8.0, cellPx)).clamp(2.2, 4.0).toDouble()
          : 2.3;
      final minCx = loupeRadius + 8.0;
      final maxCx = math.max(minCx, size.width - loupeRadius - 8.0);
      final cx = loupePointer!.dx.clamp(minCx, maxCx).toDouble();
      final minCy = loupeRadius + 8.0;
      final maxCy = math.max(minCy, size.height - loupeRadius - 8.0);
      final aboveY = loupePointer!.dy - 98.0;
      final cy = (aboveY >= loupeRadius + 10.0)
          ? aboveY
          : (loupePointer!.dy + 98.0).clamp(minCy, maxCy).toDouble();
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
      old.prependMode != prependMode ||
      old.pendingCrossFirst != pendingCrossFirst ||
      old.previewGridPoint != previewGridPoint ||
      old.loupePointer != loupePointer ||
      old.loupeSnapped != loupeSnapped ||
      old.cellPx != cellPx ||
      old.centerPx != centerPx ||
      old.minGx != minGx ||
      old.maxGx != maxGx ||
      old.minGy != minGy ||
      old.maxGy != maxGy;
}
