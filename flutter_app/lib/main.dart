import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'models/survey_models.dart';
import 'services/export_service.dart';
import 'services/internal_geometry.dart';
import 'services/storage_service.dart';
import 'widgets/floor_plan_assembly_pane.dart';
import 'widgets/internal_survey_pane.dart';
import 'widgets/puntuale_capture_pane.dart';
import 'widgets/results_export_pane.dart';
import 'widgets/survey_header.dart';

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

enum _AppTab { capture, planimetry, results, settings }

class RilievoDistoApp extends StatefulWidget {
  const RilievoDistoApp({super.key});

  @override
  State<RilievoDistoApp> createState() => _RilievoDistoAppState();
}

class _RilievoDistoAppState extends State<RilievoDistoApp> {
  final StorageService _storage = StorageService();
  bool _loaded = false;
  bool _isDarkTheme = false;
  PhotoSource _photoSource = PhotoSource.camera;
  List<SurveyProject> _projects = [];
  List<SurveyPoint> _points = [];
  String _activeProjectId = '';
  _AppTab _tab = _AppTab.capture;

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

  void _createProject() {
    final now = DateTime.now().millisecondsSinceEpoch;
    final newProj = SurveyProject(
      id: 'proj_$now',
      projectTitle: 'Cantiere ${_projects.length + 1}',
      surveyDateTime: DateTime.now().toIso8601String().substring(0, 16),
      startCoordinates: '',
      distoModel: DistoModel.classic,
      surveyMode: SurveyMode.internoPlanimetrico,
      internalData: createDefaultInternalData(),
      createdAtMillis: now,
      updatedAtMillis: now,
    );
    setState(() {
      _projects = [newProj, ..._projects];
      _activeProjectId = newProj.id;
    });
    _storage.saveProjects(_projects);
    _storage.saveActiveProjectId(newProj.id);
  }

