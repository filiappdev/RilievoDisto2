import 'dart:math' as math;
import 'dart:typed_data';
import '../models/survey_models.dart';

/// A single OCR text line with bounding box coordinates in image pixels.
class OcrTextLine {
  final String text;
  final double left;
  final double top;
  final double right;
  final double bottom;

  const OcrTextLine({
    required this.text,
    required this.left,
    required this.top,
    required this.right,
    required this.bottom,
  });

  double get width => math.max(1.0, right - left);
  double get height => math.max(1.0, bottom - top);
  double get centerX => (left + right) * 0.5;
  double get centerY => (top + bottom) * 0.5;
}

/// Normalized rectangle (0..1) describing a region of interest in an image.
class DistoLcdBounds {
  final double left;
  final double top;
  final double right;
  final double bottom;

  const DistoLcdBounds({
    required this.left,
    required this.top,
    required this.right,
    required this.bottom,
  });

  double get width => math.max(0.0, right - left);
  double get height => math.max(0.0, bottom - top);

  /// Active bottom reading band on Leica DISTO D5 LCD:
  /// Measured on real D5 captures:
  /// - status bar:     ~0% .. 10%
  /// - history rows:   ~14% .. 60%
  /// - active reading: ~65% .. 83% (largest bold digits)
  /// - soft-key bar:   ~88% .. 95% (< | DIST | >)
  /// Added slight tilt margin so ±8° angled shots keep every digit intact.
  DistoLcdBounds get activeReadingBand {
    final y0 = (top + height * 0.55).clamp(0.0, 0.96).toDouble();
    final y1 = (top + height * 0.94)
        .clamp(math.min(1.0, y0 + 0.06), 1.0)
        .toDouble();
    final x0 = (left - width * 0.04).clamp(0.0, 0.90).toDouble();
    final x1 = (right + width * 0.04)
        .clamp(math.min(1.0, x0 + 0.10), 1.0)
        .toDouble();
    return DistoLcdBounds(left: x0, top: y0, right: x1, bottom: y1);
  }

  /// Active reading band on Leica DISTO Classic monochrome olive-green LCD.
  /// Measured on real Classic captures:
  /// - top area (~0%..50%): reference icon / secondary line
  /// - active reading (~52%..99%): bold italic 7-segment `XXX.XXX m`
  /// Slight horizontal/vertical padding protects tilted shots and 3-digit
  /// readings (e.g. `100.000m`) touching the LCD border.
  DistoLcdBounds get classicActiveReadingBand {
    final y0 = (top + height * 0.50).clamp(0.0, 0.95).toDouble();
    final y1 = (bottom + height * 0.04)
        .clamp(math.min(1.0, y0 + 0.04), 1.0)
        .toDouble();
    final x0 = (left - width * 0.03).clamp(0.0, 0.90).toDouble();
    final x1 = (right + width * 0.03)
        .clamp(math.min(1.0, x0 + 0.08), 1.0)
        .toDouble();
    return DistoLcdBounds(left: x0, top: y0, right: x1, bottom: y1);
  }
}

class DistoOcrCandidate {
  final String value;
  final double numericValue;
  final int decimals;
  final double score;
  final double confidence;
  final bool hasUnitM;
  final bool dotReconstructed;
  final OcrTextLine line;

  const DistoOcrCandidate({
    required this.value,
    required this.numericValue,
    required this.decimals,
    required this.score,
    required this.confidence,
    required this.hasUnitM,
    required this.dotReconstructed,
    required this.line,
  });
}

class DistoOcrParseResult {
  final String? value;
  final double confidence;
  final bool highConfidence;
  final bool needsFallback;
  final int? expectedDecimals;
  final DistoLcdBounds? suggestedCropBounds;
  final List<DistoOcrCandidate> candidates;

  const DistoOcrParseResult({
    required this.value,
    required this.confidence,
    required this.highConfidence,
    required this.needsFallback,
    this.expectedDecimals,
    this.suggestedCropBounds,
    this.candidates = const [],
  });
}

class _MergedLine {
  final String text;
  final double left;
  final double top;
  final double right;
  final double bottom;
  final bool hasUnitM;

  const _MergedLine({
    required this.text,
    required this.left,
    required this.top,
    required this.right,
    required this.bottom,
    required this.hasUnitM,
  });

  double get height => math.max(1.0, bottom - top);
  double get centerY => (top + bottom) * 0.5;
  OcrTextLine toOcrLine() => OcrTextLine(
        text: text,
        left: left,
        top: top,
        right: right,
        bottom: bottom,
      );
}

