import 'dart:convert';
import 'dart:math' as math;

enum DistoModel {
  classic,
  d5;

  String get label => this == DistoModel.d5 ? 'DISTO D5' : 'DISTO Classic';
  String get shortLabel => this == DistoModel.d5 ? 'D5' : 'Classic';
}

enum PhotoSource { camera, gallery }

enum ProjectStatus { active, closed }

enum SyncStatus { localOnly, pending, synced, error }

enum SurveyMode { puntuale, internoPlanimetrico }

enum WallSegmentKind { muro, apertura }

enum OpeningType {
  finestra,
  porta,
  portafinestra,
  muro;

  String get label {
    switch (this) {
      case OpeningType.muro:
        return 'Muro';
      case OpeningType.porta:
        return 'Porta';
      case OpeningType.portafinestra:
        return 'Portafinestra';
      case OpeningType.finestra:
        return 'Finestra';
    }
  }
}

enum OpeningKind { porta, finestra }

enum OpeningHingeSide { left, right }

enum OpeningSwingSide { inward, outward }

enum StairShape {
  straight,
  lShape,
  uShape;

  String get label {
    switch (this) {
      case StairShape.straight:
        return 'Diritta';
      case StairShape.lShape:
        return 'Ad L';
      case StairShape.uShape:
        return 'Ad U';
    }
  }
}

enum ExportFormat { xlsx, csv, json, python, zip, dxf, projectZip }

class CrosshairParams {
  final double xPct;
  final double yPct;
  final double scale;
  final double angleDeg;

  const CrosshairParams({
    required this.xPct,
    required this.yPct,
    required this.scale,
    required this.angleDeg,
  });

  static const CrosshairParams defaults = defaultCrosshairParams;

  CrosshairParams copyWith({
    double? xPct,
    double? yPct,
    double? scale,
    double? angleDeg,
  }) {
    return CrosshairParams(
      xPct: xPct ?? this.xPct,
      yPct: yPct ?? this.yPct,
      scale: scale ?? this.scale,
      angleDeg: angleDeg ?? this.angleDeg,
    );
  }

  Map<String, dynamic> toJson() => {
        'xPct': xPct,
        'yPct': yPct,
        'scale': scale,
        'angleDeg': angleDeg,
      };

  factory CrosshairParams.fromJson(Map<String, dynamic> json) {
    return CrosshairParams(
      xPct: (json['xPct'] as num?)?.toDouble() ?? 50.0,
      yPct: (json['yPct'] as num?)?.toDouble() ?? 50.0,
      scale: (json['scale'] as num?)?.toDouble() ?? 1.2,
      angleDeg: (json['angleDeg'] as num?)?.toDouble() ?? 0.0,
    );
  }
}

const CrosshairParams defaultCrosshairParams = CrosshairParams(
  xPct: 50.0,
  yPct: 50.0,
  scale: 1.2,
  angleDeg: 0.0,
);

const CrosshairParams defaultPlanCrosshairParams = CrosshairParams(
  xPct: 50.0,
  yPct: 50.0,
  scale: 0.75,
  angleDeg: 0.0,
);

String formatLocalDateTimeInput([DateTime? date]) {
  final d = date ?? DateTime.now();
  String pad(int n) => n.toString().padLeft(2, '0');
  return '${d.year}-${pad(d.month)}-${pad(d.day)}T${pad(d.hour)}:${pad(d.minute)}';
}

String sanitizeDistoMeasureInput(String raw) {
  final replaced = raw.replaceAll(',', '.').replaceAll(RegExp(r'[^0-9.]'), '');
  final dotIdx = replaced.indexOf('.');
  if (dotIdx == -1) return replaced;
  return replaced.substring(0, dotIdx + 1) +
      replaced.substring(dotIdx + 1).replaceAll('.', '');
}

String? extractNumericMeasureFromText(String raw) {
  final normalized = raw
      .replaceAll(',', '.')
      .replaceAll('·', '.')
      .replaceAll('•', '.')
      .replaceAllMapped(
        RegExp(r'(\d)\s*\.\s*(\d)'),
        (m) => '${m[1]}.${m[2]}',
      );
  final m = RegExp(r'\b\d{1,3}\.\d{1,4}\b').firstMatch(normalized) ??
      RegExp(r'\d{1,3}\.\d{1,4}').firstMatch(normalized);
  if (m == null) return null;
  final clean = m.group(0)!;
  final val = double.tryParse(clean);
  if (val == null || val <= 0 || val > 500) return null;
  return clean;
}

class OpeningGridPoint {
  final double x;
  final double y;

  const OpeningGridPoint(this.x, this.y);

  OpeningGridPoint copyWith({double? x, double? y}) =>
      OpeningGridPoint(x ?? this.x, y ?? this.y);

  Map<String, dynamic> toJson() => {
        'x': x,
        'y': y,
      };

  factory OpeningGridPoint.fromJson(Map<String, dynamic> json) =>
      OpeningGridPoint(
        (json['x'] as num?)?.toDouble() ?? 0.0,
        (json['y'] as num?)?.toDouble() ?? 0.0,
      );
}

class OpeningCrossSpan {
  final String id;
  final int leftVertexIndex;
  final int rightVertexIndex;
  final String label;
  final String measure;
  final String unit;

  const OpeningCrossSpan({
    required this.id,
    required this.leftVertexIndex,
    required this.rightVertexIndex,
    required this.label,
    this.measure = '',
    this.unit = 'cm',
  });

  OpeningCrossSpan copyWith({
    String? id,
    int? leftVertexIndex,
    int? rightVertexIndex,
    String? label,
    String? measure,
    String? unit,
  }) {
    return OpeningCrossSpan(
      id: id ?? this.id,
      leftVertexIndex: leftVertexIndex ?? this.leftVertexIndex,
      rightVertexIndex: rightVertexIndex ?? this.rightVertexIndex,
      label: label ?? this.label,
      measure: measure ?? this.measure,
      unit: unit ?? this.unit,
    );
  }

  Map<String, dynamic> toJson() => {
        'id': id,
        'leftVertexIndex': leftVertexIndex,
        'rightVertexIndex': rightVertexIndex,
        'label': label,
        'measure': measure,
        'unit': unit,
      };

  factory OpeningCrossSpan.fromJson(Map<String, dynamic> json) {
    return OpeningCrossSpan(
      id: json['id'] as String? ??
          'cs_${DateTime.now().millisecondsSinceEpoch}',
      leftVertexIndex: (json['leftVertexIndex'] as num?)?.toInt() ?? 0,
      rightVertexIndex: (json['rightVertexIndex'] as num?)?.toInt() ?? 0,
      label: json['label'] as String? ?? 'Luce',
      measure: json['measure'] as String? ?? '',
      unit: (json['unit'] as String?) == 'm' ? 'm' : 'cm',
    );
  }
}

class OpeningJambProfile {
  final List<OpeningGridPoint> leftVertices;
  final List<OpeningGridPoint> rightVertices;
  final Map<String, String> leftSegmentMeasures;
  final Map<String, String> rightSegmentMeasures;
  final String unit;
  final List<OpeningCrossSpan> crossSpans;
  final String notes;

  const OpeningJambProfile({
    this.leftVertices = const [],
    this.rightVertices = const [],
    this.leftSegmentMeasures = const {},
    this.rightSegmentMeasures = const {},
    this.unit = 'cm',
    this.crossSpans = const [],
    this.notes = '',
  });

  bool get isNotEmpty =>
      leftVertices.isNotEmpty ||
      rightVertices.isNotEmpty ||
      crossSpans.isNotEmpty ||
      notes.trim().isNotEmpty;

  int get totalQuotedSegments =>
      leftSegmentMeasures.values.where((v) => v.trim().isNotEmpty).length +
      rightSegmentMeasures.values.where((v) => v.trim().isNotEmpty).length;

  OpeningJambProfile copyWith({
    List<OpeningGridPoint>? leftVertices,
    List<OpeningGridPoint>? rightVertices,
    Map<String, String>? leftSegmentMeasures,
    Map<String, String>? rightSegmentMeasures,
    String? unit,
    List<OpeningCrossSpan>? crossSpans,
    String? notes,
  }) {
    return OpeningJambProfile(
      leftVertices: leftVertices ?? this.leftVertices,
      rightVertices: rightVertices ?? this.rightVertices,
      leftSegmentMeasures: leftSegmentMeasures ?? this.leftSegmentMeasures,
      rightSegmentMeasures: rightSegmentMeasures ?? this.rightSegmentMeasures,
      unit: unit ?? this.unit,
      crossSpans: crossSpans ?? this.crossSpans,
      notes: notes ?? this.notes,
    );
  }

