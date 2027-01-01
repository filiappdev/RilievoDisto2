import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;
import 'package:flutter/material.dart';
import '../models/survey_models.dart';
import 'internal_geometry.dart';

enum PlanSnapKind {
  none,
  corner,
  wall,
  ortho,
}

class PlanSnapResult {
  final Offset canvasPos;
  final Point2D imgPos;
  final PlanSnapKind kind;
  final Offset? guideFrom;
  final Offset? guideTo;

  const PlanSnapResult({
    required this.canvasPos,
    required this.imgPos,
    required this.kind,
    this.guideFrom,
    this.guideTo,
  });

  bool get isSnapped => kind != PlanSnapKind.none;

  String get badgeLabel {
    switch (kind) {
      case PlanSnapKind.corner:
        return 'ANGOLO';
      case PlanSnapKind.wall:
        return 'MURO';
      case PlanSnapKind.ortho:
        return 'ORTO 90°';
      case PlanSnapKind.none:
        return '';
    }
  }
}

class DetectedWallOpening {
  final int wallIndex;
  final OpeningKind kind;
  final double startFrac;
  final double endFrac;
  final bool hasSwingHint;

  const DetectedWallOpening({
    required this.wallIndex,
    required this.kind,
    required this.startFrac,
    required this.endFrac,
    this.hasSwingHint = false,
  });

  double get widthFrac => math.max(0.0, endFrac - startFrac);
}

class DetectedRoomResult {
  final List<Point2D> verticesImg;
  final List<DetectedWallOpening> openings;
  final int wallCount;
  final int doorCount;
  final int windowCount;
  final String? errorMessage;

  const DetectedRoomResult({
    required this.verticesImg,
    required this.openings,
    required this.wallCount,
    required this.doorCount,
    required this.windowCount,
    this.errorMessage,
  });

  bool get isSuccess => verticesImg.length >= 3 && errorMessage == null;

  String get summary {
    if (!isSuccess) {
      return errorMessage ?? 'Nessuna stanza chiusa rilevata';
    }
    final parts = <String>['$wallCount pareti'];
    if (doorCount > 0) {
      parts.add(doorCount == 1 ? '1 porta' : '$doorCount porte');
    }
    if (windowCount > 0) {
      parts.add(windowCount == 1 ? '1 finestra' : '$windowCount finestre');
    }
    if (doorCount == 0 && windowCount == 0) {
      parts.add('nessuna luce rilevata');
    }
    return parts.join(' · ');
  }
}

/// Exact bidirectional coordinate mapping between canvas logical pixels and
/// normalized image coordinates `[0..1] × [0..1]` for a `BoxFit.contain` image
/// transformed by center-anchored `Transform.scale(zoom)` then
/// `Transform.translate(panX, panY)`.
class PlanCoordinateMapper {
  final Size canvasSize;
  final double imgWidth;
  final double imgHeight;
  final double zoom;
  final double panX;
  final double panY;

  const PlanCoordinateMapper({
    required this.canvasSize,
    required this.imgWidth,
    required this.imgHeight,
    required this.zoom,
    required this.panX,
    required this.panY,
  });

  double get _fitScale => math.min(
        canvasSize.width / math.max(1.0, imgWidth),
        canvasSize.height / math.max(1.0, imgHeight),
      );

  double get _drawW => imgWidth * _fitScale;
  double get _drawH => imgHeight * _fitScale;
  double get _baseDx => (canvasSize.width - _drawW) * 0.5;
  double get _baseDy => (canvasSize.height - _drawH) * 0.5;

  double get effectivePxPerImgU => _drawW * zoom;
  double get effectivePxPerImgV => _drawH * zoom;

  Offset imgToCanvas(Point2D imgNorm) {
    final unscaledX = _baseDx + imgNorm.x * _drawW;
    final unscaledY = _baseDy + imgNorm.y * _drawH;
    final cx = canvasSize.width * 0.5;
    final cy = canvasSize.height * 0.5;
    return Offset(
      cx + (unscaledX - cx) * zoom + panX,
      cy + (unscaledY - cy) * zoom + panY,
    );
  }

  Point2D canvasToImg(Offset localPx) {
    final cx = canvasSize.width * 0.5;
    final cy = canvasSize.height * 0.5;
    final safeZ = zoom.abs() < 1e-4 ? 1.0 : zoom;
    final unscaledX = cx + (localPx.dx - panX - cx) / safeZ;
    final unscaledY = cy + (localPx.dy - panY - cy) / safeZ;
    return Point2D(
      (unscaledX - _baseDx) / math.max(1.0, _drawW),
      (unscaledY - _baseDy) / math.max(1.0, _drawH),
    );
  }

  /// Computes `(zoom, panX, panY)` on [targetSize] so that the same image
  /// region visible at the center of `this` mapper stays centered and fills
  /// [targetSize] nicely.
  ({double zoom, double panX, double panY}) remapTransformTo({
    required Size targetSize,
    double minZoom = 0.5,
    double maxZoom = 6.0,
    double paddingFactor = 1.0,
  }) {
    final centerImg = canvasToImg(
      Offset(canvasSize.width * 0.5, canvasSize.height * 0.5),
    );
    final tlImg = canvasToImg(Offset.zero);
    final brImg = canvasToImg(Offset(canvasSize.width, canvasSize.height));
    final visibleSpanU = math.max(0.05, (brImg.x - tlImg.x).abs());
    final visibleSpanV = math.max(0.05, (brImg.y - tlImg.y).abs());

    final targetFit = math.min(
      targetSize.width / math.max(1.0, imgWidth),
      targetSize.height / math.max(1.0, imgHeight),
    );
    final targetBaseW = imgWidth * targetFit;
    final targetBaseH = imgHeight * targetFit;

    final neededZoomX =
        (targetSize.width * paddingFactor) / (visibleSpanU * targetBaseW);
    final neededZoomY =
        (targetSize.height * paddingFactor) / (visibleSpanV * targetBaseH);
    final nextZoom = math
        .min(neededZoomX, neededZoomY)
        .clamp(minZoom, maxZoom)
        .toDouble();

    final targetBaseDx = (targetSize.width - targetBaseW) * 0.5;
    final targetBaseDy = (targetSize.height - targetBaseH) * 0.5;
    final unscaledCenterX = targetBaseDx + centerImg.x * targetBaseW;
    final unscaledCenterY = targetBaseDy + centerImg.y * targetBaseH;
    final tCx = targetSize.width * 0.5;
    final tCy = targetSize.height * 0.5;
    final nextPanX = -(unscaledCenterX - tCx) * nextZoom;
    final nextPanY = -(unscaledCenterY - tCy) * nextZoom;
    return (zoom: nextZoom, panX: nextPanX, panY: nextPanY);
  }
}

