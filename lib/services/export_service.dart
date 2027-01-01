import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';
import 'package:archive/archive.dart';
import '../models/survey_models.dart';
import 'crosshair_renderer.dart';
import 'dxf_exporter.dart';
import 'external_triangulation.dart';
import 'internal_geometry.dart';
import 'plan_resolver.dart';
import 'platform_capabilities.dart';
import 'project_package_service.dart';
import 'xlsx_writer.dart';

String sanitizeFileName(String raw) {
  final clean = raw
      .trim()
      .toLowerCase()
      .replaceAll(RegExp(r'[^a-z0-9]+'), '_')
      .replaceAll(RegExp(r'^_+|_+$'), '');
  return clean.isNotEmpty ? clean : 'rilievo_disto';
}

String _formatIsoLocal(int timestampMillis) {
  final d = DateTime.fromMillisecondsSinceEpoch(timestampMillis);
  String pad(int n) => n.toString().padLeft(2, '0');
  return '${d.year}-${pad(d.month)}-${pad(d.day)}T${pad(d.hour)}:${pad(d.minute)}:${pad(d.second)}';
}

Future<Uint8List?> _tryReadFileBytes(String? path) async {
  if (path == null || path.trim().isEmpty) return null;
  try {
    final f = File(path);
    if (!await f.exists()) return null;
    return await f.readAsBytes();
  } catch (_) {
    return null;
  }
}

Future<ExportDeliveryResult> shareBuildingDxf(SurveyProject project) async {
  final data = project.internalData ?? createDefaultInternalData();
  final content = buildBuildingDxfString(data);
  final base = sanitizeFileName(project.projectTitle);
  return saveOrShareExportBytes(
    fileName: '${base}_planimetria.dxf',
    bytes: Uint8List.fromList(utf8.encode(content)),
    shareText: 'Planimetria DXF - ${project.projectTitle}',
    mimeType: 'application/dxf',
    extensions: const ['dxf'],
  );
}

Future<ExportDeliveryResult> shareExternalTriangulationDxf(
  SurveyProject project,
  List<SurveyPoint> points,
) async {
  final cfg = project.externalTriangulation ??
      (points.isNotEmpty
          ? autoInferExternalTriangulationConfig(points)
          : ExternalTriangulationConfig.defaults(count: 2));
  final tri = solveExternalTriangulation(cfg, points);
  final content = buildExternalTriangulationDxfString(
    tri,
    project.projectTitle,
  );
  final base = sanitizeFileName(project.projectTitle);
  return saveOrShareExportBytes(
    fileName: '${base}_triangolazione.dxf',
    bytes: Uint8List.fromList(utf8.encode(content)),
    shareText: 'Triangolazione DXF - ${project.projectTitle}',
    mimeType: 'application/dxf',
    extensions: const ['dxf'],
  );
}

String buildPythonScriptString(
  SurveyProject project,
  List<SurveyPoint> points,
) {
  final baseName = sanitizeFileName(project.projectTitle);
  final safeTitle = (project.projectTitle.trim().isEmpty
          ? 'Rilievo Disto'
          : project.projectTitle.trim())
      .replaceAll('\\', '\\\\')
      .replaceAll('"', '\\"');
  final safeDt = project.surveyDateTime.trim().replaceAll('"', '\\"');
  final safeCoords = project.startCoordinates.trim().replaceAll('"', '\\"');
  final isInterno = project.surveyMode == SurveyMode.internoPlanimetrico;
  final countLabel = isInterno
      ? '${project.internalData?.rooms.length ?? 0} vani interni'
      : '${points.length} punti esportati';

  return '''#!/usr/bin/env python3
# -*- coding: utf-8 -*-
"""
Script di elaborazione rilievo Leica DISTO - $safeTitle
Generato automaticamente da Rilievo Disto ($countLabel).

Esempi d'uso:
  python ${baseName}_analisi.py --input $baseName.json
  python ${baseName}_analisi.py --input ${baseName}_pacchetto_completo.zip --estrai-foto
"""

from __future__ import annotations
import argparse
import csv
import json
import statistics
import zipfile
from pathlib import Path
from typing import Any

CANTIERE = "$safeTitle"
DATA_ORA_RILIEVO = "$safeDt"
COORDINATE_INIZIO = "$safeCoords"
PREFISSO_FILE = "$baseName"

def parse_float(valore: Any) -> float | None:
    if valore is None:
        return None
    testo = str(valore).strip().replace(",", ".")
    if not testo:
        return None
    try:
        return float(testo)
    except ValueError:
        return None

def main() -> None:
    parser = argparse.ArgumentParser(description="Analisi dati Rilievo Disto")
    parser.add_argument("--input", "-i", type=Path, help="File .zip, .json o .csv")
    parser.add_argument("--estrai-foto", action="store_true", help="Estrae foto da ZIP/XLSX")
    parser.add_argument("--out-dir", "-o", type=Path, default=Path("output_rilievo"))
    args = parser.parse_args()

    src = args.input
    if src is None:
        for cand in (
            Path(f"{PREFISSO_FILE}_pacchetto_completo.zip"),
            Path(f"{PREFISSO_FILE}.json"),
            Path(f"{PREFISSO_FILE}.csv"),
        ):
            if cand.exists():
                src = cand
                break
    if src is None or not src.exists():
        raise SystemExit(f"Specifica --input <{PREFISSO_FILE}.json|csv|zip>")

    if src.suffix.lower() == ".zip":
        with zipfile.ZipFile(src, "r") as zf:
            if args.estrai_foto:
                zf.extractall(args.out_dir)
            json_name = next((n for n in zf.namelist() if n.endswith(".json")), None)
            data = json.loads(zf.read(json_name).decode("utf-8")) if json_name else {}
    elif src.suffix.lower() == ".json":
        data = json.loads(src.read_text(encoding="utf-8"))
    else:
        with src.open("r", encoding="utf-8-sig", newline="") as f:
            data = {"righe_csv": list(csv.DictReader(f, delimiter=";"))}

    print(f"CANTIERE: {data.get('cantiere', CANTIERE)}")
    misure = [
        m
        for p in data.get("punti", [])
        if (m := parse_float(p.get("Misura_m"))) is not None
    ]
    if misure:
        print(f"Punti: {len(misure)} | Somma: {sum(misure):.3f} m | Media: {statistics.mean(misure):.3f} m")
    if data.get("vani"):
        for v in data["vani"]:
            print(f"Vano {v.get('nome')}: Sup={v.get('superficie_mq')} mq, Perim={v.get('perimetro_m')} m")

if __name__ == "__main__":
    main()
''';
}

