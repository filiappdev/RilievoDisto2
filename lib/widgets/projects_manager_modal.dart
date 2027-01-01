import 'package:flutter/material.dart';
import '../models/survey_models.dart';

Future<void> showProjectsManagerModal(
  BuildContext context, {
  required List<SurveyProject> projects,
  required String activeProjectId,
  required Map<String, int> pointCountsByProject,
  required Future<void> Function(String projectId, ExportFormat format)
      onExportProject,
  required void Function(String projectId, {bool unlockIfClosed})
      onSelectProject,
  required VoidCallback onCreateNewProject,
  Future<bool> Function()? onImportProjectPackage,
  required ValueChanged<String> onDeleteProject,
}) {
  return showDialog<void>(
    context: context,
    builder: (_) => ProjectsManagerModal(
      projects: projects,
      activeProjectId: activeProjectId,
      pointCountsByProject: pointCountsByProject,
      onExportProject: onExportProject,
      onSelectProject: onSelectProject,
      onCreateNewProject: onCreateNewProject,
      onImportProjectPackage: onImportProjectPackage,
      onDeleteProject: onDeleteProject,
    ),
  );
}

class ProjectsManagerModal extends StatefulWidget {
  final List<SurveyProject> projects;
  final String activeProjectId;
  final Map<String, int> pointCountsByProject;
  final Future<void> Function(String projectId, ExportFormat format)
      onExportProject;
  final void Function(String projectId, {bool unlockIfClosed}) onSelectProject;
  final VoidCallback onCreateNewProject;
  final Future<bool> Function()? onImportProjectPackage;
  final ValueChanged<String> onDeleteProject;

  const ProjectsManagerModal({
    super.key,
    required this.projects,
    required this.activeProjectId,
    required this.pointCountsByProject,
    required this.onExportProject,
    required this.onSelectProject,
    required this.onCreateNewProject,
    this.onImportProjectPackage,
    required this.onDeleteProject,
  });

  @override
  State<ProjectsManagerModal> createState() => _ProjectsManagerModalState();
}

class _ProjectsManagerModalState extends State<ProjectsManagerModal> {
  String? _confirmDeleteId;
  bool _isExporting = false;

  String _formatDate(String raw, int fallbackMillis) {
    if (raw.trim().isNotEmpty) return raw.replaceAll('T', ' ');
    final d = DateTime.fromMillisecondsSinceEpoch(fallbackMillis);
    String pad(int n) => n.toString().padLeft(2, '0');
    return '${pad(d.day)}/${pad(d.month)}/${d.year} ${pad(d.hour)}:${pad(d.minute)}';
  }

  Future<void> _triggerExport(String projectId, ExportFormat format) async {
    if (_isExporting) return;
    setState(() => _isExporting = true);
    try {
      await widget.onExportProject(projectId, format);
    } finally {
      if (mounted) setState(() => _isExporting = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final bg = isDark ? const Color(0xFF1E1B18) : const Color(0xFFFAF9F6);
    final borderCol =
        isDark ? const Color(0xFF57534E) : const Color(0xFFA8A29E);
    final mutedText =
        isDark ? const Color(0xFFA8A29E) : const Color(0xFF57534E);

    return Dialog(
      backgroundColor: bg,
      insetPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 20),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(20),
        side: BorderSide(color: borderCol.withAlpha(140)),
      ),
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 640, maxHeight: 680),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            // Header
            Container(
              padding: const EdgeInsets.fromLTRB(16, 14, 10, 12),
              decoration: BoxDecoration(
                border: Border(
                  bottom: BorderSide(color: borderCol.withAlpha(90)),
                ),
              ),
              child: Row(
                children: [
                  const Icon(Icons.folder_open,
                      color: Color(0xFFEA580C), size: 22),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        const Text(
                          'Archivio progetti in memoria',
                          style: TextStyle(
                            fontSize: 15.5,
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                        Text(
                          'Riapri un rilievo o scarica Excel (con foto nelle celle), CSV, JSON, script Python e ZIP',
                          style: TextStyle(fontSize: 11.5, color: mutedText),
                        ),
                      ],
                    ),
                  ),
                  IconButton(
                    onPressed: () => Navigator.of(context).pop(),
                    icon: const Icon(Icons.close),
                    tooltip: 'Chiudi elenco progetti',
                  ),
                ],
              ),
            ),

