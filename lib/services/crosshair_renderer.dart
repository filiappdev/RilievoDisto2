import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart' show rootBundle;
import 'package:path_provider/path_provider.dart';
import '../models/survey_models.dart';

ui.Image? _cachedTransparentReticle;
Future<ui.Image?>? _reticleLoadFuture;

Future<ui.Image?> loadTransparentReticleImage() async {
  if (_cachedTransparentReticle != null) return _cachedTransparentReticle;
  if (_reticleLoadFuture != null) return _reticleLoadFuture;
  _reticleLoadFuture = () async {
    try {
      final data = await rootBundle.load('assets/crosshair_reticle.png');
      final codec = await ui.instantiateImageCodec(data.buffer.asUint8List());
      final frame = await codec.getNextFrame();
      codec.dispose();
      final srcImg = frame.image;
      final byteData =
          await srcImg.toByteData(format: ui.ImageByteFormat.rawRgba);
      if (byteData == null) {
        _cachedTransparentReticle = srcImg;
        return srcImg;
      }

      final bytes = Uint8List.fromList(byteData.buffer.asUint8List());
      for (int i = 0; i < bytes.length; i += 4) {
        final r = bytes[i];
        final g = bytes[i + 1];
        final b = bytes[i + 2];
        final a = bytes[i + 3];
        if (a > 0 && r > 235 && g > 235 && b > 235) {
          bytes[i + 3] = 0;
        } else if (a > 0 && r > 205 && g > 205 && b > 205) {
          final brightness = (r + g + b) / 3.0;
          bytes[i + 3] = ((240 - brightness).clamp(0, 255)).round();
        }
      }

      final imm = await ui.ImmutableBuffer.fromUint8List(bytes);
      final desc = ui.ImageDescriptor.raw(
        imm,
        width: srcImg.width,
        height: srcImg.height,
        pixelFormat: ui.PixelFormat.rgba8888,
      );
      final outCodec = await desc.instantiateCodec();
      final outFrame = await outCodec.getNextFrame();
      outCodec.dispose();
      desc.dispose();
      imm.dispose();
      srcImg.dispose();
      _cachedTransparentReticle = outFrame.image;
      return _cachedTransparentReticle;
    } catch (_) {
      return null;
    }
  }();
  return _reticleLoadFuture!;
}

Future<ui.Image?> decodeFileUiImage(String filePath) async {
  try {
    final file = File(filePath);
    if (!await file.exists()) return null;
    final bytes = await file.readAsBytes();
    final codec = await ui.instantiateImageCodec(bytes);
    final frame = await codec.getNextFrame();
    return frame.image;
  } catch (_) {
    return null;
  }
}