/// Fast on-device structural analysis index built from a decoded floor-plan
/// `ui.Image`. Supports magnetic snap to corners/walls and room+opening detection.
class PlanSnapIndex {
  final int width;
  final int height;
  final Uint8List luma;
  final Uint8List inkMask;
  final Uint8List wallMask;
  final List<Point2D> cornersImg;
  final List<Point2D> wallSamplesImg;

  const PlanSnapIndex._({
    required this.width,
    required this.height,
    required this.luma,
    required this.inkMask,
    required this.wallMask,
    required this.cornersImg,
    required this.wallSamplesImg,
  });

  static Future<PlanSnapIndex?> buildFromUiImage(
    ui.Image image, {
    int maxDim = 640,
  }) async {
    try {
      final srcW = image.width;
      final srcH = image.height;
      if (srcW < 32 || srcH < 32) return null;

      final scale = math.min(1.0, maxDim / math.max(srcW, srcH));
      final w = math.max(32, (srcW * scale).round());
      final h = math.max(32, (srcH * scale).round());

      ui.Image workImg = image;
      bool ownsWorkImg = false;
      if (w != srcW || h != srcH) {
        final recorder = ui.PictureRecorder();
        final canvas = Canvas(recorder);
        canvas.drawImageRect(
          image,
          Rect.fromLTWH(0, 0, srcW.toDouble(), srcH.toDouble()),
          Rect.fromLTWH(0, 0, w.toDouble(), h.toDouble()),
          Paint()..filterQuality = FilterQuality.low,
        );
        final pic = recorder.endRecording();
        workImg = await pic.toImage(w, h);
        pic.dispose();
        ownsWorkImg = true;
      }

      final byteData =
          await workImg.toByteData(format: ui.ImageByteFormat.rawRgba);
      if (ownsWorkImg) workImg.dispose();
      if (byteData == null) return null;

      final rgba = byteData.buffer.asUint8List();
      final total = w * h;
      final luma = Uint8List(total);
      int sum = 0;
      for (int i = 0; i < total; i++) {
        final p = i * 4;
        final a = rgba[p + 3];
        final r = rgba[p];
        final g = rgba[p + 1];
        final b = rgba[p + 2];
        // Composite transparent pixels over white paper
        final effR = (r * a + 255 * (255 - a)) ~/ 255;
        final effG = (g * a + 255 * (255 - a)) ~/ 255;
        final effB = (b * a + 255 * (255 - a)) ~/ 255;
        final y = (effR * 77 + effG * 150 + effB * 29) >> 8;
        luma[i] = y;
        sum += y;
      }

      // Compute local-adaptive dark ink threshold using a coarse integral image
      final avgPaper = sum / math.max(1, total);
      final inkMask = _buildAdaptiveInkMask(luma, w, h, avgPaper);

      // Extract structural walls (long horizontal / vertical / strong thick runs),
      // filtering out small text labels and thin dimension ticks.
      final hRun = Uint8List(total);
      final vRun = Uint8List(total);
      final minRun = math.max(8, (math.min(w, h) * 0.032).round());
      final maxGap = 2;

      for (int y = 0; y < h; y++) {
        final row = y * w;
        int x = 0;
        while (x < w) {
          if (inkMask[row + x] == 0) {
            x++;
            continue;
          }
          final start = x;
          int lastInk = x;
          int gap = 0;
          while (x < w) {
            if (inkMask[row + x] != 0) {
              lastInk = x;
              gap = 0;
            } else {
              gap++;
              if (gap > maxGap) break;
            }
            x++;
          }
          if (lastInk - start + 1 >= minRun) {
            for (int k = start; k <= lastInk; k++) {
              hRun[row + k] = 1;
            }
          }
        }
      }

      for (int x = 0; x < w; x++) {
        int y = 0;
        while (y < h) {
          if (inkMask[y * w + x] == 0) {
            y++;
            continue;
          }
          final start = y;
          int lastInk = y;
          int gap = 0;
          while (y < h) {
            if (inkMask[y * w + x] != 0) {
              lastInk = y;
              gap = 0;
            } else {
              gap++;
              if (gap > maxGap) break;
            }
            y++;
          }
          if (lastInk - start + 1 >= minRun) {
            for (int k = start; k <= lastInk; k++) {
              vRun[k * w + x] = 1;
            }
          }
        }
      }

      final wallMask = Uint8List(total);
      for (int i = 0; i < total; i++) {
        if (hRun[i] != 0 || vRun[i] != 0) {
          wallMask[i] = 1;
        }
      }

      // Extract clean structural corner intersections where horizontal and
      // vertical runs meet (clusters reduced to centroid).
      final corners = _extractCornerClusters(hRun, vRun, w, h);

      // Extract sparse wall edge points for fast magnetic wall snapping.
      final wallSamples = <Point2D>[];
      final sampleStep = math.max(2, (math.min(w, h) / 220).round());
      for (int y = 0; y < h; y += sampleStep) {
        final row = y * w;
        for (int x = 0; x < w; x += sampleStep) {
          if (wallMask[row + x] != 0) {
            wallSamples.add(Point2D((x + 0.5) / w, (y + 0.5) / h));
          }
        }
      }

      return PlanSnapIndex._(
        width: w,
        height: h,
        luma: luma,
        inkMask: inkMask,
        wallMask: wallMask,
        cornersImg: corners,
        wallSamplesImg: wallSamples,
      );
    } catch (_) {
      return null;
    }
  }

