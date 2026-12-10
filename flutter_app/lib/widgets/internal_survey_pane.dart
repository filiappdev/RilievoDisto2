import 'dart:io';
import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';
import '../models/survey_models.dart';
import '../services/internal_geometry.dart';
import 'room_sketch_canvas.dart';
import 'scaled_plan_editor_modal.dart';

class InternalSurveyPane extends StatefulWidget {
  final InternalSurveyData internalData;
  final PhotoSource photoSource;
  final bool isDarkTheme;
  final ValueChanged<InternalSurveyData> onChangeInternalData;

  const InternalSurveyPane({
    super.key,
    required this.internalData,
    required this.photoSource,
    required this.isDarkTheme,
    required this.onChangeInternalData,
  });

  @override
  State<InternalSurveyPane> createState() => _InternalSurveyPaneState();
}

class _InternalSurveyPaneState extends State<InternalSurveyPane> {
  final ImagePicker _picker = ImagePicker();
  late final TextEditingController _roomNameCtrl;
  late final TextEditingController _ceilingCtrl;
  late final TextEditingController _wallTotalCtrl;
  String? _lastRoomId;
  String? _lastWallId;

  @override
  void initState() {
    super.initState();
    _roomNameCtrl = TextEditingController();
    _ceilingCtrl = TextEditingController();
    _wallTotalCtrl = TextEditingController();
  }

  @override
  void dispose() {
    _roomNameCtrl.dispose();
    _ceilingCtrl.dispose();
    _wallTotalCtrl.dispose();
    super.dispose();
  }

