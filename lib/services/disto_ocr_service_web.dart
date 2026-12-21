import '../models/survey_models.dart';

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
    this.unsupportedPlatform = true,
  });
}

/// Web fallback stub so `flutter build web` (GitHub Pages) compiles cleanly
/// without pulling native ML Kit binaries.
class DistoOcrService {
  DistoOcrService._();
  static final DistoOcrService instance = DistoOcrService._();

  Future<void> warmUp() async {}

  Future<void> dispose() async {}

  Future<DistoOcrResult> readMeasure(
    String imagePath, {
    DistoModel model = DistoModel.d5,
  }) async {
    return const DistoOcrResult(
      measure: null,
      confidence: 0,
      highConfidence: false,
      usedFallbackCrop: false,
      elapsedMs: 0,
      unsupportedPlatform: true,
    );
  }
}