  static Uint8List _buildAdaptiveInkMask(
    Uint8List luma,
    int w,
    int h,
    double avgPaper,
  ) {
    final total = w * h;
    // Fast integral image with stride (w+1)
    final iw = w + 1;
    final integral = Int32List(iw * (h + 1));
    for (int y = 0; y < h; y++) {
      int rowSum = 0;
      final srcRow = y * w;
      final dstRow = (y + 1) * iw;
      final prevRow = y * iw;
      for (int x = 0; x < w; x++) {
        rowSum += luma[srcRow + x];
        integral[dstRow + x + 1] = integral[prevRow + x + 1] + rowSum;
      }
    }

    final rad = math.max(7, (math.min(w, h) * 0.028).round());
    final globalHardThresh = math.min(205, (avgPaper * 0.80).round());
    final mask = Uint8List(total);

    for (int y = 0; y < h; y++) {
      final y0 = math.max(0, y - rad);
      final y1 = math.min(h - 1, y + rad);
      final srcRow = y * w;
      for (int x = 0; x < w; x++) {
        final x0 = math.max(0, x - rad);
        final x1 = math.min(w - 1, x + rad);
        final count = (x1 - x0 + 1) * (y1 - y0 + 1);
        final boxSum = integral[(y1 + 1) * iw + (x1 + 1)] -
            integral[y0 * iw + (x1 + 1)] -
            integral[(y1 + 1) * iw + x0] +
            integral[y0 * iw + x0];
        final localMean = boxSum / count;
        final val = luma[srcRow + x];
        // Ink pixel if noticeably darker than local paper OR clearly dark globally
        if (val < localMean - 22 || val < globalHardThresh - 18) {
          mask[srcRow + x] = 1;
        }
      }
    }
    return mask;
  }

  static List<Point2D> _extractCornerClusters(
    Uint8List hRun,
    Uint8List vRun,
    int w,
    int h,
  ) {
    final visited = Uint8List(w * h);
    final raw = <Point2D>[];

    bool hasNear(Uint8List buf, int cx, int cy, int r) {
      final x0 = math.max(0, cx - r);
      final x1 = math.min(w - 1, cx + r);
      final y0 = math.max(0, cy - r);
      final y1 = math.min(h - 1, cy + r);
      for (int y = y0; y <= y1; y++) {
        final row = y * w;
        for (int x = x0; x <= x1; x++) {
          if (buf[row + x] != 0) return true;
        }
      }
      return false;
    }

    final stack = <int>[];
    for (int y = 1; y < h - 1; y++) {
      final row = y * w;
      for (int x = 1; x < w - 1; x++) {
        final idx = row + x;
        if (visited[idx] != 0) continue;
        final isInter =
            hRun[idx] != 0 && vRun[idx] != 0 ||
            (hRun[idx] != 0 && hasNear(vRun, x, y, 2)) ||
            (vRun[idx] != 0 && hasNear(hRun, x, y, 2));
        if (!isInter) continue;

        // Cluster nearby intersection pixels (within radius 4) into 1 crisp corner
        double sumX = 0, sumY = 0;
        int cnt = 0;
        int minX = x, maxX = x, minY = y, maxY = y;
        stack.clear();
        stack.add(idx);
        visited[idx] = 1;

        while (stack.isNotEmpty) {
          final cur = stack.removeLast();
          final cy = cur ~/ w;
          final cx = cur - cy * w;
          sumX += cx;
          sumY += cy;
          cnt++;
          if (cx < minX) minX = cx;
          if (cx > maxX) maxX = cx;
          if (cy < minY) minY = cy;
          if (cy > maxY) maxY = cy;

          if (cnt >= 160) continue;
          final nx0 = math.max(0, cx - 3);
          final nx1 = math.min(w - 1, cx + 3);
          final ny0 = math.max(0, cy - 3);
          final ny1 = math.min(h - 1, cy + 3);
          for (int ny = ny0; ny <= ny1; ny++) {
            final nRow = ny * w;
            for (int nx = nx0; nx <= nx1; nx++) {
              final nIdx = nRow + nx;
              if (visited[nIdx] != 0) continue;
              if (hRun[nIdx] != 0 && vRun[nIdx] != 0) {
                visited[nIdx] = 1;
                stack.add(nIdx);
              }
            }
          }
        }

        if (cnt > 0 && (maxX - minX) <= 18 && (maxY - minY) <= 18) {
          raw.add(Point2D((sumX / cnt + 0.5) / w, (sumY / cnt + 0.5) / h));
        }
      }
    }
    return raw;
  }

