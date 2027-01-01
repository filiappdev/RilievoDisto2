import 'dart:io';
import 'package:file_selector/file_selector.dart';
import 'package:flutter/foundation.dart';
import 'package:image_picker/image_picker.dart';
import 'package:path_provider/path_provider.dart';
import 'package:share_plus/share_plus.dart';

bool get isDesktopPlatform =>
    !kIsWeb && (Platform.isWindows || Platform.isLinux || Platform.isMacOS);

bool get isWindowsPlatform => !kIsWeb && Platform.isWindows;

bool get supportsLiveCamera =>
    !kIsWeb && (Platform.isAndroid || Platform.isIOS);

bool get supportsDistoOcr =>
    !kIsWeb && (Platform.isAndroid || Platform.isIOS);

String get platformDisplayLabel {
  if (kIsWeb) return 'Web Flutter';
  if (Platform.isWindows) return 'Windows Desktop Flutter';
  if (Platform.isMacOS) return 'macOS Desktop Flutter';
  if (Platform.isLinux) return 'Linux Desktop Flutter';
  if (Platform.isIOS) return 'iOS Flutter';
  if (Platform.isAndroid) return 'Android Flutter';
  return 'Flutter';
}

/// Cross-platform image picker helper.
/// On desktop (Windows/macOS/Linux) and Web, `ImageSource.camera` is mapped
/// automatically to `ImageSource.gallery` (native file explorer) so no
/// `UnimplementedError` is ever thrown.
Future<XFile?> pickSurveyImage(
  ImagePicker picker, {
  required ImageSource preferredSource,
  double? maxWidth,
  double? maxHeight,
  int? imageQuality,
}) async {
  final effectiveSource =
      supportsLiveCamera ? preferredSource : ImageSource.gallery;
  return picker.pickImage(
    source: effectiveSource,
    maxWidth: maxWidth,
    maxHeight: maxHeight,
    imageQuality: imageQuality,
  );
}

class ExportDeliveryResult {
  final bool delivered;
  final bool cancelled;
  final String? savedPath;

  const ExportDeliveryResult({
    required this.delivered,
    this.cancelled = false,
    this.savedPath,
  });
}

/// Saves bytes directly via native "Save As" dialog on Desktop (Windows/macOS/Linux),
/// triggers Share/Download on Web, or opens the native Share Sheet on Mobile.
Future<ExportDeliveryResult> saveOrShareExportBytes({
  required String fileName,
  required Uint8List bytes,
  required String shareText,
  String mimeType = 'application/octet-stream',
  List<String> extensions = const [],
}) async {
  if (isDesktopPlatform) {
    final cleanExts = extensions
        .map((e) => e.replaceAll('.', '').trim())
        .where((e) => e.isNotEmpty)
        .toList();
    final location = await getSaveLocation(
      suggestedName: fileName,
      acceptedTypeGroups: [
        if (cleanExts.isNotEmpty)
          XTypeGroup(
            label: 'File ${cleanExts.map((e) => ".$e").join(" ")}',
            extensions: cleanExts,
          ),
      ],
    );
    if (location == null) {
      return const ExportDeliveryResult(delivered: false, cancelled: true);
    }
    var outPath = location.path;
    if (cleanExts.isNotEmpty) {
      final hasExt = cleanExts.any(
        (ext) => outPath.toLowerCase().endsWith('.${ext.toLowerCase()}'),
      );
      if (!hasExt) {
        outPath = '$outPath.${cleanExts.first}';
      }
    }
    final outFile = File(outPath);
    await outFile.parent.create(recursive: true);
    await outFile.writeAsBytes(bytes, flush: true);
    return ExportDeliveryResult(delivered: true, savedPath: outPath);
  }

  if (kIsWeb) {
    await SharePlus.instance.share(
      ShareParams(
        files: [XFile.fromData(bytes, name: fileName, mimeType: mimeType)],
        text: shareText,
      ),
    );
    return const ExportDeliveryResult(delivered: true);
  }

  final dir = await getTemporaryDirectory();
  final file = File('${dir.path}/$fileName');
  await file.writeAsBytes(bytes, flush: true);
  await SharePlus.instance.share(
    ShareParams(
      files: [XFile(file.path, mimeType: mimeType)],
      text: shareText,
    ),
  );
  return ExportDeliveryResult(delivered: true, savedPath: file.path);
}

/// Picks a `.zip` project package from disk on Windows/macOS/Linux/Android/iOS/Web.
Future<({String name, Uint8List bytes})?> pickZipPackageFile() async {
  const zipGroup = XTypeGroup(
    label: 'Pacchetto Progetto Rilievo Disto (.zip)',
    extensions: ['zip'],
    mimeTypes: [
      'application/zip',
      'application/x-zip-compressed',
      'application/octet-stream',
    ],
  );
  final file = await openFile(acceptedTypeGroups: [zipGroup]);
  if (file == null) return null;
  final bytes = await file.readAsBytes();
  return (name: file.name, bytes: bytes);
}