String buildProjectJsonString(SurveyProject project, List<SurveyPoint> points) {
  final isInterno = project.surveyMode == SurveyMode.internoPlanimetrico;
  if (isInterno) {
    final data = project.internalData ?? createDefaultInternalData();
    final floorMap = {for (final f in data.floors) f.id: f.name};
    final roomMap = {for (final r in data.rooms) r.id: r.name};
    return const JsonEncoder.withIndent('  ').convert({
      'cantiere':
          project.projectTitle.isEmpty ? 'Rilievo Disto' : project.projectTitle,
      'modalita': 'INTERNO_PLANIMETRICO',
      'data_ora_rilievo': project.surveyDateTime,
      'coordinate_inizio': project.startCoordinates,
      'piani': data.floors
          .map((f) => {'id': f.id, 'nome': f.name, 'ordine': f.orderIndex})
          .toList(),
      'vani': data.rooms.map((r) {
        final s = solveRoomPolygon(r);
        return {
          'id': r.id,
          'piano': floorMap[r.floorId] ?? 'Piano',
          'nome': r.name,
          'altezza_locale_m': parseNumericMeasureM(r.ceilingHeightM),
          'superficie_mq': double.parse(s.areaSqm.toStringAsFixed(3)),
          'perimetro_m': double.parse(s.perimeterM.toStringAsFixed(3)),
          'angoli_gradi':
              s.anglesDeg.map((a) => double.parse(a.toStringAsFixed(2))).toList(),
          'squadro': {
            'stato': s.squarenessStatus.name,
            'titolo': s.squarenessTitle,
            'dettaglio': s.squarenessDetail,
            'delta_diagonali_mm': s.diagDiffMm,
            'metodo_solver': s.solverMethod.name,
            'errore_rms_mm': s.solverRmsErrorMm,
            'errore_max_mm': s.solverMaxErrorMm,
          },
          'pareti': r.walls.map((w) => w.toJson()).toList(),
          'diagonali': r.diagonals.map((d) => d.toJson()).toList(),
        };
      }).toList(),
      'varchi_spessori': data.passages
          .map((p) => {
                'piano': floorMap[p.floorId] ?? 'Piano',
                'da_vano': roomMap[p.fromRoomId] ?? p.fromRoomId,
                'a_vano': roomMap[p.toRoomId] ?? p.toRoomId,
                'varco': p.openingLabel,
                'spessore_muro_m': parseNumericMeasureM(p.wallThicknessM),
                'note': p.notes,
              })
          .toList(),
    });
  }

  final triCfg = project.externalTriangulation ??
      (points.isNotEmpty ? autoInferExternalTriangulationConfig(points) : null);
  final triRes = triCfg != null
      ? solveExternalTriangulation(triCfg, points)
      : null;

  return const JsonEncoder.withIndent('  ').convert({
    'cantiere':
        project.projectTitle.isEmpty ? 'Rilievo Disto' : project.projectTitle,
    'modalita': 'PUNTUALE',
    'data_ora_rilievo': project.surveyDateTime,
    'coordinate_inizio': project.startCoordinates,
    'punti': points.asMap().entries.map((entry) {
      final idx = entry.key;
      final pt = entry.value;
      final code = 'P${idx + 1}';
      final pos = resolvePointPlanPosition(pt, points);
      return {
        'ID': idx + 1,
        'Codice_Punto': code,
        'Data_Ora': _formatIsoLocal(pt.timestampMillis),
        'Modello_Disto': pt.distoModel.label,
        'Misura_m': parseNumericMeasureM(pt.measure) ?? pt.measure,
        'Misura_da_punto': pt.fromPoint,
        'A_punto': pt.toPoint,
        'Note': pt.notes,
        'Planimetria': project.getPlanLabel(pt.planIndex),
        'Plan_DA_X_pct': pos.fromParams != null
            ? double.parse(pos.fromParams!.xPct.toStringAsFixed(1))
            : null,
        'Plan_DA_Y_pct': pos.fromParams != null
            ? double.parse(pos.fromParams!.yPct.toStringAsFixed(1))
            : null,
        'Plan_A_X_pct': pos.toParams != null
            ? double.parse(pos.toParams!.xPct.toStringAsFixed(1))
            : null,
        'Plan_A_Y_pct': pos.toParams != null
            ? double.parse(pos.toParams!.yPct.toStringAsFixed(1))
            : null,
      };
    }).toList(),
    if (triRes != null)
      'triangolazione': {
        'stazioni': triRes.capisaldi
            .map((c) => {
                  'stazione': c.label,
                  'punti_associati': c.associatedPoints,
                  'X_m': c.x != null ? double.parse(c.x!.toStringAsFixed(4)) : null,
                  'Y_m': c.y != null ? double.parse(c.y!.toStringAsFixed(4)) : null,
                  'stato': c.status.name,
                  'note': c.statusNote,
                })
            .toList(),
        'coordinate_punti': triRes.points
            .map((p) => {
                  'punto': p.label,
                  'X_m': p.x != null ? double.parse(p.x!.toStringAsFixed(4)) : null,
                  'Y_m': p.y != null ? double.parse(p.y!.toStringAsFixed(4)) : null,
                  'stazioni_usate': p.links.map((l) => l.caposaldoLabel).toList(),
                  'distanze_m': {
                    for (final l in p.links)
                      l.caposaldoLabel: double.parse(l.distanceM.toStringAsFixed(4)),
                  },
                  'errore_rms_mm': p.rmsErrorMm,
                  'stato': p.status.name,
                  'verifica': p.statusMessage,
                })
            .toList(),
        'distanze_ricavate': triRes.derivedDistances
            .map((d) => {
                  'da': d.fromLabel,
                  'a': d.toLabel,
                  'distanza_m': double.parse(d.distanceM.toStringAsFixed(4)),
                  'misura_diretta_m': d.directMeasuredM,
                  'scarto_mm': d.deltaMm,
                  'chiusura': d.isClosingEdge,
                })
            .toList(),
      },
  });
}