void drawCrosshairOverlay(
  Canvas canvas,
  Size size,
  CrosshairParams params,
  ui.Image? reticle, {
  String pointLabel = '',
  String measureLabel = '',
  bool isDa = false,
  bool showBadge = false,
}) {
  final cx = (params.xPct / 100.0) * size.width;
  final cy = (params.yPct / 100.0) * size.height;
  final baseSize = math.min(size.width, size.height) * 0.24;
  final targetDiameter = math.max(36.0, baseSize * params.scale);

  canvas.save();
  canvas.translate(cx, cy);
  canvas.rotate((params.angleDeg * math.pi) / 180.0);

  if (reticle != null) {
    final srcRect = Rect.fromLTWH(
      0,
      0,
      reticle.width.toDouble(),
      reticle.height.toDouble(),
    );
    final dstRect = Rect.fromCenter(
      center: Offset.zero,
      width: targetDiameter,
      height: targetDiameter,
    );
    canvas.drawImageRect(
      reticle,
      srcRect,
      dstRect,
      Paint()..filterQuality = FilterQuality.high,
    );
  } else {
    final radius = targetDiameter * 0.42;
    final ringPaint = Paint()
      ..color = const Color(0xFFDC2626)
      ..style = PaintingStyle.stroke
      ..strokeWidth = math.max(2.0, size.width * 0.004);
    canvas.drawCircle(Offset.zero, radius, ringPaint);
    canvas.drawLine(
      Offset(-radius * 1.2, 0),
      Offset(radius * 1.2, 0),
      ringPaint,
    );
    canvas.drawLine(
      Offset(0, -radius * 1.2),
      Offset(0, radius * 1.2),
      ringPaint,
    );
  }
  canvas.restore();

  if (!showBadge) return;
  final cleanLabel = pointLabel.trim();
  final cleanMeasure = measureLabel.trim();
  final parts = <String>[
    if (cleanLabel.isNotEmpty) cleanLabel,
    if (cleanMeasure.isNotEmpty) cleanMeasure,
  ];
  if (parts.isEmpty) return;

  final badgeText = parts.join(' · ');
  final baseDim = math.min(size.width, size.height);
  final fontSize = math.max(11.0, (baseDim * 0.032).clamp(11.0, 28.0));
  final tp = TextPainter(
    text: TextSpan(
      text: badgeText,
      style: TextStyle(
        color: Colors.white,
        fontSize: fontSize,
        fontWeight: FontWeight.w800,
      ),
    ),
    textDirection: TextDirection.ltr,
  )..layout(maxWidth: math.max(80.0, size.width * 0.82));

  final padX = fontSize * 0.55;
  final padY = fontSize * 0.28;
  final pillW = tp.width + padX * 2;
  final pillH = tp.height + padY * 2;
  final pinRadius = targetDiameter * 0.52;
  final desiredTop = cy - pinRadius - pillH - 6;
  final topY = (desiredTop < 6
          ? (cy + pinRadius + 6)
              .clamp(6.0, math.max(6.0, size.height - pillH - 6))
          : desiredTop)
      .toDouble();
  final leftX = (cx - pillW / 2)
      .clamp(6.0, math.max(6.0, size.width - pillW - 6))
      .toDouble();

  final rect = RRect.fromRectAndRadius(
    Rect.fromLTWH(leftX, topY, pillW, pillH),
    Radius.circular(pillH / 2),
  );
  canvas.drawRRect(
    rect,
    Paint()
      ..color = isDa ? const Color(0xFF1D4ED8) : const Color(0xFFDC2626),
  );
  canvas.drawRRect(
    rect,
    Paint()
      ..color = Colors.white
      ..style = PaintingStyle.stroke
      ..strokeWidth = math.max(1.4, baseDim * 0.003),
  );
  tp.paint(
    canvas,
    Offset(rect.left + padX, rect.top + (pillH - tp.height) / 2),
  );
}

