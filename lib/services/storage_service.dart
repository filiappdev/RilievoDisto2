import 'dart:convert';
import 'package:shared_preferences/shared_preferences.dart';
import '../models/survey_models.dart';
import 'internal_geometry.dart';

class StorageService {
  static const _projectsKey = 'rilievo_disto_projects_v1';
  static const _pointsKey = 'rilievo_disto_points_v1';
  static const _activeProjectIdKey = 'rilievo_disto_active_id_v1';
  static const _darkThemeKey = 'rilievo_disto_dark_theme_v1';
  static const _photoSourceKey = 'rilievo_disto_photo_source_v1';

  Future<({
    List<SurveyProject> projects,
    List<SurveyPoint> points,
    String activeProjectId,
    bool isDarkTheme,
    PhotoSource photoSource,
  })> loadAll() async {
    final prefs = await SharedPreferences.getInstance();
    final isDarkTheme = prefs.getBool(_darkThemeKey) ?? false;
    final photoSource = (prefs.getString(_photoSourceKey) == 'GALLERY')
        ? PhotoSource.gallery
        : PhotoSource.camera;

    final rawProjects = prefs.getString(_projectsKey);
    final projects = <SurveyProject>[];
    if (rawProjects != null && rawProjects.isNotEmpty) {
      final decoded = jsonDecode(rawProjects) as List<dynamic>;
      for (final item in decoded) {
        projects.add(
          SurveyProject.fromJson(Map<String, dynamic>.from(item as Map)),
        );
      }
    }

    if (projects.isEmpty) {
      final now = DateTime.now().millisecondsSinceEpoch;
      projects.add(
        SurveyProject(
          id: 'proj_initial',
          projectTitle: '',
          surveyDateTime: formatLocalDateTimeInput(),
          startCoordinates: '',
          distoModel: DistoModel.classic,
          surveyMode: SurveyMode.internoPlanimetrico,
          hasChosenMode: false,
          internalData: createDefaultInternalData(),
          createdAtMillis: now,
          updatedAtMillis: now,
        ),
      );
    }

    final rawPoints = prefs.getString(_pointsKey);
    final points = <SurveyPoint>[];
    if (rawPoints != null && rawPoints.isNotEmpty) {
      final decoded = jsonDecode(rawPoints) as List<dynamic>;
      for (final item in decoded) {
        points.add(
          SurveyPoint.fromJson(Map<String, dynamic>.from(item as Map)),
        );
      }
    }

    final savedActive = prefs.getString(_activeProjectIdKey);
    final activeProjectId = projects.any((p) => p.id == savedActive)
        ? savedActive!
        : projects.first.id;

    return (
      projects: projects,
      points: points,
      activeProjectId: activeProjectId,
      isDarkTheme: isDarkTheme,
      photoSource: photoSource,
    );
  }

  Future<void> saveProjects(List<SurveyProject> projects) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(
      _projectsKey,
      jsonEncode(projects.map((p) => p.toJson()).toList()),
    );
  }

  Future<void> savePoints(List<SurveyPoint> points) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(
      _pointsKey,
      jsonEncode(points.map((p) => p.toJson()).toList()),
    );
  }

  Future<void> saveActiveProjectId(String id) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_activeProjectIdKey, id);
  }

  Future<void> saveTheme(bool isDark) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool(_darkThemeKey, isDark);
  }

  Future<void> savePhotoSource(PhotoSource src) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(
      _photoSourceKey,
      src == PhotoSource.gallery ? 'GALLERY' : 'CAMERA',
    );
  }
}
