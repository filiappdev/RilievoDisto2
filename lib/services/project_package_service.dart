import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';
import 'package:archive/archive.dart';
import 'package:flutter/foundation.dart';
import 'package:path_provider/path_provider.dart';
import '../models/survey_models.dart';
import 'export_service.dart';
import 'platform_capabilities.dart';

class ProjectImportResult {
  final bool cancelled;
  final SurveyProject? project;
  final List<SurveyPoint> points;
  final int importedMediaCount;
  final int missingMediaCount;
  final String? errorMessage;

  const ProjectImportResult({
    this.cancelled = false,
    this.project,
    this.points = const [],
    this.importedMediaCount = 0,
    this.missingMediaCount = 0,
    this.errorMessage,
  });

  bool get ok => !cancelled && project != null && errorMessage == null;
}

String _inferMediaExt(String srcPath, Uint8List bytes) {
  final lower = srcPath.toLowerCase();
  if (lower.endsWith('.png')) return '.png';
  if (lower.endsWith('.webp')) return '.webp';
  if (lower.endsWith('.bmp')) return '.bmp';
  if (lower.endsWith('.jpeg')) return '.jpeg';
  if (lower.endsWith('.jpg')) return '.jpg';
  if (bytes.length >= 4 &&
      bytes[0] == 0x89 &&
      bytes[1] == 0x50 &&
      bytes[2] == 0x4E &&
      bytes[3] == 0x47) {
    return '.png';
  }
  return '.jpg';
}

Future<String?> _packMediaFile(
  String? rawPath,
  Archive archive,
  Map<String, String> cache,
  void Function() onMissing,
) async {
  final path = rawPath?.trim();
  if (path == null || path.isEmpty) return null;
  if (cache.containsKey(path)) return cache[path];
  if (kIsWeb) {
    onMissing();
    return null;
  }
  try {
    final file = File(path);
    if (!await file.exists()) {
      onMissing();
      return null;
    }
    final bytes = await file.readAsBytes();
    final idx = cache.length + 1;
    final ext = _inferMediaExt(path, bytes);
    final relPath = 'media/img_${idx.toString().padLeft(4, '0')}$ext';
    archive.addFile(ArchiveFile(relPath, bytes.length, bytes));
    cache[path] = relPath;
    return relPath;
  } catch (_) {
    onMissing();
    return null;
  }
}

