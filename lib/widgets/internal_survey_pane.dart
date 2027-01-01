import 'dart:io';
import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';
import '../models/survey_models.dart';
import '../services/crosshair_renderer.dart';
import '../services/disto_ocr_service.dart';
import '../services/internal_geometry.dart';
import '../services/plan_edge_detector.dart';
import '../services/platform_capabilities.dart';
import 'disto_model_toggle.dart';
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
  final ValueChanged<DistoModel>? onDistoModelChanged;
  final VoidCallback? onUnlockProject;

  const InternalSurveyPane({
    super.key,
    required this.internalData,
    required this.photoSource,
    this.distoModel = DistoModel.classic,
    required this.isDarkTheme,
    this.isClosed = false,
    required this.onChangeInternalData,
    this.onDistoModelChanged,
    this.onUnlockProject,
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
  late final TextEditingController _wallThickCtrl;
  late final TextEditingController _wallNotesCtrl;
  String? _lastRoomId;
  String? _lastWallId;
  String _lastSyncedRoomName = '';
  String _lastSyncedCeiling = '';
  String _lastSyncedRoomNotes = '';
  String _lastSyncedWallTotal = '';
  String _lastSyncedWallThick = '';
  String _lastSyncedWallNotes = '';
  bool _showPartialsChain = false;
  bool _isReadingWallOcr = false;
  String? _readingDiagId;
  Size _sketchCanvasSize = const Size(360, 295);
  Size? _photoImageSize;
  String? _photoImageSizePath;

  @override
  void initState() {
    super.initState();
    _roomNameCtrl = TextEditingController();
    _ceilingCtrl = TextEditingController();
    _roomNotesCtrl = TextEditingController();
    _wallTotalCtrl = TextEditingController();
    _wallThickCtrl = TextEditingController();
    _wallNotesCtrl = TextEditingController();
    DistoOcrService.instance.warmUp();
  }

  @override
  void dispose() {
    _roomNameCtrl.dispose();
    _ceilingCtrl.dispose();
    _roomNotesCtrl.dispose();
    _wallTotalCtrl.dispose();
    _wallThickCtrl.dispose();
    _wallNotesCtrl.dispose();
    super.dispose();
  }

  void _setCtrlText(TextEditingController ctrl, String next) {
    if (ctrl.text == next) return;
    ctrl.value = TextEditingValue(
      text: next,
      selection: TextSelection.collapsed(offset: next.length),
    );
  }

  void _syncControllers(InternalRoom room, InternalWall? wall) {
    if (_lastRoomId != room.id) {
      _lastRoomId = room.id;
      _lastSyncedRoomName = room.name;
      _lastSyncedCeiling = room.ceilingHeightM;
      _lastSyncedRoomNotes = room.notes;
      _roomNameCtrl.text = room.name;
      _ceilingCtrl.text = room.ceilingHeightM;
      _roomNotesCtrl.text = room.notes;
    } else {
      if (_lastSyncedRoomName != room.name) {
        _lastSyncedRoomName = room.name;
        _setCtrlText(_roomNameCtrl, room.name);
      }
      if (_lastSyncedCeiling != room.ceilingHeightM) {
        _lastSyncedCeiling = room.ceilingHeightM;
        _setCtrlText(_ceilingCtrl, room.ceilingHeightM);
      }
      if (_lastSyncedRoomNotes != room.notes) {
        _lastSyncedRoomNotes = room.notes;
        _setCtrlText(_roomNotesCtrl, room.notes);
      }
    }
    final nextTotal = wall?.totalLengthM ?? '';
    final nextThick = wall?.thicknessM ?? '';
    final nextNotes = wall?.notes ?? '';
    if (_lastWallId != wall?.id) {
      _lastWallId = wall?.id;
      _lastSyncedWallTotal = nextTotal;
      _lastSyncedWallThick = nextThick;
      _lastSyncedWallNotes = nextNotes;
      _wallTotalCtrl.text = nextTotal;
      _wallThickCtrl.text = nextThick;
      _wallNotesCtrl.text = nextNotes;
    } else {
      if (_lastSyncedWallTotal != nextTotal) {
        _lastSyncedWallTotal = nextTotal;
        _setCtrlText(_wallTotalCtrl, nextTotal);
      }
      if (_lastSyncedWallThick != nextThick) {
        _lastSyncedWallThick = nextThick;
        _setCtrlText(_wallThickCtrl, nextThick);
      }
      if (_lastSyncedWallNotes != nextNotes) {
        _lastSyncedWallNotes = nextNotes;
        _setCtrlText(_wallNotesCtrl, nextNotes);
      }
    }
  }

  void _updateRoom(InternalRoom updatedRoom) {
    final stamped = updatedRoom.copyWith(
      updatedAtMillis: DateTime.now().millisecondsSinceEpoch,
    );
    widget.onChangeInternalData(
      widget.internalData.copyWith(
        rooms: widget.internalData.rooms
            .map((r) => r.id == stamped.id ? stamped : r)
            .toList(),
      ),
    );
  }

  Future<void> _pickRoomPhoto(
    InternalRoom room, {
    ImageSource? sourceOverride,
  }) async {
    if (widget.isClosed) return;
    ImageSource? src = sourceOverride;
    if (src == null) {
      final hasExisting = room.sketchPhotoPath != null &&
          room.sketchPhotoPath!.isNotEmpty &&
          File(room.sketchPhotoPath!).existsSync();
      final action = await showModalBottomSheet<String>(
        context: context,
        showDragHandle: true,
        builder: (ctx) => SafeArea(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 4, 16, 8),
                child: Text(
                  hasExisting
                      ? 'Planimetria / foto vano (${room.name})'
                      : 'Inserisci planimetria / foto vano (${room.name})',
                  style: const TextStyle(
                      fontSize: 15, fontWeight: FontWeight.w800),
                ),
              ),
              ListTile(
                leading: const Icon(Icons.camera_alt_outlined,
                    color: Color(0xFFE30613)),
                title: const Text('Scatta foto con fotocamera'),
                onTap: () => Navigator.of(ctx).pop('CAMERA'),
              ),
              ListTile(
                leading: const Icon(Icons.photo_library_outlined,
                    color: Color(0xFFE30613)),
                title: const Text('Scegli da galleria'),
                onTap: () => Navigator.of(ctx).pop('GALLERY'),
              ),
              if (hasExisting)
                ListTile(
                  leading: const Icon(Icons.delete_outline,
                      color: Color(0xFFDC2626)),
                  title: const Text(
                    'Rimuovi immagine',
                    style: TextStyle(color: Color(0xFFDC2626)),
                  ),
                  onTap: () => Navigator.of(ctx).pop('REMOVE'),
                ),
              const SizedBox(height: 8),
            ],
          ),
        ),
      );
      if (action == null || !mounted) return;
      if (action == 'REMOVE') {
        _updateRoom(
          room.copyWith(
            clearSketchPhotoPath: true,
            photoZoom: 1.0,
            photoPanX: 0.0,
            photoPanY: 0.0,
            updatedAtMillis: DateTime.now().millisecondsSinceEpoch,
          ),
        );
        return;
      }
      src = action == 'GALLERY' ? ImageSource.gallery : ImageSource.camera;
    }

    final picked = await pickSurveyImage(
      _picker,
      preferredSource: src,
      imageQuality: 90,
    );
    if (picked == null || !mounted) return;
    _photoImageSize = null;
    _photoImageSizePath = null;
    _updateRoom(
      room.copyWith(
        sketchMode: 'PHOTO',
        sketchPhotoPath: picked.path,
        sketchVertices: room.sketchVertices
            .map((v) => v.copyWith(clearImgCoords: true))
            .toList(),
        photoZoom: 1.0,
        photoPanX: 0.0,
        photoPanY: 0.0,
        updatedAtMillis: DateTime.now().millisecondsSinceEpoch,
      ),
    );
  }

  InternalRoom? _findLatestRoom(String roomId) {
    for (final r in widget.internalData.rooms) {
      if (r.id == roomId) return r;
    }
    return null;
  }

  Future<String?> _readDistoMeasure(
    String imagePath, {
    required String targetLabel,
    DistoModel? modelOverride,
  }) async {
    try {
      final res = await DistoOcrService.instance.readMeasure(
        imagePath,
        model: modelOverride ?? widget.distoModel,
      );
      if (!mounted) return null;
      if (res.measure != null && res.measure!.isNotEmpty) {
        final clean = sanitizeDistoMeasureInput(res.measure!);
        if (clean.isNotEmpty) {
          final passTag = res.usedFallbackCrop ? ' · crop' : '';
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
              content: Text(
                'OCR $targetLabel: $clean m (${res.elapsedMs} ms$passTag)',
              ),
              duration: const Duration(seconds: 2),
            ),
          );
          return clean;
        }
      }
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            res.unsupportedPlatform
                ? 'OCR locale attivo sull\'app Android/iOS.'
                : 'Misura $targetLabel non letta con certezza: inserisci manualmente.',
          ),
          duration: const Duration(seconds: 2),
        ),
      );
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('Errore durante la lettura OCR della foto.'),
            duration: Duration(seconds: 2),
          ),
        );
      }
    }
    return null;
  }

  Future<void> _pickWallTotalPhoto(
    InternalRoom room,
    InternalWall wall, {
    ImageSource? sourceOverride,
  }) async {
    if (widget.isClosed) return;
    final modelLabel = widget.distoModel == DistoModel.d5 ? 'D5' : 'Classic';
    ImageSource? src = sourceOverride;
    if (src == null) {
      final existingPath = wall.totalScreenImgPath;
      final hasExisting = existingPath != null &&
          existingPath.isNotEmpty &&
          File(existingPath).existsSync();
      final action = await showModalBottomSheet<String>(
        context: context,
        showDragHandle: true,
        builder: (ctx) => SafeArea(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 4, 16, 8),
                child: Text(
                  'OCR Disto $modelLabel · Parete ${wall.code}',
                  style: const TextStyle(
                      fontSize: 15, fontWeight: FontWeight.w800),
                ),
              ),
              ListTile(
                leading: const Icon(Icons.camera_alt_outlined,
                    color: Color(0xFFE30613)),
                title: Text('Scatta foto display Disto $modelLabel'),
                onTap: () => Navigator.of(ctx).pop('CAMERA'),
              ),
              ListTile(
                leading: const Icon(Icons.photo_library_outlined,
                    color: Color(0xFFE30613)),
                title: Text('Scegli foto da galleria (OCR $modelLabel)'),
                onTap: () => Navigator.of(ctx).pop('GALLERY'),
              ),
              if (hasExisting)
                ListTile(
                  leading:
                      const Icon(Icons.refresh, color: Color(0xFF0284C7)),
                  title: Text('Rileggi foto attuale con $modelLabel'),
                  onTap: () => Navigator.of(ctx).pop('REREAD'),
                ),
              if (hasExisting)
                ListTile(
                  leading: const Icon(Icons.delete_outline,
                      color: Color(0xFFDC2626)),
                  title: const Text(
                    'Rimuovi foto',
                    style: TextStyle(color: Color(0xFFDC2626)),
                  ),
                  onTap: () => Navigator.of(ctx).pop('REMOVE'),
                ),
              const SizedBox(height: 8),
            ],
          ),
        ),
      );
      if (action == null || !mounted) return;
      if (action == 'REREAD' && hasExisting) {
        await _runWallTotalOcr(room, wall, existingPath);
        return;
      }
      if (action == 'REMOVE') {
        final latestRoom = _findLatestRoom(room.id) ?? room;
        final nextWalls = latestRoom.walls
            .map((w) => w.id == wall.id
                ? w.copyWith(clearTotalScreenImgPath: true)
                : w)
            .toList();
        _updateRoom(latestRoom.copyWith(walls: nextWalls));
        return;
      }
      src = action == 'GALLERY' ? ImageSource.gallery : ImageSource.camera;
    }

    final picked = await pickSurveyImage(
      _picker,
      preferredSource: src,
      imageQuality: 88,
    );
    if (picked == null || !mounted) return;
    final latestRoom = _findLatestRoom(room.id) ?? room;
    final nextWalls = latestRoom.walls
        .map((w) => w.id == wall.id
            ? w.copyWith(totalScreenImgPath: picked.path)
            : w)
        .toList();
    _updateRoom(latestRoom.copyWith(walls: nextWalls));

    await _runWallTotalOcr(latestRoom, wall, picked.path);
  }

  Future<void> _runWallTotalOcr(
    InternalRoom room,
    InternalWall wall,
    String imagePath, {
    DistoModel? modelOverride,
  }) async {
    setState(() => _isReadingWallOcr = true);
    try {
      final ocrVal = await _readDistoMeasure(
        imagePath,
        targetLabel: 'parete ${wall.code}',
        modelOverride: modelOverride,
      );
      if (ocrVal == null || !mounted) return;
      final latestRoom = _findLatestRoom(room.id) ?? room;
      final updatedWalls = latestRoom.walls
          .map((w) => w.id == wall.id
              ? w.copyWith(
                  totalLengthM: ocrVal,
                  notes: clearAutoScaledNote(w.notes),
                )
              : w)
          .toList();
      if (_lastWallId == wall.id) {
        _wallTotalCtrl.value = TextEditingValue(
          text: ocrVal,
          selection: TextSelection.collapsed(offset: ocrVal.length),
        );
      }
      final nextRoom = latestRoom.copyWith(
        walls: updatedWalls,
        updatedAtMillis: DateTime.now().millisecondsSinceEpoch,
      );
      final parsedLen = parseNumericMeasureM(ocrVal);
      if (nextRoom.sketchMode == 'PHOTO' &&
          parsedLen != null &&
          parsedLen > 0.05) {
        await _applyAutoScaleFromWall(
          nextRoom,
          wall.id,
          parsedLen,
          onlyEmpty: true,
          showToast: true,
        );
      } else {
        _updateRoom(nextRoom);
      }
    } finally {
      if (mounted) setState(() => _isReadingWallOcr = false);
    }
  }

  Future<void> _applyAutoScaleFromWall(
    InternalRoom room,
    String refWallId,
    double refLengthM, {
    required bool onlyEmpty,
    bool showToast = false,
    String? nextActiveWallId,
  }) async {
    final refIdx = room.walls.indexWhere((w) => w.id == refWallId);
    if (refIdx < 0) {
      _updateRoom(room);
      return;
    }

    Size? imgSize = (room.sketchPhotoPath != null &&
            room.sketchPhotoPath == _photoImageSizePath)
        ? _photoImageSize
        : null;
    if (room.sketchMode == 'PHOTO' &&
        imgSize == null &&
        room.sketchPhotoPath != null &&
        room.sketchPhotoPath!.isNotEmpty &&
        File(room.sketchPhotoPath!).existsSync()) {
      final decoded = await decodeFileUiImage(room.sketchPhotoPath!);
      if (decoded != null) {
        imgSize = Size(decoded.width.toDouble(), decoded.height.toDouble());
        decoded.dispose();
        if (mounted) {
          _photoImageSize = imgSize;
          _photoImageSizePath = room.sketchPhotoPath;
        }
      }
    }
    if (!mounted) return;

    final res = scaleRoomMeasuresFromReferenceWall(
      room: room,
      refWallIndex: refIdx,
      refLengthM: refLengthM,
      isotropicSize: _sketchCanvasSize,
      photoImageSize: imgSize,
      onlyEmpty: onlyEmpty,
      includeDiagonals: true,
    );
    if (res == null ||
        (res.updatedWallsCount == 0 && res.updatedDiagsCount == 0)) {
      if (nextActiveWallId != null) {
        widget.onChangeInternalData(
          widget.internalData.copyWith(
            rooms: widget.internalData.rooms
                .map((r) => r.id == room.id ? room : r)
                .toList(),
            activeWallId: nextActiveWallId,
          ),
        );
      } else {
        _updateRoom(room);
      }
      return;
    }
    final scaledRoom = room.copyWith(
      walls: res.walls,
      diagonals: res.diagonals,
      updatedAtMillis: DateTime.now().millisecondsSinceEpoch,
    );
    if (nextActiveWallId != null) {
      widget.onChangeInternalData(
        widget.internalData.copyWith(
          rooms: widget.internalData.rooms
              .map((r) => r.id == scaledRoom.id ? scaledRoom : r)
              .toList(),
          activeWallId: nextActiveWallId,
        ),
      );
    } else {
      _updateRoom(scaledRoom);
    }
    if (showToast && mounted) {
      final refCode = room.walls[refIdx].code;
      final parts = <String>[];
      if (res.updatedWallsCount > 0) {
        parts.add(
          res.updatedWallsCount == 1
              ? '1 lato'
              : '${res.updatedWallsCount} lati',
        );
      }
      if (res.updatedDiagsCount > 0) {
        parts.add(
          res.updatedDiagsCount == 1
              ? '1 diagonale'
              : '${res.updatedDiagsCount} diagonali',
        );
      }
      final warnImg = (room.sketchMode == 'PHOTO' &&
              room.sketchPhotoPath != null &&
              !res.usedImageCoords)
          ? ' · posiziona i vertici sulla foto per proporzioni reali'
          : ' · verifica col Disto';
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            'Da $refCode (${refLengthM.toStringAsFixed(2)} m) stimati ${parts.join(" e ")}$warnImg',
          ),
        ),
      );
    }
  }

  Future<void> _pickSegmentPhoto(
    InternalRoom room,
    InternalWall wall,
    WallSegment seg, {
    required bool isOpeningPhoto,
    ImageSource? sourceOverride,
  }) async {
    if (widget.isClosed) return;
    final modelLabel = widget.distoModel == DistoModel.d5 ? 'D5' : 'Classic';
    ImageSource? src = sourceOverride;
    if (src == null) {
      final existingPath =
          isOpeningPhoto ? seg.openingPhotoPath : seg.screenImgPath;
      final hasExisting = existingPath != null &&
          existingPath.isNotEmpty &&
          File(existingPath).existsSync();
      final action = await showModalBottomSheet<String>(
        context: context,
        showDragHandle: true,
        builder: (ctx) => SafeArea(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 4, 16, 8),
                child: Text(
                  isOpeningPhoto
                      ? 'Foto serramento · ${seg.label}'
                      : 'Foto display Disto $modelLabel · ${seg.label}',
                  style: const TextStyle(
                      fontSize: 15, fontWeight: FontWeight.w800),
                ),
              ),
              ListTile(
                leading: const Icon(Icons.camera_alt_outlined,
                    color: Color(0xFFE30613)),
                title: const Text('Scatta con fotocamera'),
                onTap: () => Navigator.of(ctx).pop('CAMERA'),
              ),
              ListTile(
                leading: const Icon(Icons.photo_library_outlined,
                    color: Color(0xFFE30613)),
                title: const Text('Scegli da galleria'),
                onTap: () => Navigator.of(ctx).pop('GALLERY'),
              ),
              if (!isOpeningPhoto && hasExisting)
                ListTile(
                  leading:
                      const Icon(Icons.refresh, color: Color(0xFF0284C7)),
                  title: Text('Rileggi foto attuale con $modelLabel'),
                  onTap: () => Navigator.of(ctx).pop('REREAD'),
                ),
              if (hasExisting)
                ListTile(
                  leading: const Icon(Icons.delete_outline,
                      color: Color(0xFFDC2626)),
                  title: const Text(
                    'Rimuovi foto',
                    style: TextStyle(color: Color(0xFFDC2626)),
                  ),
                  onTap: () => Navigator.of(ctx).pop('REMOVE'),
                ),
              const SizedBox(height: 8),
            ],
          ),
        ),
      );
      if (action == null || !mounted) return;
      if (action == 'REREAD' && !isOpeningPhoto && hasExisting) {
        final ocrVal = await _readDistoMeasure(
          existingPath,
          targetLabel: seg.label,
        );
        if (ocrVal == null || !mounted) return;
        final latestRoom = _findLatestRoom(room.id) ?? room;
        final updatedWalls = latestRoom.walls.map((w) {
          if (w.id != wall.id) return w;
          return w.copyWith(
            segments: w.segments
                .map((s) => s.id == seg.id ? s.copyWith(lengthM: ocrVal) : s)
                .toList(),
          );
        }).toList();
        _updateRoom(latestRoom.copyWith(walls: updatedWalls));
        return;
      }
      if (action == 'REMOVE') {
        final latestRoom = _findLatestRoom(room.id) ?? room;
        final updatedWalls = latestRoom.walls.map((w) {
          if (w.id != wall.id) return w;
          return w.copyWith(
            segments: w.segments
                .map((s) => s.id == seg.id
                    ? (isOpeningPhoto
                        ? s.copyWith(clearOpeningPhotoPath: true)
                        : s.copyWith(clearScreenImgPath: true))
                    : s)
                .toList(),
          );
        }).toList();
        _updateRoom(latestRoom.copyWith(walls: updatedWalls));
        return;
      }
      src = action == 'GALLERY' ? ImageSource.gallery : ImageSource.camera;
    }

    final picked = await pickSurveyImage(
      _picker,
      preferredSource: src,
      imageQuality: 88,
    );
    if (picked == null || !mounted) return;
    final latestRoom = _findLatestRoom(room.id) ?? room;
    final nextWalls = latestRoom.walls.map((w) {
      if (w.id != wall.id) return w;
      return w.copyWith(
        segments: w.segments
            .map((s) => s.id == seg.id
                ? (isOpeningPhoto
                    ? s.copyWith(openingPhotoPath: picked.path)
                    : s.copyWith(screenImgPath: picked.path))
                : s)
            .toList(),
      );
    }).toList();
    _updateRoom(latestRoom.copyWith(walls: nextWalls));

    if (!isOpeningPhoto) {
      final ocrVal = await _readDistoMeasure(
        picked.path,
        targetLabel: seg.label,
      );
      if (ocrVal == null || !mounted) return;
      final refreshed = _findLatestRoom(room.id) ?? latestRoom;
      final updatedWalls = refreshed.walls.map((w) {
        if (w.id != wall.id) return w;
        return w.copyWith(
          segments: w.segments
              .map((s) => s.id == seg.id ? s.copyWith(lengthM: ocrVal) : s)
              .toList(),
        );
      }).toList();
      _updateRoom(refreshed.copyWith(walls: updatedWalls));
    }
  }

  Future<void> _runDiagonalOcr(
    InternalRoom room,
    RoomDiagonal diag,
    String imagePath, {
    DistoModel? modelOverride,
  }) async {
    setState(() => _readingDiagId = diag.id);
    try {
      final ocrVal = await _readDistoMeasure(
        imagePath,
        targetLabel: 'diagonale ${diag.code}',
        modelOverride: modelOverride,
      );
      if (ocrVal == null || !mounted) return;
      final latestRoom = _findLatestRoom(room.id) ?? room;
      final updatedDiags = latestRoom.diagonals
          .map((d) => d.id == diag.id
              ? d.copyWith(
                  lengthM: ocrVal,
                  notes: clearAutoScaledNote(d.notes),
                )
              : d)
          .toList();
      _updateRoom(latestRoom.copyWith(
        diagonals: updatedDiags,
        updatedAtMillis: DateTime.now().millisecondsSinceEpoch,
      ));
    } finally {
      if (mounted && _readingDiagId == diag.id) {
        setState(() => _readingDiagId = null);
      }
    }
  }

  Future<void> _pickDiagonalPhoto(
    InternalRoom room,
    RoomDiagonal diag, {
    ImageSource? sourceOverride,
  }) async {
    if (widget.isClosed) return;
    final modelLabel = widget.distoModel == DistoModel.d5 ? 'D5' : 'Classic';
    ImageSource? src = sourceOverride;
    if (src == null) {
      final existingPath = diag.screenImgPath;
      final hasExisting = existingPath != null &&
          existingPath.isNotEmpty &&
          File(existingPath).existsSync();
      final action = await showModalBottomSheet<String>(
        context: context,
        showDragHandle: true,
        builder: (ctx) => SafeArea(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 4, 16, 8),
                child: Text(
                  'OCR Disto $modelLabel · Diagonale ${diag.code}',
                  style: const TextStyle(
                      fontSize: 15, fontWeight: FontWeight.w800),
                ),
              ),
              ListTile(
                leading: const Icon(Icons.camera_alt_outlined,
                    color: Color(0xFFE30613)),
                title: Text('Scatta foto display Disto $modelLabel'),
                onTap: () => Navigator.of(ctx).pop('CAMERA'),
              ),
              ListTile(
                leading: const Icon(Icons.photo_library_outlined,
                    color: Color(0xFFE30613)),
                title: Text('Scegli foto da galleria (OCR $modelLabel)'),
                onTap: () => Navigator.of(ctx).pop('GALLERY'),
              ),
              if (hasExisting)
                ListTile(
                  leading: const Icon(Icons.refresh,
                      color: Color(0xFF0284C7)),
                  title: Text('Rileggi foto attuale con $modelLabel'),
                  onTap: () => Navigator.of(ctx).pop('REREAD'),
                ),
              if (hasExisting)
                ListTile(
                  leading: const Icon(Icons.delete_outline,
                      color: Color(0xFFDC2626)),
                  title: const Text(
                    'Rimuovi foto',
                    style: TextStyle(color: Color(0xFFDC2626)),
                  ),
                  onTap: () => Navigator.of(ctx).pop('REMOVE'),
                ),
              const SizedBox(height: 8),
            ],
          ),
        ),
      );
      if (action == null || !mounted) return;
      if (action == 'REREAD' && hasExisting) {
        await _runDiagonalOcr(room, diag, existingPath);
        return;
      }
      if (action == 'REMOVE') {
        final latestRoom = _findLatestRoom(room.id) ?? room;
        final nextDiags = latestRoom.diagonals
            .map((d) =>
                d.id == diag.id ? d.copyWith(clearScreenImgPath: true) : d)
            .toList();
        _updateRoom(latestRoom.copyWith(
          diagonals: nextDiags,
          updatedAtMillis: DateTime.now().millisecondsSinceEpoch,
        ));
        return;
      }
      src = action == 'GALLERY' ? ImageSource.gallery : ImageSource.camera;
    }

    final picked = await pickSurveyImage(
      _picker,
      preferredSource: src,
      imageQuality: 88,
    );
    if (picked == null || !mounted) return;
    final nextDiags = room.diagonals
        .map((d) =>
            d.id == diag.id ? d.copyWith(screenImgPath: picked.path) : d)
        .toList();
    _updateRoom(room.copyWith(
      diagonals: nextDiags,
      updatedAtMillis: DateTime.now().millisecondsSinceEpoch,
    ));

    await _runDiagonalOcr(room, diag, picked.path);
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
    Future<void>.delayed(const Duration(milliseconds: 350), ctrl.dispose);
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
    Future<void>.delayed(const Duration(milliseconds: 350), ctrl.dispose);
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

  Future<void> _deleteFloorDialog(
      InternalFloor floor, List<InternalFloor> floors) async {
    if (floors.length <= 1 || widget.isClosed) return;
    final roomsCount =
        widget.internalData.rooms.where((r) => r.floorId == floor.id).length;
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text('Eliminare "${floor.name}"?'),
        content: Text(
          'Verranno eliminati anche $roomsCount vani, relative misure, foto e quote di questo piano.',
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
            child: const Text('Elimina piano'),
          ),
        ],
      ),
    );
    if (ok != true || !mounted) return;
    final remainingFloors =
        floors.where((f) => f.id != floor.id).toList();
    final removedRoomIds = widget.internalData.rooms
        .where((r) => r.floorId == floor.id)
        .map((r) => r.id)
        .toSet();
    final remainingRooms = widget.internalData.rooms
        .where((r) => r.floorId != floor.id)
        .toList();
    final nextFloor = remainingFloors.first;
    final nextFloorRooms =
        remainingRooms.where((r) => r.floorId == nextFloor.id).toList();
    final nextRoom =
        nextFloorRooms.isNotEmpty ? nextFloorRooms.first : null;
    widget.onChangeInternalData(
      widget.internalData.copyWith(
        floors: remainingFloors,
        rooms: remainingRooms,
        passages: widget.internalData.passages
            .where((p) =>
                p.floorId != floor.id &&
                !removedRoomIds.contains(p.fromRoomId) &&
                !removedRoomIds.contains(p.toRoomId))
            .toList(),
        quotes: widget.internalData.quotes
            .where((q) => q.floorId != floor.id)
            .toList(),
        activeFloorId: nextFloor.id,
        activeRoomId: nextRoom?.id,
        activeWallId: nextRoom?.walls.first.id,
      ),
    );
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
    Future<void>.delayed(const Duration(milliseconds: 350), ctrl.dispose);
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

  Future<void> _openPassageDialog({RoomPassage? existing}) async {
    final rooms = widget.internalData.rooms;
    if (rooms.length < 2 || widget.isClosed) return;
    String fromId = existing != null && rooms.any((r) => r.id == existing.fromRoomId)
        ? existing.fromRoomId
        : rooms[0].id;
    String toId = existing != null && rooms.any((r) => r.id == existing.toRoomId)
        ? existing.toRoomId
        : rooms[1].id;
    final labelCtrl =
        TextEditingController(text: existing?.openingLabel ?? 'Porta');
    final thickCtrl =
        TextEditingController(text: existing?.wallThicknessM ?? '0.30');
    final notesCtrl = TextEditingController(text: existing?.notes ?? '');

    final saved = await showDialog<RoomPassage>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setLocal) => AlertDialog(
          title: Text(existing == null
              ? 'Nuovo collegamento tra stanze'
              : 'Modifica collegamento tra stanze'),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                DropdownButtonFormField<String>(
                  initialValue: fromId,
                  decoration: const InputDecoration(
                    labelText: 'Da vano',
                    border: OutlineInputBorder(),
                    isDense: true,
                  ),
                  items: rooms
                      .map((r) =>
                          DropdownMenuItem(value: r.id, child: Text(r.name)))
                      .toList(),
                  onChanged: (v) {
                    if (v != null) setLocal(() => fromId = v);
                  },
                ),
                const SizedBox(height: 8),
                DropdownButtonFormField<String>(
                  initialValue: toId,
                  decoration: const InputDecoration(
                    labelText: 'A vano',
                    border: OutlineInputBorder(),
                    isDense: true,
                  ),
                  items: rooms
                      .map((r) =>
                          DropdownMenuItem(value: r.id, child: Text(r.name)))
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
                const SizedBox(height: 8),
                TextField(
                  controller: notesCtrl,
                  maxLines: 2,
                  decoration: const InputDecoration(
                    labelText: 'Note (opzionale)',
                    border: OutlineInputBorder(),
                    isDense: true,
                  ),
                ),
              ],
            ),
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
                final fromRoom = rooms.firstWhere(
                  (r) => r.id == fromId,
                  orElse: () => rooms.first,
                );
                Navigator.of(ctx).pop(
                  RoomPassage(
                    id: existing?.id ?? makeInternalId('pass'),
                    floorId: fromRoom.floorId,
                    fromRoomId: fromId,
                    toRoomId: toId,
                    openingLabel: labelCtrl.text.trim().isEmpty
                        ? 'Varco'
                        : labelCtrl.text.trim(),
                    wallThicknessM: thickCtrl.text.trim().isEmpty
                        ? '0.30'
                        : thickCtrl.text.trim().replaceAll(',', '.'),
                    notes: notesCtrl.text.trim(),
                    timestampMillis: DateTime.now().millisecondsSinceEpoch,
                  ),
                );
              },
              child: Text(existing == null ? 'Aggiungi' : 'Salva'),
            ),
          ],
        ),
      ),
    );
    Future<void>.delayed(const Duration(milliseconds: 350), () {
      labelCtrl.dispose();
      thickCtrl.dispose();
      notesCtrl.dispose();
    });
    if (saved != null) {
      final nextPassages = existing == null
          ? [...widget.internalData.passages, saved]
          : widget.internalData.passages
              .map((p) => p.id == existing.id ? saved : p)
              .toList();
      widget.onChangeInternalData(
        widget.internalData.copyWith(passages: nextPassages),
      );
    }
  }

  void _stepWall(InternalRoom room, InternalWall activeWall, int delta) {
    final idx = room.walls.indexWhere((w) => w.id == activeWall.id);
    if (idx < 0 || room.walls.isEmpty) return;
    final nextIdx =
        (idx + delta + room.walls.length) % room.walls.length;
    final nextWallId = room.walls[nextIdx].id;
    // When moving forward from a measured wall in PHOTO mode, auto-fill remaining empty walls
    if (delta > 0 && room.sketchMode == 'PHOTO' && !widget.isClosed) {
      final refLen = parseNumericMeasureM(activeWall.totalLengthM);
      if (refLen != null && refLen > 0.05) {
        final hasEmptyOrAuto = room.walls.any((w) =>
            w.id != activeWall.id &&
            (w.totalLengthM.trim().isEmpty || isAutoScaledNote(w.notes)));
        if (hasEmptyOrAuto) {
          _applyAutoScaleFromWall(
            room,
            activeWall.id,
            refLen,
            onlyEmpty: true,
            showToast: true,
            nextActiveWallId: nextWallId,
          );
          return;
        }
      }
    }
    widget.onChangeInternalData(
      widget.internalData.copyWith(activeWallId: nextWallId),
    );
  }

  @override
  Widget build(BuildContext context) {
    final isDark = widget.isDarkTheme;
    final cardBg = isDark ? const Color(0xFF1E1B18) : const Color(0xFFFCF8F2);
    final borderCol =
        isDark ? const Color(0xFF332E29) : const Color(0xFFDECBB3);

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
        if (widget.isClosed) ...[
          Container(
            margin: const EdgeInsets.only(bottom: 10),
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
                    'Progetto chiuso (sola lettura). Riaprilo per modificare misure, foto, vertici e aperture.',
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
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  const Expanded(
                    child: Text(
                      'Rilievo interno',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 13.5,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                  DistoModelToggle(
                    selectedModel: widget.distoModel,
                    disabled: widget.isClosed ||
                        _isReadingWallOcr ||
                        _readingDiagId != null,
                    onChanged: (nextModel) {
                      if (nextModel == widget.distoModel) return;
                      widget.onDistoModelChanged?.call(nextModel);
                      final wallImg = activeWall.totalScreenImgPath;
                      if (wallImg != null && File(wallImg).existsSync()) {
                        _runWallTotalOcr(
                          activeRoom,
                          activeWall,
                          wallImg,
                          modelOverride: nextModel,
                        );
                      }
                    },
                  ),
                ],
              ),
              const SizedBox(height: 10),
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
                    tooltip: 'Rinomina piano',
                    onPressed: widget.isClosed
                        ? null
                        : () => _renameFloorDialog(activeFloor),
                    icon: const Icon(Icons.edit_outlined, size: 17),
                  ),
                  if (floors.length > 1 && !widget.isClosed)
                    IconButton(
                      visualDensity: VisualDensity.compact,
                      tooltip: 'Elimina piano',
                      onPressed: () =>
                          _deleteFloorDialog(activeFloor, floors),
                      icon: const Icon(Icons.delete_outline,
                          size: 17, color: Color(0xFFDC2626)),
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
                onTap: () {
                  if (widget.isClosed) return;
                  _updateRoom(activeRoom.copyWith(sketchMode: 'DRAW'));
                },
              ),
            ),
            const SizedBox(width: 8),
            Expanded(
              child: _ModeChoiceCard(
                active: activeRoom.sketchMode == 'PHOTO',
                icon: Icons.photo_library_outlined,
                title: 'Foto / Planimetria vano',
                subtitle: hasPhoto
                    ? 'Pinch zoom, sposta e vertici'
                    : 'Scatta o scegli da galleria',
                hasDot: hasPhoto,
                onTap: () {
                  if (widget.isClosed) return;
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
            final aspect = activeRoom.sketchMode == 'DRAW'
                ? 1.0
                : (_sketchCanvasSize.height > 10
                    ? _sketchCanvasSize.width / _sketchCanvasSize.height
                    : activeRoom.sketchAspectRatio);
            _updateRoom(
              activeRoom.copyWith(
                sketchVertices: nextVerts,
                sketchAspectRatio: aspect,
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
          onPickPhotoWithSource: (src) =>
              _pickRoomPhoto(activeRoom, sourceOverride: src),
          onUpdatePhotoTransform: (tf) => _updateRoom(
            activeRoom.copyWith(
              photoZoom: tf.zoom,
              photoPanX: tf.panX,
              photoPanY: tf.panY,
            ),
          ),
          onClearPhoto: () {
            _photoImageSize = null;
            _photoImageSizePath = null;
            _updateRoom(
              activeRoom.copyWith(
                clearSketchPhotoPath: true,
                sketchVertices: activeRoom.sketchVertices
                    .map((v) => v.copyWith(clearImgCoords: true))
                    .toList(),
                photoZoom: 1.0,
                photoPanX: 0.0,
                photoPanY: 0.0,
              ),
            );
          },
          onCanvasSizeChanged: (sz) {
            if (_sketchCanvasSize != sz) {
              _sketchCanvasSize = sz;
            }
          },
          onPhotoImageSizeChanged: (imgSz) {
            _photoImageSize = imgSz;
            _photoImageSizePath =
                imgSz != null ? activeRoom.sketchPhotoPath : null;
          },
          onApplyPlanTrace: (
            nextVerts,
            detectedOpenings, {
            double? zoom,
            double? panX,
            double? panY,
            String? summary,
          }) {
            var nextWalls =
                buildWallsFromSketchVertices(nextVerts, activeRoom.walls);
            if (detectedOpenings.isNotEmpty) {
              nextWalls = applyDetectedOpeningsToWalls(
                nextWalls,
                detectedOpenings,
              );
            }
            final nextDiags = getRecommendedDiagonalsForVertices(
                nextVerts, activeRoom.diagonals);
            final aspect = _sketchCanvasSize.height > 10
                ? _sketchCanvasSize.width / _sketchCanvasSize.height
                : activeRoom.sketchAspectRatio;
            final tracedRoom = activeRoom.copyWith(
              sketchVertices: nextVerts,
              sketchAspectRatio: aspect,
              walls: nextWalls,
              diagonals: nextDiags,
              photoZoom: zoom ?? activeRoom.photoZoom,
              photoPanX: panX ?? activeRoom.photoPanX,
              photoPanY: panY ?? activeRoom.photoPanY,
              updatedAtMillis: DateTime.now().millisecondsSinceEpoch,
            );
            // If at least one wall already has a verified reference measure,
            // auto-estimate all remaining walls & diagonals from the traced plan!
            final refWall = tracedRoom.walls.cast<InternalWall?>().firstWhere(
                  (w) =>
                      w != null &&
                      !isAutoScaledNote(w.notes) &&
                      (parseNumericMeasureM(w.totalLengthM) ?? 0.0) > 0.05,
                  orElse: () => null,
                );
            if (refWall != null) {
              final refLen = parseNumericMeasureM(refWall.totalLengthM)!;
              _applyAutoScaleFromWall(
                tracedRoom,
                refWall.id,
                refLen,
                onlyEmpty: true,
                showToast: true,
              );
            } else {
              _updateRoom(tracedRoom);
              if (summary != null && summary.isNotEmpty && mounted) {
                ScaffoldMessenger.of(context).showSnackBar(
                  SnackBar(content: Text(summary)),
                );
              }
            }
          },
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
                    final isEst = isAutoScaledNote(w.notes);
                    return Padding(
                      padding: const EdgeInsets.only(right: 6),
                      child: ChoiceChip(
                        selected: sel,
                        avatar: isEst
                            ? const Icon(
                                Icons.straighten,
                                size: 13,
                                color: Color(0xFF0891B2),
                              )
                            : null,
                        label: Text(
                          ev.effectiveLengthM != null
                              ? '${isEst ? "~" : ""}${w.code}: ${ev.effectiveLengthM!.toStringAsFixed(2)}m'
                              : w.code,
                          style: isEst
                              ? const TextStyle(color: Color(0xFF0E7490))
                              : null,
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
                      textInputAction: TextInputAction.done,
                      style: const TextStyle(
                        fontFamily: 'monospace',
                        fontSize: 18,
                        fontWeight: FontWeight.w800,
                      ),
                      decoration: InputDecoration(
                        labelText: isAutoScaledNote(activeWall.notes)
                            ? 'Totale ${activeWall.code} (m) · stimato'
                            : 'Totale ${activeWall.code} (m)',
                        hintText: '0.000',
                        suffixText: 'm',
                        isDense: true,
                        border: const OutlineInputBorder(),
                      ),
                      onChanged: (v) {
                        final clean = sanitizeDistoMeasureInput(v);
                        final nextWalls = activeRoom.walls
                            .map((w) => w.id == activeWall.id
                                ? w.copyWith(
                                    totalLengthM: clean,
                                    notes: clearAutoScaledNote(w.notes),
                                  )
                                : w)
                            .toList();
                        _updateRoom(activeRoom.copyWith(
                          walls: nextWalls,
                          updatedAtMillis:
                              DateTime.now().millisecondsSinceEpoch,
                        ));
                      },
                      onSubmitted: (v) {
                        if (activeRoom.sketchMode != 'PHOTO') return;
                        final clean = sanitizeDistoMeasureInput(v);
                        final parsed = parseNumericMeasureM(clean);
                        if (parsed != null && parsed > 0.05) {
                          _applyAutoScaleFromWall(
                            activeRoom,
                            activeWall.id,
                            parsed,
                            onlyEmpty: true,
                            showToast: true,
                          );
                        }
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
                    IconButton(
                      visualDensity: VisualDensity.compact,
                      tooltip: 'Rileggi OCR parete ${activeWall.code}',
                      onPressed: widget.isClosed || _isReadingWallOcr
                          ? null
                          : () => _runWallTotalOcr(
                                activeRoom,
                                activeWall,
                                activeWall.totalScreenImgPath!,
                              ),
                      icon: const Icon(Icons.refresh,
                          size: 18, color: Color(0xFF0284C7)),
                    ),
                  ],
                  const SizedBox(width: 6),
                  FilledButton(
                    style: FilledButton.styleFrom(
                      backgroundColor: const Color(0xFFE30613),
                      padding: const EdgeInsets.symmetric(
                          horizontal: 10, vertical: 6),
                      minimumSize: Size.zero,
                    ),
                    onPressed: widget.isClosed || _isReadingWallOcr
                        ? null
                        : () => _pickWallTotalPhoto(activeRoom, activeWall),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        if (_isReadingWallOcr)
                          const SizedBox(
                            width: 14,
                            height: 14,
                            child: CircularProgressIndicator(
                              strokeWidth: 2,
                              color: Colors.white,
                            ),
                          )
                        else
                          Image.asset(
                            'assets/disto_button_symbol.png',
                            width: 20,
                            height: 20,
                            errorBuilder: (_, __, ___) => const Icon(
                              Icons.camera_alt_outlined,
                              size: 16,
                              color: Colors.white,
                            ),
                          ),
                        const SizedBox(width: 6),
                        Column(
                          mainAxisSize: MainAxisSize.min,
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            const Text(
                              'Disto',
                              style: TextStyle(
                                fontSize: 9.5,
                                fontWeight: FontWeight.w600,
                                color: Colors.white,
                                height: 1.05,
                              ),
                            ),
                            Text(
                              _isReadingWallOcr
                                  ? 'OCR…'
                                  : (widget.distoModel == DistoModel.d5
                                      ? 'D5'
                                      : 'Classic'),
                              style: const TextStyle(
                                fontSize: 11.5,
                                fontWeight: FontWeight.w900,
                                color: Colors.white,
                                height: 1.05,
                              ),
                            ),
                          ],
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(width: 6),
                  OutlinedButton(
                    onPressed: () => _stepWall(activeRoom, activeWall, 1),
                    child: const Text('Avanti'),
                  ),
                ],
              ),
              if (!widget.isClosed &&
                  activeRoom.walls.length >= 3 &&
                  activeRoom.sketchVertices.length == activeRoom.walls.length) ...[
                () {
                  final refLen = parseNumericMeasureM(activeWall.totalLengthM);
                  final estCount = activeRoom.walls
                      .where((w) => isAutoScaledNote(w.notes))
                      .length;
                  if (refLen == null || refLen <= 0.05) {
                    return const SizedBox.shrink();
                  }
                  return Padding(
                    padding: const EdgeInsets.only(top: 8),
                    child: Wrap(
                      spacing: 8,
                      runSpacing: 6,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: [
                        FilledButton.tonalIcon(
                          style: FilledButton.styleFrom(
                            visualDensity: VisualDensity.compact,
                            backgroundColor:
                                const Color(0xFF0891B2).withAlpha(28),
                            foregroundColor: const Color(0xFF0E7490),
                          ),
                          onPressed: () => _applyAutoScaleFromWall(
                            activeRoom,
                            activeWall.id,
                            refLen,
                            onlyEmpty: false,
                            showToast: true,
                          ),
                          icon: const Icon(Icons.straighten, size: 16),
                          label: const Text(
                            'LATI AUTOMATICI',
                            style: TextStyle(
                              fontSize: 11.5,
                              fontWeight: FontWeight.w800,
                              letterSpacing: 0.3,
                            ),
                          ),
                        ),
                        Text(
                          estCount > 0
                              ? 'Da ${activeWall.code} (${refLen.toStringAsFixed(2)} m) · $estCount ${estCount == 1 ? "stimato" : "stimati"} (~)'
                              : 'Calcola altri lati da ${activeWall.code} (${refLen.toStringAsFixed(2)} m)',
                          style: const TextStyle(
                            fontSize: 11,
                            fontWeight: FontWeight.w600,
                            color: Color(0xFF0E7490),
                          ),
                        ),
                      ],
                    ),
                  );
                }(),
              ],
              const SizedBox(height: 8),
              Row(
                children: [
                  Expanded(
                    flex: 2,
                    child: TextField(
                      controller: _wallThickCtrl,
                      enabled: !widget.isClosed,
                      keyboardType:
                          const TextInputType.numberWithOptions(decimal: true),
                      decoration: InputDecoration(
                        labelText: activeWall.hasVariableThickness
                            ? 'Sp. inizio ${activeWall.code} (→${activeWall.effectiveEndThicknessM}m)'
                            : 'Spessore ${activeWall.code} (m)',
                        hintText: '0.30',
                        isDense: true,
                        border: const OutlineInputBorder(),
                      ),
                      onChanged: (v) {
                        final clean = sanitizeDistoMeasureInput(v);
                        final nextWalls = activeRoom.walls
                            .map((w) => w.id == activeWall.id
                                ? w.copyWith(thicknessM: clean)
                                : w)
                            .toList();
                        _updateRoom(activeRoom.copyWith(walls: nextWalls));
                      },
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    flex: 3,
                    child: TextField(
                      controller: _wallNotesCtrl,
                      enabled: !widget.isClosed,
                      decoration: InputDecoration(
                        labelText: 'Note ${activeWall.code}',
                        hintText: 'Nicchie, impianti, pilastri...',
                        isDense: true,
                        border: const OutlineInputBorder(),
                      ),
                      onChanged: (v) {
                        final nextWalls = activeRoom.walls
                            .map((w) => w.id == activeWall.id
                                ? w.copyWith(notes: v)
                                : w)
                            .toList();
                        _updateRoom(activeRoom.copyWith(walls: nextWalls));
                      },
                    ),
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
                          'Verifica misure parziali (opzionale)',
                          style: const TextStyle(
                              fontSize: 12,
                              fontWeight: FontWeight.w600,
                              color: Color(0xFF475569)),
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
                                  buildPresetSegments(WallChainPreset.blind);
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
                                  WallChainPreset.oneOpening);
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
                                  WallChainPreset.twoOpenings5Measures);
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
                                  activeWall.segments.length + 1,
                                  OpeningType.finestra,
                                  'Spalla ${activeWall.segments.length + 1}',
                                ),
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
                                createSegment(
                                  WallSegmentKind.apertura,
                                  activeWall.segments.length + 1,
                                  OpeningType.finestra,
                                  'Finestra',
                                ),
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
                                createSegment(
                                  WallSegmentKind.apertura,
                                  activeWall.segments.length + 1,
                                  OpeningType.porta,
                                  'Porta',
                                ),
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
              Builder(builder: (context) {
                final isOk =
                    solved.squarenessStatus == RoomSquarenessStatus.squared ||
                        solved.squarenessStatus ==
                            RoomSquarenessStatus.triangular ||
                        solved.squarenessStatus ==
                            RoomSquarenessStatus.singleDiagonalOk ||
                        solved.squarenessStatus ==
                            RoomSquarenessStatus.complexRigid;
                final badgeColor = isOk
                    ? const Color(0xFF16A34A)
                    : const Color(0xFFD97706);
                final dijkstraSuffix =
                    solved.usedDijkstraOrdering ? ' + Dijkstra' : '';
                final solverLabel = switch (solved.solverMethod) {
                  PolygonSolverMethod.leastSquares =>
                    'Minimi Quadrati$dijkstraSuffix (${solved.solverConstraintsCount} vincoli · ${solved.solverIterations} iter.)'
                        '${solved.solverRmsErrorMm != null ? " · RMS ${solved.solverRmsErrorMm!.toStringAsFixed(1)} mm" : ""}'
                        '${solved.solverMaxErrorMm != null ? " · Max ${solved.solverMaxErrorMm!.toStringAsFixed(1)} mm" : ""}',
                  PolygonSolverMethod.triangulation =>
                    'Triangolazione$dijkstraSuffix (non iperdeterminata)',
                  PolygonSolverMethod.estimated =>
                    'Stima da lati/schizzo',
                };
                return Container(
                  padding: const EdgeInsets.all(10),
                  decoration: BoxDecoration(
                    color: badgeColor.withAlpha(20),
                    borderRadius: BorderRadius.circular(12),
                    border: Border.all(
                      color: badgeColor.withAlpha(90),
                    ),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Icon(
                            isOk
                                ? Icons.check_circle
                                : Icons.warning_amber_rounded,
                            size: 17,
                            color: badgeColor,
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
                      const SizedBox(height: 2),
                      Text(
                        'Metodo: $solverLabel',
                        style: const TextStyle(
                          fontSize: 10.5,
                          color: Color(0xFF475569),
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ],
                  ),
                );
              }),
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
                      isEstimated: isAutoScaledNote(d.notes),
                      screenImgPath: d.screenImgPath,
                      distoModel: widget.distoModel,
                      isReadingOcr: _readingDiagId == d.id,
                      isClosed: widget.isClosed,
                      onPickPhoto: () => _pickDiagonalPhoto(activeRoom, d),
                      onRereadOcr: (d.screenImgPath != null &&
                              d.screenImgPath!.isNotEmpty &&
                              File(d.screenImgPath!).existsSync())
                          ? () => _runDiagonalOcr(
                                activeRoom,
                                d,
                                d.screenImgPath!,
                              )
                          : null,
                      onChanged: (val) {
                        final clean = sanitizeDistoMeasureInput(val);
                        final nextDiags = activeRoom.diagonals
                            .map((item) => item.id == d.id
                                ? item.copyWith(
                                    lengthM: clean,
                                    notes: clearAutoScaledNote(item.notes),
                                  )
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
                      allRooms: widget.internalData.rooms,
                      isClosed: widget.isClosed,
                      distoModel: widget.distoModel,
                      onSaveRoom: _updateRoom,
                      onUnlockProject: widget.onUnlockProject,
                    ),
                  );
                },
                icon: const Icon(Icons.architecture,
                    size: 18, color: Color(0xFFE30613)),
                label: const Text(
                  'Pianta: Porte, Finestre, Scale & Spessori',
                  textAlign: TextAlign.center,
                ),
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
                      onPressed: widget.isClosed ? null : _openPassageDialog,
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
                            .cast<InternalRoom?>()
                            .firstWhere(
                              (r) => r?.id == p.fromRoomId,
                              orElse: () => null,
                            )
                            ?.name ??
                        p.fromRoomId;
                    final toName = widget.internalData.rooms
                            .cast<InternalRoom?>()
                            .firstWhere(
                              (r) => r?.id == p.toRoomId,
                              orElse: () => null,
                            )
                            ?.name ??
                        p.toRoomId;
                    return ListTile(
                      dense: true,
                      contentPadding: EdgeInsets.zero,
                      leading: const Icon(Icons.door_front_door_outlined,
                          color: Color(0xFFEA580C), size: 18),
                      title: Text('$fromName ↔ $toName (${p.openingLabel})'),
                      subtitle: Text(
                        'Spessore muro: ${p.wallThicknessM} m${p.notes.trim().isNotEmpty ? " · ${p.notes.trim()}" : ""}',
                      ),
                      onTap: widget.isClosed
                          ? null
                          : () => _openPassageDialog(existing: p),
                      trailing: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          IconButton(
                            visualDensity: VisualDensity.compact,
                            tooltip: 'Modifica collegamento',
                            icon: const Icon(Icons.edit_outlined, size: 17),
                            onPressed: widget.isClosed
                                ? null
                                : () => _openPassageDialog(existing: p),
                          ),
                          IconButton(
                            visualDensity: VisualDensity.compact,
                            tooltip: 'Elimina collegamento',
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
                        ],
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
  void didUpdateWidget(covariant _SegmentEditorCard oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.segment.lengthM != widget.segment.lengthM &&
        _lenCtrl.text != widget.segment.lengthM) {
      _lenCtrl.value = TextEditingValue(
        text: widget.segment.lengthM,
        selection:
            TextSelection.collapsed(offset: widget.segment.lengthM.length),
      );
    }
    if (oldWidget.segment.label != widget.segment.label &&
        _labelCtrl.text != widget.segment.label) {
      _labelCtrl.value = TextEditingValue(
        text: widget.segment.label,
        selection:
            TextSelection.collapsed(offset: widget.segment.label.length),
      );
    }
    if (oldWidget.segment.openingHeightM != widget.segment.openingHeightM &&
        _hCtrl.text != widget.segment.openingHeightM) {
      _hCtrl.value = TextEditingValue(
        text: widget.segment.openingHeightM,
        selection: TextSelection.collapsed(
            offset: widget.segment.openingHeightM.length),
      );
    }
    if (oldWidget.segment.sillHeightM != widget.segment.sillHeightM &&
        _hpCtrl.text != widget.segment.sillHeightM) {
      _hpCtrl.value = TextEditingValue(
        text: widget.segment.sillHeightM,
        selection:
            TextSelection.collapsed(offset: widget.segment.sillHeightM.length),
      );
    }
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
  final bool isEstimated;
  final String? screenImgPath;
  final DistoModel distoModel;
  final bool isReadingOcr;
  final bool isClosed;
  final VoidCallback onPickPhoto;
  final VoidCallback? onRereadOcr;
  final ValueChanged<String> onChanged;

  const _DiagonalInputRow({
    super.key,
    required this.label,
    required this.initialValue,
    this.isEstimated = false,
    required this.screenImgPath,
    required this.distoModel,
    required this.isReadingOcr,
    required this.isClosed,
    required this.onPickPhoto,
    this.onRereadOcr,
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
  void didUpdateWidget(covariant _DiagonalInputRow oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.initialValue != widget.initialValue &&
        _ctrl.text != widget.initialValue) {
      _ctrl.value = TextEditingValue(
        text: widget.initialValue,
        selection: TextSelection.collapsed(offset: widget.initialValue.length),
      );
    }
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
    final modelLabel = widget.distoModel == DistoModel.d5 ? 'D5' : 'Classic';

    return Row(
      children: [
        Expanded(
          child: TextField(
            controller: _ctrl,
            enabled: !widget.isClosed,
            keyboardType:
                const TextInputType.numberWithOptions(decimal: true),
            style: const TextStyle(
              fontFamily: 'monospace',
              fontWeight: FontWeight.w700,
            ),
            decoration: InputDecoration(
              labelText: widget.isEstimated
                  ? '${widget.label} (m) · stimato'
                  : '${widget.label} (m)',
              labelStyle: widget.isEstimated
                  ? const TextStyle(color: Color(0xFF0F766E))
                  : null,
              hintText: '0.000',
              suffixText: 'm',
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
                width: 38,
                height: 38,
                fit: BoxFit.cover,
              ),
            ),
          ),
          if (widget.onRereadOcr != null)
            IconButton(
              visualDensity: VisualDensity.compact,
              onPressed: (widget.isClosed || widget.isReadingOcr)
                  ? null
                  : widget.onRereadOcr,
              icon: const Icon(Icons.refresh,
                  size: 18, color: Color(0xFF0284C7)),
              tooltip: 'Rileggi OCR con $modelLabel',
            ),
        ],
        const SizedBox(width: 6),
        FilledButton(
          style: FilledButton.styleFrom(
            backgroundColor: const Color(0xFFE30613),
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
            minimumSize: Size.zero,
          ),
          onPressed: (widget.isClosed || widget.isReadingOcr)
              ? null
              : widget.onPickPhoto,
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (widget.isReadingOcr)
                const SizedBox(
                  width: 14,
                  height: 14,
                  child: CircularProgressIndicator(
                    strokeWidth: 2,
                    color: Colors.white,
                  ),
                )
              else
                Image.asset(
                  'assets/disto_button_symbol.png',
                  width: 20,
                  height: 20,
                  errorBuilder: (_, __, ___) => const Icon(
                    Icons.camera_alt_outlined,
                    size: 16,
                    color: Colors.white,
                  ),
                ),
              const SizedBox(width: 6),
              Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Text(
                    'Disto',
                    style: TextStyle(
                      fontSize: 9.5,
                      fontWeight: FontWeight.w600,
                      color: Colors.white,
                      height: 1.05,
                    ),
                  ),
                  Text(
                    widget.isReadingOcr ? 'OCR…' : modelLabel,
                    style: const TextStyle(
                      fontSize: 11.5,
                      fontWeight: FontWeight.w900,
                      color: Colors.white,
                      height: 1.05,
                    ),
                  ),
                ],
              ),
            ],
          ),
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
              ? (Theme.of(context).brightness == Brightness.dark
                  ? const Color(0xFF3E3125)
                  : const Color(0xFFEFE4D4))
              : Theme.of(context).colorScheme.surface,
          borderRadius: BorderRadius.circular(14),
          border: Border.all(
            color: active
                ? (Theme.of(context).brightness == Brightness.dark
                    ? const Color(0xFFC4A582)
                    : const Color(0xFFB5946D))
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