  void _syncControllers(InternalRoom room, InternalWall? wall) {
    if (_lastRoomId != room.id) {
      _lastRoomId = room.id;
      _roomNameCtrl.text = room.name;
      _ceilingCtrl.text = room.ceilingHeightM;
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

  Future<void> _pickRoomPhoto(InternalRoom room) async {
    final source = widget.photoSource == PhotoSource.gallery
        ? ImageSource.gallery
        : ImageSource.camera;
    final picked = await _picker.pickImage(source: source, imageQuality: 85);
    if (picked == null) return;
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
            style: FilledButton.styleFrom(backgroundColor: const Color(0xFFE30613)),
            onPressed: () => Navigator.of(ctx).pop(ctrl.text),
            child: const Text('Salva'),
          ),
        ],
      ),
    );
    ctrl.dispose();
    if (next != null && next.trim().isNotEmpty) {
      widget.onChangeInternalData(
        widget.internalData.copyWith(
          floors: widget.internalData.floors
              .map((f) =>
                  f.id == floor.id ? f.copyWith(name: next.trim()) : f)
              .toList(),
        ),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final isDark = widget.isDarkTheme;
    final cardBg = isDark ? const Color(0xFF1E1B18) : Colors.white;
    final borderCol = isDark ? const Color(0xFF332E29) : const Color(0xFFDCD8D0);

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

    _syncControllers(activeRoom, activeWall);
    final solved = solveRoomPolygon(activeRoom);

    final hasPhoto = activeRoom.sketchPhotoPath != null &&
        activeRoom.sketchPhotoPath!.isNotEmpty &&
        File(activeRoom.sketchPhotoPath!).existsSync();

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        // Piano + Vano selector card (matching user screenshot)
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
              // PIANO row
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
                                final firstR = rInFloor.isNotEmpty
                                    ? rInFloor.first
                                    : null;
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
                    onPressed: () => _renameFloorDialog(activeFloor),
                    icon: const Icon(Icons.edit_outlined, size: 17),
                  ),
                  FilledButton.tonal(
                    style: FilledButton.styleFrom(
                      padding: const EdgeInsets.symmetric(
                          horizontal: 10, vertical: 6),
                      minimumSize: Size.zero,
                    ),
                    onPressed: () {
                      final nextOrder = floors.last.orderIndex + 1;
                      final nf = createEmptyFloor(nextOrder);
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
                    },
                    child: const Text('+ Piano',
                        style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700)),
                  ),
                ],
              ),
              const Divider(height: 16),

              // VANO row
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
                  FilledButton.tonal(
                    style: FilledButton.styleFrom(
                      padding: const EdgeInsets.symmetric(
                          horizontal: 10, vertical: 6),
                      minimumSize: Size.zero,
                    ),
                    onPressed: () {
                      final nr = createEmptyRoom(
                          activeFloor.id, floorRooms.length + 1);
                      widget.onChangeInternalData(
                        widget.internalData.copyWith(
                          rooms: [...widget.internalData.rooms, nr],
                          activeRoomId: nr.id,
                          activeWallId: nr.walls.first.id,
                        ),
                      );
                    },
                    child: const Text('+ Vano',
                        style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700)),
                  ),
                ],
              ),
              const SizedBox(height: 10),

              // Nome + H soffitto
              Row(
                children: [
                  Expanded(
                    child: TextField(
                      controller: _roomNameCtrl,
                      decoration: const InputDecoration(
                        labelText: 'Nome vano',
                        isDense: true,
                        border: OutlineInputBorder(),
                      ),
                      onChanged: (v) => _updateRoom(activeRoom.copyWith(name: v)),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: TextField(
                      controller: _ceilingCtrl,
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

        // 2 Mode cards (Disegna schizzo a mano / Foto vano da smartphone)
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
                  } else if (!hasPhoto) {
                    _pickRoomPhoto(activeRoom);
                  }
                },
              ),
            ),
          ],
        ),
        const SizedBox(height: 10),

        // Sketch Canvas
        RoomSketchCanvas(
          room: activeRoom,
          activeWallId: activeWall.id,
          isDarkTheme: isDark,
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

        // Compact 1-line Solver Check + Surface Area + Disegno in scala button
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
          decoration: BoxDecoration(
            color: cardBg,
            borderRadius: BorderRadius.circular(14),
            border: Border.all(color: borderCol),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  Icon(
                    solved.isEstimatedGeometry
                        ? Icons.info_outline
                        : Icons.check_circle,
                    size: 18,
                    color: solved.isEstimatedGeometry
                        ? const Color(0xFFD97706)
                        : const Color(0xFF16A34A),
                  ),
                  const SizedBox(width: 6),
                  Expanded(
                    child: Text(
                      solved.squarenessTitle,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                          fontSize: 13, fontWeight: FontWeight.w700),
                    ),
                  ),
                  Container(
                    padding:
                        const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                    decoration: BoxDecoration(
                      color: const Color(0xFFE30613).withAlpha(20),
                      borderRadius: BorderRadius.circular(8),
                    ),
                    child: Text(
                      '${solved.areaSqm.toStringAsFixed(2)} m²',
                      style: const TextStyle(
                        fontSize: 12.5,
                        fontWeight: FontWeight.w800,
                        color: Color(0xFFE30613),
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 8),
              FilledButton.icon(
                style: FilledButton.styleFrom(
                    backgroundColor: const Color(0xFF1F242B)),
                onPressed: () {
                  showDialog<void>(
                    context: context,
                    builder: (_) => ScaledPlanEditorModal(
                      room: activeRoom,
                      onSaveRoom: _updateRoom,
                    ),
                  );
                },
                icon: const Icon(Icons.straighten, size: 17),
                label: const Text('Disegno in scala · Muri, Porte e Finestre'),
              ),
            ],
          ),
        ),
        const SizedBox(height: 10),

        // Wall total measure & diagonals card
        Container(
          padding: const EdgeInsets.all(12),
          decoration: BoxDecoration(
            color: cardBg,
            borderRadius: BorderRadius.circular(14),
            border: Border.all(color: borderCol),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              // Wall selector pills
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
              TextField(
                controller: _wallTotalCtrl,
                keyboardType:
                    const TextInputType.numberWithOptions(decimal: true),
                decoration: InputDecoration(
                  labelText: 'Lunghezza totale ${activeWall.code} (m)',
                  hintText: 'es. 4.25',
                  isDense: true,
                  border: const OutlineInputBorder(),
                ),
                onChanged: (v) {
                  final nextWalls = activeRoom.walls
                      .map((w) => w.id == activeWall.id
                          ? w.copyWith(totalLengthM: v)
                          : w)
                      .toList();
                  _updateRoom(activeRoom.copyWith(
                    walls: nextWalls,
                    updatedAtMillis: DateTime.now().millisecondsSinceEpoch,
                  ));
                },
              ),
              if (activeRoom.diagonals.isNotEmpty) ...[
                const SizedBox(height: 10),
                const Text(
                  'Diagonali consigliate per blocco rigido & squadro',
                  style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700),
                ),
                const SizedBox(height: 6),
                ...activeRoom.diagonals.map((d) {
                  final vA = d.fromVertexIndex < activeRoom.sketchVertices.length
                      ? activeRoom.sketchVertices[d.fromVertexIndex].label
                      : '?';
                  final vB = d.toVertexIndex < activeRoom.sketchVertices.length
                      ? activeRoom.sketchVertices[d.toVertexIndex].label
                      : '?';
                  return Padding(
                    padding: const EdgeInsets.only(bottom: 6),
                    child: _DiagonalInputRow(
                      key: ValueKey('${activeRoom.id}_${d.id}'),
                      label: '${d.code} ($vA ↔ $vB)',
                      initialValue: d.lengthM,
                      onChanged: (val) {
                        final nextDiags = activeRoom.diagonals
                            .map((item) => item.id == d.id
                                ? item.copyWith(lengthM: val)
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
              ],
            ],
          ),
        ),
      ],
    );
  }
}

class _DiagonalInputRow extends StatefulWidget {
  final String label;
  final String initialValue;
  final ValueChanged<String> onChanged;

  const _DiagonalInputRow({
    super.key,
    required this.label,
    required this.initialValue,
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
    return TextField(
      controller: _ctrl,
      keyboardType: const TextInputType.numberWithOptions(decimal: true),
      decoration: InputDecoration(
        labelText: '${widget.label} (m)',
        hintText: 'Misura diagonale',
        isDense: true,
        border: const OutlineInputBorder(),
      ),
      onChanged: widget.onChanged,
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
