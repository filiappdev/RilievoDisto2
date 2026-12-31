import 'dart:math' as math;
import 'package:flutter/material.dart';
import '../models/survey_models.dart';
import '../services/internal_geometry.dart';

class _DoorAnchor {
  final Point2D midInner;
  final Point2D outVec;
  final double wallThicknessM;

  const _DoorAnchor({
    required this.midInner,
    required this.outVec,
    required this.wallThicknessM,
  });
}

class _FloorRoomGeom {
  final InternalRoom room;
  final SolvedRoomPolygon solved;
  final List<Point2D> innerVerts;
  final List<Point2D> outerCorners;
  final List<OutwardWallFrame> frames;
  final List<_DoorAnchor> doorAnchors;
  final List<({RoomStair stair, RoomStairGeometry geom})> stairGeoms;
  final Point2D center;

  const _FloorRoomGeom({
    required this.room,
    required this.solved,
    required this.innerVerts,
    required this.outerCorners,
    required this.frames,
    required this.doorAnchors,
    this.stairGeoms = const [],
    required this.center,
  });
}

class _SnapResult {
  final double adjX;
  final double adjY;
  final ({Point2D pt, String label})? indicator;
  final ({Point2D a, Point2D b})? guide;

  const _SnapResult({
    this.adjX = 0,
    this.adjY = 0,
    this.indicator,
    this.guide,
  });
}

class FloorPlanAssemblyPane extends StatefulWidget {
  final InternalSurveyData internalData;
  final bool isDarkTheme;
  final bool isClosed;
  final ValueChanged<InternalSurveyData> onChangeInternalData;
  final VoidCallback onExportDxf;
  final VoidCallback? onUnlockProject;
  final ValueChanged<String>? onEditRoom;

  const FloorPlanAssemblyPane({
    super.key,
    required this.internalData,
    required this.isDarkTheme,
    this.isClosed = false,
    required this.onChangeInternalData,
    required this.onExportDxf,
    this.onUnlockProject,
    this.onEditRoom,
  });

  @override
  State<FloorPlanAssemblyPane> createState() => _FloorPlanAssemblyPaneState();
}

class _FloorPlanAssemblyPaneState extends State<FloorPlanAssemblyPane> {
  String? _selectedRoomId;
  int _selectedWallIdx = 0;
  bool _showUnderlay = false;
  bool _moveWholeFloor = false;
  bool _snapEnabled = true;
  bool _showWallLengths = true;
  bool _quoteToolActive = false;
  bool _canvasExpanded = false;

  @override
  void initState() {
    super.initState();
    _selectedRoomId = widget.internalData.activeRoomId;
  }

