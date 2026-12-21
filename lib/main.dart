import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:image_picker/image_picker.dart';
import 'models/survey_models.dart';
import 'services/export_service.dart';
import 'services/internal_geometry.dart';
import 'services/storage_service.dart';
import 'widgets/account_settings_view.dart';
import 'widgets/floor_plan_assembly_pane.dart';
import 'widgets/internal_survey_pane.dart';
import 'widgets/projects_bottom_bar.dart';
import 'widgets/projects_manager_modal.dart';
import 'widgets/puntuale_capture_pane.dart';
import 'widgets/results_export_pane.dart';
import 'widgets/survey_header.dart';
import 'widgets/survey_mode_modal.dart';

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  SystemChrome.setSystemUIOverlayStyle(
    const SystemUiOverlayStyle(
      statusBarColor: Color(0xFF1C1E22),
      statusBarIconBrightness: Brightness.light,
      statusBarBrightness: Brightness.dark,
    ),
  );
  runApp(const RilievoDistoApp());
}

enum _NavDestination { capture, planimetry, results, settings }

class RilievoDistoApp extends StatefulWidget {
  const RilievoDistoApp({super.key});

  @override
  State<RilievoDistoApp> createState() => _RilievoDistoAppState();
}

class _RilievoDistoAppState extends State<RilievoDistoApp> {
  final StorageService _storage = StorageService();
  final ImagePicker _picker = ImagePicker();

  bool _loaded = false;
  bool _checkedInitialModePrompt = false;
  bool _isDarkTheme = false;
  PhotoSource _photoSource = PhotoSource.camera;
  List<SurveyProject> _projects = [];
  List<SurveyPoint> _points = [];
  String _activeProjectId = '';
  _NavDestination _tab = _NavDestination.capture;

  @override
  void initState() {
    super.initState();
    _initData();
  }

  Future<void> _initData() async {
    final data = await _storage.loadAll();
    if (!mounted) return;
    setState(() {
      _projects = data.projects;
      _points = data.points;
      _activeProjectId = data.activeProjectId;
      _isDarkTheme = data.isDarkTheme;
      _photoSource = data.photoSource;
      _loaded = true;
    });
  }

  SurveyProject get _activeProject {
    return _projects.firstWhere(
      (p) => p.id == _activeProjectId,
      orElse: () => _projects.first,
    );
  }

  void _updateProject(SurveyProject updated) {
    setState(() {
      _projects =
          _projects.map((p) => p.id == updated.id ? updated : p).toList();
    });
    _storage.saveProjects(_projects);
  }

  Future<void> _maybePromptInitialMode(BuildContext scaffoldCtx) async {
    if (_checkedInitialModePrompt || !_loaded) return;
    _checkedInitialModePrompt = true;

    final project = _activeProject;
    final hasPoints = _points.any((pt) => pt.projectId == project.id);
    if (!project.hasChosenMode &&
        !hasPoints &&
        project.projectTitle.trim().isEmpty) {
      final chosen = await showSurveyModeModal(
        scaffoldCtx,
        currentMode: project.surveyMode,
        allowDismiss: false,
      );
      if (!mounted) return;
      final selectedMode = chosen ?? project.surveyMode;
      _updateProject(
        project.copyWith(
          surveyMode: selectedMode,
          hasChosenMode: true,
          internalData: selectedMode == SurveyMode.internoPlanimetrico
              ? (project.internalData ?? createDefaultInternalData())
              : project.internalData,
          updatedAtMillis: DateTime.now().millisecondsSinceEpoch,
        ),
      );
    }
  }

  Future<void> _capturePlan(
    BuildContext scaffoldCtx,
    SurveyProject project,
    int planNumber, {
    ImageSource? sourceOverride,
  }) async {
    if (project.status == ProjectStatus.closed) {
      ScaffoldMessenger.of(scaffoldCtx).showSnackBar(
        const SnackBar(
          content: Text('Cantiere chiuso. Riaprilo per modificare le planimetrie.'),
        ),
      );
      return;
    }

    final src = sourceOverride ??
        (_photoSource == PhotoSource.gallery
            ? ImageSource.gallery
            : ImageSource.camera);
    final picked = await _picker.pickImage(source: src, imageQuality: 88);
    if (picked == null || !mounted) return;

    _updateProject(project.withPlanPath(planNumber, picked.path));
  }

  void _removePlan(SurveyProject project, int planNumber) {
    if (project.status == ProjectStatus.closed) return;
    _updateProject(project.withPlanRemoved(planNumber));
  }

