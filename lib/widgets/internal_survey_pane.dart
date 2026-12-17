import 'dart:io';
import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';
import '../models/survey_models.dart';
import '../services/internal_geometry.dart';
import 'photo_preview_modal.dart';
import 'room_sketch_canvas.dart';
import 'scaled_plan_editor_modal.dart';

class InternalSurveyPane extends StatefulWidget {
  final InternalSurveyData internalData;
  final PhotoSource photoSource;
  final DistoModel distoModel;
  final bool isDarkTheme;
  final bool isClosed;
  final ValueChanged<InternalSurveyData> onChangeInternalData;

  const InternalSurveyPane({
    super.key,
    required this.internalData,
    required this.photoSource,
    this.distoModel = DistoModel.classic,
    required this.isDarkTheme,
    this.isClosed = false,
    required this.onChangeInternalData,
  });

  @override
  State<InternalSurveyPane> createState() => _InternalSurveyPaneState();
}

class _InternalSurveyPaneState extends State<InternalSurveyPane> {
  final ImagePicker _picker = ImagePicker();
  late final TextEditingController _roomNameCtrl;
  late final TextEditingController _ceilingCtrl;
  late final TextEditingController _roomNotesCtrl;
  late final TextEditingController _wallTotalCtrl;
  String? _lastRoomId;
  String? _lastWallId;
  bool _showPartialsChain = true;

  @override
  void initState() {
    super.initState();
    _roomNameCtrl = TextEditingController();
    _ceilingCtrl = TextEditingController();
    _roomNotesCtrl = TextEditingController();
    _wallTotalCtrl = TextEditingController();
  }

  @override
  void dispose() {
    _roomNameCtrl.dispose();
    _ceilingCtrl.dispose();
    _roomNotesCtrl.dispose();
    _wallTotalCtrl.dispose();
    super.dispose();
  }

  void _syncControllers(InternalRoom room, InternalWall? wall) {
    if (_lastRoomId != room.id) {
      _lastRoomId = room.id;
      _roomNameCtrl.text = room.name;
      _ceilingCtrl.text = room.ceilingHeightM;
      _roomNotesCtrl.text = room.notes;
    }
    if (_lastWallId != wall?.id) {
      _lastWallId = wall?.id;
      _wallTotalCtrl.text = wall?.totalLengthM ?? '';
    }
  }

  void _updateRoom(InternalRoom updatedRoom) {
    widget.onChangeInternalData(
      widget.internalData.copyWith(
        rooms: widget.internalData.rooms
            .map((r) => r.id == updatedRoom.id ? updatedRoom : r)
            .toList(),
      ),
    );
  }

  ImageSource get _pickerSrc => widget.photoSource == PhotoSource.gallery
      ? ImageSource.gallery
      : ImageSource.camera;

  Future<void> _pickRoomPhoto(InternalRoom room) async {
    if (widget.isClosed) return;
    final picked = await _picker.pickImage(source: _pickerSrc, imageQuality: 85);
    if (picked == null || !mounted) return;
    _updateRoom(
      room.copyWith(
        sketchMode: 'PHOTO',
        sketchPhotoPath: picked.path,
        photoZoom: 1.0,
        photoPanX: 0.0,
        photoPanY: 0.0,
        updatedAtMillis: DateTime.now().millisecondsSinceEpoch,
      ),
    );
  }

  Future<void> _pickWallTotalPhoto(InternalRoom room, InternalWall wall) async {
    if (widget.isClosed) return;
    final picked = await _picker.pickImage(source: _pickerSrc, imageQuality: 85);
    if (picked == null || !mounted) return;
    final nextWalls = room.walls
        .map((w) => w.id == wall.id
            ? w.copyWith(totalScreenImgPath: picked.path)
            : w)
        .toList();
    _updateRoom(room.copyWith(
      walls: nextWalls,
      updatedAtMillis: DateTime.now().millisecondsSinceEpoch,
    ));
  }

  Future<void> _pickSegmentPhoto(
    InternalRoom room,
    InternalWall wall,
    WallSegment seg, {
    required bool isOpeningPhoto,
  }) async {
    if (widget.isClosed) return;
    final picked = await _picker.pickImage(source: _pickerSrc, imageQuality: 85);
    if (picked == null || !mounted) return;
    final nextSegs = wall.segments
        .map((s) => s.id == seg.id
            ? (isOpeningPhoto
                ? s.copyWith(openingPhotoPath: picked.path)
                : s.copyWith(screenImgPath: picked.path))
            : s)
        .toList();
    final nextWalls = room.walls
        .map((w) => w.id == wall.id ? w.copyWith(segments: nextSegs) : w)
        .toList();
    _updateRoom(room.copyWith(
      walls: nextWalls,
      updatedAtMillis: DateTime.now().millisecondsSinceEpoch,
    ));
  }

  Future<void> _pickDiagonalPhoto(InternalRoom room, RoomDiagonal diag) async {
    if (widget.isClosed) return;
    final picked = await _picker.pickImage(source: _pickerSrc, imageQuality: 85);
    if (picked == null || !mounted) return;
    final nextDiags = room.diagonals
        .map((d) =>
            d.id == diag.id ? d.copyWith(screenImgPath: picked.path) : d)
        .toList();
    _updateRoom(room.copyWith(
      diagonals: nextDiags,
      updatedAtMillis: DateTime.now().millisecondsSinceEpoch,
    ));
  }