/// High-precision, zero-dependency OCR selector tuned for Leica DISTO D5
/// (and Classic) screens.
///
/// Key D5 invariants verified against real field captures:
/// 1. Supports 1..3 integer digits and 1..4 decimal digits (e.g. `2.800`,
///    `12.4568`, `100.000`). Never truncates the 4th decimal digit.
/// 2. Rejects top status bar (`HH:MM`, `°` tilt angle) and bottom soft-key /
///    bezel (`<`, `DIST`, `>`, `DISTO`, `D5`, `LEICA`, `ON`).
/// 3. Merges separate `m` unit token boxes sitting on the same baseline.
/// 4. Infers decimal precision from history rows above the active reading to
///    recover a glare-dropped decimal dot (e.g. `100000` -> `100.000`).
/// 5. Scores candidates by **font height dominance (~1.40-1.51x)** and
///    **strictly bottom-most position** inside the LCD window.
/// 6. Gates fast-path exit (`highConfidence && !needsFallback`) so clean shots
///    finish in a single native OCR pass (~80-180ms).
class DistoOcrParser {
  static final RegExp _clockRe = RegExp(r'\b\d{1,2}:\d{2}\b');
  static final RegExp _degreeRe = RegExp(r'[°º]|\bdeg\b', caseSensitive: false);
  static final RegExp _negativeTiltRe = RegExp(r'^[-−]\s*\d');
  static final RegExp _bezelNoiseRe = RegExp(
    r'\b(leica|disto|dist|classic|clear|off|on|timer|menu|ft|in)\b|d5|^mm$',
    caseSensitive: false,
  );
  static final RegExp _navGlyphRe = RegExp(r'^[<>|+\-×x=÷f±_\/\\.\s]+$', caseSensitive: false);
  static final RegExp _standaloneUnitMRe = RegExp(
    r'^(m|mm|rn|nn|rm|nm|m\.?)$',
    caseSensitive: false,
  );
  static final RegExp _trailingUnitMRe = RegExp(
    r'\s*(?:mm|rn|nn|rm|nm|m\.?)\s*$',
    caseSensitive: false,
  );
  static final RegExp _trailingDigitTailRe = RegExp(
    r'^[.,·•]?\s*[0-9OoQDIl|!SsBZzGgq]{1,4}\s*(?:mm|rn|nn|rm|nm|m\.?)?$',
    caseSensitive: false,
  );
  static final RegExp _strictDecimalRe =
      RegExp(r'(?<!\d)\d{1,3}\.\d{1,4}(?!\d)');
  static final RegExp _pureDigitsRe = RegExp(r'^\d{4,7}$');