void drawPlanQuotaSegmentOverlay(
  Canvas canvas,
  Size size, {
  required CrosshairParams fromParams,
  required CrosshairParams toParams,
  required String measureLabel,
  bool isSecondary = false,
}) {
  final x1 = (fromParams.xPct / 100.0) * size.width;
  final y1 = (fromParams.yPct / 100.0) * size.height;
  final x2 = (toParams.xPct / 100.0) * size.width;
  final y2 = (toParams.yPct / 100.0) * size.height;
  final dx = x2 - x1;
  final dy = y2 - y1;
  final dist = math.sqrt(dx * dx + dy * dy);
  if (dist < 4) return;

  final baseDim = math.min(size.width, size.height);
  final lineWidth = math.max(2.0, baseDim * (isSecondary ? 0.0038 : 0.0055));

  canvas.save();
  if (isSecondary) {
    // Dashed line for secondary
    const dash = 8.0;
    const gap = 5.0;
    double progress = 0;
    final strokePaint = Paint()
      ..color = const Color(0xFFEA580C).withAlpha(200)
      ..strokeWidth = lineWidth
      ..strokeCap = StrokeCap.round;
    while (progress < dist) {
      final t1 = progress / dist;
      final t2 = math.min(progress + dash, dist) / dist;
      canvas.drawLine(
        Offset(x1 + dx * t1, y1 + dy * t1),
        Offset(x1 + dx * t2, y1 + dy * t2),
        strokePaint,
      );
      progress += dash + gap;
    }
  } else {
    canvas.drawLine(
      Offset(x1, y1),
      Offset(x2, y2),
      Paint()
        ..color = Colors.white.withAlpha(235)
        ..strokeWidth = lineWidth + 2.6
        ..strokeCap = StrokeCap.round,
    );
    canvas.drawLine(
      Offset(x1, y1),
      Offset(x2, y2),
      Paint()
        ..color = const Color(0xFFEA580C)
        ..strokeWidth = lineWidth
        ..strokeCap = StrokeCap.round,
    );

    final angle = math.atan2(dy, dx);
    final arrowSize = math.max(8.0, baseDim * 0.022);
    void drawArrowHead(double tipX, double tipY, double dirAngle) {
      final p = Path()
        ..moveTo(tipX, tipY)
        ..lineTo(
          tipX - arrowSize * math.cos(dirAngle - math.pi / 6),
          tipY - arrowSize * math.sin(dirAngle - math.pi / 6),
        )
        ..lineTo(
          tipX - arrowSize * math.cos(dirAngle + math.pi / 6),
          tipY - arrowSize * math.sin(dirAngle + math.pi / 6),
        )
        ..close();
      canvas.drawPath(p, Paint()..color = const Color(0xFFEA580C));
    }

    drawArrowHead(x2, y2, angle);
    drawArrowHead(x1, y1, angle + math.pi);
  }

  final cleanMeasure = measureLabel.trim();
  if (cleanMeasure.isNotEmpty) {
    final midX = (x1 + x2) / 2;
    final midY = (y1 + y2) / 2;
    final fontSize =
        math.max(10.0, (baseDim * (isSecondary ? 0.024 : 0.032)).clamp(10.0, 26.0));
    final tp = TextPainter(
      text: TextSpan(
        text: cleanMeasure,
        style: TextStyle(
          color: Colors.white,
          fontSize: fontSize,
          fontWeight: FontWeight.w800,
        ),
      ),
      textDirection: TextDirection.ltr,
    )..layout();
    final padX = fontSize * 0.48;
    final padY = fontSize * 0.24;
    final boxRect = RRect.fromRectAndRadius(
      Rect.fromCenter(
        center: Offset(midX, midY),
        width: tp.width + padX * 2,
        height: tp.height + padY * 2,
      ),
      Radius.circular(fontSize * 0.38),
    );
    canvas.drawRRect(
      boxRect,
      Paint()
        ..color = isSecondary
            ? const Color(0xFF1C1917).withAlpha(220)
            : const Color(0xFFEA580C),
    );
    canvas.drawRRect(
      boxRect,
      Paint()
        ..color = Colors.white
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.6,
    );
    tp.paint(canvas, Offset(midX - tp.width / 2, midY - tp.height / 2));
  }
  canvas.restore();
}