String buildProjectCsvString(SurveyProject project, List<SurveyPoint> points) {
  String esc(String s) {
    final clean = s.replaceAll('"', '""');
    return '"$clean"';
  }
  final lines = <String>[];
  if (project.surveyMode == SurveyMode.internoPlanimetrico) {
    lines.add(
      '\uFEFFPiano;Vano;Parete;Totale_Parete_m;Somma_Parziali_m;Scarto_mm;Stato_Chiusura;Passo;Tipo_Segmento;Etichetta;Misura_m;H_Vano_m;Hp_Davanzale_m;Note',
    );
    final data = project.internalData ?? createDefaultInternalData();
    final floorMap = {for (final f in data.floors) f.id: f.name};
    for (final r in data.rooms) {
      final fName = floorMap[r.floorId] ?? 'Piano';
      for (final w in r.walls) {
        final ev = evaluateWallChain(w);
        if (w.totalLengthM.trim().isNotEmpty) {
          lines.add([
            fName,
            r.name,
            w.code,
            ev.totalM?.toStringAsFixed(3) ?? '',
            ev.partialsSumM > 0 ? ev.partialsSumM.toStringAsFixed(3) : '',
            ev.deltaMm?.toString() ?? '',
            ev.status.name,
            '0',
            'TOTALE_PARETE',
            'Totale ${w.code}',
            w.totalLengthM,
            '',
            '',
            w.notes,
          ].map(esc).join(';'));
        }
        for (int sIdx = 0; sIdx < w.segments.length; sIdx++) {
          final seg = w.segments[sIdx];
          lines.add([
            fName,
            r.name,
            w.code,
            ev.totalM?.toStringAsFixed(3) ?? '',
            ev.partialsSumM > 0 ? ev.partialsSumM.toStringAsFixed(3) : '',
            ev.deltaMm?.toString() ?? '',
            ev.status.name,
            '${sIdx + 1}',
            seg.kind == WallSegmentKind.apertura
                ? 'APERTURA_${seg.openingType?.name.toUpperCase() ?? "FINESTRA"}'
                : 'MURO',
            seg.label,
            seg.lengthM,
            seg.openingHeightM,
            seg.sillHeightM,
            seg.notes,
          ].map(esc).join(';'));
        }
      }
    }
  } else {
    lines.add(
      '\uFEFFID;Codice_Punto;Data_Ora;Modello_Disto;Misura_m;Misura_da_punto;A_punto;Note;Planimetria;Plan_DA_X_pct;Plan_DA_Y_pct;Plan_A_X_pct;Plan_A_Y_pct',
    );
    for (int i = 0; i < points.length; i++) {
      final p = points[i];
      final pos = resolvePointPlanPosition(p, points);
      lines.add([
        '${i + 1}',
        'P${i + 1}',
        _formatIsoLocal(p.timestampMillis),
        p.distoModel.label,
        p.measure.replaceAll(',', '.'),
        p.fromPoint,
        p.toPoint,
        p.notes,
        project.getPlanLabel(p.planIndex),
        pos.fromParams?.xPct.toStringAsFixed(1) ?? '',
        pos.fromParams?.yPct.toStringAsFixed(1) ?? '',
        pos.toParams?.xPct.toStringAsFixed(1) ?? '',
        pos.toParams?.yPct.toStringAsFixed(1) ?? '',
      ].map(esc).join(';'));
    }
    final csvTriCfg = project.externalTriangulation ??
        (points.isNotEmpty ? autoInferExternalTriangulationConfig(points) : null);
    if (csvTriCfg != null) {
      final tri = solveExternalTriangulation(
        csvTriCfg,
        points,
      );
      if (tri.capisaldi.isNotEmpty || tri.points.isNotEmpty) {
        lines.add('');
        lines.add('Tipo;Etichetta;X_m;Y_m;Riferimenti;Errore_RMS_mm;Verifica');
        for (final c in tri.capisaldi) {
          lines.add([
            'STAZIONE',
            c.label,
            c.x?.toStringAsFixed(3) ?? '',
            c.y?.toStringAsFixed(3) ?? '',
            c.associatedPoints.join(' '),
            c.rmsErrorMm?.toStringAsFixed(1) ?? '',
            c.statusNote,
          ].map(esc).join(';'));
        }
        for (final p in tri.points) {
          lines.add([
            'PUNTO',
            p.label,
            p.x?.toStringAsFixed(3) ?? '',
            p.y?.toStringAsFixed(3) ?? '',
            p.links
                .map((l) => '${l.caposaldoLabel}:${l.distanceM.toStringAsFixed(3)}')
                .join(' '),
            p.rmsErrorMm?.toStringAsFixed(1) ?? '',
            p.statusMessage,
          ].map(esc).join(';'));
        }
      }
      if (tri.derivedDistances.isNotEmpty) {
        lines.add('');
        lines.add('Distanza_Ricavata_Da;A;Distanza_m;Misura_Diretta_m;Scarto_mm;Tipo');
        for (final d in tri.derivedDistances) {
          lines.add([
            d.fromLabel,
            d.toLabel,
            d.distanceM.toStringAsFixed(3),
            d.directMeasuredM?.toStringAsFixed(3) ?? '',
            d.deltaMm?.toStringAsFixed(1) ?? '',
            d.isClosingEdge ? 'CHIUSURA' : 'CONSECUTIVA',
          ].map(esc).join(';'));
        }
      }
    }
  }
  return '${lines.join("\n")}\n';
}

