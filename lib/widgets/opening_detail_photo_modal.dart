import 'dart:io';
import 'dart:math' as math;
import 'dart:ui' as ui;
import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';
import '../models/survey_models.dart';
import '../services/crosshair_renderer.dart';
import '../services/disto_ocr_service.dart';
import '../services/internal_geometry.dart';

class OpeningDetailPhotoModal extends StatefulWidget {
  final WallOpening opening;
  final String wallCode;
  final DistoModel distoModel;
  final bool isClosed;

  const OpeningDetailPhotoModal({
    super.key,
    required this.opening,
    required this.wallCode,
    this.distoModel = DistoModel.d5,
    this.isClosed = false,
  });

  @override
  State<OpeningDetailPhotoModal> createState() =>
      _OpeningDetailPhotoModalState();
}

class _OpeningDetailPhotoModalState extends State<OpeningDetailPhotoModal> {
  static const List<({int value, String name})> _quoteColors = [
    (value: 0xFFFACC15, name: 'Giallo'),
    (value: 0xFF22D3EE, name: 'Ciano'),
    (value: 0xFFEF4444, name: 'Rosso'),
    (value: 0xFF4ADE80, name: 'Verde'),
    (value: 0xFFFB923C, name: 'Arancio'),
    (value: 0xFFF472B6, name: 'Magenta'),
  ];

  final ImagePicker _picker = ImagePicker();
  late String? _photoPath;
  late List<OpeningPhotoQuote> _quotes;
  late TextEditingController _notesCtrl;

  ui.Image? _decodedImage;
  int _selectedColor = 0xFFFACC15;
  bool _drawMode = true;
  String? _selectedQuoteId;

  // In-progress line drawing in % coordinates (0..100)
  Offset? _pendingStartPct;
  Offset? _pendingEndPct;

  // Endpoint dragging of existing quote: (quoteId, isStartEndpoint)
  ({String id, bool isStart})? _draggingEndpoint;

  @override
  void initState() {
    super.initState();
    _photoPath = widget.opening.detailPhotoPath;
    _quotes = [...widget.opening.photoQuotes];
    _notesCtrl = TextEditingController(text: widget.opening.detailNotes);
    if (_photoPath != null && _photoPath!.trim().isNotEmpty) {
      _loadDecodedImage(_photoPath!);
    }
  }

  @override
  void dispose() {
    _notesCtrl.dispose();
    super.dispose();
  }

  Future<void> _loadDecodedImage(String path) async {
    final img = await decodeFileUiImage(path);
    if (!mounted) return;
    setState(() => _decodedImage = img);
  }

  Rect _containedImageRect(Size boxSize) {
    final img = _decodedImage;
    if (img == null || img.width <= 0 || img.height <= 0) {
      return Offset.zero & boxSize;
    }
    final imgRatio = img.width / img.height;
    final boxRatio = boxSize.width / math.max(1.0, boxSize.height);
    if (imgRatio > boxRatio) {
      final w = boxSize.width;
      final h = w / imgRatio;
      return Rect.fromLTWH(0, (boxSize.height - h) * 0.5, w, h);
    } else {
      final h = boxSize.height;
      final w = h * imgRatio;
      return Rect.fromLTWH((boxSize.width - w) * 0.5, 0, w, h);
    }
  }

  Offset _localToPct(Offset local, Rect imgRect) {
    final xPct = ((local.dx - imgRect.left) / math.max(1.0, imgRect.width) * 100.0)
        .clamp(0.0, 100.0)
        .toDouble();
    final yPct = ((local.dy - imgRect.top) / math.max(1.0, imgRect.height) * 100.0)
        .clamp(0.0, 100.0)
        .toDouble();
    return Offset(xPct, yPct);
  }

  Offset _pctToLocal(double xPct, double yPct, Rect imgRect) {
    return Offset(
      imgRect.left + (xPct / 100.0) * imgRect.width,
      imgRect.top + (yPct / 100.0) * imgRect.height,
    );
  }