void drawPlanMarkerOverlay(
  Canvas canvas,
  Size size,
  CrosshairParams params,
  String labelText, {
  bool isSecondary = false,
  String? variant,
  ui.Image? reticle,
}) {
  final cx = (params.xPct / 100.0) * size.width;
  final cy = (params.yPct / 100.0) * size.height;
  final baseSize = math.min(size.width, size.height) * 0.14;
  final targetDiameter = math.max(22.0, baseSize * params.scale);
  final radius = targetDiameter * 0.45;
  final badgeColor = variant == 'DA'
      ? const Color(0xFF2563EB)
      : variant == 'A'
          ? const Color(0xFFDC2626)
          : isSecondary
              ? const Color(0xFF475569)
              : const Color(0xFFDC2626);

  canvas.save();
  if (isSecondary) {
    // Soft translucent opacity
  }

  canvas.save();
  canvas.translate(cx, cy);
  canvas.rotate((params.angleDeg * math.pi) / 180.0);
  if (reticle != null) {
    final paint = Paint()
      ..filterQuality = FilterQuality.high
      ..color = Colors.white.withAlpha(isSecondary ? 185 : 255);
    if (variant == 'DA') {
      paint.colorFilter =
          const ColorFilter.mode(Color(0xFF2563EB), BlendMode.srcIn);
    }
    canvas.drawImageRect(
      reticle,
      Rect.fromLTWH(0, 0, reticle.width.toDouble(), reticle.height.toDouble()),
      Rect.fromCenter(
        center: Offset.zero,
        width: targetDiameter,
        height: targetDiameter,
      ),
      paint,
    );
  } else {
    final strokeW = math.max(2.0, radius * 0.14);
    final p = Paint()
      ..color = badgeColor.withAlpha(isSecondary ? 185 : 255)
      ..style = PaintingStyle.stroke
      ..strokeWidth = strokeW;
    canvas.drawCircle(Offset.zero, radius * 0.72, p);
    canvas.drawCircle(
      Offset.zero,
      math.max(2.5, radius * 0.2),
      Paint()..color = badgeColor.withAlpha(isSecondary ? 185 : 255),
    );
  }
  canvas.restore();

  final cleanLabel = labelText.trim();
  if (cleanLabel.isNotEmpty) {
    final fontSize =
        math.max(10.0, (targetDiameter * 0.36).clamp(10.0, 22.0));
    final tp = TextPainter(
      text: TextSpan(
        text: cleanLabel,
        style: TextStyle(
          color: Colors.white,
          fontSize: fontSize,
          fontWeight: FontWeight.w800,
        ),
      ),
      textDirection: TextDirection.ltr,
    )..layout();
    final padX = fontSize * 0.42;
    final padY = fontSize * 0.22;
    final pillW = tp.width + padX * 2;
    final pillH = tp.height + padY * 2;
    final desiredTop = cy - radius - pillH - 4;
    final topY = desiredTop < 4 ? cy + radius + 4 : desiredTop;
    final rect = RRect.fromRectAndRadius(
      Rect.fromLTWH(
        (cx - pillW / 2).clamp(4.0, math.max(4.0, size.width - pillW - 4)),
        topY,
        pillW,
        pillH,
      ),
      Radius.circular(pillH / 2),
    );
    canvas.drawRRect(
      rect,
      Paint()..color = badgeColor.withAlpha(isSecondary ? 210 : 255),
    );
    canvas.drawRRect(
      rect,
      Paint()
        ..color = Colors.white
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.4,
    );
    tp.paint(
      canvas,
      Offset(rect.left + padX, rect.top + (pillH - tp.height) / 2),
    );
  }
  canvas.restore();
}

Future<Uint8List?> renderBurnedCrosshairPng(
  String rawImgPath,
  CrosshairParams params, {
  String pointLabel = '',
  String measureLabel = '',
  bool isDa = false,
  bool showBadge = false,
}) async {
  final baseImg = await decodeFileUiImage(rawImgPath);
  if (baseImg == null) return null;
  final reticle = await loadTransparentReticleImage();

  const maxSide = 1400.0;
  final srcW = baseImg.width.toDouble();
  final srcH = baseImg.height.toDouble();
  final scale = math.min(1.0, maxSide / math.max(srcW, srcH));
  final outW = math.max(1, (srcW * scale).round());
  final outH = math.max(1, (srcH * scale).round());

  final recorder = ui.PictureRecorder();
  final canvas = Canvas(recorder);
  canvas.drawImageRect(
    baseImg,
    Rect.fromLTWH(0, 0, srcW, srcH),
    Rect.fromLTWH(0, 0, outW.toDouble(), outH.toDouble()),
    Paint()..filterQuality = FilterQuality.high,
  );
  drawCrosshairOverlay(
    canvas,
    Size(outW.toDouble(), outH.toDouble()),
    params,
    reticle,
    pointLabel: pointLabel,
    measureLabel: measureLabel,
    isDa: isDa,
    showBadge: showBadge,
  );

  final pic = recorder.endRecording();
  final img = await pic.toImage(outW, outH);
  final bd = await img.toByteData(format: ui.ImageByteFormat.png);
  return bd?.buffer.asUint8List();
}