  /// Snaps a dragged or tapped canvas point to the nearest floor-plan corner,
  /// structural wall line, or orthogonal axis aligned to [otherCanvasVerts].
  PlanSnapResult snapCanvasPoint(
    Offset rawCanvasPos,
    PlanCoordinateMapper mapper, {
    List<Offset> otherCanvasVerts = const [],
    double cornerSnapRadiusPx = 22.0,
    double wallSnapRadiusPx = 15.0,
    double orthoSnapRadiusPx = 8.0,
  }) {
    final rawImg = mapper.canvasToImg(rawCanvasPos);

    // 1. Structural wall corners (L / T / X intersections)
    Offset? bestCornerPx;
    Point2D? bestCornerImg;
    double bestCornerDist = cornerSnapRadiusPx;
    for (final c in cornersImg) {
      final cp = mapper.imgToCanvas(c);
      final d = (cp - rawCanvasPos).distance;
      if (d <= bestCornerDist) {
        bestCornerDist = d;
        bestCornerPx = cp;
        bestCornerImg = c;
      }
    }
    if (bestCornerPx != null && bestCornerImg != null) {
      return PlanSnapResult(
        canvasPos: bestCornerPx,
        imgPos: bestCornerImg,
        kind: PlanSnapKind.corner,
      );
    }

    // 2. Nearest structural wall pixel inside local search window
    final px = (rawImg.x * width).round();
    final py = (rawImg.y * height).round();
    final rx = math.max(
      2,
      math.min(28, (wallSnapRadiusPx / math.max(1.0, mapper.effectivePxPerImgU) * width).ceil()),
    );
    final ry = math.max(
      2,
      math.min(28, (wallSnapRadiusPx / math.max(1.0, mapper.effectivePxPerImgV) * height).ceil()),
    );

    Offset? bestWallPx;
    Point2D? bestWallImg;
    double bestWallDist = wallSnapRadiusPx;

    final x0 = math.max(0, px - rx);
    final x1 = math.min(width - 1, px + rx);
    final y0 = math.max(0, py - ry);
    final y1 = math.min(height - 1, py + ry);

    for (int y = y0; y <= y1; y++) {
      final row = y * width;
      for (int x = x0; x <= x1; x++) {
        if (wallMask[row + x] == 0) continue;
        final imgPt = Point2D((x + 0.5) / width, (y + 0.5) / height);
        final cp = mapper.imgToCanvas(imgPt);
        final d = (cp - rawCanvasPos).distance;
        if (d < bestWallDist) {
          bestWallDist = d;
          bestWallPx = cp;
          bestWallImg = imgPt;
        }
      }
    }
    if (bestWallPx != null && bestWallImg != null) {
      return PlanSnapResult(
        canvasPos: bestWallPx,
        imgPos: bestWallImg,
        kind: PlanSnapKind.wall,
      );
    }

    // 3. Orthogonal 90° alignment guide relative to adjacent vertices
    double? snapX;
    Offset? refX;
    double bestDx = orthoSnapRadiusPx;
    double? snapY;
    Offset? refY;
    double bestDy = orthoSnapRadiusPx;
    for (final v in otherCanvasVerts) {
      final dx = (v.dx - rawCanvasPos.dx).abs();
      if (dx <= bestDx) {
        bestDx = dx;
        snapX = v.dx;
        refX = v;
      }
      final dy = (v.dy - rawCanvasPos.dy).abs();
      if (dy <= bestDy) {
        bestDy = dy;
        snapY = v.dy;
        refY = v;
      }
    }
    if (snapX != null || snapY != null) {
      final snapped = Offset(snapX ?? rawCanvasPos.dx, snapY ?? rawCanvasPos.dy);
      return PlanSnapResult(
        canvasPos: snapped,
        imgPos: mapper.canvasToImg(snapped),
        kind: PlanSnapKind.ortho,
        guideFrom: snapX != null ? refX : refY,
        guideTo: snapped,
      );
    }

    return PlanSnapResult(
      canvasPos: rawCanvasPos,
      imgPos: rawImg,
      kind: PlanSnapKind.none,
    );
  }