  static DistoOcrParseResult parse(
    List<OcrTextLine> rawLines, {
    required double imageWidth,
    required double imageHeight,
    DistoModel model = DistoModel.d5,
  }) {
    final safeW = math.max(1.0, imageWidth);
    final safeH = math.max(1.0, imageHeight);
    final lines = rawLines
        .where((l) => l.text.trim().isNotEmpty && l.height >= 4.0)
        .toList();

    if (lines.isEmpty) {
      return const DistoOcrParseResult(
        value: null,
        confidence: 0.0,
        highConfidence: false,
        needsFallback: true,
      );
    }

    // 1. Estimate overall text vertical span for anchor sanity bounds.
    double minTextY = double.infinity;
    double maxTextY = 0.0;
    for (final l in lines) {
      if (l.top < minTextY) minTextY = l.top;
      if (l.bottom > maxTextY) maxTextY = l.bottom;
    }
    final textSpan = math.max(1.0, maxTextY - minTextY);

    // 2. Detect top status bar & bottom soft-key/bezel anchors.
    double? statusBottomY;
    double? softKeyTopY;

    for (final l in lines) {
      final t = l.text.trim();
      final lower = t.toLowerCase();
      final relY = (l.centerY - minTextY) / textSpan;

      final isStatus = _clockRe.hasMatch(t) ||
          _degreeRe.hasMatch(t) ||
          _negativeTiltRe.hasMatch(t);
      if (isStatus && relY <= 0.45) {
        statusBottomY = statusBottomY == null
            ? l.bottom
            : math.max(statusBottomY, l.bottom);
        continue;
      }

      final isSoftKeyOrBezel = lower.contains('dist') ||
          lower.contains('leica') ||
          lower.contains('classic') ||
          lower == 'on' ||
          lower == 'off' ||
          lower == 'd5' ||
          (_navGlyphRe.hasMatch(t) &&
              (t.contains('<') ||
                  t.contains('>') ||
                  t.contains('+') ||
                  t.contains('=')));
      if (isSoftKeyOrBezel && relY >= (model == DistoModel.classic ? 0.35 : 0.55)) {
        softKeyTopY =
            softKeyTopY == null ? l.top : math.min(softKeyTopY, l.top);
      }
    }

    // 3. Merge trailing standalone unit `m` boxes lying on the same baseline.
    final mergedLines = _mergeStandaloneUnitM(lines);

    // 4. Filter to lines inside the LCD reading window & parse numeric tokens.
    final rawDecimals = <_RawToken>[];
    final rawIntegers = <_RawToken>[];
    final rejectedNumericLines = <_MergedLine>[];

    for (final ml in mergedLines) {
      final t = ml.text.trim();
      if (t.isEmpty) continue;

      if (_clockRe.hasMatch(t) ||
          _degreeRe.hasMatch(t) ||
          _negativeTiltRe.hasMatch(t) ||
          _bezelNoiseRe.hasMatch(t) ||
          _navGlyphRe.hasMatch(t)) {
        continue;
      }

      // Hard vertical anchor exclusion (with tiny tolerance for tilted shots).
      if (statusBottomY != null && ml.centerY <= statusBottomY + ml.height * 0.10) {
        continue;
      }
      if (softKeyTopY != null && ml.centerY >= softKeyTopY - ml.height * 0.10) {
        continue;
      }

      var hasUnitM = ml.hasUnitM;
      var body = t;
      if (_trailingUnitMRe.hasMatch(body)) {
        hasUnitM = true;
        body = body.replaceAll(_trailingUnitMRe, '');
      }

      // Reject strings that still contain too many non-digit/OCR-glyph chars.
      if (_hasHeavyAlphaNoise(body, model)) continue;

      final cleaned = _normalizeNumericChars(body, model);
      if (cleaned.isEmpty) continue;

      // Exact decimal match (1..3 integer digits, 1..4 decimal digits).
      final decMatches = _strictDecimalRe.allMatches(cleaned).toList();
      if (decMatches.isNotEmpty) {
        // Prefer the longest valid decimal token on this line.
        String? bestStr;
        for (final m in decMatches) {
          final cand = m.group(0)!;
          final val = double.tryParse(cand);
          if (val == null || val <= 0 || val > 500) continue;
          if (bestStr == null || cand.length > bestStr.length) {
            bestStr = cand;
          }
        }
        if (bestStr != null) {
          final dotIdx = bestStr.indexOf('.');
          final decimals = dotIdx >= 0 ? bestStr.length - dotIdx - 1 : 0;
          rawDecimals.add(
            _RawToken(
              value: bestStr,
              numericValue: double.parse(bestStr),
              decimals: decimals,
              hasUnitM: hasUnitM,
              dotReconstructed: false,
              line: ml,
            ),
          );
          continue;
        }
      }

      // Fallback digit-only token (4..7 digits) in case glare dropped the dot.
      final digitsOnly = cleaned.replaceAll(RegExp(r'[^0-9]'), '');
      if (_pureDigitsRe.hasMatch(digitsOnly)) {
        rawIntegers.add(
          _RawToken(
            value: digitsOnly,
            numericValue: double.parse(digitsOnly),
            decimals: 0,
            hasUnitM: hasUnitM,
            dotReconstructed: false,
            line: ml,
          ),
        );
      } else if (cleaned.contains('.') || digitsOnly.length >= 4) {
        rejectedNumericLines.add(ml);
      }
    }

    // 5. Infer modal decimal precision from history rows (all rows except the
    //    lowest-positioned one when multiple rows exist).
    final expectedDecimals = _inferExpectedDecimals(rawDecimals);

    // 6. Attempt safe missing-dot recovery for glare-erased readings
    //    (e.g. `100000` -> `100.000` when history rows are all 3-decimal, or
    //    `124568` -> `12.4568` when history rows are all 4-decimal).
    final pool = <_RawToken>[...rawDecimals];
    // Both D5 (when no 4-dec history exists) and Classic (always 3 decimals)
    // default missing-dot recovery to 3 decimal digits.
    final targetDecimalsForRecovery = expectedDecimals ?? 3;

    if (targetDecimalsForRecovery >= 2 && targetDecimalsForRecovery <= 4) {
      for (final tok in rawIntegers) {
        final recovered = _recoverDecimalDot(tok.value, targetDecimalsForRecovery);
        if (recovered != null) {
          final val = double.tryParse(recovered);
          if (val != null && val > 0 && val <= 300) {
            pool.add(
              _RawToken(
                value: recovered,
                numericValue: val,
                decimals: targetDecimalsForRecovery,
                hasUnitM: tok.hasUnitM,
                dotReconstructed: true,
                line: tok.line,
              ),
            );
            continue;
          }
        }
        rejectedNumericLines.add(tok.line);
      }
    } else {
      for (final tok in rawIntegers) {
        rejectedNumericLines.add(tok.line);
      }
    }

    if (pool.isEmpty) {
      final fallbackBounds = _computeSuggestedCropBounds(
        lines: lines,
        safeW: safeW,
        safeH: safeH,
        softKeyTopY: softKeyTopY,
        statusBottomY: statusBottomY,
        anchorLine: null,
      );
      return DistoOcrParseResult(
        value: null,
        confidence: 0.0,
        highConfidence: false,
        needsFallback: true,
        expectedDecimals: expectedDecimals,
        suggestedCropBounds: fallbackBounds,
      );
    }

    // 7. Compute font-height & vertical geometry metrics inside the pool.
    double maxHeight = 1.0;
    double maxCenterY = 0.0;
    double minCenterY = double.infinity;
    final heights = <double>[];
    for (final t in pool) {
      final h = t.line.height;
      final cy = t.line.centerY;
      if (h > maxHeight) maxHeight = h;
      if (cy > maxCenterY) maxCenterY = cy;
      if (cy < minCenterY) minCenterY = cy;
      heights.add(h);
    }
    heights.sort();

    final lcdTop = statusBottomY ?? math.max(0.0, minCenterY - maxHeight * 2.5);
    final lcdBottom = softKeyTopY ?? math.min(safeH, maxCenterY + maxHeight * 0.8);
    final lcdSpan = math.max(1.0, lcdBottom - lcdTop);

    // 8. Score each candidate using DISTO D5 visual dominance invariants.
    final ranked = <DistoOcrCandidate>[];
    for (final tok in pool) {
      final h = tok.line.height;
      final cy = tok.line.centerY;
      final heightRatio = (h / maxHeight).clamp(0.0, 1.0);
      final verticalPos = ((cy - lcdTop) / lcdSpan).clamp(0.0, 1.0);

      // Compare against median height of *other* valid rows.
      final othersH = pool
          .where((o) => !identical(o, tok))
          .map((o) => o.line.height)
          .toList()
        ..sort();
      final isTallest = h >= maxHeight * 0.96;
      final isBottomMost = cy >= maxCenterY - maxHeight * 0.20;
      final isDominantFont = othersH.isNotEmpty &&
          h >= _median(othersH) * (model == DistoModel.d5 ? 1.18 : 1.12);

      double decimalBonus = 0.0;
      if (tok.dotReconstructed) {
        decimalBonus = 0.12;
      } else if (model == DistoModel.classic) {
        if (tok.decimals == 3) {
          decimalBonus = 0.25;
        } else if (tok.decimals == 2) {
          decimalBonus = 0.08;
        } else if (tok.decimals == 4) {
          // Classic displays strictly 3 decimals; a 4th digit is likely OCR noise.
          decimalBonus = 0.04;
        } else if (tok.decimals == 1) {
          decimalBonus = 0.02;
        }
      } else if (tok.decimals >= 3 && tok.decimals <= 4) {
        decimalBonus = 0.25;
      } else if (tok.decimals == 2) {
        decimalBonus = 0.10;
      } else if (tok.decimals == 1) {
        decimalBonus = 0.02;
      }

      final unitBonus = tok.hasUnitM ? 0.14 : 0.0;
      final precisionMatchBonus = (expectedDecimals != null &&
              tok.decimals == expectedDecimals &&
              !tok.dotReconstructed)
          ? 0.10
          : 0.0;
      final dominanceBonus = isDominantFont ? 0.20 : 0.0;
      final bottomBonus = isBottomMost ? 0.20 : 0.0;

      final score = 0.40 * heightRatio +
          0.30 * verticalPos +
          decimalBonus +
          unitBonus +
          precisionMatchBonus +
          dominanceBonus +
          bottomBonus;

      // Normalized confidence in [0..1]
      double conf = (score / 1.49).clamp(0.0, 1.0);
      if (tok.dotReconstructed) conf = math.min(conf, 0.72);
      if (expectedDecimals != null &&
          expectedDecimals >= 3 &&
          tok.decimals != expectedDecimals) {
        conf = math.min(conf, 0.65);
      }
      if (!isBottomMost && pool.length >= 2) {
        conf = math.min(conf, 0.60);
      }
      if (!isTallest && pool.length >= 2) {
        conf = math.min(conf, 0.62);
      }

      ranked.add(
        DistoOcrCandidate(
          value: tok.value,
          numericValue: tok.numericValue,
          decimals: tok.decimals,
          score: score,
          confidence: conf,
          hasUnitM: tok.hasUnitM,
          dotReconstructed: tok.dotReconstructed,
          line: tok.line.toOcrLine(),
        ),
      );
    }

    ranked.sort((a, b) => b.score.compareTo(a.score));
    final winner = ranked.first;

    // 9. Fast-exit gate: skip Pass 2 crop+re-OCR whenever Pass 1 is unambiguous!
    final agreesWithHistoryPrecision = expectedDecimals == null ||
        winner.decimals == expectedDecimals ||
        expectedDecimals < 3;
    final hasValidRange = winner.numericValue > 0 && winner.numericValue <= 300;
    final winnerIsExplicitDecimal = !winner.dotReconstructed &&
        (model == DistoModel.classic
            ? winner.decimals == 3
            : (winner.decimals >= 3 && winner.decimals <= 4));
    final isBottomAndTallest = pool.length == 1 ||
        (winner.line.centerY >= maxCenterY - maxHeight * 0.20 &&
            winner.line.height >= maxHeight * 0.96);

    final blockedByRejectedBottomLine = rejectedNumericLines.any(
      (rl) =>
          rl.centerY > winner.line.centerY + winner.line.height * 0.25 ||
          rl.height > winner.line.height * 1.15,
    );

    final highConfidence = hasValidRange &&
        winnerIsExplicitDecimal &&
        agreesWithHistoryPrecision &&
        isBottomAndTallest &&
        !blockedByRejectedBottomLine &&
        winner.confidence >= 0.76;

    final suggestedCrop = highConfidence
        ? null
        : _computeSuggestedCropBounds(
            lines: lines,
            safeW: safeW,
            safeH: safeH,
            softKeyTopY: softKeyTopY,
            statusBottomY: statusBottomY,
            anchorLine: winner.line,
          );

    return DistoOcrParseResult(
      value: winner.value,
      confidence: winner.confidence,
      highConfidence: highConfidence,
      needsFallback: !highConfidence,
      expectedDecimals: expectedDecimals,
      suggestedCropBounds: suggestedCrop,
      candidates: ranked,
    );
  }