            // Projects List
            Expanded(
              child: ListView.separated(
                padding: const EdgeInsets.all(14),
                itemCount: widget.projects.length,
                separatorBuilder: (_, __) => const SizedBox(height: 10),
                itemBuilder: (context, idx) {
                  final proj = widget.projects[idx];
                  final isCurrent = proj.id == widget.activeProjectId;
                  final ptsCount = widget.pointCountsByProject[proj.id] ?? 0;
                  final isInterno =
                      proj.surveyMode == SurveyMode.internoPlanimetrico;
                  final roomsCount = proj.internalData?.rooms.length ?? 0;
                  final wallsCount = proj.internalData?.rooms
                          .fold<int>(0, (s, r) => s + r.walls.length) ??
                      0;
                  final title = proj.projectTitle.trim().isNotEmpty
                      ? proj.projectTitle.trim()
                      : 'Progetto senza nome';
                  final hasFloorBg = proj.internalData?.floors.any(
                          (f) => f.backgroundImagePath != null &&
                              f.backgroundImagePath!.isNotEmpty) ??
                      false;
                  final hasAnyPlan = proj.activePlans.isNotEmpty || hasFloorBg;
                  final canDownload = isInterno
                      ? (roomsCount > 0 || hasAnyPlan)
                      : (ptsCount > 0 || hasAnyPlan);
                  final isClosed = proj.status == ProjectStatus.closed;

                  return Container(
                    padding: const EdgeInsets.all(12),
                    decoration: BoxDecoration(
                      color: isCurrent
                          ? (isDark
                              ? const Color(0xFF292420)
                              : const Color(0xFFF1EFEA))
                          : (isDark
                              ? const Color(0xFF24201C)
                              : const Color(0xFFFAF9F6)),
                      borderRadius: BorderRadius.circular(14),
                      border: Border.all(
                        color: isCurrent
                            ? const Color(0xFFEA580C)
                            : borderCol.withAlpha(115),
                        width: isCurrent ? 1.5 : 1.0,
                      ),
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Row(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Wrap(
                                    spacing: 6,
                                    runSpacing: 4,
                                    crossAxisAlignment:
                                        WrapCrossAlignment.center,
                                    children: [
                                      Text(
                                        title,
                                        style: const TextStyle(
                                          fontSize: 14,
                                          fontWeight: FontWeight.w800,
                                        ),
                                      ),
                                      Container(
                                        padding: const EdgeInsets.symmetric(
                                          horizontal: 6,
                                          vertical: 2,
                                        ),
                                        decoration: BoxDecoration(
                                          color: (isInterno
                                                  ? const Color(0xFF1D6F42)
                                                  : const Color(0xFFEA580C))
                                              .withAlpha(30),
                                          borderRadius:
                                              BorderRadius.circular(6),
                                        ),
                                        child: Text(
                                          isInterno ? 'Interno' : 'Esterno',
                                          style: TextStyle(
                                            fontSize: 10,
                                            fontWeight: FontWeight.w700,
                                            color: isInterno
                                                ? const Color(0xFF1D6F42)
                                                : const Color(0xFFEA580C),
                                          ),
                                        ),
                                      ),
                                      if (isCurrent)
                                        const Row(
                                          mainAxisSize: MainAxisSize.min,
                                          children: [
                                            Icon(
                                              Icons.check_circle_outline,
                                              size: 13,
                                              color: Color(0xFFEA580C),
                                            ),
                                            SizedBox(width: 3),
                                            Text(
                                              'Aperto ora',
                                              style: TextStyle(
                                                fontSize: 11,
                                                fontWeight: FontWeight.w700,
                                                color: Color(0xFFEA580C),
                                              ),
                                            ),
                                          ],
                                        ),
                                    ],
                                  ),
                                  const SizedBox(height: 4),
                                  Wrap(
                                    spacing: 6,
                                    runSpacing: 3,
                                    crossAxisAlignment:
                                        WrapCrossAlignment.center,
                                    children: [
                                      Text(
                                        _formatDate(
                                          proj.surveyDateTime,
                                          proj.createdAtMillis,
                                        ),
                                        style: TextStyle(
                                          fontFamily: 'monospace',
                                          fontSize: 11.5,
                                          color: mutedText,
                                        ),
                                      ),
                                      Text('·',
                                          style: TextStyle(color: mutedText)),
                                      Text(
                                        isInterno
                                            ? '$roomsCount ${roomsCount == 1 ? "vano" : "vani"} · $wallsCount pareti'
                                            : '$ptsCount ${ptsCount == 1 ? "punto" : "punti"}',
                                        style: TextStyle(
                                          fontFamily: 'monospace',
                                          fontSize: 11.5,
                                          fontWeight: FontWeight.w700,
                                          color: mutedText,
                                        ),
                                      ),
                                      Text('·',
                                          style: TextStyle(color: mutedText)),
                                      Row(
                                        mainAxisSize: MainAxisSize.min,
                                        children: [
                                          Icon(
                                            isClosed
                                                ? Icons.lock
                                                : Icons.lock_open,
                                            size: 12,
                                            color: isClosed
                                                ? const Color(0xFFDC2626)
                                                : const Color(0xFF1D6F42),
                                          ),
                                          const SizedBox(width: 3),
                                          Text(
                                            isClosed ? 'Chiuso' : 'Attivo',
                                            style: TextStyle(
                                              fontSize: 11.5,
                                              fontWeight: FontWeight.w700,
                                              color: isClosed
                                                  ? const Color(0xFFDC2626)
                                                  : const Color(0xFF1D6F42),
                                            ),
                                          ),
                                        ],
                                      ),
                                      if (hasAnyPlan) ...[
                                        Text('·',
                                            style: TextStyle(color: mutedText)),
                                        Text(
                                          proj.activePlans.length <= 2
                                              ? proj.activePlans
                                                  .map((p) => p.displayName)
                                                  .join(' + ')
                                              : '${proj.activePlans.length} planimetrie',
                                          style: TextStyle(
                                            fontSize: 11.5,
                                            color: mutedText,
                                          ),
                                        ),
                                      ],
                                    ],
                                  ),
                                ],
                              ),
                            ),
                            if (_confirmDeleteId == proj.id)
                              Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  TextButton(
                                    onPressed: () =>
                                        setState(() => _confirmDeleteId = null),
                                    child: const Text('Annulla',
                                        style: TextStyle(fontSize: 12)),
                                  ),
                                  FilledButton(
                                    style: FilledButton.styleFrom(
                                      backgroundColor: const Color(0xFFDC2626),
                                      padding: const EdgeInsets.symmetric(
                                          horizontal: 10),
                                      minimumSize: const Size(0, 34),
                                    ),
                                    onPressed: () {
                                      setState(() => _confirmDeleteId = null);
                                      widget.onDeleteProject(proj.id);
                                    },
                                    child: const Text('Conferma',
                                        style: TextStyle(fontSize: 12)),
                                  ),
                                ],
                              )
                            else
                              IconButton(
                                onPressed: () =>
                                    setState(() => _confirmDeleteId = proj.id),
                                icon: const Icon(
                                  Icons.delete_outline,
                                  color: Color(0xFFDC2626),
                                  size: 20,
                                ),
                                tooltip: 'Elimina $title',
                              ),
                          ],
                        ),
                        const SizedBox(height: 8),

                        // Direct exports box
                        Container(
                          padding: const EdgeInsets.all(8),
                          decoration: BoxDecoration(
                            color: isDark
                                ? const Color(0xFF1E1B18)
                                : Colors.white.withAlpha(200),
                            borderRadius: BorderRadius.circular(10),
                            border: Border.all(color: borderCol.withAlpha(90)),
                          ),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Row(
                                children: [
                                  const Icon(Icons.download,
                                      size: 13, color: Color(0xFFEA580C)),
                                  const SizedBox(width: 5),
                                  Expanded(
                                    child: Text(
                                      canDownload
                                          ? 'Scarica dati, Excel con foto o script Python:'
                                          : 'Aggiungi almeno un punto o planimetria per scaricare',
                                      style: TextStyle(
                                        fontSize: 11,
                                        fontWeight: FontWeight.w700,
                                        color: mutedText,
                                      ),
                                    ),
                                  ),
                                ],
                              ),
                              const SizedBox(height: 6),
                              Wrap(
                                spacing: 6,
                                runSpacing: 6,
                                children: [
                                  _ArchiveExportChip(
                                    label: 'Excel (.xlsx)',
                                    icon: Icons.table_view_outlined,
                                    color: const Color(0xFF1D6F42),
                                    enabled: canDownload && !_isExporting,
                                    onTap: () => _triggerExport(
                                        proj.id, ExportFormat.xlsx),
                                  ),
                                  _ArchiveExportChip(
                                    label: 'CSV',
                                    icon: Icons.description_outlined,
                                    color: const Color(0xFF44403C),
                                    enabled: canDownload && !_isExporting,
                                    onTap: () => _triggerExport(
                                        proj.id, ExportFormat.csv),
                                  ),
                                  _ArchiveExportChip(
                                    label: 'JSON',
                                    icon: Icons.data_object,
                                    color: const Color(0xFF0F766E),
                                    enabled: canDownload && !_isExporting,
                                    onTap: () => _triggerExport(
                                        proj.id, ExportFormat.json),
                                  ),
                                  _ArchiveExportChip(
                                    label: 'Script (.py)',
                                    icon: Icons.code,
                                    color: const Color(0xFF2563EB),
                                    enabled: canDownload && !_isExporting,
                                    onTap: () => _triggerExport(
                                        proj.id, ExportFormat.python),
                                  ),
                                  _ArchiveExportChip(
                                    label: 'ZIP Completo',
                                    icon: Icons.folder_zip_outlined,
                                    color: const Color(0xFFEA580C),
                                    enabled: canDownload && !_isExporting,
                                    onTap: () => _triggerExport(
                                        proj.id, ExportFormat.zip),
                                  ),
                                  _ArchiveExportChip(
                                    label: 'Progetto PC/Tablet (.zip)',
                                    icon: Icons.sync_alt,
                                    color: const Color(0xFF7C3AED),
                                    enabled: !_isExporting,
                                    onTap: () => _triggerExport(
                                        proj.id, ExportFormat.projectZip),
                                  ),
                                ],
                              ),
                            ],
                          ),
                        ),
                        const SizedBox(height: 8),

                        Wrap(
                          spacing: 8,
                          children: [
                            OutlinedButton(
                              onPressed: () {
                                widget.onSelectProject(proj.id,
                                    unlockIfClosed: false);
                                Navigator.of(context).pop();
                              },
                              child: Text(
                                isCurrent
                                    ? 'Visualizza corrente'
                                    : 'Apri progetto',
                                style: const TextStyle(
                                  fontSize: 12,
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                            ),
                            if (isClosed)
                              FilledButton(
                                style: FilledButton.styleFrom(
                                  backgroundColor: const Color(0xFFEA580C),
                                ),
                                onPressed: () {
                                  widget.onSelectProject(proj.id,
                                      unlockIfClosed: true);
                                  Navigator.of(context).pop();
                                },
                                child: const Text(
                                  'Riapri e modifica',
                                  style: TextStyle(
                                    fontSize: 12,
                                    fontWeight: FontWeight.w700,
                                  ),
                                ),
                              ),
                          ],
                        ),
                      ],
                    ),
                  );
                },
              ),
            ),

            // Footer
            Container(
              padding: const EdgeInsets.all(14),
              decoration: BoxDecoration(
                border: Border(
                  top: BorderSide(color: borderCol.withAlpha(90)),
                ),
              ),
              child: Row(
                children: [
                  if (widget.onImportProjectPackage != null) ...[
                    Expanded(
                      child: OutlinedButton.icon(
                        style: OutlinedButton.styleFrom(
                          foregroundColor: const Color(0xFF7C3AED),
                          side: const BorderSide(color: Color(0xFF7C3AED)),
                          minimumSize: const Size.fromHeight(44),
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(12),
                          ),
                        ),
                        onPressed: _isExporting
                            ? null
                            : () async {
                                final nav = Navigator.of(context);
                                setState(() => _isExporting = true);
                                try {
                                  final imported =
                                      await widget.onImportProjectPackage!();
                                  if (imported && mounted) {
                                    nav.pop();
                                  }
                                } finally {
                                  if (mounted) {
                                    setState(() => _isExporting = false);
                                  }
                                }
                              },
                        icon: const Icon(Icons.file_open_outlined, size: 18),
                        label: const Text(
                          'Importa (.zip)',
                          style: TextStyle(fontWeight: FontWeight.w700),
                        ),
                      ),
                    ),
                    const SizedBox(width: 10),
                  ],
                  Expanded(
                    child: FilledButton.icon(
                      style: FilledButton.styleFrom(
                        backgroundColor: const Color(0xFF6E8B6B),
                        foregroundColor: Colors.white,
                        minimumSize: const Size.fromHeight(44),
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(12),
                        ),
                      ),
                      onPressed: () {
                        widget.onCreateNewProject();
                        Navigator.of(context).pop();
                      },
                      icon: const Icon(Icons.add_circle_outline, size: 18),
                      label: const Text(
                        'Nuovo Progetto',
                        style: TextStyle(fontWeight: FontWeight.w700),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _ArchiveExportChip extends StatelessWidget {
  final String label;
  final IconData icon;
  final Color color;
  final bool enabled;
  final VoidCallback onTap;

  const _ArchiveExportChip({
    required this.label,
    required this.icon,
    required this.color,
    required this.enabled,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return Opacity(
      opacity: enabled ? 1.0 : 0.4,
      child: Material(
        color: color,
        borderRadius: BorderRadius.circular(8),
        child: InkWell(
          onTap: enabled ? onTap : null,
          borderRadius: BorderRadius.circular(8),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(icon, size: 14, color: Colors.white),
                const SizedBox(width: 5),
                Text(
                  label,
                  style: const TextStyle(
                    color: Colors.white,
                    fontSize: 11,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