  Future<void> _addFloorDialog(List<InternalFloor> floors) async {
    final nextOrder = floors.isEmpty ? 0 : floors.last.orderIndex + 1;
    final ctrl = TextEditingController(
        text: nextOrder == 0 ? 'Piano Terra' : 'Piano $nextOrder');
    final name = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Aggiungi nuovo piano'),
        content: TextField(
          controller: ctrl,
          autofocus: true,
          decoration: const InputDecoration(
            labelText: 'Nome piano',
            hintText: 'es. Piano 1, Mansarda, Interrato',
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
            child: const Text('Crea Piano'),
          ),
        ],
      ),
    );
    ctrl.dispose();
    if (name == null || name.trim().isEmpty) return;
    final nf = InternalFloor(
      id: makeInternalId('floor'),
      name: name.trim(),
      orderIndex: nextOrder,
    );
    final nr = createEmptyRoom(nf.id, 1);
    widget.onChangeInternalData(
      widget.internalData.copyWith(
        floors: [...widget.internalData.floors, nf],
        rooms: [...widget.internalData.rooms, nr],
        activeFloorId: nf.id,
        activeRoomId: nr.id,
        activeWallId: nr.walls.first.id,
      ),
    );
  }

  Future<void> _renameFloorDialog(InternalFloor floor) async {
    final ctrl = TextEditingController(text: floor.name);
    final next = await showDialog<String>(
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
            child: const Text('Salva nome'),
          ),
        ],
      ),
    );
    ctrl.dispose();
    if (next != null && next.trim().isNotEmpty) {
      widget.onChangeInternalData(
        widget.internalData.copyWith(
          floors: widget.internalData.floors
              .map((f) => f.id == floor.id ? f.copyWith(name: next.trim()) : f)
              .toList(),
        ),
      );
    }
  }

  Future<void> _addRoomDialog(
      InternalFloor activeFloor, List<InternalRoom> floorRooms) async {
    final ctrl = TextEditingController(text: 'Vano ${floorRooms.length + 1}');
    final name = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text('Aggiungi vano a ${activeFloor.name}'),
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
            child: const Text('Crea Vano'),
          ),
        ],
      ),
    );
    ctrl.dispose();
    if (name == null || name.trim().isEmpty) return;
    final nr = createEmptyRoom(activeFloor.id, floorRooms.length + 1)
        .copyWith(name: name.trim());
    widget.onChangeInternalData(
      widget.internalData.copyWith(
        rooms: [...widget.internalData.rooms, nr],
        activeRoomId: nr.id,
        activeWallId: nr.walls.first.id,
      ),
    );
  }

  Future<void> _deleteRoom(
      InternalRoom room, List<InternalRoom> floorRooms) async {
    if (floorRooms.length <= 1 || widget.isClosed) return;
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text('Eliminare "${room.name}"?'),
        content: const Text(
          'Tutti i muri, le diagonali e le foto di questo vano saranno rimossi.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: const Text('Annulla'),
          ),
          FilledButton(
            style:
                FilledButton.styleFrom(backgroundColor: const Color(0xFFDC2626)),
            onPressed: () => Navigator.of(ctx).pop(true),
            child: const Text('Elimina'),
          ),
        ],
      ),
    );
    if (ok != true || !mounted) return;
    final remaining =
        widget.internalData.rooms.where((r) => r.id != room.id).toList();
    final sameFloorRemaining =
        remaining.where((r) => r.floorId == room.floorId).toList();
    final nextRoom =
        sameFloorRemaining.isNotEmpty ? sameFloorRemaining.first : remaining.first;
    widget.onChangeInternalData(
      widget.internalData.copyWith(
        rooms: remaining,
        passages: widget.internalData.passages
            .where((p) => p.fromRoomId != room.id && p.toRoomId != room.id)
            .toList(),
        activeRoomId: nextRoom.id,
        activeWallId: nextRoom.walls.first.id,
      ),
    );
  }

  Future<void> _addPassageDialog() async {
    final rooms = widget.internalData.rooms;
    if (rooms.length < 2 || widget.isClosed) return;
    String fromId = rooms[0].id;
    String toId = rooms[1].id;
    final labelCtrl = TextEditingController(text: 'Porta');
    final thickCtrl = TextEditingController(text: '0.30');

    final created = await showDialog<RoomPassage>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setLocal) => AlertDialog(
          title: const Text('Nuovo collegamento tra stanze'),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              DropdownButtonFormField<String>(
                value: fromId,
                decoration: const InputDecoration(
                  labelText: 'Da vano',
                  border: OutlineInputBorder(),
                  isDense: true,
                ),
                items: rooms
                    .map((r) => DropdownMenuItem(value: r.id, child: Text(r.name)))
                    .toList(),
                onChanged: (v) {
                  if (v != null) setLocal(() => fromId = v);
                },
              ),
              const SizedBox(height: 8),
              DropdownButtonFormField<String>(
                value: toId,
                decoration: const InputDecoration(
                  labelText: 'A vano',
                  border: OutlineInputBorder(),
                  isDense: true,
                ),
                items: rooms
                    .map((r) => DropdownMenuItem(value: r.id, child: Text(r.name)))
                    .toList(),
                onChanged: (v) {
                  if (v != null) setLocal(() => toId = v);
                },
              ),
              const SizedBox(height: 8),
              TextField(
                controller: labelCtrl,
                decoration: const InputDecoration(
                  labelText: 'Varco (es. Porta ingresso)',
                  border: OutlineInputBorder(),
                  isDense: true,
                ),
              ),
              const SizedBox(height: 8),
              TextField(
                controller: thickCtrl,
                keyboardType:
                    const TextInputType.numberWithOptions(decimal: true),
                decoration: const InputDecoration(
                  labelText: 'Spessore murario (m)',
                  border: OutlineInputBorder(),
                  isDense: true,
                ),
              ),
            ],
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(ctx).pop(),
              child: const Text('Annulla'),
            ),
            FilledButton(
              style: FilledButton.styleFrom(
                  backgroundColor: const Color(0xFFE30613)),
              onPressed: () {
                if (fromId == toId) return;
                final fromRoom = rooms.firstWhere((r) => r.id == fromId);
                Navigator.of(ctx).pop(
                  RoomPassage(
                    id: makeInternalId('pass'),
                    floorId: fromRoom.floorId,
                    fromRoomId: fromId,
                    toRoomId: toId,
                    openingLabel: labelCtrl.text.trim().isEmpty
                        ? 'Varco'
                        : labelCtrl.text.trim(),
                    wallThicknessM: thickCtrl.text.trim().isEmpty
                        ? '0.30'
                        : thickCtrl.text.trim().replaceAll(',', '.'), timestampMillis: 0,
                  ),
                );
              },
              child: const Text('Aggiungi'),
            ),
          ],
        ),
      ),
    );
    labelCtrl.dispose();
    thickCtrl.dispose();
    if (created != null) {
      widget.onChangeInternalData(
        widget.internalData.copyWith(
          passages: [...widget.internalData.passages, created],
        ),
      );
    }
  }

  void _stepWall(InternalRoom room, InternalWall activeWall, int delta) {
    final idx = room.walls.indexWhere((w) => w.id == activeWall.id);
    if (idx < 0 || room.walls.isEmpty) return;
    final nextIdx =
        (idx + delta + room.walls.length) % room.walls.length;
    widget.onChangeInternalData(
      widget.internalData.copyWith(activeWallId: room.walls[nextIdx].id),
    );
  }

  @override
  Widget build(BuildContext context) {
    final isDark = widget.isDarkTheme;
    final cardBg = isDark ? const Color(0xFF1E1B18) : Colors.white;
    final borderCol =
        isDark ? const Color(0xFF332E29) : const Color(0xFFDCD8D0);

    final floors = [...widget.internalData.floors]
      ..sort((a, b) => a.orderIndex.compareTo(b.orderIndex));
    final activeFloor = floors.firstWhere(
      (f) => f.id == widget.internalData.activeFloorId,
      orElse: () => floors.first,
    );
    final floorRooms = widget.internalData.rooms
        .where((r) => r.floorId == activeFloor.id)
        .toList();
    final activeRoom = floorRooms.firstWhere(
      (r) => r.id == widget.internalData.activeRoomId,
      orElse: () => floorRooms.isNotEmpty
          ? floorRooms.first
          : createEmptyRoom(activeFloor.id, 1),
    );
    final activeWall = activeRoom.walls.firstWhere(
      (w) => w.id == widget.internalData.activeWallId,
      orElse: () => activeRoom.walls.first,
    );
    final activeWallIdx =
        activeRoom.walls.indexWhere((w) => w.id == activeWall.id);

    _syncControllers(activeRoom, activeWall);
    final solved = solveRoomPolygon(activeRoom);
    final wallEval = evaluateWallChain(activeWall);

    final hasPhoto = activeRoom.sketchPhotoPath != null &&
        activeRoom.sketchPhotoPath!.isNotEmpty &&
        File(activeRoom.sketchPhotoPath!).existsSync();

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        // 1. PIANO + VANO selector card
        Container(
          padding: const EdgeInsets.all(12),
          decoration: BoxDecoration(
            color: cardBg,
            borderRadius: BorderRadius.circular(18),
            border: Border.all(color: borderCol),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  const Icon(Icons.layers_outlined,
                      size: 16, color: Color(0xFF64748B)),
                  const SizedBox(width: 6),
                  const Text(
                    'PIANO:',
                    style: TextStyle(
                      fontSize: 11.5,
                      fontWeight: FontWeight.w700,
                      color: Color(0xFF64748B),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: SingleChildScrollView(
                      scrollDirection: Axis.horizontal,
                      child: Row(
                        children: floors.map((fl) {
                          final sel = fl.id == activeFloor.id;
                          return Padding(
                            padding: const EdgeInsets.only(right: 6),
                            child: InkWell(
                              borderRadius: BorderRadius.circular(8),
                              onTap: () {
                                final rInFloor = widget.internalData.rooms
                                    .where((r) => r.floorId == fl.id)
                                    .toList();
                                final firstR =
                                    rInFloor.isNotEmpty ? rInFloor.first : null;
                                widget.onChangeInternalData(
                                  widget.internalData.copyWith(
                                    activeFloorId: fl.id,
                                    activeRoomId: firstR?.id,
                                    activeWallId: firstR?.walls.first.id,
                                  ),
                                );
                              },
                              child: Container(
                                padding: const EdgeInsets.symmetric(
                                    horizontal: 11, vertical: 6),
                                decoration: BoxDecoration(
                                  color: sel
                                      ? const Color(0xFF1F242B)
                                      : const Color(0xFFF1F5F9),
                                  borderRadius: BorderRadius.circular(8),
                                ),
                                child: Text(
                                  fl.name,
                                  style: TextStyle(
                                    fontSize: 12.5,
                                    fontWeight: FontWeight.w700,
                                    color: sel
                                        ? Colors.white
                                        : const Color(0xFF334155),
                                  ),
                                ),
                              ),
                            ),
                          );
                        }).toList(),
                      ),
                    ),
                  ),
                  IconButton(
                    visualDensity: VisualDensity.compact,
                    onPressed: widget.isClosed
                        ? null
                        : () => _renameFloorDialog(activeFloor),
                    icon: const Icon(Icons.edit_outlined, size: 17),
                  ),
                  FilledButton.tonal(
                    style: FilledButton.styleFrom(
                      padding: const EdgeInsets.symmetric(
                          horizontal: 10, vertical: 6),
                      minimumSize: Size.zero,
                    ),
                    onPressed:
                        widget.isClosed ? null : () => _addFloorDialog(floors),
                    child: const Text('+ Piano',
                        style: TextStyle(
                            fontSize: 12, fontWeight: FontWeight.w700)),
                  ),
                ],
              ),
              const Divider(height: 16),
              Row(
                children: [
                  const Icon(Icons.explore_outlined,
                      size: 16, color: Color(0xFF64748B)),
                  const SizedBox(width: 6),
                  const Text(
                    'VANO:',
                    style: TextStyle(
                      fontSize: 11.5,
                      fontWeight: FontWeight.w700,
                      color: Color(0xFF64748B),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: SingleChildScrollView(
                      scrollDirection: Axis.horizontal,
                      child: Row(
                        children: floorRooms.map((rm) {
                          final sel = rm.id == activeRoom.id;
                          return Padding(
                            padding: const EdgeInsets.only(right: 6),
                            child: InkWell(
                              borderRadius: BorderRadius.circular(8),
                              onTap: () {
                                widget.onChangeInternalData(
                                  widget.internalData.copyWith(
                                    activeRoomId: rm.id,
                                    activeWallId: rm.walls.first.id,
                                  ),
                                );
                              },
                              child: Container(
                                padding: const EdgeInsets.symmetric(
                                    horizontal: 11, vertical: 6),
                                decoration: BoxDecoration(
                                  color: sel
                                      ? const Color(0xFFE30613)
                                      : const Color(0xFFF1F5F9),
                                  borderRadius: BorderRadius.circular(8),
                                ),
                                child: Text(
                                  rm.name,
                                  style: TextStyle(
                                    fontSize: 12.5,
                                    fontWeight: FontWeight.w700,
                                    color: sel
                                        ? Colors.white
                                        : const Color(0xFF334155),
                                  ),
                                ),
                              ),
                            ),
                          );
                        }).toList(),
                      ),
                    ),
                  ),
                  if (floorRooms.length > 1 && !widget.isClosed)
                    IconButton(
                      visualDensity: VisualDensity.compact,
                      tooltip: 'Elimina vano',
                      onPressed: () => _deleteRoom(activeRoom, floorRooms),
                      icon: const Icon(Icons.delete_outline,
                          size: 18, color: Color(0xFFDC2626)),
                    ),
                  FilledButton.tonal(
                    style: FilledButton.styleFrom(
                      padding: const EdgeInsets.symmetric(
                          horizontal: 10, vertical: 6),
                      minimumSize: Size.zero,
                    ),
                    onPressed: widget.isClosed
                        ? null
                        : () => _addRoomDialog(activeFloor, floorRooms),
                    child: const Text('+ Vano',
                        style: TextStyle(
                            fontSize: 12, fontWeight: FontWeight.w700)),
                  ),
                ],
              ),
              const SizedBox(height: 10),
              Row(
                children: [
                  Expanded(
                    child: TextField(
                      controller: _roomNameCtrl,
                      enabled: !widget.isClosed,
                      decoration: const InputDecoration(
                        labelText: 'Nome vano',
                        isDense: true,
                        border: OutlineInputBorder(),
                      ),
                      onChanged: (v) =>
                          _updateRoom(activeRoom.copyWith(name: v)),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: TextField(
                      controller: _ceilingCtrl,
                      enabled: !widget.isClosed,
                      keyboardType:
                          const TextInputType.numberWithOptions(decimal: true),
                      decoration: const InputDecoration(
                        labelText: 'H soffitto (m)',
                        hintText: 'es. 2.70',
                        isDense: true,
                        border: OutlineInputBorder(),
                      ),
                      onChanged: (v) =>
                          _updateRoom(activeRoom.copyWith(ceilingHeightM: v)),
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
        const SizedBox(height: 10),

        // 2. Mode cards (Disegna schizzo a mano / Foto vano smartphone)
        Row(
          children: [
            Expanded(
              child: _ModeChoiceCard(
                active: activeRoom.sketchMode == 'DRAW',
                icon: Icons.draw_outlined,
                title: 'Disegna schizzo a mano',
                subtitle: 'Traccia perimetro col dito',
                onTap: () =>
                    _updateRoom(activeRoom.copyWith(sketchMode: 'DRAW')),
              ),
            ),
            const SizedBox(width: 8),
            Expanded(
              child: _ModeChoiceCard(
                active: activeRoom.sketchMode == 'PHOTO',
                icon: Icons.photo_camera_outlined,
                title: 'Foto vano smartphone',
                subtitle: hasPhoto
                    ? 'Foto caricata · Zoom e vertici'
                    : 'Carica foto e piazza vertici',
                hasDot: hasPhoto,
                onTap: () {
                  if (activeRoom.sketchMode != 'PHOTO') {
                    _updateRoom(activeRoom.copyWith(sketchMode: 'PHOTO'));
                  } else if (!hasPhoto && !widget.isClosed) {
                    _pickRoomPhoto(activeRoom);
                  }
                },
              ),
            ),
          ],
        ),
        const SizedBox(height: 10),

        // 3. Interactive Sketch Canvas with Magnifier Loupe
        RoomSketchCanvas(
          room: activeRoom,
          activeWallId: activeWall.id,
          isDarkTheme: isDark,
          isClosed: widget.isClosed,
          onChangeVertices: (nextVerts) {
            final nextWalls =
                buildWallsFromSketchVertices(nextVerts, activeRoom.walls);
            final nextDiags = getRecommendedDiagonalsForVertices(
                nextVerts, activeRoom.diagonals);
            _updateRoom(
              activeRoom.copyWith(
                sketchVertices: nextVerts,
                walls: nextWalls,
                diagonals: nextDiags,
                updatedAtMillis: DateTime.now().millisecondsSinceEpoch,
              ),
            );
          },
          onSelectWall: (wId) => widget.onChangeInternalData(
            widget.internalData.copyWith(activeWallId: wId),
          ),
          onPickPhoto: () => _pickRoomPhoto(activeRoom),
          onUpdatePhotoTransform: (tf) => _updateRoom(
            activeRoom.copyWith(
              photoZoom: tf.zoom,
              photoPanX: tf.panX,
              photoPanY: tf.panY,
            ),
          ),
          onClearPhoto: () => _updateRoom(
            activeRoom.copyWith(clearSketchPhotoPath: true),
          ),
        ),
        const SizedBox(height: 10),

        // 4. MISURAZIONE PARETE ATTIVA & CATENA PARZIALI / APERTURE
        Container(
          padding: const EdgeInsets.all(12),
          decoration: BoxDecoration(
            color: cardBg,
            borderRadius: BorderRadius.circular(16),
            border: Border.all(color: borderCol),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              // Carousel header + wall switcher
              Row(
                children: [
                  Container(
                    width: 10,
                    height: 10,
                    decoration: const BoxDecoration(
                      color: Color(0xFFE30613),
                      shape: BoxShape.circle,
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      activeWall.label,
                      style: const TextStyle(
                          fontSize: 14, fontWeight: FontWeight.w800),
                    ),
                  ),
                  IconButton(
                    visualDensity: VisualDensity.compact,
                    onPressed: () => _stepWall(activeRoom, activeWall, -1),
                    icon: const Icon(Icons.chevron_left),
                  ),
                  Text(
                    '${activeWallIdx + 1} / ${activeRoom.walls.length}',
                    style: const TextStyle(
                        fontFamily: 'monospace',
                        fontSize: 12,
                        fontWeight: FontWeight.w700),
                  ),
                  IconButton(
                    visualDensity: VisualDensity.compact,
                    onPressed: () => _stepWall(activeRoom, activeWall, 1),
                    icon: const Icon(Icons.chevron_right),
                  ),
                ],
              ),
              const SizedBox(height: 6),

              // Wall carousel pills
              SingleChildScrollView(
                scrollDirection: Axis.horizontal,
                child: Row(
                  children: activeRoom.walls.map((w) {
                    final sel = w.id == activeWall.id;
                    final ev = evaluateWallChain(w);
                    return Padding(
                      padding: const EdgeInsets.only(right: 6),
                      child: ChoiceChip(
                        selected: sel,
                        label: Text(
                          ev.effectiveLengthM != null
                              ? '${w.code}: ${ev.effectiveLengthM!.toStringAsFixed(2)}m'
                              : w.code,
                        ),
                        onSelected: (_) => widget.onChangeInternalData(
                          widget.internalData.copyWith(activeWallId: w.id),
                        ),
                      ),
                    );
                  }).toList(),
                ),
              ),
              const SizedBox(height: 8),

              // Total length input + DISTO camera capture + Avanti
              Row(
                children: [
                  Expanded(
                    child: TextField(
                      controller: _wallTotalCtrl,
                      enabled: !widget.isClosed,
                      keyboardType:
                          const TextInputType.numberWithOptions(decimal: true),
                      style: const TextStyle(
                        fontFamily: 'monospace',
                        fontSize: 18,
                        fontWeight: FontWeight.w800,
                      ),
                      decoration: InputDecoration(
                        labelText: 'Totale ${activeWall.code} (m)',
                        hintText: '0.000',
                        suffixText: 'm',
                        isDense: true,
                        border: const OutlineInputBorder(),
                      ),
                      onChanged: (v) {
                        final clean = sanitizeDistoMeasureInput(v);
                        final nextWalls = activeRoom.walls
                            .map((w) => w.id == activeWall.id
                                ? w.copyWith(totalLengthM: clean)
                                : w)
                            .toList();
                        _updateRoom(activeRoom.copyWith(
                          walls: nextWalls,
                          updatedAtMillis:
                              DateTime.now().millisecondsSinceEpoch,
                        ));
                      },
                    ),
                  ),
                  if (activeWall.totalScreenImgPath != null &&
                      File(activeWall.totalScreenImgPath!).existsSync()) ...[
                    const SizedBox(width: 6),
                    InkWell(
                      onTap: () => showPhotoPreviewModal(
                        context,
                        imagePath: activeWall.totalScreenImgPath!,
                        title: '${activeRoom.name} · ${activeWall.code} Totale',
                      ),
                      child: ClipRRect(
                        borderRadius: BorderRadius.circular(8),
                        child: Image.file(
                          File(activeWall.totalScreenImgPath!),
                          width: 42,
                          height: 42,
                          fit: BoxFit.cover,
                        ),
                      ),
                    ),
                  ],
                  const SizedBox(width: 6),
                  FilledButton.icon(
                    style: FilledButton.styleFrom(
                      backgroundColor: const Color(0xFFE30613),
                      padding: const EdgeInsets.symmetric(
                          horizontal: 10, vertical: 12),
                      minimumSize: Size.zero,
                    ),
                    onPressed: widget.isClosed
                        ? null
                        : () => _pickWallTotalPhoto(activeRoom, activeWall),
                    icon: const Icon(Icons.camera_alt_outlined, size: 16),
                    label: Text(
                      widget.distoModel == DistoModel.d5 ? 'D5' : 'DISTO',
                      style: const TextStyle(fontSize: 12),
                    ),
                  ),
                  const SizedBox(width: 6),
                  OutlinedButton(
                    onPressed: () => _stepWall(activeRoom, activeWall, 1),
                    child: const Text('Avanti'),
                  ),
                ],
              ),
              const SizedBox(height: 8),

              // Chain segments toggle & tolerance check
              InkWell(
                onTap: () =>
                    setState(() => _showPartialsChain = !_showPartialsChain),
                child: Padding(
                  padding: const EdgeInsets.symmetric(vertical: 4),
                  child: Row(
                    children: [
                      const Icon(Icons.linear_scale,
                          size: 16, color: Color(0xFF0284C7)),
                      const SizedBox(width: 6),
                      Expanded(
                        child: Text(
                          'Parziali & Aperture (${activeWall.segments.length})',
                          style: const TextStyle(
                              fontSize: 12, fontWeight: FontWeight.w700),
                        ),
                      ),
                      if (wallEval.deltaMm != null)
                        Container(
                          padding: const EdgeInsets.symmetric(
                              horizontal: 7, vertical: 2),
                          decoration: BoxDecoration(
                            color: (wallEval.status ==
                                        WallClosureStatus.outOfTolerance
                                    ? const Color(0xFFEA580C)
                                    : const Color(0xFF16A34A))
                                .withAlpha(24),
                            borderRadius: BorderRadius.circular(6),
                          ),
                          child: Text(
                            'Scarto ${wallEval.deltaMm! >= 0 ? "+" : ""}${wallEval.deltaMm} mm',
                            style: TextStyle(
                              fontFamily: 'monospace',
                              fontSize: 11,
                              fontWeight: FontWeight.w800,
                              color: wallEval.status ==
                                      WallClosureStatus.outOfTolerance
                                  ? const Color(0xFFEA580C)
                                  : const Color(0xFF15803D),
                            ),
                          ),
                        ),
                      Icon(_showPartialsChain
                          ? Icons.keyboard_arrow_up
                          : Icons.keyboard_arrow_down),
                    ],
                  ),
                ),
              ),

              if (_showPartialsChain) ...[
                const SizedBox(height: 6),
                Wrap(
                  spacing: 6,
                  runSpacing: 6,
                  children: [
                    ActionChip(
                      label: const Text('Parete cieca',
                          style: TextStyle(fontSize: 11)),
                      onPressed: widget.isClosed
                          ? null
                          : () {
                              final nextSegs =
                                  buildPresetSegments(WallChainPreset.cieca);
                              final nextWalls = activeRoom.walls
                                  .map((w) => w.id == activeWall.id
                                      ? w.copyWith(segments: nextSegs)
                                      : w)
                                  .toList();
                              _updateRoom(activeRoom.copyWith(walls: nextWalls));
                            },
                    ),
                    ActionChip(
                      label: const Text('1 Apertura',
                          style: TextStyle(fontSize: 11)),
                      onPressed: widget.isClosed
                          ? null
                          : () {
                              final nextSegs = buildPresetSegments(
                                  WallChainPreset.oneApertura);
                              final nextWalls = activeRoom.walls
                                  .map((w) => w.id == activeWall.id
                                      ? w.copyWith(segments: nextSegs)
                                      : w)
                                  .toList();
                              _updateRoom(activeRoom.copyWith(walls: nextWalls));
                            },
                    ),
                    ActionChip(
                      label: const Text('2 Aperture',
                          style: TextStyle(fontSize: 11)),
                      onPressed: widget.isClosed
                          ? null
                          : () {
                              final nextSegs = buildPresetSegments(
                                  WallChainPreset.twoAperture);
                              final nextWalls = activeRoom.walls
                                  .map((w) => w.id == activeWall.id
                                      ? w.copyWith(segments: nextSegs)
                                      : w)
                                  .toList();
                              _updateRoom(activeRoom.copyWith(walls: nextWalls));
                            },
                    ),
                    DropdownButton<int>(
                      value: activeWall.toleranceMm,
                      isDense: true,
                      underline: const SizedBox.shrink(),
                      items: const [5, 10, 15, 20, 30]
                          .map((mm) => DropdownMenuItem(
                              value: mm,
                              child: Text('Tol ±$mm mm',
                                  style: TextStyle(fontSize: 11.5))))
                          .toList(),
                      onChanged: widget.isClosed
                          ? null
                          : (mm) {
                              if (mm == null) return;
                              final nextWalls = activeRoom.walls
                                  .map((w) => w.id == activeWall.id
                                      ? w.copyWith(toleranceMm: mm)
                                      : w)
                                  .toList();
                              _updateRoom(activeRoom.copyWith(walls: nextWalls));
                            },
                    ),
                  ],
                ),
                const SizedBox(height: 8),
                ...activeWall.segments.map((seg) => _SegmentEditorCard(
                      key: ValueKey('${activeWall.id}_${seg.id}'),
                      segment: seg,
                      isClosed: widget.isClosed,
                      onChanged: (updatedSeg) {
                        final nextSegs = activeWall.segments
                            .map((s) => s.id == seg.id ? updatedSeg : s)
                            .toList();
                        final nextWalls = activeRoom.walls
                            .map((w) => w.id == activeWall.id
                                ? w.copyWith(segments: nextSegs)
                                : w)
                            .toList();
                        _updateRoom(activeRoom.copyWith(
                          walls: nextWalls,
                          updatedAtMillis:
                              DateTime.now().millisecondsSinceEpoch,
                        ));
                      },
                      onPickDistoPhoto: () => _pickSegmentPhoto(
                          activeRoom, activeWall, seg,
                          isOpeningPhoto: false),
                      onPickOpeningPhoto: () => _pickSegmentPhoto(
                          activeRoom, activeWall, seg,
                          isOpeningPhoto: true),
                      onDelete: () {
                        final nextSegs = activeWall.segments
                            .where((s) => s.id != seg.id)
                            .toList();
                        final nextWalls = activeRoom.walls
                            .map((w) => w.id == activeWall.id
                                ? w.copyWith(segments: nextSegs)
                                : w)
                            .toList();
                        _updateRoom(activeRoom.copyWith(walls: nextWalls));
                      },
                    )),
                const SizedBox(height: 6),
                Wrap(
                  spacing: 6,
                  runSpacing: 6,
                  children: [
                    OutlinedButton.icon(
                      onPressed: widget.isClosed
                          ? null
                          : () {
                              final nextSegs = [
                                ...activeWall.segments,
                                createSegment(
                                    WallSegmentKind.muro,
                                    activeWall.segments.length,
                                    OpeningType.muro,
                                    'Spalla ${activeWall.segments.length + 1}'),
                              ];
                              final nextWalls = activeRoom.walls
                                  .map((w) => w.id == activeWall.id
                                      ? w.copyWith(segments: nextSegs)
                                      : w)
                                  .toList();
                              _updateRoom(activeRoom.copyWith(walls: nextWalls));
                            },
                      icon: const Icon(Icons.add, size: 15),
                      label: const Text('+ Muro',
                          style: TextStyle(fontSize: 12)),
                    ),
                    OutlinedButton.icon(
                      onPressed: widget.isClosed
                          ? null
                          : () {
                              final nextSegs = [
                                ...activeWall.segments,
                                createSegment(WallSegmentKind.apertura,
                                    activeWall.segments.length,
                                    OpeningType.finestra,
                                    'Finestra'),
                              ];
                              final nextWalls = activeRoom.walls
                                  .map((w) => w.id == activeWall.id
                                      ? w.copyWith(segments: nextSegs)
                                      : w)
                                  .toList();
                              _updateRoom(activeRoom.copyWith(walls: nextWalls));
                            },
                      icon: const Icon(Icons.window_outlined, size: 15),
                      label: const Text('+ Finestra',
                          style: TextStyle(fontSize: 12)),
                    ),
                    OutlinedButton.icon(
                      onPressed: widget.isClosed
                          ? null
                          : () {
                              final nextSegs = [
                                ...activeWall.segments,
                                createSegment(WallSegmentKind.apertura,
                                activeWall.segments.length,
                                OpeningType.porta,
                                'Porta'),
                              ];
                              final nextWalls = activeRoom.walls
                                  .map((w) => w.id == activeWall.id
                                      ? w.copyWith(segments: nextSegs)
                                      : w)
                                  .toList();
                              _updateRoom(activeRoom.copyWith(walls: nextWalls));
                            },
                      icon: const Icon(Icons.door_front_door_outlined, size: 15),
                      label: const Text('+ Porta',
                          style: TextStyle(fontSize: 12)),
                    ),
                  ],
                ),
              ],
            ],
          ),
        ),
        const SizedBox(height: 10),

        // 5. VERIFICA SQUADRO & DIAGONALI + DISEGNO IN SCALA
        Container(
          padding: const EdgeInsets.all(12),
          decoration: BoxDecoration(
            color: cardBg,
            borderRadius: BorderRadius.circular(16),
            border: Border.all(color: borderCol),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  const Row(
                    children: [
                      Icon(Icons.explore_outlined,
                          size: 16, color: Color(0xFFE30613)),
                      SizedBox(width: 6),
                      Text(
                        'Verifica Squadro & Diagonali',
                        style: TextStyle(
                            fontSize: 13.5, fontWeight: FontWeight.w800),
                      ),
                    ],
                  ),
                  Text(
                    '${activeRoom.diagonals.where((d) => d.lengthM.trim().isNotEmpty).length} / ${activeRoom.diagonals.length}',
                    style:
                        const TextStyle(fontSize: 12, color: Color(0xFF64748B)),
                  ),
                ],
              ),
              const SizedBox(height: 8),

              // Diagnostic badge
              Container(
                padding: const EdgeInsets.all(10),
                decoration: BoxDecoration(
                  color: (solved.squarenessStatus == SquarenessStatus.squared
                          ? const Color(0xFF16A34A)
                          : const Color(0xFFD97706))
                      .withAlpha(20),
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(
                    color: (solved.squarenessStatus == SquarenessStatus.squared
                            ? const Color(0xFF16A34A)
                            : const Color(0xFFD97706))
                        .withAlpha(90),
                  ),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Icon(
                          solved.squarenessStatus == SquarenessStatus.squared
                              ? Icons.check_circle
                              : Icons.warning_amber_rounded,
                          size: 17,
                          color: solved.squarenessStatus ==
                                  SquarenessStatus.squared
                              ? const Color(0xFF16A34A)
                              : const Color(0xFFD97706),
                        ),
                        const SizedBox(width: 6),
                        Expanded(
                          child: Text(
                            solved.squarenessTitle,
                            style: const TextStyle(
                                fontSize: 12.5, fontWeight: FontWeight.w800),
                          ),
                        ),
                        Text(
                          '${solved.areaSqm.toStringAsFixed(2)} m²',
                          style: const TextStyle(
                            fontFamily: 'monospace',
                            fontSize: 12.5,
                            fontWeight: FontWeight.w800,
                            color: Color(0xFFE30613),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 3),
                    Text(
                      solved.squarenessDetail,
                      style: const TextStyle(fontSize: 11.5),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 8),

              if (activeRoom.diagonals.isNotEmpty)
                ...activeRoom.diagonals.map((d) {
                  return Padding(
                    padding: const EdgeInsets.only(bottom: 6),
                    child: _DiagonalInputRow(
                      key: ValueKey('${activeRoom.id}_${d.id}'),
                      label: formatDiagonalLabel(
                        d.fromVertexIndex,
                        d.toVertexIndex,
                        activeRoom.sketchVertices.length,
                        d.code,
                      ),
                      initialValue: d.lengthM,
                      screenImgPath: d.screenImgPath,
                      isClosed: widget.isClosed,
                      onPickPhoto: () => _pickDiagonalPhoto(activeRoom, d),
                      onChanged: (val) {
                        final clean = sanitizeDistoMeasureInput(val);
                        final nextDiags = activeRoom.diagonals
                            .map((item) => item.id == d.id
                                ? item.copyWith(lengthM: clean)
                                : item)
                            .toList();
                        _updateRoom(activeRoom.copyWith(
                          diagonals: nextDiags,
                          updatedAtMillis:
                              DateTime.now().millisecondsSinceEpoch,
                        ));
                      },
                    ),
                  );
                }),

              const SizedBox(height: 4),
              FilledButton.icon(
                style: FilledButton.styleFrom(
                    backgroundColor: const Color(0xFF1F242B)),
                onPressed: () {
                  showDialog<void>(
                    context: context,
                    builder: (_) => ScaledPlanEditorModal(
                      room: activeRoom,
                      isClosed: widget.isClosed,
                      onSaveRoom: _updateRoom,
                    ),
                  );
                },
                icon: const Icon(Icons.straighten,
                    size: 17, color: Color(0xFFE30613)),
                label: const Text(
                    'Disegno in scala (Spessori, Porte & Finestre)'),
              ),
            ],
          ),
        ),
        const SizedBox(height: 10),

        // 6. Collegamenti tra stanze & Note vano
        if (widget.internalData.rooms.length >= 2)
          Container(
            padding: const EdgeInsets.all(12),
            margin: const EdgeInsets.only(bottom: 10),
            decoration: BoxDecoration(
              color: cardBg,
              borderRadius: BorderRadius.circular(16),
              border: Border.all(color: borderCol),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    const Text(
                      'Collegamenti & Spessori murari',
                      style: TextStyle(
                          fontSize: 13, fontWeight: FontWeight.w800),
                    ),
                    FilledButton.tonal(
                      style: FilledButton.styleFrom(
                        padding: const EdgeInsets.symmetric(
                            horizontal: 10, vertical: 6),
                        minimumSize: Size.zero,
                      ),
                      onPressed: widget.isClosed ? null : _addPassageDialog,
                      child: const Text('+ Varco',
                          style: TextStyle(fontSize: 11.5)),
                    ),
                  ],
                ),
                if (widget.internalData.passages.isEmpty)
                  const Padding(
                    padding: EdgeInsets.only(top: 6),
                    child: Text(
                      'Nessun collegamento registrato tra le stanze.',
                      style: TextStyle(fontSize: 11.5, color: Color(0xFF64748B)),
                    ),
                  )
                else
                  ...widget.internalData.passages.map((p) {
                    final fromName = widget.internalData.rooms
                            .where((r) => r.id == p.fromRoomId)
                            .firstOrNull
                            ?.name ??
                        p.fromRoomId;
                    final toName = widget.internalData.rooms
                            .where((r) => r.id == p.toRoomId)
                            .firstOrNull
                            ?.name ??
                        p.toRoomId;
                    return ListTile(
                      dense: true,
                      contentPadding: EdgeInsets.zero,
                      leading: const Icon(Icons.door_front_door_outlined,
                          color: Color(0xFFEA580C), size: 18),
                      title: Text('$fromName ↔ $toName (${p.openingLabel})'),
                      subtitle: Text('Spessore muro: ${p.wallThicknessM} m'),
                      trailing: IconButton(
                        icon: const Icon(Icons.close,
                            size: 17, color: Color(0xFFDC2626)),
                        onPressed: widget.isClosed
                            ? null
                            : () => widget.onChangeInternalData(
                                  widget.internalData.copyWith(
                                    passages: widget.internalData.passages
                                        .where((e) => e.id != p.id)
                                        .toList(),
                                  ),
                                ),
                      ),
                    );
                  }),
              ],
            ),
          ),

        // Note vano
        Container(
          padding: const EdgeInsets.all(12),
          decoration: BoxDecoration(
            color: cardBg,
            borderRadius: BorderRadius.circular(16),
            border: Border.all(color: borderCol),
          ),
          child: TextField(
            controller: _roomNotesCtrl,
            enabled: !widget.isClosed,
            maxLines: 2,
            decoration: const InputDecoration(
              labelText: 'Note rilievo vano',
              hintText: 'Eventuali annotazioni su impianti, controsoffitti o fuorisquadro...',
              border: OutlineInputBorder(),
              isDense: true,
            ),
            onChanged: (v) => _updateRoom(activeRoom.copyWith(notes: v)),
          ),
        ),
      ],
    );
  }
}