  Map<String, dynamic> toJson() => {
        'leftVertices': leftVertices.map((v) => v.toJson()).toList(),
        'rightVertices': rightVertices.map((v) => v.toJson()).toList(),
        'leftSegmentMeasures': leftSegmentMeasures,
        'rightSegmentMeasures': rightSegmentMeasures,
        'unit': unit,
        'crossSpans': crossSpans.map((c) => c.toJson()).toList(),
        'notes': notes,
      };

  factory OpeningJambProfile.fromJson(Map<String, dynamic> json) {
    final lMapRaw = json['leftSegmentMeasures'] as Map<String, dynamic>? ?? {};
    final rMapRaw = json['rightSegmentMeasures'] as Map<String, dynamic>? ?? {};
    return OpeningJambProfile(
      leftVertices: (json['leftVertices'] as List<dynamic>? ?? const [])
          .whereType<Map<String, dynamic>>()
          .map(OpeningGridPoint.fromJson)
          .toList(),
      rightVertices: (json['rightVertices'] as List<dynamic>? ?? const [])
          .whereType<Map<String, dynamic>>()
          .map(OpeningGridPoint.fromJson)
          .toList(),
      leftSegmentMeasures: {
        for (final e in lMapRaw.entries) e.key: e.value?.toString() ?? '',
      },
      rightSegmentMeasures: {
        for (final e in rMapRaw.entries) e.key: e.value?.toString() ?? '',
      },
      unit: (json['unit'] as String?) == 'm' ? 'm' : 'cm',
      crossSpans: (json['crossSpans'] as List<dynamic>? ?? const [])
          .whereType<Map<String, dynamic>>()
          .map(OpeningCrossSpan.fromJson)
          .toList(),
      notes: json['notes'] as String? ?? '',
    );
  }
}

class OpeningPhotoQuote {
  final String id;
  final double startXPct;
  final double startYPct;
  final double endXPct;
  final double endYPct;
  final String measureLabel;
  final String note;
  final int colorValue;

  const OpeningPhotoQuote({
    required this.id,
    required this.startXPct,
    required this.startYPct,
    required this.endXPct,
    required this.endYPct,
    required this.measureLabel,
    this.note = '',
    this.colorValue = 0xFFFACC15,
  });

  OpeningPhotoQuote copyWith({
    String? id,
    double? startXPct,
    double? startYPct,
    double? endXPct,
    double? endYPct,
    String? measureLabel,
    String? note,
    int? colorValue,
  }) {
    return OpeningPhotoQuote(
      id: id ?? this.id,
      startXPct: startXPct ?? this.startXPct,
      startYPct: startYPct ?? this.startYPct,
      endXPct: endXPct ?? this.endXPct,
      endYPct: endYPct ?? this.endYPct,
      measureLabel: measureLabel ?? this.measureLabel,
      note: note ?? this.note,
      colorValue: colorValue ?? this.colorValue,
    );
  }

  Map<String, dynamic> toJson() => {
        'id': id,
        'startXPct': startXPct,
        'startYPct': startYPct,
        'endXPct': endXPct,
        'endYPct': endYPct,
        'measureLabel': measureLabel,
        'note': note,
        'colorValue': colorValue,
      };

  factory OpeningPhotoQuote.fromJson(Map<String, dynamic> json) {
    return OpeningPhotoQuote(
      id: json['id'] as String? ??
          'pq_${DateTime.now().millisecondsSinceEpoch}',
      startXPct: (json['startXPct'] as num?)?.toDouble() ?? 20.0,
      startYPct: (json['startYPct'] as num?)?.toDouble() ?? 50.0,
      endXPct: (json['endXPct'] as num?)?.toDouble() ?? 80.0,
      endYPct: (json['endYPct'] as num?)?.toDouble() ?? 50.0,
      measureLabel: json['measureLabel'] as String? ?? '',
      note: json['note'] as String? ?? '',
      colorValue: (json['colorValue'] as num?)?.toInt() ?? 0xFFFACC15,
    );
  }
}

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
  final String? detailPhotoPath;
  final String detailNotes;
  final List<OpeningPhotoQuote> photoQuotes;
  final OpeningJambProfile? jambProfile;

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
    this.detailPhotoPath,
    this.detailNotes = '',
    this.photoQuotes = const [],
    this.jambProfile,
  });

  bool get hasDetailPhoto =>
      detailPhotoPath != null && detailPhotoPath!.trim().isNotEmpty;

  bool get hasJambProfile => jambProfile != null && jambProfile!.isNotEmpty;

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
    String? detailPhotoPath,
    bool clearDetailPhotoPath = false,
    String? detailNotes,
    List<OpeningPhotoQuote>? photoQuotes,
    OpeningJambProfile? jambProfile,
    bool clearJambProfile = false,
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
      detailPhotoPath: clearDetailPhotoPath
          ? null
          : (detailPhotoPath ?? this.detailPhotoPath),
      detailNotes: detailNotes ?? this.detailNotes,
      photoQuotes: photoQuotes ?? this.photoQuotes,
      jambProfile: clearJambProfile ? null : (jambProfile ?? this.jambProfile),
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
        if (detailPhotoPath != null) 'detailPhotoPath': detailPhotoPath,
        if (detailNotes.isNotEmpty) 'detailNotes': detailNotes,
        if (photoQuotes.isNotEmpty)
          'photoQuotes': photoQuotes.map((q) => q.toJson()).toList(),
        if (jambProfile != null && jambProfile!.isNotEmpty)
          'jambProfile': jambProfile!.toJson(),
      };

  factory WallOpening.fromJson(Map<String, dynamic> json) {
    final jpJson = json['jambProfile'] as Map<String, dynamic>?;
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
      detailPhotoPath: json['detailPhotoPath'] as String?,
      detailNotes: json['detailNotes'] as String? ?? '',
      photoQuotes: (json['photoQuotes'] as List<dynamic>? ?? const [])
          .whereType<Map<String, dynamic>>()
          .map(OpeningPhotoQuote.fromJson)
          .toList(),
      jambProfile:
          jpJson != null ? OpeningJambProfile.fromJson(jpJson) : null,
    );
  }
}

class WallSegment {
  final String id;
  final WallSegmentKind kind;
  final OpeningType? openingType;
  final String label;
  final String lengthM;
  final String? screenImgPath;
  final String openingHeightM;
  final String sillHeightM;
  final String? openingPhotoPath;
  final String notes;
  final int? timestampMillis;

  const WallSegment({
    required this.id,
    required this.kind,
    this.openingType,
    required this.label,
    required this.lengthM,
    this.screenImgPath,
    this.openingHeightM = '',
    this.sillHeightM = '',
    this.openingPhotoPath,
    this.notes = '',
    this.timestampMillis,
  });

  WallSegment copyWith({
    String? id,
    WallSegmentKind? kind,
    OpeningType? openingType,
    String? label,
    String? lengthM,
    String? screenImgPath,
    bool clearScreenImgPath = false,
    String? openingHeightM,
    String? sillHeightM,
    String? openingPhotoPath,
    bool clearOpeningPhotoPath = false,
    String? notes,
    int? timestampMillis,
  }) {
    return WallSegment(
      id: id ?? this.id,
      kind: kind ?? this.kind,
      openingType: openingType ?? this.openingType,
      label: label ?? this.label,
      lengthM: lengthM ?? this.lengthM,
      screenImgPath: clearScreenImgPath ? null : (screenImgPath ?? this.screenImgPath),
      openingHeightM: openingHeightM ?? this.openingHeightM,
      sillHeightM: sillHeightM ?? this.sillHeightM,
      openingPhotoPath:
          clearOpeningPhotoPath ? null : (openingPhotoPath ?? this.openingPhotoPath),
      notes: notes ?? this.notes,
      timestampMillis: timestampMillis ?? this.timestampMillis,
    );
  }

