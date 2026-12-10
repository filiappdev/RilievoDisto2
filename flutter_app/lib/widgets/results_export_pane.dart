import 'package:flutter/material.dart';
import '../models/survey_models.dart';
import '../services/export_service.dart';
import '../services/internal_geometry.dart';

class ResultsExportPane extends StatelessWidget {
  final SurveyProject activeProject;
  final List<SurveyPoint> projectPoints;

  const ResultsExportPane({
    super.key,
    required this.activeProject,
    required this.projectPoints,
  });

  Future<void> _doExport(BuildContext context, String format) async {
    try {
      await shareExportFormat(activeProject, projectPoints, format);
    } catch (e) {
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Errore esportazione $format: $e')),
        );
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final isInterno =
        activeProject.surveyMode == SurveyMode.internoPlanimetrico;
    final data = activeProject.internalData ?? createDefaultInternalData();

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Card(
          margin: EdgeInsets.zero,
          child: Padding(
            padding: const EdgeInsets.all(12),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                const Text(
                  'Esporta Rilievo',
                  style: TextStyle(fontSize: 15, fontWeight: FontWeight.w800),
                ),
                const SizedBox(height: 8),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    if (isInterno)
                      FilledButton.icon(
                        style: FilledButton.styleFrom(
                            backgroundColor: const Color(0xFFE30613)),
                        onPressed: () => _doExport(context, 'DXF'),
                        icon: const Icon(Icons.architecture, size: 17),
                        label: const Text('DXF AutoCAD'),
                      ),
                    FilledButton.tonalIcon(
                      onPressed: () => _doExport(context, 'CSV'),
                      icon: const Icon(Icons.table_chart_outlined, size: 17),
                      label: const Text('CSV'),
                    ),
                    FilledButton.tonalIcon(
                      onPressed: () => _doExport(context, 'JSON'),
                      icon: const Icon(Icons.code, size: 17),
                      label: const Text('JSON'),
                    ),
                    FilledButton.tonalIcon(
                      onPressed: () => _doExport(context, 'ZIP'),
                      icon: const Icon(Icons.archive_outlined, size: 17),
                      label: const Text('Pacchetto ZIP'),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
        const SizedBox(height: 10),
        if (isInterno)
          ...data.rooms.map((room) {
            final solved = solveRoomPolygon(room);
            return Card(
              margin: const EdgeInsets.only(bottom: 8),
              child: Padding(
                padding: const EdgeInsets.all(12),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Row(
                      children: [
                        Expanded(
                          child: Text(
                            room.name,
                            style: const TextStyle(
                                fontSize: 15, fontWeight: FontWeight.w800),
                          ),
                        ),
                        Chip(
                          label: Text(
                            '${solved.areaSqm.toStringAsFixed(2)} m²',
                            style: const TextStyle(fontWeight: FontWeight.w700),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 4),
                    Text(
                      '${solved.squarenessTitle} · ${solved.squarenessDetail}',
                      style: const TextStyle(fontSize: 12.5),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      'Perimetro: ${solved.perimeterM.toStringAsFixed(2)} m · Solver: ${solved.solverMethod.name}'
                      '${solved.solverRmsErrorMm != null ? " (RMS ${solved.solverRmsErrorMm!.toStringAsFixed(1)} mm · Max ${solved.solverMaxErrorMm!.toStringAsFixed(1)} mm)" : ""}',
                      style: const TextStyle(
                          fontSize: 11.5, color: Color(0xFF64748B)),
                    ),
                    if (solved.anglesDeg.isNotEmpty) ...[
                      const SizedBox(height: 6),
                      Wrap(
                        spacing: 6,
                        runSpacing: 4,
                        children: List.generate(solved.anglesDeg.length, (i) {
                          final lbl = i < room.sketchVertices.length
                              ? room.sketchVertices[i].label
                              : 'V$i';
                          return Container(
                            padding: const EdgeInsets.symmetric(
                                horizontal: 7, vertical: 3),
                            decoration: BoxDecoration(
                              color: Colors.grey.withAlpha(30),
                              borderRadius: BorderRadius.circular(6),
                            ),
                            child: Text(
                              '∠$lbl ${solved.anglesDeg[i].toStringAsFixed(1)}°',
                              style: const TextStyle(fontSize: 11),
                            ),
                          );
                        }),
                      ),
                    ],
                  ],
                ),
              ),
            );
          })
        else
          Card(
            margin: EdgeInsets.zero,
            child: Padding(
              padding: const EdgeInsets.all(12),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Text(
                    'Punti registrati (${projectPoints.length})',
                    style: const TextStyle(
                        fontSize: 14, fontWeight: FontWeight.w700),
                  ),
                  const SizedBox(height: 8),
                  if (projectPoints.isEmpty)
                    const Text('Nessun punto acquisito in questo cantiere.')
                  else
                    ...projectPoints.asMap().entries.map((e) {
                      final p = e.value;
                      return ListTile(
                        dense: true,
                        leading: CircleAvatar(
                          radius: 14,
                          backgroundColor: const Color(0xFFE30613),
                          child: Text(
                            '${e.key + 1}',
                            style: const TextStyle(
                                color: Colors.white, fontSize: 11),
                          ),
                        ),
                        title: Text('${p.measure} m (${p.fromPoint} → ${p.toPoint})'),
                        subtitle: p.notes.isNotEmpty ? Text(p.notes) : null,
                      );
                    }),
                ],
              ),
            ),
          ),
      ],
    );
  }
}
