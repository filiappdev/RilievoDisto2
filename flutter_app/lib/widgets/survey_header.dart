import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:geolocator/geolocator.dart';
import '../models/survey_models.dart';

Future<void> showProjectsManagerDialog({
  required BuildContext context,
  required SurveyProject activeProject,
  required List<SurveyProject> projects,
  required ValueChanged<String> onSelectProject,
  required VoidCallback onCreateProject,
  required ValueChanged<String> onDeleteProject,
}) {
  return showDialog<void>(
    context: context,
    builder: (ctx) => AlertDialog(
      title: const Text('Gestione Cantieri'),
      content: SizedBox(
        width: double.maxFinite,
        child: ListView.separated(
          shrinkWrap: true,
          itemCount: projects.length,
          separatorBuilder: (_, __) => const Divider(height: 1),
          itemBuilder: (_, idx) {
            final p = projects[idx];
            final isSelected = p.id == activeProject.id;
            return ListTile(
              dense: true,
              selected: isSelected,
              title: Text(
                p.projectTitle.isEmpty ? 'Cantiere senza nome' : p.projectTitle,
                style: const TextStyle(fontWeight: FontWeight.w600),
              ),
              subtitle: Text(
                '${p.surveyMode == SurveyMode.internoPlanimetrico ? "Interno" : "Esterno"} · ${p.distoModel.shortLabel}',
              ),
              trailing: projects.length > 1
                  ? IconButton(
                      icon: const Icon(Icons.delete_outline, color: Color(0xFFE30613)),
                      onPressed: () {
                        onDeleteProject(p.id);
                        Navigator.of(ctx).pop();
                      },
                    )
                  : null,
              onTap: () {
                onSelectProject(p.id);
                Navigator.of(ctx).pop();
              },
            );
          },
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(ctx).pop(),
          child: const Text('Chiudi'),
        ),
        FilledButton.icon(
          style: FilledButton.styleFrom(backgroundColor: const Color(0xFFE30613)),
          onPressed: () {
            onCreateProject();
            Navigator.of(ctx).pop();
          },
          icon: const Icon(Icons.add, size: 18),
          label: const Text('Nuovo cantiere'),
        ),
      ],
    ),
  );
}

class SurveyAppBar extends StatelessWidget implements PreferredSizeWidget {
  final SurveyProject activeProject;
  final List<SurveyProject> projects;
  final bool isDarkTheme;
  final VoidCallback onToggleTheme;
  final ValueChanged<String> onSelectProject;
  final VoidCallback onCreateProject;
  final ValueChanged<String> onDeleteProject;

  const SurveyAppBar({
    super.key,
    required this.activeProject,
    required this.projects,
    required this.isDarkTheme,
    required this.onToggleTheme,
    required this.onSelectProject,
    required this.onCreateProject,
    required this.onDeleteProject,
  });

  @override
  Size get preferredSize => const Size.fromHeight(60);

