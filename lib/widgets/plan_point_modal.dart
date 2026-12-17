import 'dart:io';
import 'dart:ui' as ui;
import 'package:flutter/material.dart';
import '../models/survey_models.dart';
import '../services/crosshair_renderer.dart';
import '../services/plan_resolver.dart';

class PlanPointEditResult {
  final CrosshairParams? toParams;
  final CrosshairParams? fromParams;
  final bool removed;

  const PlanPointEditResult({
    this.toParams,
    this.fromParams,
    this.removed = false,
  });
}

Future<PlanPointEditResult?> showPlanPointModal(
  BuildContext context, {
  required String planImgPath,
  required int planIndex,
  CrosshairParams? initialToParams,
  CrosshairParams? initialFromParams,
  required String fromLabelText,
  required String labelText,
  required String measureText,
  required List<PlanExistingMarker> existingMarkers,
}) {
  return showDialog<PlanPointEditResult>(
    context: context,
    barrierColor: Colors.black,
    useSafeArea: false,
    builder: (_) => PlanPointModal(
      planImgPath: planImgPath,
      planIndex: planIndex,
      initialToParams: initialToParams,
      initialFromParams: initialFromParams,
      fromLabelText: fromLabelText,
      labelText: labelText,
      measureText: measureText,
      existingMarkers: existingMarkers,
    ),
  );
}

enum _ActivePinMode { da, a }

class PlanPointModal extends StatefulWidget {
  final String planImgPath;
  final int planIndex;
  final CrosshairParams? initialToParams;
  final CrosshairParams? initialFromParams;
  final String fromLabelText;
  final String labelText;
  final String measureText;
  final List<PlanExistingMarker> existingMarkers;

  const PlanPointModal({
    super.key,
    required this.planImgPath,
    required this.planIndex,
    this.initialToParams,
    this.initialFromParams,
    required this.fromLabelText,
    required this.labelText,
    required this.measureText,
    required this.existingMarkers,
  });

  @override
  State<PlanPointModal> createState() => _PlanPointModalState();
}

class _PlanPointModalState extends State<PlanPointModal> {
  _ActivePinMode _activePin = _ActivePinMode.a;
  CrosshairParams? _toParams;
  CrosshairParams? _fromParams;
  ui.Image? _reticleImg;
  double _aspectRatio = 4 / 3;

  @override
  void initState() {
    super.initState();
    _toParams = widget.initialToParams ?? defaultPlanCrosshairParams;
    _fromParams = _findInitialFromParams();
    _loadAssets();
  }

  CrosshairParams? _findInitialFromParams() {
    if (widget.initialFromParams != null) return widget.initialFromParams;
    final key = widget.fromLabelText.trim().toLowerCase();
    if (key.isEmpty) return null;
    for (final m in widget.existingMarkers) {
      if (m.label.trim().toLowerCase() == key ||
          m.code.trim().toLowerCase() == key ||
          m.pointNames.any((n) => n.trim().toLowerCase() == key)) {
        return m.params;
      }
    }
    return null;
  }

  Future<void> _loadAssets() async {
    final reticle = await loadTransparentReticleImage();
    final raw = await decodeFileUiImage(widget.planImgPath);
    if (!mounted) return;
    setState(() {
      _reticleImg = reticle;
      if (raw != null && raw.height > 0) {
        _aspectRatio = raw.width / raw.height;
      }
    });
  }

  CrosshairParams get _activeEditorParams {
    final cur = _activePin == _ActivePinMode.da ? _fromParams : _toParams;
    return cur ?? defaultPlanCrosshairParams;
  }

  void _updateActivePinParams(
    CrosshairParams Function(CrosshairParams prev) updater,
  ) {
    setState(() {
      if (_activePin == _ActivePinMode.da) {
        _fromParams = updater(_fromParams ?? defaultPlanCrosshairParams);
      } else {
        _toParams = updater(_toParams ?? defaultPlanCrosshairParams);
      }
    });
  }

  void _updateFromLocalPos(Offset pos, Size size) {
    if (size.width <= 0 || size.height <= 0) return;
    final xPct = ((pos.dx / size.width) * 100.0).clamp(3.0, 97.0).toDouble();
    final yPct = ((pos.dy / size.height) * 100.0).clamp(3.0, 97.0).toDouble();
    _updateActivePinParams((p) => p.copyWith(xPct: xPct, yPct: yPct));
  }