  @override
  void didUpdateWidget(covariant FloorPlanAssemblyPane oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.internalData.activeFloorId !=
            widget.internalData.activeFloorId ||
        oldWidget.internalData.activeRoomId !=
            widget.internalData.activeRoomId) {
      final floorRooms = _roomsForFloor(_activeFloor);
      if (widget.internalData.activeRoomId != null &&
          floorRooms.any((r) => r.id == widget.internalData.activeRoomId)) {
        _selectedRoomId = widget.internalData.activeRoomId;
      } else if (_selectedRoomId != null &&
          !floorRooms.any((r) => r.id == _selectedRoomId)) {
        _selectedRoomId = null;
      }
    }
  }
  double _gridStepM = 0.10;
  double _zoom = 1.0;
  Offset _panOffset = Offset.zero;

  // Gesture state (frozen viewport transform during room drag to prevent jumpiness)
  String? _draggingRoomId;
  RoomPlanPlacement? _dragStartPlacement;
  Offset? _dragStartFocal;
  double _dragStartZoom = 1.0;
  Offset _dragStartPanOffset = Offset.zero;
  ({double scale, double offsetX, double offsetY})? _dragStartTf;
  bool _isDraggingFloor = false;
  bool _isPinching = false;

  // Snap visuals
  ({Point2D pt, String label})? _snapIndicator;
  ({Point2D a, Point2D b})? _collinearGuide;

  // Quote placement state (supports both 2-tap and drag)
  Point2D? _quoteStartWorld;
  Point2D? _quoteDragOrigin;
  Point2D? _quotePreviewWorld;
  bool _quoteDragged = false;

  static const _gridSteps = <double>[0.05, 0.10, 0.25, 0.50];

  Point2D _rotatePoint(
    Point2D pt,
    Point2D pivot,
    Point2D trans,
    double cosA,
    double sinA,
  ) {
    final rx = pt.x - pivot.x;
    final ry = pt.y - pivot.y;
    return Point2D(
      trans.x + rx * cosA - ry * sinA,
      trans.y + rx * sinA + ry * cosA,
    );
  }

  Point2D _rotateVec(double vx, double vy, double cosA, double sinA) =>
      Point2D(vx * cosA - vy * sinA, vx * sinA + vy * cosA);

  _FloorRoomGeom _buildRoomGeom(InternalRoom room, RoomPlanPlacement pl) {
    final solved = solveRoomPolygon(room);
    final thickLists = extractRoomWallThicknesses(room);
    final localFrames = computeOutwardEdgeFrames(
      solved.vertices,
      thickLists.startM,
      wallEndThicknessesM: thickLists.endM,
    );
    final n = solved.vertices.isEmpty ? 1 : solved.vertices.length;
    final pivot = Point2D(
      solved.vertices.fold<double>(0, (s, p) => s + p.x) / n,
      solved.vertices.fold<double>(0, (s, p) => s + p.y) / n,
    );
    final rad = pl.rotationDeg * math.pi / 180.0;
    final cosA = math.cos(rad);
    final sinA = math.sin(rad);
    final trans = Point2D(pl.xM, pl.yM);

    final innerVerts = solved.vertices
        .map((p) => _rotatePoint(p, pivot, trans, cosA, sinA))
        .toList();
    final frames = localFrames.map((f) {
      final uR = _rotateVec(f.ux, f.uy, cosA, sinA);
      final oR = _rotateVec(f.outX, f.outY, cosA, sinA);
      return OutwardWallFrame(
        wallIndex: f.wallIndex,
        innerA: _rotatePoint(f.innerA, pivot, trans, cosA, sinA),
        innerB: _rotatePoint(f.innerB, pivot, trans, cosA, sinA),
        outerA: _rotatePoint(f.outerA, pivot, trans, cosA, sinA),
        outerB: _rotatePoint(f.outerB, pivot, trans, cosA, sinA),
        lengthM: f.lengthM,
        thicknessM: f.thicknessM,
        endThicknessM: f.endThicknessM,
        ux: uR.x,
        uy: uR.y,
        outX: oR.x,
        outY: oR.y,
        inX: -oR.x,
        inY: -oR.y,
      );
    }).toList();

    final doorAnchors = <_DoorAnchor>[];
    for (int wIdx = 0; wIdx < frames.length && wIdx < room.walls.length; wIdx++) {
      final f = frames[wIdx];
      for (final op in resolveWallOpeningsForRender(room.walls[wIdx], f.lengthM)) {
        if (op.kind != OpeningKind.porta && !op.isPortafinestra) continue;
        final mid = op.offsetM + op.widthM / 2.0;
        doorAnchors.add(_DoorAnchor(
          midInner: Point2D(f.innerA.x + f.ux * mid, f.innerA.y + f.uy * mid),
          outVec: Point2D(f.outX, f.outY),
          wallThicknessM: f.thicknessAtM(mid),
        ));
      }
    }

    final stairGeoms = room.stairs
        .map((s) => (
              stair: s,
              geom: computeRoomStairGeometry(s).mapPoints(
                (p) => _rotatePoint(p, pivot, trans, cosA, sinA),
              ),
            ))
        .toList();

    return _FloorRoomGeom(
      room: room,
      solved: solved,
      innerVerts: innerVerts,
      outerCorners: frames.map((f) => f.outerA).toList(),
      frames: frames,
      doorAnchors: doorAnchors,
      stairGeoms: stairGeoms,
      center: trans,
    );
  }

  void _updateWallThickness(
    InternalRoom room,
    int wallIdx, {
    double? startM,
    double? endM,
  }) {
    if (widget.isClosed || wallIdx < 0 || wallIdx >= room.walls.length) return;
    final wall = room.walls[wallIdx];
    final curStart = parseNumericMeasureM(wall.thicknessM) ?? 0.30;
    final curEnd =
        parseNumericMeasureM(wall.effectiveEndThicknessM) ?? curStart;
    final nextStart = ((startM ?? curStart).clamp(0.01, 2.50) * 100).round() / 100.0;
    final nextEnd = ((endM ?? curEnd).clamp(0.01, 2.50) * 100).round() / 100.0;
    final isSame = (nextStart - nextEnd).abs() < 1e-4;
    final nextWall = wall.copyWith(
      thicknessM: nextStart.toStringAsFixed(2),
      endThicknessM: isSame ? null : nextEnd.toStringAsFixed(2),
      clearEndThicknessM: isSame,
    );
    final walls = [...room.walls];
    walls[wallIdx] = nextWall;
    final updatedRoom = room.copyWith(
      walls: walls,
      updatedAtMillis: DateTime.now().millisecondsSinceEpoch,
    );
    widget.onChangeInternalData(
      widget.internalData.copyWith(
        rooms: widget.internalData.rooms
            .map((r) => r.id == room.id ? updatedRoom : r)
            .toList(),
      ),
    );
  }

  ({double thicknessM, Point2D hitPt, String label})?
      _findSnapThicknessForWallEnd(
    _FloorRoomGeom targetGeom,
    int wallIdx,
    bool isStart,
    List<_FloorRoomGeom> placedGeoms,
    List<_FloorRoomGeom> underlayGeoms,
  ) {
    if (wallIdx < 0 || wallIdx >= targetGeom.frames.length) return null;
    final f = targetGeom.frames[wallIdx];
    final origin = isStart ? f.innerA : f.innerB;
    final dirX = f.outX;
    final dirY = f.outY;
    final candidates = [
      ...placedGeoms.where((g) => g.room.id != targetGeom.room.id),
      ...underlayGeoms.where((g) => g.room.id != targetGeom.room.id),
    ];
    if (candidates.isEmpty) return null;

    const maxDistM = 2.50;
    const minDistM = 0.01;
    double bestT = double.infinity;
    Point2D? bestPt;
    String? bestLabel;

    void considerRaySegment(Point2D a, Point2D b, String label) {
      final sx = b.x - a.x;
      final sy = b.y - a.y;
      final denom = dirX * sy - dirY * sx;
      if (denom.abs() < 1e-6) return;
      final qx = a.x - origin.x;
      final qy = a.y - origin.y;
      final t = (qx * sy - qy * sx) / denom;
      final u = (qx * dirY - qy * dirX) / denom;
      if (t >= minDistM && t <= maxDistM && u >= -0.02 && u <= 1.02) {
        if (t < bestT) {
          bestT = t;
          bestPt = Point2D(origin.x + dirX * t, origin.y + dirY * t);
          bestLabel = label;
        }
      }
    }

    void considerCorner(Point2D pt, String label) {
      final vx = pt.x - origin.x;
      final vy = pt.y - origin.y;
      final t = vx * dirX + vy * dirY;
      if (t < minDistM || t > maxDistM) return;
      final perp = (vx * -dirY + vy * dirX).abs();
      if (perp <= 0.35 && t < bestT) {
        bestT = t;
        bestPt = Point2D(origin.x + dirX * t, origin.y + dirY * t);
        bestLabel = label;
      }
    }

    for (final g in candidates) {
      for (final of in g.frames) {
        considerRaySegment(of.outerA, of.outerB, 'Snap filo esterno ${g.room.name}');
        considerRaySegment(of.innerA, of.innerB, 'Snap filo interno ${g.room.name}');
        considerCorner(of.outerA, 'Snap spigolo ${g.room.name}');
        considerCorner(of.outerB, 'Snap spigolo ${g.room.name}');
        considerCorner(of.innerA, 'Snap angolo ${g.room.name}');
        considerCorner(of.innerB, 'Snap angolo ${g.room.name}');
      }
    }

    if (bestPt == null || !bestT.isFinite) return null;
    final snappedT = ((bestT.clamp(minDistM, maxDistM)) * 100).round() / 100.0;
    return (
      thicknessM: snappedT,
      hitPt: bestPt!,
      label: '${bestLabel ?? "Snap"} (${snappedT.toStringAsFixed(2)} m)',
    );
  }

  void _snapWallThicknessToNearby(
    InternalRoom room,
    int wallIdx, {
    required bool snapStart,
    required bool snapEnd,
    required List<_FloorRoomGeom> placedGeoms,
    required List<_FloorRoomGeom> underlayGeoms,
  }) {
    final targetGeom = placedGeoms.cast<_FloorRoomGeom?>().firstWhere(
          (g) => g?.room.id == room.id,
          orElse: () => null,
        );
    if (targetGeom == null) return;

    final startHit = snapStart
        ? _findSnapThicknessForWallEnd(
            targetGeom, wallIdx, true, placedGeoms, underlayGeoms)
        : null;
    final endHit = snapEnd
        ? _findSnapThicknessForWallEnd(
            targetGeom, wallIdx, false, placedGeoms, underlayGeoms)
        : null;

    if (startHit == null && endHit == null) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Nessun muro vicino trovato lungo la direzione esterna.'),
          duration: Duration(seconds: 2),
        ),
      );
      return;
    }

    _updateWallThickness(
      room,
      wallIdx,
      startM: startHit?.thicknessM,
      endM: endHit?.thicknessM,
    );
    final chosenHit = startHit ?? endHit!;
    final f = targetGeom.frames[wallIdx];
    final anchor = startHit != null ? f.innerA : f.innerB;
    setState(() {
      _snapIndicator = (pt: chosenHit.hitPt, label: chosenHit.label);
      _collinearGuide = (a: anchor, b: chosenHit.hitPt);
    });
    Future<void>.delayed(const Duration(seconds: 2), () {
      if (mounted) {
        setState(() {
          _snapIndicator = null;
          _collinearGuide = null;
        });
      }
    });
  }

  ({double width, double height}) _estimateRoomSize(InternalRoom room) {
    final solved = solveRoomPolygon(room);
    final thickLists = extractRoomWallThicknesses(room);
    final frames = computeOutwardEdgeFrames(
      solved.vertices,
      thickLists.startM,
      wallEndThicknessesM: thickLists.endM,
    );
    if (frames.isEmpty) return (width: 4.0, height: 3.5);
    double minX = double.infinity, maxX = double.negativeInfinity;
    double minY = double.infinity, maxY = double.negativeInfinity;
    for (final f in frames) {
      for (final p in [f.outerA, f.outerB]) {
        if (p.x < minX) minX = p.x;
        if (p.x > maxX) maxX = p.x;
        if (p.y < minY) minY = p.y;
        if (p.y > maxY) maxY = p.y;
      }
    }
    return (
      width: math.max(1.5, maxX - minX),
      height: math.max(1.5, maxY - minY),
    );
  }

  List<InternalFloor> get _sortedFloors {
    final copy = [...widget.internalData.floors];
    if (copy.isEmpty) {
      return [createEmptyFloor(0, 'Piano Terra')];
    }
    copy.sort((a, b) => a.orderIndex.compareTo(b.orderIndex));
    return copy;
  }

  InternalFloor get _activeFloor {
    final floors = _sortedFloors;
    return floors.firstWhere(
      (f) => f.id == widget.internalData.activeFloorId,
      orElse: () => floors.first,
    );
  }

  List<InternalRoom> _roomsForFloor(InternalFloor floor) {
    final floors = _sortedFloors;
    final validIds = floors.map((f) => f.id).toSet();
    final isFirstFloor = floors.first.id == floor.id;
    return widget.internalData.rooms.where((r) {
      if (r.floorId == floor.id) return true;
      // Recover legacy/orphaned rooms whose floorId no longer matches any floor
      if (isFirstFloor && !validIds.contains(r.floorId)) return true;
      return false;
    }).toList();
  }

  InternalFloor? get _underlayFloor {
    final floors = _sortedFloors;
    final idx = floors.indexWhere((f) => f.id == _activeFloor.id);
    if (idx <= 0) return null;
    return floors[idx - 1];
  }

  List<FloorPlanQuote> get _floorQuotes => widget.internalData.quotes
      .where((q) => q.floorId == _activeFloor.id)
      .toList();

  void _addFloor() {
    if (widget.isClosed) return;
    final floors = _sortedFloors;
    final nextOrder = floors.isEmpty ? 0 : floors.last.orderIndex + 1;
    final newFloor = createEmptyFloor(nextOrder);
    final newRoom = createEmptyRoom(newFloor.id, 1);
    widget.onChangeInternalData(
      widget.internalData.copyWith(
        floors: [...widget.internalData.floors, newFloor],
        rooms: [...widget.internalData.rooms, newRoom],
        activeFloorId: newFloor.id,
        activeRoomId: newRoom.id,
        activeWallId: newRoom.walls.first.id,
      ),
    );
    setState(() {
      _selectedRoomId = null;
      _quoteStartWorld = null;
      _quotePreviewWorld = null;
    });
  }

  Future<void> _addRoomAndPlace() async {
    if (widget.isClosed) return;
    final floor = _activeFloor;
    final floorRooms = _roomsForFloor(floor);
    final ctrl = TextEditingController(text: 'Vano ${floorRooms.length + 1}');
    final name = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text('Nuovo vano in ${floor.name}'),
        content: TextField(
          controller: ctrl,
          autofocus: true,
          decoration: const InputDecoration(
            labelText: 'Nome vano',
            hintText: 'es. Soggiorno, Cucina, Bagno',
            border: OutlineInputBorder(),
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(),
            child: const Text('Annulla'),
          ),
          FilledButton(
            style:
                FilledButton.styleFrom(backgroundColor: const Color(0xFFE30613)),
            onPressed: () => Navigator.of(ctx).pop(ctrl.text),
            child: const Text('Crea e inserisci'),
          ),
        ],
      ),
    );
    Future<void>.delayed(const Duration(milliseconds: 350), ctrl.dispose);
    if (name == null || name.trim().isEmpty || !mounted) return;
    final placed = floorRooms
        .where((r) => r.planPlacement?.isPlaced == true)
        .map((r) => _buildRoomGeom(r, r.planPlacement!))
        .toList();
    double startX = 0.0;
    double startY = 0.0;
    if (placed.isNotEmpty) {
      double maxX = double.negativeInfinity;
      double sumY = 0.0;
      int validY = 0;
      for (final g in placed) {
        if (g.center.y.isFinite) {
          sumY += g.center.y;
          validY++;
        }
        for (final p in g.outerCorners) {
          if (p.x.isFinite && p.x > maxX) maxX = p.x;
        }
      }
      if (maxX.isFinite) {
        startX = maxX + 2.4;
      }
      if (validY > 0) {
        startY = sumY / validY;
      }
    }
    final newRoom = createEmptyRoom(floor.id, floorRooms.length + 1).copyWith(
      name: name.trim(),
      planPlacement: RoomPlanPlacement(
        xM: _snapVal(startX, _gridStepM),
        yM: _snapVal(startY, _gridStepM),
        rotationDeg: 0.0,
        isPlaced: true,
      ),
    );
    widget.onChangeInternalData(
      widget.internalData.copyWith(
        rooms: [...widget.internalData.rooms, newRoom],
        activeRoomId: newRoom.id,
        activeWallId: newRoom.walls.first.id,
      ),
    );
    setState(() {
      _selectedRoomId = newRoom.id;
      _quoteToolActive = false;
      _quoteStartWorld = null;
      _quotePreviewWorld = null;
    });
  }

  Future<void> _renameFloor() async {
    if (widget.isClosed) return;
    final floor = _activeFloor;
    final ctrl = TextEditingController(text: floor.name);
    final nextName = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Rinomina piano'),
        content: TextField(
          controller: ctrl,
          autofocus: true,
          decoration: const InputDecoration(
            labelText: 'Nome piano',
            border: OutlineInputBorder(),
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(),
            child: const Text('Annulla'),
          ),
          FilledButton(
            style:
                FilledButton.styleFrom(backgroundColor: const Color(0xFFE30613)),
            onPressed: () => Navigator.of(ctx).pop(ctrl.text),
            child: const Text('Salva'),
          ),
        ],
      ),
    );
    Future<void>.delayed(const Duration(milliseconds: 350), ctrl.dispose);
    if (nextName != null && nextName.trim().isNotEmpty) {
      widget.onChangeInternalData(
        widget.internalData.copyWith(
          floors: widget.internalData.floors
              .map((f) =>
                  f.id == floor.id ? f.copyWith(name: nextName.trim()) : f)
              .toList(),
        ),
      );
    }
  }

  double _snapVal(double v, double step) =>
      step > 0 ? (v / step).roundToDouble() * step : v;

  void _insertAllRoomsOnFloor() {
    if (widget.isClosed) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Progetto chiuso: premi "Riapri" per inserire i vani.'),
        ),
      );
      return;
    }
    final activeFloor = _activeFloor;
    final floorRooms = _roomsForFloor(activeFloor);
    final alreadyPlaced = floorRooms
        .where((r) => r.planPlacement?.isPlaced == true)
        .map((r) => _buildRoomGeom(r, r.planPlacement!))
        .toList();
    final unplaced =
        floorRooms.where((r) => r.planPlacement?.isPlaced != true).toList();
    if (unplaced.isEmpty) return;

    double cursorX = 0.0;
    double cursorY = 0.0;
    if (alreadyPlaced.isNotEmpty) {
      double maxX = double.negativeInfinity;
      double minY = double.infinity;
      for (final g in alreadyPlaced) {
        for (final p in g.outerCorners) {
          if (p.x.isFinite && p.x > maxX) maxX = p.x;
          if (p.y.isFinite && p.y < minY) minY = p.y;
        }
      }
      if (maxX.isFinite) cursorX = maxX + 0.8;
      if (minY.isFinite) cursorY = minY;
    }

    const perRow = 3;
    const gap = 0.45;
    double rowMaxH = 0.0;
    final placements = <String, RoomPlanPlacement>{};
    final rowStartX = cursorX;
    final now = DateTime.now().millisecondsSinceEpoch;

    for (int i = 0; i < unplaced.length; i++) {
      final r = unplaced[i];
      final sz = _estimateRoomSize(r);
      final w = sz.width.isFinite ? sz.width : 4.0;
      final h = sz.height.isFinite ? sz.height : 3.5;
      final rawCx = cursorX + w / 2.0;
      final rawCy = cursorY + h / 2.0;
      final cx = _snapVal(rawCx.isFinite ? rawCx : 0.0, _gridStepM);
      final cy = _snapVal(rawCy.isFinite ? rawCy : 0.0, _gridStepM);
      final prevRot = r.planPlacement?.rotationDeg ?? 0.0;
      placements[r.id] = RoomPlanPlacement(
        xM: cx,
        yM: cy,
        rotationDeg: prevRot.isFinite ? prevRot : 0.0,
        isPlaced: true,
      );
      cursorX += w + gap;
      if (h > rowMaxH) rowMaxH = h;
      if ((i + 1) % perRow == 0) {
        cursorX = rowStartX;
        cursorY += rowMaxH + gap;
        rowMaxH = 0.0;
      }
    }

    widget.onChangeInternalData(
      widget.internalData.copyWith(
        floors: widget.internalData.floors.isEmpty
            ? [activeFloor]
            : widget.internalData.floors,
        activeFloorId: activeFloor.id,
        activeRoomId: unplaced.first.id,
        rooms: widget.internalData.rooms.map((r) {
          final pl = placements[r.id];
          return pl != null
              ? r.copyWith(
                  floorId: activeFloor.id,
                  planPlacement: pl,
                  updatedAtMillis: now,
                )
              : r;
        }).toList(),
      ),
    );
    setState(() {
      _selectedRoomId = unplaced.first.id;
      _quoteToolActive = false;
      _quoteStartWorld = null;
      _quotePreviewWorld = null;
      _zoom = 1.0;
      _panOffset = Offset.zero;
    });
  }

  void _placeOrSelectRoom(InternalRoom room) {
    final activeFloor = _activeFloor;
    if (room.planPlacement?.isPlaced == true) {
      widget.onChangeInternalData(
        widget.internalData.copyWith(
          activeFloorId: activeFloor.id,
          activeRoomId: room.id,
        ),
      );
      setState(() {
        _selectedRoomId = room.id;
        _quoteToolActive = false;
        _quoteStartWorld = null;
        _quotePreviewWorld = null;
      });
      return;
    }
    if (widget.isClosed) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Progetto chiuso: premi "Riapri" per inserire il vano.'),
        ),
      );
      return;
    }
    final floorRooms = _roomsForFloor(activeFloor);
    final existing = floorRooms
        .where((r) => r.planPlacement?.isPlaced == true)
        .map((r) => _buildRoomGeom(r, r.planPlacement!))
        .toList();
    final sz = _estimateRoomSize(room);
    final w = sz.width.isFinite ? sz.width : 4.0;
    final h = sz.height.isFinite ? sz.height : 3.5;
    double x = w / 2.0;
    double y = h / 2.0;
    if (existing.isNotEmpty) {
      double maxX = double.negativeInfinity;
      double sumY = 0.0;
      int validY = 0;
      for (final g in existing) {
        if (g.center.y.isFinite) {
          sumY += g.center.y;
          validY++;
        }
        for (final p in g.outerCorners) {
          if (p.x.isFinite && p.x > maxX) maxX = p.x;
        }
      }
      if (maxX.isFinite) x = maxX + w / 2.0 + 0.5;
      if (validY > 0) y = sumY / validY;
    }
    final nextPlacement = RoomPlanPlacement(
      xM: _snapVal(x.isFinite ? x : 0.0, _gridStepM),
      yM: _snapVal(y.isFinite ? y : 0.0, _gridStepM),
      rotationDeg: 0.0,
      isPlaced: true,
    );
    final now = DateTime.now().millisecondsSinceEpoch;
    widget.onChangeInternalData(
      widget.internalData.copyWith(
        floors: widget.internalData.floors.isEmpty
            ? [activeFloor]
            : widget.internalData.floors,
        activeFloorId: activeFloor.id,
        activeRoomId: room.id,
        rooms: widget.internalData.rooms
            .map((r) => r.id == room.id
                ? r.copyWith(
                    floorId: activeFloor.id,
                    planPlacement: nextPlacement,
                    updatedAtMillis: now,
                  )
                : r)
            .toList(),
      ),
    );
    setState(() {
      _selectedRoomId = room.id;
      _quoteToolActive = false;
      _quoteStartWorld = null;
      _quotePreviewWorld = null;
      if (existing.isEmpty) {
        _zoom = 1.0;
        _panOffset = Offset.zero;
      }
    });
  }

  void _rotateRoomBy(InternalRoom room, double deltaDeg) {
    if (widget.isClosed) return;
    final pl = room.planPlacement;
    if (pl == null) return;
    double raw = ((pl.rotationDeg + deltaDeg) % 360.0 + 360.0) % 360.0;
    for (final ortho in [0.0, 90.0, 180.0, 270.0, 360.0]) {
      if ((raw - ortho).abs() < 3.0) {
        raw = ortho % 360.0;
        break;
      }
    }
    final now = DateTime.now().millisecondsSinceEpoch;
    widget.onChangeInternalData(
      widget.internalData.copyWith(
        rooms: widget.internalData.rooms
            .map((r) => r.id == room.id
                ? r.copyWith(
                    planPlacement: pl.copyWith(rotationDeg: raw),
                    updatedAtMillis: now,
                  )
                : r)
            .toList(),
      ),
    );
  }

  Future<void> _editRoomPlacementDialog(InternalRoom room) async {
    if (widget.isClosed) return;
    final pl = room.planPlacement;
    if (pl == null) return;
    final xCtrl = TextEditingController(text: pl.xM.toStringAsFixed(2));
    final yCtrl = TextEditingController(text: pl.yM.toStringAsFixed(2));
    final rotCtrl =
        TextEditingController(text: pl.rotationDeg.toStringAsFixed(1));
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text('Posizione · ${room.name}'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            TextField(
              controller: xCtrl,
              keyboardType: const TextInputType.numberWithOptions(
                  decimal: true, signed: true),
              decoration: const InputDecoration(
                labelText: 'Coordinata X (m)',
                isDense: true,
                border: OutlineInputBorder(),
              ),
            ),
            const SizedBox(height: 8),
            TextField(
              controller: yCtrl,
              keyboardType: const TextInputType.numberWithOptions(
                  decimal: true, signed: true),
              decoration: const InputDecoration(
                labelText: 'Coordinata Y (m)',
                isDense: true,
                border: OutlineInputBorder(),
              ),
            ),
            const SizedBox(height: 8),
            TextField(
              controller: rotCtrl,
              keyboardType: const TextInputType.numberWithOptions(
                  decimal: true, signed: true),
              decoration: const InputDecoration(
                labelText: 'Rotazione (°)',
                isDense: true,
                border: OutlineInputBorder(),
              ),
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: const Text('Annulla'),
          ),
          FilledButton(
            style: FilledButton.styleFrom(
                backgroundColor: const Color(0xFFE30613)),
            onPressed: () => Navigator.of(ctx).pop(true),
            child: const Text('Applica'),
          ),
        ],
      ),
    );
    final nextX = double.tryParse(xCtrl.text.trim().replaceAll(',', '.'));
    final nextY = double.tryParse(yCtrl.text.trim().replaceAll(',', '.'));
    final nextRotRaw =
        double.tryParse(rotCtrl.text.trim().replaceAll(',', '.'));
    xCtrl.dispose();
    yCtrl.dispose();
    rotCtrl.dispose();
    if (ok != true || !mounted) return;
    final normRot = nextRotRaw != null
        ? (((nextRotRaw % 360.0) + 360.0) % 360.0)
        : pl.rotationDeg;
    final now = DateTime.now().millisecondsSinceEpoch;
    widget.onChangeInternalData(
      widget.internalData.copyWith(
        rooms: widget.internalData.rooms
            .map((r) => r.id == room.id
                ? r.copyWith(
                    planPlacement: pl.copyWith(
                      xM: nextX ?? pl.xM,
                      yM: nextY ?? pl.yM,
                      rotationDeg: normRot,
                    ),
                    updatedAtMillis: now,
                  )
                : r)
            .toList(),
      ),
    );
  }

  void _rotateWholeFloor(double deltaDeg) {
    if (widget.isClosed) return;
    final floorRooms = widget.internalData.rooms
        .where((r) =>
            r.floorId == _activeFloor.id && r.planPlacement?.isPlaced == true)
        .toList();
    if (floorRooms.isEmpty) return;
    final cx = floorRooms.fold<double>(
            0, (s, r) => s + r.planPlacement!.xM) /
        floorRooms.length;
    final cy = floorRooms.fold<double>(
            0, (s, r) => s + r.planPlacement!.yM) /
        floorRooms.length;
    final rad = deltaDeg * math.pi / 180.0;
    final cosA = math.cos(rad);
    final sinA = math.sin(rad);
    final now = DateTime.now().millisecondsSinceEpoch;

    widget.onChangeInternalData(
      widget.internalData.copyWith(
        rooms: widget.internalData.rooms.map((r) {
          if (r.floorId != _activeFloor.id || r.planPlacement?.isPlaced != true) {
            return r;
          }
          final pl = r.planPlacement!;
          final rx = pl.xM - cx;
          final ry = pl.yM - cy;
          final nx = cx + rx * cosA - ry * sinA;
          final ny = cy + rx * sinA + ry * cosA;
          final nRot = ((pl.rotationDeg + deltaDeg) % 360.0 + 360.0) % 360.0;
          return r.copyWith(
            planPlacement: pl.copyWith(xM: nx, yM: ny, rotationDeg: nRot),
            updatedAtMillis: now,
          );
        }).toList(),
      ),
    );
  }

  ({double scale, double offsetX, double offsetY}) _computeView(
    List<_FloorRoomGeom> geoms,
    Size size,
  ) {
    if (_dragStartTf != null && (_draggingRoomId != null || _isDraggingFloor)) {
      return _dragStartTf!;
    }
    if (geoms.isEmpty) {
      return (
        scale: 35.0 * _zoom,
        offsetX: size.width / 2 + _panOffset.dx,
        offsetY: size.height / 2 + _panOffset.dy,
      );
    }
    double minX = double.infinity, maxX = double.negativeInfinity;
    double minY = double.infinity, maxY = double.negativeInfinity;
    for (final g in geoms) {
      for (final p in g.outerCorners) {
        if (p.x < minX) minX = p.x;
        if (p.x > maxX) maxX = p.x;
        if (p.y < minY) minY = p.y;
        if (p.y > maxY) maxY = p.y;
      }
    }
    for (final q in _floorQuotes) {
      if (q.x1M < minX) minX = q.x1M;
      if (q.x1M > maxX) maxX = q.x1M;
      if (q.y1M < minY) minY = q.y1M;
      if (q.y1M > maxY) maxY = q.y1M;
      if (q.x2M < minX) minX = q.x2M;
      if (q.x2M > maxX) maxX = q.x2M;
      if (q.y2M < minY) minY = q.y2M;
      if (q.y2M > maxY) maxY = q.y2M;
    }
    if (!minX.isFinite || !minY.isFinite || !maxX.isFinite || !maxY.isFinite) {
      return (
        scale: 35.0 * _zoom,
        offsetX: size.width / 2 + _panOffset.dx,
        offsetY: size.height / 2 + _panOffset.dy,
      );
    }
    final spanW = math.max(2.5, maxX - minX);
    final spanH = math.max(2.5, maxY - minY);
    final fit = math.min((size.width - 76) / spanW, (size.height - 76) / spanH);
    final scale = math.max(12.0, fit) * _zoom;
    return (
      scale: scale,
      offsetX: size.width / 2 - ((minX + maxX) / 2) * scale + _panOffset.dx,
      offsetY: size.height / 2 - ((minY + maxY) / 2) * scale + _panOffset.dy,
    );
  }

  _SnapResult _computeRoomSnap(
    _FloorRoomGeom movedGeom,
    List<_FloorRoomGeom> others,
    double scale,
  ) {
    if (!_snapEnabled) return const _SnapResult();
    // Zoom-adaptive magnetic tolerance (~14px in world meters, clamped nicely)
    final tol = (16.0 / math.max(10.0, scale)).clamp(0.08, 0.35);

    // 1. Porta <-> Porta (shared partition thickness)
    double bestDoor = tol;
    _SnapResult? doorSnap;
    for (final d1 in movedGeom.doorAnchors) {
      for (final og in others) {
        for (final d2 in og.doorAnchors) {
          final dot = d1.outVec.x * d2.outVec.x + d1.outVec.y * d2.outVec.y;
          if (dot < -0.85) {
            final sharedT = math.max(d1.wallThicknessM, d2.wallThicknessM);
            final targetPos = Point2D(
              d2.midInner.x + d2.outVec.x * sharedT,
              d2.midInner.y + d2.outVec.y * sharedT,
            );
            final dist = math.sqrt(math.pow(d1.midInner.x - targetPos.x, 2) +
                math.pow(d1.midInner.y - targetPos.y, 2));
            if (dist < bestDoor) {
              bestDoor = dist;
              doorSnap = _SnapResult(
                adjX: targetPos.x - d1.midInner.x,
                adjY: targetPos.y - d1.midInner.y,
                indicator: (pt: targetPos, label: 'Porta ↔ Porta'),
              );
            }
          }
        }
      }
    }
    if (doorSnap != null) return doorSnap;

    // 2. Wall line overlap (outer<->outer or inner<->inner, collinear + endpoint slide snap)
    double bestWall = tol;
    _SnapResult? wallSnap;
    for (final f1 in movedGeom.frames) {
      for (final og in others) {
        for (final f2 in og.frames) {
          final cross = (f1.ux * f2.uy - f1.uy * f2.ux).abs();
          if (cross > 0.08) continue; // ~4.5 degrees tolerance
          final nx = -f2.uy;
          final ny = f2.ux;

          for (final pair in [
            (
              a1: f1.outerA,
              b1: f1.outerB,
              a2: f2.outerA,
              b2: f2.outerB,
              lbl: 'Linea esterna ↔ Muro'
            ),
            (
              a1: f1.innerA,
              b1: f1.innerB,
              a2: f2.innerA,
              b2: f2.innerB,
              lbl: 'Linea interna ↔ Muro'
            ),
          ]) {
            final perp = (pair.a1.x - pair.a2.x) * nx +
                (pair.a1.y - pair.a2.y) * ny;
            if (perp.abs() > bestWall) continue;

            // Check overlap/proximity along tangent axis of f2
            final t1a = (pair.a1.x - pair.a2.x) * f2.ux +
                (pair.a1.y - pair.a2.y) * f2.uy;
            final t1b = (pair.b1.x - pair.a2.x) * f2.ux +
                (pair.b1.y - pair.a2.y) * f2.uy;
            final min1 = math.min(t1a, t1b);
            final max1 = math.max(t1a, t1b);
            final len2 = f2.lengthM;
            final closeAlong = max1 >= -tol && min1 <= len2 + tol;
            if (!closeAlong) continue;

            // Tangent slide snap for corner-to-corner flush alignment along the overlapped wall
            double slideT = 0.0;
            double bestSlide = tol * 0.9;
            for (final v1 in [t1a, t1b]) {
              for (final v2 in [0.0, len2]) {
                final diff = v2 - v1;
                if (diff.abs() < bestSlide) {
                  bestSlide = diff.abs();
                  slideT = diff;
                }
              }
            }

            final adjX = -perp * nx + slideT * f2.ux;
            final adjY = -perp * ny + slideT * f2.uy;
            final snappedA = Point2D(pair.a1.x + adjX, pair.a1.y + adjY);
            final snappedB = Point2D(pair.b1.x + adjX, pair.b1.y + adjY);
            final guideMid = Point2D(
              (snappedA.x + snappedB.x) / 2.0,
              (snappedA.y + snappedB.y) / 2.0,
            );
            bestWall = perp.abs();
            wallSnap = _SnapResult(
              adjX: adjX,
              adjY: adjY,
              guide: (a: snappedA, b: snappedB),
              indicator: (
                pt: guideMid,
                label: slideT.abs() > 1e-4
                    ? '${pair.lbl} + spigolo'
                    : pair.lbl
              ),
            );
          }
        }
      }
    }
    if (wallSnap != null) return wallSnap;

    // 3. Corner <-> Corner (outer or inner)
    double bestCorner = tol;
    _SnapResult? cornerSnap;
    for (final og in others) {
      for (final c1 in [...movedGeom.outerCorners, ...movedGeom.innerVerts]) {
        for (final c2 in [...og.outerCorners, ...og.innerVerts]) {
          final dist =
              math.sqrt(math.pow(c1.x - c2.x, 2) + math.pow(c1.y - c2.y, 2));
          if (dist < bestCorner) {
            bestCorner = dist;
            cornerSnap = _SnapResult(
              adjX: c2.x - c1.x,
              adjY: c2.y - c1.y,
              indicator: (pt: c2, label: 'Spigolo ↔ Spigolo'),
            );
          }
        }
      }
    }
    if (cornerSnap != null) return cornerSnap;

    // 4. Magnetic grid fallback (snap reference outer corner to active grid step)
    if (movedGeom.outerCorners.isNotEmpty) {
      final ref = movedGeom.outerCorners.first;
      final gx = _snapVal(ref.x, _gridStepM);
      final gy = _snapVal(ref.y, _gridStepM);
      return _SnapResult(
        adjX: gx - ref.x,
        adjY: gy - ref.y,
        indicator: (
          pt: Point2D(gx, gy),
          label: 'Griglia ${(_gridStepM * 100).round()} cm'
        ),
      );
    }

    return const _SnapResult();
  }

  ({Point2D pt, String? label}) _snapWorldPoint(
    Point2D rawWorld,
    List<_FloorRoomGeom> geoms,
    double scale,
  ) {
    if (!_snapEnabled) return (pt: rawWorld, label: null);
    final tol = (20.0 / math.max(10.0, scale)).clamp(0.10, 0.45);
    double bestDist = tol;
    Point2D? bestPt;
    String? bestLbl;

    for (final g in geoms) {
      for (final c in g.outerCorners) {
        final d = math.sqrt(
            math.pow(rawWorld.x - c.x, 2) + math.pow(rawWorld.y - c.y, 2));
        if (d < bestDist) {
          bestDist = d;
          bestPt = c;
          bestLbl = 'Spigolo esterno';
        }
      }
      for (final c in g.innerVerts) {
        final d = math.sqrt(
            math.pow(rawWorld.x - c.x, 2) + math.pow(rawWorld.y - c.y, 2));
        if (d < bestDist) {
          bestDist = d;
          bestPt = c;
          bestLbl = 'Spigolo interno';
        }
      }
      for (final f in g.frames) {
        final mid = Point2D(
            (f.outerA.x + f.outerB.x) / 2.0, (f.outerA.y + f.outerB.y) / 2.0);
        final d = math.sqrt(
            math.pow(rawWorld.x - mid.x, 2) + math.pow(rawWorld.y - mid.y, 2));
        if (d < bestDist) {
          bestDist = d;
          bestPt = mid;
          bestLbl = 'Mezzeria muro';
        }
      }
    }
    if (bestPt != null) return (pt: bestPt, label: bestLbl);

    final gx = _snapVal(rawWorld.x, _gridStepM);
    final gy = _snapVal(rawWorld.y, _gridStepM);
    return (
      pt: Point2D(gx, gy),
      label: 'Griglia ${(_gridStepM * 100).round()} cm'
    );
  }

  void _commitQuote(Point2D p1, Point2D p2) {
    final len = math.sqrt(math.pow(p2.x - p1.x, 2) + math.pow(p2.y - p1.y, 2));
    if (len < 0.05) {
      setState(() {
        _quoteStartWorld = null;
        _quotePreviewWorld = null;
      });
      return;
    }
    final newQuote = FloorPlanQuote(
      id: makeInternalId('quote'),
      floorId: _activeFloor.id,
      x1M: p1.x,
      y1M: p1.y,
      x2M: p2.x,
      y2M: p2.y,
      timestampMillis: DateTime.now().millisecondsSinceEpoch,
    );
    widget.onChangeInternalData(
      widget.internalData.copyWith(
        quotes: [...widget.internalData.quotes, newQuote],
      ),
    );
    setState(() {
      _quoteStartWorld = null;
      _quotePreviewWorld = null;
      _snapIndicator = null;
    });
  }

  Future<void> _editQuoteLabel(FloorPlanQuote q) async {
    if (widget.isClosed) return;
    final ctrl = TextEditingController(text: q.labelOverride ?? '');
    final action = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Modifica quota'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'Misura calcolata: ${q.distanceM.toStringAsFixed(3)} m',
              style: const TextStyle(
                fontFamily: 'monospace',
                fontWeight: FontWeight.w700,
                fontSize: 12.5,
              ),
            ),
            const SizedBox(height: 10),
            TextField(
              controller: ctrl,
              autofocus: true,
              decoration: const InputDecoration(
                labelText: 'Testo personalizzato (opzionale)',
                hintText: 'Lascia vuoto per mostrare la misura in m',
                border: OutlineInputBorder(),
                isDense: true,
              ),
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop('DELETE'),
            child: const Text('Elimina',
                style: TextStyle(color: Color(0xFFDC2626))),
          ),
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(),
            child: const Text('Annulla'),
          ),
          FilledButton(
            style:
                FilledButton.styleFrom(backgroundColor: const Color(0xFFE30613)),
            onPressed: () => Navigator.of(ctx).pop('SAVE'),
            child: const Text('Salva'),
          ),
        ],
      ),
    );
    final customText = ctrl.text.trim();
    ctrl.dispose();
    if (action == null || !mounted) return;
    if (action == 'DELETE') {
      widget.onChangeInternalData(
        widget.internalData.copyWith(
          quotes: widget.internalData.quotes.where((e) => e.id != q.id).toList(),
        ),
      );
      return;
    }
    widget.onChangeInternalData(
      widget.internalData.copyWith(
        quotes: widget.internalData.quotes
            .map((e) => e.id == q.id
                ? (customText.isEmpty
                    ? e.copyWith(clearLabelOverride: true)
                    : e.copyWith(labelOverride: customText))
                : e)
            .toList(),
      ),
    );
  }

  InternalRoom? _findRoomById(String id) {
    for (final r in widget.internalData.rooms) {
      if (r.id == id) return r;
    }
    return null;
  }

  void _onScaleStart(
    ScaleStartDetails details,
    List<_FloorRoomGeom> placedGeoms,
    List<_FloorRoomGeom> underlayGeoms,
    ({double scale, double offsetX, double offsetY}) tf,
  ) {
    _dragStartFocal = details.localFocalPoint;
    _dragStartZoom = _zoom;
    _dragStartPanOffset = _panOffset;
    _dragStartTf = tf;
    _isPinching = details.pointerCount >= 2;
    _quoteDragged = false;
    _quoteDragOrigin = null;

    if (_isPinching) {
      _draggingRoomId = null;
      _isDraggingFloor = false;
      return;
    }

    final rawWorld = Point2D(
      (details.localFocalPoint.dx - tf.offsetX) / tf.scale,
      (details.localFocalPoint.dy - tf.offsetY) / tf.scale,
    );

    if (_quoteToolActive && !widget.isClosed) {
      final snapped =
          _snapWorldPoint(rawWorld, [...placedGeoms, ...underlayGeoms], tf.scale);
      _quoteDragOrigin = snapped.pt;
      setState(() {
        if (_quoteStartWorld != null) {
          _quotePreviewWorld = snapped.pt;
        }
        _snapIndicator =
            snapped.label != null ? (pt: snapped.pt, label: snapped.label!) : null;
      });
      return;
    }

    if (_moveWholeFloor && !widget.isClosed) {
      setState(() => _isDraggingFloor = true);
      return;
    }

    String? hitId;
    for (final g in placedGeoms.reversed) {
      if (_pointInPoly(rawWorld, g.outerCorners)) {
        hitId = g.room.id;
        break;
      }
    }
    if (hitId != null && !widget.isClosed) {
      final room = _findRoomById(hitId);
      _dragStartPlacement = room?.planPlacement;
      if (room == null) hitId = null;
    } else {
      _dragStartPlacement = null;
    }
    setState(() {
      _draggingRoomId = hitId;
      if (hitId != null) _selectedRoomId = hitId;
    });
  }

  void _onScaleUpdate(
    ScaleUpdateDetails details,
    List<_FloorRoomGeom> placedGeoms,
    List<_FloorRoomGeom> underlayGeoms,
  ) {
    final startTf = _dragStartTf;
    if (startTf == null || _dragStartFocal == null) return;

    // Two-finger pinch zoom + pan
    if (details.pointerCount >= 2 || _isPinching) {
      _isPinching = true;
      final nextZoom = (_dragStartZoom * details.scale).clamp(0.3, 8.0).toDouble();
      final deltaFocal = details.localFocalPoint - _dragStartFocal!;
      setState(() {
        _zoom = nextZoom;
        _panOffset = _dragStartPanOffset + deltaFocal;
        _draggingRoomId = null;
        _isDraggingFloor = false;
      });
      return;
    }

    final deltaPx = details.localFocalPoint - _dragStartFocal!;
    final dxM = deltaPx.dx / startTf.scale;
    final dyM = deltaPx.dy / startTf.scale;

    // Quote live drag preview
    if (_quoteToolActive &&
        !widget.isClosed &&
        (_quoteStartWorld != null || _quoteDragOrigin != null)) {
      if (deltaPx.distance > 12) {
        _quoteDragged = true;
        _quoteStartWorld ??= _quoteDragOrigin;
      }
      if (!_quoteDragged && _quoteStartWorld == null) return;
      final rawWorld = Point2D(
        (details.localFocalPoint.dx - startTf.offsetX) / startTf.scale,
        (details.localFocalPoint.dy - startTf.offsetY) / startTf.scale,
      );
      final snapped = _snapWorldPoint(
          rawWorld, [...placedGeoms, ...underlayGeoms], startTf.scale);
      setState(() {
        _quotePreviewWorld = snapped.pt;
        _snapIndicator =
            snapped.label != null ? (pt: snapped.pt, label: snapped.label!) : null;
      });
      return;
    }

    // Whole floor drag
    if (_isDraggingFloor && _moveWholeFloor && !widget.isClosed) {
      double snapDx = dxM;
      double snapDy = dyM;
      ({Point2D pt, String label})? ind;

      if (_snapEnabled && underlayGeoms.isNotEmpty) {
        final candPts = <Point2D>[];
        for (final g in placedGeoms) {
          if (g.room.isStairwell) candPts.addAll(g.outerCorners);
        }
        if (candPts.isEmpty) {
          for (final g in placedGeoms) {
            candPts.addAll(g.outerCorners);
          }
        }
        final targetPts = <Point2D>[];
        for (final ug in underlayGeoms) {
          if (ug.room.isStairwell) targetPts.addAll(ug.outerCorners);
        }
        if (targetPts.isEmpty) {
          for (final ug in underlayGeoms) {
            targetPts.addAll(ug.outerCorners);
          }
        }
        double bestDist = 0.25;
        for (final a in candPts) {
          final moved = Point2D(a.x + dxM, a.y + dyM);
          for (final b in targetPts) {
            final d = math.sqrt(
                math.pow(moved.x - b.x, 2) + math.pow(moved.y - b.y, 2));
            if (d < bestDist) {
              bestDist = d;
              snapDx = dxM + (b.x - moved.x);
              snapDy = dyM + (b.y - moved.y);
              ind = (pt: b, label: 'Allineamento verticale (Vano scale)');
            }
          }
        }
      }
      _dragStartFocal = details.localFocalPoint;
      setState(() {
        _snapIndicator = ind;
        _collinearGuide = null;
      });
      widget.onChangeInternalData(
        widget.internalData.copyWith(
          rooms: widget.internalData.rooms.map((r) {
            if (r.floorId != _activeFloor.id ||
                r.planPlacement?.isPlaced != true) {
              return r;
            }
            final pl = r.planPlacement!;
            return r.copyWith(
              planPlacement: pl.copyWith(xM: pl.xM + snapDx, yM: pl.yM + snapDy),
            );
          }).toList(),
        ),
      );
      return;
    }

    // Single room drag with absolute start placement (zero drift!) + magnetic snap
    if (_draggingRoomId != null &&
        _dragStartPlacement != null &&
        !widget.isClosed) {
      final movingRoom = _findRoomById(_draggingRoomId!);
      if (movingRoom == null) return;
      final candidatePl = _dragStartPlacement!.copyWith(
        xM: _dragStartPlacement!.xM + dxM,
        yM: _dragStartPlacement!.yM + dyM,
      );
      final movedGeom = _buildRoomGeom(movingRoom, candidatePl);
      final others = [
        ...placedGeoms.where((g) => g.room.id != movingRoom.id),
        ...underlayGeoms,
      ];
      final snap = _computeRoomSnap(movedGeom, others, startTf.scale);

      setState(() {
        _snapIndicator = snap.indicator;
        _collinearGuide = snap.guide;
      });
      widget.onChangeInternalData(
        widget.internalData.copyWith(
          rooms: widget.internalData.rooms.map((r) {
            if (r.id == movingRoom.id) {
              return r.copyWith(
                planPlacement: candidatePl.copyWith(
                  xM: candidatePl.xM + snap.adjX,
                  yM: candidatePl.yM + snap.adjY,
                ),
              );
            }
            return r;
          }).toList(),
        ),
      );
      return;
    }

    // Canvas pan
    setState(() => _panOffset = _dragStartPanOffset + deltaPx);
  }

  void _onScaleEnd() {
    if (_quoteToolActive &&
        !widget.isClosed &&
        _quoteDragged &&
        _quoteStartWorld != null &&
        _quotePreviewWorld != null) {
      _commitQuote(_quoteStartWorld!, _quotePreviewWorld!);
    }
    setState(() {
      _draggingRoomId = null;
      _dragStartPlacement = null;
      _dragStartFocal = null;
      _dragStartTf = null;
      _isDraggingFloor = false;
      _isPinching = false;
      _quoteDragOrigin = null;
      _quoteDragged = false;
      _collinearGuide = null;
      if (!_quoteToolActive) _snapIndicator = null;
    });
  }

  void _onCanvasTapUp(
    TapUpDetails details,
    List<_FloorRoomGeom> placedGeoms,
    List<_FloorRoomGeom> underlayGeoms,
    ({double scale, double offsetX, double offsetY}) tf,
  ) {
    if (!_quoteToolActive || widget.isClosed) return;
    final rawWorld = Point2D(
      (details.localPosition.dx - tf.offsetX) / tf.scale,
      (details.localPosition.dy - tf.offsetY) / tf.scale,
    );
    final snapped = _snapWorldPoint(
        rawWorld, [...placedGeoms, ...underlayGeoms], tf.scale);
    if (_quoteStartWorld == null) {
      setState(() {
        _quoteStartWorld = snapped.pt;
        _quotePreviewWorld = snapped.pt;
        _snapIndicator =
            snapped.label != null ? (pt: snapped.pt, label: snapped.label!) : null;
      });
    } else {
      _commitQuote(_quoteStartWorld!, snapped.pt);
    }
  }

  void _cycleGridStep() {
    final idx = _gridSteps.indexOf(_gridStepM);
    setState(() => _gridStepM = _gridSteps[(idx + 1) % _gridSteps.length]);
  }

  @override
  Widget build(BuildContext context) {
    final floors = _sortedFloors;
    final activeFloor = _activeFloor;
    final underlayFloor = _showUnderlay ? _underlayFloor : null;

    final floorRooms = _roomsForFloor(activeFloor);
    final placedGeoms = floorRooms
        .where((r) => r.planPlacement?.isPlaced == true)
        .map((r) => _buildRoomGeom(r, r.planPlacement!))
        .toList();
    final unplacedCount =
        floorRooms.where((r) => r.planPlacement?.isPlaced != true).length;

    final underlayGeoms = underlayFloor == null
        ? <_FloorRoomGeom>[]
        : widget.internalData.rooms
            .where((r) =>
                r.floorId == underlayFloor.id &&
                r.planPlacement?.isPlaced == true)
            .map((r) => _buildRoomGeom(r, r.planPlacement!))
            .toList();

    final selectedRoom = floorRooms.cast<InternalRoom?>().firstWhere(
          (r) => r?.id == _selectedRoomId,
          orElse: () => null,
        );
    final quotes = _floorQuotes;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (widget.isClosed) ...[
          Container(
            margin: const EdgeInsets.only(bottom: 8),
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
            decoration: BoxDecoration(
              color: const Color(0xFFDC2626).withAlpha(24),
              borderRadius: BorderRadius.circular(12),
              border:
                  Border.all(color: const Color(0xFFDC2626).withAlpha(130)),
            ),
            child: Row(
              children: [
                const Icon(Icons.lock_outline,
                    size: 18, color: Color(0xFFDC2626)),
                const SizedBox(width: 8),
                const Expanded(
                  child: Text(
                    'Progetto chiuso (sola lettura). Riaprilo per spostare vani, quote e piani.',
                    style: TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.w700,
                      color: Color(0xFFDC2626),
                    ),
                  ),
                ),
                if (widget.onUnlockProject != null) ...[
                  const SizedBox(width: 8),
                  FilledButton.icon(
                    style: FilledButton.styleFrom(
                      backgroundColor: const Color(0xFFDC2626),
                      padding: const EdgeInsets.symmetric(
                          horizontal: 10, vertical: 6),
                      minimumSize: Size.zero,
                    ),
                    onPressed: widget.onUnlockProject,
                    icon: const Icon(Icons.lock_open, size: 15),
                    label:
                        const Text('Riapri', style: TextStyle(fontSize: 12)),
                  ),
                ],
              ],
            ),
          ),
        ],
        // Top Floor Selector + Magnetic Controls + Quote Tool + Export DXF
        Card(
          margin: EdgeInsets.zero,
          child: Padding(
            padding: const EdgeInsets.all(10),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  children: [
                    Expanded(
                      child: InputDecorator(
                        decoration: const InputDecoration(
                          labelText: 'Piano attivo',
                          isDense: true,
                          border: OutlineInputBorder(),
                          contentPadding:
                              EdgeInsets.symmetric(horizontal: 12, vertical: 4),
                        ),
                        child: DropdownButtonHideUnderline(
                          child: DropdownButton<String>(
                            value: activeFloor.id,
                            isExpanded: true,
                            isDense: true,
                            items: floors
                                .map((f) => DropdownMenuItem(
                                      value: f.id,
                                      child: Text(f.name),
                                    ))
                                .toList(),
                            onChanged: (id) {
                              if (id != null) {
                                widget.onChangeInternalData(
                                  widget.internalData
                                      .copyWith(activeFloorId: id),
                                );
                                setState(() {
                                  _selectedRoomId = null;
                                  _quoteStartWorld = null;
                                  _quotePreviewWorld = null;
                                });
                              }
                            },
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(width: 6),
                    IconButton(
                      onPressed: widget.isClosed ? null : _renameFloor,
                      icon: const Icon(Icons.edit_outlined),
                      tooltip: 'Rinomina piano',
                    ),
                    FilledButton.tonal(
                      onPressed: widget.isClosed ? null : _addFloor,
                      child: const Text('+ Piano'),
                    ),
                  ],
                ),
                const SizedBox(height: 8),
                Wrap(
                  spacing: 6,
                  runSpacing: 6,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    FilterChip(
                      avatar: const Icon(Icons.bolt, size: 15),
                      label: const Text('Calamita'),
                      selected: _snapEnabled,
                      onSelected: (v) => setState(() => _snapEnabled = v),
                    ),
                    ActionChip(
                      avatar: const Icon(Icons.grid_4x4, size: 15),
                      label: Text('Griglia ${(_gridStepM * 100).round()} cm'),
                      onPressed: _cycleGridStep,
                    ),
                    FilterChip(
                      avatar: Icon(
                        Icons.straighten,
                        size: 15,
                        color: _quoteToolActive
                            ? const Color(0xFFE30613)
                            : null,
                      ),
                      label: const Text('Quota'),
                      selected: _quoteToolActive,
                      onSelected: widget.isClosed
                          ? null
                          : (v) => setState(() {
                                _quoteToolActive = v;
                                _moveWholeFloor = false;
                                _quoteStartWorld = null;
                                _quotePreviewWorld = null;
                                _snapIndicator = null;
                              }),
                    ),
                    FilterChip(
                      label: const Text('Misure lati'),
                      selected: _showWallLengths,
                      onSelected: (v) => setState(() => _showWallLengths = v),
                    ),
                    if (_underlayFloor != null)
                      FilterChip(
                        label: Text('Sotto: ${_underlayFloor!.name}'),
                        selected: _showUnderlay,
                        onSelected: (v) => setState(() => _showUnderlay = v),
                      ),
                    FilterChip(
                      avatar: const Icon(Icons.open_with, size: 15),
                      label: const Text('Intero piano'),
                      selected: _moveWholeFloor,
                      onSelected: widget.isClosed
                          ? null
                          : (v) => setState(() {
                                _moveWholeFloor = v;
                                if (v) {
                                  _quoteToolActive = false;
                                  _quoteStartWorld = null;
                                  _quotePreviewWorld = null;
                                }
                              }),
                    ),
                    FilledButton.icon(
                      style: FilledButton.styleFrom(
                          backgroundColor: const Color(0xFFE30613)),
                      onPressed: widget.onExportDxf,
                      icon: const Icon(Icons.download, size: 16),
                      label: const Text('DXF'),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
        const SizedBox(height: 8),

        // Room tray + Insert all + Add new room (wrapped so every button/room stays visible)
        Card(
          margin: EdgeInsets.zero,
          child: Padding(
            padding: const EdgeInsets.all(10),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Wrap(
                  spacing: 6,
                  runSpacing: 6,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    if (unplacedCount > 0)
                      FilledButton.icon(
                        style: FilledButton.styleFrom(
                          backgroundColor: widget.isClosed
                              ? Colors.grey
                              : const Color(0xFF16A34A),
                          padding: const EdgeInsets.symmetric(
                              horizontal: 12, vertical: 8),
                          tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                        ),
                        onPressed:
                            widget.isClosed ? null : _insertAllRoomsOnFloor,
                        icon: const Icon(Icons.playlist_add_check, size: 17),
                        label: Text('Inserisci tutti ($unplacedCount)'),
                      )
                    else if (floorRooms.isNotEmpty)
                      Container(
                        padding: const EdgeInsets.symmetric(
                            horizontal: 10, vertical: 6),
                        decoration: BoxDecoration(
                          color: const Color(0xFF16A34A).withAlpha(24),
                          borderRadius: BorderRadius.circular(8),
                          border: Border.all(
                            color: const Color(0xFF16A34A).withAlpha(90),
                          ),
                        ),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            const Icon(Icons.check_circle,
                                size: 15, color: Color(0xFF16A34A)),
                            const SizedBox(width: 5),
                            Text(
                              'Tutti inseriti (${floorRooms.length})',
                              style: const TextStyle(
                                fontSize: 12,
                                fontWeight: FontWeight.w700,
                                color: Color(0xFF15803D),
                              ),
                            ),
                          ],
                        ),
                      ),
                    if (!widget.isClosed)
                      OutlinedButton.icon(
                        style: OutlinedButton.styleFrom(
                          padding: const EdgeInsets.symmetric(
                              horizontal: 10, vertical: 8),
                          tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                        ),
                        onPressed: _addRoomAndPlace,
                        icon: const Icon(Icons.add_home_outlined,
                            size: 16, color: Color(0xFFE30613)),
                        label: const Text('+ Vano',
                            style: TextStyle(fontWeight: FontWeight.w700)),
                      ),
                  ],
                ),
                if (floorRooms.isNotEmpty) ...[
                  const SizedBox(height: 8),
                  Wrap(
                    spacing: 6,
                    runSpacing: 6,
                    children: floorRooms.map((r) {
                      final isPlaced = r.planPlacement?.isPlaced == true;
                      final isSel =
                          r.id == _selectedRoomId && !_quoteToolActive;
                      return ActionChip(
                        avatar: Icon(
                          isPlaced ? Icons.check_circle : Icons.add_box_outlined,
                          size: 16,
                          color: isSel
                              ? Colors.white
                              : (isPlaced
                                  ? const Color(0xFF16A34A)
                                  : const Color(0xFFE30613)),
                        ),
                        backgroundColor:
                            isSel ? const Color(0xFFE30613) : null,
                        label: Text(
                          r.isStairwell ? '${r.name} (Scale)' : r.name,
                          style: TextStyle(
                            color: isSel ? Colors.white : null,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                        tooltip: isPlaced
                            ? 'Seleziona ${r.name}'
                            : 'Inserisci ${r.name} sulla planimetria',
                        onPressed: () => _placeOrSelectRoom(r),
                      );
                    }).toList(),
                  ),
                ],
              ],
            ),
          ),
        ),
        const SizedBox(height: 8),

        // Contextual instruction banner for Quota mode
        if (_quoteToolActive)
          Container(
            margin: const EdgeInsets.only(bottom: 6),
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
            decoration: BoxDecoration(
              color: widget.isDarkTheme
                  ? const Color(0xFF3E3125)
                  : const Color(0xFFEFE4D4),
              borderRadius: BorderRadius.circular(10),
              border: Border.all(
                color: widget.isDarkTheme
                    ? const Color(0xFFC4A582)
                    : const Color(0xFFC4A582),
              ),
            ),
            child: Row(
              children: [
                const Icon(Icons.straighten,
                    size: 16, color: Color(0xFFE30613)),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    _quoteStartWorld == null
                        ? 'Modalità Quota: tocca o trascina tra 2 punti (calamita su spigoli, mezzeria e griglia).'
                        : 'Ora tocca il 2° punto per completare la quota.',
                    style: const TextStyle(
                        fontSize: 11.5, fontWeight: FontWeight.w700),
                  ),
                ),
                if (_quoteStartWorld != null)
                  TextButton(
                    onPressed: () => setState(() {
                      _quoteStartWorld = null;
                      _quotePreviewWorld = null;
                      _snapIndicator = null;
                    }),
                    child: const Text('Annulla'),
                  ),
              ],
            ),
          ),

        // Assembly CAD Canvas
        AnimatedContainer(
          duration: const Duration(milliseconds: 180),
          height: _canvasExpanded ? 520 : 360,
          child: LayoutBuilder(
            builder: (context, constraints) {
              final size = Size(constraints.maxWidth, constraints.maxHeight);
              final tf = _computeView([...underlayGeoms, ...placedGeoms], size);
              return Container(
                decoration: BoxDecoration(
                  color: widget.isDarkTheme
                      ? const Color(0xFF141210)
                      : const Color(0xFFF8FAFC),
                  borderRadius: BorderRadius.circular(14),
                  border: Border.all(
                    color: _quoteToolActive
                        ? const Color(0xFFE30613)
                        : (widget.isDarkTheme
                            ? const Color(0xFF3A342E)
                            : const Color(0xFFD6D1C7)),
                    width: _quoteToolActive ? 1.8 : 1.0,
                  ),
                ),
                clipBehavior: Clip.antiAlias,
                child: Stack(
                  fit: StackFit.expand,
                  children: [
                    GestureDetector(
                      onTapUp: (d) =>
                          _onCanvasTapUp(d, placedGeoms, underlayGeoms, tf),
                      onScaleStart: (d) =>
                          _onScaleStart(d, placedGeoms, underlayGeoms, tf),
                      onScaleUpdate: (d) =>
                          _onScaleUpdate(d, placedGeoms, underlayGeoms),
                      onScaleEnd: (_) => _onScaleEnd(),
                      child: CustomPaint(
                        painter: _FloorPlanPainter(
                          activeGeoms: placedGeoms,
                          underlayGeoms: underlayGeoms,
                          quotes: quotes,
                          quoteStart: _quoteStartWorld,
                          quotePreview: _quotePreviewWorld,
                          selectedRoomId: _selectedRoomId,
                          selectedWallIdx: _selectedWallIdx,
                          tf: tf,
                          gridStepM: _gridStepM,
                          showWallLengths: _showWallLengths,
                          snapIndicator: _snapIndicator,
                          collinearGuide: _collinearGuide,
                        ),
                        child: const SizedBox.expand(),
                      ),
                    ),
                    if (placedGeoms.isEmpty && underlayGeoms.isEmpty)
                      Center(
                        child: Container(
                          margin: const EdgeInsets.symmetric(horizontal: 24),
                          padding: const EdgeInsets.all(14),
                          decoration: BoxDecoration(
                            color: (widget.isDarkTheme
                                    ? const Color(0xFF1E1B18)
                                    : Colors.white)
                                .withAlpha(235),
                            borderRadius: BorderRadius.circular(14),
                            border: Border.all(
                                color: Theme.of(context).dividerColor),
                          ),
                          child: Column(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              const Icon(Icons.dashboard_customize_outlined,
                                  size: 28, color: Color(0xFFE30613)),
                              const SizedBox(height: 6),
                              const Text(
                                'Nessun vano ancora sulla planimetria',
                                style: TextStyle(fontWeight: FontWeight.w800),
                                textAlign: TextAlign.center,
                              ),
                              const SizedBox(height: 4),
                                Text(
                                  unplacedCount > 0
                                      ? 'Premi "Inserisci tutti" qui sotto oppure tocca un vano per accostarlo.'
                                      : 'Premi "+ Vano" per aggiungere un vano a questo piano.',
                                  style: const TextStyle(
                                      fontSize: 12, color: Color(0xFF64748B)),
                                  textAlign: TextAlign.center,
                                ),
                                const SizedBox(height: 10),
                                if (widget.isClosed &&
                                    widget.onUnlockProject != null)
                                  FilledButton.icon(
                                    style: FilledButton.styleFrom(
                                      backgroundColor: const Color(0xFFDC2626),
                                    ),
                                    onPressed: widget.onUnlockProject,
                                    icon: const Icon(Icons.lock_open, size: 16),
                                    label: const Text('Riapri progetto'),
                                  )
                                else if (unplacedCount > 0 && !widget.isClosed)
                                  FilledButton.icon(
                                    style: FilledButton.styleFrom(
                                      backgroundColor: const Color(0xFF16A34A),
                                    ),
                                    onPressed: _insertAllRoomsOnFloor,
                                    icon: const Icon(Icons.playlist_add_check,
                                        size: 18),
                                    label:
                                        Text('Inserisci tutti ($unplacedCount)'),
                                  )
                                else if (!widget.isClosed)
                                  FilledButton.icon(
                                    style: FilledButton.styleFrom(
                                      backgroundColor: const Color(0xFFE30613),
                                    ),
                                    onPressed: _addRoomAndPlace,
                                    icon: const Icon(Icons.add_home_outlined,
                                        size: 18),
                                    label: const Text('+ Vano'),
                                  ),
                              ],
                            ),
                          ),
                        ),
                    Positioned(
                      right: 8,
                      top: 8,
                      child: Column(
                        children: [
                          _CanvasIconBtn(
                            icon: Icons.add,
                            onTap: () => setState(() => _zoom =
                                (_zoom * 1.25).clamp(0.3, 8.0).toDouble()),
                          ),
                          const SizedBox(height: 4),
                          _CanvasIconBtn(
                            icon: Icons.remove,
                            onTap: () => setState(() => _zoom =
                                (_zoom / 1.25).clamp(0.3, 8.0).toDouble()),
                          ),
                          const SizedBox(height: 4),
                          _CanvasIconBtn(
                            icon: Icons.fit_screen,
                            onTap: () => setState(() {
                              _zoom = 1.0;
                              _panOffset = Offset.zero;
                            }),
                          ),
                          const SizedBox(height: 4),
                          _CanvasIconBtn(
                            icon: _canvasExpanded
                                ? Icons.close_fullscreen
                                : Icons.open_in_full,
                            onTap: () => setState(
                                () => _canvasExpanded = !_canvasExpanded),
                          ),
                        ],
                      ),
                    ),
                    if (_snapIndicator != null)
                      Positioned(
                        left: 10,
                        top: 10,
                        child: Container(
                          padding: const EdgeInsets.symmetric(
                              horizontal: 10, vertical: 5),
                          decoration: BoxDecoration(
                            color: _quoteToolActive
                                ? const Color(0xFF0284C7)
                                : const Color(0xFF16A34A),
                            borderRadius: BorderRadius.circular(8),
                          ),
                          child: Text(
                            _snapIndicator!.label,
                            style: const TextStyle(
                              color: Colors.white,
                              fontSize: 11.5,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                        ),
                      ),
                  ],
                ),
              );
            },
          ),
        ),
        const SizedBox(height: 8),

        // Rotation & Alignment Controls
        if (_moveWholeFloor)
          Card(
            margin: EdgeInsets.zero,
            child: Padding(
              padding: const EdgeInsets.all(10),
              child: Wrap(
                spacing: 6,
                runSpacing: 6,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  const Text('Ruota intero piano:',
                      style: TextStyle(fontWeight: FontWeight.w700)),
                  OutlinedButton(
                    onPressed:
                        widget.isClosed ? null : () => _rotateWholeFloor(-90),
                    child: const Text('-90°'),
                  ),
                  OutlinedButton(
                    onPressed:
                        widget.isClosed ? null : () => _rotateWholeFloor(-1),
                    child: const Text('-1°'),
                  ),
                  OutlinedButton(
                    onPressed:
                        widget.isClosed ? null : () => _rotateWholeFloor(1),
                    child: const Text('+1°'),
                  ),
                  OutlinedButton(
                    onPressed:
                        widget.isClosed ? null : () => _rotateWholeFloor(90),
                    child: const Text('+90°'),
                  ),
                ],
              ),
            ),
          )
        else if (selectedRoom != null &&
            selectedRoom.planPlacement?.isPlaced == true)
          Card(
            margin: EdgeInsets.zero,
            child: Padding(
              padding: const EdgeInsets.all(10),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Row(
                    children: [
                      Expanded(
                        child: Text(
                          '${selectedRoom.name} · (${selectedRoom.planPlacement!.xM.toStringAsFixed(2)}, ${selectedRoom.planPlacement!.yM.toStringAsFixed(2)}) · ${selectedRoom.planPlacement!.rotationDeg.toStringAsFixed(0)}°',
                          style: const TextStyle(fontWeight: FontWeight.w700),
                        ),
                      ),
                      FilterChip(
                        label: const Text('Vano scale'),
                        selected: selectedRoom.isStairwell,
                        onSelected: widget.isClosed
                            ? null
                            : (v) {
                                widget.onChangeInternalData(
                                  widget.internalData.copyWith(
                                    rooms: widget.internalData.rooms
                                        .map((r) => r.id == selectedRoom.id
                                            ? r.copyWith(
                                                isStairwell: v,
                                                updatedAtMillis: DateTime.now()
                                                    .millisecondsSinceEpoch,
                                              )
                                            : r)
                                        .toList(),
                                  ),
                                );
                              },
                      ),
                    ],
                  ),
                  const SizedBox(height: 6),
                  Wrap(
                    spacing: 6,
                    runSpacing: 6,
                    children: [
                      OutlinedButton(
                        onPressed: widget.isClosed
                            ? null
                            : () => _rotateRoomBy(selectedRoom, -90),
                        child: const Text('-90°'),
                      ),
                      OutlinedButton(
                        onPressed: widget.isClosed
                            ? null
                            : () => _rotateRoomBy(selectedRoom, -1),
                        child: const Text('-1°'),
                      ),
                      OutlinedButton(
                        onPressed: widget.isClosed
                            ? null
                            : () => _rotateRoomBy(selectedRoom, 1),
                        child: const Text('+1°'),
                      ),
                      OutlinedButton(
                        onPressed: widget.isClosed
                            ? null
                            : () => _rotateRoomBy(selectedRoom, 90),
                        child: const Text('+90°'),
                      ),
                      OutlinedButton.icon(
                        onPressed: widget.isClosed
                            ? null
                            : () => _editRoomPlacementDialog(selectedRoom),
                        icon: const Icon(Icons.my_location, size: 15),
                        label: const Text('X / Y / °'),
                      ),
                      if (widget.onEditRoom != null)
                        OutlinedButton.icon(
                          onPressed: () => widget.onEditRoom!(selectedRoom.id),
                          icon: const Icon(Icons.edit_outlined, size: 15),
                          label: const Text('Modifica vano'),
                        ),
                      TextButton.icon(
                        onPressed: widget.isClosed
                            ? null
                            : () {
                                widget.onChangeInternalData(
                                  widget.internalData.copyWith(
                                    rooms: widget.internalData.rooms
                                        .map((r) => r.id == selectedRoom.id
                                            ? r.copyWith(
                                                planPlacement: selectedRoom
                                                    .planPlacement!
                                                    .copyWith(isPlaced: false),
                                                updatedAtMillis: DateTime.now()
                                                    .millisecondsSinceEpoch,
                                              )
                                            : r)
                                        .toList(),
                                  ),
                                );
                                setState(() => _selectedRoomId = null);
                              },
                        icon: const Icon(Icons.visibility_off,
                            size: 16, color: Color(0xFFE30613)),
                        label: const Text(
                          'Togli',
                          style: TextStyle(color: Color(0xFFE30613)),
                        ),
                      ),
                    ],
                  ),
                  if (!widget.isClosed) ...[
                    const SizedBox(height: 4),
                    Row(
                      children: [
                        const Text(
                          'Rotazione fine:',
                          style:
                              TextStyle(fontSize: 11, color: Color(0xFF64748B)),
                        ),
                        Expanded(
                          child: Slider(
                            min: 0,
                            max: 359,
                            value: (selectedRoom.planPlacement!.rotationDeg
                                        .isFinite
                                    ? selectedRoom.planPlacement!.rotationDeg
                                    : 0.0)
                                .clamp(0.0, 359.0)
                                .toDouble(),
                            activeColor: const Color(0xFFE30613),
                            onChanged: (deg) {
                              final snapped = deg.roundToDouble();
                              _rotateRoomBy(
                                selectedRoom,
                                snapped -
                                    selectedRoom.planPlacement!.rotationDeg,
                              );
                            },
                          ),
                        ),
                      ],
                    ),
                    if (selectedRoom.walls.isNotEmpty) ...[
                      const Divider(height: 14),
                      Builder(
                        builder: (_) {
                          final safeWIdx = _selectedWallIdx.clamp(
                              0, selectedRoom.walls.length - 1);
                          final w = selectedRoom.walls[safeWIdx];
                          final startLbl = vertexPointLabel(safeWIdx);
                          final endLbl = vertexPointLabel(
                              (safeWIdx + 1) % selectedRoom.walls.length);
                          final tStart =
                              parseNumericMeasureM(w.thicknessM) ?? 0.30;
                          final tEnd =
                              parseNumericMeasureM(w.effectiveEndThicknessM) ??
                                  tStart;
                          return Column(
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: [
                              Row(
                                children: [
                                  const Icon(Icons.layers_outlined,
                                      size: 15, color: Color(0xFF7C5C3E)),
                                  const SizedBox(width: 5),
                                  const Expanded(
                                    child: Text(
                                      'Spessore muro sghembo (cm) & Snap vicino',
                                      style: TextStyle(
                                        fontSize: 12,
                                        fontWeight: FontWeight.w800,
                                      ),
                                    ),
                                  ),
                                ],
                              ),
                              const SizedBox(height: 6),
                              Wrap(
                                spacing: 5,
                                runSpacing: 5,
                                children: [
                                  for (int wi = 0;
                                      wi < selectedRoom.walls.length;
                                      wi++)
                                    ChoiceChip(
                                      visualDensity: VisualDensity.compact,
                                      label: Text(
                                        selectedRoom.walls[wi].code,
                                        style: const TextStyle(fontSize: 11),
                                      ),
                                      selected: wi == safeWIdx,
                                      onSelected: (_) => setState(
                                          () => _selectedWallIdx = wi),
                                    ),
                                ],
                              ),
                              const SizedBox(height: 6),
                              Row(
                                children: [
                                  Expanded(
                                    child: _WallThicknessCmStepper(
                                      label: 'Inizio $startLbl',
                                      valueM: tStart,
                                      enabled: !widget.isClosed,
                                      onMinus: () => _updateWallThickness(
                                        selectedRoom,
                                        safeWIdx,
                                        startM: tStart - 0.01,
                                      ),
                                      onPlus: () => _updateWallThickness(
                                        selectedRoom,
                                        safeWIdx,
                                        startM: tStart + 0.01,
                                      ),
                                      onSnap: () =>
                                          _snapWallThicknessToNearby(
                                        selectedRoom,
                                        safeWIdx,
                                        snapStart: true,
                                        snapEnd: false,
                                        placedGeoms: placedGeoms,
                                        underlayGeoms: underlayGeoms,
                                      ),
                                    ),
                                  ),
                                  const SizedBox(width: 6),
                                  Expanded(
                                    child: _WallThicknessCmStepper(
                                      label: 'Fine $endLbl',
                                      valueM: tEnd,
                                      enabled: !widget.isClosed,
                                      onMinus: () => _updateWallThickness(
                                        selectedRoom,
                                        safeWIdx,
                                        endM: tEnd - 0.01,
                                      ),
                                      onPlus: () => _updateWallThickness(
                                        selectedRoom,
                                        safeWIdx,
                                        endM: tEnd + 0.01,
                                      ),
                                      onSnap: () =>
                                          _snapWallThicknessToNearby(
                                        selectedRoom,
                                        safeWIdx,
                                        snapStart: false,
                                        snapEnd: true,
                                        placedGeoms: placedGeoms,
                                        underlayGeoms: underlayGeoms,
                                      ),
                                    ),
                                  ),
                                ],
                              ),
                              const SizedBox(height: 6),
                              Wrap(
                                spacing: 6,
                                runSpacing: 5,
                                children: [
                                  OutlinedButton.icon(
                                    style: OutlinedButton.styleFrom(
                                      visualDensity: VisualDensity.compact,
                                      padding: const EdgeInsets.symmetric(
                                          horizontal: 8, vertical: 4),
                                      minimumSize: Size.zero,
                                    ),
                                    onPressed: widget.isClosed
                                        ? null
                                        : () => _snapWallThicknessToNearby(
                                              selectedRoom,
                                              safeWIdx,
                                              snapStart: true,
                                              snapEnd: true,
                                              placedGeoms: placedGeoms,
                                              underlayGeoms: underlayGeoms,
                                            ),
                                    icon: const Icon(Icons.my_location,
                                        size: 14),
                                    label: Text(
                                      'Snap $startLbl+$endLbl al muro vicino',
                                      style: const TextStyle(fontSize: 11),
                                    ),
                                  ),
                                  OutlinedButton(
                                    style: OutlinedButton.styleFrom(
                                      visualDensity: VisualDensity.compact,
                                      padding: const EdgeInsets.symmetric(
                                          horizontal: 8, vertical: 4),
                                      minimumSize: Size.zero,
                                    ),
                                    onPressed: widget.isClosed
                                        ? null
                                        : () => _updateWallThickness(
                                              selectedRoom,
                                              safeWIdx,
                                              startM: tStart - 0.01,
                                              endM: tEnd - 0.01,
                                            ),
                                    child: const Text('Tutti -1cm',
                                        style: TextStyle(fontSize: 11)),
                                  ),
                                  OutlinedButton(
                                    style: OutlinedButton.styleFrom(
                                      visualDensity: VisualDensity.compact,
                                      padding: const EdgeInsets.symmetric(
                                          horizontal: 8, vertical: 4),
                                      minimumSize: Size.zero,
                                    ),
                                    onPressed: widget.isClosed
                                        ? null
                                        : () => _updateWallThickness(
                                              selectedRoom,
                                              safeWIdx,
                                              startM: tStart + 0.01,
                                              endM: tEnd + 0.01,
                                            ),
                                    child: const Text('Tutti +1cm',
                                        style: TextStyle(fontSize: 11)),
                                  ),
                                  if ((tStart - tEnd).abs() > 1e-4)
                                    TextButton(
                                      style: TextButton.styleFrom(
                                        visualDensity: VisualDensity.compact,
                                        padding: const EdgeInsets.symmetric(
                                            horizontal: 8, vertical: 4),
                                        minimumSize: Size.zero,
                                      ),
                                      onPressed: widget.isClosed
                                          ? null
                                          : () => _updateWallThickness(
                                                selectedRoom,
                                                safeWIdx,
                                                startM: tStart,
                                                endM: tStart,
                                              ),
                                      child: const Text('Rendi costante',
                                          style: TextStyle(fontSize: 11)),
                                    ),
                                ],
                              ),
                            ],
                          );
                        },
                      ),
                    ],
                  ],
                ],
              ),
            ),
          ),

        // Custom Floor Plan Quotes list
        if (quotes.isNotEmpty) ...[
          const SizedBox(height: 8),
          Card(
            margin: EdgeInsets.zero,
            child: Padding(
              padding: const EdgeInsets.all(10),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      const Text(
                        'Quote inserite',
                        style: TextStyle(
                            fontSize: 12.5, fontWeight: FontWeight.w800),
                      ),
                      Text(
                        '${quotes.length}',
                        style: const TextStyle(
                            fontSize: 11.5, color: Color(0xFF64748B)),
                      ),
                    ],
                  ),
                  const SizedBox(height: 6),
                  Wrap(
                    spacing: 6,
                    runSpacing: 6,
                    children: quotes.map((q) {
                      return InputChip(
                        avatar: const Icon(Icons.straighten,
                            size: 14, color: Color(0xFF0284C7)),
                        label: Text(
                          q.displayText,
                          style: const TextStyle(
                            fontFamily: 'monospace',
                            fontSize: 11.5,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                        onPressed:
                            widget.isClosed ? null : () => _editQuoteLabel(q),
                        onDeleted: widget.isClosed
                            ? null
                            : () => widget.onChangeInternalData(
                                  widget.internalData.copyWith(
                                    quotes: widget.internalData.quotes
                                        .where((e) => e.id != q.id)
                                        .toList(),
                                  ),
                                ),
                      );
                    }).toList(),
                  ),
                ],
              ),
            ),
          ),
        ],
      ],
    );
  }

  bool _pointInPoly(Point2D p, List<Point2D> poly) {
    if (poly.length < 3) return false;
    bool inside = false;
    for (int i = 0, j = poly.length - 1; i < poly.length; j = i++) {
      final xi = poly[i].x, yi = poly[i].y;
      final xj = poly[j].x, yj = poly[j].y;
      final intersect = ((yi > p.y) != (yj > p.y)) &&
          (p.x <
              (xj - xi) * (p.y - yi) / ((yj - yi) == 0 ? 1e-9 : (yj - yi)) +
                  xi);
      if (intersect) inside = !inside;
    }
    return inside;
  }
}

