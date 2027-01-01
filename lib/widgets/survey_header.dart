import 'dart:io';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:geolocator/geolocator.dart';
import '../models/survey_models.dart';
import 'photo_preview_modal.dart';

class SurveyAppBar extends StatelessWidget implements PreferredSizeWidget {
  final SurveyProject activeProject;
  final bool isDarkTheme;
  final VoidCallback onToggleTheme;
  final VoidCallback onOpenProjectsManager;
  final VoidCallback onOpenSettings;
  final VoidCallback onOpenManual;

  const SurveyAppBar({
    super.key,
    required this.activeProject,
    required this.isDarkTheme,
    required this.onToggleTheme,
    required this.onOpenProjectsManager,
    required this.onOpenSettings,
    required this.onOpenManual,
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
      backgroundColor: const Color(0xFFA6A6A6),
      surfaceTintColor: Colors.transparent,
      foregroundColor: const Color(0xFF1C1E22),
      elevation: 3,
      shadowColor: Colors.black38,
      toolbarHeight: 56,
      titleSpacing: 10,
      systemOverlayStyle: const SystemUiOverlayStyle(
        statusBarColor: Color(0xFFA6A6A6),
        statusBarIconBrightness: Brightness.dark,
        statusBarBrightness: Brightness.light,
      ),
      flexibleSpace: Container(
        decoration: const BoxDecoration(
          gradient: LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            colors: [
              Color(0xFFB9B9B9),
              Color(0xFFA6A6A6),
              Color(0xFF939393),
            ],
          ),
        ),
        child: Image.asset(
          'assets/header_brushed_metal.png',
          fit: BoxFit.cover,
          width: double.infinity,
          height: double.infinity,
          errorBuilder: (_, __, ___) => const SizedBox.shrink(),
        ),
      ),
      title: Row(
        children: [
          Container(
            width: 36,
            height: 36,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              color: Colors.white,
              border: Border.all(color: Colors.white70, width: 1.5),
              boxShadow: [
                BoxShadow(
                  color: Colors.black.withAlpha(65),
                  blurRadius: 6,
                  offset: const Offset(0, 2),
                ),
              ],
            ),
            clipBehavior: Clip.antiAlias,
            padding: const EdgeInsets.all(1.5),
            child: Image.asset(
              'assets/app_icon.png',
              fit: BoxFit.contain,
              errorBuilder: (_, __, ___) => Container(
                decoration: const BoxDecoration(
                  gradient: RadialGradient(
                    colors: [Color(0xFFFF303D), Color(0xFFB3000B)],
                  ),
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
            ),
          ),
          const SizedBox(width: 8),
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
                    color: Color(0xFF181A1D),
                    fontSize: 16.5,
                    fontWeight: FontWeight.w800,
                    height: 1.15,
                  ),
                ),
                Text(
                  '$titleDisplay · ${isInterno ? "Interno" : "Esterno"} · ${activeProject.distoModel.shortLabel}',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    color: Color(0xFF2D3138),
                    fontSize: 11,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
      actions: [
        IconButton(
          visualDensity: VisualDensity.compact,
          onPressed: onOpenManual,
          icon: const Icon(Icons.menu_book_outlined,
              color: Color(0xFF181A1D), size: 21),
          tooltip: 'Manuale operativo',
        ),
        IconButton(
          visualDensity: VisualDensity.compact,
          onPressed: onOpenProjectsManager,
          icon: const Icon(Icons.folder_outlined,
              color: Color(0xFF181A1D), size: 21),
          tooltip: 'Archivio Progetti',
        ),
        IconButton(
          visualDensity: VisualDensity.compact,
          onPressed: onOpenSettings,
          icon: const Icon(Icons.settings_outlined,
              color: Color(0xFF181A1D), size: 21),
          tooltip: 'Impostazioni e versione',
        ),
        IconButton(
          visualDensity: VisualDensity.compact,
          onPressed: onToggleTheme,
          icon: Icon(
            isDarkTheme ? Icons.wb_sunny_outlined : Icons.dark_mode_outlined,
            color: const Color(0xFF181A1D),
            size: 21,
          ),
          tooltip: isDarkTheme ? 'Tema chiaro' : 'Tema scuro',
        ),
        const SizedBox(width: 2),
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
  final int savedProjectsCount;
  final PhotoSource photoSource;
  final bool isDarkTheme;
  final ValueChanged<PhotoSource> onChangePhotoSource;
  final ValueChanged<SurveyProject> onUpdateProject;
  final ValueChanged<int> onCapturePlan;
  final ValueChanged<int> onRemovePlan;
  final VoidCallback onUnlockProject;
  final VoidCallback onOpenProjectsManager;

  const SurveyHeader({
    super.key,
    required this.activeProject,
    required this.savedProjectsCount,
    required this.photoSource,
    required this.isDarkTheme,
    required this.onChangePhotoSource,
    required this.onUpdateProject,
    required this.onCapturePlan,
    required this.onRemovePlan,
    required this.onUnlockProject,
    required this.onOpenProjectsManager,
  });

  @override
  State<SurveyHeader> createState() => _SurveyHeaderState();
}

class _SurveyHeaderState extends State<SurveyHeader> {
  bool _showDataDrawer = false;
  bool _isCapturingGps = false;

  late final TextEditingController _titleController;
  late final TextEditingController _dateTimeController;
  late final TextEditingController _coordsController;

  @override
  void initState() {
    super.initState();
    _titleController =
        TextEditingController(text: widget.activeProject.projectTitle);
    _dateTimeController =
        TextEditingController(text: widget.activeProject.surveyDateTime);
    _coordsController =
        TextEditingController(text: widget.activeProject.startCoordinates);
  }

  @override
  void didUpdateWidget(covariant SurveyHeader oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.activeProject.id != widget.activeProject.id ||
        oldWidget.activeProject.projectTitle !=
            widget.activeProject.projectTitle) {
      if (_titleController.text != widget.activeProject.projectTitle) {
        _titleController.text = widget.activeProject.projectTitle;
      }
    }
    if (oldWidget.activeProject.id != widget.activeProject.id ||
        oldWidget.activeProject.surveyDateTime !=
            widget.activeProject.surveyDateTime) {
      if (_dateTimeController.text != widget.activeProject.surveyDateTime) {
        _dateTimeController.text = widget.activeProject.surveyDateTime;
      }
    }
    if (oldWidget.activeProject.id != widget.activeProject.id ||
        oldWidget.activeProject.startCoordinates !=
            widget.activeProject.startCoordinates) {
      if (_coordsController.text != widget.activeProject.startCoordinates) {
        _coordsController.text = widget.activeProject.startCoordinates;
      }
    }
  }

  @override
  void dispose() {
    _titleController.dispose();
    _dateTimeController.dispose();
    _coordsController.dispose();
    super.dispose();
  }

  Future<void> _captureGps() async {
    if (!kIsWeb && Platform.isLinux) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text(
                'GPS non disponibile su Linux desktop: inserisci le coordinate a mano.'),
          ),
        );
      }
      return;
    }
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
            const SnackBar(
              content: Text(
                  'Permesso GPS negato: abilita la posizione o inserisci a mano.'),
            ),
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
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Coordinate acquisite: $formatted')),
        );
      }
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

  Future<void> _pickDateTime() async {
    final now = DateTime.now();
    final pickedDate = await showDatePicker(
      context: context,
      initialDate: now,
      firstDate: DateTime(2020),
      lastDate: DateTime(2035),
    );
    if (pickedDate == null || !mounted) return;
    final pickedTime = await showTimePicker(
      context: context,
      initialTime: TimeOfDay.fromDateTime(now),
    );
    if (pickedTime == null || !mounted) return;
    final dt = DateTime(
      pickedDate.year,
      pickedDate.month,
      pickedDate.day,
      pickedTime.hour,
      pickedTime.minute,
    );
    final formatted = formatLocalDateTimeInput(dt);
    _dateTimeController.text = formatted;
    widget.onUpdateProject(
      widget.activeProject.copyWith(
        surveyDateTime: formatted,
        updatedAtMillis: DateTime.now().millisecondsSinceEpoch,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final isDark = widget.isDarkTheme;
    final cardBg = isDark ? const Color(0xFF1E1B18) : const Color(0xFFFAF9F6);
    final borderCol =
        isDark ? const Color(0xFF332E29) : const Color(0xFFDCD8D0);
    final mutedText =
        isDark ? const Color(0xFFA8A095) : const Color(0xFF6B655D);
    final chipBg = isDark ? const Color(0xFF28231E) : const Color(0xFFF1EFEA);

    final isInterno =
        widget.activeProject.surveyMode == SurveyMode.internoPlanimetrico;
    final isClosed = widget.activeProject.status == ProjectStatus.closed;
    final titleDisplay = widget.activeProject.projectTitle.trim().isEmpty
        ? 'Cantiere'
        : widget.activeProject.projectTitle.trim();
    final loadedPlansCount = widget.activeProject.activePlans.length;

    return Container(
      decoration: BoxDecoration(
        color: cardBg,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: borderCol),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withAlpha(isDark ? 45 : 14),
            blurRadius: 8,
            offset: const Offset(0, 2),
          ),
        ],
      ),
      clipBehavior: Clip.antiAlias,
      child: Column(
        children: [
          // Compact metadata strip
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
            child: Row(
              children: [
                const Icon(Icons.architecture,
                    size: 16, color: Color(0xFFEA580C)),
                const SizedBox(width: 6),
                Expanded(
                  child: InkWell(
                    onTap: () =>
                        setState(() => _showDataDrawer = !_showDataDrawer),
                    child: Row(
                      children: [
                        Expanded(
                          child: Text(
                            '$titleDisplay · ${isInterno ? "Interno" : "Esterno"} · ${widget.activeProject.distoModel.shortLabel}'
                            '${!isInterno ? " · Plan $loadedPlansCount" : ""}',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontSize: 12.5,
                              fontWeight: FontWeight.w700,
                              color: isDark
                                  ? Colors.white
                                  : const Color(0xFF1F242B),
                            ),
                          ),
                        ),
                        if (isClosed) ...[
                          const SizedBox(width: 6),
                          InkWell(
                            borderRadius: BorderRadius.circular(6),
                            onTap: widget.onUnlockProject,
                            child: Container(
                              padding: const EdgeInsets.symmetric(
                                  horizontal: 7, vertical: 3),
                              decoration: BoxDecoration(
                                color: const Color(0xFFDC2626),
                                borderRadius: BorderRadius.circular(6),
                              ),
                              child: const Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  Icon(Icons.lock_open,
                                      size: 12, color: Colors.white),
                                  SizedBox(width: 3),
                                  Text(
                                    'Riapri',
                                    style: TextStyle(
                                      fontSize: 10.5,
                                      fontWeight: FontWeight.w700,
                                      color: Colors.white,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ),
                        ],
                      ],
                    ),
                  ),
                ),
                const SizedBox(width: 6),
                InkWell(
                  borderRadius: BorderRadius.circular(8),
                  onTap: isClosed
                      ? null
                      : () {
                          widget.onUpdateProject(
                            widget.activeProject.copyWith(
                              surveyMode: isInterno
                                  ? SurveyMode.puntuale
                                  : SurveyMode.internoPlanimetrico,
                              hasChosenMode: true,
                              updatedAtMillis:
                                  DateTime.now().millisecondsSinceEpoch,
                            ),
                          );
                        },
                  child: Opacity(
                    opacity: isClosed ? 0.55 : 1.0,
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                          horizontal: 8, vertical: 5),
                      decoration: BoxDecoration(
                        color: chipBg,
                        borderRadius: BorderRadius.circular(8),
                        border: Border.all(color: borderCol),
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
                ),
                const SizedBox(width: 5),
                InkWell(
                  borderRadius: BorderRadius.circular(8),
                  onTap: widget.onOpenProjectsManager,
                  child: Container(
                    padding:
                        const EdgeInsets.symmetric(horizontal: 8, vertical: 5),
                    decoration: BoxDecoration(
                      color: chipBg,
                      borderRadius: BorderRadius.circular(8),
                      border: Border.all(color: borderCol),
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        const Icon(Icons.folder_outlined,
                            size: 14, color: Color(0xFFEA580C)),
                        const SizedBox(width: 4),
                        Text(
                          '${widget.savedProjectsCount}',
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
                const SizedBox(width: 5),
                InkWell(
                  borderRadius: BorderRadius.circular(8),
                  onTap: () =>
                      setState(() => _showDataDrawer = !_showDataDrawer),
                  child: Container(
                    padding:
                        const EdgeInsets.symmetric(horizontal: 9, vertical: 5),
                    decoration: BoxDecoration(
                      color: chipBg,
                      borderRadius: BorderRadius.circular(8),
                      border: Border.all(color: borderCol),
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(
                          _showDataDrawer ? 'Chiudi' : 'Dati',
                          style: TextStyle(
                            fontSize: 11.5,
                            fontWeight: FontWeight.w700,
                            color: isDark
                                ? Colors.white
                                : const Color(0xFF1F242B),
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
              padding: const EdgeInsets.fromLTRB(12, 10, 12, 12),
              decoration: BoxDecoration(
                color: chipBg,
                border: Border(top: BorderSide(color: borderCol)),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  if (isClosed) ...[
                    Container(
                      padding: const EdgeInsets.symmetric(
                          horizontal: 10, vertical: 8),
                      decoration: BoxDecoration(
                        color: const Color(0xFFDC2626).withAlpha(20),
                        borderRadius: BorderRadius.circular(10),
                        border: Border.all(
                          color: const Color(0xFFDC2626).withAlpha(110),
                        ),
                      ),
                      child: Row(
                        children: [
                          const Icon(Icons.lock_outline,
                              size: 16, color: Color(0xFFDC2626)),
                          const SizedBox(width: 8),
                          const Expanded(
                            child: Text(
                              'Progetto chiuso in memoria.',
                              style: TextStyle(
                                fontSize: 12,
                                fontWeight: FontWeight.w700,
                                color: Color(0xFFDC2626),
                              ),
                            ),
                          ),
                          FilledButton(
                            style: FilledButton.styleFrom(
                              backgroundColor: const Color(0xFFDC2626),
                              padding: const EdgeInsets.symmetric(
                                  horizontal: 10, vertical: 6),
                              minimumSize: Size.zero,
                            ),
                            onPressed: widget.onUnlockProject,
                            child: const Text(
                              'Riapri per modificare',
                              style: TextStyle(fontSize: 11.5),
                            ),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 10),
                  ],

                  // Title + Progetti shortcut
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Text(
                        'Cantiere / Progetto',
                        style: TextStyle(
                          fontSize: 11.5,
                          fontWeight: FontWeight.w700,
                          color: mutedText,
                        ),
                      ),
                      InkWell(
                        onTap: widget.onOpenProjectsManager,
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            const Icon(Icons.folder_outlined,
                                size: 14, color: Color(0xFFEA580C)),
                            const SizedBox(width: 4),
                            Text(
                              'Progetti (${widget.savedProjectsCount})',
                              style: const TextStyle(
                                fontSize: 11.5,
                                fontWeight: FontWeight.w700,
                                color: Color(0xFFEA580C),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 6),
                  TextField(
                    controller: _titleController,
                    enabled: !isClosed,
                    decoration: const InputDecoration(
                      hintText: 'Es. Rilievo Facciata Sud - Lotto 2',
                      isDense: true,
                      border: OutlineInputBorder(),
                      prefixIcon: Icon(Icons.architecture, size: 18),
                    ),
                    onChanged: (val) => widget.onUpdateProject(
                      widget.activeProject.copyWith(
                        projectTitle: val,
                        updatedAtMillis: DateTime.now().millisecondsSinceEpoch,
                      ),
                    ),
                  ),
                  const SizedBox(height: 10),

                  // Date/Time row
                  Row(
                    children: [
                      Expanded(
                        child: TextField(
                          controller: _dateTimeController,
                          enabled: !isClosed,
                          decoration: InputDecoration(
                            labelText: 'Data e ora rilievo',
                            isDense: true,
                            border: const OutlineInputBorder(),
                            prefixIcon: IconButton(
                              onPressed: isClosed ? null : _pickDateTime,
                              icon: const Icon(Icons.calendar_month_outlined,
                                  size: 18),
                            ),
                          ),
                          onChanged: (val) => widget.onUpdateProject(
                            widget.activeProject.copyWith(
                              surveyDateTime: val,
                              updatedAtMillis:
                                  DateTime.now().millisecondsSinceEpoch,
                            ),
                          ),
                        ),
                      ),
                      const SizedBox(width: 8),
                      OutlinedButton.icon(
                        onPressed: isClosed
                            ? null
                            : () {
                                final nowStr = formatLocalDateTimeInput();
                                _dateTimeController.text = nowStr;
                                widget.onUpdateProject(
                                  widget.activeProject.copyWith(
                                    surveyDateTime: nowStr,
                                    updatedAtMillis:
                                        DateTime.now().millisecondsSinceEpoch,
                                  ),
                                );
                              },
                        icon: const Icon(Icons.refresh,
                            size: 15, color: Color(0xFFEA580C)),
                        label: const Text('Ora'),
                      ),
                    ],
                  ),
                  const SizedBox(height: 8),

                  // GPS row
                  Row(
                    children: [
                      Expanded(
                        child: TextField(
                          controller: _coordsController,
                          enabled: !isClosed,
                          decoration: const InputDecoration(
                            labelText: 'Coordinate inizio (GPS)',
                            hintText: 'Es. 45.464210, 9.190020',
                            isDense: true,
                            border: OutlineInputBorder(),
                            prefixIcon: Icon(Icons.location_on_outlined, size: 18),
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
                          backgroundColor: const Color(0xFFEA580C),
                          padding: const EdgeInsets.symmetric(
                              horizontal: 12, vertical: 12),
                        ),
                        onPressed:
                            (_isCapturingGps || isClosed) ? null : _captureGps,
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
                  const SizedBox(height: 10),

                  // Modalità rilievo row
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Text(
                        'Modalità rilievo',
                        style: TextStyle(
                          fontSize: 11.5,
                          fontWeight: FontWeight.w700,
                          color: mutedText,
                        ),
                      ),
                      Flexible(
                        child: Wrap(
                          spacing: 6,
                          children: [
                            ChoiceChip(
                              label: const Text('Esterno / Puntuale',
                                  style: TextStyle(fontSize: 11.5)),
                              selected: !isInterno,
                              onSelected: isClosed
                                  ? null
                                  : (_) => widget.onUpdateProject(
                                        widget.activeProject.copyWith(
                                          surveyMode: SurveyMode.puntuale,
                                          hasChosenMode: true,
                                          updatedAtMillis: DateTime.now()
                                              .millisecondsSinceEpoch,
                                        ),
                                      ),
                            ),
                            ChoiceChip(
                              label: const Text('Interno / Planimetrico',
                                  style: TextStyle(fontSize: 11.5)),
                              selected: isInterno,
                              onSelected: isClosed
                                  ? null
                                  : (_) => widget.onUpdateProject(
                                        widget.activeProject.copyWith(
                                          surveyMode:
                                              SurveyMode.internoPlanimetrico,
                                          hasChosenMode: true,
                                          updatedAtMillis: DateTime.now()
                                              .millisecondsSinceEpoch,
                                        ),
                                      ),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 8),

                  // Strumento DISTO row
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Text(
                        'Strumento',
                        style: TextStyle(
                          fontSize: 11.5,
                          fontWeight: FontWeight.w700,
                          color: mutedText,
                        ),
                      ),
                      Wrap(
                        spacing: 8,
                        children: [
                          _DistoChip(
                            label: 'Classic',
                            assetPath: 'assets/disto_classic.png',
                            selected: widget.activeProject.distoModel ==
                                DistoModel.classic,
                            disabled: isClosed,
                            onTap: () => widget.onUpdateProject(
                              widget.activeProject.copyWith(
                                distoModel: DistoModel.classic,
                                updatedAtMillis:
                                    DateTime.now().millisecondsSinceEpoch,
                              ),
                            ),
                          ),
                          _DistoChip(
                            label: 'D5',
                            assetPath: 'assets/disto_d5.png',
                            selected:
                                widget.activeProject.distoModel == DistoModel.d5,
                            disabled: isClosed,
                            onTap: () => widget.onUpdateProject(
                              widget.activeProject.copyWith(
                                distoModel: DistoModel.d5,
                                updatedAtMillis:
                                    DateTime.now().millisecondsSinceEpoch,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ],
                  ),
                  const SizedBox(height: 8),

                  // Sorgente foto row
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Text(
                        'Sorgente',
                        style: TextStyle(
                          fontSize: 11.5,
                          fontWeight: FontWeight.w700,
                          color: mutedText,
                        ),
                      ),
                      Wrap(
                        spacing: 8,
                        children: [
                          ChoiceChip(
                            label: const Text('Fotocamera',
                                style: TextStyle(fontSize: 11.5)),
                            selected: widget.photoSource == PhotoSource.camera,
                            onSelected: (_) =>
                                widget.onChangePhotoSource(PhotoSource.camera),
                          ),
                          ChoiceChip(
                            label: const Text('Galleria',
                                style: TextStyle(fontSize: 11.5)),
                            selected: widget.photoSource == PhotoSource.gallery,
                            onSelected: (_) =>
                                widget.onChangePhotoSource(PhotoSource.gallery),
                          ),
                        ],
                      ),
                    ],
                  ),
                  const SizedBox(height: 10),

                  // Planimetrie (illimitate)
                  for (final plan in widget.activeProject.activePlans) ...[
                    _PlanimetriaHeaderRow(
                      label: plan.displayName,
                      planNumber: plan.index,
                      imagePath: plan.imgPath,
                      photoSource: widget.photoSource,
                      disabled: isClosed,
                      onCapture: () => widget.onCapturePlan(plan.index),
                      onRemove: () => widget.onRemovePlan(plan.index),
                    ),
                    const SizedBox(height: 6),
                  ],
                  Align(
                    alignment: Alignment.centerRight,
                    child: OutlinedButton.icon(
                      style: OutlinedButton.styleFrom(
                        padding: const EdgeInsets.symmetric(
                            horizontal: 10, vertical: 7),
                        minimumSize: Size.zero,
                      ),
                      onPressed: isClosed
                          ? null
                          : () => widget.onCapturePlan(
                                widget.activeProject.nextPlanIndex,
                              ),
                      icon: const Icon(Icons.add, size: 16),
                      label: const Text(
                        'Aggiungi planimetria',
                        style: TextStyle(
                            fontSize: 11.5, fontWeight: FontWeight.w700),
                      ),
                    ),
                  ),
                ],
              ),
            ),
        ],
      ),
    );
  }
}

class _DistoChip extends StatelessWidget {
  final String label;
  final String assetPath;
  final bool selected;
  final bool disabled;
  final VoidCallback onTap;

  const _DistoChip({
    required this.label,
    required this.assetPath,
    required this.selected,
    required this.disabled,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return InkWell(
      borderRadius: BorderRadius.circular(10),
      onTap: disabled ? null : onTap,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
        decoration: BoxDecoration(
          color: selected
              ? const Color(0xFFDC2626).withAlpha(24)
              : Theme.of(context).colorScheme.surface,
          borderRadius: BorderRadius.circular(10),
          border: Border.all(
            color: selected
                ? const Color(0xFFDC2626)
                : Theme.of(context).dividerColor,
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
              const Icon(Icons.check, size: 14, color: Color(0xFFDC2626)),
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
                    fontWeight: selected ? FontWeight.w900 : FontWeight.w700,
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

class _PlanimetriaHeaderRow extends StatelessWidget {
  final String label;
  final int planNumber;
  final String? imagePath;
  final PhotoSource photoSource;
  final bool disabled;
  final VoidCallback onCapture;
  final VoidCallback onRemove;

  const _PlanimetriaHeaderRow({
    required this.label,
    required this.planNumber,
    required this.imagePath,
    required this.photoSource,
    required this.disabled,
    required this.onCapture,
    required this.onRemove,
  });

  @override
  Widget build(BuildContext context) {
    final hasImg = imagePath != null &&
        imagePath!.isNotEmpty &&
        File(imagePath!).existsSync();

    return Row(
      children: [
        Expanded(
          child: Text(
            label,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w600),
          ),
        ),
        if (hasImg) ...[
          Stack(
            clipBehavior: Clip.none,
            children: [
              InkWell(
                onTap: () => showPhotoPreviewModal(
                  context,
                  imagePath: imagePath!,
                  title: 'Planimetria $planNumber',
                ),
                borderRadius: BorderRadius.circular(8),
                child: ClipRRect(
                  borderRadius: BorderRadius.circular(8),
                  child: Image.file(
                    File(imagePath!),
                    width: 48,
                    height: 36,
                    fit: BoxFit.cover,
                  ),
                ),
              ),
              if (!disabled)
                Positioned(
                  right: -4,
                  top: -4,
                  child: InkWell(
                    onTap: onRemove,
                    child: Container(
                      width: 18,
                      height: 18,
                      decoration: const BoxDecoration(
                        color: Color(0xFFDC2626),
                        shape: BoxShape.circle,
                      ),
                      child: const Icon(Icons.close,
                          size: 12, color: Colors.white),
                    ),
                  ),
                ),
            ],
          ),
          const SizedBox(width: 8),
        ],
        FilledButton.icon(
          style: FilledButton.styleFrom(
            backgroundColor: const Color(0xFFEA580C),
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
            minimumSize: Size.zero,
          ),
          onPressed: disabled ? null : onCapture,
          icon: Icon(
            photoSource == PhotoSource.gallery
                ? Icons.image_outlined
                : Icons.camera_alt_outlined,
            size: 15,
          ),
          label: Text(
            photoSource == PhotoSource.gallery ? 'Galleria' : 'Foto',
            style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w700),
          ),
        ),
      ],
    );
  }
}
