import 'package:flutter_test/flutter_test.dart';
import 'package:rilievo_disto/models/survey_models.dart';

void main() {
  SurveyProject baseProject() => const SurveyProject(
        id: 'p_test',
        projectTitle: 'Cantiere Test',
        surveyDateTime: '2026-12-20T10:00',
        startCoordinates: '',
        distoModel: DistoModel.d5,
        surveyMode: SurveyMode.puntuale,
        createdAtMillis: 1000,
        updatedAtMillis: 1000,
      );

  group('Multi-planimetria SurveyProject', () {
    test('loads legacy JSON with only plan1ImgPath and plan2ImgPath', () {
      final legacy = {
        'id': 'legacy_1',
        'projectTitle': 'Vecchio Rilievo',
        'surveyDateTime': '2026-01-01T08:00',
        'startCoordinates': '',
        'distoModel': 'CLASSIC',
        'surveyMode': 'PUNTUALE',
        'plan1ImgPath': '/tmp/p1.png',
        'plan2ImgPath': '/tmp/p2.png',
        'createdAtMillis': 100,
        'updatedAtMillis': 200,
      };
      final proj = SurveyProject.fromJson(legacy);
      expect(proj.activePlans.length, 2);
      expect(proj.activePlans[0].index, 1);
      expect(proj.activePlans[0].displayName, 'PLAN 1');
      expect(proj.activePlans[1].index, 2);
      expect(proj.activePlans[1].displayName, 'PLAN 2');
      expect(proj.nextPlanIndex, 3);
    });

    test('supports unlimited extra plans and round-trips through JSON', () {
      var proj = baseProject()
          .withPlanPath(1, '/tmp/p1.png')
          .withPlanPath(2, '/tmp/p2.png')
          .withPlanPath(3, '/tmp/p3.png')
          .withPlanPath(4, '/tmp/p4.png')
          .withPlanLabel(3, 'Facciata Nord')
          .withPlanLabel(1, 'Piano Terra');

      expect(proj.activePlans.length, 4);
      expect(proj.nextPlanIndex, 5);
      expect(proj.getPlanLabel(1), 'Piano Terra');
      expect(proj.getPlanLabel(3), 'Facciata Nord');
      expect(proj.getPlanLabel(4), 'PLAN 4');
      expect(proj.getPlanImgPath(4), '/tmp/p4.png');

      final restored = SurveyProject.fromJson(proj.toJson());
      expect(restored.activePlans.length, 4);
      expect(restored.getPlanLabel(1), 'Piano Terra');
      expect(restored.getPlanLabel(3), 'Facciata Nord');
      expect(restored.getPlanImgPath(4), '/tmp/p4.png');
    });

    test('removing a middle plan keeps higher plan indices stable', () {
      final proj = baseProject()
          .withPlanPath(1, '/tmp/p1.png')
          .withPlanPath(2, '/tmp/p2.png')
          .withPlanPath(3, '/tmp/p3.png')
          .withPlanLabel(2, 'Da eliminare')
          .withPlanLabel(3, 'Copertura')
          .withPlanRemoved(2);

      expect(proj.activePlans.map((p) => p.index).toList(), [1, 3]);
      expect(proj.getPlanImgPath(2), isNull);
      expect(proj.getPlanLabel(2), 'PLAN 2');
      expect(proj.getPlanImgPath(3), '/tmp/p3.png');
      expect(proj.getPlanLabel(3), 'Copertura');
      expect(proj.nextPlanIndex, 2);
    });

    test('SurveyPoint preserves planIndex >= 3 through JSON serialization', () {
      final pt = SurveyPoint(
        id: 42,
        projectId: 'p_test',
        timestampMillis: 123456,
        distoModel: DistoModel.d5,
        measure: '12.4568',
        fromPoint: 'S1',
        toPoint: 'A1',
        notes: 'Quota su plan 4',
        planIndex: 4,
      );

      final restored = SurveyPoint.fromJson(pt.toJson());
      expect(restored.planIndex, 4);
      expect(restored.distoModel, DistoModel.d5);
      expect(restored.measure, '12.4568');

      final clampedMin = SurveyPoint.fromJson({...pt.toJson(), 'planIndex': 0});
      expect(clampedMin.planIndex, 1);
    });
  });
}
