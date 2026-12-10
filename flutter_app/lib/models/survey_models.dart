import 'dart:convert';

enum DistoModel {
  classic,
  d5;

  String get label => this == DistoModel.d5 ? 'DISTO D5' : 'DISTO Classic';
  String get shortLabel => this == DistoModel.d5 ? 'D5' : 'Classic';
}

enum PhotoSource { camera, gallery }

enum ProjectStatus { active, closed }

enum SurveyMode { puntuale, internoPlanimetrico }

enum WallSegmentKind { muro, apertura }

enum OpeningKind { porta, finestra }

enum OpeningHingeSide { left, right }

enum OpeningSwingSide { inward, outward }

class WallOpening {
  final String id;
  final OpeningKind kind;
  final String label;
  final double offsetM;
  final String widthM;
  final String heightM;
  final String sillHeightM;
  final OpeningHingeSide hingeSide;
  final OpeningSwingSide swingSide;

  const WallOpening({
    required this.id,
    required this.kind,
    required this.label,
    required this.offsetM,
    required this.widthM,
    required this.heightM,
    required this.sillHeightM,
    this.hingeSide = OpeningHingeSide.left,
    this.swingSide = OpeningSwingSide.inward,
  });

  WallOpening copyWith({
    String? id,
    OpeningKind? kind,
    String? label,
    double? offsetM,
    String? widthM,
    String? heightM,
    String? sillHeightM,
    OpeningHingeSide? hingeSide,
    OpeningSwingSide? swingSide,
  }) {
    return WallOpening(
      id: id ?? this.id,
      kind: kind ?? this.kind,
      label: label ?? this.label,
      offsetM: offsetM ?? this.offsetM,
      widthM: widthM ?? this.widthM,
      heightM: heightM ?? this.heightM,
      sillHeightM: sillHeightM ?? this.sillHeightM,
      hingeSide: hingeSide ?? this.hingeSide,
      swingSide: swingSide ?? this.swingSide,
    );
  }

  Map<String, dynamic> toJson() => {
        'id': id,
        'kind': kind == OpeningKind.porta ? 'PORTA' : 'FINESTRA',
        'label': label,
        'offsetM': offsetM,
        'widthM': widthM,
        'heightM': heightM,
        'sillHeightM': sillHeightM,
        'hingeSide': hingeSide == OpeningHingeSide.right ? 'RIGHT' : 'LEFT',
        'swingSide': swingSide == OpeningSwingSide.outward ? 'OUTWARD' : 'INWARD',
      };

  factory WallOpening.fromJson(Map<String, dynamic> json) {
    return WallOpening(
      id: json['id'] as String? ?? 'op_${DateTime.now().millisecondsSinceEpoch}',
      kind: (json['kind'] as String?) == 'PORTA'
          ? OpeningKind.porta
          : OpeningKind.finestra,
      label: json['label'] as String? ?? 'F1',
      offsetM: (json['offsetM'] as num?)?.toDouble() ?? 0.5,
      widthM: json['widthM'] as String? ?? '1.20',
      heightM: json['heightM'] as String? ?? '1.40',
      sillHeightM: json['sillHeightM'] as String? ?? '1.00',
      hingeSide: (json['hingeSide'] as String?) == 'RIGHT'
          ? OpeningHingeSide.right
          : OpeningHingeSide.left,
      swingSide: (json['swingSide'] as String?) == 'OUTWARD'
          ? OpeningSwingSide.outward
          : OpeningSwingSide.inward,
    );
  }
}

class WallSegment {
  final String id;
  final WallSegmentKind kind;
  final String label;
  final String lengthM;
  final String notes;

  const WallSegment({
    required this.id,
    required this.kind,
    required this.label,
    required this.lengthM,
    this.notes = '',
  });

  WallSegment copyWith({
    String? id,
    WallSegmentKind? kind,
    String? label,
    String? lengthM,
    String? notes,
  }) {
    return WallSegment(
      id: id ?? this.id,
      kind: kind ?? this.kind,
      label: label ?? this.label,
      lengthM: lengthM ?? this.lengthM,
      notes: notes ?? this.notes,
    );
  }

  Map<String, dynamic> toJson() => {
        'id': id,
        'kind': kind == WallSegmentKind.apertura ? 'APERTURA' : 'MURO',
        'label': label,
        'lengthM': lengthM,
        'notes': notes,
      };