Future<String?> saveBurnedCrosshairFile(
  String rawImgPath,
  CrosshairParams params,
  String prefix, {
  String toPointLabel = '',
  String measureLabel = '',
  bool isDa = false,
  bool showBadge = false,
}) async {
  final bytes = await renderBurnedCrosshairPng(
    rawImgPath,
    params,
    pointLabel: toPointLabel,
    measureLabel: measureLabel,
    isDa: isDa,
    showBadge: showBadge,
  );
  if (bytes == null) return null;
  final dir = await getApplicationDocumentsDirectory();
  final file = File(
    '${dir.path}/${prefix}_${DateTime.now().millisecondsSinceEpoch}.png',
  );
  await file.writeAsBytes(bytes, flush: true);
  return file.path;
}

Future<Uint8List?> renderCompositePlanPng(
  String planImgPath,
  List<PlanExistingMarker> markers,
  List<PlanQuotaSegment> segments,
) async {
  final baseImg = await decodeFileUiImage(planImgPath);
  if (baseImg == null) return null;
  final reticle = await loadTransparentReticleImage();

  const maxSide = 1600.0;
  final srcW = baseImg.width.toDouble();
  final srcH = baseImg.height.toDouble();
  final scale = math.min(1.0, maxSide / math.max(srcW, srcH));
  final outW = math.max(1, (srcW * scale).round());
  final outH = math.max(1, (srcH * scale).round());
  final size = Size(outW.toDouble(), outH.toDouble());

  final recorder = ui.PictureRecorder();
  final canvas = Canvas(recorder);
  canvas.drawImageRect(
    baseImg,
    Rect.fromLTWH(0, 0, srcW, srcH),
    Rect.fromLTWH(0, 0, size.width, size.height),
    Paint()..filterQuality = FilterQuality.high,
  );

  for (final seg in segments) {
    drawPlanQuotaSegmentOverlay(
      canvas,
      size,
      fromParams: seg.fromParams,
      toParams: seg.toParams,
      measureLabel: seg.measureLabel,
    );
  }
  for (final m in markers) {
    drawPlanMarkerOverlay(
      canvas,
      size,
      m.params,
      m.label.isNotEmpty ? m.label : m.code,
      reticle: reticle,
    );
  }

  final pic = recorder.endRecording();
  final img = await pic.toImage(outW, outH);
  final bd = await img.toByteData(format: ui.ImageByteFormat.png);
  return bd?.buffer.asUint8List();
}

Future<Uint8List?> renderRowQuotaPlanPng(
  String planImgPath, {
  CrosshairParams? fromParams,
  CrosshairParams? toParams,
  required String fromLabel,
  required String toLabel,
  required String measureLabel,
}) async {
  final baseImg = await decodeFileUiImage(planImgPath);
  if (baseImg == null) return null;
  final reticle = await loadTransparentReticleImage();

  const maxSide = 1000.0;
  final srcW = baseImg.width.toDouble();
  final srcH = baseImg.height.toDouble();
  final scale = math.min(1.0, maxSide / math.max(srcW, srcH));
  final outW = math.max(1, (srcW * scale).round());
  final outH = math.max(1, (srcH * scale).round());
  final size = Size(outW.toDouble(), outH.toDouble());

  final recorder = ui.PictureRecorder();
  final canvas = Canvas(recorder);
  canvas.drawImageRect(
    baseImg,
    Rect.fromLTWH(0, 0, srcW, srcH),
    Rect.fromLTWH(0, 0, size.width, size.height),
    Paint()..filterQuality = FilterQuality.high,
  );

  if (fromParams != null && toParams != null) {
    drawPlanQuotaSegmentOverlay(
      canvas,
      size,
      fromParams: fromParams,
      toParams: toParams,
      measureLabel: measureLabel,
    );
  }
  if (fromParams != null) {
    drawPlanMarkerOverlay(
      canvas,
      size,
      fromParams,
      fromLabel,
      variant: 'DA',
      reticle: reticle,
    );
  }
  if (toParams != null) {
    drawPlanMarkerOverlay(
      canvas,
      size,
      toParams,
      toLabel,
      variant: 'A',
      reticle: reticle,
    );
  }

  final pic = recorder.endRecording();
  final img = await pic.toImage(outW, outH);
  final bd = await img.toByteData(format: ui.ImageByteFormat.png);
  return bd?.buffer.asUint8List();
}