  Map<String, dynamic> toJson() => {
        'id': id,
        'kind': kind == WallSegmentKind.apertura ? 'APERTURA' : 'MURO',
        'openingType': openingType == OpeningType.porta
            ? 'PORTA'
            : openingType == OpeningType.portafinestra
                ? 'PORTAFINESTRA'
                : openingType == OpeningType.finestra
                    ? 'FINESTRA'
                    : null,
        'label': label,
        'lengthM': lengthM,
        'screenImgPath': screenImgPath,
        'openingHeightM': openingHeightM,
        'sillHeightM': sillHeightM,
        'openingPhotoPath': openingPhotoPath,
        'notes': notes,
        'timestampMillis': timestampMillis,
      };

  factory WallSegment.fromJson(Map<String, dynamic> json) {
    final opStr = json['openingType'] as String?;
    final opType = opStr == 'PORTA'
        ? OpeningType.porta
        : opStr == 'PORTAFINESTRA'
            ? OpeningType.portafinestra
            : opStr == 'FINESTRA'
                ? OpeningType.finestra
                : null;
    return WallSegment(
      id: json['id'] as String? ?? 'seg_${DateTime.now().millisecondsSinceEpoch}',
      kind: (json['kind'] as String?) == 'APERTURA'
          ? WallSegmentKind.apertura
          : WallSegmentKind.muro,
      openingType: opType,
      label: json['label'] as String? ?? 'M1',
      lengthM: json['lengthM'] as String? ?? '',
      screenImgPath: json['screenImgPath'] as String?,
      openingHeightM: json['openingHeightM'] as String? ?? '',
      sillHeightM: json['sillHeightM'] as String? ?? '',
      openingPhotoPath: json['openingPhotoPath'] as String?,
      notes: json['notes'] as String? ?? '',
      timestampMillis: (json['timestampMillis'] as num?)?.toInt(),
    );
  }
}

class InternalWall {
  final String id;
  final String code;
  final String label;
  final String totalLengthM;
  final String? totalScreenImgPath;
  final int toleranceMm;
  final String thicknessM;
  final String? endThicknessM;
  final List<WallOpening> openings;
  final List<WallSegment> segments;
  final String notes;

  const InternalWall({
    required this.id,
    required this.code,
    required this.label,
    required this.totalLengthM,
    this.totalScreenImgPath,
    this.toleranceMm = 10,
    this.thicknessM = '0.30',
    this.endThicknessM,
    this.openings = const [],
    this.segments = const [],
    this.notes = '',
  });

  bool get hasVariableThickness {
    final endRaw = endThicknessM?.trim() ?? '';
    if (endRaw.isEmpty) return false;
    final startVal = double.tryParse(thicknessM.replaceAll(',', '.'));
    final endVal = double.tryParse(endRaw.replaceAll(',', '.'));
    if (startVal == null || endVal == null) return endRaw != thicknessM.trim();
    return (startVal - endVal).abs() > 1e-4;
  }

  String get effectiveEndThicknessM =>
      (endThicknessM != null && endThicknessM!.trim().isNotEmpty)
          ? endThicknessM!.trim()
          : thicknessM;

  String get thicknessSummaryLabel => hasVariableThickness
      ? '$thicknessM→$effectiveEndThicknessM'
      : thicknessM;

