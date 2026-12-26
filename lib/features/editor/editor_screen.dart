import 'dart:async';
import 'dart:ui' as ui;

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/dialogs.dart';
import '../../app/providers.dart';
import '../../app/shortcuts.dart';
import '../../data/database.dart';
import '../../data/models.dart';
import 'corner_editor.dart';

/// Adjusts the corners, filter and rotation of one page.
class EditorScreen extends ConsumerStatefulWidget {
  const EditorScreen({super.key, required this.page});
  final ScanPage page;

  @override
  ConsumerState<EditorScreen> createState() => _EditorScreenState();
}

class _EditorScreenState extends ConsumerState<EditorScreen> {
  late Corners _corners = Corners.decode(widget.page.corners);
  late ScanFilter _filter = ScanFilter.parse(widget.page.filter);
  late int _rotation = widget.page.rotation;
  bool _cropping = false;

  Uint8List? _original;
  ui.Image? _photo;
  Uint8List? _preview;
  String? _error;
  int _previewRequest = 0;

  bool get _changed =>
      _corners.encode() != widget.page.corners ||
      _filter.name != widget.page.filter ||
      _rotation != widget.page.rotation;

  @override
  void initState() {
    super.initState();
    unawaited(_load());
  }

  @override
  void dispose() {
    _photo?.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    try {
      final bytes =
          await ref.read(repositoryProvider).originalOf(widget.page).readAsBytes();
      final buffer = await ui.ImmutableBuffer.fromUint8List(bytes);
      // Shrink for the screen. Flutter applies the EXIF rotation, as OpenCV
      // does, so the corner positions mean the same in both.
      final codec = await ui.instantiateImageCodecWithSize(buffer,
          getTargetSize: (w, h) {
        final scale = 2000 / (w > h ? w : h);
        return scale >= 1
            ? const ui.TargetImageSize()
            : ui.TargetImageSize(
                width: (w * scale).round(), height: (h * scale).round());
      });
      final photo = (await codec.getNextFrame()).image;
      codec.dispose();
      if (!mounted) {
        photo.dispose();
        return;
      }
      setState(() {
        _original = bytes;
        _photo = photo;
      });
      await _refreshPreview();
    } catch (error) {
      if (mounted) setState(() => _error = 'Could not open the photo: $error');
    }
  }

  Future<void> _refreshPreview() async {
    final original = _original;
    if (original == null) return;
    final request = ++_previewRequest;
    try {
      final preview = await ref.read(repositoryProvider).processor.process(
          original,
          corners: _corners,
          filter: _filter,
          rotation: _rotation,
          maxSide: 2600);
      // Ignore results that a newer change has overtaken.
      if (mounted && request == _previewRequest) {
        setState(() => _preview = preview);
      }
    } catch (error) {
      if (mounted) setState(() => _error = 'Could not show the page: $error');
    }
  }

  void _update(VoidCallback change) {
    setState(change);
    unawaited(_refreshPreview());
  }

  void _showCrop(bool cropping) {
    setState(() {
      _cropping = cropping;
      if (!cropping) _preview = null;
    });
    if (!cropping) unawaited(_refreshPreview());
  }

  Future<void> _detect() async {
    final original = _original;
    if (original == null) return;
    final corners = await runWithProgress(context, 'Finding the page',
        (_) => ref.read(repositoryProvider).processor.detectCorners(original));
    if (corners == null || !mounted) return;
    setState(() => _corners = corners);
    if (corners == Corners.full) {
      showMessage(context, 'No page edges found. Drag the corners by hand.');
    }
  }

  Future<void> _save() async {
    if (_photo == null) return;
    final saved = await runWithProgress(context, 'Saving page', (_) async {
      await ref.read(repositoryProvider).updatePage(widget.page.id,
          corners: _corners, filter: _filter, rotation: _rotation);
      return true;
    });
    if (saved == true && mounted) Navigator.pop(context);
  }

  Future<void> _close() async {
    if (_changed &&
        !await confirm(context,
            title: 'Discard changes?',
            message: 'Your changes to this page will be lost.',
            action: 'Discard')) {
      return;
    }
    if (mounted) Navigator.pop(context);
  }

  @override
  Widget build(BuildContext context) => PopScope(
        canPop: false,
        onPopInvokedWithResult: (didPop, _) {
          if (!didPop) _close();
        },
        child: ScreenShortcuts(
          bindings: {
            const SingleActivator(LogicalKeyboardKey.escape): _close,
            primaryKey(LogicalKeyboardKey.keyS): _save,
          },
          child: Scaffold(
            appBar: AppBar(
              title: const Text('Edit page'),
              actions: [
                Padding(
                  padding: const EdgeInsets.only(right: 12),
                  child: FilledButton(
                      onPressed: _photo == null ? null : _save,
                      child: const Text('Save')),
                ),
              ],
            ),
            body: SafeArea(
              child: Column(children: [
                Expanded(child: _buildCanvas()),
                const SizedBox(height: 8),
                SegmentedButton<bool>(
                  segments: const [
                    ButtonSegment(
                        value: false,
                        icon: Icon(Icons.auto_fix_high),
                        label: Text('Look')),
                    ButtonSegment(
                        value: true, icon: Icon(Icons.crop), label: Text('Crop')),
                  ],
                  selected: {_cropping},
                  onSelectionChanged: (s) => _showCrop(s.single),
                ),
                Padding(
                  padding: const EdgeInsets.all(12),
                  child: Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    alignment: WrapAlignment.center,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    children: _cropping ? _cropTools() : _lookTools(),
                  ),
                ),
              ]),
            ),
          ),
        ),
      );

  Widget _buildCanvas() {
    final photo = _photo, preview = _preview;
    if (_error != null) return Center(child: Text(_error!));
    if (photo == null) return const Center(child: CircularProgressIndicator());
    if (_cropping) {
      return CornerEditor(
          image: photo,
          corners: _corners,
          onChanged: (corners) => setState(() => _corners = corners));
    }
    if (preview == null) return const Center(child: CircularProgressIndicator());
    return InteractiveViewer(
      maxScale: 6,
      child: Center(
        child: Padding(
            padding: const EdgeInsets.all(16),
            child: Image.memory(preview, gaplessPlayback: true)),
      ),
    );
  }

  List<Widget> _lookTools() => [
        for (final filter in ScanFilter.values)
          ChoiceChip(
              label: Text(filter.label),
              selected: _filter == filter,
              onSelected: (_) => _update(() => _filter = filter)),
        IconButton(
            tooltip: 'Rotate left',
            icon: const Icon(Icons.rotate_left),
            onPressed: () => _update(() => _rotation = (_rotation + 3) % 4)),
        IconButton(
            tooltip: 'Rotate right',
            icon: const Icon(Icons.rotate_right),
            onPressed: () => _update(() => _rotation = (_rotation + 1) % 4)),
      ];

  List<Widget> _cropTools() => [
        OutlinedButton.icon(
            onPressed: _detect,
            icon: const Icon(Icons.auto_awesome),
            label: const Text('Find edges')),
        OutlinedButton.icon(
            onPressed: () => setState(() => _corners = Corners.full),
            icon: const Icon(Icons.crop_free),
            label: const Text('Whole photo')),
      ];
}