void drawOpeningPhotoQuotesOverlay(
  Canvas canvas,
  Size size,
  List<OpeningPhotoQuote> quotes, {
  String? selectedId,
  double scaleFactor = 1.0,
}) {
  for (final q in quotes) {
    final a = Offset(
      (q.startXPct / 100.0) * size.width,
      (q.startYPct / 100.0) * size.height,
    );
    final b = Offset(
      (q.endXPct / 100.0) * size.width,
      (q.endYPct / 100.0) * size.height,
    );
    final qColor = Color(q.colorValue);
    final isSelected = selectedId != null && q.id == selectedId;
    final strokeW = (isSelected ? 2.1 : 1.5) * scaleFactor;

    final delta = b - a;
    final dist = delta.distance;
    final arrowLen = dist > 4.0
        ? math.min(13.0 * scaleFactor, dist * 0.40)
        : 0.0;
    final arrowWing = arrowLen * 0.48;

    Offset lineStart = a;
    Offset lineEnd = b;
    if (dist > arrowLen * 1.6 && arrowLen > 0) {
      final ux = delta.dx / dist;
      final uy = delta.dy / dist;
      final inset = arrowLen * 0.55;
      lineStart = Offset(a.dx + ux * inset, a.dy + uy * inset);
      lineEnd = Offset(b.dx - ux * inset, b.dy - uy * inset);
    }

    // Dark outline halo so bright lines remain legible on bright or dark photos
    canvas.drawLine(
      lineStart,
      lineEnd,
      Paint()
        ..color = Colors.black.withAlpha(200)
        ..strokeWidth = strokeW + 1.5 * scaleFactor
        ..strokeCap = StrokeCap.butt,
    );
    canvas.drawLine(
      lineStart,
      lineEnd,
      Paint()
        ..color = qColor
        ..strokeWidth = strokeW
        ..strokeCap = StrokeCap.butt,
    );

    // Solid filled arrowheads at endpoints (sharp tip, no circles/balls)
    if (dist > 4.0) {
      final ux = delta.dx / dist;
      final uy = delta.dy / dist;
      final px = -uy;
      final py = ux;
      for (final isStart in [true, false]) {
        final tip = isStart ? a : b;
        final dir = isStart ? 1.0 : -1.0;
        final back = Offset(
          tip.dx + dir * ux * arrowLen,
          tip.dy + dir * uy * arrowLen,
        );
        final w1 = Offset(
          back.dx + px * arrowWing,
          back.dy + py * arrowWing,
        );
        final w2 = Offset(
          back.dx - px * arrowWing,
          back.dy - py * arrowWing,
        );

        final arrowPath = Path()
          ..moveTo(tip.dx, tip.dy)
          ..lineTo(w1.dx, w1.dy)
          ..lineTo(w2.dx, w2.dy)
          ..close();

        // Dark outline for contrast
        canvas.drawPath(
          arrowPath,
          Paint()
            ..color = Colors.black.withAlpha(215)
            ..style = PaintingStyle.stroke
            ..strokeWidth = 1.1 * scaleFactor
            ..strokeJoin = StrokeJoin.miter,
        );
        // Solid fill
        canvas.drawPath(
          arrowPath,
          Paint()
            ..color = qColor
            ..style = PaintingStyle.fill,
        );
      }
    }

    // Label + optional note pill
    final mid = Offset((a.dx + b.dx) * 0.5, (a.dy + b.dy) * 0.5);
    final labelText = q.measureLabel.trim().isNotEmpty
        ? (q.note.trim().isNotEmpty
            ? '${q.measureLabel.trim()} · ${q.note.trim()}'
            : q.measureLabel.trim())
        : (q.note.trim().isNotEmpty ? q.note.trim() : 'Quota');

    final tp = TextPainter(
      text: TextSpan(
        text: labelText,
        style: TextStyle(
          color: qColor,
          fontSize: 13.0 * scaleFactor,
          fontWeight: FontWeight.w900,
        ),
      ),
      textDirection: TextDirection.ltr,
      maxLines: 2,
    )..layout(maxWidth: math.max(140.0, size.width * 0.55));

    final boxRect = Rect.fromCenter(
      center: mid,
      width: tp.width + 14.0 * scaleFactor,
      height: tp.height + 8.0 * scaleFactor,
    );
    canvas.drawRRect(
      RRect.fromRectAndRadius(boxRect, Radius.circular(6.0 * scaleFactor)),
      Paint()..color = Colors.black.withAlpha(215),
    );
    canvas.drawRRect(
      RRect.fromRectAndRadius(boxRect, Radius.circular(6.0 * scaleFactor)),
      Paint()
        ..color = isSelected ? Colors.white : qColor
        ..style = PaintingStyle.stroke
        ..strokeWidth = (isSelected ? 2.2 : 1.4) * scaleFactor,
    );
    tp.paint(
      canvas,
      Offset(mid.dx - tp.width / 2, mid.dy - tp.height / 2),
    );
  }
}