  InternalWall copyWith({
    String? id,
    String? code,
    String? label,
    String? totalLengthM,
    String? totalScreenImgPath,
    bool clearTotalScreenImgPath = false,
    int? toleranceMm,
    String? thicknessM,
    String? endThicknessM,
    bool clearEndThicknessM = false,
    List<WallOpening>? openings,
    List<WallSegment>? segments,
    String? notes,
  }) {
    return InternalWall(
      id: id ?? this.id,
      code: code ?? this.code,
      label: label ?? this.label,
      totalLengthM: totalLengthM ?? this.totalLengthM,
      totalScreenImgPath: clearTotalScreenImgPath
          ? null
          : (totalScreenImgPath ?? this.totalScreenImgPath),
      toleranceMm: toleranceMm ?? this.toleranceMm,
      thicknessM: thicknessM ?? this.thicknessM,
      endThicknessM: clearEndThicknessM
          ? null
          : (endThicknessM ?? this.endThicknessM),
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
        'totalScreenImgPath': totalScreenImgPath,
        'toleranceMm': toleranceMm,
        'thicknessM': thicknessM,
        if (endThicknessM != null && endThicknessM!.trim().isNotEmpty)
          'endThicknessM': endThicknessM,
        'openings': openings.map((o) => o.toJson()).toList(),
        'segments': segments.map((s) => s.toJson()).toList(),
        'notes': notes,
      };

  factory InternalWall.fromJson(Map<String, dynamic> json) {
    final rawEnd = (json['endThicknessM'] as String?)?.trim();
    return InternalWall(
      id: json['id'] as String? ?? 'wall_${DateTime.now().millisecondsSinceEpoch}',
      code: json['code'] as String? ?? 'L1',
      label: json['label'] as String? ?? 'Parete L1',
      totalLengthM: json['totalLengthM'] as String? ?? '',
      totalScreenImgPath: json['totalScreenImgPath'] as String?,
      toleranceMm: (json['toleranceMm'] as num?)?.toInt() ?? 10,
      thicknessM: json['thicknessM'] as String? ?? '0.30',
      endThicknessM: (rawEnd != null && rawEnd.isNotEmpty) ? rawEnd : null,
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
  final String? screenImgPath;
  final String notes;
  final int? timestampMillis;

  const RoomDiagonal({
    required this.id,
    required this.code,
    required this.fromVertexIndex,
    required this.toVertexIndex,
    required this.lengthM,
    this.screenImgPath,
    this.notes = '',
    this.timestampMillis,
  });

  RoomDiagonal copyWith({
    String? id,
    String? code,
    int? fromVertexIndex,
    int? toVertexIndex,
    String? lengthM,
    String? screenImgPath,
    bool clearScreenImgPath = false,
    String? notes,
    int? timestampMillis,
  }) {
    return RoomDiagonal(
      id: id ?? this.id,
      code: code ?? this.code,
      fromVertexIndex: fromVertexIndex ?? this.fromVertexIndex,
      toVertexIndex: toVertexIndex ?? this.toVertexIndex,
      lengthM: lengthM ?? this.lengthM,
      screenImgPath: clearScreenImgPath
          ? null
          : (screenImgPath ?? this.screenImgPath),
      notes: notes ?? this.notes,
      timestampMillis: timestampMillis ?? this.timestampMillis,
    );
  }

  Map<String, dynamic> toJson() => {
        'id': id,
        'code': code,
        'fromVertexIndex': fromVertexIndex,
        'toVertexIndex': toVertexIndex,
        'lengthM': lengthM,
        'screenImgPath': screenImgPath,
        'notes': notes,
        'timestampMillis': timestampMillis,
      };

  factory RoomDiagonal.fromJson(Map<String, dynamic> json) {
    return RoomDiagonal(
      id: json['id'] as String? ?? 'diag_${DateTime.now().millisecondsSinceEpoch}',
      code: json['code'] as String? ?? 'D1',
      fromVertexIndex: (json['fromVertexIndex'] as num?)?.toInt() ?? 0,
      toVertexIndex: (json['toVertexIndex'] as num?)?.toInt() ?? 2,
      lengthM: json['lengthM'] as String? ?? '',
      screenImgPath: json['screenImgPath'] as String?,
      notes: json['notes'] as String? ?? '',
      timestampMillis: (json['timestampMillis'] as num?)?.toInt(),
    );
  }
}

class RoomSketchVertex {
  final String id;
  final String label;
  final double xPct;
  final double yPct;
  final double? imgU;
  final double? imgV;

  const RoomSketchVertex({
    required this.id,
    required this.label,
    required this.xPct,
    required this.yPct,
    this.imgU,
    this.imgV,
  });

  bool get hasImgCoords =>
      imgU != null && imgV != null && imgU!.isFinite && imgV!.isFinite;

  RoomSketchVertex copyWith({
    String? id,
    String? label,
    double? xPct,
    double? yPct,
    double? imgU,
    double? imgV,
    bool clearImgCoords = false,
  }) {
    return RoomSketchVertex(
      id: id ?? this.id,
      label: label ?? this.label,
      xPct: xPct ?? this.xPct,
      yPct: yPct ?? this.yPct,
      imgU: clearImgCoords ? null : (imgU ?? this.imgU),
      imgV: clearImgCoords ? null : (imgV ?? this.imgV),
    );
  }

  Map<String, dynamic> toJson() => {
        'id': id,
        'label': label,
        'xPct': xPct,
        'yPct': yPct,
        if (imgU != null) 'imgU': imgU,
        if (imgV != null) 'imgV': imgV,
      };

  factory RoomSketchVertex.fromJson(Map<String, dynamic> json) {
    return RoomSketchVertex(
      id: json['id'] as String? ?? 'vx_${DateTime.now().millisecondsSinceEpoch}',
      label: json['label'] as String? ?? 'A',
      xPct: (json['xPct'] as num?)?.toDouble() ?? 50.0,
      yPct: (json['yPct'] as num?)?.toDouble() ?? 50.0,
      imgU: (json['imgU'] as num?)?.toDouble(),
      imgV: (json['imgV'] as num?)?.toDouble(),
    );
  }
}

class RoomPlanPlacement {
  final double xM;
  final double yM;
  final double rotationDeg;
  final bool isPlaced;
  final bool isLocked;

  const RoomPlanPlacement({
    required this.xM,
    required this.yM,
    required this.rotationDeg,
    required this.isPlaced,
    this.isLocked = false,
  });

  RoomPlanPlacement copyWith({
    double? xM,
    double? yM,
    double? rotationDeg,
    bool? isPlaced,
    bool? isLocked,
  }) {
    return RoomPlanPlacement(
      xM: xM ?? this.xM,
      yM: yM ?? this.yM,
      rotationDeg: rotationDeg ?? this.rotationDeg,
      isPlaced: isPlaced ?? this.isPlaced,
      isLocked: isLocked ?? this.isLocked,
    );
  }

  Map<String, dynamic> toJson() => {
        'xM': xM,
        'yM': yM,
        'rotationDeg': rotationDeg,
        'isPlaced': isPlaced,
        'isLocked': isLocked,
      };

  factory RoomPlanPlacement.fromJson(Map<String, dynamic> json) {
    return RoomPlanPlacement(
      xM: (json['xM'] as num?)?.toDouble() ?? 0.0,
      yM: (json['yM'] as num?)?.toDouble() ?? 0.0,
      rotationDeg: (json['rotationDeg'] as num?)?.toDouble() ?? 0.0,
      isPlaced: json['isPlaced'] as bool? ?? false,
      isLocked: json['isLocked'] as bool? ?? false,
    );
  }
}

class RoomStair {
  final String id;
  final String label;
  final StairShape shape;
  final double xM;
  final double yM;
  final double rotationDeg;
  final bool mirrored;
  final String treadDepthM;
  final int treadCount;
  final int firstFlightTreads;
  final String widthM;
  final double turnAngleDeg;

  const RoomStair({
    required this.id,
    this.label = 'S1',
    this.shape = StairShape.straight,
    required this.xM,
    required this.yM,
    this.rotationDeg = 0.0,
    this.mirrored = false,
    this.treadDepthM = '0.28',
    this.treadCount = 12,
    this.firstFlightTreads = 6,
    this.widthM = '0.90',
    this.turnAngleDeg = 90.0,
  });

  RoomStair copyWith({
    String? id,
    String? label,
    StairShape? shape,
    double? xM,
    double? yM,
    double? rotationDeg,
    bool? mirrored,
    String? treadDepthM,
    int? treadCount,
    int? firstFlightTreads,
    String? widthM,
    double? turnAngleDeg,
  }) {
    return RoomStair(
      id: id ?? this.id,
      label: label ?? this.label,
      shape: shape ?? this.shape,
      xM: xM ?? this.xM,
      yM: yM ?? this.yM,
      rotationDeg: rotationDeg ?? this.rotationDeg,
      mirrored: mirrored ?? this.mirrored,
      treadDepthM: treadDepthM ?? this.treadDepthM,
      treadCount: treadCount ?? this.treadCount,
      firstFlightTreads: firstFlightTreads ?? this.firstFlightTreads,
      widthM: widthM ?? this.widthM,
      turnAngleDeg: turnAngleDeg ?? this.turnAngleDeg,
    );
  }

  Map<String, dynamic> toJson() => {
        'id': id,
        'label': label,
        'shape': shape == StairShape.lShape
            ? 'lShape'
            : (shape == StairShape.uShape ? 'uShape' : 'straight'),
        'xM': xM,
        'yM': yM,
        'rotationDeg': rotationDeg,
        'mirrored': mirrored,
        'treadDepthM': treadDepthM,
        'treadCount': treadCount,
        'firstFlightTreads': firstFlightTreads,
        'widthM': widthM,
        'turnAngleDeg': turnAngleDeg,
      };

  factory RoomStair.fromJson(Map<String, dynamic> json) {
    final shapeStr = json['shape'] as String? ?? 'straight';
    final count = (json['treadCount'] as num?)?.toInt() ?? 12;
    final safeCount = count < 1 ? 1 : count;
    final rawFirst = (json['firstFlightTreads'] as num?)?.toInt() ??
        (safeCount / 2).ceil();
    final parsedShape = shapeStr == 'lShape'
        ? StairShape.lShape
        : (shapeStr == 'uShape' ? StairShape.uShape : StairShape.straight);
    return RoomStair(
      id: json['id'] as String? ??
          'st_${DateTime.now().millisecondsSinceEpoch}',
      label: json['label'] as String? ?? 'S1',
      shape: parsedShape,
      xM: (json['xM'] as num?)?.toDouble() ?? 0.0,
      yM: (json['yM'] as num?)?.toDouble() ?? 0.0,
      rotationDeg: (json['rotationDeg'] as num?)?.toDouble() ?? 0.0,
      mirrored: json['mirrored'] as bool? ?? false,
      treadDepthM: json['treadDepthM'] as String? ?? '0.28',
      treadCount: safeCount,
      firstFlightTreads: rawFirst < 1 ? 1 : rawFirst,
      widthM: json['widthM'] as String? ?? '0.90',
      turnAngleDeg: (json['turnAngleDeg'] as num?)?.toDouble() ?? 90.0,
    );
  }
}

class RoomPassage {
  final String id;
  final String floorId;
  final String fromRoomId;
  final String toRoomId;
  final String openingLabel;
  final String wallThicknessM;
  final String notes;
  final int timestampMillis;

  const RoomPassage({
    required this.id,
    required this.floorId,
    required this.fromRoomId,
    required this.toRoomId,
    required this.openingLabel,
    required this.wallThicknessM,
    this.notes = '',
    required this.timestampMillis,
  });

  RoomPassage copyWith({
    String? id,
    String? floorId,
    String? fromRoomId,
    String? toRoomId,
    String? openingLabel,
    String? wallThicknessM,
    String? notes,
    int? timestampMillis,
  }) {
    return RoomPassage(
      id: id ?? this.id,
      floorId: floorId ?? this.floorId,
      fromRoomId: fromRoomId ?? this.fromRoomId,
      toRoomId: toRoomId ?? this.toRoomId,
      openingLabel: openingLabel ?? this.openingLabel,
      wallThicknessM: wallThicknessM ?? this.wallThicknessM,
      notes: notes ?? this.notes,
      timestampMillis: timestampMillis ?? this.timestampMillis,
    );
  }

  Map<String, dynamic> toJson() => {
        'id': id,
        'floorId': floorId,
        'fromRoomId': fromRoomId,
        'toRoomId': toRoomId,
        'openingLabel': openingLabel,
        'wallThicknessM': wallThicknessM,
        'notes': notes,
        'timestampMillis': timestampMillis,
      };

  factory RoomPassage.fromJson(Map<String, dynamic> json) {
    return RoomPassage(
      id: json['id'] as String? ?? 'psg_${DateTime.now().millisecondsSinceEpoch}',
      floorId: json['floorId'] as String? ?? 'floor_0',
      fromRoomId: json['fromRoomId'] as String? ?? '',
      toRoomId: json['toRoomId'] as String? ?? '',
      openingLabel: json['openingLabel'] as String? ?? 'Porta',
      wallThicknessM: json['wallThicknessM'] as String? ?? '',
      notes: json['notes'] as String? ?? '',
      timestampMillis: (json['timestampMillis'] as num?)?.toInt() ??
          DateTime.now().millisecondsSinceEpoch,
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
  final double? sketchAspectRatio;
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
  final List<RoomStair> stairs;
  final RoomPlanPlacement? planPlacement;
  final String notes;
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
    this.sketchAspectRatio,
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
    this.stairs = const [],
    this.planPlacement,
    this.notes = '',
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
    double? sketchAspectRatio,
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
    List<RoomStair>? stairs,
    RoomPlanPlacement? planPlacement,
    bool clearPlanPlacement = false,
    String? notes,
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
      sketchAspectRatio: sketchAspectRatio ?? this.sketchAspectRatio,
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
      stairs: stairs ?? this.stairs,
      planPlacement:
          clearPlanPlacement ? null : (planPlacement ?? this.planPlacement),
      notes: notes ?? this.notes,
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
        if (sketchAspectRatio != null) 'sketchAspectRatio': sketchAspectRatio,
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
        'stairs': stairs.map((s) => s.toJson()).toList(),
        'planPlacement': planPlacement?.toJson(),
        'notes': notes,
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
      sketchAspectRatio: (json['sketchAspectRatio'] as num?)?.toDouble(),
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
      stairs: (json['stairs'] as List<dynamic>? ?? [])
          .map((e) => RoomStair.fromJson(Map<String, dynamic>.from(e as Map)))
          .toList(),
      planPlacement: json['planPlacement'] != null
          ? RoomPlanPlacement.fromJson(
              Map<String, dynamic>.from(json['planPlacement'] as Map))
          : null,
      notes: json['notes'] as String? ?? '',
      updatedAtMillis: (json['updatedAtMillis'] as num?)?.toInt() ??
          DateTime.now().millisecondsSinceEpoch,
    );
  }
}

class InternalFloor {
  final String id;
  final String name;
  final int orderIndex;
  final String? backgroundImagePath;
  final double bgOffsetXM;
  final double bgOffsetYM;
  final double bgWidthM;
  final double bgRotationDeg;
  final double bgOpacity;
  final bool bgVisible;
  final bool bgLocked;
  final bool roomsLocked;

  const InternalFloor({
    required this.id,
    required this.name,
    required this.orderIndex,
    this.backgroundImagePath,
    this.bgOffsetXM = 0.0,
    this.bgOffsetYM = 0.0,
    this.bgWidthM = 12.0,
    this.bgRotationDeg = 0.0,
    this.bgOpacity = 0.45,
    this.bgVisible = true,
    this.bgLocked = false,
    this.roomsLocked = false,
  });

  InternalFloor copyWith({
    String? id,
    String? name,
    int? orderIndex,
    String? backgroundImagePath,
    bool clearBackgroundImagePath = false,
    double? bgOffsetXM,
    double? bgOffsetYM,
    double? bgWidthM,
    double? bgRotationDeg,
    double? bgOpacity,
    bool? bgVisible,
    bool? bgLocked,
    bool? roomsLocked,
  }) {
    return InternalFloor(
      id: id ?? this.id,
      name: name ?? this.name,
      orderIndex: orderIndex ?? this.orderIndex,
      backgroundImagePath: clearBackgroundImagePath
          ? null
          : (backgroundImagePath ?? this.backgroundImagePath),
      bgOffsetXM: bgOffsetXM ?? this.bgOffsetXM,
      bgOffsetYM: bgOffsetYM ?? this.bgOffsetYM,
      bgWidthM: bgWidthM ?? this.bgWidthM,
      bgRotationDeg: bgRotationDeg ?? this.bgRotationDeg,
      bgOpacity: bgOpacity ?? this.bgOpacity,
      bgVisible: bgVisible ?? this.bgVisible,
      bgLocked: bgLocked ?? this.bgLocked,
      roomsLocked: roomsLocked ?? this.roomsLocked,
    );
  }

  Map<String, dynamic> toJson() => {
        'id': id,
        'name': name,
        'orderIndex': orderIndex,
        if (backgroundImagePath != null)
          'backgroundImagePath': backgroundImagePath,
        'bgOffsetXM': bgOffsetXM,
        'bgOffsetYM': bgOffsetYM,
        'bgWidthM': bgWidthM,
        'bgRotationDeg': bgRotationDeg,
        'bgOpacity': bgOpacity,
        'bgVisible': bgVisible,
        'bgLocked': bgLocked,
        'roomsLocked': roomsLocked,
      };

  factory InternalFloor.fromJson(Map<String, dynamic> json) {
    final rawW = (json['bgWidthM'] as num?)?.toDouble() ?? 12.0;
    final rawOp = (json['bgOpacity'] as num?)?.toDouble() ?? 0.45;
    return InternalFloor(
      id: json['id'] as String? ?? 'floor_0',
      name: json['name'] as String? ?? 'Piano Terra',
      orderIndex: (json['orderIndex'] as num?)?.toInt() ?? 0,
      backgroundImagePath: json['backgroundImagePath'] as String?,
      bgOffsetXM: (json['bgOffsetXM'] as num?)?.toDouble() ?? 0.0,
      bgOffsetYM: (json['bgOffsetYM'] as num?)?.toDouble() ?? 0.0,
      bgWidthM: rawW.isFinite && rawW >= 0.5 ? rawW : 12.0,
      bgRotationDeg: (json['bgRotationDeg'] as num?)?.toDouble() ?? 0.0,
      bgOpacity: rawOp.isFinite ? rawOp.clamp(0.05, 1.0).toDouble() : 0.45,
      bgVisible: json['bgVisible'] as bool? ?? true,
      bgLocked: json['bgLocked'] as bool? ?? false,
      roomsLocked: json['roomsLocked'] as bool? ?? false,
    );
  }
}

class FloorPlanQuote {
  final String id;
  final String floorId;
  final double x1M;
  final double y1M;
  final double x2M;
  final double y2M;
  final String? labelOverride;
  final int timestampMillis;

  const FloorPlanQuote({
    required this.id,
    required this.floorId,
    required this.x1M,
    required this.y1M,
    required this.x2M,
    required this.y2M,
    this.labelOverride,
    this.timestampMillis = 0,
  });

  double get distanceM {
    final dx = x2M - x1M;
    final dy = y2M - y1M;
    return math.sqrt(dx * dx + dy * dy);
  }

  String get displayText {
    final ov = labelOverride?.trim() ?? '';
    if (ov.isNotEmpty) return ov;
    return '${distanceM.toStringAsFixed(2)} m';
  }

  FloorPlanQuote copyWith({
    String? id,
    String? floorId,
    double? x1M,
    double? y1M,
    double? x2M,
    double? y2M,
    String? labelOverride,
    bool clearLabelOverride = false,
    int? timestampMillis,
  }) {
    return FloorPlanQuote(
      id: id ?? this.id,
      floorId: floorId ?? this.floorId,
      x1M: x1M ?? this.x1M,
      y1M: y1M ?? this.y1M,
      x2M: x2M ?? this.x2M,
      y2M: y2M ?? this.y2M,
      labelOverride:
          clearLabelOverride ? null : (labelOverride ?? this.labelOverride),
      timestampMillis: timestampMillis ?? this.timestampMillis,
    );
  }

  Map<String, dynamic> toJson() => {
        'id': id,
        'floorId': floorId,
        'x1M': x1M,
        'y1M': y1M,
        'x2M': x2M,
        'y2M': y2M,
        'labelOverride': labelOverride,
        'timestampMillis': timestampMillis,
      };

  factory FloorPlanQuote.fromJson(Map<String, dynamic> json) {
    return FloorPlanQuote(
      id: json['id'] as String? ?? '',
      floorId: json['floorId'] as String? ?? '',
      x1M: (json['x1M'] as num?)?.toDouble() ?? 0.0,
      y1M: (json['y1M'] as num?)?.toDouble() ?? 0.0,
      x2M: (json['x2M'] as num?)?.toDouble() ?? 0.0,
      y2M: (json['y2M'] as num?)?.toDouble() ?? 0.0,
      labelOverride: json['labelOverride'] as String?,
      timestampMillis: (json['timestampMillis'] as num?)?.toInt() ?? 0,
    );
  }
}

class InternalSurveyData {
  final List<InternalFloor> floors;
  final List<InternalRoom> rooms;
  final List<RoomPassage> passages;
  final List<FloorPlanQuote> quotes;
  final String? activeFloorId;
  final String? activeRoomId;
  final String? activeWallId;

  const InternalSurveyData({
    required this.floors,
    required this.rooms,
    this.passages = const [],
    this.quotes = const [],
    this.activeFloorId,
    this.activeRoomId,
    this.activeWallId,
  });

  InternalSurveyData copyWith({
    List<InternalFloor>? floors,
    List<InternalRoom>? rooms,
    List<RoomPassage>? passages,
    List<FloorPlanQuote>? quotes,
    String? activeFloorId,
    String? activeRoomId,
    String? activeWallId,
  }) {
    return InternalSurveyData(
      floors: floors ?? this.floors,
      rooms: rooms ?? this.rooms,
      passages: passages ?? this.passages,
      quotes: quotes ?? this.quotes,
      activeFloorId: activeFloorId ?? this.activeFloorId,
      activeRoomId: activeRoomId ?? this.activeRoomId,
      activeWallId: activeWallId ?? this.activeWallId,
    );
  }

  Map<String, dynamic> toJson() => {
        'floors': floors.map((f) => f.toJson()).toList(),
        'rooms': rooms.map((r) => r.toJson()).toList(),
        'passages': passages.map((p) => p.toJson()).toList(),
        'quotes': quotes.map((q) => q.toJson()).toList(),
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
      passages: (json['passages'] as List<dynamic>? ?? [])
          .map((e) => RoomPassage.fromJson(Map<String, dynamic>.from(e as Map)))
          .toList(),
      quotes: (json['quotes'] as List<dynamic>? ?? [])
          .map((e) =>
              FloorPlanQuote.fromJson(Map<String, dynamic>.from(e as Map)))
          .toList(),
      activeFloorId: json['activeFloorId'] as String?,
      activeRoomId: json['activeRoomId'] as String?,
      activeWallId: json['activeWallId'] as String?,
    );
  }
}

class PlanExistingMarker {
  final String code;
  final String label;
  final CrosshairParams params;
  final List<String> pointNames;

  const PlanExistingMarker({
    required this.code,
    required this.label,
    required this.params,
    this.pointNames = const [],
  });
}

class PlanQuotaSegment {
  final CrosshairParams fromParams;
  final CrosshairParams toParams;
  final String measureLabel;
  final String fromLabel;
  final String toLabel;

  const PlanQuotaSegment({
    required this.fromParams,
    required this.toParams,
    required this.measureLabel,
    required this.fromLabel,
    required this.toLabel,
  });
}

class PlanSheet {
  final int index;
  final String imgPath;
  final String? label;

  const PlanSheet({
    required this.index,
    required this.imgPath,
    this.label,
  });

  String get displayName =>
      (label != null && label!.trim().isNotEmpty) ? label!.trim() : 'PLAN $index';

  PlanSheet copyWith({
    int? index,
    String? imgPath,
    String? label,
    bool clearLabel = false,
  }) {
    return PlanSheet(
      index: index ?? this.index,
      imgPath: imgPath ?? this.imgPath,
      label: clearLabel ? null : (label ?? this.label),
    );
  }

  Map<String, dynamic> toJson() => {
        'index': index,
        'imgPath': imgPath,
        if (label != null && label!.trim().isNotEmpty) 'label': label!.trim(),
      };

  factory PlanSheet.fromJson(Map<String, dynamic> json) {
    final idx = (json['index'] as num?)?.toInt() ?? 1;
    return PlanSheet(
      index: idx < 1 ? 1 : idx,
      imgPath: json['imgPath'] as String? ?? '',
      label: json['label'] as String?,
    );
  }
}

class SurveyPoint {
  final int id;
  final String projectId;
  final int timestampMillis;
  final DistoModel distoModel;
  final String measure;
  final String? screenImgPath;
  final String fromPoint;
  final String toPoint;
  final String notes;
  final int planIndex; // 1 | 2
  final CrosshairParams? planParams;
  final CrosshairParams? planFromParams;
  final String? refDaImgPath;
  final String? refDaRawPath;
  final CrosshairParams refDaParams;
  final String? refAImgPath;
  final String? refARawPath;
  final CrosshairParams refAParams;
  final SyncStatus syncStatus;

  const SurveyPoint({
    required this.id,
    required this.projectId,
    required this.timestampMillis,
    required this.distoModel,
    required this.measure,
    this.screenImgPath,
    required this.fromPoint,
    required this.toPoint,
    this.notes = '',
    this.planIndex = 1,
    this.planParams,
    this.planFromParams,
    this.refDaImgPath,
    this.refDaRawPath,
    this.refDaParams = defaultCrosshairParams,
    this.refAImgPath,
    this.refARawPath,
    this.refAParams = defaultCrosshairParams,
    this.syncStatus = SyncStatus.localOnly,
  });

  SurveyPoint copyWith({
    int? id,
    String? projectId,
    int? timestampMillis,
    DistoModel? distoModel,
    String? measure,
    String? screenImgPath,
    bool clearScreenImgPath = false,
    String? fromPoint,
    String? toPoint,
    String? notes,
    int? planIndex,
    CrosshairParams? planParams,
    bool clearPlanParams = false,
    CrosshairParams? planFromParams,
    bool clearPlanFromParams = false,
    String? refDaImgPath,
    bool clearRefDaImgPath = false,
    String? refDaRawPath,
    bool clearRefDaRawPath = false,
    CrosshairParams? refDaParams,
    String? refAImgPath,
    bool clearRefAImgPath = false,
    String? refARawPath,
    bool clearRefARawPath = false,
    CrosshairParams? refAParams,
    SyncStatus? syncStatus,
  }) {
    return SurveyPoint(
      id: id ?? this.id,
      projectId: projectId ?? this.projectId,
      timestampMillis: timestampMillis ?? this.timestampMillis,
      distoModel: distoModel ?? this.distoModel,
      measure: measure ?? this.measure,
      screenImgPath:
          clearScreenImgPath ? null : (screenImgPath ?? this.screenImgPath),
      fromPoint: fromPoint ?? this.fromPoint,
      toPoint: toPoint ?? this.toPoint,
      notes: notes ?? this.notes,
      planIndex: planIndex ?? this.planIndex,
      planParams: clearPlanParams ? null : (planParams ?? this.planParams),
      planFromParams:
          clearPlanFromParams ? null : (planFromParams ?? this.planFromParams),
      refDaImgPath:
          clearRefDaImgPath ? null : (refDaImgPath ?? this.refDaImgPath),
      refDaRawPath:
          clearRefDaRawPath ? null : (refDaRawPath ?? this.refDaRawPath),
      refDaParams: refDaParams ?? this.refDaParams,
      refAImgPath: clearRefAImgPath ? null : (refAImgPath ?? this.refAImgPath),
      refARawPath: clearRefARawPath ? null : (refARawPath ?? this.refARawPath),
      refAParams: refAParams ?? this.refAParams,
      syncStatus: syncStatus ?? this.syncStatus,
    );
  }

  Map<String, dynamic> toJson() => {
        'id': id,
        'projectId': projectId,
        'timestampMillis': timestampMillis,
        'distoModel': distoModel == DistoModel.d5 ? 'D5' : 'CLASSIC',
        'measure': measure,
        'screenImgPath': screenImgPath,
        'fromPoint': fromPoint,
        'toPoint': toPoint,
        'notes': notes,
        'planIndex': planIndex,
        'planParams': planParams?.toJson(),
        'planFromParams': planFromParams?.toJson(),
        'refDaImgPath': refDaImgPath,
        'refDaRawPath': refDaRawPath,
        'refDaParams': refDaParams.toJson(),
        'refAImgPath': refAImgPath,
        'refARawPath': refARawPath,
        'refAParams': refAParams.toJson(),
        'syncStatus': syncStatus.name,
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
      screenImgPath: json['screenImgPath'] as String?,
      fromPoint: json['fromPoint'] as String? ?? '',
      toPoint: json['toPoint'] as String? ?? '',
      notes: json['notes'] as String? ?? '',
      planIndex: ((json['planIndex'] as num?)?.toInt() ?? 1) < 1
          ? 1
          : ((json['planIndex'] as num?)?.toInt() ?? 1),
      planParams: json['planParams'] != null
          ? CrosshairParams.fromJson(
              Map<String, dynamic>.from(json['planParams'] as Map))
          : null,
      planFromParams: json['planFromParams'] != null
          ? CrosshairParams.fromJson(
              Map<String, dynamic>.from(json['planFromParams'] as Map))
          : null,
      refDaImgPath: json['refDaImgPath'] as String?,
      refDaRawPath: json['refDaRawPath'] as String?,
      refDaParams: json['refDaParams'] != null
          ? CrosshairParams.fromJson(
              Map<String, dynamic>.from(json['refDaParams'] as Map))
          : defaultCrosshairParams,
      refAImgPath: json['refAImgPath'] as String?,
      refARawPath: json['refARawPath'] as String?,
      refAParams: json['refAParams'] != null
          ? CrosshairParams.fromJson(
              Map<String, dynamic>.from(json['refAParams'] as Map))
          : defaultCrosshairParams,
      syncStatus: SyncStatus.localOnly,
    );
  }
}

class ExternalCaposaldo {
  final String id;
  final String label;
  final String associatedPointsText;
  final double? manualX;
  final double? manualY;
  final int sideSign;