  /// Detects the LCD rectangle inside the black DISTO D5 bezel using fast
  /// downsampled row/column projection. Supports both bright white/light-gray
  /// LCDs and dark-slate white-text D5 measurement displays.
  static DistoLcdBounds? detectLcdBounds(
    Uint8List rgba,
    int width,
    int height,
  ) {
    if (width < 40 || height < 40 || rgba.length < width * height * 4) {
      return null;
    }

    final step = math.max(1, math.min(width, height) ~/ 160);
    final gw = (width + step - 1) ~/ step;
    final gh = (height + step - 1) ~/ step;

    DistoLcdBounds? scanWithPredicate(
      bool Function(int idx) pred, {
      required double minRowFrac,
      required double minHeightFrac,
      required double minColFrac,
      required double minWidthFrac,
    }) {
      final rowHits = List<int>.filled(gh, 0);
      for (int gy = 0; gy < gh; gy++) {
        final y = math.min(height - 1, gy * step);
        final rowOffset = y * width * 4;
        int cnt = 0;
        for (int gx = 0; gx < gw; gx++) {
          final x = math.min(width - 1, gx * step);
          if (pred(rowOffset + x * 4)) cnt++;
        }
        rowHits[gy] = cnt;
      }

      final ySpan = _longestSpanAbove(rowHits, (gw * minRowFrac).round());
      if (ySpan.$2 - ySpan.$1 < (gh * minHeightFrac).round()) return null;

      final colHits = List<int>.filled(gw, 0);
      for (int gy = ySpan.$1; gy < ySpan.$2; gy++) {
        final y = math.min(height - 1, gy * step);
        final rowOffset = y * width * 4;
        for (int gx = 0; gx < gw; gx++) {
          final x = math.min(width - 1, gx * step);
          if (pred(rowOffset + x * 4)) colHits[gx]++;
        }
      }

      final lcdGh = math.max(1, ySpan.$2 - ySpan.$1);
      final xSpan =
          _longestSpanAbove(colHits, (lcdGh * minColFrac).round());
      if (xSpan.$2 - xSpan.$1 < (gw * minWidthFrac).round()) return null;

      return DistoLcdBounds(
        left: (xSpan.$1 * step / width).clamp(0.0, 1.0),
        top: (ySpan.$1 * step / height).clamp(0.0, 1.0),
        right: (xSpan.$2 * step / width).clamp(0.0, 1.0),
        bottom: (ySpan.$2 * step / height).clamp(0.0, 1.0),
      );
    }

    bool isBrightLcdBg(int idx) {
      final r = rgba[idx];
      final g = rgba[idx + 1];
      final b = rgba[idx + 2];
      final lum = 0.299 * r + 0.587 * g + 0.114 * b;
      final maxC = math.max(r, math.max(g, b));
      final minC = math.min(r, math.min(g, b));
      final sat = maxC - minC;
      return lum > 168 && sat < 58;
    }

    final bright = scanWithPredicate(
      isBrightLcdBg,
      minRowFrac: 0.28,
      minHeightFrac: 0.18,
      minColFrac: 0.45,
      minWidthFrac: 0.20,
    );
    if (bright != null) return bright;

    // Fallback for dark-slate Leica DISTO D5 LCDs (bright top bar + dark-gray
    // measurement panel surrounded by black/yellow bezel and colorful surroundings).
    bool isDarkThemeD5Lcd(int idx) {
      final r = rgba[idx];
      final g = rgba[idx + 1];
      final b = rgba[idx + 2];
      final lum = 0.299 * r + 0.587 * g + 0.114 * b;
      final maxC = math.max(r, math.max(g, b));
      final minC = math.min(r, math.min(g, b));
      final sat = maxC - minC;
      return lum >= 50 && lum <= 248 && sat <= 34;
    }

    return scanWithPredicate(
      isDarkThemeD5Lcd,
      minRowFrac: 0.24,
      minHeightFrac: 0.18,
      minColFrac: 0.45,
      minWidthFrac: 0.20,
    );
  }

