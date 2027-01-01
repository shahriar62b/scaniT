import 'dart:async';
import 'dart:io';

import 'package:camera/camera.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/dialogs.dart';
import '../../services/image_processor.dart';
import 'scan_type.dart';

/// Takes one or more photos and pops with their file paths.
class CameraScreen extends StatefulWidget {
  const CameraScreen({super.key, required this.type});
  final ScanType type;

  @override
  State<CameraScreen> createState() => _CameraScreenState();
}

class _CameraScreenState extends State<CameraScreen>
    with WidgetsBindingObserver {
  CameraController? _controller;
  String? _error;
  bool _taking = false;
  bool _opening = false;
  bool _torch = false;
  final _photos = <String>[];

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _open();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _controller?.dispose();
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      if (_controller == null) _open();
    } else if (state == AppLifecycleState.inactive ||
        state == AppLifecycleState.paused) {
      // Release the camera for other apps.
      final controller = _controller;
      if (controller == null) return;
      setState(() {
        _controller = null;
        _torch = false;
      });
      unawaited(controller.dispose());
    }
  }

  Future<void> _open() async {
    // The permission prompt itself pauses and resumes the app.
    if (_opening) return;
    _opening = true;
    CameraController? controller;
    try {
      final cameras = await availableCameras();
      if (cameras.isEmpty) throw CameraException('none', 'No camera found');
      final camera = cameras.firstWhere(
          (c) => c.lensDirection == CameraLensDirection.back,
          orElse: () => cameras.first);
      controller = CameraController(camera, ResolutionPreset.max,
          enableAudio: false);
      await controller.initialize();
      if (!mounted) {
        await controller.dispose();
        return;
      }
      setState(() {
        _controller = controller;
        _error = null;
      });
    } on CameraException catch (e) {
      await controller?.dispose();
      if (!mounted) return;
      setState(() => _error = e.code.startsWith('CameraAccess')
          ? 'scaniT needs the camera to scan. Allow camera access in your '
              "device's settings, or import a photo instead."
          : 'The camera could not be opened. ${e.description ?? ''}');
    } finally {
      _opening = false;
    }
  }

  Future<void> _take() async {
    final controller = _controller;
    if (controller == null || _taking) return;
    setState(() => _taking = true);
    try {
      final photo = await controller.takePicture();
      if (!mounted) return;
      if (await _isBlurry(photo.path)) {
        if (!mounted) return;
        final retake = await confirm(context,
            title: 'This photo looks blurry',
            message: 'Small print may be hard to read. Hold the phone steady '
                'and tap the page to focus.',
            action: 'Retake',
            cancel: 'Keep it');
        if (!mounted || retake) {
          _discard([photo.path]);
          return;
        }
      }
      if (!mounted) return;
      _photos.add(photo.path);
      final enough = switch (widget.type) {
        ScanType.single => true,
        ScanType.book => false,
        ScanType.idCard => _photos.length == 2,
      };
      if (enough) {
        Navigator.pop(context, _photos);
        return;
      }
    } on CameraException catch (e) {
      if (mounted) {
        showMessage(context, 'Could not take the photo. ${e.description ?? ''}');
      }
    } finally {
      if (mounted) setState(() => _taking = false);
    }
  }

  Future<bool> _isBlurry(String path) async {
    try {
      return await const ImageProcessor()
          .isBlurry(await File(path).readAsBytes());
    } catch (_) {
      return false; // Only advice: it must never cost the user a photo.
    }
  }

  /// Focuses and sets the brightness for [point], as fractions of the preview.
  Future<void> _focus(Offset point) async {
    final controller = _controller;
    if (controller == null || _taking) return;
    try {
      if (controller.value.focusPointSupported) {
        await controller.setFocusPoint(point);
      }
      if (controller.value.exposurePointSupported) {
        await controller.setExposurePoint(point);
      }
    } on CameraException {
      // The camera keeps focusing by itself.
    }
  }

  Future<void> _toggleTorch() async {
    final controller = _controller;
    if (controller == null) return;
    try {
      await controller.setFlashMode(_torch ? FlashMode.off : FlashMode.torch);
      if (mounted) setState(() => _torch = !_torch);
    } on CameraException {
      if (mounted) showMessage(context, 'This camera has no light');
    }
  }

  Future<void> _close() async {
    if (_photos.isNotEmpty &&
        !await confirm(context,
            title: 'Discard photos?',
            message: 'The photos you just took will not be saved.',
            action: 'Discard')) {
      return;
    }
    _discard(_photos);
    if (mounted) Navigator.pop(context, const <String>[]);
  }

  /// The camera saves photos in the cache. Unwanted ones must not stay there.
  void _discard(List<String> paths) {
    for (final path in paths) {
      unawaited(File(path).delete().then<void>((_) {}, onError: (_) {}));
    }
  }

  String get _title => switch (widget.type) {
        ScanType.single => 'Scan page',
        ScanType.book => 'Page ${_photos.length + 1}',
        ScanType.idCard =>
          _photos.isEmpty ? 'Front of the card' : 'Now the back of the card',
      };

  @override
  Widget build(BuildContext context) {
    final controller = _controller;
    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) _close();
      },
      child: Theme(
        data: ThemeData.dark(),
        child: Scaffold(
          backgroundColor: Colors.black,
          appBar: AppBar(
            backgroundColor: Colors.black,
            title: Text(_title),
            leading: IconButton(
                tooltip: 'Close',
                icon: const Icon(Icons.close),
                onPressed: _close),
            actions: [
              IconButton(
                tooltip: _torch ? 'Turn light off' : 'Turn light on',
                icon: Icon(_torch ? Icons.flash_on : Icons.flash_off),
                onPressed: controller == null ? null : _toggleTorch,
              ),
            ],
          ),
          body: Column(children: [
            Expanded(
              child: Center(
                child: _error != null
                    ? Padding(
                        padding: const EdgeInsets.all(32),
                        child: Text(_error!, textAlign: TextAlign.center))
                    : controller == null
                        ? const CircularProgressIndicator()
                        : CameraPreview(controller,
                            child: _FocusArea(
                              onFocus: _focus,
                              child: widget.type == ScanType.idCard
                                  ? const _CardFrame()
                                  : const SizedBox.expand(),
                            )),
              ),
            ),
            SafeArea(
              top: false,
              child: Padding(
                padding: const EdgeInsets.all(20),
                child: Row(children: [
                  Expanded(
                    child: Align(
                      alignment: Alignment.centerLeft,
                      child: _photos.isEmpty
                          ? null
                          : Image.file(File(_photos.last),
                              height: 64, cacheHeight: 200),
                    ),
                  ),
                  IconButton.filled(
                    tooltip: 'Take photo',
                    iconSize: 40,
                    padding: const EdgeInsets.all(16),
                    onPressed: controller == null || _taking ? null : _take,
                    icon: _taking
                        ? const SizedBox.square(
                            dimension: 40, child: CircularProgressIndicator())
                        : const Icon(Icons.camera_alt),
                  ),
                  Expanded(
                    child: Align(
                      alignment: Alignment.centerRight,
                      child: _photos.isEmpty
                          ? null
                          : FilledButton(
                              onPressed: _taking
                                  ? null
                                  : () => Navigator.pop(context, _photos),
                              child: Text(widget.type == ScanType.idCard
                                  ? 'Front only'
                                  : 'Done (${_photos.length})')),
                    ),
                  ),
                ]),
              ),
            ),
          ]),
        ),
      ),
    );
  }
}