class _SegmentEditorCard extends StatefulWidget {
  final WallSegment segment;
  final bool isClosed;
  final ValueChanged<WallSegment> onChanged;
  final VoidCallback onPickDistoPhoto;
  final VoidCallback onPickOpeningPhoto;
  final VoidCallback onDelete;

  const _SegmentEditorCard({
    super.key,
    required this.segment,
    required this.isClosed,
    required this.onChanged,
    required this.onPickDistoPhoto,
    required this.onPickOpeningPhoto,
    required this.onDelete,
  });

  @override
  State<_SegmentEditorCard> createState() => _SegmentEditorCardState();
}

class _SegmentEditorCardState extends State<_SegmentEditorCard> {
  late final TextEditingController _labelCtrl;
  late final TextEditingController _lenCtrl;
  late final TextEditingController _hCtrl;
  late final TextEditingController _hpCtrl;

  @override
  void initState() {
    super.initState();
    _labelCtrl = TextEditingController(text: widget.segment.label);
    _lenCtrl = TextEditingController(text: widget.segment.lengthM);
    _hCtrl = TextEditingController(text: widget.segment.openingHeightM);
    _hpCtrl = TextEditingController(text: widget.segment.sillHeightM);
  }

  @override
  void dispose() {
    _labelCtrl.dispose();
    _lenCtrl.dispose();
    _hCtrl.dispose();
    _hpCtrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final seg = widget.segment;
    final isOpening = seg.kind == WallSegmentKind.apertura;
    return Container(
      margin: const EdgeInsets.only(bottom: 6),
      padding: const EdgeInsets.all(8),
      decoration: BoxDecoration(
        color: isOpening
            ? const Color(0xFF0284C7).withAlpha(16)
            : Theme.of(context)
                .colorScheme
                .surfaceContainerHighest
                .withAlpha(80),
        borderRadius: BorderRadius.circular(10),
        border: Border.all(
          color: isOpening
              ? const Color(0xFF0284C7).withAlpha(90)
              : Theme.of(context).dividerColor,
        ),
      ),
      child: Column(
        children: [
          Row(
            children: [
              Expanded(
                flex: 3,
                child: TextField(
                  controller: _labelCtrl,
                  enabled: !widget.isClosed,
                  decoration: const InputDecoration(
                    labelText: 'Elemento',
                    isDense: true,
                    border: OutlineInputBorder(),
                  ),
                  onChanged: (v) => widget.onChanged(seg.copyWith(label: v)),
                ),
              ),
              const SizedBox(width: 6),
              Expanded(
                flex: 2,
                child: TextField(
                  controller: _lenCtrl,
                  enabled: !widget.isClosed,
                  keyboardType:
                      const TextInputType.numberWithOptions(decimal: true),
                  decoration: const InputDecoration(
                    labelText: 'Lungh (m)',
                    isDense: true,
                    border: OutlineInputBorder(),
                  ),
                  onChanged: (v) => widget.onChanged(
                      seg.copyWith(lengthM: sanitizeDistoMeasureInput(v))),
                ),
              ),
              if (seg.screenImgPath != null &&
                  File(seg.screenImgPath!).existsSync()) ...[
                const SizedBox(width: 4),
                InkWell(
                  onTap: () => showPhotoPreviewModal(
                    context,
                    imagePath: seg.screenImgPath!,
                    title: 'Schermo · ${seg.label}',
                  ),
                  child: ClipRRect(
                    borderRadius: BorderRadius.circular(6),
                    child: Image.file(
                      File(seg.screenImgPath!),
                      width: 30,
                      height: 30,
                      fit: BoxFit.cover,
                    ),
                  ),
                ),
              ],
              IconButton(
                visualDensity: VisualDensity.compact,
                onPressed: widget.isClosed ? null : widget.onPickDistoPhoto,
                icon: const Icon(Icons.camera_alt_outlined, size: 17),
                tooltip: 'Foto display DISTO',
              ),
              IconButton(
                visualDensity: VisualDensity.compact,
                onPressed: widget.isClosed ? null : widget.onDelete,
                icon: const Icon(Icons.close,
                    size: 17, color: Color(0xFFDC2626)),
              ),
            ],
          ),
          if (isOpening) ...[
            const SizedBox(height: 6),
            Row(
              children: [
                Expanded(
                  child: TextField(
                    controller: _hCtrl,
                    enabled: !widget.isClosed,
                    keyboardType:
                        const TextInputType.numberWithOptions(decimal: true),
                    decoration: const InputDecoration(
                      labelText: 'H apertura (m)',
                      isDense: true,
                      border: OutlineInputBorder(),
                    ),
                    onChanged: (v) => widget.onChanged(seg.copyWith(
                        openingHeightM: sanitizeDistoMeasureInput(v))),
                  ),
                ),
                const SizedBox(width: 6),
                Expanded(
                  child: TextField(
                    controller: _hpCtrl,
                    enabled: !widget.isClosed,
                    keyboardType:
                        const TextInputType.numberWithOptions(decimal: true),
                    decoration: const InputDecoration(
                      labelText: 'Hp soglia (m)',
                      isDense: true,
                      border: OutlineInputBorder(),
                    ),
                    onChanged: (v) => widget.onChanged(
                        seg.copyWith(sillHeightM: sanitizeDistoMeasureInput(v))),
                  ),
                ),
                if (seg.openingPhotoPath != null &&
                    File(seg.openingPhotoPath!).existsSync()) ...[
                  const SizedBox(width: 4),
                  InkWell(
                    onTap: () => showPhotoPreviewModal(
                      context,
                      imagePath: seg.openingPhotoPath!,
                      title: 'Serramento · ${seg.label}',
                    ),
                    child: ClipRRect(
                      borderRadius: BorderRadius.circular(6),
                      child: Image.file(
                        File(seg.openingPhotoPath!),
                        width: 30,
                        height: 30,
                        fit: BoxFit.cover,
                      ),
                    ),
                  ),
                ],
                IconButton(
                  visualDensity: VisualDensity.compact,
                  onPressed:
                      widget.isClosed ? null : widget.onPickOpeningPhoto,
                  icon: const Icon(Icons.photo_library_outlined,
                      size: 17, color: Color(0xFF0284C7)),
                  tooltip: 'Foto serramento',
                ),
              ],
            ),
          ],
        ],
      ),
    );
  }
}