  const ExternalCaposaldo({
    required this.id,
    required this.label,
    this.associatedPointsText = '',
    this.manualX,
    this.manualY,
    this.sideSign = 1,
  });

  ExternalCaposaldo copyWith({
    String? id,
    String? label,
    String? associatedPointsText,
    double? manualX,
    bool clearManualX = false,
    double? manualY,
    bool clearManualY = false,
    int? sideSign,
  }) {
    return ExternalCaposaldo(
      id: id ?? this.id,
      label: label ?? this.label,
      associatedPointsText: associatedPointsText ?? this.associatedPointsText,
      manualX: clearManualX ? null : (manualX ?? this.manualX),
      manualY: clearManualY ? null : (manualY ?? this.manualY),
      sideSign: sideSign ?? this.sideSign,
    );
  }

  Map<String, dynamic> toJson() => {
        'id': id,
        'label': label,
        'associatedPointsText': associatedPointsText,
        'manualX': manualX,
        'manualY': manualY,
        'sideSign': sideSign,
      };

  factory ExternalCaposaldo.fromJson(Map<String, dynamic> json) {
    final sgn = (json['sideSign'] as num?)?.toInt() ?? 1;
    return ExternalCaposaldo(
      id: json['id'] as String? ?? 'cap_${DateTime.now().millisecondsSinceEpoch}',
      label: json['label'] as String? ?? 'A',
      associatedPointsText: json['associatedPointsText'] as String? ?? '',
      manualX: (json['manualX'] as num?)?.toDouble(),
      manualY: (json['manualY'] as num?)?.toDouble(),
      sideSign: sgn < 0 ? -1 : 1,
    );
  }
}

class ExternalTriangulationConfig {
  final int capisaldiCount;
  final List<ExternalCaposaldo> capisaldi;
  final Map<String, String> manualDistancesM;
  final Map<String, int> pointSideSigns;

