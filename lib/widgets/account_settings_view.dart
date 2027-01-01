import 'package:flutter/material.dart';
import '../models/survey_models.dart';
import '../services/platform_capabilities.dart';

class AccountSettingsView extends StatelessWidget {
  final bool isDarkTheme;
  final DistoModel distoModel;
  final PhotoSource photoSource;
  final int pointsCount;
  final int roomsCount;
  final SurveyMode surveyMode;
  final VoidCallback onToggleTheme;
  final ValueChanged<DistoModel> onDistoModelChanged;
  final ValueChanged<PhotoSource> onPhotoSourceChanged;

  const AccountSettingsView({
    super.key,
    required this.isDarkTheme,
    required this.distoModel,
    required this.photoSource,
    required this.pointsCount,
    required this.roomsCount,
    required this.surveyMode,
    required this.onToggleTheme,
    required this.onDistoModelChanged,
    required this.onPhotoSourceChanged,
  });

  @override
  Widget build(BuildContext context) {
    final cardBg = isDarkTheme ? const Color(0xFF1E1B18) : const Color(0xFFFAF9F6);
    final panelBg =
        isDarkTheme ? const Color(0xFF292420) : const Color(0xFFF1EFEA);
    final borderCol =
        isDarkTheme ? const Color(0xFF57534E) : const Color(0xFFA8A29E);
    final mutedText =
        isDarkTheme ? const Color(0xFFA8A29E) : const Color(0xFF57534E);

    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: cardBg,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: borderCol.withAlpha(120)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          // Header
          Container(
            padding: const EdgeInsets.only(bottom: 12),
            decoration: BoxDecoration(
              border: Border(bottom: BorderSide(color: borderCol.withAlpha(90))),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text(
                  'Impostazioni e Dispositivo',
                  style: TextStyle(fontSize: 16, fontWeight: FontWeight.w800),
                ),
                Text(
                  'Archiviazione locale, preferenze strumento e versione applicazione',
                  style: TextStyle(fontSize: 12, color: mutedText),
                ),
              ],
            ),
          ),
          const SizedBox(height: 16),