  /// Detects the muted olive-green monochrome reflective LCD rectangle on
  /// Leica DISTO Classic devices (e.g. R~99, G~117, B~100) while ignoring the
  /// bright white keypad underneath.
  static DistoLcdBounds? detectClassicLcdBounds(
    Uint8List rgba,
    int width,
    int height,
  ) {
    if (width < 40 || height < 40 || rgba.length < width * height * 4) {
      return null;
    }

    final step = math.max(1, math.min(width, height) ~/ 160);
    final gw = (width + step - 1) ~/ step;
    final gh = (height + step - 1) ~/ step;
    final rowOlive = List<int>.filled(gh, 0);

    bool isOliveLcdBg(int idx) {
      final r = rgba[idx];
      final g = rgba[idx + 1];
      final b = rgba[idx + 2];
      final lum = 0.299 * r + 0.587 * g + 0.114 * b;
      final greenExcess = g - (r + b) * 0.5;
      final maxC = math.max(r, math.max(g, b));
      final minC = math.min(r, math.min(g, b));
      final sat = maxC - minC;
      return lum >= 42 &&
          lum <= 215 &&
          g >= r + 3 &&
          g >= b + 2 &&
          greenExcess >= 6 &&
          sat <= 78;
    }

    for (int gy = 0; gy < gh; gy++) {
      final y = math.min(height - 1, gy * step);
      final rowOffset = y * width * 4;
      int cnt = 0;
      for (int gx = 0; gx < gw; gx++) {
        final x = math.min(width - 1, gx * step);
        if (isOliveLcdBg(rowOffset + x * 4)) cnt++;
      }
      rowOlive[gy] = cnt;
    }

    final ySpan = _longestSpanAbove(rowOlive, math.max(6, (gw * 0.14).round()));
    if (ySpan.$2 - ySpan.$1 < math.max(8, (gh * 0.09).round())) return null;

    final colOlive = List<int>.filled(gw, 0);
    for (int gy = ySpan.$1; gy < ySpan.$2; gy++) {
      final y = math.min(height - 1, gy * step);
      final rowOffset = y * width * 4;
      for (int gx = 0; gx < gw; gx++) {
        final x = math.min(width - 1, gx * step);
        if (isOliveLcdBg(rowOffset + x * 4)) colOlive[gx]++;
      }
    }

    final lcdGh = math.max(1, ySpan.$2 - ySpan.$1);
    final xSpan =
        _longestSpanAbove(colOlive, math.max(4, (lcdGh * 0.40).round()));
    if (xSpan.$2 - xSpan.$1 < math.max(8, (gw * 0.12).round())) return null;

    return DistoLcdBounds(
      left: (xSpan.$1 * step / width).clamp(0.0, 1.0),
      top: (ySpan.$1 * step / height).clamp(0.0, 1.0),
      right: (xSpan.$2 * step / width).clamp(0.0, 1.0),
      bottom: (ySpan.$2 * step / height).clamp(0.0, 1.0),
    );
  }

