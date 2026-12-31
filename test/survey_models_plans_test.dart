import 'dart:math' as math;
import 'package:flutter_test/flutter_test.dart';
import 'package:rilievo_disto/models/survey_models.dart';
import 'package:rilievo_disto/services/external_triangulation.dart';
import 'package:rilievo_disto/services/internal_geometry.dart';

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

  group('Rilievo Interno: diagonali, spessore variabile e parziali', () {
    test('formatDiagonalLabel usa punti A-B-C-D lineari', () {
      expect(vertexPointLabel(0), 'A');
      expect(vertexPointLabel(1), 'B');
      expect(vertexPointLabel(2), 'C');
      expect(vertexPointLabel(3), 'D');
      expect(formatDiagonalLabel(0, 2, 4, 'D1'), 'Diagonale 1: da A a C');
      expect(formatDiagonalLabel(1, 3, 4, 'D2'), 'Diagonale 2: da B a D');
      expect(formatDiagonalLabel(0, 2, 4), 'da A a C');
    });

    test('InternalWall supporta spessore variabile da inizio a fine con JSON round-trip', () {
      const wall = InternalWall(
        id: 'w1',
        code: 'L1',
        label: 'Parete L1',
        totalLengthM: '4.500',
        thicknessM: '0.30',
        endThicknessM: '0.52',
      );
      expect(wall.hasVariableThickness, isTrue);
      expect(wall.effectiveEndThicknessM, '0.52');
      expect(wall.thicknessSummaryLabel, '0.30→0.52');

      final restored = InternalWall.fromJson(wall.toJson());
      expect(restored.hasVariableThickness, isTrue);
      expect(restored.thicknessM, '0.30');
      expect(restored.endThicknessM, '0.52');

      final constant = restored.copyWith(clearEndThicknessM: true);
      expect(constant.hasVariableThickness, isFalse);
      expect(constant.effectiveEndThicknessM, '0.30');
      expect(constant.thicknessSummaryLabel, '0.30');
    });

    test('computeOutwardEdgeFrames calcola parete rastremata con spessore variabile', () {
      const pts = [
        Point2D(0, 0),
        Point2D(4, 0),
        Point2D(4, 3),
        Point2D(0, 3),
      ];
      final frames = computeOutwardEdgeFrames(
        pts,
        [0.30, 0.30, 0.30, 0.30],
        wallEndThicknessesM: [0.60, 0.30, 0.30, 0.30],
      );
      expect(frames.length, 4);
      final l1 = frames.first;
      expect(l1.isVariableThickness, isTrue);
      expect(l1.thicknessAtM(0.0), closeTo(0.30, 1e-6));
      expect(l1.thicknessAtM(2.0), closeTo(0.45, 1e-6));
      expect(l1.thicknessAtM(4.0), closeTo(0.60, 1e-6));
      expect(l1.outerPointAtM(0.0).y, closeTo(-0.30, 1e-6));
      expect(l1.outerPointAtM(4.0).y, closeTo(-0.60, 1e-6));
    });

    test('syncWallSegmentsFromOpenings aggiorna Verifica misure parziali in automatico', () {
      const wall = InternalWall(
        id: 'w_sync',
        code: 'L1',
        label: 'Parete L1',
        totalLengthM: '4.500',
        segments: [
          WallSegment(
            id: 'seg_orig',
            kind: WallSegmentKind.muro,
            label: 'M1',
            lengthM: '4.500',
            notes: 'Nota esistente',
          ),
        ],
        openings: [
          WallOpening(
            id: 'op1',
            kind: OpeningKind.porta,
            label: 'P1',
            offsetM: 1.200,
            widthM: '0.900',
            heightM: '2.100',
            sillHeightM: '0.00',
          ),
        ],
      );

      final syncedSegments = syncWallSegmentsFromOpenings(wall);
      expect(syncedSegments.length, 3);
      expect(syncedSegments[0].kind, WallSegmentKind.muro);
      expect(syncedSegments[0].label.startsWith('M1'), isTrue);
      expect(syncedSegments[0].lengthM, '1.200');
      expect(syncedSegments[1].kind, WallSegmentKind.apertura);
      expect(syncedSegments[1].label, 'P1');
      expect(syncedSegments[1].lengthM, '0.900');
      expect(syncedSegments[1].openingType, OpeningType.porta);
      expect(syncedSegments[2].kind, WallSegmentKind.muro);
      expect(syncedSegments[2].label.startsWith('M2'), isTrue);
      expect(syncedSegments[2].lengthM, '2.400');

      final updatedWall = wall.copyWith(segments: syncedSegments);
      final ev = evaluateWallChain(updatedWall);
      expect(ev.status, WallClosureStatus.ok);
      expect(ev.deltaMm, 0);

      final clearedSegments = syncWallSegmentsFromOpenings(
        updatedWall.copyWith(openings: const []),
      );
      expect(clearedSegments.length, 1);
      expect(clearedSegments.first.kind, WallSegmentKind.muro);
      expect(clearedSegments.first.lengthM, '4.500');
    });

    test('WallOpening salva e ripristina foto particolare, quote visibili e SPALLA LUCI', () {
      var profile = const OpeningJambProfile(unit: 'cm');
      profile = addJambVertex(profile, true, const OpeningGridPoint(-3, -3));
      profile = addJambVertex(profile, true, const OpeningGridPoint(-3, 0));
      profile = addJambVertex(profile, true, const OpeningGridPoint(-4, 2));
      profile = addJambVertex(profile, false, const OpeningGridPoint(3, -3));
      profile = addJambVertex(profile, false, const OpeningGridPoint(3, 2));
      profile = setJambSegmentMeasure(profile, true, 0, '14.5');
      profile = setJambSegmentMeasure(profile, true, 1, '18.0');
      profile = setJambSegmentMeasure(profile, false, 0, '30.2');
      profile = upsertJambCrossSpan(
        profile,
        const OpeningCrossSpan(
          id: 'cs1',
          leftVertexIndex: 0,
          rightVertexIndex: 0,
          label: 'L_int',
          measure: '90.4',
          unit: 'cm',
        ),
      );
      profile = upsertJambCrossSpan(
        profile,
        const OpeningCrossSpan(
          id: 'cs2',
          leftVertexIndex: 2,
          rightVertexIndex: 1,
          label: 'L_est',
          measure: '98.6',
          unit: 'cm',
        ),
      );

      final opening = const WallOpening(
        id: 'op_det',
        kind: OpeningKind.finestra,
        label: 'F1',
        offsetM: 1.0,
        widthM: '1.200',
        heightM: '1.400',
        sillHeightM: '1.000',
        detailPhotoPath: '/tmp/finestra_intera.jpg',
        detailNotes: 'Trombatura lato SX',
        photoQuotes: [
          OpeningPhotoQuote(
            id: 'q1',
            startXPct: 15.0,
            startYPct: 40.0,
            endXPct: 85.0,
            endYPct: 40.0,
            measureLabel: '120.0 cm',
            note: 'Luce netta',
            colorValue: 0xFFFACC15,
          ),
        ],
      ).copyWith(jambProfile: profile);

      final restored = WallOpening.fromJson(opening.toJson());
      expect(restored.hasDetailPhoto, isTrue);
      expect(restored.detailPhotoPath, '/tmp/finestra_intera.jpg');
      expect(restored.detailNotes, 'Trombatura lato SX');
      expect(restored.photoQuotes.length, 1);
      expect(restored.photoQuotes.first.colorValue, 0xFFFACC15);
      expect(restored.hasJambProfile, isTrue);
      expect(restored.jambProfile!.leftVertices.length, 3);
      expect(restored.jambProfile!.rightVertices.length, 2);
      expect(restored.jambProfile!.leftSegmentMeasures['0'], '14.5');
      expect(restored.jambProfile!.crossSpans.length, 2);
      expect(restored.jambProfile!.crossSpans[1].label, 'L_est');

      // Moving/removing vertex remaps cross-spans & segment measures safely
      final moved = moveJambVertex(
        restored.jambProfile!,
        true,
        1,
        const OpeningGridPoint(-2, 0),
      );
      expect(moved.leftVertices[1].x, -2);
      final removedMid = removeJambVertexAt(moved, true, 1);
      expect(removedMid.leftVertices.length, 2);
      expect(removedMid.crossSpans.length, 2);
      expect(removedMid.crossSpans[1].leftVertexIndex, 1);
      final undone = undoLastJambVertex(removedMid, true);
      expect(undone.leftVertices.length, 1);
      expect(undone.crossSpans.length, 1);

      // Detail photo propagates automatically into synced wall segments
      final wall = InternalWall(
        id: 'w_det',
        code: 'L2',
        label: 'Parete L2',
        totalLengthM: '3.200',
        openings: [restored],
      );
      final segs = syncWallSegmentsFromOpenings(wall);
      final opSeg = segs.firstWhere((s) => s.kind == WallSegmentKind.apertura);
      expect(opSeg.openingPhotoPath, '/tmp/finestra_intera.jpg');
      expect(opSeg.notes, 'Trombatura lato SX');
    });
  });

  group('Triangolazioni esterne (stazioni, verifica >=2 misure e trilaterazione)', () {
    SurveyPoint mkPt(int id, String from, String to, double distM) {
      return SurveyPoint(
        id: id,
        projectId: 'p_tri',
        timestampMillis: 1000 + id,
        distoModel: DistoModel.d5,
        measure: distM.toStringAsFixed(3),
        fromPoint: from,
        toPoint: to,
      );
    }

    test('rileva stazioni A..D, verifica >= 2 misure per 100/200/300 e ricava distanze 100-200 e 200-300 + DXF', () {
      // Coordinate reali usate per generare le distanze esatte:
      // A=(0,6), B=(0,2), C=(6,0), D=(14,1), 100=(3,8), 200=(3,4), 300=(11,4)
      double d(double x1, double y1, double x2, double y2) =>
          math.sqrt((x2 - x1) * (x2 - x1) + (y2 - y1) * (y2 - y1));

      final points = [
        mkPt(1, 'A', '100', d(0, 6, 3, 8)),
        mkPt(2, 'A', '200', d(0, 6, 3, 4)),
        mkPt(3, 'B', '100', d(0, 2, 3, 8)),
        mkPt(4, 'B', '200', d(0, 2, 3, 4)),
        mkPt(5, 'C', '200', d(6, 0, 3, 4)),
        mkPt(6, 'C', '300', d(6, 0, 11, 4)),
        mkPt(7, 'D', '200', d(14, 1, 3, 4)),
        mkPt(8, 'D', '300', d(14, 1, 11, 4)),
        mkPt(9, 'A', 'B', d(0, 6, 0, 2)),
        mkPt(10, 'A', 'C', d(0, 6, 6, 0)),
        mkPt(11, 'B', 'C', d(0, 2, 6, 0)),
        mkPt(12, 'B', 'D', d(0, 2, 14, 1)),
        mkPt(13, 'C', 'D', d(6, 0, 14, 1)),
      ];

      final inferred = autoInferExternalTriangulationConfig(points);
      expect(inferred.capisaldi.map((c) => c.label).toList(), ['A', 'B', 'C', 'D']);

      final allMeasured = extractAllMeasuredDistances(inferred, points);
      expect(allMeasured.length, 13);

      final res = solveExternalTriangulation(inferred, points);
      expect(res.okPointsCount, 3);
      expect(res.missingPointsCount, 0);
      expect(res.impossiblePointsCount, 0);

      // Verifica almeno 2 misure su 100, 200, 300
      final p100 = res.points.firstWhere((p) => p.label == '100');
      final p200 = res.points.firstWhere((p) => p.label == '200');
      final p300 = res.points.firstWhere((p) => p.label == '300');
      expect(p100.links.length, 2);
      expect(p200.links.length, 4);
      expect(p300.links.length, 2);

      // Verifica distanze ricavate 100-200 = 4.000 m e 200-300 = 8.000 m
      final d100_200 = res.derivedDistances.firstWhere(
        (dd) => dd.fromLabel == '100' && dd.toLabel == '200',
      );
      final d200_300 = res.derivedDistances.firstWhere(
        (dd) => dd.fromLabel == '200' && dd.toLabel == '300',
      );
      expect(d100_200.distanceM, closeTo(4.0, 0.02));
      expect(d200_300.distanceM, closeTo(8.0, 0.02));

      // Verifica DXF include il layer CONTORNO_PUNTI e le etichette 100-200 / 200-300
      final dxf = buildExternalTriangulationDxfString(res, 'Rilievo Esterno Test');
      expect(dxf, contains('CONTORNO_PUNTI'));
      expect(dxf, contains('100-200:'));
      expect(dxf, contains('200-300:'));
    });

    test('segnala subito punto con meno di 2 misure e supporta toggle stazioni e base 100-200', () {
      final incomplete = [
        mkPt(1, 'A', '100', 5.0),
        mkPt(2, 'B', '100', 5.0),
        mkPt(3, 'A', '200', 4.0), // manca seconda misura per 200!
        mkPt(4, 'A', 'B', 6.0),
      ];
      final cfg = autoInferExternalTriangulationConfig(incomplete);
      final resInc = solveExternalTriangulation(cfg, incomplete);
      expect(resInc.missingPointsCount, 1);
      final p200 = resInc.points.firstWhere((p) => p.label == '200');
      expect(p200.status, TriangulatedPointStatus.needsSecondCaposaldo);

      // Solver unificato: se manca A-B ma c'è 100-200 insieme a A/B -> 100,200 risolve comunque B!
      final withTargetTie = [
        mkPt(1, 'A', '100', 3.0),
        mkPt(2, 'A', '200', 5.0),
        mkPt(3, '100', '200', 4.0),
        mkPt(4, 'B', '100', 5.0),
        mkPt(5, 'B', '200', 3.0),
      ];
      final cfgTie = applySelectedStationsConfig(
        ExternalTriangulationConfig.defaults(count: 2),
        const ['A', 'B'],
        withTargetTie,
      );
      final resTie = solveExternalTriangulation(cfgTie, withTargetTie);
      expect(resTie.okPointsCount, 2);
      expect(resTie.capisaldi.every((c) => c.isSolved), isTrue);

      // Toggle stazione aggiunge e rimuove (minimo 2 stazioni)
      final toggledAdd = toggleStationInConfig(cfgTie, '100', withTargetTie);
      expect(toggledAdd, isNotNull);
      expect(toggledAdd!.capisaldiCount, 3);
      final cannotDropBelowTwo = toggleStationInConfig(cfgTie, 'A', withTargetTie);
      expect(cannotDropBelowTwo, isNull);
    });
  });

  group('Scale interne (diritta, ad L, rovesciata, rotazione e JSON)', () {
    test('serializzazione RoomStair e retrocompatibilita InternalRoom.fromJson', () {
      const st = RoomStair(
        id: 'st_1',
        label: 'S1',
        shape: StairShape.lShape,
        xM: 2.5,
        yM: 1.8,
        rotationDeg: 90.0,
        mirrored: true,
        treadDepthM: '0.28',
        treadCount: 12,
        firstFlightTreads: 5,
        widthM: '0.95',
      );
      final restored = RoomStair.fromJson(st.toJson());
      expect(restored.id, 'st_1');
      expect(restored.shape, StairShape.lShape);
      expect(restored.rotationDeg, 90.0);
      expect(restored.mirrored, isTrue);
      expect(restored.treadDepthM, '0.28');
      expect(restored.treadCount, 12);
      expect(restored.firstFlightTreads, 5);
      expect(restored.widthM, '0.95');

      final legacyRoom = InternalRoom.fromJson({
        'id': 'r_legacy',
        'floorId': 'floor_0',
        'name': 'Salotto',
        'walls': [],
        'diagonals': [],
        'sketchVertices': [],
        'updatedAtMillis': 1000,
      });
      expect(legacyRoom.stairs, isEmpty);
    });

    test('geometria scala diritta e ad L (rovesciata e hit-test)', () {
      const straight = RoomStair(
        id: 'st_d',
        shape: StairShape.straight,
        xM: 2.0,
        yM: 2.0,
        treadDepthM: '0.30',
        treadCount: 10,
        widthM: '1.00',
      );
      final gStraight = computeRoomStairGeometry(straight);
      expect(gStraight.outerPolygon.length, 4);
      expect(gStraight.treadLines.length, 9);
      expect(gStraight.bboxWidthM, closeTo(1.0, 1e-6));
      expect(gStraight.bboxHeightM, closeTo(3.0, 1e-6));
      expect(hitTestRoomStair(const Point2D(2.0, 2.0), straight), isTrue);
      expect(hitTestRoomStair(const Point2D(4.0, 2.0), straight), isFalse);

      const lNormal = RoomStair(
        id: 'st_l',
        shape: StairShape.lShape,
        xM: 0.0,
        yM: 0.0,
        treadDepthM: '0.25',
        treadCount: 8,
        firstFlightTreads: 4,
        widthM: '1.00',
      );
      final gL = computeRoomStairGeometry(lNormal);
      expect(gL.outerPolygon.length, 6);
      expect(gL.landingPolygon, isNotNull);
      expect(gL.treadLines.length, 8);
      expect(gL.bboxWidthM, closeTo(2.0, 1e-6));
      expect(gL.bboxHeightM, closeTo(2.0, 1e-6));
      // Concave bottom-right corner (+0.7, +0.7) is outside normal L
      expect(hitTestRoomStair(const Point2D(0.7, 0.7), lNormal), isFalse);
      // Top-left landing (-0.5, -0.5) is inside normal L
      expect(hitTestRoomStair(const Point2D(-0.5, -0.5), lNormal), isTrue);

      // Mirrored L flips horizontal corner: (-0.7, +0.7) outside, (+0.5, -0.5) inside
      final lMirror = lNormal.copyWith(mirrored: true);
      expect(hitTestRoomStair(const Point2D(-0.7, 0.7), lMirror), isFalse);
      expect(hitTestRoomStair(const Point2D(0.5, -0.5), lMirror), isTrue);

      // Custom turn angle for L stair (e.g. 102 deg skewed wall)
      final lSkew = lNormal.copyWith(turnAngleDeg: 102.0);
      final restoredSkew = RoomStair.fromJson(lSkew.toJson());
      expect(restoredSkew.turnAngleDeg, closeTo(102.0, 1e-6));
      final gSkew = computeRoomStairGeometry(restoredSkew);
      expect(gSkew.outerPolygon.length, 6);
      expect(gSkew.treadLines.length, 8);
    });

    test('SPALLA LUCI inserisce a monte/valle, divide segmenti e inverte verso preservando quote', () {
      var prof = const OpeningJambProfile(unit: 'cm');
      prof = addJambVertex(prof, true, const OpeningGridPoint(0, 0));
      prof = addJambVertex(prof, true, const OpeningGridPoint(0, 2));
      prof = setJambSegmentMeasure(prof, true, 0, '20.0');
      prof = addJambVertex(prof, false, const OpeningGridPoint(4, 0));
      prof = upsertJambCrossSpan(
        prof,
        const OpeningCrossSpan(
          id: 'c1',
          leftVertexIndex: 1,
          rightVertexIndex: 0,
          label: 'L_int',
          measure: '95.0',
          unit: 'cm',
        ),
      );

      // Prepend a monte (before P1) shifts segment measure 0->1 and crossSpan index 1->2
      prof = addJambVertex(prof, true, const OpeningGridPoint(-2, 0), atStart: true);
      expect(prof.leftVertices.length, 3);
      expect(prof.leftVertices.first.x, -2);
      expect(prof.leftSegmentMeasures['1'], '20.0');
      expect(prof.crossSpans.first.leftVertexIndex, 2);

      // Split segment 0 inserts middle point and shifts subsequent indices
      prof = insertJambVertexAt(prof, true, 1, const OpeningGridPoint(-1, 0));
      expect(prof.leftVertices.length, 4);
      expect(prof.leftSegmentMeasures['2'], '20.0');
      expect(prof.crossSpans.first.leftVertexIndex, 3);

      // Reverse flips vertex order and preserves segment/span mapping
      prof = reverseJambVertices(prof, true);
      expect(prof.leftVertices.first.y, 2);
      expect(prof.leftSegmentMeasures['0'], '20.0');
      expect(prof.crossSpans.first.leftVertexIndex, 0);
    });
  });
}


