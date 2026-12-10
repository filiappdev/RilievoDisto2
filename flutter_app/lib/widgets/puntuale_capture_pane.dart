import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';
import '../models/survey_models.dart';

class PuntualeCapturePane extends StatefulWidget {
  final SurveyProject activeProject;
  final List<SurveyPoint> projectPoints;
  final PhotoSource photoSource;
  final ValueChanged<SurveyPoint> onAddPoint;
  final ValueChanged<int> onDeletePoint;

  const PuntualeCapturePane({
    super.key,
    required this.activeProject,
    required this.projectPoints,
    required this.photoSource,
    required this.onAddPoint,
    required this.onDeletePoint,
  });

  @override
  State<PuntualeCapturePane> createState() => _PuntualeCapturePaneState();
}

class _PuntualeCapturePaneState extends State<PuntualeCapturePane> {
  final _measureCtrl = TextEditingController();
  final _fromCtrl = TextEditingController(text: 'P0');
  final _toCtrl = TextEditingController(text: 'P1');
  final _notesCtrl = TextEditingController();
  final _picker = ImagePicker();
  String? _photoPath;

  @override
  void dispose() {
    _measureCtrl.dispose();
    _fromCtrl.dispose();
    _toCtrl.dispose();
    _notesCtrl.dispose();
    super.dispose();
  }

  Future<void> _pickPhoto() async {
    final src = widget.photoSource == PhotoSource.gallery
        ? ImageSource.gallery
        : ImageSource.camera;
    final picked = await _picker.pickImage(source: src, imageQuality: 85);
    if (picked != null && mounted) {
      setState(() => _photoPath = picked.path);
    }
  }

  void _savePoint() {
    final m = _measureCtrl.text.trim().replaceAll(',', '.');
    if (m.isEmpty) return;
    final pt = SurveyPoint(
      id: DateTime.now().millisecondsSinceEpoch,
      projectId: widget.activeProject.id,
      timestampMillis: DateTime.now().millisecondsSinceEpoch,
      distoModel: widget.activeProject.distoModel,
      measure: m,
      fromPoint: _fromCtrl.text.trim(),
      toPoint: _toCtrl.text.trim(),
      notes: _notesCtrl.text.trim(),
      screenImgPath: _photoPath,
    );
    widget.onAddPoint(pt);
    _measureCtrl.clear();
    _notesCtrl.clear();
    setState(() => _photoPath = null);
  }

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Card(
          margin: EdgeInsets.zero,
          child: Padding(
            padding: const EdgeInsets.all(12),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                const Text(
                  'Acquisizione Puntuale (Esterno)',
                  style: TextStyle(fontSize: 15, fontWeight: FontWeight.w800),
                ),
                const SizedBox(height: 10),
                Row(
                  children: [
                    Expanded(
                      child: TextField(
                        controller: _measureCtrl,
                        keyboardType: const TextInputType.numberWithOptions(
                            decimal: true),
                        decoration: const InputDecoration(
                          labelText: 'Misura (m)',
                          border: OutlineInputBorder(),
                          isDense: true,
                        ),
                      ),
                    ),
                    const SizedBox(width: 8),
                    FilledButton.tonalIcon(
                      onPressed: _pickPhoto,
                      icon: const Icon(Icons.camera_alt_outlined, size: 17),
                      label: Text(_photoPath == null ? 'Foto' : 'Foto OK'),
                    ),
                  ],
                ),
                const SizedBox(height: 8),
                Row(
                  children: [
                    Expanded(
                      child: TextField(
                        controller: _fromCtrl,
                        decoration: const InputDecoration(
                          labelText: 'Da stazione',
                          border: OutlineInputBorder(),
                          isDense: true,
                        ),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: TextField(
                        controller: _toCtrl,
                        decoration: const InputDecoration(
                          labelText: 'A punto',
                          border: OutlineInputBorder(),
                          isDense: true,
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 8),
                TextField(
                  controller: _notesCtrl,
                  decoration: const InputDecoration(
                    labelText: 'Note punto',
                    border: OutlineInputBorder(),
                    isDense: true,
                  ),
                ),
                const SizedBox(height: 10),
                FilledButton.icon(
                  style: FilledButton.styleFrom(
                      backgroundColor: const Color(0xFFE30613)),
                  onPressed: _savePoint,
                  icon: const Icon(Icons.save_outlined),
                  label: const Text('Salva battuta'),
                ),
              ],
            ),
          ),
        ),
        const SizedBox(height: 10),
        if (widget.projectPoints.isNotEmpty)
          Card(
            margin: EdgeInsets.zero,
            child: ListView.separated(
              shrinkWrap: true,
              physics: const NeverScrollableScrollPhysics(),
              itemCount: widget.projectPoints.length,
              separatorBuilder: (_, __) => const Divider(height: 1),
              itemBuilder: (_, idx) {
                final pt = widget.projectPoints[idx];
                return ListTile(
                  dense: true,
                  title: Text('${pt.measure} m (${pt.fromPoint} → ${pt.toPoint})'),
                  subtitle: pt.notes.isNotEmpty ? Text(pt.notes) : null,
                  trailing: IconButton(
                    icon: const Icon(Icons.delete_outline,
                        color: Color(0xFFE30613)),
                    onPressed: () => widget.onDeletePoint(pt.id),
                  ),
                );
              },
            ),
          ),
      ],
    );
  }
}