  const ExternalTriangulationConfig({
    this.capisaldiCount = 2,
    this.capisaldi = const [],
    this.manualDistancesM = const {},
    this.pointSideSigns = const {},
  });

  static const List<String> defaultLabels = ['A', 'B', 'C', 'D', 'E'];

  factory ExternalTriangulationConfig.defaults({int count = 2}) {
    final clamped = count.clamp(2, 12);
    return ExternalTriangulationConfig(
      capisaldiCount: clamped,
      capisaldi: List.generate(
        clamped,
        (i) {
          final lbl = i < defaultLabels.length ? defaultLabels[i] : 'S${i + 1}';
          return ExternalCaposaldo(
            id: 'cap_${lbl}_$i',
            label: lbl,
          );
        },
      ),
    );
  }

  ExternalTriangulationConfig withCount(int nextCount) {
    final clamped = nextCount.clamp(2, 12);
    final list = <ExternalCaposaldo>[...capisaldi];
    while (list.length < clamped) {
      final idx = list.length;
      final baseLabel = idx < defaultLabels.length
          ? defaultLabels[idx]
          : 'S${idx + 1}';
      var lbl = baseLabel;
      var suffix = 2;
      while (list.any((c) => c.label.trim().toUpperCase() == lbl.toUpperCase())) {
        lbl = '$baseLabel$suffix';
        suffix++;
      }
      list.add(ExternalCaposaldo(id: 'cap_${lbl}_$idx', label: lbl));
    }
    return copyWith(
      capisaldiCount: clamped,
      capisaldi: list.length > clamped ? list.sublist(0, clamped) : list,
    );
  }