  factory WallSegment.fromJson(Map<String, dynamic> json) {
    return WallSegment(
      id: json['id'] as String? ?? 'seg_${DateTime.now().millisecondsSinceEpoch}',
      kind: (json['kind'] as String?) == 'APERTURA'
          ? WallSegmentKind.apertura
          : WallSegmentKind.muro,
      label: json['label'] as String? ?? 'M1',
      lengthM: json['lengthM'] as String? ?? '',
      notes: json['notes'] as String? ?? '',
    );
  }
}

class InternalWall {
  final String id;
  final String code;
  final String label;
  final String totalLengthM;
  final int toleranceMm;
  final String thicknessM;
  final List<WallOpening> openings;
  final List<WallSegment> segments;
  final String notes;

  const InternalWall({
    required this.id,
    required this.code,
    required this.label,
    required this.totalLengthM,
    this.toleranceMm = 10,
    this.thicknessM = '0.30',
    this.openings = const [],
    this.segments = const [],
    this.notes = '',
  });

  InternalWall copyWith({
    String? id,
    String? code,
    String? label,
    String? totalLengthM,
    int? toleranceMm,
    String? thicknessM,
    List<WallOpening>? openings,
    List<WallSegment>? segments,
    String? notes,
  }) {
    return InternalWall(
      id: id ?? this.id,
      code: code ?? this.code,
      label: label ?? this.label,
      totalLengthM: totalLengthM ?? this.totalLengthM,
      toleranceMm: toleranceMm ?? this.toleranceMm,
      thicknessM: thicknessM ?? this.thicknessM,
      openings: openings ?? this.openings,
      segments: segments ?? this.segments,
      notes: notes ?? this.notes,
    );
  }

  Map<String, dynamic> toJson() => {
        'id': id,
        'code': code,
        'label': label,
        'totalLengthM': totalLengthM,
        'toleranceMm': toleranceMm,
        'thicknessM': thicknessM,
        'openings': openings.map((o) => o.toJson()).toList(),
        'segments': segments.map((s) => s.toJson()).toList(),
        'notes': notes,
      };

  factory InternalWall.fromJson(Map<String, dynamic> json) {
    return InternalWall(
      id: json['id'] as String? ?? 'wall_${DateTime.now().millisecondsSinceEpoch}',
      code: json['code'] as String? ?? 'L1',
      label: json['label'] as String? ?? 'Parete L1',
      totalLengthM: json['totalLengthM'] as String? ?? '',
      toleranceMm: (json['toleranceMm'] as num?)?.toInt() ?? 10,
      thicknessM: json['thicknessM'] as String? ?? '0.30',
      openings: (json['openings'] as List<dynamic>? ?? [])
          .map((e) => WallOpening.fromJson(Map<String, dynamic>.from(e as Map)))
          .toList(),
      segments: (json['segments'] as List<dynamic>? ?? [])
          .map((e) => WallSegment.fromJson(Map<String, dynamic>.from(e as Map)))
          .toList(),
      notes: json['notes'] as String? ?? '',
    );
  }
}

class RoomDiagonal {
  final String id;
  final String code;
  final int fromVertexIndex;
  final int toVertexIndex;
  final String lengthM;
  final String notes;

  const RoomDiagonal({
    required this.id,
    required this.code,
    required this.fromVertexIndex,
    required this.toVertexIndex,
    required this.lengthM,
    this.notes = '',
  });

  RoomDiagonal copyWith({
    String? id,
    String? code,
    int? fromVertexIndex,
    int? toVertexIndex,
    String? lengthM,
    String? notes,
  }) {
    return RoomDiagonal(
      id: id ?? this.id,
      code: code ?? this.code,
      fromVertexIndex: fromVertexIndex ?? this.fromVertexIndex,
      toVertexIndex: toVertexIndex ?? this.toVertexIndex,
      lengthM: lengthM ?? this.lengthM,
      notes: notes ?? this.notes,
    );
  }

  Map<String, dynamic> toJson() => {
        'id': id,
        'code': code,
        'fromVertexIndex': fromVertexIndex,
        'toVertexIndex': toVertexIndex,
        'lengthM': lengthM,
        'notes': notes,
      };

  factory RoomDiagonal.fromJson(Map<String, dynamic> json) {
    return RoomDiagonal(
      id: json['id'] as String? ?? 'diag_${DateTime.now().millisecondsSinceEpoch}',
      code: json['code'] as String? ?? 'D1',
      fromVertexIndex: (json['fromVertexIndex'] as num?)?.toInt() ?? 0,
      toVertexIndex: (json['toVertexIndex'] as num?)?.toInt() ?? 2,
      lengthM: json['lengthM'] as String? ?? '',
      notes: json['notes'] as String? ?? '',
    );
  }
}