/// Shows where to hold the card. Only a guide: the edges are found later.
class _CardFrame extends StatelessWidget {
  const _CardFrame();

  @override
  Widget build(BuildContext context) => Center(
        child: FractionallySizedBox(
          widthFactor: 0.88,
          child: AspectRatio(
            aspectRatio: 85.6 / 54,
            child: DecoratedBox(
              decoration: BoxDecoration(
                border: Border.all(color: Colors.white70, width: 2),
                borderRadius: BorderRadius.circular(14),
              ),
            ),
          ),
        ),
      );
}

/// Reports taps as fractions of its size and marks them with a ring.
class _FocusArea extends StatefulWidget {
  const _FocusArea({required this.onFocus, required this.child});
  final void Function(Offset point) onFocus;
  final Widget child;

  @override
  State<_FocusArea> createState() => _FocusAreaState();
}

class _FocusAreaState extends State<_FocusArea> {
  static const _ring = 72.0;
  Offset? _mark;
  Timer? _timer;

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  void _tap(Offset position, Size size) {
    widget.onFocus(Offset((position.dx / size.width).clamp(0.0, 1.0),
        (position.dy / size.height).clamp(0.0, 1.0)));
    _timer?.cancel();
    setState(() => _mark = position);
    _timer = Timer(const Duration(milliseconds: 1200),
        () => setState(() => _mark = null));
  }

  @override
  Widget build(BuildContext context) => LayoutBuilder(
        builder: (_, constraints) => GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTapUp: (d) => _tap(d.localPosition, constraints.biggest),
          child: Stack(fit: StackFit.expand, children: [
            widget.child,
            if (_mark case final mark?)
              Positioned(
                left: mark.dx - _ring / 2,
                top: mark.dy - _ring / 2,
                width: _ring,
                height: _ring,
                child: const DecoratedBox(
                  decoration: ShapeDecoration(
                      shape: CircleBorder(
                          side: BorderSide(color: Colors.amber, width: 2))),
                ),
              ),
          ]),
        ),
      );
}