  @override
  Widget build(BuildContext context) {
    final fromLabel = widget.fromLabelText.trim().isNotEmpty
        ? widget.fromLabelText.trim()
        : 'DA';
    final toLabel =
        widget.labelText.trim().isNotEmpty ? widget.labelText.trim() : 'Punto';
    final measureLabel = formatMeasureQuotaLabel(widget.measureText);
    final activeParams = _activeEditorParams;
    final hasAnyCurrentPin =
        (_activePin == _ActivePinMode.da ? _fromParams : _toParams) != null ||
            widget.initialToParams != null;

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
            tooltip: 'Chiudi editor planimetria',
          ),
          title: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'Posiziona su Planimetria ${widget.planIndex}',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style:
                    const TextStyle(fontSize: 15, fontWeight: FontWeight.w700),
              ),
              Text(
                '$fromLabel → $toLabel${measureLabel.isNotEmpty ? " ($measureLabel)" : ""}',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style:
                    const TextStyle(fontSize: 11.5, color: Color(0xFFD6D3D1)),
              ),
            ],
          ),
          actions: [
            if (hasAnyCurrentPin)
              Padding(
                padding: const EdgeInsets.only(right: 8),
                child: OutlinedButton.icon(
                  style: OutlinedButton.styleFrom(
                    foregroundColor: const Color(0xFFFCA5A5),
                    side: BorderSide(
                      color: const Color(0xFFF87171).withAlpha(130),
                    ),
                    padding: const EdgeInsets.symmetric(horizontal: 10),
                  ),
                  onPressed: () {
                    if (_activePin == _ActivePinMode.da &&
                        _fromParams != null) {
                      setState(() => _fromParams = null);
                    } else if (_fromParams != null && _toParams != null) {
                      setState(() => _toParams = null);
                    } else {
                      Navigator.of(context).pop(
                        const PlanPointEditResult(removed: true),
                      );
                    }
                  },
                  icon: const Icon(Icons.delete_outline, size: 16),
                  label: Text(
                    _activePin == _ActivePinMode.da ? 'Rimuovi DA' : 'Rimuovi',
                    style: const TextStyle(
                        fontSize: 12, fontWeight: FontWeight.w700),
                  ),
                ),
              ),
          ],
        ),
        body: SafeArea(
          top: false,
          child: Column(
            children: [
              const Padding(
                padding: EdgeInsets.fromLTRB(16, 0, 16, 8),
                child: Text(
                  'Seleziona Pin DA (riga 2) o Pin A (riga 3), poi tocca o trascina sulla planimetria',
                  textAlign: TextAlign.center,
                  style: TextStyle(color: Color(0xFFD6D3D1), fontSize: 11.5),
                ),
              ),
              Expanded(
                child: Center(
                  child: Padding(
                    padding: const EdgeInsets.all(12),
                    child: AspectRatio(
                      aspectRatio: _aspectRatio.clamp(0.4, 2.5),
                      child: LayoutBuilder(
                        builder: (context, constraints) {
                          final size = Size(
                            constraints.maxWidth,
                            constraints.maxHeight,
                          );
                          return Container(
                            decoration: BoxDecoration(
                              color: const Color(0xFF1C1917),
                              borderRadius: BorderRadius.circular(14),
                              border: Border.all(
                                color: const Color(0xFFDC2626),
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
                                    File(widget.planImgPath),
                                    fit: BoxFit.contain,
                                  ),
                                  CustomPaint(
                                    painter: _PlanPinOverlayPainter(
                                      existingMarkers: widget.existingMarkers,
                                      fromParams: _fromParams,
                                      toParams: _toParams,
                                      fromLabel: fromLabel,
                                      toLabel: toLabel,
                                      measureLabel: measureLabel,
                                      activePin: _activePin,
                                      reticle: _reticleImg,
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
                    // Pin selector (2. DA vs 3. A)
                    Container(
                      padding: const EdgeInsets.all(4),
                      decoration: BoxDecoration(
                        color: const Color(0xFF292420),
                        borderRadius: BorderRadius.circular(12),
                        border: Border.all(color: const Color(0xFF44403C)),
                      ),
                      child: Row(
                        children: [
                          Expanded(
                            child: _PinSelectorTab(
                              active: _activePin == _ActivePinMode.da,
                              hasPin: _fromParams != null,
                              dotColor: const Color(0xFF3B82F6),
                              activeBg: const Color(0xFF1E3A8A).withAlpha(120),
                              activeBorder: const Color(0xFF60A5FA),
                              label: '2. DA: $fromLabel',
                              onTap: () => setState(
                                  () => _activePin = _ActivePinMode.da),
                            ),
                          ),
                          const SizedBox(width: 6),
                          Expanded(
                            child: _PinSelectorTab(
                              active: _activePin == _ActivePinMode.a,
                              hasPin: _toParams != null,
                              dotColor: const Color(0xFFEF4444),
                              activeBg: const Color(0xFF7F1D1D).withAlpha(120),
                              activeBorder: const Color(0xFFF87171),
                              label: '3. A: $toLabel',
                              onTap: () =>
                                  setState(() => _activePin = _ActivePinMode.a),
                            ),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 8),
                    Row(
                      children: [
                        Expanded(
                          child: _PlanSliderRow(
                            label:
                                'Posizione X (${_activePin == _ActivePinMode.da ? "DA" : "A"})',
                            valueText: '${activeParams.xPct.toStringAsFixed(1)}%',
                            value: activeParams.xPct.clamp(3.0, 97.0),
                            min: 3.0,
                            max: 97.0,
                            onChanged: (xPct) => _updateActivePinParams(
                              (p) => p.copyWith(xPct: xPct),
                            ),
                          ),
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          child: _PlanSliderRow(
                            label:
                                'Posizione Y (${_activePin == _ActivePinMode.da ? "DA" : "A"})',
                            valueText: '${activeParams.yPct.toStringAsFixed(1)}%',
                            value: activeParams.yPct.clamp(3.0, 97.0),
                            min: 3.0,
                            max: 97.0,
                            onChanged: (yPct) => _updateActivePinParams(
                              (p) => p.copyWith(yPct: yPct),
                            ),
                          ),
                        ),
                      ],
                    ),
                    _PlanSliderRow(
                      label:
                          'Dimensione reticolo (${_activePin == _ActivePinMode.da ? "DA" : "A"})',
                      valueText: '${activeParams.scale.toStringAsFixed(2)}x',
                      value: activeParams.scale.clamp(0.3, 2.0),
                      min: 0.3,
                      max: 2.0,
                      onChanged: (scale) => _updateActivePinParams(
                        (p) => p.copyWith(scale: scale),
                      ),
                    ),
                    const SizedBox(height: 8),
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
                          onPressed: () => _updateActivePinParams(
                            (_) => defaultPlanCrosshairParams,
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
                            onPressed: (_toParams == null && _fromParams == null)
                                ? null
                                : () => Navigator.of(context).pop(
                                      PlanPointEditResult(
                                        toParams: _toParams,
                                        fromParams: _fromParams,
                                      ),
                                    ),
                            icon: const Icon(Icons.check, size: 18),
                            label: Text(
                              'Conferma su Planimetria ${widget.planIndex}',
                              style:
                                  const TextStyle(fontWeight: FontWeight.w800),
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

class _PinSelectorTab extends StatelessWidget {
  final bool active;
  final bool hasPin;
  final Color dotColor;
  final Color activeBg;
  final Color activeBorder;
  final String label;
  final VoidCallback onTap;

  const _PinSelectorTab({
    required this.active,
    required this.hasPin,
    required this.dotColor,
    required this.activeBg,
    required this.activeBorder,
    required this.label,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(8),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 9),
        decoration: BoxDecoration(
          color: active ? activeBg : Colors.transparent,
          borderRadius: BorderRadius.circular(8),
          border: Border.all(
            color: active ? activeBorder.withAlpha(205) : Colors.transparent,
          ),
        ),
        child: Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Container(
              width: 10,
              height: 10,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                color: hasPin ? dotColor : Colors.transparent,
                border: hasPin
                    ? null
                    : Border.all(color: const Color(0xFF9CA3AF)),
              ),
            ),
            const SizedBox(width: 6),
            Flexible(
              child: Text(
                label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: 12,
                  color: active ? Colors.white : const Color(0xFFD6D3D1),
                  fontWeight: active ? FontWeight.w700 : FontWeight.w500,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _PlanPinOverlayPainter extends CustomPainter {
  final List<PlanExistingMarker> existingMarkers;
  final CrosshairParams? fromParams;
  final CrosshairParams? toParams;
  final String fromLabel;
  final String toLabel;
  final String measureLabel;
  final _ActivePinMode activePin;
  final ui.Image? reticle;

  const _PlanPinOverlayPainter({
    required this.existingMarkers,
    required this.fromParams,
    required this.toParams,
    required this.fromLabel,
    required this.toLabel,
    required this.measureLabel,
    required this.activePin,
    required this.reticle,
  });

  @override
  void paint(Canvas canvas, Size size) {
    for (final marker in existingMarkers) {
      drawPlanMarkerOverlay(
        canvas,
        size,
        marker.params,
        marker.label.isNotEmpty ? marker.label : marker.code,
        isSecondary: true,
        reticle: reticle,
      );
    }

    if (fromParams != null && toParams != null) {
      drawPlanQuotaSegmentOverlay(
        canvas,
        size,
        fromParams: fromParams!,
        toParams: toParams!,
        measureLabel: measureLabel,
      );
    }

    if (fromParams != null) {
      drawPlanMarkerOverlay(
        canvas,
        size,
        fromParams!,
        fromLabel,
        variant: 'DA',
        isSecondary: activePin != _ActivePinMode.da,
        reticle: reticle,
      );
    }

    if (toParams != null) {
      drawPlanMarkerOverlay(
        canvas,
        size,
        toParams!,
        toLabel,
        variant: 'A',
        isSecondary: activePin != _ActivePinMode.a,
        reticle: reticle,
      );
    }
  }

  @override
  bool shouldRepaint(covariant _PlanPinOverlayPainter oldDelegate) => true;
}

class _PlanSliderRow extends StatelessWidget {
  final String label;
  final String valueText;
  final double value;
  final double min;
  final double max;
  final ValueChanged<double> onChanged;

  const _PlanSliderRow({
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
            Flexible(
              child: Text(
                label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(
                  color: Color(0xFFD6D3D1),
                  fontSize: 11,
                  fontWeight: FontWeight.w700,
                ),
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
