import 'dart:typed_data';
import 'package:flutter_test/flutter_test.dart';
import 'package:rilievo_disto/models/survey_models.dart';
import 'package:rilievo_disto/services/disto_ocr_parser.dart';

void main() {
  group('DistoOcrParser - Leica DISTO D5 real captures', () {
    test('extracts 2.800 from tilted D5 capture with clock/angle/history/bezel', () {
      const lines = [
        OcrTextLine(text: 'Leica', left: 370, top: 130, right: 560, bottom: 205),
        OcrTextLine(text: '12:24', left: 260, top: 280, right: 350, bottom: 315),
        OcrTextLine(text: '5.30°', left: 495, top: 300, right: 585, bottom: 332),
        OcrTextLine(text: '1.480 m', left: 420, top: 375, right: 645, bottom: 440),
        OcrTextLine(text: '1.550 m', left: 405, top: 470, right: 630, bottom: 535),
        OcrTextLine(text: '1.650 m', left: 390, top: 565, right: 615, bottom: 630),
        OcrTextLine(text: '2.800 m', left: 270, top: 690, right: 615, bottom: 792),
        OcrTextLine(text: '<', left: 195, top: 825, right: 245, bottom: 870),
        OcrTextLine(text: 'DIST', left: 335, top: 845, right: 410, bottom: 882),
        OcrTextLine(text: '>', left: 505, top: 830, right: 550, bottom: 875),
        OcrTextLine(text: 'DISTO™ D5', left: 215, top: 925, right: 470, bottom: 980),
        OcrTextLine(text: 'ON', left: 270, top: 1085, right: 335, bottom: 1120),
      ];

      final res = DistoOcrParser.parse(
        lines,
        imageWidth: 864,
        imageHeight: 1152,
        model: DistoModel.d5,
      );

      expect(res.value, '2.800');
      expect(res.highConfidence, isTrue);
      expect(res.needsFallback, isFalse);
      expect(res.expectedDecimals, 3);
    });

    test('extracts 12.4568 (4 decimals) without truncating last digit', () {
      const lines = [
        OcrTextLine(text: 'Leica', left: 345, top: 135, right: 545, bottom: 215),
        OcrTextLine(text: '10:45', left: 190, top: 280, right: 280, bottom: 325),
        OcrTextLine(text: '0.0°', left: 495, top: 295, right: 565, bottom: 335),
        OcrTextLine(text: '1.4825 m', left: 380, top: 380, right: 655, bottom: 452),
        OcrTextLine(text: '2.3500 m', left: 365, top: 495, right: 650, bottom: 572),
        OcrTextLine(text: '3.1275 m', left: 355, top: 610, right: 645, bottom: 687),
        OcrTextLine(text: '12.4568 m', left: 195, top: 735, right: 655, bottom: 851),
        OcrTextLine(text: '<', left: 205, top: 895, right: 245, bottom: 935),
        OcrTextLine(text: 'DIST', left: 365, top: 905, right: 430, bottom: 938),
        OcrTextLine(text: '>', left: 550, top: 898, right: 590, bottom: 936),
        OcrTextLine(text: 'DISTO™ D5', left: 270, top: 995, right: 510, bottom: 1050),
      ];

      final res = DistoOcrParser.parse(
        lines,
        imageWidth: 864,
        imageHeight: 1152,
        model: DistoModel.d5,
      );

      expect(res.value, '12.4568');
      expect(res.highConfidence, isTrue);
      expect(res.needsFallback, isFalse);
      expect(res.expectedDecimals, 4);
    });

    test('extracts 100.000 (3 integer + 3 decimal digits)', () {
      const lines = [
        OcrTextLine(text: '14:15', left: 195, top: 275, right: 275, bottom: 315),
        OcrTextLine(text: '0.5°', left: 490, top: 280, right: 560, bottom: 318),
        OcrTextLine(text: '98.450 m', left: 380, top: 375, right: 665, bottom: 442),
        OcrTextLine(text: '102.315 m', left: 335, top: 485, right: 660, bottom: 553),
        OcrTextLine(text: '105.880 m', left: 335, top: 600, right: 655, bottom: 668),
        OcrTextLine(text: '100.000 m', left: 225, top: 720, right: 665, bottom: 815),
        OcrTextLine(text: 'DIST', left: 385, top: 870, right: 445, bottom: 905),
        OcrTextLine(text: 'DISTO™ D5', left: 300, top: 965, right: 535, bottom: 1020),
      ];

      final res = DistoOcrParser.parse(
        lines,
        imageWidth: 864,
        imageHeight: 1152,
        model: DistoModel.d5,
      );

      expect(res.value, '100.000');
      expect(res.highConfidence, isTrue);
      expect(res.needsFallback, isFalse);
      expect(res.expectedDecimals, 3);
    });

    test('recovers missing decimal dot using history precision and triggers fallback check', () {
      const lines3Dec = [
        OcrTextLine(text: '98.450 m', left: 380, top: 375, right: 665, bottom: 442),
        OcrTextLine(text: '102.315 m', left: 335, top: 485, right: 660, bottom: 553),
        OcrTextLine(text: '105.880 m', left: 335, top: 600, right: 655, bottom: 668),
        OcrTextLine(text: '100000 m', left: 225, top: 720, right: 665, bottom: 815),
      ];

      final res3 = DistoOcrParser.parse(
        lines3Dec,
        imageWidth: 864,
        imageHeight: 1152,
        model: DistoModel.d5,
      );
      expect(res3.value, '100.000');
      expect(res3.highConfidence, isFalse);
      expect(res3.needsFallback, isTrue);

      const lines4Dec = [
        OcrTextLine(text: '1.4825 m', left: 380, top: 380, right: 655, bottom: 452),
        OcrTextLine(text: '2.3500 m', left: 365, top: 495, right: 650, bottom: 572),
        OcrTextLine(text: '124568 m', left: 195, top: 735, right: 655, bottom: 851),
      ];

      final res4 = DistoOcrParser.parse(
        lines4Dec,
        imageWidth: 864,
        imageHeight: 1152,
        model: DistoModel.d5,
      );
      expect(res4.value, '12.4568');
      expect(res4.highConfidence, isFalse);
      expect(res4.needsFallback, isTrue);

      const linesSmall = [
        OcrTextLine(text: '1.480 m', left: 420, top: 375, right: 645, bottom: 440),
        OcrTextLine(text: '1.550 m', left: 405, top: 470, right: 630, bottom: 535),
        OcrTextLine(text: '2800 m', left: 270, top: 690, right: 615, bottom: 792),
      ];

      final resSmall = DistoOcrParser.parse(
        linesSmall,
        imageWidth: 864,
        imageHeight: 1152,
        model: DistoModel.d5,
      );
      expect(resSmall.value, '2.800');
      expect(resSmall.needsFallback, isTrue);
    });

    test('normalizes OCR lookalike glyphs, commas, and spaced dots', () {
      const lines = [
        OcrTextLine(text: '98.450 m', left: 380, top: 375, right: 665, bottom: 442),
        OcrTextLine(text: '102.315 m', left: 335, top: 485, right: 660, bottom: 553),
        OcrTextLine(text: 'lOO,OO0m', left: 225, top: 720, right: 665, bottom: 815),
      ];
      expect(
        DistoOcrParser.parse(lines, imageWidth: 864, imageHeight: 1152).value,
        '100.000',
      );

      const lines2 = [
        OcrTextLine(text: '1.480 m', left: 420, top: 375, right: 645, bottom: 440),
        OcrTextLine(text: '2.8OO rn', left: 270, top: 690, right: 615, bottom: 792),
      ];
      expect(
        DistoOcrParser.parse(lines2, imageWidth: 864, imageHeight: 1152).value,
        '2.800',
      );

      const lines3 = [
        OcrTextLine(text: '1.4825 m', left: 380, top: 380, right: 655, bottom: 452),
        OcrTextLine(text: '12 . 4568 m', left: 195, top: 735, right: 655, bottom: 851),
      ];
      expect(
        DistoOcrParser.parse(lines3, imageWidth: 864, imageHeight: 1152).value,
        '12.4568',
      );
    });

    test('flags glare-truncated reading as needsFallback when history has 4 decimals', () {
      const lines = [
        OcrTextLine(text: '1.4825 m', left: 380, top: 380, right: 655, bottom: 452),
        OcrTextLine(text: '2.3500 m', left: 365, top: 495, right: 650, bottom: 572),
        OcrTextLine(text: '3.1275 m', left: 355, top: 610, right: 645, bottom: 687),
        OcrTextLine(text: '12.456 m', left: 195, top: 735, right: 620, bottom: 851),
      ];

      final res = DistoOcrParser.parse(
        lines,
        imageWidth: 864,
        imageHeight: 1152,
        model: DistoModel.d5,
      );

      expect(res.expectedDecimals, 4);
      expect(res.highConfidence, isFalse);
      expect(res.needsFallback, isTrue);
      expect(res.suggestedCropBounds, isNotNull);
    });

    test('merges standalone unit m token sitting on same baseline', () {
      const lines = [
        OcrTextLine(text: '1.480', left: 420, top: 375, right: 590, bottom: 440),
        OcrTextLine(text: 'm', left: 605, top: 400, right: 645, bottom: 438),
        OcrTextLine(text: '12.4568', left: 195, top: 735, right: 590, bottom: 851),
        OcrTextLine(text: 'm', left: 608, top: 790, right: 655, bottom: 848),
      ];

      final res = DistoOcrParser.parse(
        lines,
        imageWidth: 864,
        imageHeight: 1152,
        model: DistoModel.d5,
      );

      expect(res.value, '12.4568');
      expect(res.candidates.first.hasUnitM, isTrue);
      expect(res.highConfidence, isTrue);
    });

    test('handles single reading without history rows', () {
      const lines = [
        OcrTextLine(text: '100.000 m', left: 80, top: 40, right: 420, bottom: 150),
      ];

      final res = DistoOcrParser.parse(
        lines,
        imageWidth: 500,
        imageHeight: 200,
        model: DistoModel.d5,
      );

      expect(res.value, '100.000');
      expect(res.highConfidence, isTrue);
      expect(res.needsFallback, isFalse);
    });

    test('detectLcdBounds locates bright neutral LCD rectangle inside dark bezel', () {
      const w = 200;
      const h = 260;
      final rgba = Uint8List(w * h * 4);
      for (int y = 0; y < h; y++) {
        for (int x = 0; x < w; x++) {
          final i = (y * w + x) * 4;
          final inside = x >= 40 && x < 160 && y >= 65 && y < 220;
          final v = inside ? 225 : 28;
          rgba[i] = v;
          rgba[i + 1] = v;
          rgba[i + 2] = v;
          rgba[i + 3] = 255;
        }
      }

      final bounds = DistoOcrParser.detectLcdBounds(rgba, w, h);
      expect(bounds, isNotNull);
      expect(bounds!.left, inInclusiveRange(0.18, 0.23));
      expect(bounds.right, inInclusiveRange(0.77, 0.83));
      expect(bounds.top, inInclusiveRange(0.23, 0.28));
      expect(bounds.bottom, inInclusiveRange(0.82, 0.87));

      final band = bounds.activeReadingBand;
      expect(band.top, greaterThan(0.55));
      expect(band.bottom, lessThanOrEqualTo(0.90));
    });

    test('extractNumericMeasureFromText preserves 4 decimals and 3 integer digits', () {
      expect(extractNumericMeasureFromText('12.4568 m'), '12.4568');
      expect(extractNumericMeasureFromText('100,000 m'), '100.000');
      expect(extractNumericMeasureFromText('2 . 800 m'), '2.800');
    });

    test('noisy 5-decimal bottom line prevents false highConfidence on history row', () {
      const lines = [
        OcrTextLine(text: '1.480 m', left: 420, top: 375, right: 645, bottom: 440),
        OcrTextLine(text: '99.12345', left: 200, top: 700, right: 600, bottom: 790),
      ];

      final res = DistoOcrParser.parse(
        lines,
        imageWidth: 864,
        imageHeight: 1152,
        model: DistoModel.d5,
      );

      expect(res.highConfidence, isFalse);
      expect(res.needsFallback, isTrue);
    });

    test('extracts 4.259 from dark-theme D5 capture with negative tilt and flush m', () {
      const lines = [
        OcrTextLine(text: 'Leica', left: 310, top: 200, right: 440, bottom: 245),
        OcrTextLine(text: '- 0.4°', left: 465, top: 260, right: 560, bottom: 292),
        OcrTextLine(text: '4.266m', left: 390, top: 380, right: 560, bottom: 422),
        OcrTextLine(text: '7.797m', left: 390, top: 432, right: 560, bottom: 472),
        OcrTextLine(text: '4.259m', left: 335, top: 495, right: 555, bottom: 548),
        OcrTextLine(text: 'DISTO™ D5', left: 265, top: 575, right: 475, bottom: 615),
        OcrTextLine(text: 'ON', left: 325, top: 650, right: 385, bottom: 685),
        OcrTextLine(text: 'DIST', left: 320, top: 685, right: 395, bottom: 715),
        OcrTextLine(text: 'TIMER', left: 465, top: 660, right: 545, bottom: 690),
      ];

      final res = DistoOcrParser.parse(
        lines,
        imageWidth: 900,
        imageHeight: 1600,
        model: DistoModel.d5,
      );

      expect(res.value, '4.259');
      expect(res.expectedDecimals, 3);
      expect(res.highConfidence, isTrue);
      expect(res.needsFallback, isFalse);
    });

    test('merges split 3rd decimal fragment on same baseline (4.25 + 9m and 4.25 + 9 + m)', () {
      const splitTwo = [
        OcrTextLine(text: '4.266m', left: 390, top: 380, right: 560, bottom: 422),
        OcrTextLine(text: '4.25', left: 335, top: 495, right: 455, bottom: 548),
        OcrTextLine(text: '9m', left: 460, top: 496, right: 555, bottom: 548),
      ];
      final resTwo = DistoOcrParser.parse(
        splitTwo,
        imageWidth: 900,
        imageHeight: 1600,
        model: DistoModel.d5,
      );
      expect(resTwo.value, '4.259');
      expect(resTwo.candidates.first.hasUnitM, isTrue);

      const splitThree = [
        OcrTextLine(text: '4.266m', left: 390, top: 380, right: 560, bottom: 422),
        OcrTextLine(text: '4.25', left: 335, top: 495, right: 455, bottom: 548),
        OcrTextLine(text: '9', left: 460, top: 496, right: 505, bottom: 548),
        OcrTextLine(text: 'm', left: 510, top: 515, right: 555, bottom: 548),
      ];
      final resThree = DistoOcrParser.parse(
        splitThree,
        imageWidth: 900,
        imageHeight: 1600,
        model: DistoModel.d5,
      );
      expect(resThree.value, '4.259');
      expect(resThree.candidates.first.hasUnitM, isTrue);
    });

    test('strips mm/rm suffix from valid readings without discarding line', () {
      const lines = [
        OcrTextLine(text: '4.266 m', left: 390, top: 380, right: 560, bottom: 422),
        OcrTextLine(text: '4.259mm', left: 335, top: 495, right: 555, bottom: 548),
      ];
      final res = DistoOcrParser.parse(
        lines,
        imageWidth: 900,
        imageHeight: 1600,
        model: DistoModel.d5,
      );
      expect(res.value, '4.259');
      expect(res.highConfidence, isTrue);
    });

    test('requests Pass 2 with generous right padding when Pass 1 truncates to 2 decimals', () {
      const lines = [
        OcrTextLine(text: '4.266m', left: 390, top: 380, right: 560, bottom: 422),
        OcrTextLine(text: '4.25', left: 335, top: 495, right: 455, bottom: 548),
      ];
      final res = DistoOcrParser.parse(
        lines,
        imageWidth: 900,
        imageHeight: 1600,
        model: DistoModel.d5,
      );
      expect(res.expectedDecimals, 3);
      expect(res.highConfidence, isFalse);
      expect(res.needsFallback, isTrue);
      expect(res.suggestedCropBounds, isNotNull);
      // Right edge must comfortably exceed 455/900=0.505 so digit `9` and `m` stay in crop.
      expect(res.suggestedCropBounds!.right, greaterThan(0.60));
    });

    test('detectLcdBounds and enhanceCropRgba invert dark-theme D5 LCD to black-on-white', () {
      const w = 200;
      const h = 260;
      final rgba = Uint8List(w * h * 4);
      for (int y = 0; y < h; y++) {
        for (int x = 0; x < w; x++) {
          final i = (y * w + x) * 4;
          final inside = x >= 40 && x < 160 && y >= 65 && y < 220;
          final isWhiteDigit =
              inside && x >= 85 && x < 115 && y >= 155 && y < 185;
          final v = isWhiteDigit ? 245 : (inside ? 75 : 22);
          rgba[i] = v;
          rgba[i + 1] = v;
          rgba[i + 2] = isWhiteDigit ? 245 : (inside ? 82 : 24);
          rgba[i + 3] = 255;
        }
      }

      final bounds = DistoOcrParser.detectLcdBounds(rgba, w, h);
      expect(bounds, isNotNull);
      expect(bounds!.left, inInclusiveRange(0.18, 0.23));
      expect(bounds.right, inInclusiveRange(0.77, 0.83));

      // Verify crop enhancement inverts white digits on dark slate to black digits on white.
      const cw = 64;
      const ch = 32;
      final cropRgba = Uint8List(cw * ch * 4);
      for (int y = 0; y < ch; y++) {
        for (int x = 0; x < cw; x++) {
          final i = (y * cw + x) * 4;
          final isDigit = x >= 24 && x < 34 && y >= 8 && y < 24;
          cropRgba[i] = isDigit ? 245 : 74;
          cropRgba[i + 1] = isDigit ? 245 : 80;
          cropRgba[i + 2] = isDigit ? 245 : 86;
          cropRgba[i + 3] = 255;
        }
      }
      final enhanced = DistoOcrParser.enhanceCropRgba(
        cropRgba,
        cw,
        ch,
        DistoModel.d5,
        contrastOverride: 2.35,
      );
      final digitVal = enhanced[(16 * cw + 28) * 4];
      final bgVal = enhanced[(16 * cw + 8) * 4];
      expect(bgVal, greaterThan(220));
      expect(digitVal, lessThan(40));
    });
  });

  group('DistoOcrParser - Leica DISTO Classic', () {
    test('extracts 38.702m while ignoring Leica / keypad / DISTO classic noise', () {
      const lines = [
        OcrTextLine(text: '38.702m', left: 130, top: 76, right: 185, bottom: 94),
        OcrTextLine(text: 'Leica', left: 145, top: 135, right: 168, bottom: 146),
        OcrTextLine(text: '+', left: 128, top: 152, right: 140, bottom: 165),
        OcrTextLine(text: '=', left: 162, top: 175, right: 176, bottom: 188),
        OcrTextLine(text: 'f', left: 129, top: 198, right: 138, bottom: 210),
        OcrTextLine(text: 'DISTO classic', left: 120, top: 218, right: 190, bottom: 232),
      ];

      final res = DistoOcrParser.parse(
        lines,
        imageWidth: 316,
        imageHeight: 316,
        model: DistoModel.classic,
      );

      expect(res.value, '38.702');
      expect(res.highConfidence, isTrue);
      expect(res.needsFallback, isFalse);
    });

    test('extracts 100.000m (3 integer + 3 decimal digits) on Classic', () {
      const lines = [
        OcrTextLine(text: '100.000 m', left: 118, top: 75, right: 188, bottom: 95),
        OcrTextLine(text: 'DISTO classic', left: 120, top: 218, right: 190, bottom: 232),
      ];

      final res = DistoOcrParser.parse(
        lines,
        imageWidth: 316,
        imageHeight: 316,
        model: DistoModel.classic,
      );

      expect(res.value, '100.000');
      expect(res.highConfidence, isTrue);
      expect(res.needsFallback, isFalse);
    });

    test('recovers faint/missing Classic dot (38702m and 38 702 m -> 38.702) and requests Pass 2 check', () {
      const linesNoDot = [
        OcrTextLine(text: '38702m', left: 130, top: 76, right: 185, bottom: 94),
        OcrTextLine(text: 'DISTO classic', left: 120, top: 218, right: 190, bottom: 232),
      ];
      final resNoDot = DistoOcrParser.parse(
        linesNoDot,
        imageWidth: 316,
        imageHeight: 316,
        model: DistoModel.classic,
      );
      expect(resNoDot.value, '38.702');
      expect(resNoDot.highConfidence, isFalse);
      expect(resNoDot.needsFallback, isTrue);

      const linesSpaced = [
        OcrTextLine(text: '38 702 m', left: 130, top: 76, right: 185, bottom: 94),
      ];
      final resSpaced = DistoOcrParser.parse(
        linesSpaced,
        imageWidth: 316,
        imageHeight: 316,
        model: DistoModel.classic,
      );
      expect(resSpaced.value, '38.702');
      expect(resSpaced.needsFallback, isTrue);
    });

    test('normalizes 7-segment Classic lookalike glyphs (3B.7U2 rn -> 38.702)', () {
      const lines = [
        OcrTextLine(text: '3B.7U2 rn', left: 130, top: 76, right: 185, bottom: 94),
      ];
      final res = DistoOcrParser.parse(
        lines,
        imageWidth: 316,
        imageHeight: 316,
        model: DistoModel.classic,
      );
      expect(res.value, '38.702');
      expect(res.highConfidence, isTrue);
    });

    test('flags stray 4-decimal Classic misread as needsFallback', () {
      const lines = [
        OcrTextLine(text: '38.7021 m', left: 130, top: 76, right: 185, bottom: 94),
      ];
      final res = DistoOcrParser.parse(
        lines,
        imageWidth: 316,
        imageHeight: 316,
        model: DistoModel.classic,
      );
      expect(res.highConfidence, isFalse);
      expect(res.needsFallback, isTrue);
    });

    test('detectClassicLcdBounds finds olive-green LCD and ignores white keypad', () {
      const w = 200;
      const h = 260;
      final rgba = Uint8List(w * h * 4);
      for (int y = 0; y < h; y++) {
        for (int x = 0; x < w; x++) {
          final i = (y * w + x) * 4;
          final inLcd = x >= 70 && x < 126 && y >= 36 && y < 82;
          final inKeypad = x >= 70 && x < 126 && y >= 94 && y < 200;
          if (inLcd) {
            rgba[i] = 99;
            rgba[i + 1] = 117;
            rgba[i + 2] = 100;
          } else if (inKeypad) {
            rgba[i] = 242;
            rgba[i + 1] = 238;
            rgba[i + 2] = 234;
          } else {
            rgba[i] = 135;
            rgba[i + 1] = 138;
            rgba[i + 2] = 142;
          }
          rgba[i + 3] = 255;
        }
      }

      final bounds = DistoOcrParser.detectClassicLcdBounds(rgba, w, h);
      expect(bounds, isNotNull);
      expect(bounds!.left, inInclusiveRange(0.32, 0.38));
      expect(bounds.right, inInclusiveRange(0.60, 0.66));
      expect(bounds.top, inInclusiveRange(0.12, 0.17));
      expect(bounds.bottom, inInclusiveRange(0.29, 0.34));

      final band = bounds.classicActiveReadingBand;
      expect(band.top, greaterThan(0.20));
      expect(band.bottom, lessThan(0.36));
    });

    test('enhanceCropRgba expands low-contrast olive LCD dynamic range for Classic', () {
      const w = 64;
      const h = 24;
      final rgba = Uint8List(w * h * 4);
      for (int y = 0; y < h; y++) {
        for (int x = 0; x < w; x++) {
          final i = (y * w + x) * 4;
          final isDigit = (x >= 16 && x < 24) && (y >= 6 && y < 18);
          final shade = y < 12 ? -12 : 0; // simulate bezel shadow gradient
          rgba[i] = (isDigit ? 72 : 102) + shade;
          rgba[i + 1] = (isDigit ? 88 : 128) + shade;
          rgba[i + 2] = (isDigit ? 75 : 104) + shade;
          rgba[i + 3] = 255;
        }
      }

      final enhanced = DistoOcrParser.enhanceCropRgba(rgba, w, h, DistoModel.classic);
      final digitVal = enhanced[(12 * w + 20) * 4];
      final bgVal = enhanced[(12 * w + 48) * 4];
      expect(bgVal - digitVal, greaterThan(180));
    });
  });
}