class _FloorPlanPainter extends CustomPainter {
  final List<_FloorRoomGeom> activeGeoms;
  final List<_FloorRoomGeom> underlayGeoms;
  final List<FloorPlanQuote> quotes;
  final Point2D? quoteStart;
  final Point2D? quotePreview;
  final String? selectedRoomId;
  final int selectedWallIdx;
  final ({double scale, double offsetX, double offsetY}) tf;
  final double gridStepM;
  final bool showWallLengths;
  final ({Point2D pt, String label})? snapIndicator;
  final ({Point2D a, Point2D b})? collinearGuide;

  _FloorPlanPainter({
    required this.activeGeoms,
    required this.underlayGeoms,
    required this.quotes,
    required this.quoteStart,
    required this.quotePreview,
    required this.selectedRoomId,
    this.selectedWallIdx = 0,
    required this.tf,
    required this.gridStepM,
    required this.showWallLengths,
    required this.snapIndicator,
    required this.collinearGuide,
  });

  Offset _toPx(Point2D p) =>
      Offset(p.x * tf.scale + tf.offsetX, p.y * tf.scale + tf.offsetY);

  @override
  void paint(Canvas canvas, Size size) {
    // Adaptive metric background grid matching magnetic step
    final minorStep =
        (gridStepM * tf.scale >= 12.0) ? gridStepM : (gridStepM < 0.25 ? 0.5 : 1.0);
    const majorStep = 1.0;

    final minorPaint = Paint()
      ..color = const Color(0xFF94A3B8).withAlpha(28)
      ..strokeWidth = 0.6;
    final majorPaint = Paint()
      ..color = const Color(0xFF64748B).withAlpha(56)
      ..strokeWidth = 1.05;

    final leftW = (-tf.offsetX / tf.scale / minorStep).floorToDouble() * minorStep;
    final rightW =
        ((size.width - tf.offsetX) / tf.scale / minorStep).ceilToDouble() *
            minorStep;
    for (double x = leftW; x <= rightW + 1e-6; x += minorStep) {
      final isMajor = ((x / majorStep) - (x / majorStep).round()).abs() < 1e-3;
      final px = x * tf.scale + tf.offsetX;
      canvas.drawLine(
          Offset(px, 0), Offset(px, size.height), isMajor ? majorPaint : minorPaint);
    }
    final topW = (-tf.offsetY / tf.scale / minorStep).floorToDouble() * minorStep;
    final bottomW =
        ((size.height - tf.offsetY) / tf.scale / minorStep).ceilToDouble() *
            minorStep;
    for (double y = topW; y <= bottomW + 1e-6; y += minorStep) {
      final isMajor = ((y / majorStep) - (y / majorStep).round()).abs() < 1e-3;
      final py = y * tf.scale + tf.offsetY;
      canvas.drawLine(
          Offset(0, py), Offset(size.width, py), isMajor ? majorPaint : minorPaint);
    }

    // Underlay floor
    for (final g in underlayGeoms) {
      _drawRoom(canvas, g, isUnderlay: true, isSelected: false);
    }
    // Active floor rooms
    for (final g in activeGeoms) {
      _drawRoom(canvas, g,
          isUnderlay: false, isSelected: g.room.id == selectedRoomId);
    }

    // Magnetic wall overlap guide line
    if (collinearGuide != null) {
      canvas.drawLine(
        _toPx(collinearGuide!.a),
        _toPx(collinearGuide!.b),
        Paint()
          ..color = const Color(0xFF16A34A).withAlpha(110)
          ..strokeWidth = 6.5
          ..strokeCap = StrokeCap.round,
      );
      canvas.drawLine(
        _toPx(collinearGuide!.a),
        _toPx(collinearGuide!.b),
        Paint()
          ..color = const Color(0xFF16A34A)
          ..strokeWidth = 2.2
          ..strokeCap = StrokeCap.round,
      );
    }

    // Committed architectural quotes
    for (final q in quotes) {
      _drawDimensionLine(
        canvas,
        Point2D(q.x1M, q.y1M),
        Point2D(q.x2M, q.y2M),
        q.displayText,
        const Color(0xFF0284C7),
      );
    }

    // Live quote preview
    if (quoteStart != null && quotePreview != null) {
      final d = math.sqrt(math.pow(quotePreview!.x - quoteStart!.x, 2) +
          math.pow(quotePreview!.y - quoteStart!.y, 2));
      if (d >= 0.03) {
        _drawDimensionLine(
          canvas,
          quoteStart!,
          quotePreview!,
          '${d.toStringAsFixed(2)} m',
          const Color(0xFFE30613),
        );
      } else {
        canvas.drawCircle(
          _toPx(quoteStart!),
          5.5,
          Paint()..color = const Color(0xFFE30613),
        );
      }
    }

    // Magnetic snap marker
    if (snapIndicator != null) {
      final center = _toPx(snapIndicator!.pt);
      canvas.drawCircle(
        center,
        13,
        Paint()
          ..color = const Color(0xFF16A34A).withAlpha(150)
          ..style = PaintingStyle.stroke
          ..strokeWidth = 2.0,
      );
      canvas.drawCircle(
        center,
        5.5,
        Paint()..color = const Color(0xFF16A34A),
      );
    }
  }

