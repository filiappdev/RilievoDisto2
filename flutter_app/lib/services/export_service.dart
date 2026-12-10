import 'dart:convert';
import 'dart:io';
import 'package:archive/archive.dart';
import 'package:path_provider/path_provider.dart';
import 'package:share_plus/share_plus.dart';
import '../models/survey_models.dart';
import 'dxf_exporter.dart';
import 'internal_geometry.dart';

String sanitizeFileName(String raw) {
  final clean = raw
      .trim()
      .toLowerCase()
      .replaceAll(RegExp(r'[^a-z0-9]+'), '_')
      .replaceAll(RegExp(r'^_+|_+$'), '');
  return clean.isNotEmpty ? clean : 'rilievo_disto';
}

Future<void> shareBuildingDxf(SurveyProject project) async {
  final data = project.internalData ?? createDefaultInternalData();
  final content = buildBuildingDxfString(data);
  final dir = await getTemporaryDirectory();
  final base = sanitizeFileName(project.projectTitle);
  final file = File('${dir.path}/${base}_planimetria.dxf');
  await file.writeAsString(content, flush: true);
  await Share.shareXFiles([XFile(file.path)], text: 'Planimetria DXF - ${project.projectTitle}');
}

String buildProjectJsonString(SurveyProject project, List<SurveyPoint> points) {
  final data = project.internalData ?? createDefaultInternalData();
  final solvedRooms = data.rooms.map((r) {
    final s = solveRoomPolygon(r);
    return {
      'id': r.id,
      'nome': r.name,
      'pianoId': r.floorId,
      'superficie_mq': double.parse(s.areaSqm.toStringAsFixed(3)),
      'perimetro_m': double.parse(s.perimeterM.toStringAsFixed(3)),
      'metodo_solver': s.solverMethod.name,
      'errore_rms_mm': s.solverRmsErrorMm,
      'errore_max_mm': s.solverMaxErrorMm,
      'vertici': s.vertices.map((v) => {'x': v.x, 'y': v.y}).toList(),
      'pareti': r.walls.map((w) => w.toJson()).toList(),
      'diagonali': r.diagonals.map((d) => d.toJson()).toList(),
    };
  }).toList();

  return const JsonEncoder.withIndent('  ').convert({
    'cantiere': project.projectTitle.isEmpty ? 'Rilievo Disto' : project.projectTitle,
    'data_ora': project.surveyDateTime,
    'coordinate_inizio': project.startCoordinates,
    'modalita': project.surveyMode == SurveyMode.internoPlanimetrico
        ? 'INTERNO_PLANIMETRICO'
        : 'PUNTUALE',
    'punti': points.map((p) => p.toJson()).toList(),
    'vani': solvedRooms,
  });
}

String buildProjectCsvString(SurveyProject project, List<SurveyPoint> points) {
  final lines = <String>[];
  if (project.surveyMode == SurveyMode.internoPlanimetrico) {
    lines.add('\uFEFFPiano;Vano;Parete;Totale_m;Spessore_m;Serramenti');
    final data = project.internalData ?? createDefaultInternalData();
    final floorMap = {for (final f in data.floors) f.id: f.name};
    for (final r in data.rooms) {
      final fName = floorMap[r.floorId] ?? 'Piano';
      for (final w in r.walls) {
        final ev = evaluateWallChain(w);
        final ops = w.openings
            .map((o) => '${o.label}:${o.widthM}x${o.heightM}')
            .join(', ');
        lines.add(
          '"$fName";"${r.name}";"${w.code}";"${ev.effectiveLengthM?.toStringAsFixed(3) ?? ''}";"${w.thicknessM}";"$ops"',
        );
      }
    }
  } else {
    lines.add('\uFEFFID;Misura_m;Da;A;Note');
    for (int i = 0; i < points.length; i++) {
      final p = points[i];
      lines.add('"P${i + 1}";"${p.measure}";"${p.fromPoint}";"${p.toPoint}";"${p.notes}"');
    }
  }
  return '${lines.join('\n')}\n';
}

Future<void> shareExportFormat(
  SurveyProject project,
  List<SurveyPoint> points,
  String format,
) async {
  final dir = await getTemporaryDirectory();
  final base = sanitizeFileName(project.projectTitle);

  if (format == 'DXF') {
    await shareBuildingDxf(project);
    return;
  }
  if (format == 'JSON') {
    final file = File('${dir.path}/$base.json');
    await file.writeAsString(buildProjectJsonString(project, points));
    await Share.shareXFiles([XFile(file.path)], text: 'Export JSON $base');
    return;
  }
  if (format == 'CSV') {
    final file = File('${dir.path}/$base.csv');
    await file.writeAsString(buildProjectCsvString(project, points));
    await Share.shareXFiles([XFile(file.path)], text: 'Export CSV $base');
    return;
  }

  // ZIP bundle with JSON + CSV + DXF
  final archive = Archive();
  final jsonBytes = utf8.encode(buildProjectJsonString(project, points));
  final csvBytes = utf8.encode(buildProjectCsvString(project, points));
  final dxfBytes = utf8.encode(
    buildBuildingDxfString(project.internalData ?? createDefaultInternalData()),
  );
  archive.addFile(ArchiveFile('$base.json', jsonBytes.length, jsonBytes));
  archive.addFile(ArchiveFile('$base.csv', csvBytes.length, csvBytes));
  archive.addFile(ArchiveFile('${base}_planimetria.dxf', dxfBytes.length, dxfBytes));

  final zipData = ZipEncoder().encode(archive);
  if (zipData != null) {
    final file = File('${dir.path}/${base}_pacchetto.zip');
    await file.writeAsBytes(zipData, flush: true);
    await Share.shareXFiles([XFile(file.path)], text: 'Pacchetto ZIP $base');
  }
}