  /// Fast contrast enhancement tailored per display technology before Pass 2/3 OCR:
  /// - **DISTO D5**: Grayscale percentile stretch (p5..p95) removes glare and
  ///   blue LCD tint; automatically inverts dark-background LCDs (white digits
  ///   on slate gray) into black digits on white to match ML Kit training & the
  ///   white quiet zone border.
  /// - **DISTO Classic**: Green-channel extraction + fast row-background
  ///   illumination flattening + strong p5..p95 stretch expands the ~45-level
  ///   olive reflective LCD haze into crisp black 7-segment digits on white.
  static Uint8List enhanceCropRgba(
    Uint8List rgba,
    int width,
    int height,
    DistoModel model, {
    double? contrastOverride,
  }) {
    final totalPixels = width * height;
    if (totalPixels == 0 || rgba.length < totalPixels * 4) return rgba;

    final hist = List<int>.filled(256, 0);
    final out = Uint8List(rgba.length);
    final signal = Uint8List(totalPixels);

    if (model == DistoModel.classic) {
      // Extract green channel (cleanest contrast on olive reflective LCD).
      final rowBg = List<double>.filled(height, 128.0);
      double globalSum = 0.0;
      for (int y = 0; y < height; y++) {
        final ro = y * width;
        final rowHist = <int>[];
        final stepX = math.max(1, width ~/ 64);
        for (int x = 0; x < width; x += stepX) {
          rowHist.add(rgba[(ro + x) * 4 + 1]);
        }
        rowHist.sort();
        // 80th percentile approximates local olive LCD background even when
        // dark 7-segment bars cross the row.
        final bg = rowHist.isEmpty
            ? 128.0
            : rowHist[(rowHist.length * 0.80).floor().clamp(0, rowHist.length - 1)]
                .toDouble();
        rowBg[y] = math.max(24.0, bg);
        globalSum += rowBg[y];
      }
      final globalBg = math.max(24.0, globalSum / height);

      for (int y = 0; y < height; y++) {
        final scale = globalBg / rowBg[y];
        final ro = y * width;
        for (int x = 0; x < width; x++) {
          final p = ro + x;
          final gVal = rgba[p * 4 + 1];
          final flat = (gVal * scale).round().clamp(0, 255);
          signal[p] = flat;
          hist[flat]++;
        }
      }
    } else {
      for (int p = 0; p < totalPixels; p++) {
        final i = p * 4;
        final lum =
            (0.299 * rgba[i] + 0.587 * rgba[i + 1] + 0.114 * rgba[i + 2])
                .round()
                .clamp(0, 255);
        signal[p] = lum;
        hist[lum]++;
      }
    }

    // Compute 5th, 50th (median), and 95th percentile for glare/theme-aware stretching.
    int lowCut = 0;
    int medianLum = 128;
    int highCut = 255;
    int acc = 0;
    final lowTarget = (totalPixels * 0.05).round();
    final midTarget = (totalPixels * 0.50).round();
    final highTarget = (totalPixels * 0.95).round();
    bool gotLow = false;
    bool gotMid = false;
    for (int v = 0; v < 256; v++) {
      acc += hist[v];
      if (!gotLow && acc >= lowTarget) {
        lowCut = v;
        gotLow = true;
      }
      if (!gotMid && acc >= midTarget) {
        medianLum = v;
        gotMid = true;
      }
      if (acc >= highTarget) {
        highCut = v;
        break;
      }
    }

    final invertDarkBg = model == DistoModel.d5 && medianLum < 128;
    final range = math.max(20, highCut - lowCut).toDouble();
    final contrast =
        contrastOverride ?? (model == DistoModel.classic ? 1.85 : 1.52);

    for (int p = 0; p < totalPixels; p++) {
      final i = p * 4;
      final norm = ((signal[p] - lowCut) / range).clamp(0.0, 1.0);
      final boosted = (((norm - 0.5) * contrast) + 0.5).clamp(0.0, 1.0);
      final rawG = (boosted * 255.0).round();
      final g = invertDarkBg ? (255 - rawG) : rawG;
      out[i] = g;
      out[i + 1] = g;
      out[i + 2] = g;
      out[i + 3] = 255;
    }
    return out;
  }