class _DiagonalInputRow extends StatefulWidget {
  final String label;
  final String initialValue;
  final String? screenImgPath;
  final bool isClosed;
  final VoidCallback onPickPhoto;
  final ValueChanged<String> onChanged;

  const _DiagonalInputRow({
    super.key,
    required this.label,
    required this.initialValue,
    required this.screenImgPath,
    required this.isClosed,
    required this.onPickPhoto,
    required this.onChanged,
  });

  @override
  State<_DiagonalInputRow> createState() => _DiagonalInputRowState();
}

class _DiagonalInputRowState extends State<_DiagonalInputRow> {
  late final TextEditingController _ctrl;

  @override
  void initState() {
    super.initState();
    _ctrl = TextEditingController(text: widget.initialValue);
  }

  @override
  void dispose() {
    _ctrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final hasImg = widget.screenImgPath != null &&
        widget.screenImgPath!.isNotEmpty &&
        File(widget.screenImgPath!).existsSync();

    return Row(
      children: [
        Expanded(
          child: TextField(
            controller: _ctrl,
            enabled: !widget.isClosed,
            keyboardType:
                const TextInputType.numberWithOptions(decimal: true),
            decoration: InputDecoration(
              labelText: '${widget.label} (m)',
              hintText: 'Misura diagonale',
              isDense: true,
              border: const OutlineInputBorder(),
            ),
            onChanged: widget.onChanged,
          ),
        ),
        if (hasImg) ...[
          const SizedBox(width: 6),
          InkWell(
            onTap: () => showPhotoPreviewModal(
              context,
              imagePath: widget.screenImgPath!,
              title: widget.label,
            ),
            child: ClipRRect(
              borderRadius: BorderRadius.circular(8),
              child: Image.file(
                File(widget.screenImgPath!),
                width: 36,
                height: 36,
                fit: BoxFit.cover,
              ),
            ),
          ),
        ],
        const SizedBox(width: 6),
        IconButton(
          onPressed: widget.isClosed ? null : widget.onPickPhoto,
          icon: const Icon(Icons.camera_alt_outlined,
              size: 18, color: Color(0xFFE30613)),
          tooltip: 'Foto schermo diagonale',
        ),
      ],
    );
  }
}