  /// Auto-detects the enclosing room contour around [seedImg] (normalized `[0..1]`)
  /// and scans every detected wall edge for doors and windows (`luci`).
  DetectedRoomResult detectRoomAndOpenings(
    Point2D seedImg, {
    double minU = 0.0,
    double minV = 0.0,
    double maxU = 1.0,
    double maxV = 1.0,
  }) {
    final bx0 = (minU.clamp(0.0, 0.98) * width).floor();
    final by0 = (minV.clamp(0.0, 0.98) * height).floor();
    final bx1 = (maxU.clamp(0.02, 1.0) * width).ceil().clamp(bx0 + 16, width);
    final by1 = (maxV.clamp(0.02, 1.0) * height).ceil().clamp(by0 + 16, height);

    final sx = (seedImg.x.clamp(0.02, 0.98) * width).round().clamp(bx0 + 1, bx1 - 2);
    final sy = (seedImg.y.clamp(0.02, 0.98) * height).round().clamp(by0 + 1, by1 - 2);

    // Build closed barrier mask (bridges small doorway gaps between collinear wall jambs)
    final barrier = Uint8List.fromList(wallMask);
    _bridgeCollinearDoorGaps(barrier, bx0, by0, bx1, by1);

    // Slightly thicken barrier by 1px so diagonal leaks across anti-aliased CAD corners cannot escape
    final thick = Uint8List(width * height);
    for (int y = by0; y < by1; y++) {
      final row = y * width;
      for (int x = bx0; x < bx1; x++) {
        if (barrier[row + x] != 0) {
          thick[row + x] = 1;
          if (x > bx0) thick[row + x - 1] = 1;
          if (x + 1 < bx1) thick[row + x + 1] = 1;
          if (y > by0) thick[(y - 1) * width + x] = 1;
          if (y + 1 < by1) thick[(y + 1) * width + x] = 1;
        }
      }
    }

    // Find nearest open pixel to the seed (in case the tap landed on room label text)
    int startX = sx, startY = sy;
    if (thick[startY * width + startX] != 0) {
      bool found = false;
      for (int r = 1; r <= 18 && !found; r++) {
        for (int dy = -r; dy <= r && !found; dy++) {
          for (int dx = -r; dx <= r && !found; dx++) {
            final nx = sx + dx;
            final ny = sy + dy;
            if (nx > bx0 && nx < bx1 - 1 && ny > by0 && ny < by1 - 1) {
              if (thick[ny * width + nx] == 0) {
                startX = nx;
                startY = ny;
                found = true;
              }
            }
          }
        }
      }
      if (!found) {
        return const DetectedRoomResult(
          verticesImg: [],
          openings: [],
          wallCount: 0,
          doorCount: 0,
          windowCount: 0,
          errorMessage: 'Tocca al centro di una stanza chiara (lontano dai muri).',
        );
      }
    }

    // Bounded 4-connected BFS flood fill inside [bx0..bx1, by0..by1]
    final inside = Uint8List(width * height);
    final queue = Int32List((bx1 - bx0) * (by1 - by0));
    int qHead = 0, qTail = 0;
    final startIdx = startY * width + startX;
    inside[startIdx] = 1;
    queue[qTail++] = startIdx;

    int filled = 0;
    int touchedBorder = 0;
    int fMinX = startX, fMaxX = startX, fMinY = startY, fMaxY = startY;

    while (qHead < qTail) {
      final cur = queue[qHead++];
      final cy = cur ~/ width;
      final cx = cur - cy * width;
      filled++;
      if (cx < fMinX) fMinX = cx;
      if (cx > fMaxX) fMaxX = cx;
      if (cy < fMinY) fMinY = cy;
      if (cy > fMaxY) fMaxY = cy;

      if (cx <= bx0 + 1 || cx >= bx1 - 2 || cy <= by0 + 1 || cy >= by1 - 2) {
        touchedBorder++;
      }

      if (cx > bx0) {
        final n = cur - 1;
        if (inside[n] == 0 && thick[n] == 0) {
          inside[n] = 1;
          queue[qTail++] = n;
        }
      }
      if (cx + 1 < bx1) {
        final n = cur + 1;
        if (inside[n] == 0 && thick[n] == 0) {
          inside[n] = 1;
          queue[qTail++] = n;
        }
      }
      if (cy > by0) {
        final n = cur - width;
        if (inside[n] == 0 && thick[n] == 0) {
          inside[n] = 1;
          queue[qTail++] = n;
        }
      }
      if (cy + 1 < by1) {
        final n = cur + width;
        if (inside[n] == 0 && thick[n] == 0) {
          inside[n] = 1;
          queue[qTail++] = n;
        }
      }
    }

    final boxArea = (bx1 - bx0) * (by1 - by0);
    if (filled < 120) {
      return const DetectedRoomResult(
        verticesImg: [],
        openings: [],
        wallCount: 0,
        doorCount: 0,
        windowCount: 0,
        errorMessage: 'Area troppo piccola: zooma di più sulla stanza e riprova.',
      );
    }

    // If flood leaked broadly into the viewport border, fall back to crisp
    // radial ray-cast enclosure around the seed so user still gets a tight box.
    List<Point2D> polyPx;
    final leaked = filled > boxArea * 0.72 || touchedBorder > (bx1 - bx0 + by1 - by0) * 0.35;
    if (leaked) {
      polyPx = _fallbackRayCastPolygon(thick, startX, startY, bx0, by0, bx1, by1);
    } else {
      // Trace outer boundary using Moore neighbor tracing from topmost-leftmost inside pixel
      polyPx = _traceOuterBoundary(inside, fMinX, fMinY, fMaxX, fMaxY);
    }

    if (polyPx.length < 3) {
      polyPx = [
        Point2D(fMinX.toDouble(), fMinY.toDouble()),
        Point2D(fMaxX.toDouble(), fMinY.toDouble()),
        Point2D(fMaxX.toDouble(), fMaxY.toDouble()),
        Point2D(fMinX.toDouble(), fMaxY.toDouble()),
      ];
    }

    // Simplify polygon, merge small doorway jogs, and snap nearly orthogonal edges
    final span = math.max(fMaxX - fMinX, fMaxY - fMinY).toDouble();
    var simplified = simplifyPointsRDP(polyPx, math.max(4.0, span * 0.042));
    simplified = _ensureClockwise(simplified);
    simplified = _snapNearOrthogonalEdges(simplified, maxAngleDeg: 7.0);
    simplified = _mergeShortEdges(simplified, math.max(10.0, span * 0.095));
    if (simplified.length > 10) {
      simplified = simplifyPointsRDP(simplified, math.max(6.0, span * 0.075));
    }
    if (simplified.length < 3) {
      simplified = [
        Point2D(fMinX.toDouble(), fMinY.toDouble()),
        Point2D(fMaxX.toDouble(), fMinY.toDouble()),
        Point2D(fMaxX.toDouble(), fMaxY.toDouble()),
        Point2D(fMinX.toDouble(), fMaxY.toDouble()),
      ];
    }

    // Snap each detected corner slightly onto the nearest real wall intersection
    final refinedVerts = <Point2D>[];
    for (final v in simplified) {
      final rx = v.x.clamp(1.0, width - 2.0);
      final ry = v.y.clamp(1.0, height - 2.0);
      final normPt = Point2D(rx / width, ry / height);
      Point2D bestC = normPt;
      double bestD = 12.0 / math.min(width, height);
      for (final c in cornersImg) {
        final d = math.sqrt(
          math.pow(c.x - normPt.x, 2) + math.pow(c.y - normPt.y, 2),
        );
        if (d < bestD) {
          bestD = d;
          bestC = c;
        }
      }
      refinedVerts.add(bestC);
    }

    // Detect doors & windows along every wall edge
    final openings = _detectOpeningsAlongWalls(refinedVerts);
    int doorCount = 0;
    int windowCount = 0;
    for (final op in openings) {
      if (op.kind == OpeningKind.porta) {
        doorCount++;
      } else {
        windowCount++;
      }
    }

    return DetectedRoomResult(
      verticesImg: refinedVerts,
      openings: openings,
      wallCount: refinedVerts.length,
      doorCount: doorCount,
      windowCount: windowCount,
    );
  }

  /// Bridges short collinear doorway gaps between two wall jambs along H and V
  /// walls so flood-fill stays contained inside the target room.
  void _bridgeCollinearDoorGaps(
    Uint8List mask,
    int bx0,
    int by0,
    int bx1,
    int by1,
  ) {
    final maxGap = math.max(14, (math.min(bx1 - bx0, by1 - by0) * 0.24).round());

    // Horizontal gaps
    for (int y = by0; y < by1; y++) {
      final row = y * width;
      int lastWallX = -1;
      for (int x = bx0; x < bx1; x++) {
        if (mask[row + x] != 0) {
          if (lastWallX >= 0) {
            final gap = x - lastWallX - 1;
            if (gap >= 3 && gap <= maxGap) {
              // Bridge only if both sides look like real wall segments (>= 4px thick/run)
              int leftRun = 0;
              for (int k = lastWallX; k >= bx0 && k > lastWallX - 10; k--) {
                if (mask[row + k] != 0) leftRun++;
              }
              int rightRun = 0;
              for (int k = x; k < bx1 && k < x + 10; k++) {
                if (mask[row + k] != 0) rightRun++;
              }
              if (leftRun >= 5 && rightRun >= 5) {
                for (int k = lastWallX + 1; k < x; k++) {
                  mask[row + k] = 1;
                }
              }
            }
          }
          lastWallX = x;
        }
      }
    }

    // Vertical gaps
    for (int x = bx0; x < bx1; x++) {
      int lastWallY = -1;
      for (int y = by0; y < by1; y++) {
        if (mask[y * width + x] != 0) {
          if (lastWallY >= 0) {
            final gap = y - lastWallY - 1;
            if (gap >= 3 && gap <= maxGap) {
              int topRun = 0;
              for (int k = lastWallY; k >= by0 && k > lastWallY - 10; k--) {
                if (mask[k * width + x] != 0) topRun++;
              }
              int botRun = 0;
              for (int k = y; k < by1 && k < y + 10; k++) {
                if (mask[k * width + x] != 0) botRun++;
              }
              if (topRun >= 5 && botRun >= 5) {
                for (int k = lastWallY + 1; k < y; k++) {
                  mask[k * width + x] = 1;
                }
              }
            }
          }
          lastWallY = y;
        }
      }
    }
  }

