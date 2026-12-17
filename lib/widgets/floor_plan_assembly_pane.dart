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
  final Point2D center;

  const _FloorRoomGeom({
    required this.room,
    required this.solved,
    required this.innerVerts,
    required this.outerCorners,
    required this.frames,
    required this.doorAnchors,
    required this.center,
  });
}

class FloorPlanAssemblyPane extends StatefulWidget {
  final InternalSurveyData internalData;
  final bool isDarkTheme;
  final bool isClosed;
  final ValueChanged<InternalSurveyData> onChangeInternalData;
  final VoidCallback onExportDxf;

  const FloorPlanAssemblyPane({
    super.key,
    required this.internalData,
    required this.isDarkTheme,
    this.isClosed = false,
    required this.onChangeInternalData,
    required this.onExportDxf,
  });

  @override
  State<FloorPlanAssemblyPane> createState() => _FloorPlanAssemblyPaneState();
}

class _FloorPlanAssemblyPaneState extends State<FloorPlanAssemblyPane> {
  String? _selectedRoomId;
  bool _showUnderlay = false;
  bool _moveWholeFloor = false;
  bool _snapEnabled = true;
  double _zoom = 1.0;
  Offset _panOffset = Offset.zero;

  String? _draggingRoomId;
  bool _isDraggingFloor = false;
  Offset? _lastPointerPos;
  ({Point2D pt, String label})? _snapIndicator;
  ({Point2D a, Point2D b})? _collinearGuide;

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
    final thicknesses = room.walls
        .map((w) =>
            parseNumericMeasureM(w.thicknessM) ??
            double.parse(defaultWallThicknessM))
        .toList();
    final localFrames = computeOutwardEdgeFrames(solved.vertices, thicknesses);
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
      for (final op in room.walls[wIdx].openings) {
        if (op.kind != OpeningKind.porta) continue;
        final w = parseNumericMeasureM(op.widthM) ?? 0.8;
        final mid = op.offsetM + w / 2.0;
        doorAnchors.add(_DoorAnchor(
          midInner: Point2D(f.innerA.x + f.ux * mid, f.innerA.y + f.uy * mid),
          outVec: Point2D(f.outX, f.outY),
          wallThicknessM: f.thicknessM,
        ));
      }
    }

    return _FloorRoomGeom(
      room: room,
      solved: solved,
      innerVerts: innerVerts,
      outerCorners: frames.map((f) => f.outerA).toList(),
      frames: frames,
      doorAnchors: doorAnchors,
      center: trans,
    );
  }

  List<InternalFloor> get _sortedFloors {
    final copy = [...widget.internalData.floors];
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

  InternalFloor? get _underlayFloor {
    final floors = _sortedFloors;
    final idx = floors.indexWhere((f) => f.id == _activeFloor.id);
    if (idx <= 0) return null;
    return floors[idx - 1];
  }

  void _addFloor() {
    final floors = _sortedFloors;
    final nextOrder =
        floors.isEmpty ? 0 : floors.last.orderIndex + 1;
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
  }

  Future<void> _renameFloor() async {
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
            style: FilledButton.styleFrom(backgroundColor: const Color(0xFFE30613)),
            onPressed: () => Navigator.of(ctx).pop(ctrl.text),
            child: const Text('Salva'),
          ),
        ],
      ),
    );
    ctrl.dispose();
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

  void _placeOrSelectRoom(InternalRoom room) {
    if (room.planPlacement?.isPlaced == true) {
      setState(() => _selectedRoomId = room.id);
      return;
    }
    final placedCount = widget.internalData.rooms
        .where((r) =>
            r.floorId == _activeFloor.id && r.planPlacement?.isPlaced == true)
        .length;
    final nextPlacement = RoomPlanPlacement(
      xM: placedCount * 4.5,
      yM: 0.0,
      rotationDeg: 0.0,
      isPlaced: true,
    );
    widget.onChangeInternalData(
      widget.internalData.copyWith(
        rooms: widget.internalData.rooms
            .map((r) =>
                r.id == room.id ? r.copyWith(planPlacement: nextPlacement) : r)
            .toList(),
      ),
    );
    setState(() => _selectedRoomId = room.id);
  }

  void _rotateRoomBy(InternalRoom room, double deltaDeg) {
    final pl = room.planPlacement;
    if (pl == null) return;
    double raw = ((pl.rotationDeg + deltaDeg) % 360.0 + 360.0) % 360.0;
    // Orthogonal snap within 3 degrees
    for (final ortho in [0.0, 90.0, 180.0, 270.0, 360.0]) {
      if ((raw - ortho).abs() < 3.0) {
        raw = ortho % 360.0;
        break;
      }
    }
    widget.onChangeInternalData(
      widget.internalData.copyWith(
        rooms: widget.internalData.rooms
            .map((r) => r.id == room.id
                ? r.copyWith(planPlacement: pl.copyWith(rotationDeg: raw))
                : r)
            .toList(),
      ),
    );
  }

  void _rotateWholeFloor(double deltaDeg) {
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
          );
        }).toList(),
      ),
    );
  }

  ({double scale, double offsetX, double offsetY}) _computeView(
    List<_FloorRoomGeom> geoms,
    Size size,
  ) {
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
    final spanW = math.max(2.0, maxX - minX);
    final spanH = math.max(2.0, maxY - minY);
    final fit = math.min((size.width - 70) / spanW, (size.height - 70) / spanH);
    final scale = math.max(14.0, fit) * _zoom;
    return (
      scale: scale,
      offsetX: size.width / 2 - ((minX + maxX) / 2) * scale + _panOffset.dx,
      offsetY: size.height / 2 - ((minY + maxY) / 2) * scale + _panOffset.dy,
    );
  }

  void _onPanUpdateCanvas(
    DragUpdateDetails details,
    List<_FloorRoomGeom> activeGeoms,
    List<_FloorRoomGeom> underlayGeoms,
    ({double scale, double offsetX, double offsetY}) tf,
  ) {
    if (_lastPointerPos == null) return;
    final deltaPx = details.localPosition - _lastPointerPos!;
    _lastPointerPos = details.localPosition;
    final dxM = deltaPx.dx / tf.scale;
    final dyM = deltaPx.dy / tf.scale;

    if (_isDraggingFloor && _moveWholeFloor && !widget.isClosed) {
      double snapDx = dxM;
      double snapDy = dyM;
      ({Point2D pt, String label})? ind;

      if (_snapEnabled && underlayGeoms.isNotEmpty) {
        final candPts = <Point2D>[];
        for (final g in activeGeoms) {
          if (g.room.isStairwell) {
            candPts.addAll(g.outerCorners);
          }
        }
        if (candPts.isEmpty) {
          for (final g in activeGeoms) {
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

    if (_draggingRoomId != null && !widget.isClosed) {
      final movingRoom =
          widget.internalData.rooms.firstWhere((r) => r.id == _draggingRoomId);
      final pl = movingRoom.planPlacement!;
      final nextPl = pl.copyWith(xM: pl.xM + dxM, yM: pl.yM + dyM);
      final movedGeom = _buildRoomGeom(movingRoom, nextPl);
      final others =
          activeGeoms.where((g) => g.room.id != movingRoom.id).toList();

      double adjX = 0;
      double adjY = 0;
      ({Point2D pt, String label})? ind;
      ({Point2D a, Point2D b})? guide;
      double bestSnap = 0.25;

      // 1. Door center <-> Door center (shared partition thickness)
      if (_snapEnabled) {
        for (final d1 in movedGeom.doorAnchors) {
          for (final og in others) {
            for (final d2 in og.doorAnchors) {
              final dot = d1.outVec.x * d2.outVec.x + d1.outVec.y * d2.outVec.y;
              if (dot < -0.85) {
                final sharedT =
                    math.max(d1.wallThicknessM, d2.wallThicknessM);
                final targetPos = Point2D(
                  d2.midInner.x + d2.outVec.x * sharedT,
                  d2.midInner.y + d2.outVec.y * sharedT,
                );
                final dist = math.sqrt(math.pow(d1.midInner.x - targetPos.x, 2) +
                    math.pow(d1.midInner.y - targetPos.y, 2));
                if (dist < bestSnap) {
                  bestSnap = dist;
                  adjX = targetPos.x - d1.midInner.x;
                  adjY = targetPos.y - d1.midInner.y;
                  ind = (pt: targetPos, label: 'Porta ↔ Porta');
                }
              }
            }
          }
        }
      }

      // 2. Outer corner <-> Outer corner
      if (_snapEnabled && ind == null) {
        for (final c1 in movedGeom.outerCorners) {
          for (final og in others) {
            for (final c2 in og.outerCorners) {
              final dist = math.sqrt(
                  math.pow(c1.x - c2.x, 2) + math.pow(c1.y - c2.y, 2));
              if (dist < bestSnap) {
                bestSnap = dist;
                adjX = c2.x - c1.x;
                adjY = c2.y - c1.y;
                ind = (pt: c2, label: 'Spigolo ↔ Spigolo');
              }
            }
          }
        }
      }

      // 3. Collinear outer wall guide
      for (final f1 in movedGeom.frames) {
        for (final og in others) {
          for (final f2 in og.frames) {
            final cross = (f1.ux * f2.uy - f1.uy * f2.ux).abs();
            if (cross < 0.05) {
              final nx = -f2.uy;
              final ny = f2.ux;
              final perp = (f1.outerA.x - f2.outerA.x) * nx +
                  (f1.outerA.y - f2.outerA.y) * ny;
              if (perp.abs() < 0.12) {
                guide = (a: f1.outerA, b: f2.outerB);
              }
            }
          }
        }
      }

      setState(() {
        _snapIndicator = ind;
        _collinearGuide = guide;
      });
      widget.onChangeInternalData(
        widget.internalData.copyWith(
          rooms: widget.internalData.rooms.map((r) {
            if (r.id == movingRoom.id) {
              return r.copyWith(
                planPlacement: nextPl.copyWith(
                  xM: nextPl.xM + adjX,
                  yM: nextPl.yM + adjY,
                ),
              );
            }
            return r;
          }).toList(),
        ),
      );
      return;
    }

    setState(() => _panOffset += deltaPx);
  }

  @override
  Widget build(BuildContext context) {
    final floors = _sortedFloors;
    final activeFloor = _activeFloor;
    final underlayFloor = _showUnderlay ? _underlayFloor : null;

    final floorRooms = widget.internalData.rooms
        .where((r) => r.floorId == activeFloor.id)
        .toList();
    final placedGeoms = floorRooms
        .where((r) => r.planPlacement?.isPlaced == true)
        .map((r) => _buildRoomGeom(r, r.planPlacement!))
        .toList();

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

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        // Top Floor Selector + Export DXF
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
                                setState(() => _selectedRoomId = null);
                              }
                            },
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(width: 6),
                    IconButton(
                      onPressed: _renameFloor,
                      icon: const Icon(Icons.edit_outlined),
                      tooltip: 'Rinomina piano',
                    ),
                    FilledButton.tonal(
                      onPressed: _addFloor,
                      child: const Text('+ Piano'),
                    ),
                  ],
                ),
                const SizedBox(height: 8),
                Wrap(
                  spacing: 8,
                  runSpacing: 6,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    if (_underlayFloor != null)
                      FilterChip(
                        label: Text('Mostra ${_underlayFloor!.name}'),
                        selected: _showUnderlay,
                        onSelected: (v) => setState(() => _showUnderlay = v),
                      ),
                    FilterChip(
                      avatar: const Icon(Icons.bolt, size: 15),
                      label: const Text('Calamita'),
                      selected: _snapEnabled,
                      onSelected: (v) => setState(() => _snapEnabled = v),
                    ),
                    FilterChip(
                      avatar: const Icon(Icons.open_with, size: 15),
                      label: const Text('Sposta intero piano'),
                      selected: _moveWholeFloor,
                      onSelected: (v) => setState(() => _moveWholeFloor = v),
                    ),
                    FilledButton.icon(
                      style: FilledButton.styleFrom(
                          backgroundColor: const Color(0xFFE30613)),
                      onPressed: widget.onExportDxf,
                      icon: const Icon(Icons.download, size: 16),
                      label: const Text('Esporta DXF'),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
        const SizedBox(height: 8),

        // Room tray
        SizedBox(
          height: 40,
          child: ListView.separated(
            scrollDirection: Axis.horizontal,
            itemCount: floorRooms.length,
            separatorBuilder: (_, __) => const SizedBox(width: 6),
            itemBuilder: (_, idx) {
              final r = floorRooms[idx];
              final isPlaced = r.planPlacement?.isPlaced == true;
              final isSel = r.id == _selectedRoomId;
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
                backgroundColor: isSel ? const Color(0xFFE30613) : null,
                label: Text(
                  r.isStairwell ? '${r.name} (Scale)' : r.name,
                  style: TextStyle(
                    color: isSel ? Colors.white : null,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                onPressed: () => _placeOrSelectRoom(r),
              );
            },
          ),
        ),
        const SizedBox(height: 8),

        // Assembly CAD Canvas
        SizedBox(
          height: 360,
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
                    color: widget.isDarkTheme
                        ? const Color(0xFF3A342E)
                        : const Color(0xFFD6D1C7),
                  ),
                ),
                clipBehavior: Clip.antiAlias,
                child: Stack(
                  fit: StackFit.expand,
                  children: [
                    GestureDetector(
                      onPanStart: (d) {
                        _lastPointerPos = d.localPosition;
                        if (_moveWholeFloor) {
                          setState(() => _isDraggingFloor = true);
                          return;
                        }
                        final world = Point2D(
                          (d.localPosition.dx - tf.offsetX) / tf.scale,
                          (d.localPosition.dy - tf.offsetY) / tf.scale,
                        );
                        String? hitId;
                        for (final g in placedGeoms.reversed) {
                          if (_pointInPoly(world, g.outerCorners)) {
                            hitId = g.room.id;
                            break;
                          }
                        }
                        setState(() {
                          _draggingRoomId = hitId;
                          if (hitId != null) _selectedRoomId = hitId;
                        });
                      },
                      onPanUpdate: (d) =>
                          _onPanUpdateCanvas(d, placedGeoms, underlayGeoms, tf),
                      onPanEnd: (_) => setState(() {
                        _draggingRoomId = null;
                        _isDraggingFloor = false;
                        _lastPointerPos = null;
                        _snapIndicator = null;
                        _collinearGuide = null;
                      }),
                      child: CustomPaint(
                        painter: _FloorPlanPainter(
                          activeGeoms: placedGeoms,
                          underlayGeoms: underlayGeoms,
                          selectedRoomId: _selectedRoomId,
                          tf: tf,
                          snapIndicator: _snapIndicator,
                          collinearGuide: _collinearGuide,
                        ),
                        child: const SizedBox.expand(),
                      ),
                    ),
                    Positioned(
                      right: 8,
                      top: 8,
                      child: Column(
                        children: [
                          _CanvasIconBtn(
                            icon: Icons.add,
                            onTap: () => setState(
                                () => _zoom = (_zoom * 1.25).clamp(0.3, 6.0).toDouble()),
                          ),
                          const SizedBox(height: 4),
                          _CanvasIconBtn(
                            icon: Icons.remove,
                            onTap: () => setState(
                                () => _zoom = (_zoom / 1.25).clamp(0.3, 6.0).toDouble()),
                          ),
                          const SizedBox(height: 4),
                          _CanvasIconBtn(
                            icon: Icons.fit_screen,
                            onTap: () => setState(() {
                              _zoom = 1.0;
                              _panOffset = Offset.zero;
                            }),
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
                            color: const Color(0xFF16A34A),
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
                    onPressed: () => _rotateWholeFloor(-90),
                    child: const Text('-90°'),
                  ),
                  OutlinedButton(
                    onPressed: () => _rotateWholeFloor(-1),
                    child: const Text('-1°'),
                  ),
                  OutlinedButton(
                    onPressed: () => _rotateWholeFloor(1),
                    child: const Text('+1°'),
                  ),
                  OutlinedButton(
                    onPressed: () => _rotateWholeFloor(90),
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
                          '${selectedRoom.name} · ${selectedRoom.planPlacement!.rotationDeg.toStringAsFixed(0)}°',
                          style: const TextStyle(fontWeight: FontWeight.w700),
                        ),
                      ),
                      FilterChip(
                        label: const Text('Vano scale'),
                        selected: selectedRoom.isStairwell,
                        onSelected: (v) {
                          widget.onChangeInternalData(
                            widget.internalData.copyWith(
                              rooms: widget.internalData.rooms
                                  .map((r) => r.id == selectedRoom.id
                                      ? r.copyWith(isStairwell: v)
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
                            value: selectedRoom.planPlacement!.rotationDeg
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
                  ],
                ],
              ),
            ),
          ),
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
          (p.x < (xj - xi) * (p.y - yi) / ((yj - yi) == 0 ? 1e-9 : (yj - yi)) + xi);
      if (intersect) inside = !inside;
    }
    return inside;
  }
}

class _FloorPlanPainter extends CustomPainter {
  final List<_FloorRoomGeom> activeGeoms;
  final List<_FloorRoomGeom> underlayGeoms;
  final String? selectedRoomId;
  final ({double scale, double offsetX, double offsetY}) tf;
  final ({Point2D pt, String label})? snapIndicator;
  final ({Point2D a, Point2D b})? collinearGuide;

  _FloorPlanPainter({
    required this.activeGeoms,
    required this.underlayGeoms,
    required this.selectedRoomId,
    required this.tf,
    required this.snapIndicator,
    required this.collinearGuide,
  });

  Offset _toPx(Point2D p) => Offset(p.x * tf.scale + tf.offsetX, p.y * tf.scale + tf.offsetY);

  @override
  void paint(Canvas canvas, Size size) {
    // Metric architectural background grid (0.5m minor, 1.0m major)
    const stepM = 0.5;
    final minorPaint = Paint()
      ..color = const Color(0xFF94A3B8).withAlpha(28)
      ..strokeWidth = 0.65;
    final majorPaint = Paint()
      ..color = const Color(0xFF64748B).withAlpha(48)
      ..strokeWidth = 1.0;

    final leftW = (-tf.offsetX / tf.scale / stepM).floorToDouble() * stepM;
    final rightW =
        ((size.width - tf.offsetX) / tf.scale / stepM).ceilToDouble() * stepM;
    for (double x = leftW; x <= rightW; x += stepM) {
      final isMajor = ((x * 2).round() % 2 == 0);
      final px = x * tf.scale + tf.offsetX;
      canvas.drawLine(
          Offset(px, 0), Offset(px, size.height), isMajor ? majorPaint : minorPaint);
    }
    final topW = (-tf.offsetY / tf.scale / stepM).floorToDouble() * stepM;
    final bottomW =
        ((size.height - tf.offsetY) / tf.scale / stepM).ceilToDouble() * stepM;
    for (double y = topW; y <= bottomW; y += stepM) {
      final isMajor = ((y * 2).round() % 2 == 0);
      final py = y * tf.scale + tf.offsetY;
      canvas.drawLine(
          Offset(0, py), Offset(size.width, py), isMajor ? majorPaint : minorPaint);
    }

    // Tracing paper underlay floor
    for (final g in underlayGeoms) {
      _drawRoom(canvas, g, isUnderlay: true, isSelected: false);
    }
    // Active floor rooms
    for (final g in activeGeoms) {
      _drawRoom(canvas, g,
          isUnderlay: false, isSelected: g.room.id == selectedRoomId);
    }

    if (collinearGuide != null) {
      canvas.drawLine(
        _toPx(collinearGuide!.a),
        _toPx(collinearGuide!.b),
        Paint()
          ..color = const Color(0xFF0284C7)
          ..strokeWidth = 1.6,
      );
    }
    if (snapIndicator != null) {
      final center = _toPx(snapIndicator!.pt);
      canvas.drawCircle(
        center,
        14,
        Paint()
          ..color = const Color(0xFF16A34A).withAlpha(140)
          ..style = PaintingStyle.stroke
          ..strokeWidth = 2.0,
      );
      canvas.drawCircle(
        center,
        6.5,
        Paint()..color = const Color(0xFF16A34A),
      );
    }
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
            ? const Color(0xFFE30613).withAlpha(28)
            : const Color(0xFFFFFFFF).withAlpha(225));
    final innerPath = Path()
      ..moveTo(_toPx(g.innerVerts.first).dx, _toPx(g.innerVerts.first).dy);
    for (final p in g.innerVerts.skip(1)) {
      innerPath.lineTo(_toPx(p).dx, _toPx(p).dy);
    }
    innerPath.close();
    canvas.drawPath(innerPath, Paint()..color = fillCol);

    for (final f in g.frames) {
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
              : (isSelected
                  ? const Color(0xFFFCA5A5)
                  : const Color(0xFFCBD5E1)),
      );
      final linePaint = Paint()
        ..color = isUnderlay
            ? Colors.grey.withAlpha(140)
            : (isSelected
                ? const Color(0xFFE30613)
                : const Color(0xFF1E293B))
        ..strokeWidth = isSelected ? 2.0 : 1.4;
      canvas.drawLine(_toPx(f.innerA), _toPx(f.innerB), linePaint);
      canvas.drawLine(_toPx(f.outerA), _toPx(f.outerB), linePaint);
    }

    if (!isUnderlay) {
      final cPx = _toPx(g.center);
      final tp = TextPainter(
        text: TextSpan(
          text: '${g.room.name}\n${g.solved.areaSqm.toStringAsFixed(1)} mq',
          style: TextStyle(
            color: isSelected
                ? const Color(0xFFE30613)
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