class _ModeChoiceCard extends StatelessWidget {
  final bool active;
  final IconData icon;
  final String title;
  final String subtitle;
  final bool hasDot;
  final VoidCallback onTap;

  const _ModeChoiceCard({
    required this.active,
    required this.icon,
    required this.title,
    required this.subtitle,
    this.hasDot = false,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return InkWell(
      borderRadius: BorderRadius.circular(14),
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.all(10),
        decoration: BoxDecoration(
          color: active
              ? const Color(0xFFE30613).withAlpha(14)
              : Theme.of(context).colorScheme.surface,
          borderRadius: BorderRadius.circular(14),
          border: Border.all(
            color: active
                ? const Color(0xFFE30613)
                : Theme.of(context).dividerColor,
            width: active ? 1.5 : 1.0,
          ),
        ),
        child: Row(
          children: [
            Container(
              width: 34,
              height: 34,
              decoration: BoxDecoration(
                color: active
                    ? const Color(0xFFE30613)
                    : const Color(0xFFE2E8F0),
                borderRadius: BorderRadius.circular(9),
              ),
              child: Icon(
                icon,
                size: 18,
                color: active ? Colors.white : const Color(0xFF334155),
              ),
            ),
            const SizedBox(width: 8),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Expanded(
                        child: Text(
                          title,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                              fontSize: 12, fontWeight: FontWeight.w700),
                        ),
                      ),
                      if (hasDot)
                        Container(
                          width: 7,
                          height: 7,
                          decoration: const BoxDecoration(
                            color: Color(0xFFE30613),
                            shape: BoxShape.circle,
                          ),
                        ),
                    ],
                  ),
                  Text(
                    subtitle,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                        fontSize: 10.5, color: Color(0xFF64748B)),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

enum SquarenessStatus {
  squared,
  slightlySkewed,
  skewed,
  unknown,
}