class RoomSketchVertex {
  final String id;
  final String label;
  final double xPct;
  final double yPct;

  const RoomSketchVertex({
    required this.id,
    required this.label,
    required this.xPct,
    required this.yPct,
  });

  RoomSketchVertex copyWith({
    String? id,
    String? label,
    double? xPct,
    double? yPct,
  }) {
    return RoomSketchVertex(
      id: id ?? this.id,
      label: label ?? this.label,
      xPct: xPct ?? this.xPct,
      yPct: yPct ?? this.yPct,
    );
  }

  Map<String, dynamic> toJson() => {
        'id': id,
        'label': label,
        'xPct': xPct,
        'yPct': yPct,
      };

  factory RoomSketchVertex.fromJson(Map<String, dynamic> json) {
    return RoomSketchVertex(
      id: json['id'] as String? ?? 'vx_${DateTime.now().millisecondsSinceEpoch}',
      label: json['label'] as String? ?? 'A',
      xPct: (json['xPct'] as num?)?.toDouble() ?? 50.0,
      yPct: (json['yPct'] as num?)?.toDouble() ?? 50.0,
    );
  }
}

class RoomPlanPlacement {
  final double xM;
  final double yM;
  final double rotationDeg;
  final bool isPlaced;

  const RoomPlanPlacement({
    required this.xM,
    required this.yM,
    required this.rotationDeg,
    required this.isPlaced,
  });

  RoomPlanPlacement copyWith({
    double? xM,
    double? yM,
    double? rotationDeg,
    bool? isPlaced,
  }) {
    return RoomPlanPlacement(
      xM: xM ?? this.xM,
      yM: yM ?? this.yM,
      rotationDeg: rotationDeg ?? this.rotationDeg,
      isPlaced: isPlaced ?? this.isPlaced,
    );
  }

  Map<String, dynamic> toJson() => {
        'xM': xM,
        'yM': yM,
        'rotationDeg': rotationDeg,
        'isPlaced': isPlaced,
      };

  factory RoomPlanPlacement.fromJson(Map<String, dynamic> json) {
    return RoomPlanPlacement(
      xM: (json['xM'] as num?)?.toDouble() ?? 0.0,
      yM: (json['yM'] as num?)?.toDouble() ?? 0.0,
      rotationDeg: (json['rotationDeg'] as num?)?.toDouble() ?? 0.0,
      isPlaced: json['isPlaced'] as bool? ?? false,
    );
  }
}

class InternalRoom {
  final String id;
  final String floorId;
  final String name;
  final String ceilingHeightM;
  final int toleranceMm;
  final List<InternalWall> walls;
  final List<RoomDiagonal> diagonals;
  final List<RoomSketchVertex> sketchVertices;
  final String sketchMode; // 'DRAW' | 'PHOTO'
  final String? sketchPhotoPath;
  final double photoZoom;
  final double photoPanX;
  final double photoPanY;
  final String lastWindowWidthM;
  final String lastWindowHeightM;
  final String lastWindowSillHeightM;
  final String lastDoorWidthM;
  final String lastDoorHeightM;
  final bool isStairwell;
  final RoomPlanPlacement? planPlacement;
  final int updatedAtMillis;

  const InternalRoom({
    required this.id,
    required this.floorId,
    required this.name,
    this.ceilingHeightM = '',
    this.toleranceMm = 10,
    required this.walls,
    required this.diagonals,
    required this.sketchVertices,
    this.sketchMode = 'DRAW',
    this.sketchPhotoPath,
    this.photoZoom = 1.0,
    this.photoPanX = 0.0,
    this.photoPanY = 0.0,
    this.lastWindowWidthM = '1.20',
    this.lastWindowHeightM = '1.40',
    this.lastWindowSillHeightM = '1.00',
    this.lastDoorWidthM = '0.80',
    this.lastDoorHeightM = '2.10',
    this.isStairwell = false,
    this.planPlacement,
    required this.updatedAtMillis,
  });

