import 'dart:io';
import 'dart:ui' as ui;
import 'package:flutter/material.dart';
import '../models/survey_models.dart';
import '../services/crosshair_renderer.dart';
import 'package:flutter/foundation.dart';

class CrosshairEditResult {
  final CrosshairParams params;
  final String? burnedImgPath;

  const CrosshairEditResult({
    required this.params,
    required this.burnedImgPath,
  });
}

Future<CrosshairEditResult?> showCrosshairEditorModal(
  BuildContext context, {
  required String rawImgPath,
  required CrosshairParams initialParams,
  required bool isDa,
  String? toPointLabel,
  String? pointLabel,
  String? measureLabel,
}) {
  return showDialog<CrosshairEditResult>(
    context: context,
    barrierColor: Colors.black,
    useSafeArea: false,
    builder: (_) => CrosshairEditorModal(
      rawImgPath: rawImgPath,
      initialParams: initialParams,
      isDa: isDa,
      toPointLabel: toPointLabel,
      pointLabel: pointLabel,
      measureLabel: measureLabel,
    ),
  );
}

class CrosshairEditorModal extends StatefulWidget {
  final String rawImgPath;
  final CrosshairParams initialParams;
  final bool isDa;
  final String? toPointLabel;
  final String? pointLabel;
  final String? measureLabel;

  const CrosshairEditorModal({
    super.key,
    required this.rawImgPath,
    required this.initialParams,
    required this.isDa,
    this.toPointLabel,
    this.pointLabel,
    this.measureLabel,
  });

  @override
  State<CrosshairEditorModal> createState() => _CrosshairEditorModalState();
}

class _CrosshairEditorModalState extends State<CrosshairEditorModal> {
  late CrosshairParams _params;
  ui.Image? _reticleImg;
  double _aspectRatio = 4 / 3;
  bool _isSaving = false;
  bool _showBadge = true;

  String get _effectivePointLabel {
    final explicit = (widget.pointLabel ?? '').trim();
    if (explicit.isNotEmpty) {
      return widget.isDa ? 'DA: $explicit' : 'A: $explicit';
    }
    if (widget.isDa) return 'DA';
    final fallbackTo = (widget.toPointLabel ?? '').trim();
    return fallbackTo.isNotEmpty ? 'A: $fallbackTo' : 'A';
  }

  String get _effectiveMeasureLabel => (widget.measureLabel ?? '').trim();

  @override
  void initState() {
    super.initState();
    _params = widget.initialParams;
    _loadAssets();
  }

  Future<void> _loadAssets() async {
    final reticle = await loadTransparentReticleImage();
    final raw = await decodeFileUiImage(widget.rawImgPath);
    if (!mounted) return;
    setState(() {
      _reticleImg = reticle;
      if (raw != null && raw.height > 0) {
        _aspectRatio = raw.width / raw.height;
      }
    });
  }

  void _updateFromLocalPos(Offset pos, Size size) {
    if (size.width <= 0 || size.height <= 0) return;
    final xPct = ((pos.dx / size.width) * 100.0).clamp(2.0, 98.0).toDouble();
    final yPct = ((pos.dy / size.height) * 100.0).clamp(2.0, 98.0).toDouble();
    setState(() {
      _params = _params.copyWith(xPct: xPct, yPct: yPct);
    });
  }