  Future<void> _pickPhoto(ImageSource src) async {
    if (widget.isClosed) return;
    final picked = await _picker.pickImage(source: src, imageQuality: 90);
    if (picked == null || !mounted) return;
    setState(() {
      _photoPath = picked.path;
      _decodedImage = null;
    });
    await _loadDecodedImage(picked.path);
  }

  Future<String?> _readDistoOcrMeasure(BuildContext ctx) async {
    final src = await showModalBottomSheet<ImageSource>(
      context: ctx,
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

  Future<void> _openQuoteDialog({
    required Offset startPct,
    required Offset endPct,
    OpeningPhotoQuote? existing,
  }) async {
    if (widget.isClosed) return;
    final existingLabel = existing?.measureLabel ?? '';
    String unit = existingLabel.contains(' m') ? 'm' : 'cm';
    final rawNum = existingLabel
        .replaceAll(RegExp(r'\s*(cm|m)\s*$', caseSensitive: false), '')
        .trim();
    final measureCtrl = TextEditingController(text: rawNum);
    final noteCtrl = TextEditingController(text: existing?.note ?? '');
    int colorVal = existing?.colorValue ?? _selectedColor;
    bool readingOcr = false;

    final action = await showDialog<String>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setLocal) => AlertDialog(
          title: Text(
            existing == null ? 'Nuova quota su foto' : 'Modifica quota',
            style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w800),
          ),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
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
                          hintText: unit == 'cm' ? 'es. 92.5' : 'es. 0.925',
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
                            final m = await _readDistoOcrMeasure(ctx);
                            if (m != null && ctx.mounted) {
                              setLocal(() {
                                unit = 'm';
                                measureCtrl.text = m;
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
                        : 'Leggi da schermo DISTO (OCR)',
                    style: const TextStyle(fontSize: 12),
                  ),
                ),
                const SizedBox(height: 10),
                TextField(
                  controller: noteCtrl,
                  decoration: const InputDecoration(
                    labelText: 'Nota su questa quota (opzionale)',
                    hintText: 'es. Luce interna, altezza maniglia...',
                    isDense: true,
                    border: OutlineInputBorder(),
                  ),
                ),
                const SizedBox(height: 12),
                const Text(
                  'Colore visibile della quota',
                  style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700),
                ),
                const SizedBox(height: 6),
                Wrap(
                  spacing: 8,
                  runSpacing: 6,
                  children: _quoteColors.map((c) {
                    final selected = colorVal == c.value;
                    return InkWell(
                      borderRadius: BorderRadius.circular(20),
                      onTap: () => setLocal(() => colorVal = c.value),
                      child: Container(
                        width: 30,
                        height: 30,
                        decoration: BoxDecoration(
                          color: Color(c.value),
                          shape: BoxShape.circle,
                          border: Border.all(
                            color: selected
                                ? Colors.black
                                : Colors.black.withAlpha(70),
                            width: selected ? 3 : 1,
                          ),
                        ),
                        child: selected
                            ? const Icon(Icons.check,
                                size: 16, color: Colors.black)
                            : null,
                      ),
                    );
                  }).toList(),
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
              style: FilledButton.styleFrom(
                backgroundColor: const Color(0xFFEA580C),
              ),
              onPressed: () => Navigator.of(ctx).pop('SAVE'),
              child: const Text('Salva quota'),
            ),
          ],
        ),
      ),
    );

    final numText = sanitizeDistoMeasureInput(measureCtrl.text);
    final noteText = noteCtrl.text.trim();
    measureCtrl.dispose();
    noteCtrl.dispose();
    if (!mounted) return;

    if (action == 'DELETE' && existing != null) {
      setState(() {
        _quotes = _quotes.where((q) => q.id != existing.id).toList();
        if (_selectedQuoteId == existing.id) _selectedQuoteId = null;
      });
      return;
    }

    if (action == 'SAVE') {
      final formattedMeasure = numText.isEmpty ? '' : '$numText $unit';
      if (existing != null) {
        final next = existing.copyWith(
          measureLabel: formattedMeasure,
          note: noteText,
          colorValue: colorVal,
        );
        setState(() {
          _quotes = _quotes.map((q) => q.id == existing.id ? next : q).toList();
          _selectedColor = colorVal;
          _selectedQuoteId = next.id;
        });
      } else {
        final created = OpeningPhotoQuote(
          id: makeInternalId('pq'),
          startXPct: startPct.dx,
          startYPct: startPct.dy,
          endXPct: endPct.dx,
          endYPct: endPct.dy,
          measureLabel: formattedMeasure,
          note: noteText,
          colorValue: colorVal,
        );
        setState(() {
          _quotes = [..._quotes, created];
          _selectedColor = colorVal;
          _selectedQuoteId = created.id;
        });
      }
    }
  }

  ({String id, bool isStart})? _hitTestEndpoint(Offset local, Rect imgRect) {
    for (final q in _quotes.reversed) {
      final a = _pctToLocal(q.startXPct, q.startYPct, imgRect);
      final b = _pctToLocal(q.endXPct, q.endYPct, imgRect);
      if ((local - a).distance <= 24.0) return (id: q.id, isStart: true);
      if ((local - b).distance <= 24.0) return (id: q.id, isStart: false);
    }
    return null;
  }

  OpeningPhotoQuote? _hitTestQuoteMid(Offset local, Rect imgRect) {
    for (final q in _quotes.reversed) {
      final a = _pctToLocal(q.startXPct, q.startYPct, imgRect);
      final b = _pctToLocal(q.endXPct, q.endYPct, imgRect);
      final mid = Offset((a.dx + b.dx) * 0.5, (a.dy + b.dy) * 0.5);
      if ((local - mid).distance <= 32.0) return q;
    }
    return null;
  }

  void _saveAndClose() {
    final updated = widget.opening.copyWith(
      detailPhotoPath: _photoPath,
      clearDetailPhotoPath: _photoPath == null || _photoPath!.trim().isEmpty,
      detailNotes: _notesCtrl.text.trim(),
      photoQuotes: _quotes,
    );
    Navigator.of(context).pop(updated);
  }

  @override
  Widget build(BuildContext context) {
    final isDoor = widget.opening.kind == OpeningKind.porta;
    final hasFile = _photoPath != null &&
        _photoPath!.trim().isNotEmpty &&
        File(_photoPath!).existsSync();

    return Dialog.fullscreen(
      child: Scaffold(
        backgroundColor: const Color(0xFF0F172A),
        appBar: AppBar(
          backgroundColor: const Color(0xFF0F172A),
          foregroundColor: Colors.white,
          title: Text(
            'Foto & Quote — ${isDoor ? "Porta" : "Finestra"} ${widget.opening.label} (${widget.wallCode})',
            style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w800),
          ),
          actions: [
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
              // Toolbar with camera/gallery, draw/select toggle, visible colors
              if (!widget.isClosed)
                Container(
                  color: const Color(0xFF1E293B),
                  padding:
                      const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
                  child: SingleChildScrollView(
                    scrollDirection: Axis.horizontal,
                    child: Row(
                      children: [
                        FilledButton.icon(
                          style: FilledButton.styleFrom(
                            backgroundColor: const Color(0xFFE30613),
                            visualDensity: VisualDensity.compact,
                          ),
                          onPressed: () => _pickPhoto(ImageSource.camera),
                          icon: const Icon(Icons.camera_alt_outlined, size: 16),
                          label: Text(hasFile ? 'Rifai foto' : 'Scatta foto'),
                        ),
                        const SizedBox(width: 6),
                        OutlinedButton.icon(
                          style: OutlinedButton.styleFrom(
                            foregroundColor: Colors.white,
                            side: const BorderSide(color: Colors.white38),
                            visualDensity: VisualDensity.compact,
                          ),
                          onPressed: () => _pickPhoto(ImageSource.gallery),
                          icon:
                              const Icon(Icons.photo_library_outlined, size: 16),
                          label: const Text('Galleria'),
                        ),
                        if (hasFile) ...[
                          const SizedBox(width: 10),
                          ChoiceChip(
                            label: const Text('Traccia quota'),
                            avatar: const Icon(Icons.straighten, size: 15),
                            selected: _drawMode,
                            onSelected: (_) => setState(() => _drawMode = true),
                          ),
                          const SizedBox(width: 6),
                          ChoiceChip(
                            label: const Text('Sposta / Modifica'),
                            avatar: const Icon(Icons.open_with, size: 15),
                            selected: !_drawMode,
                            onSelected: (_) => setState(() => _drawMode = false),
                          ),
                          const SizedBox(width: 10),
                          ..._quoteColors.map((c) {
                            final active = _selectedColor == c.value;
                            return Padding(
                              padding: const EdgeInsets.only(right: 6),
                              child: InkWell(
                                borderRadius: BorderRadius.circular(16),
                                onTap: () =>
                                    setState(() => _selectedColor = c.value),
                                child: Container(
                                  width: 26,
                                  height: 26,
                                  decoration: BoxDecoration(
                                    color: Color(c.value),
                                    shape: BoxShape.circle,
                                    border: Border.all(
                                      color: active
                                          ? Colors.white
                                          : Colors.black54,
                                      width: active ? 2.5 : 1,
                                    ),
                                  ),
                                ),
                              ),
                            );
                          }),
                        ],
                      ],
                    ),
                  ),
                ),

              // Main photo canvas
              Expanded(
                child: !hasFile
                    ? Center(
                        child: Container(
                          margin: const EdgeInsets.all(24),
                          padding: const EdgeInsets.all(22),
                          decoration: BoxDecoration(
                            color: const Color(0xFF1E293B),
                            borderRadius: BorderRadius.circular(16),
                            border: Border.all(color: Colors.white24),
                          ),
                          child: Column(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Icon(
                                isDoor
                                    ? Icons.door_front_door_outlined
                                    : Icons.window_outlined,
                                size: 48,
                                color: Colors.white70,
                              ),
                              const SizedBox(height: 12),
                              Text(
                                'Fotografa ${isDoor ? "la porta" : "la finestra"} ${widget.opening.label} nella sua interezza',
                                textAlign: TextAlign.center,
                                style: const TextStyle(
                                  color: Colors.white,
                                  fontSize: 15,
                                  fontWeight: FontWeight.w800,
                                ),
                              ),
                              const SizedBox(height: 6),
                              const Text(
                                'Potrai tracciare quote ad alta visibilità direttamente sopra l\'immagine e aggiungere note.',
                                textAlign: TextAlign.center,
                                style: TextStyle(
                                  color: Colors.white70,
                                  fontSize: 12.5,
                                ),
                              ),
                              if (!widget.isClosed) ...[
                                const SizedBox(height: 16),
                                Wrap(
                                  spacing: 10,
                                  runSpacing: 8,
                                  alignment: WrapAlignment.center,
                                  children: [
                                    FilledButton.icon(
                                      style: FilledButton.styleFrom(
                                        backgroundColor: const Color(0xFFE30613),
                                      ),
                                      onPressed: () =>
                                          _pickPhoto(ImageSource.camera),
                                      icon: const Icon(Icons.camera_alt_outlined),
                                      label: const Text('Scatta foto intera'),
                                    ),
                                    OutlinedButton.icon(
                                      style: OutlinedButton.styleFrom(
                                        foregroundColor: Colors.white,
                                        side: const BorderSide(
                                            color: Colors.white38),
                                      ),
                                      onPressed: () =>
                                          _pickPhoto(ImageSource.gallery),
                                      icon:
                                          const Icon(Icons.photo_library_outlined),
                                      label: const Text('Scegli da galleria'),
                                    ),
                                  ],
                                ),
                              ],
                            ],
                          ),
                        ),
                      )
                    : LayoutBuilder(
                        builder: (ctx, constraints) {
                          final size = Size(
                            constraints.maxWidth,
                            constraints.maxHeight,
                          );
                          final imgRect = _containedImageRect(size);

                          return GestureDetector(
                            behavior: HitTestBehavior.opaque,
                            onTapUp: (d) {
                              final hit = _hitTestQuoteMid(
                                d.localPosition,
                                imgRect,
                              );
                              if (hit != null) {
                                setState(() => _selectedQuoteId = hit.id);
                                if (!widget.isClosed) {
                                  _openQuoteDialog(
                                    startPct:
                                        Offset(hit.startXPct, hit.startYPct),
                                    endPct: Offset(hit.endXPct, hit.endYPct),
                                    existing: hit,
                                  );
                                }
                              }
                            },
                            onPanStart: widget.isClosed
                                ? null
                                : (d) {
                                    final ep = _hitTestEndpoint(
                                        d.localPosition, imgRect);
                                    if (ep != null) {
                                      setState(() {
                                        _draggingEndpoint = ep;
                                        _selectedQuoteId = ep.id;
                                      });
                                      return;
                                    }
                                    if (_drawMode &&
                                        imgRect.contains(d.localPosition)) {
                                      final pct = _localToPct(
                                          d.localPosition, imgRect);
                                      setState(() {
                                        _pendingStartPct = pct;
                                        _pendingEndPct = pct;
                                      });
                                    }
                                  },
                            onPanUpdate: widget.isClosed
                                ? null
                                : (d) {
                                    final pct = _localToPct(
                                        d.localPosition, imgRect);
                                    if (_draggingEndpoint != null) {
                                      final drag = _draggingEndpoint!;
                                      setState(() {
                                        _quotes = _quotes.map((q) {
                                          if (q.id != drag.id) return q;
                                          return drag.isStart
                                              ? q.copyWith(
                                                  startXPct: pct.dx,
                                                  startYPct: pct.dy,
                                                )
                                              : q.copyWith(
                                                  endXPct: pct.dx,
                                                  endYPct: pct.dy,
                                                );
                                        }).toList();
                                      });
                                      return;
                                    }
                                    if (_pendingStartPct != null) {
                                      setState(() => _pendingEndPct = pct);
                                    }
                                  },
                            onPanEnd: widget.isClosed
                                ? null
                                : (_) {
                                    if (_draggingEndpoint != null) {
                                      setState(() => _draggingEndpoint = null);
                                      return;
                                    }
                                    if (_pendingStartPct != null &&
                                        _pendingEndPct != null) {
                                      final s = _pendingStartPct!;
                                      final e = _pendingEndPct!;
                                      final distPx = (_pctToLocal(
                                                  s.dx, s.dy, imgRect) -
                                              _pctToLocal(e.dx, e.dy, imgRect))
                                          .distance;
                                      setState(() {
                                        _pendingStartPct = null;
                                        _pendingEndPct = null;
                                      });
                                      if (distPx >= 24.0) {
                                        _openQuoteDialog(
                                            startPct: s, endPct: e);
                                      }
                                    }
                                  },
                            child: Stack(
                              fit: StackFit.expand,
                              children: [
                                Image.file(
                                  File(_photoPath!),
                                  fit: BoxFit.contain,
                                ),
                                CustomPaint(
                                  painter: _OpeningPhotoQuotesPainter(
                                    imgRect: imgRect,
                                    quotes: _quotes,
                                    selectedQuoteId: _selectedQuoteId,
                                    pendingStartPct: _pendingStartPct,
                                    pendingEndPct: _pendingEndPct,
                                    pendingColorValue: _selectedColor,
                                  ),
                                ),
                                Positioned(
                                  left: 10,
                                  top: 10,
                                  child: Container(
                                    padding: const EdgeInsets.symmetric(
                                        horizontal: 10, vertical: 5),
                                    decoration: BoxDecoration(
                                      color: Colors.black.withAlpha(185),
                                      borderRadius: BorderRadius.circular(8),
                                    ),
                                    child: Text(
                                      widget.isClosed
                                          ? 'Sola lettura · Tocca una quota per i dettagli'
                                          : (_drawMode
                                              ? 'Trascina sulla foto da A a B per tracciare una quota · Tocca un\'etichetta per modificarla'
                                              : 'Trascina gli estremi di una quota o tocca l\'etichetta per modificarla'),
                                      style: const TextStyle(
                                          color: Colors.white, fontSize: 11),
                                    ),
                                  ),
                                ),
                              ],
                            ),
                          );
                        },
                      ),
              ),

              // Bottom notes & quotes list bar
              Container(
                color: const Color(0xFF1E293B),
                padding: const EdgeInsets.fromLTRB(12, 8, 12, 12),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    if (_quotes.isNotEmpty) ...[
                      SizedBox(
                        height: 34,
                        child: ListView.separated(
                          scrollDirection: Axis.horizontal,
                          itemCount: _quotes.length,
                          separatorBuilder: (_, __) => const SizedBox(width: 6),
                          itemBuilder: (_, idx) {
                            final q = _quotes[idx];
                            final col = Color(q.colorValue);
                            return ActionChip(
                              backgroundColor: Colors.black45,
                              side: BorderSide(color: col),
                              avatar: CircleAvatar(
                                backgroundColor: col,
                                radius: 6,
                              ),
                              label: Text(
                                q.measureLabel.isNotEmpty
                                    ? (q.note.isNotEmpty
                                        ? '${q.measureLabel} (${q.note})'
                                        : q.measureLabel)
                                    : (q.note.isNotEmpty ? q.note : 'Quota ${idx + 1}'),
                                style: const TextStyle(
                                    color: Colors.white, fontSize: 11.5),
                              ),
                              onPressed: widget.isClosed
                                  ? null
                                  : () => _openQuoteDialog(
                                        startPct:
                                            Offset(q.startXPct, q.startYPct),
                                        endPct: Offset(q.endXPct, q.endYPct),
                                        existing: q,
                                      ),
                            );
                          },
                        ),
                      ),
                      const SizedBox(height: 8),
                    ],
                    TextField(
                      controller: _notesCtrl,
                      readOnly: widget.isClosed,
                      style:
                          const TextStyle(color: Colors.white, fontSize: 13),
                      decoration: InputDecoration(
                        labelText: 'Note foto / particolare serramento',
                        labelStyle: const TextStyle(color: Colors.white70),
                        hintText:
                            'es. Telaio in legno con cassonetto superiore...',
                        hintStyle: const TextStyle(color: Colors.white38),
                        filled: true,
                        fillColor: const Color(0xFF0F172A),
                        isDense: true,
                        border: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(10),
                        ),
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

class _OpeningPhotoQuotesPainter extends CustomPainter {
  final Rect imgRect;
  final List<OpeningPhotoQuote> quotes;
  final String? selectedQuoteId;
  final Offset? pendingStartPct;
  final Offset? pendingEndPct;
  final int pendingColorValue;

  _OpeningPhotoQuotesPainter({
    required this.imgRect,
    required this.quotes,
    required this.selectedQuoteId,
    required this.pendingStartPct,
    required this.pendingEndPct,
    required this.pendingColorValue,
  });

  @override
  void paint(Canvas canvas, Size size) {
    canvas.save();
    canvas.translate(imgRect.left, imgRect.top);
    drawOpeningPhotoQuotesOverlay(
      canvas,
      imgRect.size,
      quotes,
      selectedId: selectedQuoteId,
      scaleFactor: 1.0,
    );
    if (pendingStartPct != null && pendingEndPct != null) {
      drawOpeningPhotoQuotesOverlay(
        canvas,
        imgRect.size,
        [
          OpeningPhotoQuote(
            id: '_pending',
            startXPct: pendingStartPct!.dx,
            startYPct: pendingStartPct!.dy,
            endXPct: pendingEndPct!.dx,
            endYPct: pendingEndPct!.dy,
            measureLabel: 'Nuova quota...',
            colorValue: pendingColorValue,
          ),
        ],
        scaleFactor: 1.0,
      );
    }
    canvas.restore();
  }

  @override
  bool shouldRepaint(covariant _OpeningPhotoQuotesPainter old) =>
      old.imgRect != imgRect ||
      old.quotes != quotes ||
      old.selectedQuoteId != selectedQuoteId ||
      old.pendingStartPct != pendingStartPct ||
      old.pendingEndPct != pendingEndPct ||
      old.pendingColorValue != pendingColorValue;
}