  InternalRoom copyWith({
    String? id,
    String? floorId,
    String? name,
    String? ceilingHeightM,
    int? toleranceMm,
    List<InternalWall>? walls,
    List<RoomDiagonal>? diagonals,
    List<RoomSketchVertex>? sketchVertices,
    String? sketchMode,
    String? sketchPhotoPath,
    bool clearSketchPhotoPath = false,
    double? photoZoom,
    double? photoPanX,
    double? photoPanY,
    String? lastWindowWidthM,
    String? lastWindowHeightM,
    String? lastWindowSillHeightM,
    String? lastDoorWidthM,
    String? lastDoorHeightM,
    bool? isStairwell,
    RoomPlanPlacement? planPlacement,
    int? updatedAtMillis,
  }) {
    return InternalRoom(
      id: id ?? this.id,
      floorId: floorId ?? this.floorId,
      name: name ?? this.name,
      ceilingHeightM: ceilingHeightM ?? this.ceilingHeightM,
      toleranceMm: toleranceMm ?? this.toleranceMm,
      walls: walls ?? this.walls,
      diagonals: diagonals ?? this.diagonals,
      sketchVertices: sketchVertices ?? this.sketchVertices,
      sketchMode: sketchMode ?? this.sketchMode,
      sketchPhotoPath:
          clearSketchPhotoPath ? null : (sketchPhotoPath ?? this.sketchPhotoPath),
      photoZoom: photoZoom ?? this.photoZoom,
      photoPanX: photoPanX ?? this.photoPanX,
      photoPanY: photoPanY ?? this.photoPanY,
      lastWindowWidthM: lastWindowWidthM ?? this.lastWindowWidthM,
      lastWindowHeightM: lastWindowHeightM ?? this.lastWindowHeightM,
      lastWindowSillHeightM:
          lastWindowSillHeightM ?? this.lastWindowSillHeightM,
      lastDoorWidthM: lastDoorWidthM ?? this.lastDoorWidthM,
      lastDoorHeightM: lastDoorHeightM ?? this.lastDoorHeightM,
      isStairwell: isStairwell ?? this.isStairwell,
      planPlacement: planPlacement ?? this.planPlacement,
      updatedAtMillis: updatedAtMillis ?? this.updatedAtMillis,
    );
  }

  Map<String, dynamic> toJson() => {
        'id': id,
        'floorId': floorId,
        'name': name,
        'ceilingHeightM': ceilingHeightM,
        'toleranceMm': toleranceMm,
        'walls': walls.map((w) => w.toJson()).toList(),
        'diagonals': diagonals.map((d) => d.toJson()).toList(),
        'sketchVertices': sketchVertices.map((v) => v.toJson()).toList(),
        'sketchMode': sketchMode,
        'sketchPhotoPath': sketchPhotoPath,
        'photoZoom': photoZoom,
        'photoPanX': photoPanX,
        'photoPanY': photoPanY,
        'lastWindowWidthM': lastWindowWidthM,
        'lastWindowHeightM': lastWindowHeightM,
        'lastWindowSillHeightM': lastWindowSillHeightM,
        'lastDoorWidthM': lastDoorWidthM,
        'lastDoorHeightM': lastDoorHeightM,
        'isStairwell': isStairwell,
        'planPlacement': planPlacement?.toJson(),
        'updatedAtMillis': updatedAtMillis,
      };

  factory InternalRoom.fromJson(Map<String, dynamic> json) {
    return InternalRoom(
      id: json['id'] as String? ?? 'room_${DateTime.now().millisecondsSinceEpoch}',
      floorId: json['floorId'] as String? ?? 'floor_0',
      name: json['name'] as String? ?? 'Vano 1',
      ceilingHeightM: json['ceilingHeightM'] as String? ?? '',
      toleranceMm: (json['toleranceMm'] as num?)?.toInt() ?? 10,
      walls: (json['walls'] as List<dynamic>? ?? [])
          .map((e) => InternalWall.fromJson(Map<String, dynamic>.from(e as Map)))
          .toList(),
      diagonals: (json['diagonals'] as List<dynamic>? ?? [])
          .map((e) => RoomDiagonal.fromJson(Map<String, dynamic>.from(e as Map)))
          .toList(),
      sketchVertices: (json['sketchVertices'] as List<dynamic>? ?? [])
          .map((e) =>
              RoomSketchVertex.fromJson(Map<String, dynamic>.from(e as Map)))
          .toList(),
      sketchMode: json['sketchMode'] as String? ?? 'DRAW',
      sketchPhotoPath: json['sketchPhotoPath'] as String?,
      photoZoom: (json['photoZoom'] as num?)?.toDouble() ?? 1.0,
      photoPanX: (json['photoPanX'] as num?)?.toDouble() ?? 0.0,
      photoPanY: (json['photoPanY'] as num?)?.toDouble() ?? 0.0,
      lastWindowWidthM: json['lastWindowWidthM'] as String? ?? '1.20',
      lastWindowHeightM: json['lastWindowHeightM'] as String? ?? '1.40',
      lastWindowSillHeightM: json['lastWindowSillHeightM'] as String? ?? '1.00',
      lastDoorWidthM: json['lastDoorWidthM'] as String? ?? '0.80',
      lastDoorHeightM: json['lastDoorHeightM'] as String? ?? '2.10',
      isStairwell: json['isStairwell'] as bool? ?? false,
      planPlacement: json['planPlacement'] != null
          ? RoomPlanPlacement.fromJson(
              Map<String, dynamic>.from(json['planPlacement'] as Map))
          : null,
      updatedAtMillis: (json['updatedAtMillis'] as num?)?.toInt() ??
          DateTime.now().millisecondsSinceEpoch,
    );
  }
}