  Future<void> _confirmAndBurn() async {
    if (_isSaving) return;
    setState(() => _isSaving = true);
    try {
      final burned = kIsWeb
          ? null
          : await saveBurnedCrosshairFile(
              widget.rawImgPath,
              _params,
              widget.isDa ? 'ref_da' : 'ref_a',
              toPointLabel: _effectivePointLabel,
              measureLabel: _effectiveMeasureLabel,
              isDa: widget.isDa,
              showBadge: _showBadge,
            );
      if (!mounted) return;
      Navigator.of(context).pop(
        CrosshairEditResult(
          params: _params,
          burnedImgPath: burned ?? widget.rawImgPath,
        ),
      );
    } finally {
      if (mounted) setState(() => _isSaving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final headerPoint = widget.isDa
        ? ((widget.pointLabel ?? '').trim().isNotEmpty
            ? widget.pointLabel!.trim()
            : 'DAL PUNTO')
        : (((widget.pointLabel ?? widget.toPointLabel ?? '').trim().isNotEmpty)
            ? (widget.pointLabel ?? widget.toPointLabel)!.trim()
            : 'AL PUNTO');
    final titleText = widget.isDa
        ? '5. Pin prospetto - $headerPoint'
        : '6. Pin prospetto - $headerPoint';
    final angleSign = _params.angleDeg >= 0 ? '+' : '';

    return Dialog.fullscreen(
      backgroundColor: Colors.black,
      child: Scaffold(
        backgroundColor: Colors.black,
        appBar: AppBar(
          backgroundColor: Colors.black,
          foregroundColor: Colors.white,
          surfaceTintColor: Colors.transparent,
          leading: IconButton(
            icon: const Icon(Icons.arrow_back),
            onPressed: () => Navigator.of(context).pop(),
            tooltip: 'Annulla calibrazione',
          ),
          title: Text(
            titleText,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w700),
          ),
          actions: [
            Padding(
              padding: const EdgeInsets.only(right: 8),
              child: FilterChip(
                selected: _showBadge,
                onSelected: (v) => setState(() => _showBadge = v),
                visualDensity: VisualDensity.compact,
                backgroundColor: const Color(0xFF292524),
                selectedColor: const Color(0xFF6E8B6B),
                checkmarkColor: Colors.white,
                labelStyle: const TextStyle(
                  color: Colors.white,
                  fontSize: 11,
                  fontWeight: FontWeight.w700,
                ),
                label: const Text('Quota'),
              ),
            ),
          ],
        ),
        body: SafeArea(
          top: false,
          child: Column(
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 0, 16, 6),
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    const Flexible(
                      child: Text(
                        'Tocca o trascina il pin per collimare il punto sul prospetto',
                        textAlign: TextAlign.center,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(color: Color(0xFFD6D3D1), fontSize: 12),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Container(
                      padding: const EdgeInsets.symmetric(
                          horizontal: 7, vertical: 2),
                      decoration: BoxDecoration(
                        color: const Color(0xFF292524),
                        borderRadius: BorderRadius.circular(6),
                      ),
                      child: Text(
                        '${_params.xPct.toStringAsFixed(1)}% · ${_params.yPct.toStringAsFixed(1)}%',
                        style: const TextStyle(
                          fontFamily: 'monospace',
                          fontSize: 10.5,
                          fontWeight: FontWeight.w700,
                          color: Color(0xFFACB9A6),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
              Expanded(
                child: Center(
                  child: Padding(
                    padding: const EdgeInsets.all(10),
                    child: AspectRatio(
                      aspectRatio: _aspectRatio,
                      child: LayoutBuilder(
                        builder: (context, constraints) {
                          final size = Size(
                            constraints.maxWidth,
                            constraints.maxHeight,
                          );
                          return Container(
                            decoration: BoxDecoration(
                              borderRadius: BorderRadius.circular(14),
                              border: Border.all(
                                color: widget.isDa
                                    ? const Color(0xFF2563EB)
                                    : const Color(0xFFDC2626),
                                width: 2,
                              ),
                            ),
                            clipBehavior: Clip.antiAlias,
                            child: GestureDetector(
                              onTapDown: (d) =>
                                  _updateFromLocalPos(d.localPosition, size),
                              onPanStart: (d) =>
                                  _updateFromLocalPos(d.localPosition, size),
                              onPanUpdate: (d) =>
                                  _updateFromLocalPos(d.localPosition, size),
                              child: Stack(
                                fit: StackFit.expand,
                                children: [
                                  Image.file(
                                    File(widget.rawImgPath),
                                    fit: BoxFit.fill,
                                  ),
                                  CustomPaint(
                                    painter: _CrosshairPainter(
                                      params: _params,
                                      reticle: _reticleImg,
                                      pointLabel: _effectivePointLabel,
                                      measureLabel: _effectiveMeasureLabel,
                                      isDa: widget.isDa,
                                      showBadge: _showBadge,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          );
                        },
                      ),
                    ),
                  ),
                ),
              ),
              Container(
                decoration: const BoxDecoration(
                  color: Color(0xFF1C1917),
                  borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
                ),
                padding: const EdgeInsets.fromLTRB(16, 12, 16, 14),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    _SliderRow(
                      label: 'Posizione X',
                      valueText: '${_params.xPct.toStringAsFixed(1)}%',
                      value: _params.xPct.clamp(2.0, 98.0),
                      min: 2.0,
                      max: 98.0,
                      onChanged: (v) =>
                          setState(() => _params = _params.copyWith(xPct: v)),
                    ),
                    _SliderRow(
                      label: 'Posizione Y',
                      valueText: '${_params.yPct.toStringAsFixed(1)}%',
                      value: _params.yPct.clamp(2.0, 98.0),
                      min: 2.0,
                      max: 98.0,
                      onChanged: (v) =>
                          setState(() => _params = _params.copyWith(yPct: v)),
                    ),
                    Row(
                      children: [
                        Expanded(
                          child: _SliderRow(
                            label: 'Scala',
                            valueText: '${_params.scale.toStringAsFixed(1)}x',
                            value: _params.scale.clamp(0.4, 2.2),
                            min: 0.4,
                            max: 2.2,
                            onChanged: (v) => setState(
                                () => _params = _params.copyWith(scale: v)),
                          ),
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          child: _SliderRow(
                            label: 'Angolo',
                            valueText:
                                '$angleSign${_params.angleDeg.toStringAsFixed(1)}°',
                            value: _params.angleDeg.clamp(-45.0, 45.0),
                            min: -45.0,
                            max: 45.0,
                            onChanged: (v) => setState(
                                () => _params = _params.copyWith(angleDeg: v)),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 10),
                    Row(
                      children: [
                        OutlinedButton.icon(
                          style: OutlinedButton.styleFrom(
                            foregroundColor: Colors.white,
                            side: BorderSide(
                              color: const Color(0xFFA8A29E).withAlpha(140),
                            ),
                            minimumSize: const Size(0, 48),
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(12),
                            ),
                          ),
                          onPressed: () => setState(
                            () => _params = defaultCrosshairParams,
                          ),
                          icon: const Icon(Icons.gps_fixed, size: 17),
                          label: const Text(
                            'Centra',
                            style: TextStyle(fontWeight: FontWeight.w700),
                          ),
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: FilledButton.icon(
                            style: FilledButton.styleFrom(
                              backgroundColor: const Color(0xFF6E8B6B),
                              foregroundColor: Colors.white,
                              minimumSize: const Size.fromHeight(48),
                              shape: RoundedRectangleBorder(
                                borderRadius: BorderRadius.circular(12),
                              ),
                            ),
                            onPressed: _isSaving ? null : _confirmAndBurn,
                            icon: _isSaving
                                ? const SizedBox(
                                    width: 16,
                                    height: 16,
                                    child: CircularProgressIndicator(
                                      strokeWidth: 2,
                                      color: Colors.white,
                                    ),
                                  )
                                : const Icon(Icons.check, size: 18),
                            label: const Text(
                              'Conferma e Salva Foto',
                              style: TextStyle(fontWeight: FontWeight.w800),
                            ),
                          ),
                        ),
                      ],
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

class _CrosshairPainter extends CustomPainter {
  final CrosshairParams params;
  final ui.Image? reticle;
  final String pointLabel;
  final String measureLabel;
  final bool isDa;
  final bool showBadge;

  const _CrosshairPainter({
    required this.params,
    required this.reticle,
    required this.pointLabel,
    required this.measureLabel,
    required this.isDa,
    required this.showBadge,
  });

  @override
  void paint(Canvas canvas, Size size) {
    drawCrosshairOverlay(
      canvas,
      size,
      params,
      reticle,
      pointLabel: pointLabel,
      measureLabel: measureLabel,
      isDa: isDa,
      showBadge: showBadge,
    );
  }

  @override
  bool shouldRepaint(covariant _CrosshairPainter oldDelegate) =>
      oldDelegate.params != params ||
      oldDelegate.reticle != reticle ||
      oldDelegate.pointLabel != pointLabel ||
      oldDelegate.measureLabel != measureLabel ||
      oldDelegate.isDa != isDa ||
      oldDelegate.showBadge != showBadge;
}

class _SliderRow extends StatelessWidget {
  final String label;
  final String valueText;
  final double value;
  final double min;
  final double max;
  final ValueChanged<double> onChanged;

  const _SliderRow({
    required this.label,
    required this.valueText,
    required this.value,
    required this.min,
    required this.max,
    required this.onChanged,
  });

  @override
  Widget build(BuildContext context) {
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            Text(
              label,
              style: const TextStyle(
                color: Color(0xFFD6D3D1),
                fontSize: 11,
                fontWeight: FontWeight.w700,
              ),
            ),
            Text(
              valueText,
              style: const TextStyle(
                color: Color(0xFFFB923C),
                fontFamily: 'monospace',
                fontSize: 11,
                fontWeight: FontWeight.w700,
              ),
            ),
          ],
        ),
        SliderTheme(
          data: SliderTheme.of(context).copyWith(
            activeTrackColor: const Color(0xFFEA580C),
            thumbColor: const Color(0xFFFB923C),
            inactiveTrackColor: const Color(0xFF44403C),
            trackHeight: 4,
            thumbShape: const RoundSliderThumbShape(enabledThumbRadius: 7),
            overlayShape: const RoundSliderOverlayShape(overlayRadius: 14),
          ),
          child: Slider(
            value: value,
            min: min,
            max: max,
            onChanged: onChanged,
          ),
        ),
      ],
    );
  }
}