/// Exports a full editable project bundle (`.zip`) containing:
/// - `manifest.json`
/// - `project.json` (serialized `SurveyProject` + `SurveyPoint`s with relative media paths)
/// - `media/` (every planimetry background, room sketch photo, DISTO photo, opening photo, ref photo)
Future<ExportDeliveryResult> exportEditableProjectPackage(
  SurveyProject project,
  List<SurveyPoint> points,
) async {
  final archive = Archive();
  final cache = <String, String>{};
  int missingCount = 0;

  Future<String?> pack(String? p) =>
      _packMediaFile(p, archive, cache, () => missingCount++);

  final relPlan1 = await pack(project.plan1ImgPath);
  final relPlan2 = await pack(project.plan2ImgPath);
  final relExtras = <PlanSheet>[];
  for (final sheet in project.extraPlans) {
    final rel = await pack(sheet.imgPath);
    if (rel != null) {
      relExtras.add(sheet.copyWith(imgPath: rel));
    }
  }

  InternalSurveyData? relInternal;
  final internal = project.internalData;
  if (internal != null) {
    final relFloors = <InternalFloor>[];
    for (final f in internal.floors) {
      final relBg = await pack(f.backgroundImagePath);
      relFloors.add(
        f.copyWith(
          backgroundImagePath: relBg,
          clearBackgroundImagePath: relBg == null,
        ),
      );
    }

    final relRooms = <InternalRoom>[];
    for (final r in internal.rooms) {
      final relSketch = await pack(r.sketchPhotoPath);

      final relDiags = <RoomDiagonal>[];
      for (final d in r.diagonals) {
        final relScr = await pack(d.screenImgPath);
        relDiags.add(
          d.copyWith(
            screenImgPath: relScr,
            clearScreenImgPath: relScr == null,
          ),
        );
      }

      final relWalls = <InternalWall>[];
      for (final w in r.walls) {
        final relTot = await pack(w.totalScreenImgPath);

        final relSegs = <WallSegment>[];
        for (final s in w.segments) {
          final relScr = await pack(s.screenImgPath);
          final relOpen = await pack(s.openingPhotoPath);
          relSegs.add(
            s.copyWith(
              screenImgPath: relScr,
              clearScreenImgPath: relScr == null,
              openingPhotoPath: relOpen,
              clearOpeningPhotoPath: relOpen == null,
            ),
          );
        }

        final relOpenings = <WallOpening>[];
        for (final op in w.openings) {
          final relDet = await pack(op.detailPhotoPath);
          relOpenings.add(
            op.copyWith(
              detailPhotoPath: relDet,
              clearDetailPhotoPath: relDet == null,
            ),
          );
        }

        relWalls.add(
          w.copyWith(
            totalScreenImgPath: relTot,
            clearTotalScreenImgPath: relTot == null,
            segments: relSegs,
            openings: relOpenings,
          ),
        );
      }

      relRooms.add(
        r.copyWith(
          sketchPhotoPath: relSketch,
          clearSketchPhotoPath: relSketch == null,
          diagonals: relDiags,
          walls: relWalls,
        ),
      );
    }

    relInternal = internal.copyWith(
      floors: relFloors,
      rooms: relRooms,
    );
  }

  final portableProject = project.copyWith(
    plan1ImgPath: relPlan1,
    clearPlan1ImgPath: relPlan1 == null,
    plan2ImgPath: relPlan2,
    clearPlan2ImgPath: relPlan2 == null,
    extraPlans: relExtras,
    internalData: relInternal,
  );

  final portablePoints = <SurveyPoint>[];
  for (final pt in points.where((p) => p.projectId == project.id)) {
    final relScr = await pack(pt.screenImgPath);
    final relRefDa = await pack(pt.refDaImgPath);
    final relRefDaRaw = await pack(pt.refDaRawPath);
    final relRefA = await pack(pt.refAImgPath);
    final relRefARaw = await pack(pt.refARawPath);
    portablePoints.add(
      pt.copyWith(
        screenImgPath: relScr,
        clearScreenImgPath: relScr == null,
        refDaImgPath: relRefDa,
        clearRefDaImgPath: relRefDa == null,
        refDaRawPath: relRefDaRaw,
        clearRefDaRawPath: relRefDaRaw == null,
        refAImgPath: relRefA,
        clearRefAImgPath: relRefA == null,
        refARawPath: relRefARaw,
        clearRefARawPath: relRefARaw == null,
      ),
    );
  }

  final nowIso = DateTime.now().toIso8601String();
  final manifestJson = const JsonEncoder.withIndent('  ').convert({
    'format': 'rilievo_disto_project_v1',
    'version': 1,
    'exportedAt': nowIso,
    'sourcePlatform': platformDisplayLabel,
    'projectTitle': project.projectTitle,
    'surveyMode': project.surveyMode.name,
    'mediaCount': cache.length,
    'missingMediaCount': missingCount,
  });

  final projectJson = const JsonEncoder.withIndent('  ').convert({
    'format': 'rilievo_disto_project_v1',
    'version': 1,
    'project': portableProject.toJson(),
    'points': portablePoints.map((p) => p.toJson()).toList(),
  });

  final manifestBytes = Uint8List.fromList(utf8.encode(manifestJson));
  final projectBytes = Uint8List.fromList(utf8.encode(projectJson));
  archive.addFile(
    ArchiveFile('manifest.json', manifestBytes.length, manifestBytes),
  );
  archive.addFile(
    ArchiveFile('project.json', projectBytes.length, projectBytes),
  );

  final zipRaw = ZipEncoder().encode(archive);
  final zipBytes = Uint8List.fromList(zipRaw);
  final base = sanitizeFileName(project.projectTitle);

  return saveOrShareExportBytes(
    fileName: '${base}_progetto_modificabile.zip',
    bytes: zipBytes,
    shareText:
        'Pacchetto progetto modificabile Rilievo Disto ($base · ${cache.length} immagini)',
    mimeType: 'application/zip',
    extensions: const ['zip'],
  );
}

String _sanitizeArchiveLeaf(String rawName) {
  final leaf = rawName.split(RegExp(r'[/\\]')).last.trim();
  final clean = leaf.replaceAll(RegExp(r'[^a-zA-Z0-9._-]'), '_');
  return clean.isEmpty ? 'media_file.jpg' : clean;
}