  void _renamePlan(SurveyProject project, int planNumber, String label) {
    if (project.status == ProjectStatus.closed) return;
    _updateProject(project.withPlanLabel(planNumber, label));
  }

  void _finishProject(BuildContext scaffoldCtx, SurveyProject project) {
    final now = DateTime.now().millisecondsSinceEpoch;
    _updateProject(
      project.copyWith(
        status: ProjectStatus.closed,
        updatedAtMillis: now,
      ),
    );
    ScaffoldMessenger.of(scaffoldCtx).showSnackBar(
      const SnackBar(
        content: Text(
          'Cantiere chiuso e archiviato. Ora puoi avviare un nuovo rilievo.',
        ),
      ),
    );
  }

  void _unlockProject(BuildContext scaffoldCtx, SurveyProject project) {
    final now = DateTime.now().millisecondsSinceEpoch;
    _updateProject(
      project.copyWith(
        status: ProjectStatus.active,
        updatedAtMillis: now,
      ),
    );
    ScaffoldMessenger.of(scaffoldCtx).showSnackBar(
      const SnackBar(
        content: Text('Cantiere riaperto in modalità modifica.'),
      ),
    );
  }

  Future<void> _createNewProject(BuildContext scaffoldCtx) async {
    final chosenMode = await showSurveyModeModal(
      scaffoldCtx,
      currentMode: _activeProject.surveyMode,
      allowDismiss: true,
    );
    if (chosenMode == null || !mounted) return;

    final now = DateTime.now().millisecondsSinceEpoch;
    final newProj = SurveyProject(
      id: 'proj_$now',
      projectTitle: '',
      surveyDateTime: formatLocalDateTimeInput(),
      startCoordinates: '',
      distoModel: _activeProject.distoModel,
      surveyMode: chosenMode,
      hasChosenMode: true,
      status: ProjectStatus.active,
      internalData: createDefaultInternalData(),
      createdAtMillis: now,
      updatedAtMillis: now,
    );

    setState(() {
      _projects = [newProj, ..._projects];
      _activeProjectId = newProj.id;
      _tab = _NavDestination.capture;
    });
    _storage.saveProjects(_projects);
    _storage.saveActiveProjectId(newProj.id);
  }

  void _selectProject(String id, {bool unlockIfClosed = false}) {
    final now = DateTime.now().millisecondsSinceEpoch;
    setState(() {
      if (unlockIfClosed) {
        _projects = _projects
            .map((p) => p.id == id && p.status == ProjectStatus.closed
                ? p.copyWith(
                    status: ProjectStatus.active,
                    updatedAtMillis: now,
                  )
                : p)
            .toList();
      }
      _activeProjectId = id;
      if (_tab == _NavDestination.settings) {
        _tab = _NavDestination.capture;
      } else if (_tab == _NavDestination.planimetry &&
          _activeProject.surveyMode != SurveyMode.internoPlanimetrico) {
        _tab = _NavDestination.capture;
      }
    });
    if (unlockIfClosed) {
      _storage.saveProjects(_projects);
    }
    _storage.saveActiveProjectId(id);
  }

  void _deleteProject(String id) {
    final remainingProjects = _projects.where((p) => p.id != id).toList();
    final remainingPoints = _points.where((pt) => pt.projectId != id).toList();

    if (remainingProjects.isEmpty) {
      final now = DateTime.now().millisecondsSinceEpoch;
      final fallback = SurveyProject(
        id: 'proj_$now',
        projectTitle: '',
        surveyDateTime: formatLocalDateTimeInput(),
        startCoordinates: '',
        distoModel: DistoModel.classic,
        surveyMode: SurveyMode.internoPlanimetrico,
        hasChosenMode: false,
        internalData: createDefaultInternalData(),
        createdAtMillis: now,
        updatedAtMillis: now,
      );
      setState(() {
        _projects = [fallback];
        _points = remainingPoints;
        _activeProjectId = fallback.id;
        _tab = _NavDestination.capture;
        _checkedInitialModePrompt = false;
      });
    } else {
      setState(() {
        _projects = remainingProjects;
        _points = remainingPoints;
        if (_activeProjectId == id) {
          _activeProjectId = remainingProjects.first.id;
        }
      });
    }
    _storage.saveProjects(_projects);
    _storage.savePoints(_points);
    _storage.saveActiveProjectId(_activeProjectId);
  }