  static (int, int) _longestSpanAbove(List<int> arr, int threshold) {
    int bestStart = 0;
    int bestEnd = 0;
    int? curStart;
    for (int i = 0; i < arr.length; i++) {
      if (arr[i] >= threshold) {
        curStart ??= i;
      } else if (curStart != null) {
        if (i - curStart > bestEnd - bestStart) {
          bestStart = curStart;
          bestEnd = i;
        }
        curStart = null;
      }
    }
    if (curStart != null && arr.length - curStart > bestEnd - bestStart) {
      bestStart = curStart;
      bestEnd = arr.length;
    }
    return (bestStart, bestEnd);
  }

  static List<_MergedLine> _mergeStandaloneUnitM(List<OcrTextLine> lines) {
    final sorted = [...lines]..sort((a, b) => a.left.compareTo(b.left));
    final consumed = List<bool>.filled(sorted.length, false);
    final merged = <_MergedLine>[];

    bool looksLikeNumericPrefix(String raw) {
      final t = raw.trim();
      if (t.isEmpty) return false;
      if (_clockRe.hasMatch(t) ||
          _degreeRe.hasMatch(t) ||
          _negativeTiltRe.hasMatch(t) ||
          _bezelNoiseRe.hasMatch(t) ||
          _navGlyphRe.hasMatch(t) ||
          _standaloneUnitMRe.hasMatch(t)) {
        return false;
      }
      return RegExp(r'[0-9]').hasMatch(t);
    }

    for (int i = 0; i < sorted.length; i++) {
      if (consumed[i]) continue;
      final base = sorted[i];
      if (_standaloneUnitMRe.hasMatch(base.text.trim())) {
        continue;
      }

      var curText = base.text;
      var curLeft = base.left;
      var curTop = base.top;
      var curRight = base.right;
      var curBottom = base.bottom;
      var hasUnitM = _trailingUnitMRe.hasMatch(curText.trim());

      if (looksLikeNumericPrefix(curText)) {
        bool extended = true;
        while (extended) {
          extended = false;
          final curH = math.max(1.0, curBottom - curTop);
          final curCy = (curTop + curBottom) * 0.5;
          for (int j = 0; j < sorted.length; j++) {
            if (j == i || consumed[j]) continue;
            final cand = sorted[j];
            final candClean = cand.text.trim();
            if (candClean.isEmpty) continue;
            if (_clockRe.hasMatch(candClean) ||
                _degreeRe.hasMatch(candClean) ||
                _bezelNoiseRe.hasMatch(candClean)) {
              continue;
            }

            final isUnit = _standaloneUnitMRe.hasMatch(candClean);
            final isDigitTail = !isUnit &&
                !hasUnitM &&
                _trailingDigitTailRe.hasMatch(candClean) &&
                !_navGlyphRe.hasMatch(candClean);
            if (!isUnit && !isDigitTail) continue;

            final maxH = math.max(curH, cand.height);
            final minH = math.min(curH, cand.height);
            final dx = cand.left - curRight;
            final dy = (cand.centerY - curCy).abs();
            final verticalOverlap =
                math.min(curBottom, cand.bottom) > math.max(curTop, cand.top) - minH * 0.15;
            final maxDx = isUnit ? maxH * 2.2 : maxH * 1.4;
            final maxDy = maxH * 0.55;

            if (dx >= -minH * 0.35 && dx <= maxDx && dy <= maxDy && verticalOverlap) {
              consumed[j] = true;
              if (isUnit) {
                hasUnitM = true;
              } else {
                curText = '${curText.trimRight()}$candClean';
                if (_trailingUnitMRe.hasMatch(candClean)) {
                  hasUnitM = true;
                }
              }
              curLeft = math.min(curLeft, cand.left);
              curRight = math.max(curRight, cand.right);
              curTop = math.min(curTop, cand.top);
              curBottom = math.max(curBottom, cand.bottom);
              extended = true;
              break;
            }
          }
        }
      }

      merged.add(
        _MergedLine(
          text: curText,
          left: curLeft,
          top: curTop,
          right: curRight,
          bottom: curBottom,
          hasUnitM: hasUnitM,
        ),
      );
    }
    return merged;
  }