class InternalFloor {
  final String id;
  final String name;
  final int orderIndex;

  const InternalFloor({
    required this.id,
    required this.name,
    required this.orderIndex,
  });

  InternalFloor copyWith({String? id, String? name, int? orderIndex}) {
    return InternalFloor(
      id: id ?? this.id,
      name: name ?? this.name,
      orderIndex: orderIndex ?? this.orderIndex,
    );
  }

  Map<String, dynamic> toJson() => {
        'id': id,
        'name': name,
        'orderIndex': orderIndex,
      };

  factory InternalFloor.fromJson(Map<String, dynamic> json) {
    return InternalFloor(
      id: json['id'] as String? ?? 'floor_0',
      name: json['name'] as String? ?? 'Piano Terra',
      orderIndex: (json['orderIndex'] as num?)?.toInt() ?? 0,
    );
  }
}

class InternalSurveyData {
  final List<InternalFloor> floors;
  final List<InternalRoom> rooms;
  final String? activeFloorId;
  final String? activeRoomId;
  final String? activeWallId;

  const InternalSurveyData({
    required this.floors,
    required this.rooms,
    this.activeFloorId,
    this.activeRoomId,
    this.activeWallId,
  });

  InternalSurveyData copyWith({
    List<InternalFloor>? floors,
    List<InternalRoom>? rooms,
    String? activeFloorId,
    String? activeRoomId,
    String? activeWallId,
  }) {
    return InternalSurveyData(
      floors: floors ?? this.floors,
      rooms: rooms ?? this.rooms,
      activeFloorId: activeFloorId ?? this.activeFloorId,
      activeRoomId: activeRoomId ?? this.activeRoomId,
      activeWallId: activeWallId ?? this.activeWallId,
    );
  }

  Map<String, dynamic> toJson() => {
        'floors': floors.map((f) => f.toJson()).toList(),
        'rooms': rooms.map((r) => r.toJson()).toList(),
        'activeFloorId': activeFloorId,
        'activeRoomId': activeRoomId,
        'activeWallId': activeWallId,
      };

  factory InternalSurveyData.fromJson(Map<String, dynamic> json) {
    return InternalSurveyData(
      floors: (json['floors'] as List<dynamic>? ?? [])
          .map((e) => InternalFloor.fromJson(Map<String, dynamic>.from(e as Map)))
          .toList(),
      rooms: (json['rooms'] as List<dynamic>? ?? [])
          .map((e) => InternalRoom.fromJson(Map<String, dynamic>.from(e as Map)))
          .toList(),
      activeFloorId: json['activeFloorId'] as String?,
      activeRoomId: json['activeRoomId'] as String?,
      activeWallId: json['activeWallId'] as String?,
    );
  }
}

class SurveyPoint {
  final int id;
  final String projectId;
  final int timestampMillis;
  final DistoModel distoModel;
  final String measure;
  final String fromPoint;
  final String toPoint;
  final String notes;
  final String? screenImgPath;

  const SurveyPoint({
    required this.id,
    required this.projectId,
    required this.timestampMillis,
    required this.distoModel,
    required this.measure,
    required this.fromPoint,
    required this.toPoint,
    this.notes = '',
    this.screenImgPath,
  });

  Map<String, dynamic> toJson() => {
        'id': id,
        'projectId': projectId,
        'timestampMillis': timestampMillis,
        'distoModel': distoModel == DistoModel.d5 ? 'D5' : 'CLASSIC',
        'measure': measure,
        'fromPoint': fromPoint,
        'toPoint': toPoint,
        'notes': notes,
        'screenImgPath': screenImgPath,
      };