  void _drawDimensionLine(
    Canvas canvas,
    Point2D a,
    Point2D b,
    String label,
    Color color,
  ) {
    final p1 = _toPx(a);
    final p2 = _toPx(b);
    final dx = p2.dx - p1.dx;
    final dy = p2.dy - p1.dy;
    final len = math.sqrt(dx * dx + dy * dy);
    if (len < 2) return;
    final ux = dx / len;
    final uy = dy / len;
    final nx = -uy;
    final ny = ux;

    final linePaint = Paint()
      ..color = color
      ..strokeWidth = 1.8;
    // Main dimension line
    canvas.drawLine(p1, p2, linePaint);

    // End perpendicular extension ticks
    const ext = 8.0;
    canvas.drawLine(
      Offset(p1.dx - nx * ext, p1.dy - ny * ext),
      Offset(p1.dx + nx * ext, p1.dy + ny * ext),
      linePaint,
    );
    canvas.drawLine(
      Offset(p2.dx - nx * ext, p2.dy - ny * ext),
      Offset(p2.dx + nx * ext, p2.dy + ny * ext),
      linePaint,
    );

    // 45-degree architectural ticks
    const slash = 5.5;
    final sx = (ux + nx) * slash;
    final sy = (uy + ny) * slash;
    final slashPaint = Paint()
      ..color = color
      ..strokeWidth = 2.2;
    canvas.drawLine(
        Offset(p1.dx - sx, p1.dy - sy), Offset(p1.dx + sx, p1.dy + sy), slashPaint);
    canvas.drawLine(
        Offset(p2.dx - sx, p2.dy - sy), Offset(p2.dx + sx, p2.dy + sy), slashPaint);

    final tp = TextPainter(
      text: TextSpan(
        text: label,
        style: TextStyle(
          color: color,
          fontSize: 10.5,
          fontWeight: FontWeight.w800,
          fontFamily: 'monospace',
        ),
      ),
      textDirection: TextDirection.ltr,
    )..layout();

    final mid = Offset((p1.dx + p2.dx) / 2, (p1.dy + p2.dy) / 2);
    final pill = Rect.fromCenter(
      center: mid,
      width: tp.width + 8,
      height: tp.height + 4,
    );
    canvas.drawRRect(
      RRect.fromRectAndRadius(pill, const Radius.circular(4)),
      Paint()..color = Colors.white.withAlpha(242),
    );
    canvas.drawRRect(
      RRect.fromRectAndRadius(pill, const Radius.circular(4)),
      Paint()
        ..color = color.withAlpha(140)
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.0,
    );
    tp.paint(canvas, Offset(mid.dx - tp.width / 2, mid.dy - tp.height / 2));
  }

