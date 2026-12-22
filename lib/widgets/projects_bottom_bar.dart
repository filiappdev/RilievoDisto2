import 'package:flutter/material.dart';
import '../models/survey_models.dart';

class ProjectsBottomBar extends StatelessWidget {
  final String projectTitle;
  final ProjectStatus projectStatus;
  final int savedProjectsCount;
  final VoidCallback onFinishProject;
  final VoidCallback? onUnlockProject;
  final VoidCallback onNewProject;
  final VoidCallback onEditOrOpenProjects;
  final VoidCallback onDeleteCurrentProject;

  const ProjectsBottomBar({
    super.key,
    required this.projectTitle,
    required this.projectStatus,
    required this.savedProjectsCount,
    required this.onFinishProject,
    this.onUnlockProject,
    required this.onNewProject,
    required this.onEditOrOpenProjects,
    required this.onDeleteCurrentProject,
  });

  Future<void> _confirmDelete(BuildContext context) async {
    final title =
        projectTitle.trim().isNotEmpty ? projectTitle.trim() : 'Senza nome';
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Eliminare questo progetto?'),
        content: Text(
          'Il progetto "$title", le sue planimetrie e tutti i suoi punti verranno eliminati definitivamente.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: const Text('Annulla'),
          ),
          FilledButton(
            style: FilledButton.styleFrom(
              backgroundColor: const Color(0xFFDC2626),
            ),
            onPressed: () => Navigator.of(ctx).pop(true),
            child: const Text('Sì, elimina'),
          ),
        ],
      ),
    );
    if (confirmed == true) {
      onDeleteCurrentProject();
    }
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final bg = isDark ? const Color(0xFF1E1B18) : const Color(0xFFFAF9F6);
    final borderCol =
        isDark ? const Color(0xFF57534E) : const Color(0xFFA8A29E);
    final chipBg = isDark ? const Color(0xFF292420) : const Color(0xFFF1EFEA);
    final isClosed = projectStatus == ProjectStatus.closed;

    return Container(
      padding: const EdgeInsets.all(8),
      decoration: BoxDecoration(
        color: bg,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: borderCol.withAlpha(120)),
      ),
      child: Row(
        children: [
          Expanded(
            child: _BottomBarBtn(
              icon: isClosed ? Icons.lock_open : Icons.check_circle_outline,
              label: isClosed ? 'Riapri' : 'Fine',
              bgColor: isClosed
                  ? const Color(0xFFDC2626)
                  : const Color(0xFF1D6F42),
              fgColor: Colors.white,
              onTap: isClosed ? onUnlockProject : onFinishProject,
            ),
          ),
          const SizedBox(width: 6),
          Expanded(
            child: _BottomBarBtn(
              icon: Icons.add_circle_outline,
              label: 'Nuovo',
              bgColor: const Color(0xFFEA580C),
              fgColor: Colors.white,
              onTap: onNewProject,
            ),
          ),
          const SizedBox(width: 6),
          Expanded(
            child: _BottomBarBtn(
              icon: Icons.edit_outlined,
              label: 'Modifica',
              bgColor: chipBg,
              fgColor: isDark ? Colors.white : const Color(0xFF1C1917),
              iconColor: const Color(0xFFEA580C),
              borderColor: borderCol.withAlpha(150),
              onTap: onEditOrOpenProjects,
            ),
          ),
          const SizedBox(width: 6),
          Expanded(
            child: _BottomBarBtn(
              icon: Icons.delete_outline,
              label: 'Elimina',
              bgColor: Colors.transparent,
              fgColor: const Color(0xFFDC2626),
              borderColor: const Color(0xFFDC2626).withAlpha(150),
              onTap: () => _confirmDelete(context),
            ),
          ),
        ],
      ),
    );
  }
}

class _BottomBarBtn extends StatelessWidget {
  final IconData icon;
  final String label;
  final Color bgColor;
  final Color fgColor;
  final Color? iconColor;
  final Color? borderColor;
  final VoidCallback? onTap;

  const _BottomBarBtn({
    required this.icon,
    required this.label,
    required this.bgColor,
    required this.fgColor,
    this.iconColor,
    this.borderColor,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final disabled = onTap == null;
    return Opacity(
      opacity: disabled ? 0.45 : 1.0,
      child: Material(
        color: bgColor,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(10),
          side: borderColor != null
              ? BorderSide(color: borderColor!)
              : BorderSide.none,
        ),
        child: InkWell(
          onTap: onTap,
          borderRadius: BorderRadius.circular(10),
          child: SizedBox(
            height: 38,
            child: Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Icon(icon, size: 15, color: iconColor ?? fgColor),
                const SizedBox(width: 4),
                Flexible(
                  child: Text(
                    label,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 11.5,
                      fontWeight: FontWeight.w700,
                      color: fgColor,
                    ),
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