/// Imports an editable project package (`.zip`) created on Windows/PC or Tablet/Mobile,
/// extracting all embedded images into persistent app storage and remapping every
/// file path cleanly to the local filesystem.
Future<ProjectImportResult> importEditableProjectPackage() async {
  try {
    final picked = await pickZipPackageFile();
    if (picked == null) {
      return const ProjectImportResult(cancelled: true);
    }

    final archive = ZipDecoder().decodeBytes(picked.bytes);
    ArchiveFile? projectEntry;
    String rootPrefix = '';

    for (final entry in archive.files) {
      if (!entry.isFile) continue;
      final normalized = entry.name.replaceAll('\\', '/');
      if (normalized == 'project.json') {
        projectEntry = entry;
        rootPrefix = '';
        break;
      }
      if (normalized.endsWith('/project.json')) {
        projectEntry = entry;
        rootPrefix =
            normalized.substring(0, normalized.length - 'project.json'.length);
        break;
      }
    }

    if (projectEntry == null) {
      return const ProjectImportResult(
        errorMessage:
            'Il file ZIP selezionato non contiene "project.json". Usa uno ZIP generato con "Progetto (.zip)".',
      );
    }

    final decodedRoot = jsonDecode(utf8.decode(projectEntry.content as List<int>));
    if (decodedRoot is! Map) {
      return const ProjectImportResult(
        errorMessage: 'Formato project.json non valido.',
      );
    }
    final rootMap = Map<String, dynamic>.from(decodedRoot);
    final rawProject = rootMap['project'];
    if (rawProject is! Map) {
      return const ProjectImportResult(
        errorMessage: 'Dati progetto mancanti in project.json.',
      );
    }

    final parsedProject =
        SurveyProject.fromJson(Map<String, dynamic>.from(rawProject));
    final rawPoints = rootMap['points'] as List<dynamic>? ?? const [];
    final parsedPoints = <SurveyPoint>[
      for (final item in rawPoints)
        if (item is Map) SurveyPoint.fromJson(Map<String, dynamic>.from(item)),
    ];

    final now = DateTime.now().millisecondsSinceEpoch;
    final newProjectId = 'proj_${now}_imp';
    final relToLocalPath = <String, String>{};

    if (!kIsWeb) {
      final docsDir = await getApplicationDocumentsDirectory();
      final mediaDir = Directory(
        '${docsDir.path}${Platform.pathSeparator}rilievo_disto_projects'
        '${Platform.pathSeparator}$newProjectId${Platform.pathSeparator}media',
      );
      await mediaDir.create(recursive: true);

      final usedNames = <String>{};
      for (final entry in archive.files) {
        if (!entry.isFile) continue;
        var rel = entry.name.replaceAll('\\', '/');
        if (rootPrefix.isNotEmpty && rel.startsWith(rootPrefix)) {
          rel = rel.substring(rootPrefix.length);
        }
        while (rel.startsWith('./')) {
          rel = rel.substring(2);
        }
        if (!rel.startsWith('media/')) continue;

        var leaf = _sanitizeArchiveLeaf(rel);
        if (!usedNames.add(leaf)) {
          leaf = '${usedNames.length}_$leaf';
          usedNames.add(leaf);
        }
        final outFile = File('${mediaDir.path}${Platform.pathSeparator}$leaf');
        await outFile.writeAsBytes(entry.content as List<int>, flush: true);
        relToLocalPath[rel] = outFile.path;
      }
    }

    int missingMediaCount = 0;
    int restoredMediaCount = 0;

    String? remapPath(String? archiveRef) {
      final clean = archiveRef?.trim();
      if (clean == null || clean.isEmpty) return null;
      final normalized = clean.replaceAll('\\', '/');
      final mapped = relToLocalPath[normalized];
      if (mapped != null) {
        restoredMediaCount++;
        return mapped;
      }
      // Also match by leaf filename if user reorganized folder slightly
      final leaf = normalized.split('/').last;
      for (final kv in relToLocalPath.entries) {
        if (kv.key.split('/').last == leaf) {
          restoredMediaCount++;
          return kv.value;
        }
      }
      missingMediaCount++;
      return null;
    }

    final mappedPlan1 = remapPath(parsedProject.plan1ImgPath);
    final mappedPlan2 = remapPath(parsedProject.plan2ImgPath);
    final mappedExtras = <PlanSheet>[];
    for (final sheet in parsedProject.extraPlans) {
      final local = remapPath(sheet.imgPath);
      if (local != null) {
        mappedExtras.add(sheet.copyWith(imgPath: local));
      }
    }

    InternalSurveyData? mappedInternal;
    final internal = parsedProject.internalData;
    if (internal != null) {
      final mappedFloors = <InternalFloor>[
        for (final f in internal.floors)
          (() {
            final bg = remapPath(f.backgroundImagePath);
            return f.copyWith(
              backgroundImagePath: bg,
              clearBackgroundImagePath: bg == null,
            );
          })(),
      ];

      final mappedRooms = <InternalRoom>[];
      for (final r in internal.rooms) {
        final sk = remapPath(r.sketchPhotoPath);
        final mappedDiags = <RoomDiagonal>[
          for (final d in r.diagonals)
            (() {
              final sc = remapPath(d.screenImgPath);
              return d.copyWith(
                screenImgPath: sc,
                clearScreenImgPath: sc == null,
              );
            })(),
        ];

        final mappedWalls = <InternalWall>[];
        for (final w in r.walls) {
          final tot = remapPath(w.totalScreenImgPath);
          final mappedSegs = <WallSegment>[
            for (final s in w.segments)
              (() {
                final sc = remapPath(s.screenImgPath);
                final op = remapPath(s.openingPhotoPath);
                return s.copyWith(
                  screenImgPath: sc,
                  clearScreenImgPath: sc == null,
                  openingPhotoPath: op,
                  clearOpeningPhotoPath: op == null,
                );
              })(),
          ];
          final mappedOpenings = <WallOpening>[
            for (final op in w.openings)
              (() {
                final det = remapPath(op.detailPhotoPath);
                return op.copyWith(
                  detailPhotoPath: det,
                  clearDetailPhotoPath: det == null,
                );
              })(),
          ];
          mappedWalls.add(
            w.copyWith(
              totalScreenImgPath: tot,
              clearTotalScreenImgPath: tot == null,
              segments: mappedSegs,
              openings: mappedOpenings,
            ),
          );
        }

        mappedRooms.add(
          r.copyWith(
            sketchPhotoPath: sk,
            clearSketchPhotoPath: sk == null,
            diagonals: mappedDiags,
            walls: mappedWalls,
          ),
        );
      }

      mappedInternal = internal.copyWith(
        floors: mappedFloors,
        rooms: mappedRooms,
      );
    }

    final restoredProject = parsedProject.copyWith(
      id: newProjectId,
      plan1ImgPath: mappedPlan1,
      clearPlan1ImgPath: mappedPlan1 == null,
      plan2ImgPath: mappedPlan2,
      clearPlan2ImgPath: mappedPlan2 == null,
      extraPlans: mappedExtras,
      internalData: mappedInternal,
      updatedAtMillis: now,
    );

    final restoredPoints = <SurveyPoint>[];
    for (int i = 0; i < parsedPoints.length; i++) {
      final pt = parsedPoints[i];
      final sc = remapPath(pt.screenImgPath);
      final da = remapPath(pt.refDaImgPath);
      final daRaw = remapPath(pt.refDaRawPath);
      final a = remapPath(pt.refAImgPath);
      final aRaw = remapPath(pt.refARawPath);
      restoredPoints.add(
        pt.copyWith(
          id: now + i + 1,
          projectId: newProjectId,
          screenImgPath: sc,
          clearScreenImgPath: sc == null,
          refDaImgPath: da,
          clearRefDaImgPath: da == null,
          refDaRawPath: daRaw,
          clearRefDaRawPath: daRaw == null,
          refAImgPath: a,
          clearRefAImgPath: a == null,
          refARawPath: aRaw,
          clearRefARawPath: aRaw == null,
        ),
      );
    }

    return ProjectImportResult(
      project: restoredProject,
      points: restoredPoints,
      importedMediaCount: restoredMediaCount,
      missingMediaCount: missingMediaCount,
    );
  } catch (e) {
    return ProjectImportResult(
      errorMessage: 'Errore importazione progetto ZIP: $e',
    );
  }
}