  @override
  Widget build(BuildContext context) {
    final isInterno =
        activeProject.surveyMode == SurveyMode.internoPlanimetrico;
    final titleDisplay = activeProject.projectTitle.trim().isEmpty
        ? 'Nuovo cantiere'
        : activeProject.projectTitle.trim();

    return AppBar(
      automaticallyImplyLeading: false,
      backgroundColor: const Color(0xFF1C1E22),
      surfaceTintColor: Colors.transparent,
      foregroundColor: Colors.white,
      elevation: 3,
      shadowColor: Colors.black54,
      toolbarHeight: 56,
      titleSpacing: 12,
      systemOverlayStyle: const SystemUiOverlayStyle(
        statusBarColor: Color(0xFF1C1E22),
        statusBarIconBrightness: Brightness.light,
        statusBarBrightness: Brightness.dark,
      ),
      title: Row(
        children: [
          Container(
            width: 36,
            height: 36,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              gradient: const RadialGradient(
                colors: [Color(0xFFFF303D), Color(0xFFB3000B)],
              ),
              border: Border.all(color: Colors.white70, width: 1.5),
            ),
            alignment: Alignment.center,
            child: const Text(
              'Leica',
              style: TextStyle(
                color: Colors.white,
                fontSize: 9.5,
                fontWeight: FontWeight.w800,
                fontStyle: FontStyle.italic,
              ),
            ),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                const Text(
                  'Rilievo Disto',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    color: Colors.white,
                    fontSize: 17,
                    fontWeight: FontWeight.w800,
                    height: 1.15,
                  ),
                ),
                Text(
                  '$titleDisplay · ${isInterno ? "Interno" : "Esterno"} · ${activeProject.distoModel.shortLabel}',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    color: Color(0xFFCBD5E1),
                    fontSize: 11,
                    fontWeight: FontWeight.w500,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
      actions: [
        IconButton(
          onPressed: () => showProjectsManagerDialog(
            context: context,
            activeProject: activeProject,
            projects: projects,
            onSelectProject: onSelectProject,
            onCreateProject: onCreateProject,
            onDeleteProject: onDeleteProject,
          ),
          icon: const Icon(Icons.folder_outlined, color: Colors.white70, size: 22),
          tooltip: 'Cantieri',
        ),
        IconButton(
          onPressed: onToggleTheme,
          icon: Icon(
            isDarkTheme ? Icons.wb_sunny_outlined : Icons.dark_mode_outlined,
            color: Colors.white70,
            size: 22,
          ),
          tooltip: 'Tema',
        ),
        const SizedBox(width: 4),
      ],
      bottom: PreferredSize(
        preferredSize: const Size.fromHeight(4),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              height: 1.5,
              width: double.infinity,
              color: const Color(0xFFFACC15).withAlpha(220),
            ),
            Container(
              height: 2.5,
              width: double.infinity,
              color: const Color(0xFFE30613),
            ),
          ],
        ),
      ),
    );
  }
}

class SurveyHeader extends StatefulWidget {
  final SurveyProject activeProject;
  final List<SurveyProject> projects;
  final PhotoSource photoSource;
  final bool isDarkTheme;
  final VoidCallback onToggleTheme;
  final ValueChanged<PhotoSource> onChangePhotoSource;
  final ValueChanged<SurveyProject> onUpdateProject;
  final ValueChanged<String> onSelectProject;
  final VoidCallback onCreateProject;
  final ValueChanged<String> onDeleteProject;

  const SurveyHeader({
    super.key,
    required this.activeProject,
    required this.projects,
    required this.photoSource,
    required this.isDarkTheme,
    required this.onToggleTheme,
    required this.onChangePhotoSource,
    required this.onUpdateProject,
    required this.onSelectProject,
    required this.onCreateProject,
    required this.onDeleteProject,
  });

  @override
  State<SurveyHeader> createState() => _SurveyHeaderState();
}

class _SurveyHeaderState extends State<SurveyHeader> {
  bool _showDataDrawer = false;
  bool _isCapturingGps = false;

  late final TextEditingController _titleController;
  late final TextEditingController _coordsController;

  @override
  void initState() {
    super.initState();
    _titleController = TextEditingController(text: widget.activeProject.projectTitle);
    _coordsController = TextEditingController(text: widget.activeProject.startCoordinates);
  }