  List<Point2D> _fallbackRayCastPolygon(
    Uint8List barrier,
    int sx,
    int sy,
    int bx0,
    int by0,
    int bx1,
    int by1,
  ) {
    final maxR = math.max(bx1 - bx0, by1 - by0).toDouble();
    double castDist(double dx, double dy) {
      for (double t = 2.0; t < maxR; t += 1.0) {
        final x = (sx + dx * t).round();
        final y = (sy + dy * t).round();
        if (x <= bx0 || x >= bx1 - 1 || y <= by0 || y >= by1 - 1) return t;
        if (barrier[y * width + x] != 0) return t;
      }
      return maxR * 0.4;
    }

    final dL = castDist(-1, 0);
    final dR = castDist(1, 0);
    final dT = castDist(0, -1);
    final dB = castDist(0, 1);
    return [
      Point2D(sx - dL, sy - dT),
      Point2D(sx + dR, sy - dT),
      Point2D(sx + dR, sy + dB),
      Point2D(sx - dL, sy + dB),
    ];
  }

  List<Point2D> _traceOuterBoundary(
    Uint8List inside,
    int minX,
    int minY,
    int maxX,
    int maxY,
  ) {
    int startX = -1, startY = -1;
    for (int y = minY; y <= maxY && startX < 0; y++) {
      final row = y * width;
      for (int x = minX; x <= maxX; x++) {
        if (inside[row + x] != 0) {
          startX = x;
          startY = y;
          break;
        }
      }
    }
    if (startX < 0) return const [];

    // 8-neighborhood clockwise offsets starting from West (-1, 0)
    const dx = [-1, -1, 0, 1, 1, 1, 0, -1];
    const dy = [0, -1, -1, -1, 0, 1, 1, 1];

    final contour = <Point2D>[];
    int cx = startX, cy = startY;
    int backDir = 0; // came from West
    final maxSteps = (width + height) * 8;

    for (int step = 0; step < maxSteps; step++) {
      contour.add(Point2D(cx.toDouble(), cy.toDouble()));
      int foundDir = -1;
      for (int k = 1; k <= 8; k++) {
        final d = (backDir + k) % 8;
        final nx = cx + dx[d];
        final ny = cy + dy[d];
        if (nx >= 0 && nx < width && ny >= 0 && ny < height) {
          if (inside[ny * width + nx] != 0) {
            foundDir = d;
            break;
          }
        }
      }
      if (foundDir < 0) break;
      cx += dx[foundDir];
      cy += dy[foundDir];
      backDir = (foundDir + 4) % 8;
      if (cx == startX && cy == startY && step > 4) break;
    }

    return contour;
  }

  List<Point2D> _ensureClockwise(List<Point2D> pts) {
    if (pts.length < 3) return pts;
    double area = 0.0;
    for (int i = 0; i < pts.length; i++) {
      final a = pts[i];
      final b = pts[(i + 1) % pts.length];
      area += (a.x * b.y - b.x * a.y);
    }
    // In image/screen coords (Y down), positive signed area is clockwise
    return area >= 0 ? pts : pts.reversed.toList();
  }

  List<Point2D> _snapNearOrthogonalEdges(
    List<Point2D> pts, {
    double maxAngleDeg = 7.0,
  }) {
    if (pts.length < 3) return pts;
    final out = List<Point2D>.from(pts);
    for (int i = 0; i < out.length; i++) {
      final nextI = (i + 1) % out.length;
      final a = out[i];
      final b = out[nextI];
      final dx = b.x - a.x;
      final dy = b.y - a.y;
      final len = math.sqrt(dx * dx + dy * dy);
      if (len < 2.0) continue;
      final deg = (math.atan2(dy.abs(), dx.abs()) * 180.0) / math.pi;
      if (deg <= maxAngleDeg) {
        final avgY = (a.y + b.y) * 0.5;
        out[i] = Point2D(a.x, avgY);
        out[nextI] = Point2D(b.x, avgY);
      } else if ((90.0 - deg) <= maxAngleDeg) {
        final avgX = (a.x + b.x) * 0.5;
        out[i] = Point2D(avgX, a.y);
        out[nextI] = Point2D(avgX, b.y);
      }
    }
    return out;
  }

  List<Point2D> _mergeShortEdges(List<Point2D> pts, double minLen) {
    final out = List<Point2D>.from(pts);
    bool changed = true;
    while (changed && out.length > 4) {
      changed = false;
      for (int i = 0; i < out.length; i++) {
        final nextI = (i + 1) % out.length;
        final d = math.sqrt(
          math.pow(out[nextI].x - out[i].x, 2) +
              math.pow(out[nextI].y - out[i].y, 2),
        );
        if (d < minLen) {
          final mid = Point2D(
            (out[i].x + out[nextI].x) * 0.5,
            (out[i].y + out[nextI].y) * 0.5,
          );
          out[i] = mid;
          out.removeAt(nextI);
          changed = true;
          break;
        }
      }
    }
    return out;
  }

  /// Scans each polygon edge (normalized `[0..1]` image coordinates) for
  /// doorway gaps (`porta`) and lighter parallel glazing stretches (`finestra`).
  List<DetectedWallOpening> detectOpeningsAlongPolygon(
    List<Point2D> vertsImg,
  ) =>
      _detectOpeningsAlongWalls(vertsImg);