  static bool _hasHeavyAlphaNoise(String raw, DistoModel model) {
    // Allow OCR lookalike glyphs that normalize to digits plus decimal/space.
    final re = model == DistoModel.classic
        ? RegExp(r'[^0-9OoQDUlI|!SsBZzGgq.,·•\s]')
        : RegExp(r'[^0-9OoQDIl|SsBZzGgq.,·•\s]');
    final disallowed = re.allMatches(raw).length;
    return disallowed >= 2;
  }

  static String _normalizeNumericChars(String raw, DistoModel model) {
    final buf = StringBuffer();
    for (int i = 0; i < raw.length; i++) {
      final ch = raw[i];
      switch (ch) {
        case ',':
        case '·':
        case '•':
          buf.write('.');
          break;
        case 'O':
        case 'o':
        case 'Q':
        case 'D':
          buf.write('0');
          break;
        case 'U':
          buf.write(model == DistoModel.classic ? '0' : ch);
          break;
        case 'I':
        case 'l':
        case '|':
          buf.write('1');
          break;
        case '!':
          buf.write(model == DistoModel.classic ? '1' : ch);
          break;
        case 'S':
        case 's':
          buf.write('5');
          break;
        case 'B':
          buf.write('8');
          break;
        case 'Z':
        case 'z':
          buf.write('2');
          break;
        case 'G':
          buf.write('6');
          break;
        case 'g':
        case 'q':
          buf.write('9');
          break;
        default:
          buf.write(ch);
      }
    }
    return buf
        .toString()
        .replaceAllMapped(
          RegExp(r'(\d)\s*\.\s*(\d)'),
          (m) => '${m[1]}.${m[2]}',
        )
        .replaceAll(RegExp(r'\s+'), '')
        .trim();
  }

  static int? _inferExpectedDecimals(List<_RawToken> decimals) {
    if (decimals.isEmpty) return null;
    final counts = <int, int>{};
    for (final d in decimals) {
      if (d.decimals >= 2 && d.decimals <= 4) {
        counts[d.decimals] = (counts[d.decimals] ?? 0) + 1;
      }
    }
    if (counts.isEmpty) return null;

    int? bestDec;
    int bestCount = 0;
    counts.forEach((dec, cnt) {
      if (cnt > bestCount || (cnt == bestCount && (bestDec == null || dec > bestDec!))) {
        bestDec = dec;
        bestCount = cnt;
      }
    });
    // Require at least 2 agreeing rows, or a single row with 3/4 decimals.
    if (bestCount >= 2 ||
        ((bestDec == 3 || bestDec == 4) && decimals.length <= 2)) {
      return bestDec;
    }
    return null;
  }

  static String? _recoverDecimalDot(String digits, int decimals) {
    if (digits.length <= decimals) return null;
    final intLen = digits.length - decimals;
    if (intLen < 1 || intLen > 3) return null;
    return '${digits.substring(0, intLen)}.${digits.substring(intLen)}';
  }

  static double _median(List<double> sorted) {
    if (sorted.isEmpty) return 1.0;
    final mid = sorted.length ~/ 2;
    if (sorted.length.isOdd) return sorted[mid];
    return (sorted[mid - 1] + sorted[mid]) * 0.5;
  }

  static DistoLcdBounds? _computeSuggestedCropBounds({
    required List<OcrTextLine> lines,
    required double safeW,
    required double safeH,
    required double? softKeyTopY,
    required double? statusBottomY,
    required OcrTextLine? anchorLine,
  }) {
    if (anchorLine != null) {
      // Generous right padding ensures any missed/split 3rd decimal digit
      // and trailing `m` stay comfortably inside the Pass 2 crop.
      final padLeft = math.max(anchorLine.width * 0.22, anchorLine.height * 0.70);
      final padRight = math.max(anchorLine.width * 0.55, anchorLine.height * 1.85);
      final padY = anchorLine.height * 0.42;
      final top = math.max(statusBottomY ?? 0.0, anchorLine.top - padY);
      final bottom = math.min(softKeyTopY ?? safeH, anchorLine.bottom + padY);
      if (bottom > top + 12) {
        return DistoLcdBounds(
          left: ((anchorLine.left - padLeft) / safeW).clamp(0.0, 0.90),
          top: (top / safeH).clamp(0.0, 0.90),
          right: ((anchorLine.right + padRight) / safeW).clamp(0.10, 1.0),
          bottom: (bottom / safeH).clamp(0.10, 1.0),
        );
      }
    }

    if (statusBottomY != null && softKeyTopY != null && softKeyTopY > statusBottomY) {
      final span = softKeyTopY - statusBottomY;
      final y0 = (statusBottomY + span * 0.55) / safeH;
      final y1 = softKeyTopY / safeH;
      if (y1 - y0 >= 0.08) {
        return DistoLcdBounds(
          left: 0.08,
          top: y0.clamp(0.0, 0.92),
          right: 0.92,
          bottom: y1.clamp(0.08, 1.0),
        );
      }
    }
    return null;
  }
}

class _RawToken {
  final String value;
  final double numericValue;
  final int decimals;
  final bool hasUnitM;
  final bool dotReconstructed;
  final _MergedLine line;

  const _RawToken({
    required this.value,
    required this.numericValue,
    required this.decimals,
    required this.hasUnitM,
    required this.dotReconstructed,
    required this.line,
  });
}