  ExternalTriangulationConfig copyWith({
    int? capisaldiCount,
    List<ExternalCaposaldo>? capisaldi,
    Map<String, String>? manualDistancesM,
    Map<String, int>? pointSideSigns,
  }) {
    return ExternalTriangulationConfig(
      capisaldiCount: (capisaldiCount ?? this.capisaldiCount).clamp(2, 12),
      capisaldi: capisaldi ?? this.capisaldi,
      manualDistancesM: manualDistancesM ?? this.manualDistancesM,
      pointSideSigns: pointSideSigns ?? this.pointSideSigns,
    );
  }

  Map<String, dynamic> toJson() => {
        'capisaldiCount': capisaldiCount,
        'capisaldi': capisaldi.map((c) => c.toJson()).toList(),
        'manualDistancesM': manualDistancesM,
        'pointSideSigns': pointSideSigns,
      };

  factory ExternalTriangulationConfig.fromJson(Map<String, dynamic> json) {
    final rawList = json['capisaldi'];
    final parsedCaps = <ExternalCaposaldo>[];
    if (rawList is List) {
      for (final item in rawList) {
        if (item is Map) {
          parsedCaps.add(
            ExternalCaposaldo.fromJson(Map<String, dynamic>.from(item)),
          );
        }
      }
    }
    final count = ((json['capisaldiCount'] as num?)?.toInt() ??
            (parsedCaps.length >= 2 ? parsedCaps.length : 2))
        .clamp(2, 12);
    final rawDist = json['manualDistancesM'];
    final parsedDist = <String, String>{};
    if (rawDist is Map) {
      rawDist.forEach((k, v) {
        if (v is String && v.trim().isNotEmpty) {
          parsedDist['$k'] = v.trim();
        } else if (v is num && v.isFinite) {
          parsedDist['$k'] = v.toString();
        }
      });
    }
    final rawSigns = json['pointSideSigns'];
    final parsedSigns = <String, int>{};
    if (rawSigns is Map) {
      rawSigns.forEach((k, v) {
        if (v is num) {
          parsedSigns['$k'] = v.toInt() < 0 ? -1 : 1;
        }
      });
    }
    final base = ExternalTriangulationConfig(
      capisaldiCount: count,
      capisaldi: parsedCaps,
      manualDistancesM: parsedDist,
      pointSideSigns: parsedSigns,
    );
    return base.capisaldi.length == count ? base : base.withCount(count);
  }
}

class SurveyProject {
  final String id;
  final String projectTitle;
  final String surveyDateTime;
  final String startCoordinates;
  final DistoModel distoModel;
  final SurveyMode surveyMode;
  final bool hasChosenMode;
  final ProjectStatus status;
  final InternalSurveyData? internalData;
  final ExternalTriangulationConfig? externalTriangulation;
  final String? plan1ImgPath;
  final String? plan2ImgPath;
  final List<PlanSheet> extraPlans;
  final Map<int, String> planLabels;
  final SyncStatus syncStatus;
  final int createdAtMillis;
  final int updatedAtMillis;

  const SurveyProject({
    required this.id,
    required this.projectTitle,
    required this.surveyDateTime,
    required this.startCoordinates,
    required this.distoModel,
    required this.surveyMode,
    this.hasChosenMode = true,
    this.status = ProjectStatus.active,
    this.internalData,
    this.externalTriangulation,
    this.plan1ImgPath,
    this.plan2ImgPath,
    this.extraPlans = const [],
    this.planLabels = const {},
    this.syncStatus = SyncStatus.localOnly,
    required this.createdAtMillis,
    required this.updatedAtMillis,
  });