  /// Scans each detected wall edge for doorway gaps (`porta`) and lighter
  /// parallel glazing stretches (`finestra`).
  List<DetectedWallOpening> _detectOpeningsAlongWalls(List<Point2D> vertsImg) {
    final results = <DetectedWallOpening>[];
    if (vertsImg.length < 3) return results;

    double cx = 0, cy = 0;
    for (final v in vertsImg) {
      cx += v.x;
      cy += v.y;
    }
    cx /= vertsImg.length;
    cy /= vertsImg.length;

    final band = math.max(3, (math.min(width, height) * 0.011).round());

    for (int i = 0; i < vertsImg.length; i++) {
      final a = vertsImg[i];
      final b = vertsImg[(i + 1) % vertsImg.length];
      final ax = a.x * width;
      final ay = a.y * height;
      final bx = b.x * width;
      final by = b.y * height;
      final dx = bx - ax;
      final dy = by - ay;
      final lenPx = math.sqrt(dx * dx + dy * dy);
      if (lenPx < 24.0) continue;

      final ux = dx / lenPx;
      final uy = dy / lenPx;
      // Inward normal pointing toward room centroid
      double inX = -uy;
      double inY = ux;
      final midX = (ax + bx) * 0.5;
      final midY = (ay + by) * 0.5;
      if ((cx * width - midX) * inX + (cy * height - midY) * inY < 0) {
        inX = -inX;
        inY = -inY;
      }

      final steps = lenPx.round();
      final wallDensity = List<double>.filled(steps, 0.0);
      final inkDensity = List<double>.filled(steps, 0.0);

      for (int s = 0; s < steps; s++) {
        final px = ax + ux * s;
        final py = ay + uy * s;
        int wHits = 0;
        int iHits = 0;
        int totalSamples = 0;
        for (int o = -band; o <= band; o++) {
          final sx = (px + inX * o).round();
          final sy = (py + inY * o).round();
          if (sx < 0 || sx >= width || sy < 0 || sy >= height) continue;
          totalSamples++;
          final idx = sy * width + sx;
          if (wallMask[idx] != 0) wHits++;
          if (inkMask[idx] != 0) iHits++;
        }
        if (totalSamples > 0) {
          wallDensity[s] = wHits / totalSamples;
          inkDensity[s] = iHits / totalSamples;
        }
      }

      // Compute median ink density for this wall's solid sections
      final sortedInk = [...inkDensity]..sort();
      final highRef = sortedInk[(sortedInk.length * 0.72).floor().clamp(0, sortedInk.length - 1)];
      if (highRef < 0.14) continue;

      final minGapPx = math.max(8, (lenPx * 0.08).round());
      final maxGapPx = (lenPx * 0.72).round();

      int s = 2;
      while (s < steps - 2) {
        final isWeak = wallDensity[s] < 0.18 || inkDensity[s] < highRef * 0.55;
        if (!isWeak) {
          s++;
          continue;
        }
        final start = s;
        double sumInk = 0.0;
        int cnt = 0;
        while (s < steps - 2 &&
            (wallDensity[s] < 0.18 || inkDensity[s] < highRef * 0.55)) {
          sumInk += inkDensity[s];
          cnt++;
          s++;
        }
        final spanLen = s - start;
        if (spanLen < minGapPx || spanLen > maxGapPx) continue;

        final avgInk = cnt > 0 ? sumInk / cnt : 0.0;
        // Check inside room adjacent to this opening for a curved door swing hint
        bool hasSwingArc = false;
        final arcCheckDepth = math.min(spanLen, 36);
        int arcInk = 0;
        int arcSamples = 0;
        for (int k = start + 2; k < s - 2; k += 2) {
          final px = ax + ux * k;
          final py = ay + uy * k;
          for (int o = band + 3; o <= band + arcCheckDepth; o += 3) {
            final sx = (px + inX * o).round();
            final sy = (py + inY * o).round();
            if (sx < 0 || sx >= width || sy < 0 || sy >= height) continue;
            arcSamples++;
            final idx = sy * width + sx;
            if (inkMask[idx] != 0 && wallMask[idx] == 0) arcInk++;
          }
        }
        if (arcSamples > 0 && (arcInk / arcSamples) >= 0.045) {
          hasSwingArc = true;
        }

        // Doors typically have an almost empty gap or swing arc; windows keep
        // thin glazing lines (moderate ink ratio without a swing arc).
        final isDoor = hasSwingArc || avgInk < highRef * 0.24;
        results.add(
          DetectedWallOpening(
            wallIndex: i,
            kind: isDoor ? OpeningKind.porta : OpeningKind.finestra,
            startFrac: (start / lenPx).clamp(0.0, 0.95).toDouble(),
            endFrac: (s / lenPx).clamp(0.05, 1.0).toDouble(),
            hasSwingHint: hasSwingArc,
          ),
        );
      }
    }
    return results;
  }
}

/// Helper converting detected openings into [WallOpening] objects scaled to
/// each wall's measured or provisional length (preserving existing openings
/// when a wall already has user-entered openings).
List<InternalWall> applyDetectedOpeningsToWalls(
  List<InternalWall> walls,
  List<DetectedWallOpening> detected,
) {
  if (detected.isEmpty) return walls;
  final byWall = <int, List<DetectedWallOpening>>{};
  for (final d in detected) {
    byWall.putIfAbsent(d.wallIndex, () => []).add(d);
  }

  int doorIdx = 1;
  int winIdx = 1;
  for (final w in walls) {
    for (final op in w.openings) {
      if (op.kind == OpeningKind.porta) {
        doorIdx++;
      } else {
        winIdx++;
      }
    }
  }

  final out = List<InternalWall>.from(walls);
  for (final entry in byWall.entries) {
    final i = entry.key;
    if (i < 0 || i >= out.length) continue;
    final wall = out[i];
    final measuredLen = evaluateWallChain(wall).effectiveLengthM ?? 4.0;
    final created = <WallOpening>[];
    for (final d in entry.value) {
      final rawW = (d.widthFrac * measuredLen).clamp(0.45, math.max(0.55, measuredLen - 0.10)).toDouble();
      final off = (d.startFrac * measuredLen).clamp(0.0, math.max(0.0, measuredLen - rawW)).toDouble();
      final lbl = d.kind == OpeningKind.porta ? 'P${doorIdx++}' : 'F${winIdx++}';
      created.add(
        WallOpening(
          id: makeInternalId('op'),
          kind: d.kind,
          label: lbl,
          offsetM: (off * 100).round() / 100.0,
          widthM: ((rawW * 100).round() / 100.0).toStringAsFixed(2),
          heightM: d.kind == OpeningKind.porta ? '2.10' : '1.40',
          sillHeightM: d.kind == OpeningKind.porta ? '0.00' : '1.00',
        ),
      );
    }
    final nextOps = sortWallOpenings([...wall.openings, ...created]);
    final withOps = wall.copyWith(openings: nextOps);
    out[i] = withOps.copyWith(
      segments: syncWallSegmentsFromOpenings(withOps, fallbackLengthM: measuredLen),
    );
  }
  return out;
}

