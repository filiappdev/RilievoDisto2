import 'package:flutter/material.dart';
import '../models/survey_models.dart';

Future<SurveyMode?> showSurveyModeModal(
  BuildContext context, {
  required SurveyMode currentMode,
  required bool allowDismiss,
}) {
  return showDialog<SurveyMode>(
    context: context,
    barrierDismissible: allowDismiss,
    barrierColor: Colors.black.withAlpha(170),
    builder: (_) => SurveyModeModal(
      currentMode: currentMode,
      allowDismiss: allowDismiss,
    ),
  );
}

class SurveyModeModal extends StatelessWidget {
  final SurveyMode currentMode;
  final bool allowDismiss;

  const SurveyModeModal({
    super.key,
    required this.currentMode,
    required this.allowDismiss,
  });

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final cardBg = isDark ? const Color(0xFF1E1B18) : const Color(0xFFFAF9F6);
    final borderCol =
        isDark ? const Color(0xFF57534E) : const Color(0xFFA8A29E);
    final mutedText =
        isDark ? const Color(0xFFA8A29E) : const Color(0xFF57534E);

    return PopScope(
      canPop: allowDismiss,
      child: Dialog(
        backgroundColor: cardBg,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(20),
          side: BorderSide(color: borderCol),
        ),
        clipBehavior: Clip.antiAlias,
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 480),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              // Leica Header Banner
              Container(
                color: const Color(0xFF26282C),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Padding(
                      padding: const EdgeInsets.fromLTRB(16, 14, 10, 12),
                      child: Row(
                        children: [
                          const Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  'Tipo di rilievo della commessa',
                                  style: TextStyle(
                                    color: Colors.white,
                                    fontSize: 16,
                                    fontWeight: FontWeight.w800,
                                  ),
                                ),
                                SizedBox(height: 2),
                                Text(
                                  'Scegli il flusso operativo più adatto prima di iniziare',
                                  style: TextStyle(
                                    color: Color(0xFFD6D3D1),
                                    fontSize: 12,
                                  ),
                                ),
                              ],
                            ),
                          ),
                          if (allowDismiss)
                            IconButton(
                              onPressed: () => Navigator.of(context).pop(),
                              icon: const Icon(Icons.close,
                                  color: Colors.white, size: 20),
                              tooltip: 'Chiudi selettore modalità',
                            ),
                        ],
                      ),
                    ),
                    Container(height: 1.5, color: const Color(0xFFFACC15)),
                    Container(height: 2.5, color: const Color(0xFFE30613)),
                  ],
                ),
              ),

              Padding(
                padding: const EdgeInsets.all(16),
                child: Column(
                  children: [
                    _ModeOptionTile(
                      selected: currentMode == SurveyMode.puntuale,
                      accentColor: const Color(0xFFEA580C),
                      icon: Icons.gps_fixed,
                      title: 'Rilievo Esterno / Puntuale',
                      badge: 'Pin & Mirino',
                      description:
                          'Flusso classico punto-punto: pin sul reticolo della planimetria, foto con mirino collimato, note e quota DA → A in Excel.',
                      onTap: () =>
                          Navigator.of(context).pop(SurveyMode.puntuale),
                    ),
                    const SizedBox(height: 10),
                    _ModeOptionTile(
                      selected:
                          currentMode == SurveyMode.internoPlanimetrico,
                      accentColor: const Color(0xFF1D6F42),
                      icon: Icons.layers_outlined,
                      title: 'Rilievo Interno / Planimetrico',
                      badge: 'Piano → Vano → Pareti',
                      description:
                          'Catena sequenziale pareti (Totale + parziali Muro/Aperture con tolleranza mm), dettagli H/Hp serramenti, diagonali di squadro, poligono automatico e spessori murari tra stanze.',
                      onTap: () => Navigator.of(context)
                          .pop(SurveyMode.internoPlanimetrico),
                    ),
                    const SizedBox(height: 12),
                    Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        const Icon(
                          Icons.explore_outlined,
                          size: 15,
                          color: Color(0xFFEA580C),
                        ),
                        const SizedBox(width: 6),
                        Expanded(
                          child: Text(
                            'Puoi sempre passare tra Esterno e Interno dalla barra in alto senza perdere i dati salvati.',
                            style: TextStyle(fontSize: 11, color: mutedText),
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _ModeOptionTile extends StatelessWidget {
  final bool selected;
  final Color accentColor;
  final IconData icon;
  final String title;
  final String badge;
  final String description;
  final VoidCallback onTap;

  const _ModeOptionTile({
    required this.selected,
    required this.accentColor,
    required this.icon,
    required this.title,
    required this.badge,
    required this.description,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final bg = selected
        ? (isDark ? const Color(0xFF292420) : const Color(0xFFF1EFEA))
        : (isDark ? const Color(0xFF24201C) : const Color(0xFFFAF9F6));
    final border = selected
        ? accentColor
        : (isDark ? const Color(0xFF57534E) : const Color(0xFFA8A29E));

    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(14),
      child: Container(
        padding: const EdgeInsets.all(14),
        decoration: BoxDecoration(
          color: bg,
          borderRadius: BorderRadius.circular(14),
          border: Border.all(color: border, width: selected ? 1.5 : 1.0),
        ),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Container(
              width: 44,
              height: 44,
              decoration: BoxDecoration(
                color: accentColor,
                borderRadius: BorderRadius.circular(12),
              ),
              child: Icon(icon, color: Colors.white, size: 22),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Expanded(
                        child: Text(
                          title,
                          style: const TextStyle(
                            fontSize: 14,
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                      ),
                      const SizedBox(width: 6),
                      Text(
                        badge,
                        style: TextStyle(
                          fontSize: 11,
                          fontWeight: FontWeight.w700,
                          color: accentColor,
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 4),
                  Text(
                    description,
                    style: TextStyle(
                      fontSize: 12,
                      height: 1.35,
                      color: isDark
                          ? const Color(0xFFA8A29E)
                          : const Color(0xFF57534E),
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