          // Offline / Local Storage section
          Row(
            children: [
              const Icon(Icons.storage_outlined,
                  size: 16, color: Color(0xFFEA580C)),
              const SizedBox(width: 6),
              Text(
                'Archiviazione Locale e Offline',
                style: TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.w700,
                  color: mutedText,
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          Container(
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              color: panelBg,
              borderRadius: BorderRadius.circular(14),
              border: Border.all(color: borderCol.withAlpha(100)),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Row(
                  children: [
                    Icon(Icons.check_circle_outline,
                        size: 18, color: Color(0xFF1D6F42)),
                    SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        'Modalità solo locale · Pronta per uso offline',
                        style: TextStyle(
                          fontSize: 13.5,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 6),
                Text(
                  'Fotocamera, mirino collimato, planimetrie, salvataggio progetti ed esportazione Excel (.xlsx), CSV, JSON, Script Python (.py), DXF e ZIP completo funzionano interamente sul dispositivo senza connessione Internet.',
                  style: TextStyle(fontSize: 11.5, height: 1.4, color: mutedText),
                ),
              ],
            ),
          ),
          const SizedBox(height: 18),

          // Preferences Section
          Row(
            children: [
              const Icon(Icons.tune, size: 16, color: Color(0xFFEA580C)),
              const SizedBox(width: 6),
              Text(
                'Preferenze applicazione',
                style: TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.w700,
                  color: mutedText,
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),

          // Theme row
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Text(
                'Tema aspetto',
                style: TextStyle(
                    fontSize: 12.5,
                    fontWeight: FontWeight.w600,
                    color: mutedText),
              ),
              OutlinedButton.icon(
                style: OutlinedButton.styleFrom(
                  backgroundColor: panelBg,
                  shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(12)),
                ),
                onPressed: onToggleTheme,
                icon: Icon(
                  isDarkTheme ? Icons.dark_mode : Icons.light_mode,
                  size: 17,
                  color: const Color(0xFFEA580C),
                ),
                label: Text(
                  isDarkTheme ? 'Scuro' : 'Chiaro',
                  style: const TextStyle(fontWeight: FontWeight.w700),
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),

          // Strumento DISTO row with assets
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Text(
                'Strumento DISTO',
                style: TextStyle(
                    fontSize: 12.5,
                    fontWeight: FontWeight.w600,
                    color: mutedText),
              ),
              Container(
                padding: const EdgeInsets.all(4),
                decoration: BoxDecoration(
                  color: panelBg,
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(color: borderCol.withAlpha(110)),
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    _DistoThumbChip(
                      selected: distoModel == DistoModel.classic,
                      assetPath: 'assets/disto_classic.png',
                      label: 'Classic',
                      onTap: () => onDistoModelChanged(DistoModel.classic),
                    ),
                    const SizedBox(width: 4),
                    _DistoThumbChip(
                      selected: distoModel == DistoModel.d5,
                      assetPath: 'assets/disto_d5.png',
                      label: 'D5',
                      onTap: () => onDistoModelChanged(DistoModel.d5),
                    ),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),

          // Sorgente foto row
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Text(
                'Sorgente foto',
                style: TextStyle(
                    fontSize: 12.5,
                    fontWeight: FontWeight.w600,
                    color: mutedText),
              ),
              Container(
                padding: const EdgeInsets.all(4),
                decoration: BoxDecoration(
                  color: panelBg,
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(color: borderCol.withAlpha(110)),
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    _SourceChip(
                      selected: photoSource == PhotoSource.camera,
                      label: 'Fotocamera',
                      onTap: () => onPhotoSourceChanged(PhotoSource.camera),
                    ),
                    const SizedBox(width: 4),
                    _SourceChip(
                      selected: photoSource == PhotoSource.gallery,
                      label: 'Galleria',
                      onTap: () => onPhotoSourceChanged(PhotoSource.gallery),
                    ),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 18),

          // Version Section
          Row(
            children: [
              const Icon(Icons.info_outline,
                  size: 16, color: Color(0xFFEA580C)),
              const SizedBox(width: 6),
              Text(
                'Versione applicazione',
                style: TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.w700,
                  color: mutedText,
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 4),
            decoration: BoxDecoration(
              color: panelBg,
              borderRadius: BorderRadius.circular(14),
              border: Border.all(color: borderCol.withAlpha(100)),
            ),
            child: Column(
              children: [
                _InfoRow(label: 'Applicazione', value: 'Rilievo Disto'),
                Divider(height: 1, color: borderCol.withAlpha(70)),
                const _InfoRow(
                  label: 'Versione',
                  value: 'v1.0.1797508392',
                  valueColor: Color(0xFFEA580C),
                  mono: true,
                ),
                Divider(height: 1, color: borderCol.withAlpha(70)),
                _InfoRow(label: 'Piattaforma', value: platformDisplayLabel),
                Divider(height: 1, color: borderCol.withAlpha(70)),
                _InfoRow(
                  label: surveyMode == SurveyMode.internoPlanimetrico
                      ? 'Vani nel rilievo'
                      : 'Punti nel rilievo',
                  value: surveyMode == SurveyMode.internoPlanimetrico
                      ? '$roomsCount'
                      : '$pointsCount',
                  mono: true,
                ),
              ],
            ),
          ),
          const SizedBox(height: 12),
          Text(
            'Rilievi Leica DISTO · Mirino collimato, planimetria ed export XLSX, CSV, DXF e ZIP',
            textAlign: TextAlign.center,
            style: TextStyle(fontSize: 11, color: mutedText),
          ),
        ],
      ),
    );
  }
}

class _DistoThumbChip extends StatelessWidget {
  final bool selected;
  final String assetPath;
  final String label;
  final VoidCallback onTap;

  const _DistoThumbChip({
    required this.selected,
    required this.assetPath,
    required this.label,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(8),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
        decoration: BoxDecoration(
          color: selected
              ? (isDark ? const Color(0xFF1E1B18) : Colors.white)
              : Colors.transparent,
          borderRadius: BorderRadius.circular(8),
          border: Border.all(
            color: selected ? const Color(0xFFDC2626) : Colors.transparent,
          ),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Image.asset(
              'assets/disto_button_symbol.png',
              width: 20,
              height: 20,
              errorBuilder: (_, __, ___) => const Icon(
                Icons.adjust,
                size: 16,
                color: Color(0xFFE30613),
              ),
            ),
            const SizedBox(width: 6),
            if (selected) ...[
              const Icon(Icons.check, size: 13, color: Color(0xFFDC2626)),
              const SizedBox(width: 3),
            ],
            Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'Disto',
                  style: TextStyle(
                    fontSize: 9.5,
                    fontWeight: FontWeight.w600,
                    height: 1.05,
                    color: selected ? const Color(0xFFDC2626) : null,
                  ),
                ),
                Text(
                  label,
                  style: TextStyle(
                    fontSize: 12,
                    fontWeight: selected ? FontWeight.w800 : FontWeight.w600,
                    height: 1.05,
                    color: selected ? const Color(0xFFDC2626) : null,
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

class _SourceChip extends StatelessWidget {
  final bool selected;
  final String label;
  final VoidCallback onTap;

  const _SourceChip({
    required this.selected,
    required this.label,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(8),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 7),
        decoration: BoxDecoration(
          color: selected ? const Color(0xFFEA580C) : Colors.transparent,
          borderRadius: BorderRadius.circular(8),
        ),
        child: Text(
          label,
          style: TextStyle(
            fontSize: 12,
            fontWeight: FontWeight.w700,
            color: selected ? Colors.white : null,
          ),
        ),
      ),
    );
  }
}

class _InfoRow extends StatelessWidget {
  final String label;
  final String value;
  final Color? valueColor;
  final bool mono;

  const _InfoRow({
    required this.label,
    required this.value,
    this.valueColor,
    this.mono = false,
  });

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final muted =
        isDark ? const Color(0xFFA8A29E) : const Color(0xFF57534E);
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 10),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          Text(label, style: TextStyle(fontSize: 12, color: muted)),
          Text(
            value,
            style: TextStyle(
              fontSize: 12,
              fontWeight: FontWeight.w700,
              fontFamily: mono ? 'monospace' : null,
              color: valueColor,
            ),
          ),
        ],
      ),
    );
  }
}