Future<Uint8List> buildProjectXlsxBytes(
  SurveyProject project,
  List<SurveyPoint> points,
) async {
  if (project.surveyMode == SurveyMode.internoPlanimetrico) {
    final data = project.internalData ?? createDefaultInternalData();
    final floorMap = {for (final f in data.floors) f.id: f.name};
    final roomMap = {for (final r in data.rooms) r.id: r.name};

    final chainRows = <List<String>>[
      [
        'Piano',
        'Vano',
        'Parete',
        'Totale_Parete_m',
        'Somma_Parziali_m',
        'Scarto_mm',
        'Stato_Chiusura',
        'Passo',
        'Tipo_Segmento',
        'Etichetta',
        'Misura_m',
        'H_Vano_m',
        'Hp_Davanzale_m',
        'Note',
        'Foto_Schermo_DISTO',
        'Foto_Serramento',
      ],
    ];
    final chainImages = <XlsxCellImage>[];
    final chainHeights = <int, double>{};

    for (final room in data.rooms) {
      final fName = floorMap[room.floorId] ?? 'Piano';
      for (final wall in room.walls) {
        final ev = evaluateWallChain(wall);
        final statusStr = ev.status == WallClosureStatus.ok
            ? 'OK'
            : ev.status == WallClosureStatus.outOfTolerance
                ? 'FUORI TOLLERANZA'
                : ev.status.name;

        if (wall.totalLengthM.trim().isNotEmpty ||
            wall.totalScreenImgPath != null) {
          final rIdx = chainRows.length;
          final scrBytes = await _tryReadFileBytes(wall.totalScreenImgPath);
          if (scrBytes != null) {
            chainImages.add(XlsxCellImage(
              col: 14,
              row: rIdx,
              bytes: scrBytes,
              ext: XlsxCellImage.detectExt(scrBytes),
            ));
            chainHeights[rIdx] = 110;
          }
          chainRows.add([
            fName,
            room.name,
            wall.code,
            ev.totalM?.toStringAsFixed(3) ?? '',
            ev.partialsSumM > 0 ? ev.partialsSumM.toStringAsFixed(3) : '',
            ev.deltaMm?.toString() ?? '',
            statusStr,
            '0',
            'TOTALE_PARETE',
            'Totale ${wall.code}',
            wall.totalLengthM,
            '',
            '',
            wall.notes,
            scrBytes != null ? 'schermo.jpg' : '',
            '',
          ]);
        }

        for (int sIdx = 0; sIdx < wall.segments.length; sIdx++) {
          final seg = wall.segments[sIdx];
          final rIdx = chainRows.length;
          final scrBytes = await _tryReadFileBytes(seg.screenImgPath);
          final opBytes = await _tryReadFileBytes(seg.openingPhotoPath);
          if (scrBytes != null) {
            chainImages.add(XlsxCellImage(
              col: 14,
              row: rIdx,
              bytes: scrBytes,
              ext: XlsxCellImage.detectExt(scrBytes),
            ));
          }
          if (opBytes != null) {
            chainImages.add(XlsxCellImage(
              col: 15,
              row: rIdx,
              bytes: opBytes,
              ext: XlsxCellImage.detectExt(opBytes),
            ));
          }
          if (scrBytes != null || opBytes != null) {
            chainHeights[rIdx] = 110;
          }
          chainRows.add([
            fName,
            room.name,
            wall.code,
            ev.totalM?.toStringAsFixed(3) ?? '',
            ev.partialsSumM > 0 ? ev.partialsSumM.toStringAsFixed(3) : '',
            ev.deltaMm?.toString() ?? '',
            statusStr,
            '${sIdx + 1}',
            seg.kind == WallSegmentKind.apertura
                ? 'APERTURA_${seg.openingType?.name.toUpperCase() ?? "FINESTRA"}'
                : 'MURO',
            seg.label,
            seg.lengthM,
            seg.openingHeightM,
            seg.sillHeightM,
            seg.notes,
            scrBytes != null ? 'schermo.jpg' : '',
            opBytes != null ? 'serramento.jpg' : '',
          ]);
        }
      }
    }

    final roomRows = <List<String>>[
      [
        'Piano',
        'Vano',
        'Superficie_mq',
        'Perimetro_m',
        'H_Locale_m',
        'Diagonali_Misurate',
        'Delta_Diag_mm',
        'Stato_Squadro',
        'Note_Squadro',
        'Planimetria_Vano',
      ],
    ];
    final roomImages = <XlsxCellImage>[];
    final roomHeights = <int, double>{};

    for (final room in data.rooms) {
      final fName = floorMap[room.floorId] ?? 'Piano';
      final solved = solveRoomPolygon(room);
      final rIdx = roomRows.length;
      final pngBytes =
          await renderRoomSchematicPlanPng(room, fName, data.passages);
      if (pngBytes != null) {
        roomImages.add(XlsxCellImage(
          col: 9,
          row: rIdx,
          bytes: pngBytes,
          ext: 'png',
        ));
        roomHeights[rIdx] = 200;
      }
      final diagStr = room.diagonals
          .map((d) =>
              '${formatDiagonalLabel(d.fromVertexIndex, d.toVertexIndex, room.walls.length, d.code)} = ${d.lengthM.isEmpty ? "—" : d.lengthM} m')
          .join('; ');
      roomRows.add([
        fName,
        room.name,
        solved.areaSqm.toStringAsFixed(2),
        solved.perimeterM.toStringAsFixed(2),
        room.ceilingHeightM,
        diagStr,
        solved.diagDiffMm?.toString() ?? '',
        solved.squarenessTitle,
        solved.squarenessDetail,
        pngBytes != null ? '${sanitizeFileName(room.name)}_schema.png' : '',
      ]);
    }

    final extraRows = <List<String>>[
      [
        'Piano',
        'Tipo',
        'Vano_o_Da',
        'A_Vano',
        'Codice_o_Varco',
        'Etichetta_Vertici',
        'Misura_o_Spessore_m',
        'Note',
      ],
    ];
    for (final room in data.rooms) {
      final fName = floorMap[room.floorId] ?? 'Piano';
      for (final d in room.diagonals) {
        extraRows.add([
          fName,
          'DIAGONALE',
          room.name,
          '',
          d.code,
          formatDiagonalLabel(
            d.fromVertexIndex,
            d.toVertexIndex,
            room.walls.length,
          ),
          d.lengthM,
          d.notes,
        ]);
      }
    }
    for (final p in data.passages) {
      extraRows.add([
        floorMap[p.floorId] ?? 'Piano',
        'SPESSORE_MURO',
        roomMap[p.fromRoomId] ?? p.fromRoomId,
        roomMap[p.toRoomId] ?? p.toRoomId,
        p.openingLabel,
        'Collegamento tra vani',
        p.wallThicknessM,
        p.notes,
      ]);
    }

    final sheets = [
      XlsxWorksheetData(
        name: 'Catena_Pareti',
        rows: chainRows,
        colWidths: const [14, 16, 8, 15, 16, 11, 22, 7, 18, 18, 12, 11, 13, 22, 26, 26],
        rowHeights: chainHeights,
        images: chainImages,
      ),
      XlsxWorksheetData(
        name: 'Vani_Squadro_Planimetrie',
        rows: roomRows,
        colWidths: const [14, 18, 14, 13, 12, 34, 14, 28, 42, 46],
        rowHeights: roomHeights,
        images: roomImages,
      ),
      if (extraRows.length > 1)
        XlsxWorksheetData(
          name: 'Diagonali_e_Varchi',
          rows: extraRows,
          colWidths: const [14, 15, 18, 18, 16, 30, 18, 24],
        ),
    ];
    return buildXlsxWorkbookBytes(sheets);
  }

  // Esterno / Puntuale XLSX with embedded photos & planimetries
  final hasAnyRefDa = points.any((p) => p.refDaImgPath != null);
  final hasAnyPlan = project.activePlans.isNotEmpty;

  final headers = <String>[
    'ID',
    'Codice_Punto',
    'Data_Ora',
    'Modello_Disto',
    'Misura_m',
    'Misura_da_punto',
    'A_punto',
    'Note',
    'Planimetria',
    'Plan_DA_X_pct',
    'Plan_DA_Y_pct',
    'Plan_A_X_pct',
    'Plan_A_Y_pct',
    'Foto_dello_schermo',
    if (hasAnyRefDa) 'Riferimento_punto_DA',
    'Riferimento_punto_A',
    if (hasAnyPlan) 'Planimetria_Quota',
  ];

  final rows = <List<String>>[headers];
  final images = <XlsxCellImage>[];
  final rowHeights = <int, double>{};

  for (int idx = 0; idx < points.length; idx++) {
    final pt = points[idx];
    final code = 'P${idx + 1}';
    final rIdx = rows.length;
    final pos = resolvePointPlanPosition(pt, points);

    final screenCol = 13;
    final refDaCol = hasAnyRefDa ? 14 : -1;
    final refACol = hasAnyRefDa ? 15 : 14;
    final planQuotaCol = hasAnyPlan ? refACol + 1 : -1;

    bool hasRowImage = false;
    final scrBytes = await _tryReadFileBytes(pt.screenImgPath);
    if (scrBytes != null) {
      images.add(XlsxCellImage(
        col: screenCol,
        row: rIdx,
        bytes: scrBytes,
        ext: XlsxCellImage.detectExt(scrBytes),
      ));
      hasRowImage = true;
    }

    Uint8List? refDaBytes;
    if (hasAnyRefDa && refDaCol >= 0) {
      refDaBytes = await _tryReadFileBytes(pt.refDaImgPath);
      if (refDaBytes != null) {
        images.add(XlsxCellImage(
          col: refDaCol,
          row: rIdx,
          bytes: refDaBytes,
          ext: XlsxCellImage.detectExt(refDaBytes),
        ));
        hasRowImage = true;
      }
    }

    final refABytes = await _tryReadFileBytes(pt.refAImgPath);
    if (refABytes != null) {
      images.add(XlsxCellImage(
        col: refACol,
        row: rIdx,
        bytes: refABytes,
        ext: XlsxCellImage.detectExt(refABytes),
      ));
      hasRowImage = true;
    }

    String quotaCaption = '';
    if (hasAnyPlan && planQuotaCol >= 0) {
      final basePlanPath = project.getPlanImgPath(pt.planIndex);
      if (basePlanPath != null &&
          (pos.fromParams != null || pos.toParams != null)) {
        final qBytes = await renderRowQuotaPlanPng(
          basePlanPath,
          fromParams: pos.fromParams,
          toParams: pos.toParams,
          fromLabel: pt.fromPoint.isEmpty ? 'DA' : pt.fromPoint,
          toLabel: pt.toPoint.isEmpty ? code : pt.toPoint,
          measureLabel: formatMeasureQuotaLabel(pt.measure),
        );
        if (qBytes != null) {
          images.add(XlsxCellImage(
            col: planQuotaCol,
            row: rIdx,
            bytes: qBytes,
            ext: 'png',
          ));
          quotaCaption = '${pt.fromPoint} → ${pt.toPoint}';
          hasRowImage = true;
        }
      }
    }

    if (hasRowImage) rowHeights[rIdx] = 114;

    rows.add([
      '${idx + 1}',
      code,
      _formatIsoLocal(pt.timestampMillis),
      pt.distoModel.label,
      pt.measure.replaceAll(',', '.'),
      pt.fromPoint,
      pt.toPoint,
      pt.notes,
      project.getPlanLabel(pt.planIndex),
      pos.fromParams?.xPct.toStringAsFixed(1) ?? '',
      pos.fromParams?.yPct.toStringAsFixed(1) ?? '',
      pos.toParams?.xPct.toStringAsFixed(1) ?? '',
      pos.toParams?.yPct.toStringAsFixed(1) ?? '',
      scrBytes != null ? 'foto/${code}_schermo.jpg' : '',
      if (hasAnyRefDa) refDaBytes != null ? 'foto/${code}_rif_DA.jpg' : '',
      refABytes != null ? 'foto/${code}_rif_A.jpg' : '',
      if (hasAnyPlan)
        quotaCaption.isNotEmpty
            ? quotaCaption
            : '${project.getPlanLabel(pt.planIndex)} (nessun pin)',
    ]);
  }

  final sheets = <XlsxWorksheetData>[
    XlsxWorksheetData(
      name: 'Rilievo_Disto',
      rows: rows,
      colWidths: [
        6, 14, 20, 15, 13, 24, 24, 26, 13, 13, 13, 13, 13, 26,
        if (hasAnyRefDa) 26,
        26,
        if (hasAnyPlan) 32,
      ],
      rowHeights: rowHeights,
      images: images,
    ),
  ];

  // Overview sheet for all annotated planimetrie
  final planRows = <List<String>>[
    ['Planimetria generale annotata', 'Dettagli'],
  ];
  final planImages = <XlsxCellImage>[];
  final planHeights = <int, double>{};

  for (final plan in project.activePlans) {
    final markers = resolvePlanOverlayMarkers(points, plan.index, excludePointId: 0);
    final comp = await renderCompositePlanPng(
      plan.imgPath,
      markers,
      resolvePlanQuotaSegments(points, plan.index),
    );
    if (comp != null) {
      final rIdx = planRows.length;
      planImages.add(XlsxCellImage(
        col: 0,
        row: rIdx,
        bytes: comp,
        ext: 'png',
      ));
      planHeights[rIdx] = 280;
      planRows.add([
        '${plan.displayName} — visione generale',
        '${markers.length} pin',
      ]);
    }
  }

  if (planImages.isNotEmpty) {
    sheets.add(XlsxWorksheetData(
      name: 'Planimetrie',
      rows: planRows,
      colWidths: const [90, 34],
      rowHeights: planHeights,
      images: planImages,
    ));
  }

  final xlsxTriCfg = project.externalTriangulation ??
      (points.isNotEmpty ? autoInferExternalTriangulationConfig(points) : null);
  if (xlsxTriCfg != null) {
    final tri = solveExternalTriangulation(
      xlsxTriCfg,
      points,
    );
    if (tri.capisaldi.isNotEmpty || tri.points.isNotEmpty) {
      final triRows = <List<String>>[
        [
          'Tipo',
          'Etichetta',
          'X_m',
          'Y_m',
          'Stazioni / Punti associati',
          'Misure (m)',
          'Errore_RMS_mm',
          'Verifica',
        ],
        for (final c in tri.capisaldi)
          [
            'STAZIONE',
            c.label,
            c.x?.toStringAsFixed(3) ?? '',
            c.y?.toStringAsFixed(3) ?? '',
            c.associatedPoints.join(' '),
            '',
            c.rmsErrorMm?.toStringAsFixed(1) ?? '',
            c.statusNote,
          ],
        for (final p in tri.points)
          [
            'PUNTO',
            p.label,
            p.x?.toStringAsFixed(3) ?? '',
            p.y?.toStringAsFixed(3) ?? '',
            p.links.map((l) => l.caposaldoLabel).join(' '),
            p.links
                .map((l) => '${l.caposaldoLabel}:${l.distanceM.toStringAsFixed(3)}')
                .join(' | '),
            p.rmsErrorMm?.toStringAsFixed(1) ?? '',
            p.statusMessage,
          ],
      ];
      sheets.add(XlsxWorksheetData(
        name: 'Coordinate_Triangolate',
        rows: triRows,
        colWidths: const [13, 12, 12, 12, 24, 30, 15, 36],
        rowHeights: const {},
        images: const [],
      ));
    }
    if (tri.derivedDistances.isNotEmpty) {
      final distRows = <List<String>>[
        [
          'Da_Punto',
          'A_Punto',
          'Distanza_Calcolata_m',
          'Misura_Diretta_m',
          'Scarto_mm',
          'Tipo',
        ],
        for (final d in tri.derivedDistances)
          [
            d.fromLabel,
            d.toLabel,
            d.distanceM.toStringAsFixed(3),
            d.directMeasuredM?.toStringAsFixed(3) ?? '',
            d.deltaMm?.toStringAsFixed(1) ?? '',
            d.isClosingEdge ? 'Chiusura' : 'Contorno',
          ],
      ];
      sheets.add(XlsxWorksheetData(
        name: 'Distanze_Ricavate',
        rows: distRows,
        colWidths: const [14, 14, 22, 18, 14, 16],
        rowHeights: const {},
        images: const [],
      ));
    }
  }

  return buildXlsxWorkbookBytes(sheets);
}