const String kAutoScaleNotePrefix = 'Stima da ';

bool isAutoScaledNote(String notes) =>
    notes.trim().startsWith(kAutoScaleNotePrefix);

String clearAutoScaledNote(String notes) {
  final trimmed = notes.trim();
  if (trimmed.startsWith(kAutoScaleNotePrefix)) {
    return '';
  }
  return notes;
}

/// Estimates every other wall length (and recommended diagonals) proportionally
/// from one measured reference wall [refWallIndex] of length [refLengthM].
///
/// Prefers normalized image coordinates (`imgU`/`imgV` * [photoImageSize]) when
/// available so viewport aspect ratio, `Espandi`, window resizes, and
/// cross-device `.zip` imports never distort room proportions.
({
  List<InternalWall> walls,
  List<RoomDiagonal> diagonals,
  int updatedWallsCount,
  int updatedDiagsCount,
  double pxPerMeter,
  bool usedImageCoords,
})? scaleRoomMeasuresFromReferenceWall({
  required InternalRoom room,
  required int refWallIndex,
  required double refLengthM,
  required Size isotropicSize,
  Size? photoImageSize,
  bool onlyEmpty = true,
  bool includeDiagonals = true,
}) {
  final verts = room.sketchVertices;
  final walls = room.walls;
  if (verts.length < 3 ||
      walls.length < 3 ||
      refWallIndex < 0 ||
      refWallIndex >= walls.length ||
      refWallIndex >= verts.length ||
      refLengthM <= 0.05) {
    return null;
  }

  final allHaveImgCoords = verts.every((v) => v.hasImgCoords);
  final usePhotoImgSpace = room.sketchMode == 'PHOTO' &&
      allHaveImgCoords &&
      photoImageSize != null &&
      photoImageSize.width >= 10.0 &&
      photoImageSize.height >= 10.0;

  late final Size metricSize;
  if (!usePhotoImgSpace) {
    if (room.sketchMode == 'DRAW') {
      // DRAW mode vertices are always stored in isotropic 1:1 (100x100) space.
      metricSize = const Size(1000.0, 1000.0);
    } else if (room.sketchAspectRatio != null &&
        room.sketchAspectRatio!.isFinite &&
        room.sketchAspectRatio! > 0.1) {
      metricSize = Size(room.sketchAspectRatio! * 1000.0, 1000.0);
    } else {
      if (isotropicSize.width < 10.0 || isotropicSize.height < 10.0) {
        return null;
      }
      metricSize = isotropicSize;
    }
  } else {
    metricSize = photoImageSize;
  }

  double distPx(int iA, int iB) {
    final a = verts[iA];
    final b = verts[iB];
    if (usePhotoImgSpace) {
      final dx = (b.imgU! - a.imgU!) * photoImageSize.width;
      final dy = (b.imgV! - a.imgV!) * photoImageSize.height;
      return math.sqrt(dx * dx + dy * dy);
    }
    final dx = ((b.xPct - a.xPct) / 100.0) * metricSize.width;
    final dy = ((b.yPct - a.yPct) / 100.0) * metricSize.height;
    return math.sqrt(dx * dx + dy * dy);
  }

  final refEdgePx = distPx(refWallIndex, (refWallIndex + 1) % verts.length);
  if (refEdgePx < 2.0) return null;

  final pxPerMeter = refEdgePx / refLengthM;
  final refCode = walls[refWallIndex].code;
  final autoTag = '$kAutoScaleNotePrefix$refCode (da verificare)';

  int updatedWalls = 0;
  final nextWalls = List<InternalWall>.from(walls);
  for (int i = 0; i < nextWalls.length && i < verts.length; i++) {
    if (i == refWallIndex) continue;
    final w = nextWalls[i];
    final isEmpty = w.totalLengthM.trim().isEmpty;
    final isAuto = isAutoScaledNote(w.notes);
    if (onlyEmpty && !isEmpty && !isAuto) continue;

    final lenPx = distPx(i, (i + 1) % verts.length);
    if (lenPx < 1.0) continue;
    final estM = ((lenPx / pxPerMeter) * 100.0).round() / 100.0;
    if (estM < 0.05) continue;
    final estStr = estM.toStringAsFixed(2);
    final updated = w.copyWith(
      totalLengthM: estStr,
      notes: (w.notes.trim().isEmpty || isAuto) ? autoTag : w.notes,
    );
    nextWalls[i] = updated.copyWith(
      segments: syncWallSegmentsFromOpenings(updated, fallbackLengthM: estM),
    );
    updatedWalls++;
  }

  int updatedDiags = 0;
  final nextDiags = List<RoomDiagonal>.from(room.diagonals);
  if (includeDiagonals) {
    for (int i = 0; i < nextDiags.length; i++) {
      final d = nextDiags[i];
      if (d.fromVertexIndex < 0 ||
          d.fromVertexIndex >= verts.length ||
          d.toVertexIndex < 0 ||
          d.toVertexIndex >= verts.length) {
        continue;
      }
      final isEmpty = d.lengthM.trim().isEmpty;
      final isAuto = isAutoScaledNote(d.notes);
      if (onlyEmpty && !isEmpty && !isAuto) continue;

      final dPx = distPx(d.fromVertexIndex, d.toVertexIndex);
      if (dPx < 1.0) continue;
      final estM = ((dPx / pxPerMeter) * 100.0).round() / 100.0;
      if (estM < 0.05) continue;
      nextDiags[i] = d.copyWith(
        lengthM: estM.toStringAsFixed(2),
        notes: (d.notes.trim().isEmpty || isAuto) ? autoTag : d.notes,
      );
      updatedDiags++;
    }
  }

  return (
    walls: nextWalls,
    diagonals: nextDiags,
    updatedWallsCount: updatedWalls,
    updatedDiagsCount: updatedDiags,
    pxPerMeter: pxPerMeter,
    usedImageCoords: usePhotoImgSpace,
  );
}