  /// All loaded planimetrie sorted by stable 1-based index (1, 2, 3, ...).
  List<PlanSheet> get activePlans {
    final result = <PlanSheet>[];
    if (plan1ImgPath != null && plan1ImgPath!.isNotEmpty) {
      result.add(PlanSheet(
        index: 1,
        imgPath: plan1ImgPath!,
        label: planLabels[1],
      ));
    }
    if (plan2ImgPath != null && plan2ImgPath!.isNotEmpty) {
      result.add(PlanSheet(
        index: 2,
        imgPath: plan2ImgPath!,
        label: planLabels[2],
      ));
    }
    for (final p in extraPlans) {
      if (p.index >= 3 && p.imgPath.isNotEmpty) {
        result.add(PlanSheet(
          index: p.index,
          imgPath: p.imgPath,
          label: planLabels[p.index] ?? p.label,
        ));
      }
    }
    result.sort((a, b) => a.index.compareTo(b.index));
    return result;
  }

  /// Next free 1-based planimetria index when pressing `+`.
  int get nextPlanIndex {
    if (plan1ImgPath == null || plan1ImgPath!.isEmpty) return 1;
    if (plan2ImgPath == null || plan2ImgPath!.isEmpty) return 2;
    int maxIdx = 2;
    for (final p in extraPlans) {
      if (p.index > maxIdx) maxIdx = p.index;
    }
    return maxIdx + 1;
  }

  String? getPlanImgPath(int index) {
    if (index == 1) return plan1ImgPath;
    if (index == 2) return plan2ImgPath;
    for (final p in extraPlans) {
      if (p.index == index && p.imgPath.isNotEmpty) return p.imgPath;
    }
    return null;
  }

  String getPlanLabel(int index) {
    final direct = planLabels[index];
    if (direct != null && direct.trim().isNotEmpty) return direct.trim();
    for (final p in extraPlans) {
      if (p.index == index && p.label != null && p.label!.trim().isNotEmpty) {
        return p.label!.trim();
      }
    }
    return 'PLAN $index';
  }

  SurveyProject withPlanPath(int index, String path, {int? nowMillis}) {
    final now = nowMillis ?? DateTime.now().millisecondsSinceEpoch;
    if (index == 1) {
      return copyWith(plan1ImgPath: path, updatedAtMillis: now);
    }
    if (index == 2) {
      return copyWith(plan2ImgPath: path, updatedAtMillis: now);
    }
    final nextExtras = <PlanSheet>[];
    bool replaced = false;
    for (final p in extraPlans) {
      if (p.index == index) {
        nextExtras.add(p.copyWith(imgPath: path));
        replaced = true;
      } else {
        nextExtras.add(p);
      }
    }
    if (!replaced) {
      nextExtras.add(PlanSheet(
        index: index,
        imgPath: path,
        label: planLabels[index],
      ));
    }
    nextExtras.sort((a, b) => a.index.compareTo(b.index));
    return copyWith(extraPlans: nextExtras, updatedAtMillis: now);
  }

  SurveyProject withPlanRemoved(int index, {int? nowMillis}) {
    final now = nowMillis ?? DateTime.now().millisecondsSinceEpoch;
    final nextLabels = Map<int, String>.from(planLabels)..remove(index);
    if (index == 1) {
      return copyWith(
        clearPlan1ImgPath: true,
        planLabels: nextLabels,
        updatedAtMillis: now,
      );
    }
    if (index == 2) {
      return copyWith(
        clearPlan2ImgPath: true,
        planLabels: nextLabels,
        updatedAtMillis: now,
      );
    }
    final nextExtras = extraPlans.where((p) => p.index != index).toList();
    return copyWith(
      extraPlans: nextExtras,
      planLabels: nextLabels,
      updatedAtMillis: now,
    );
  }

  SurveyProject withPlanLabel(int index, String label, {int? nowMillis}) {
    final now = nowMillis ?? DateTime.now().millisecondsSinceEpoch;
    final trimmed = label.trim();
    final nextLabels = Map<int, String>.from(planLabels);
    if (trimmed.isEmpty) {
      nextLabels.remove(index);
    } else {
      nextLabels[index] = trimmed;
    }
    final nextExtras = extraPlans
        .map((p) => p.index == index
            ? p.copyWith(
                label: trimmed.isEmpty ? null : trimmed,
                clearLabel: trimmed.isEmpty,
              )
            : p)
        .toList();
    return copyWith(
      planLabels: nextLabels,
      extraPlans: nextExtras,
      updatedAtMillis: now,
    );
  }

  SurveyProject copyWith({
    String? id,
    String? projectTitle,
    String? surveyDateTime,
    String? startCoordinates,
    DistoModel? distoModel,
    SurveyMode? surveyMode,
    bool? hasChosenMode,
    ProjectStatus? status,
    InternalSurveyData? internalData,
    ExternalTriangulationConfig? externalTriangulation,
    String? plan1ImgPath,
    bool clearPlan1ImgPath = false,
    String? plan2ImgPath,
    bool clearPlan2ImgPath = false,
    List<PlanSheet>? extraPlans,
    Map<int, String>? planLabels,
    SyncStatus? syncStatus,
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
      hasChosenMode: hasChosenMode ?? this.hasChosenMode,
      status: status ?? this.status,
      internalData: internalData ?? this.internalData,
      externalTriangulation:
          externalTriangulation ?? this.externalTriangulation,
      plan1ImgPath:
          clearPlan1ImgPath ? null : (plan1ImgPath ?? this.plan1ImgPath),
      plan2ImgPath:
          clearPlan2ImgPath ? null : (plan2ImgPath ?? this.plan2ImgPath),
      extraPlans: extraPlans ?? this.extraPlans,
      planLabels: planLabels ?? this.planLabels,
      syncStatus: syncStatus ?? this.syncStatus,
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
        'hasChosenMode': hasChosenMode,
        'status': status == ProjectStatus.closed ? 'CLOSED' : 'ACTIVE',
        'internalData': internalData?.toJson(),
        'externalTriangulation': externalTriangulation?.toJson(),
        'plan1ImgPath': plan1ImgPath,
        'plan2ImgPath': plan2ImgPath,
        'extraPlans': extraPlans.map((p) => p.toJson()).toList(),
        'planLabels': {
          for (final e in planLabels.entries) '${e.key}': e.value,
        },
        'syncStatus': syncStatus.name,
        'createdAtMillis': createdAtMillis,
        'updatedAtMillis': updatedAtMillis,
      };

  factory SurveyProject.fromJson(Map<String, dynamic> json) {
    final parsedExtras = <PlanSheet>[];
    final rawExtras = json['extraPlans'];
    if (rawExtras is List) {
      for (final item in rawExtras) {
        if (item is Map) {
          final sheet = PlanSheet.fromJson(Map<String, dynamic>.from(item));
          if (sheet.index >= 3 && sheet.imgPath.isNotEmpty) {
            parsedExtras.add(sheet);
          }
        }
      }
    }
    final parsedLabels = <int, String>{};
    final rawLabels = json['planLabels'];
    if (rawLabels is Map) {
      rawLabels.forEach((k, v) {
        final idx = int.tryParse('$k');
        if (idx != null && idx >= 1 && v is String && v.trim().isNotEmpty) {
          parsedLabels[idx] = v.trim();
        }
      });
    }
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
      hasChosenMode: json['hasChosenMode'] as bool? ?? true,
      status: (json['status'] as String?) == 'CLOSED'
          ? ProjectStatus.closed
          : ProjectStatus.active,
      internalData: json['internalData'] != null
          ? InternalSurveyData.fromJson(
              Map<String, dynamic>.from(json['internalData'] as Map))
          : null,
      externalTriangulation: json['externalTriangulation'] != null
          ? ExternalTriangulationConfig.fromJson(
              Map<String, dynamic>.from(json['externalTriangulation'] as Map))
          : null,
      plan1ImgPath: json['plan1ImgPath'] as String?,
      plan2ImgPath: json['plan2ImgPath'] as String?,
      extraPlans: parsedExtras,
      planLabels: parsedLabels,
      syncStatus: SyncStatus.localOnly,
      createdAtMillis: (json['createdAtMillis'] as num?)?.toInt() ??
          DateTime.now().millisecondsSinceEpoch,
      updatedAtMillis: (json['updatedAtMillis'] as num?)?.toInt() ??
          DateTime.now().millisecondsSinceEpoch,
    );
  }
}