Future<Uint8List?> renderOpeningAnnotatedPhotoPng(
  String imagePath,
  List<OpeningPhotoQuote> quotes, {
  String notes = '',
  String title = '',
}) async {
  final baseImg = await decodeFileUiImage(imagePath);
  if (baseImg == null) return null;

  const maxSide = 1280.0;
  final srcW = baseImg.width.toDouble();
  final srcH = baseImg.height.toDouble();
  final scale = math.min(1.0, maxSide / math.max(srcW, srcH));
  final imgW = math.max(1, (srcW * scale).round());
  final imgH = math.max(1, (srcH * scale).round());
  final hasFooter = notes.trim().isNotEmpty || title.trim().isNotEmpty;
  final footerH = hasFooter ? 68 : 0;
  final outH = imgH + footerH;

  final recorder = ui.PictureRecorder();
  final canvas = Canvas(recorder);
  canvas.drawImageRect(
    baseImg,
    Rect.fromLTWH(0, 0, srcW, srcH),
    Rect.fromLTWH(0, 0, imgW.toDouble(), imgH.toDouble()),
    Paint()..filterQuality = FilterQuality.high,
  );

  final sf = math.max(1.0, math.min(imgW, imgH) / 720.0);
  drawOpeningPhotoQuotesOverlay(
    canvas,
    Size(imgW.toDouble(), imgH.toDouble()),
    quotes,
    scaleFactor: sf,
  );

  if (hasFooter) {
    canvas.drawRect(
      Rect.fromLTWH(0, imgH.toDouble(), imgW.toDouble(), footerH.toDouble()),
      Paint()..color = const Color(0xFF0F172A),
    );
    final footerStr = [
      if (title.trim().isNotEmpty) title.trim(),
      if (notes.trim().isNotEmpty) 'Note: ${notes.trim()}',
    ].join('  ·  ');
    final tp = TextPainter(
      text: TextSpan(
        text: footerStr,
        style: TextStyle(
          color: Colors.white,
          fontSize: 15.0 * sf,
          fontWeight: FontWeight.w700,
        ),
      ),
      textDirection: TextDirection.ltr,
      maxLines: 2,
    )..layout(maxWidth: imgW.toDouble() - 32);
    tp.paint(canvas, Offset(16, imgH + (footerH - tp.height) / 2));
  }

  final pic = recorder.endRecording();
  final img = await pic.toImage(imgW, outH);
  final bd = await img.toByteData(format: ui.ImageByteFormat.png);
  return bd?.buffer.asUint8List();
}