  void _deleteProject(String id) {
    if (_projects.length <= 1) return;
    setState(() {
      _projects = _projects.where((p) => p.id != id).toList();
      _points = _points.where((pt) => pt.projectId != id).toList();
      if (_activeProjectId == id) {
        _activeProjectId = _projects.first.id;
      }
    });
    _storage.saveProjects(_projects);
    _storage.savePoints(_points);
    _storage.saveActiveProjectId(_activeProjectId);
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
                final project = _activeProject;
                final projectPoints = _points
                    .where((pt) => pt.projectId == project.id)
                    .toList();
                final internalData =
                    project.internalData ?? createDefaultInternalData();

                return Scaffold(
                  backgroundColor: bgColor,
                  appBar: SurveyAppBar(
                    activeProject: project,
                    projects: _projects,
                    isDarkTheme: _isDarkTheme,
                    onToggleTheme: () {
                      setState(() => _isDarkTheme = !_isDarkTheme);
                      _storage.saveTheme(_isDarkTheme);
                    },
                    onSelectProject: (id) {
                      setState(() => _activeProjectId = id);
                      _storage.saveActiveProjectId(id);
                    },
                    onCreateProject: _createProject,
                    onDeleteProject: _deleteProject,
                  ),
                  body: SafeArea(
                    top: false,
                    child: Center(
                      child: ConstrainedBox(
                        constraints: const BoxConstraints(maxWidth: 600),
                        child: ListView(
                          padding: const EdgeInsets.fromLTRB(12, 10, 12, 24),
                          children: [
                            SurveyHeader(
                              activeProject: project,
                              projects: _projects,
                              photoSource: _photoSource,
                              isDarkTheme: _isDarkTheme,
                              onToggleTheme: () {
                                setState(() => _isDarkTheme = !_isDarkTheme);
                                _storage.saveTheme(_isDarkTheme);
                              },
                              onChangePhotoSource: (src) {
                                setState(() => _photoSource = src);
                                _storage.savePhotoSource(src);
                              },
                              onUpdateProject: _updateProject,
                              onSelectProject: (id) {
                                setState(() => _activeProjectId = id);
                                _storage.saveActiveProjectId(id);
                              },
                              onCreateProject: _createProject,
                              onDeleteProject: _deleteProject,
                            ),
                            const SizedBox(height: 10),
                            if (_tab == _AppTab.capture)
                              (project.surveyMode ==
                                      SurveyMode.internoPlanimetrico
                                  ? InternalSurveyPane(
                                      internalData: internalData,
                                      photoSource: _photoSource,
                                      isDarkTheme: _isDarkTheme,
                                      onChangeInternalData: (nextInternal) {
                                        _updateProject(
                                          project.copyWith(
                                            internalData: nextInternal,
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
                                            () => _points = [pt, ..._points]);
                                        _storage.savePoints(_points);
                                      },
                                      onDeletePoint: (ptId) {
                                        setState(() => _points = _points
                                            .where((e) => e.id != ptId)
                                            .toList());
                                        _storage.savePoints(_points);
                                      },
                                    ))
                            else if (_tab == _AppTab.planimetry)
                              FloorPlanAssemblyPane(
                                internalData: internalData,
                                isDarkTheme: _isDarkTheme,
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
                                            content:
                                                Text('Errore export DXF: $e')),
                                      );
                                    }
                                  }
                                },
                              )
                            else if (_tab == _AppTab.results)
                              ResultsExportPane(
                                activeProject: project,
                                projectPoints: projectPoints,
                              )
                            else
                              Card(
                                margin: EdgeInsets.zero,
                                child: Padding(
                                  padding: const EdgeInsets.all(14),
                                  child: Column(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.stretch,
                                    children: [
                                      const Text(
                                        'Impostazioni Rilievo',
                                        style: TextStyle(
                                            fontSize: 15,
                                            fontWeight: FontWeight.w800),
                                      ),
                                      const SizedBox(height: 10),
                                      SwitchListTile(
                                        contentPadding: EdgeInsets.zero,
                                        title: const Text('Tema scuro'),
                                        value: _isDarkTheme,
                                        onChanged: (v) {
                                          setState(() => _isDarkTheme = v);
                                          _storage.saveTheme(v);
                                        },
                                      ),
                                      ListTile(
                                        contentPadding: EdgeInsets.zero,
                                        title: const Text('Origine foto'),
                                        trailing: DropdownButton<PhotoSource>(
                                          value: _photoSource,
                                          items: const [
                                            DropdownMenuItem(
                                              value: PhotoSource.camera,
                                              child: Text('Fotocamera'),
                                            ),
                                            DropdownMenuItem(
                                              value: PhotoSource.gallery,
                                              child: Text('Galleria'),
                                            ),
                                          ],
                                          onChanged: (src) {
                                            if (src != null) {
                                              setState(
                                                  () => _photoSource = src);
                                              _storage.savePhotoSource(src);
                                            }
                                          },
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                              ),
                          ],
                        ),
                      ),
                    ),
                  ),
                  bottomNavigationBar: NavigationBar(
                    selectedIndex: _tab.index,
                    onDestinationSelected: (idx) =>
                        setState(() => _tab = _AppTab.values[idx]),
                    destinations: const [
                      NavigationDestination(
                        icon: Icon(Icons.camera_alt_outlined),
                        selectedIcon:
                            Icon(Icons.camera_alt, color: Color(0xFFE30613)),
                        label: 'Acquisizione',
                      ),
                      NavigationDestination(
                        icon: Icon(Icons.layers_outlined),
                        selectedIcon:
                            Icon(Icons.layers, color: Color(0xFFE30613)),
                        label: 'Planimetria',
                      ),
                      NavigationDestination(
                        icon: Icon(Icons.table_chart_outlined),
                        selectedIcon:
                            Icon(Icons.table_chart, color: Color(0xFFE30613)),
                        label: 'Tabella',
                      ),
                      NavigationDestination(
                        icon: Icon(Icons.settings_outlined),
                        selectedIcon:
                            Icon(Icons.settings, color: Color(0xFFE30613)),
                        label: 'Impostazioni',
                      ),
                    ],
                  ),
                );
              },
            ),
    );
  }
}
