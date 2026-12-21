import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;
import 'package:google_mlkit_text_recognition/google_mlkit_text_recognition.dart';
import 'package:path_provider/path_provider.dart';
import '../models/survey_models.dart';
import 'disto_ocr_parser.dart';

class DistoOcrResult {
  final String? measure;
  final double confidence;
  final bool highConfidence;
  final bool usedFallbackCrop;
  final int elapsedMs;
  final bool unsupportedPlatform;

  const DistoOcrResult({
    required this.measure,
    required this.confidence,
    required this.highConfidence,
    required this.usedFallbackCrop,
    required this.elapsedMs,
    this.unsupportedPlatform = false,
  });
}

/// Fast, offline, 2-stage on-device OCR service for Leica DISTO D5 & Classic.
///
/// - **Pass 1 (Fast Path, ~80-180ms)**: Native ML Kit directly on the original
///   file (zero bitmap decoding/encoding). Returns immediately if the D5
///   spatial-geometric parser passes the high-confidence gate.
/// - **Pass 2 (Glare/Tilted Fallback)**: Only runs when Pass 1 fails or flags
///   low confidence/missing dot. Crops tightly around the active bottom row
///   (via Pass 1 anchors or pure-Dart LCD white-box projection), applies fast
///   p5..p95 luminance contrast stretching in grayscale, and re-runs OCR only
///   on that tiny strip.
class DistoOcrService {
  DistoOcrService._();
  static final DistoOcrService instance = DistoOcrService._();

  TextRecognizer? _recognizer;

  TextRecognizer _ensureRecognizer() {
    return _recognizer ??= TextRecognizer(script: TextRecognitionScript.latin);
  }

  Future<void> warmUp() async {
    _ensureRecognizer();
  }

  Future<void> dispose() async {
    final rec = _recognizer;
    _recognizer = null;
    if (rec != null) {
      await rec.close();
    }
  }