  void _drawRoom(
    Canvas canvas,
    _FloorRoomGeom g, {
    required bool isUnderlay,
    required bool isSelected,
  }) {
    if (g.innerVerts.length < 3) return;
    final fillCol = isUnderlay
        ? Colors.grey.withAlpha(45)
        : (isSelected
            ? const Color(0xFFEBDCCB).withAlpha(190)
            : const Color(0xFFFCF8F2).withAlpha(235));
    final innerPath = Path()
      ..moveTo(_toPx(g.innerVerts.first).dx, _toPx(g.innerVerts.first).dy);
    for (final p in g.innerVerts.skip(1)) {
      innerPath.lineTo(_toPx(p).dx, _toPx(p).dy);
    }
    innerPath.close();
    canvas.drawPath(innerPath, Paint()..color = fillCol);

    for (int wIdx = 0; wIdx < g.frames.length; wIdx++) {
      final f = g.frames[wIdx];
      final isSelWall = !isUnderlay && isSelected && wIdx == selectedWallIdx;
      final quad = Path()
        ..moveTo(_toPx(f.innerA).dx, _toPx(f.innerA).dy)
        ..lineTo(_toPx(f.innerB).dx, _toPx(f.innerB).dy)
        ..lineTo(_toPx(f.outerB).dx, _toPx(f.outerB).dy)
        ..lineTo(_toPx(f.outerA).dx, _toPx(f.outerA).dy)
        ..close();
      canvas.drawPath(
        quad,
        Paint()
          ..color = isUnderlay
              ? Colors.grey.withAlpha(70)
              : (isSelWall
                  ? const Color(0xFFC9A67D)
                  : (isSelected
                      ? const Color(0xFFE2CEB6)
                      : const Color(0xFFCBD5E1))),
      );
      final linePaint = Paint()
        ..color = isUnderlay
            ? Colors.grey.withAlpha(140)
            : (isSelWall
                ? const Color(0xFF8B5E34)
                : (isSelected
                    ? const Color(0xFF9C7850)
                    : const Color(0xFF1E293B)))
        ..strokeWidth = isSelWall ? 2.4 : (isSelected ? 1.8 : 1.4);
      canvas.drawLine(_toPx(f.innerA), _toPx(f.innerB), linePaint);
      canvas.drawLine(_toPx(f.outerA), _toPx(f.outerB), linePaint);

      // Proportional doors and windows in 1:1 scale
      if (wIdx < g.room.walls.length) {
        final ops = resolveWallOpeningsForRender(g.room.walls[wIdx], f.lengthM);
        final bleedM = math.min(0.04, 2.0 / math.max(10.0, tf.scale));
        for (final op in ops) {
          final isDoor = op.kind == OpeningKind.porta;
          final isWin = op.kind == OpeningKind.finestra || op.isPortafinestra;
          final dA = op.offsetM;
          final dB = op.offsetM + op.widthM;
          final iA = Point2D(
            f.innerA.x + f.ux * dA,
            f.innerA.y + f.uy * dA,
          );
          final iB = Point2D(
            f.innerA.x + f.ux * dB,
            f.innerA.y + f.uy * dB,
          );
          final oA = f.outerPointAtM(dA);
          final oB = f.outerPointAtM(dB);
          // Slightly bleed the cutout past inner/outer strokes so wall borders break cleanly
          final ciA = Point2D(iA.x + f.inX * bleedM, iA.y + f.inY * bleedM);
          final ciB = Point2D(iB.x + f.inX * bleedM, iB.y + f.inY * bleedM);
          final coA = Point2D(oA.x + f.outX * bleedM, oA.y + f.outY * bleedM);
          final coB = Point2D(oB.x + f.outX * bleedM, oB.y + f.outY * bleedM);
          final cutout = Path()
            ..moveTo(_toPx(ciA).dx, _toPx(ciA).dy)
            ..lineTo(_toPx(ciB).dx, _toPx(ciB).dy)
            ..lineTo(_toPx(coB).dx, _toPx(coB).dy)
            ..lineTo(_toPx(coA).dx, _toPx(coA).dy)
            ..close();
          canvas.drawPath(
            cutout,
            Paint()
              ..color = isUnderlay
                  ? Colors.white.withAlpha(140)
                  : Colors.white,
          );
          if (!isUnderlay) {
            final exactQuad = Path()
              ..moveTo(_toPx(iA).dx, _toPx(iA).dy)
              ..lineTo(_toPx(iB).dx, _toPx(iB).dy)
              ..lineTo(_toPx(oB).dx, _toPx(oB).dy)
              ..lineTo(_toPx(oA).dx, _toPx(oA).dy)
              ..close();
            canvas.drawPath(
              exactQuad,
              Paint()
                ..color = isDoor
                    ? const Color(0xFFD97706).withAlpha(42)
                    : const Color(0xFF0284C7).withAlpha(48),
            );
          }
          final jambPaint = Paint()
            ..color = isUnderlay
                ? Colors.grey.withAlpha(150)
                : (isDoor
                    ? const Color(0xFFB45309)
                    : const Color(0xFF0284C7))
            ..strokeWidth = isUnderlay ? 1.1 : 1.8;
          canvas.drawLine(_toPx(iA), _toPx(oA), jambPaint);
          canvas.drawLine(_toPx(iB), _toPx(oB), jambPaint);

          if (isWin) {
            canvas.drawLine(_toPx(iA), _toPx(iB), jambPaint);
            canvas.drawLine(_toPx(oA), _toPx(oB), jambPaint);
            if (!isUnderlay) {
              final glassPaint = Paint()
                ..color = const Color(0xFF0369A1)
                ..strokeWidth = 1.6;
              final g1A = f.wallPointAtFraction(dA, 0.38);
              final g1B = f.wallPointAtFraction(dB, 0.38);
              final g2A = f.wallPointAtFraction(dA, 0.62);
              final g2B = f.wallPointAtFraction(dB, 0.62);
              canvas.drawLine(_toPx(g1A), _toPx(g1B), glassPaint);
              canvas.drawLine(_toPx(g2A), _toPx(g2B), glassPaint);
            }
          }

          if (!isUnderlay && (isDoor || op.isPortafinestra)) {
            final swingVec = op.swingSide == OpeningSwingSide.inward
                ? Point2D(f.inX, f.inY)
                : Point2D(f.outX, f.outY);
            final hinge = op.hingeSide == OpeningHingeSide.left
                ? (op.swingSide == OpeningSwingSide.inward ? iA : oA)
                : (op.swingSide == OpeningSwingSide.inward ? iB : oB);
            final latch = op.hingeSide == OpeningHingeSide.left
                ? (op.swingSide == OpeningSwingSide.inward ? iB : oB)
                : (op.swingSide == OpeningSwingSide.inward ? iA : oA);
            final tip = Point2D(
              hinge.x + swingVec.x * op.widthM,
              hinge.y + swingVec.y * op.widthM,
            );
            final hPx = _toPx(hinge);
            final lPx = _toPx(latch);
            final tPx = _toPx(tip);
            final leafPaint = Paint()
              ..color = const Color(0xFFD97706)
              ..strokeWidth = 2.0
              ..strokeCap = StrokeCap.round;
            canvas.drawLine(hPx, tPx, leafPaint);
            final rPx = op.widthM * tf.scale;
            if (rPx >= 4.0) {
              final a1 = math.atan2(lPx.dy - hPx.dy, lPx.dx - hPx.dx);
              final a2 = math.atan2(tPx.dy - hPx.dy, tPx.dx - hPx.dx);
              double sweep = a2 - a1;
              while (sweep > math.pi) {
                sweep -= 2 * math.pi;
              }
              while (sweep < -math.pi) {
                sweep += 2 * math.pi;
              }
              canvas.drawArc(
                Rect.fromCircle(center: hPx, radius: rPx),
                a1,
                sweep,
                false,
                Paint()
                  ..color = const Color(0xFFD97706).withAlpha(190)
                  ..style = PaintingStyle.stroke
                  ..strokeWidth = 1.4,
              );
            }
          }

          if (!isUnderlay && op.widthM * tf.scale >= 22.0) {
            final opMidOut = Point2D(
              (oA.x + oB.x) / 2.0 + f.outX * 0.16,
              (oA.y + oB.y) / 2.0 + f.outY * 0.16,
            );
            final opPx = _toPx(opMidOut);
            final shortTag = isDoor ? 'P' : (op.isPortafinestra ? 'PF' : 'F');
            final opColor = isDoor
                ? const Color(0xFFB45309)
                : const Color(0xFF0369A1);
            final opTp = TextPainter(
              text: TextSpan(
                text: shortTag,
                style: TextStyle(
                  color: Colors.white,
                  fontSize: 8.5,
                  fontWeight: FontWeight.w800,
                ),
              ),
              textDirection: TextDirection.ltr,
            )..layout();
            final pillRect = Rect.fromCenter(
              center: opPx,
              width: opTp.width + 6,
              height: opTp.height + 2,
            );
            canvas.drawRRect(
              RRect.fromRectAndRadius(pillRect, const Radius.circular(3)),
              Paint()..color = opColor,
            );
            opTp.paint(
              canvas,
              Offset(opPx.dx - opTp.width / 2, opPx.dy - opTp.height / 2),
            );
          }
        }
      }

      if (!isUnderlay && showWallLengths && f.lengthM * tf.scale > 38) {
        final midIn = Point2D(
          (f.innerA.x + f.innerB.x) / 2.0 + f.inX * 0.19,
          (f.innerA.y + f.innerB.y) / 2.0 + f.inY * 0.19,
        );
        final p = _toPx(midIn);
        final tp = TextPainter(
          text: TextSpan(
            text: f.lengthM.toStringAsFixed(2),
            style: const TextStyle(
              color: Color(0xFF475569),
              fontSize: 9.0,
              fontWeight: FontWeight.w700,
              fontFamily: 'monospace',
            ),
          ),
          textDirection: TextDirection.ltr,
        )..layout();
        tp.paint(canvas, Offset(p.dx - tp.width / 2, p.dy - tp.height / 2));
      }
    }

    // Draw room stairs in assembled floor plan
    for (final sg in g.stairGeoms) {
      final geom = sg.geom;
      if (geom.outerPolygon.length < 3) continue;
      final stPath = Path()
        ..moveTo(_toPx(geom.outerPolygon.first).dx,
            _toPx(geom.outerPolygon.first).dy);
      for (final p in geom.outerPolygon.skip(1)) {
        final px = _toPx(p);
        stPath.lineTo(px.dx, px.dy);
      }
      stPath.close();
      canvas.drawPath(
        stPath,
        Paint()
          ..color = isUnderlay
              ? Colors.grey.withAlpha(35)
              : const Color(0xFFEFE6D8).withAlpha(230),
      );
      final stLine = Paint()
        ..color = isUnderlay
            ? Colors.grey.withAlpha(140)
            : const Color(0xFF0F766E)
        ..strokeWidth = 1.0;
      for (final seg in geom.treadLines) {
        canvas.drawLine(_toPx(seg.$1), _toPx(seg.$2), stLine);
      }
      canvas.drawPath(
        stPath,
        Paint()
          ..color = stLine.color
          ..style = PaintingStyle.stroke
          ..strokeWidth = isUnderlay ? 1.0 : 1.4,
      );
      if (geom.walkLine.length >= 2 && !isUnderlay) {
        final wp = Path()
          ..moveTo(_toPx(geom.walkLine.first).dx, _toPx(geom.walkLine.first).dy);
        for (final p in geom.walkLine.skip(1)) {
          final px = _toPx(p);
          wp.lineTo(px.dx, px.dy);
        }
        canvas.drawPath(
          wp,
          Paint()
            ..color = const Color(0xFF0F766E)
            ..style = PaintingStyle.stroke
            ..strokeWidth = 1.2,
        );
        canvas.drawLine(_toPx(geom.arrowTip), _toPx(geom.arrowLeft), stLine);
        canvas.drawLine(_toPx(geom.arrowTip), _toPx(geom.arrowRight), stLine);
      }
    }

    if (!isUnderlay) {
      final cPx = _toPx(g.center);
      final tp = TextPainter(
        text: TextSpan(
          text: '${g.room.name}\n${g.solved.areaSqm.toStringAsFixed(1)} mq',
          style: TextStyle(
            color: isSelected
                ? const Color(0xFF5B3F24)
                : const Color(0xFF0F172A),
            fontSize: 10.5,
            fontWeight: FontWeight.w700,
          ),
        ),
        textAlign: TextAlign.center,
        textDirection: TextDirection.ltr,
      )..layout();
      tp.paint(canvas, Offset(cPx.dx - tp.width / 2, cPx.dy - tp.height / 2));
    }
  }

