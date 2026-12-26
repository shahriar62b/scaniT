import 'package:desktop_drop/desktop_drop.dart';
import 'package:file_picker/file_picker.dart';
import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path/path.dart' as p;

import '../../app/dialogs.dart';
import 'camera_screen.dart';
import 'scan_type.dart';

const _extensions = ['jpg', 'jpeg', 'png'];

bool get hasCamera =>
    defaultTargetPlatform == TargetPlatform.android ||
    defaultTargetPlatform == TargetPlatform.iOS;

bool get isDesktop => !hasCamera;

/// Lets the user choose images. Returns an empty list if they cancel.
Future<List<String>> pickImages(
    {bool multiple = true, String title = 'Import images'}) async {
  final List<PlatformFile> files;
  if (multiple) {
    files = await FilePicker.pickFiles(
        dialogTitle: title,
        type: FileType.custom,
        allowedExtensions: _extensions);
  } else {
    final file = await FilePicker.pickFile(
        dialogTitle: title,
        type: FileType.custom,
        allowedExtensions: _extensions);
    files = [?file];
  }
  return [for (final file in files) file.path ?? file.xFile.path];
}

/// Opens the camera. Returns an empty list if the user cancels.
Future<List<String>> takePhotos(BuildContext context, ScanType type) async =>
    await Navigator.of(context).push<List<String>>(MaterialPageRoute(
        builder: (_) => CameraScreen(type: type))) ??
    const [];

/// Imports what [type] needs: for a card, first the front and then the back.
Future<List<String>> importImages(BuildContext context, ScanType type) async {
  if (type != ScanType.idCard) {
    return pickImages(multiple: type == ScanType.book);
  }
  final front = await pickImages(
      multiple: false, title: 'Choose the front of the card');
  if (front.isEmpty || !context.mounted) return const [];
  final wantsBack = await confirm(context,
      title: 'Add the back?',
      message: 'Now choose the photo of the back of the card.',
      action: 'Choose back',
      cancel: 'Front only');
  if (!wantsBack) return front;
  return [
    ...front,
    ...await pickImages(multiple: false, title: 'Choose the back of the card'),
  ];
}

String describeFailures(List<String> names) => names.length == 1
    ? 'Could not read ${names.single}'
    : 'Could not read ${names.length} files: ${names.join(', ')}';

/// Accepts images dragged in from the desktop.
class ImageDropArea extends StatefulWidget {
  const ImageDropArea({super.key, required this.onImages, required this.child});
  final void Function(List<String> paths) onImages;
  final Widget child;

  @override
  State<ImageDropArea> createState() => _ImageDropAreaState();
}

class _ImageDropAreaState extends State<ImageDropArea> {
  bool _hovering = false;

  @override
  Widget build(BuildContext context) {
    if (!isDesktop) return widget.child;
    final colors = Theme.of(context).colorScheme;
    return DropTarget(
      // A screen underneath an open dialog or page must not react.
      enable: ModalRoute.of(context)?.isCurrent ?? true,
      onDragEntered: (_) => setState(() => _hovering = true),
      onDragExited: (_) => setState(() => _hovering = false),
      onDragDone: (details) {
        setState(() => _hovering = false);
        final images = [
          for (final file in details.files)
            if (_extensions.contains(
                p.extension(file.path).replaceFirst('.', '').toLowerCase()))
              file.path,
        ];
        if (images.isEmpty) {
          showMessage(context, 'Only JPG and PNG images can be added');
        } else {
          widget.onImages(images);
        }
      },
      child: Stack(children: [
        Positioned.fill(child: widget.child),
        if (_hovering)
          Positioned.fill(
            child: IgnorePointer(
              child: Container(
                margin: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: colors.primaryContainer.withValues(alpha: 0.85),
                  border: Border.all(color: colors.primary, width: 2),
                  borderRadius: BorderRadius.circular(16),
                ),
                child: Center(
                  child: Text('Drop images to add them',
                      style: Theme.of(context)
                          .textTheme
                          .titleLarge
                          ?.copyWith(color: colors.onPrimaryContainer)),
                ),
              ),
            ),
          ),
      ]),
    );
  }
}