  Future<DistoOcrResult> readMeasure(
    String imagePath, {
    DistoModel model = DistoModel.d5,
  }) async {
    final sw = Stopwatch()..start();
    final file = File(imagePath);
    if (!await file.exists()) {
      sw.stop();
      return DistoOcrResult(
        measure: null,
        confidence: 0,
        highConfidence: false,
        usedFallbackCrop: false,
        elapsedMs: sw.elapsedMilliseconds,
      );
    }

    final recognizer = _ensureRecognizer();

    // --- PASS 1: Zero-copy native OCR directly on file ---
    final pass1Input = InputImage.fromFilePath(imagePath);
    final pass1Recognized = await recognizer.processImage(pass1Input);
    final pass1Lines = _toOcrLines(pass1Recognized);

    // Infer image bounds from recognized lines without decoding bitmap when fast-exit hits.
    double estW = 1.0;
    double estH = 1.0;
    for (final l in pass1Lines) {
      if (l.right > estW) estW = l.right;
      if (l.bottom > estH) estH = l.bottom;
    }

    final pass1Result = DistoOcrParser.parse(
      pass1Lines,
      imageWidth: estW,
      imageHeight: estH,
      model: model,
    );

    if (pass1Result.highConfidence && pass1Result.value != null) {
      sw.stop();
      return DistoOcrResult(
        measure: pass1Result.value,
        confidence: pass1Result.confidence,
        highConfidence: true,
        usedFallbackCrop: false,
        elapsedMs: sw.elapsedMilliseconds,
      );
    }

    // --- PASS 2: Targeted active-row crop + percentile contrast stretch ---
    File? tempCropFile;
    try {
      final rawBytes = await file.readAsBytes();
      final codec = await ui.instantiateImageCodec(rawBytes);
      final frame = await codec.getNextFrame();
      codec.dispose();
      final fullImg = frame.image;
      final imgW = fullImg.width;
      final imgH = fullImg.height;
      if (imgW < 4 || imgH < 4) {
        fullImg.dispose();
        sw.stop();
        return DistoOcrResult(
          measure: pass1Result.value,
          confidence: pass1Result.confidence,
          highConfidence: false,
          usedFallbackCrop: false,
          elapsedMs: sw.elapsedMilliseconds,
        );
      }

      // Determine optimal tight crop box around the bottom active reading
      // using exact decoded image dimensions (not Pass 1 text-span estimates).
      DistoLcdBounds? cropBounds;
      if (pass1Lines.isNotEmpty) {
        cropBounds = DistoOcrParser.parse(
          pass1Lines,
          imageWidth: imgW.toDouble(),
          imageHeight: imgH.toDouble(),
          model: model,
        ).suggestedCropBounds;
      }
      if (cropBounds == null) {
        final fullBd = await fullImg.toByteData(format: ui.ImageByteFormat.rawRgba);
        if (fullBd != null) {
          final fullRgba = fullBd.buffer.asUint8List();
          if (model == DistoModel.classic) {
            cropBounds = DistoOcrParser.detectClassicLcdBounds(
              fullRgba,
              imgW,
              imgH,
            )?.classicActiveReadingBand;
            cropBounds ??= DistoOcrParser.detectLcdBounds(
              fullRgba,
              imgW,
              imgH,
            )?.activeReadingBand;
          } else {
            cropBounds = DistoOcrParser.detectLcdBounds(
              fullRgba,
              imgW,
              imgH,
            )?.activeReadingBand;
          }
        }
      }
      cropBounds ??= model == DistoModel.classic
          ? const DistoLcdBounds(
              left: 0.10,
              top: 0.14,
              right: 0.90,
              bottom: 0.56,
            )
          : const DistoLcdBounds(
              left: 0.12,
              top: 0.56,
              right: 0.88,
              bottom: 0.88,
            );

      final cropLeft = (cropBounds.left * imgW).floor().clamp(0, imgW - 2);
      final cropTop = (cropBounds.top * imgH).floor().clamp(0, imgH - 2);
      final cropW = (cropBounds.width * imgW).ceil().clamp(2, imgW - cropLeft);
      final cropH = (cropBounds.height * imgH).ceil().clamp(2, imgH - cropTop);

      // Upscale tiny crops so ML Kit gets crisp digits (Classic 7-segment
      // digits in full-device shots can be small and benefit from up to 4x).
      final minTargetH = model == DistoModel.classic ? 220.0 : 180.0;
      final maxScale = model == DistoModel.classic ? 4.0 : 2.5;
      final targetScale =
          cropH < minTargetH ? (minTargetH / cropH).clamp(1.0, maxScale) : 1.0;
      final outW = math.max(2, (cropW * targetScale).round());
      final outH = math.max(2, (cropH * targetScale).round());

      final recorder = ui.PictureRecorder();
      final canvas = ui.Canvas(recorder);
      canvas.drawImageRect(
        fullImg,
        ui.Rect.fromLTWH(
          cropLeft.toDouble(),
          cropTop.toDouble(),
          cropW.toDouble(),
          cropH.toDouble(),
        ),
        ui.Rect.fromLTWH(0, 0, outW.toDouble(), outH.toDouble()),
        ui.Paint()..filterQuality = ui.FilterQuality.high,
      );
      final croppedPic = recorder.endRecording();
      final croppedImg = await croppedPic.toImage(outW, outH);
      croppedPic.dispose();
      fullImg.dispose();

      final cropBd =
          await croppedImg.toByteData(format: ui.ImageByteFormat.rawRgba);
      croppedImg.dispose();
      if (cropBd == null) {
        sw.stop();
        return DistoOcrResult(
          measure: pass1Result.value,
          confidence: pass1Result.confidence,
          highConfidence: false,
          usedFallbackCrop: false,
          elapsedMs: sw.elapsedMilliseconds,
        );
      }

      final enhancedRgba = DistoOcrParser.enhanceCropRgba(
        Uint8List.fromList(cropBd.buffer.asUint8List()),
        outW,
        outH,
        model,
      );

      // Wrap enhanced crop in a 16px white quiet zone so ML Kit never clips
      // leading digits or trailing `m` touching the crop border.
      const pad = 16;
      final paddedW = outW + pad * 2;
      final paddedH = outH + pad * 2;
      final paddedRgba = Uint8List(paddedW * paddedH * 4)..fillRange(0, paddedW * paddedH * 4, 255);
      for (int y = 0; y < outH; y++) {
        final srcOff = y * outW * 4;
        final dstOff = ((y + pad) * paddedW + pad) * 4;
        paddedRgba.setRange(dstOff, dstOff + outW * 4, enhancedRgba, srcOff);
      }

      final imm = await ui.ImmutableBuffer.fromUint8List(paddedRgba);
      final desc = ui.ImageDescriptor.raw(
        imm,
        width: paddedW,
        height: paddedH,
        pixelFormat: ui.PixelFormat.rgba8888,
      );
      final outCodec = await desc.instantiateCodec();
      final outFrame = await outCodec.getNextFrame();
      outCodec.dispose();
      final pngBd =
          await outFrame.image.toByteData(format: ui.ImageByteFormat.png);
      outFrame.image.dispose();
      desc.dispose();
      imm.dispose();

      if (pngBd == null) {
        sw.stop();
        return DistoOcrResult(
          measure: pass1Result.value,
          confidence: pass1Result.confidence,
          highConfidence: false,
          usedFallbackCrop: false,
          elapsedMs: sw.elapsedMilliseconds,
        );
      }

      final tempDir = await getTemporaryDirectory();
      tempCropFile = File(
        '${tempDir.path}/disto_ocr_crop_${DateTime.now().microsecondsSinceEpoch}.png',
      );
      await tempCropFile.writeAsBytes(pngBd.buffer.asUint8List(), flush: true);

      final pass2Recognized =
          await recognizer.processImage(InputImage.fromFilePath(tempCropFile.path));
      final pass2Lines = _toOcrLines(pass2Recognized);
      final pass2Result = DistoOcrParser.parse(
        pass2Lines,
        imageWidth: paddedW.toDouble(),
        imageHeight: paddedH.toDouble(),
        model: model,
      );

      sw.stop();
      final usePass2 = pass2Result.value != null &&
          (pass1Result.value == null ||
              pass2Result.confidence >= pass1Result.confidence ||
              (pass1Result.expectedDecimals != null &&
                  pass2Result.value!.contains('.') &&
                  pass2Result.value!.split('.').last.length ==
                      pass1Result.expectedDecimals));

      if (usePass2) {
        return DistoOcrResult(
          measure: pass2Result.value,
          confidence: pass2Result.confidence,
          highConfidence: pass2Result.highConfidence,
          usedFallbackCrop: true,
          elapsedMs: sw.elapsedMilliseconds,
        );
      }
      return DistoOcrResult(
        measure: pass1Result.value,
        confidence: pass1Result.confidence,
        highConfidence: pass1Result.highConfidence,
        usedFallbackCrop: true,
        elapsedMs: sw.elapsedMilliseconds,
      );
    } catch (_) {
      sw.stop();
      return DistoOcrResult(
        measure: pass1Result.value,
        confidence: pass1Result.confidence,
        highConfidence: pass1Result.highConfidence,
        usedFallbackCrop: false,
        elapsedMs: sw.elapsedMilliseconds,
      );
    } finally {
      if (tempCropFile != null) {
        try {
          if (await tempCropFile.exists()) await tempCropFile.delete();
        } catch (_) {}
      }
    }
  }

  List<OcrTextLine> _toOcrLines(RecognizedText recognized) {
    final out = <OcrTextLine>[];
    for (final block in recognized.blocks) {
      for (final line in block.lines) {
        final box = line.boundingBox;
        out.add(
          OcrTextLine(
            text: line.text,
            left: box.left,
            top: box.top,
            right: box.right,
            bottom: box.bottom,
          ),
        );
      }
    }
    return out;
  }
}