  @override
  bool shouldRepaint(covariant _FloorPlanPainter oldDelegate) => true;
}

class _WallThicknessCmStepper extends StatelessWidget {
  final String label;
  final double valueM;
  final bool enabled;
  final VoidCallback onMinus;
  final VoidCallback onPlus;
  final VoidCallback onSnap;

  const _WallThicknessCmStepper({
    required this.label,
    required this.valueM,
    this.enabled = true,
    required this.onMinus,
    required this.onPlus,
    required this.onSnap,
  });

  @override
  Widget build(BuildContext context) {
    final cm = (valueM * 100).round();
    final disabledColor = Theme.of(context).disabledColor;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 5),
      decoration: BoxDecoration(
        color: Theme.of(context).brightness == Brightness.dark
            ? const Color(0xFF28211A)
            : const Color(0xFFF3E9DC),
        borderRadius: BorderRadius.circular(10),
        border: Border.all(
          color: Theme.of(context).brightness == Brightness.dark
              ? const Color(0xFF4A3D30)
              : const Color(0xFFD9C3A8),
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  label,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                      fontSize: 10.5, fontWeight: FontWeight.w700),
                ),
              ),
              Text(
                '$cm cm',
                style: const TextStyle(
                  fontSize: 11,
                  fontWeight: FontWeight.w800,
                  color: Color(0xFF6B4C2F),
                ),
              ),
            ],
          ),
          const SizedBox(height: 3),
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              InkWell(
                borderRadius: BorderRadius.circular(6),
                onTap: enabled ? onMinus : null,
                child: Padding(
                  padding: const EdgeInsets.all(3),
                  child: Icon(
                    Icons.remove_circle_outline,
                    size: 18,
                    color: enabled ? null : disabledColor,
                  ),
                ),
              ),
              TextButton(
                style: TextButton.styleFrom(
                  visualDensity: VisualDensity.compact,
                  padding: const EdgeInsets.symmetric(horizontal: 4),
                  minimumSize: Size.zero,
                ),
                onPressed: enabled ? onSnap : null,
                child: const Text(
                  'Snap',
                  style: TextStyle(fontSize: 10.5, fontWeight: FontWeight.w700),
                ),
              ),
              InkWell(
                borderRadius: BorderRadius.circular(6),
                onTap: enabled ? onPlus : null,
                child: Padding(
                  padding: const EdgeInsets.all(3),
                  child: Icon(
                    Icons.add_circle_outline,
                    size: 18,
                    color: enabled ? null : disabledColor,
                  ),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _CanvasIconBtn extends StatelessWidget {
  final IconData icon;
  final VoidCallback onTap;

  const _CanvasIconBtn({required this.icon, required this.onTap});

  @override
  Widget build(BuildContext context) {
    return Material(
      color: Colors.white.withAlpha(235),
      shape: const CircleBorder(),
      elevation: 2,
      child: InkWell(
        customBorder: const CircleBorder(),
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.all(7),
          child: Icon(icon, size: 18, color: const Color(0xFF1F242B)),
        ),
      ),
    );
  }
}