  @override
  void didUpdateWidget(covariant SurveyHeader oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.activeProject.id != widget.activeProject.id) {
      _titleController.text = widget.activeProject.projectTitle;
      _coordsController.text = widget.activeProject.startCoordinates;
    }
  }

  @override
  void dispose() {
    _titleController.dispose();
    _coordsController.dispose();
    super.dispose();
  }

  Future<void> _captureGps() async {
    setState(() => _isCapturingGps = true);
    try {
      LocationPermission perm = await Geolocator.checkPermission();
      if (perm == LocationPermission.denied) {
        perm = await Geolocator.requestPermission();
      }
      if (perm == LocationPermission.denied ||
          perm == LocationPermission.deniedForever) {
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(content: Text('Permesso GPS negato.')),
          );
        }
        return;
      }
      final pos = await Geolocator.getCurrentPosition();
      final formatted =
          '${pos.latitude.toStringAsFixed(6)}, ${pos.longitude.toStringAsFixed(6)}';
      _coordsController.text = formatted;
      widget.onUpdateProject(
        widget.activeProject.copyWith(
          startCoordinates: formatted,
          updatedAtMillis: DateTime.now().millisecondsSinceEpoch,
        ),
      );
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Errore GPS: $e')),
        );
      }
    } finally {
      if (mounted) setState(() => _isCapturingGps = false);
    }
  }

  void _openProjectsDialog() {
    showProjectsManagerDialog(
      context: context,
      activeProject: widget.activeProject,
      projects: widget.projects,
      onSelectProject: widget.onSelectProject,
      onCreateProject: widget.onCreateProject,
      onDeleteProject: widget.onDeleteProject,
    );
  }

  @override
  Widget build(BuildContext context) {
    final isDark = widget.isDarkTheme;
    final cardBg = isDark ? const Color(0xFF1E1B18) : Colors.white;
    final borderCol = isDark ? const Color(0xFF332E29) : const Color(0xFFDCD8D0);
    final mutedText = isDark ? const Color(0xFFA8A095) : const Color(0xFF6B655D);
    final chipBg = isDark ? const Color(0xFF28231E) : const Color(0xFFF5F3EF);

    final isInterno =
        widget.activeProject.surveyMode == SurveyMode.internoPlanimetrico;
    final titleDisplay = widget.activeProject.projectTitle.trim().isEmpty
        ? 'Cantiere'
        : widget.activeProject.projectTitle.trim();

    return Container(
      decoration: BoxDecoration(
        color: cardBg,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: borderCol),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withAlpha(isDark ? 45 : 14),
            blurRadius: 10,
            offset: const Offset(0, 3),
          ),
        ],
      ),
      clipBehavior: Clip.antiAlias,
      child: Column(
        children: [

          // Compact metadata bar
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
            child: Row(
              children: [
                const Icon(Icons.architecture, size: 17, color: Color(0xFFB45309)),
                const SizedBox(width: 6),
                Expanded(
                  child: Text(
                    '$titleDisplay · ${isInterno ? "Interno" : "Esterno"} · ${widget.activeProject.distoModel.shortLabel}',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 13,
                      fontWeight: FontWeight.w600,
                      color: isDark ? Colors.white : const Color(0xFF1F242B),
                    ),
                  ),
                ),
                InkWell(
                  borderRadius: BorderRadius.circular(8),
                  onTap: () {
                    widget.onUpdateProject(
                      widget.activeProject.copyWith(
                        surveyMode: isInterno
                            ? SurveyMode.puntuale
                            : SurveyMode.internoPlanimetrico,
                        updatedAtMillis: DateTime.now().millisecondsSinceEpoch,
                      ),
                    );
                  },
                  child: Container(
                    padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 5),
                    decoration: BoxDecoration(
                      color: const Color(0xFF16A34A).withAlpha(24),
                      borderRadius: BorderRadius.circular(8),
                      border: Border.all(color: const Color(0xFF16A34A).withAlpha(90)),
                    ),
                    child: Text(
                      isInterno ? 'Interno' : 'Esterno',
                      style: const TextStyle(
                        fontSize: 11.5,
                        fontWeight: FontWeight.w700,
                        color: Color(0xFF15803D),
                      ),
                    ),
                  ),
                ),
                const SizedBox(width: 6),
                InkWell(
                  borderRadius: BorderRadius.circular(8),
                  onTap: _openProjectsDialog,
                  child: Container(
                    padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 5),
                    decoration: BoxDecoration(
                      color: chipBg,
                      borderRadius: BorderRadius.circular(8),
                      border: Border.all(color: borderCol),
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        const Icon(Icons.folder_outlined,
                            size: 14, color: Color(0xFFD97706)),
                        const SizedBox(width: 4),
                        Text(
                          '${widget.projects.length}',
                          style: TextStyle(
                            fontSize: 12,
                            fontWeight: FontWeight.w700,
                            color: mutedText,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
                const SizedBox(width: 6),
                InkWell(
                  borderRadius: BorderRadius.circular(8),
                  onTap: () => setState(() => _showDataDrawer = !_showDataDrawer),
                  child: Container(
                    padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 5),
                    decoration: BoxDecoration(
                      color: chipBg,
                      borderRadius: BorderRadius.circular(8),
                      border: Border.all(color: borderCol),
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(
                          'Dati',
                          style: TextStyle(
                            fontSize: 12,
                            fontWeight: FontWeight.w600,
                            color: isDark ? Colors.white : const Color(0xFF1F242B),
                          ),
                        ),
                        const SizedBox(width: 2),
                        Icon(
                          _showDataDrawer
                              ? Icons.keyboard_arrow_up
                              : Icons.keyboard_arrow_down,
                          size: 15,
                          color: mutedText,
                        ),
                      ],
                    ),
                  ),
                ),
              ],
            ),
          ),

          // Collapsible Dati drawer
          if (_showDataDrawer)
            Container(
              padding: const EdgeInsets.fromLTRB(12, 8, 12, 12),
              decoration: BoxDecoration(
                color: chipBg,
                border: Border(top: BorderSide(color: borderCol)),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  TextField(
                    controller: _titleController,
                    decoration: const InputDecoration(
                      labelText: 'Nome cantiere',
                      isDense: true,
                      border: OutlineInputBorder(),
                    ),
                    onChanged: (val) => widget.onUpdateProject(
                      widget.activeProject.copyWith(
                        projectTitle: val,
                        updatedAtMillis: DateTime.now().millisecondsSinceEpoch,
                      ),
                    ),
                  ),
                  const SizedBox(height: 8),
                  Row(
                    children: [
                      Expanded(
                        child: TextField(
                          controller: _coordsController,
                          decoration: const InputDecoration(
                            labelText: 'Coordinate GPS inizio',
                            isDense: true,
                            border: OutlineInputBorder(),
                          ),
                          onChanged: (val) => widget.onUpdateProject(
                            widget.activeProject.copyWith(
                              startCoordinates: val,
                              updatedAtMillis:
                                  DateTime.now().millisecondsSinceEpoch,
                            ),
                          ),
                        ),
                      ),
                      const SizedBox(width: 8),
                      FilledButton.icon(
                        style: FilledButton.styleFrom(
                          backgroundColor: const Color(0xFFE30613),
                          padding: const EdgeInsets.symmetric(
                              horizontal: 12, vertical: 12),
                        ),
                        onPressed: _isCapturingGps ? null : _captureGps,
                        icon: _isCapturingGps
                            ? const SizedBox(
                                width: 14,
                                height: 14,
                                child: CircularProgressIndicator(
                                  strokeWidth: 2,
                                  color: Colors.white,
                                ),
                              )
                            : const Icon(Icons.my_location, size: 16),
                        label: const Text('GPS'),
                      ),
                    ],
                  ),
                  const SizedBox(height: 8),
                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: [
                      ChoiceChip(
                        label: const Text('DISTO Classic'),
                        selected:
                            widget.activeProject.distoModel == DistoModel.classic,
                        onSelected: (_) => widget.onUpdateProject(
                          widget.activeProject.copyWith(
                            distoModel: DistoModel.classic,
                            updatedAtMillis:
                                DateTime.now().millisecondsSinceEpoch,
                          ),
                        ),
                      ),
                      ChoiceChip(
                        label: const Text('DISTO D5'),
                        selected:
                            widget.activeProject.distoModel == DistoModel.d5,
                        onSelected: (_) => widget.onUpdateProject(
                          widget.activeProject.copyWith(
                            distoModel: DistoModel.d5,
                            updatedAtMillis:
                                DateTime.now().millisecondsSinceEpoch,
                          ),
                        ),
                      ),
                      ChoiceChip(
                        label: const Text('Fotocamera'),
                        selected: widget.photoSource == PhotoSource.camera,
                        onSelected: (_) =>
                            widget.onChangePhotoSource(PhotoSource.camera),
                      ),
                      ChoiceChip(
                        label: const Text('Galleria'),
                        selected: widget.photoSource == PhotoSource.gallery,
                        onSelected: (_) =>
                            widget.onChangePhotoSource(PhotoSource.gallery),
                      ),
                    ],
                  ),
                ],
              ),
            ),
        ],
      ),
    );
  }
}