  Future<void> _openProjectsManager(BuildContext scaffoldCtx) async {
    final counts = <String, int>{};
    for (final pt in _points) {
      counts[pt.projectId] = (counts[pt.projectId] ?? 0) + 1;
    }
    await showProjectsManagerModal(
      scaffoldCtx,
      projects: _projects,
      activeProjectId: _activeProjectId,
      pointCountsByProject: counts,
      onExportProject: (projectId, format) async {
        final proj = _projects.firstWhere(
          (p) => p.id == projectId,
          orElse: () => _activeProject,
        );
        final pts = _points.where((pt) => pt.projectId == proj.id).toList();
        try {
          await shareExportFormat(proj, pts, format.name);
        } catch (e) {
          if (scaffoldCtx.mounted) {
            ScaffoldMessenger.of(scaffoldCtx).showSnackBar(
              SnackBar(content: Text('Errore esportazione: $e')),
            );
          }
        }
      },
      onSelectProject: _selectProject,
      onCreateNewProject: () => _createNewProject(scaffoldCtx),
      onDeleteProject: _deleteProject,
    );
  }

  @override
  Widget build(BuildContext context) {
    final bgColor =
        _isDarkTheme ? const Color(0xFF141210) : const Color(0xFFECEAE6);

    return MaterialApp(
      debugShowCheckedModeBanner: false,
      title: 'Rilievo Disto',
      themeMode: _isDarkTheme ? ThemeMode.dark : ThemeMode.light,
      theme: ThemeData(
        useMaterial3: true,
        colorSchemeSeed: const Color(0xFFE30613),
        scaffoldBackgroundColor: const Color(0xFFECEAE6),
      ),
      darkTheme: ThemeData(
        useMaterial3: true,
        brightness: Brightness.dark,
        colorSchemeSeed: const Color(0xFFE30613),
        scaffoldBackgroundColor: const Color(0xFF141210),
      ),
      home: !_loaded
          ? Scaffold(
              backgroundColor: bgColor,
              body: const Center(
                child: CircularProgressIndicator(color: Color(0xFFE30613)),
              ),
            )
          : Builder(
              builder: (scaffoldCtx) {
                WidgetsBinding.instance.addPostFrameCallback((_) {
                  _maybePromptInitialMode(scaffoldCtx);
                });

                final project = _activeProject;
                final isInterno =
                    project.surveyMode == SurveyMode.internoPlanimetrico;
                final isClosed = project.status == ProjectStatus.closed;
                final projectPoints = _points
                    .where((pt) => pt.projectId == project.id)
                    .toList();
                final internalData =
                    project.internalData ?? createDefaultInternalData();

                final navDestinations = <_NavDestination>[
                  _NavDestination.capture,
                  if (isInterno) _NavDestination.planimetry,
                  _NavDestination.results,
                  _NavDestination.settings,
                ];

                final effectiveTab =
                    navDestinations.contains(_tab) ? _tab : _NavDestination.capture;
                final selectedNavIndex = navDestinations.indexOf(effectiveTab);

                final effectiveBg = isInterno
                    ? bgColor
                    : (_isDarkTheme
                        ? const Color(0xFF141813)
                        : const Color(0xFFDDE4DA));

                return Scaffold(
                  backgroundColor: effectiveBg,
                  appBar: SurveyAppBar(
                    activeProject: project,
                    isDarkTheme: _isDarkTheme,
                    onToggleTheme: () {
                      setState(() => _isDarkTheme = !_isDarkTheme);
                      _storage.saveTheme(_isDarkTheme);
                    },
                    onOpenProjectsManager: () =>
                        _openProjectsManager(scaffoldCtx),
                    onOpenSettings: () => setState(
                      () => _tab = _NavDestination.settings,
                    ),
                  ),
                  body: SafeArea(
                    top: false,
                    child: Center(
                      child: ConstrainedBox(
                        constraints: const BoxConstraints(maxWidth: 640),
                        child: ListView(
                          padding: const EdgeInsets.fromLTRB(12, 10, 12, 24),
                          children: [
                            if (effectiveTab != _NavDestination.settings) ...[
                              SurveyHeader(
                                activeProject: project,
                                savedProjectsCount: _projects.length,
                                photoSource: _photoSource,
                                isDarkTheme: _isDarkTheme,
                                onChangePhotoSource: (src) {
                                  setState(() => _photoSource = src);
                                  _storage.savePhotoSource(src);
                                },
                                onUpdateProject: (updated) {
                                  final prevMode = project.surveyMode;
                                  final next =
                                      updated.surveyMode ==
                                                  SurveyMode.internoPlanimetrico &&
                                              updated.internalData == null
                                          ? updated.copyWith(
                                              internalData:
                                                  createDefaultInternalData(),
                                            )
                                          : updated;
                                  _updateProject(next);
                                  if (prevMode != next.surveyMode &&
                                      next.surveyMode !=
                                          SurveyMode.internoPlanimetrico &&
                                      _tab == _NavDestination.planimetry) {
                                    setState(
                                      () => _tab = _NavDestination.capture,
                                    );
                                  }
                                },
                                onCapturePlan: (planNumber) =>
                                    _capturePlan(scaffoldCtx, project, planNumber),
                                onRemovePlan: (planNumber) =>
                                    _removePlan(project, planNumber),
                                onUnlockProject: () =>
                                    _unlockProject(scaffoldCtx, project),
                                onOpenProjectsManager: () =>
                                    _openProjectsManager(scaffoldCtx),
                              ),
                              const SizedBox(height: 10),
                            ],
                            if (effectiveTab == _NavDestination.capture)
                              (isInterno
                                  ? InternalSurveyPane(
                                      internalData: internalData,
                                      photoSource: _photoSource,
                                      distoModel: project.distoModel,
                                      isDarkTheme: _isDarkTheme,
                                      isClosed: isClosed,
                                        onChangeInternalData: (nextInternal) {
                                          _updateProject(
                                            project.copyWith(
                                              internalData: nextInternal,
                                              updatedAtMillis: DateTime.now()
                                                  .millisecondsSinceEpoch,
                                            ),
                                          );
                                        },
                                        onDistoModelChanged: (model) {
                                          _updateProject(
                                            project.copyWith(
                                              distoModel: model,
                                              updatedAtMillis: DateTime.now()
                                                  .millisecondsSinceEpoch,
                                            ),
                                          );
                                        },
                                      )
                                  : PuntualeCapturePane(
                                      activeProject: project,
                                      projectPoints: projectPoints,
                                      photoSource: _photoSource,
                                      onAddPoint: (pt) {
                                        setState(
                                          () => _points = [pt, ..._points],
                                        );
                                        _storage.savePoints(_points);
                                      },
                                      onDeletePoint: (ptId) {
                                        setState(() {
                                          _points = _points
                                              .where((e) => e.id != ptId)
                                              .toList();
                                        });
                                        _storage.savePoints(_points);
                                      },
                                      onDistoModelChanged: (model) {
                                        _updateProject(
                                          project.copyWith(
                                            distoModel: model,
                                            updatedAtMillis: DateTime.now()
                                                .millisecondsSinceEpoch,
                                          ),
                                        );
                                      },
                                      onCapturePlan: (planNumber,
                                              {sourceOverride}) =>
                                          _capturePlan(
                                        scaffoldCtx,
                                        project,
                                        planNumber,
                                        sourceOverride: sourceOverride,
                                      ),
                                      onRemovePlan: (planNumber) =>
                                          _removePlan(project, planNumber),
                                      onRenamePlan: (planNumber, label) =>
                                          _renamePlan(
                                              project, planNumber, label),
                                    ))
                            else if (effectiveTab == _NavDestination.planimetry)
                              FloorPlanAssemblyPane(
                                internalData: internalData,
                                isDarkTheme: _isDarkTheme,
                                isClosed: isClosed,
                                onChangeInternalData: (nextInternal) {
                                  _updateProject(
                                    project.copyWith(
                                      internalData: nextInternal,
                                      updatedAtMillis:
                                          DateTime.now().millisecondsSinceEpoch,
                                    ),
                                  );
                                },
                                onExportDxf: () async {
                                  try {
                                    await shareBuildingDxf(project);
                                  } catch (e) {
                                    if (scaffoldCtx.mounted) {
                                      ScaffoldMessenger.of(scaffoldCtx)
                                          .showSnackBar(
                                        SnackBar(
                                          content: Text('Errore export DXF: $e'),
                                        ),
                                      );
                                    }
                                  }
                                },
                              )
                            else if (effectiveTab == _NavDestination.results)
                              ResultsExportPane(
                                activeProject: project,
                                projectPoints: projectPoints,
                                onUpdatePoint: (updatedPt) {
                                  setState(() {
                                    _points = _points
                                        .map((pt) =>
                                            pt.id == updatedPt.id
                                                ? updatedPt
                                                : pt)
                                        .toList();
                                  });
                                  _storage.savePoints(_points);
                                },
                                onDeletePoint: (ptId) {
                                  setState(() {
                                    _points = _points
                                        .where((e) => e.id != ptId)
                                        .toList();
                                  });
                                  _storage.savePoints(_points);
                                },
                                onClearAll: () {
                                  if (isInterno) {
                                    _updateProject(
                                      project.copyWith(
                                        internalData:
                                            createDefaultInternalData(),
                                        updatedAtMillis: DateTime.now()
                                            .millisecondsSinceEpoch,
                                      ),
                                    );
                                  } else {
                                    setState(() {
                                      _points = _points
                                          .where(
                                              (pt) => pt.projectId != project.id)
                                          .toList();
                                    });
                                    _storage.savePoints(_points);
                                  }
                                },
                              )
                            else
                              AccountSettingsView(
                                isDarkTheme: _isDarkTheme,
                                distoModel: project.distoModel,
                                photoSource: _photoSource,
                                pointsCount: projectPoints.length,
                                roomsCount: internalData.rooms.length,
                                surveyMode: project.surveyMode,
                                onToggleTheme: () {
                                  setState(() => _isDarkTheme = !_isDarkTheme);
                                  _storage.saveTheme(_isDarkTheme);
                                },
                                onDistoModelChanged: (model) {
                                  _updateProject(
                                    project.copyWith(
                                      distoModel: model,
                                      updatedAtMillis:
                                          DateTime.now().millisecondsSinceEpoch,
                                    ),
                                  );
                                },
                                onPhotoSourceChanged: (src) {
                                  setState(() => _photoSource = src);
                                  _storage.savePhotoSource(src);
                                },
                              ),
                            if (effectiveTab != _NavDestination.settings) ...[
                              const SizedBox(height: 12),
                              ProjectsBottomBar(
                                projectTitle: project.projectTitle,
                                projectStatus: project.status,
                                savedProjectsCount: _projects.length,
                                onFinishProject: () =>
                                    _finishProject(scaffoldCtx, project),
                                onNewProject: () =>
                                    _createNewProject(scaffoldCtx),
                                onEditOrOpenProjects: () =>
                                    _openProjectsManager(scaffoldCtx),
                                onDeleteCurrentProject: () =>
                                    _deleteProject(project.id),
                              ),
                            ],
                          ],
                        ),
                      ),
                    ),
                  ),
                  bottomNavigationBar: Theme(
                    data: isInterno
                        ? Theme.of(scaffoldCtx)
                        : Theme.of(scaffoldCtx).copyWith(
                            navigationBarTheme: NavigationBarThemeData(
                              backgroundColor: _isDarkTheme
                                  ? const Color(0xFF1E241C)
                                  : const Color(0xFFACB9A6),
                              surfaceTintColor: Colors.transparent,
                              indicatorColor: _isDarkTheme
                                  ? const Color(0xFF394635)
                                  : const Color(0xFFE9EEE7),
                            ),
                          ),
                    child: NavigationBar(
                      selectedIndex: selectedNavIndex,
                      onDestinationSelected: (idx) {
                        setState(() => _tab = navDestinations[idx]);
                      },
                      destinations: [
                        const NavigationDestination(
                          icon: Icon(Icons.camera_alt_outlined),
                          selectedIcon:
                              Icon(Icons.camera_alt, color: Color(0xFFE30613)),
                          label: 'Acquisizione',
                        ),
                        if (isInterno)
                          const NavigationDestination(
                            icon: Icon(Icons.layers_outlined),
                            selectedIcon:
                                Icon(Icons.layers, color: Color(0xFFE30613)),
                            label: 'Planimetria',
                          ),
                        NavigationDestination(
                          icon: const Icon(Icons.table_chart_outlined),
                          selectedIcon: const Icon(
                            Icons.table_chart,
                            color: Color(0xFFE30613),
                          ),
                          label: isInterno
                              ? 'Tabella'
                              : 'Tabella (${projectPoints.length})',
                        ),
                        const NavigationDestination(
                          icon: Icon(Icons.settings_outlined),
                          selectedIcon:
                              Icon(Icons.settings, color: Color(0xFFE30613)),
                          label: 'Impostazioni',
                        ),
                      ],
                    ),
                  ),
                );
              },
            ),
    );
  }
}