Future<ExportDeliveryResult> shareExportFormat(
  SurveyProject project,
  List<SurveyPoint> points,
  String format,
) async {
  final base = sanitizeFileName(project.projectTitle);
  final fmt = format.toUpperCase();

  if (fmt == 'PROJECTZIP' || fmt == 'PROJECT_ZIP') {
    return exportEditableProjectPackage(project, points);
  }
  if (fmt == 'DXF') {
    if (project.surveyMode == SurveyMode.internoPlanimetrico) {
      return shareBuildingDxf(project);
    } else {
      return shareExternalTriangulationDxf(project, points);
    }
  }
  if (fmt == 'XLSX') {
    final bytes = await buildProjectXlsxBytes(project, points);
    return saveOrShareExportBytes(
      fileName: '$base.xlsx',
      bytes: bytes,
      shareText: 'Export Excel $base',
      mimeType:
          'application/vnd.openxmlformats-officedocument.spreadsheetml.sheet',
      extensions: const ['xlsx'],
    );
  }
  if (fmt == 'JSON') {
    final bytes = Uint8List.fromList(
      utf8.encode(buildProjectJsonString(project, points)),
    );
    return saveOrShareExportBytes(
      fileName: '$base.json',
      bytes: bytes,
      shareText: 'Export JSON $base',
      mimeType: 'application/json',
      extensions: const ['json'],
    );
  }
  if (fmt == 'CSV') {
    final bytes = Uint8List.fromList(
      utf8.encode(buildProjectCsvString(project, points)),
    );
    return saveOrShareExportBytes(
      fileName: '$base.csv',
      bytes: bytes,
      shareText: 'Export CSV $base',
      mimeType: 'text/csv',
      extensions: const ['csv'],
    );
  }
  if (fmt == 'PYTHON') {
    final bytes = Uint8List.fromList(
      utf8.encode(buildPythonScriptString(project, points)),
    );
    return saveOrShareExportBytes(
      fileName: '${base}_analisi.py',
      bytes: bytes,
      shareText: 'Script Python $base',
      mimeType: 'text/x-python',
      extensions: const ['py'],
    );
  }

  // ZIP complete bundle
  final archive = Archive();
  final xlsxBytes = await buildProjectXlsxBytes(project, points);
  final jsonBytes = utf8.encode(buildProjectJsonString(project, points));
  final csvBytes = utf8.encode(buildProjectCsvString(project, points));
  final pyBytes = utf8.encode(buildPythonScriptString(project, points));

  archive.addFile(ArchiveFile('$base.xlsx', xlsxBytes.length, xlsxBytes));
  archive.addFile(ArchiveFile('$base.json', jsonBytes.length, jsonBytes));
  archive.addFile(ArchiveFile('$base.csv', csvBytes.length, csvBytes));
  archive.addFile(ArchiveFile('${base}_analisi.py', pyBytes.length, pyBytes));

  if (project.surveyMode == SurveyMode.internoPlanimetrico) {
    final data = project.internalData ?? createDefaultInternalData();
    final dxfBytes = utf8.encode(buildBuildingDxfString(data));
    archive.addFile(
      ArchiveFile('${base}_planimetria.dxf', dxfBytes.length, dxfBytes),
    );
    final floorMap = {for (final f in data.floors) f.id: f.name};
    final usedRoomKeys = <String>{};
    for (int rIdx = 0; rIdx < data.rooms.length; rIdx++) {
      final room = data.rooms[rIdx];
      final fName = floorMap[room.floorId] ?? 'Piano';
      final baseRoomKey = sanitizeFileName(room.name);
      var roomKey = baseRoomKey;
      if (!usedRoomKeys.add(roomKey)) {
        roomKey = '${sanitizeFileName(fName)}_$baseRoomKey';
        var dupIdx = 2;
        while (!usedRoomKeys.add(roomKey)) {
          roomKey = '${sanitizeFileName(fName)}_${baseRoomKey}_$dupIdx';
          dupIdx++;
        }
      }
      final sch = await renderRoomSchematicPlanPng(room, fName, data.passages);
      if (sch != null) {
        archive.addFile(
          ArchiveFile(
            'planimetrie_vani/${roomKey}_schema.png',
            sch.length,
            sch,
          ),
        );
      }
      for (final w in room.walls) {
        final wBytes = await _tryReadFileBytes(w.totalScreenImgPath);
        if (wBytes != null) {
          archive.addFile(ArchiveFile(
            'foto_interne/${roomKey}_${w.code}_tot.jpg',
            wBytes.length,
            wBytes,
          ));
        }
        for (int sIdx = 0; sIdx < w.segments.length; sIdx++) {
          final seg = w.segments[sIdx];
          final sBytes = await _tryReadFileBytes(seg.screenImgPath);
          if (sBytes != null) {
            archive.addFile(ArchiveFile(
              'foto_interne/${roomKey}_${w.code}_s${sIdx + 1}_disto.jpg',
              sBytes.length,
              sBytes,
            ));
          }
          final oBytes = await _tryReadFileBytes(seg.openingPhotoPath);
          if (oBytes != null) {
            archive.addFile(ArchiveFile(
              'foto_interne/${roomKey}_${w.code}_s${sIdx + 1}_serramento.jpg',
              oBytes.length,
              oBytes,
            ));
          }
        }
        for (final op in w.openings) {
          final opKey = sanitizeFileName(op.label);
          if (op.hasDetailPhoto) {
            if (op.photoQuotes.isNotEmpty || op.detailNotes.trim().isNotEmpty) {
              final annPng = await renderOpeningAnnotatedPhotoPng(
                op.detailPhotoPath!,
                op.photoQuotes,
                notes: op.detailNotes,
                title: '${room.name} (${w.code}) · ${op.label}',
              );
              if (annPng != null) {
                archive.addFile(ArchiveFile(
                  'foto_interne/${roomKey}_${w.code}_${opKey}_particolare_quotato.png',
                  annPng.length,
                  annPng,
                ));
              }
            } else {
              final rawOpBytes = await _tryReadFileBytes(op.detailPhotoPath);
              if (rawOpBytes != null) {
                archive.addFile(ArchiveFile(
                  'foto_interne/${roomKey}_${w.code}_${opKey}_particolare.jpg',
                  rawOpBytes.length,
                  rawOpBytes,
                ));
              }
            }
          }
          if (op.hasJambProfile) {
            final jambPng =
                await renderOpeningJambProfilePng(op, room.name, w.code);
            if (jambPng != null) {
              archive.addFile(ArchiveFile(
                'sagome_luci/${roomKey}_${w.code}_${opKey}_sagoma.png',
                jambPng.length,
                jambPng,
              ));
            }
          }
        }
      }
    }
  } else {
    final triCfg = project.externalTriangulation ??
        (points.isNotEmpty ? autoInferExternalTriangulationConfig(points) : null);
    if (triCfg != null) {
      final tri = solveExternalTriangulation(triCfg, points);
      if (tri.capisaldi.any((c) => c.isSolved) || tri.okPointsCount > 0) {
        final dxfBytes = utf8.encode(
          buildExternalTriangulationDxfString(tri, project.projectTitle),
        );
        archive.addFile(
          ArchiveFile('${base}_triangolazione.dxf', dxfBytes.length, dxfBytes),
        );
      }
    }
    for (int i = 0; i < points.length; i++) {
      final p = points[i];
      final code = 'P${i + 1}';
      final sb = await _tryReadFileBytes(p.screenImgPath);
      if (sb != null) {
        archive.addFile(ArchiveFile('foto/${code}_schermo.jpg', sb.length, sb));
      }
      final da = await _tryReadFileBytes(p.refDaImgPath);
      if (da != null) {
        archive.addFile(ArchiveFile('foto/${code}_rif_DA.jpg', da.length, da));
      }
      final a = await _tryReadFileBytes(p.refAImgPath);
      if (a != null) {
        archive.addFile(ArchiveFile('foto/${code}_rif_A.jpg', a.length, a));
      }
    }
    for (final plan in project.activePlans) {
      final comp = await renderCompositePlanPng(
        plan.imgPath,
        resolvePlanOverlayMarkers(points, plan.index, excludePointId: 0),
        resolvePlanQuotaSegments(points, plan.index),
      );
      if (comp != null) {
        archive.addFile(ArchiveFile(
          'planimetrie/${base}_planimetria_${plan.index}_annotata.png',
          comp.length,
          comp,
        ));
      }
    }
  }

  final zipData = ZipEncoder().encode(archive);
  return saveOrShareExportBytes(
    fileName: '${base}_pacchetto_completo.zip',
    bytes: Uint8List.fromList(zipData),
    shareText: 'Pacchetto ZIP completo $base',
    mimeType: 'application/zip',
    extensions: const ['zip'],
  );
}