  factory SurveyPoint.fromJson(Map<String, dynamic> json) {
    return SurveyPoint(
      id: (json['id'] as num?)?.toInt() ?? DateTime.now().millisecondsSinceEpoch,
      projectId: json['projectId'] as String? ?? 'proj_initial',
      timestampMillis: (json['timestampMillis'] as num?)?.toInt() ??
          DateTime.now().millisecondsSinceEpoch,
      distoModel:
          (json['distoModel'] as String?) == 'D5' ? DistoModel.d5 : DistoModel.classic,
      measure: json['measure'] as String? ?? '',
      fromPoint: json['fromPoint'] as String? ?? '',
      toPoint: json['toPoint'] as String? ?? '',
      notes: json['notes'] as String? ?? '',
      screenImgPath: json['screenImgPath'] as String?,
    );
  }
}

class SurveyProject {
  final String id;
  final String projectTitle;
  final String surveyDateTime;
  final String startCoordinates;
  final DistoModel distoModel;
  final SurveyMode surveyMode;
  final ProjectStatus status;
  final InternalSurveyData? internalData;
  final int createdAtMillis;
  final int updatedAtMillis;

  const SurveyProject({
    required this.id,
    required this.projectTitle,
    required this.surveyDateTime,
    required this.startCoordinates,
    required this.distoModel,
    required this.surveyMode,
    this.status = ProjectStatus.active,
    this.internalData,
    required this.createdAtMillis,
    required this.updatedAtMillis,
  });

  SurveyProject copyWith({
    String? id,
    String? projectTitle,
    String? surveyDateTime,
    String? startCoordinates,
    DistoModel? distoModel,
    SurveyMode? surveyMode,
    ProjectStatus? status,
    InternalSurveyData? internalData,
    int? createdAtMillis,
    int? updatedAtMillis,
  }) {
    return SurveyProject(
      id: id ?? this.id,
      projectTitle: projectTitle ?? this.projectTitle,
      surveyDateTime: surveyDateTime ?? this.surveyDateTime,
      startCoordinates: startCoordinates ?? this.startCoordinates,
      distoModel: distoModel ?? this.distoModel,
      surveyMode: surveyMode ?? this.surveyMode,
      status: status ?? this.status,
      internalData: internalData ?? this.internalData,
      createdAtMillis: createdAtMillis ?? this.createdAtMillis,
      updatedAtMillis: updatedAtMillis ?? this.updatedAtMillis,
    );
  }

  String toRawJson() => jsonEncode(toJson());

  Map<String, dynamic> toJson() => {
        'id': id,
        'projectTitle': projectTitle,
        'surveyDateTime': surveyDateTime,
        'startCoordinates': startCoordinates,
        'distoModel': distoModel == DistoModel.d5 ? 'D5' : 'CLASSIC',
        'surveyMode': surveyMode == SurveyMode.internoPlanimetrico
            ? 'INTERNO_PLANIMETRICO'
            : 'PUNTUALE',
        'status': status == ProjectStatus.closed ? 'CLOSED' : 'ACTIVE',
        'internalData': internalData?.toJson(),
        'createdAtMillis': createdAtMillis,
        'updatedAtMillis': updatedAtMillis,
      };

  factory SurveyProject.fromJson(Map<String, dynamic> json) {
    return SurveyProject(
      id: json['id'] as String? ?? 'proj_initial',
      projectTitle: json['projectTitle'] as String? ?? '',
      surveyDateTime: json['surveyDateTime'] as String? ?? '',
      startCoordinates: json['startCoordinates'] as String? ?? '',
      distoModel:
          (json['distoModel'] as String?) == 'D5' ? DistoModel.d5 : DistoModel.classic,
      surveyMode: (json['surveyMode'] as String?) == 'INTERNO_PLANIMETRICO'
          ? SurveyMode.internoPlanimetrico
          : SurveyMode.puntuale,
      status: (json['status'] as String?) == 'CLOSED'
          ? ProjectStatus.closed
          : ProjectStatus.active,
      internalData: json['internalData'] != null
          ? InternalSurveyData.fromJson(
              Map<String, dynamic>.from(json['internalData'] as Map))
          : null,
      createdAtMillis: (json['createdAtMillis'] as num?)?.toInt() ??
          DateTime.now().millisecondsSinceEpoch,
      updatedAtMillis: (json['updatedAtMillis'] as num?)?.toInt() ??
          DateTime.now().millisecondsSinceEpoch,
    );
  }
}
