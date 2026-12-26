import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:gal/gal.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path/path.dart' as p;
import 'package:printing/printing.dart';
import 'package:share_plus/share_plus.dart';

import '../../app/dialogs.dart';
import '../../app/providers.dart';
import '../../data/database.dart';
import '../../data/models.dart';
import '../../services/export_service.dart';
import '../capture/capture.dart' show hasCamera;

Future<void> showExportSheet(BuildContext context, ScanDocument document) =>
    showModalBottomSheet<void>(
      context: context,
      showDragHandle: true,
      isScrollControlled: true,
      builder: (_) => ExportSheet(document: document),
    );

class ExportSheet extends ConsumerStatefulWidget {
  const ExportSheet({super.key, required this.document});
  final ScanDocument document;

  @override
  ConsumerState<ExportSheet> createState() => _ExportSheetState();
}

class _ExportSheetState extends ConsumerState<ExportSheet> {
  // Remembered until the app closes.
  static ExportFormat _format = ExportFormat.pdf;
  static PdfPageSize _size = PdfPageSize.a4;
  static PdfQuality _quality = PdfQuality.high;
  static CardSize _cardSize = CardSize.actual;

  final _shareKey = GlobalKey();

  bool get _isCard => widget.document.layout == DocumentLayout.idCard.name;
  bool get _isPdf => _format == ExportFormat.pdf;
  bool get _canShare => !Platform.isLinux;

  /// Creates the files and hands them to [use], then closes the sheet if that
  /// returns true.
  Future<void> _run(Future<bool> Function(List<File> files) use) async {
    final repo = ref.read(repositoryProvider);
    final options = ExportOptions(
        pageSize: _size, quality: _quality, cardSize: _cardSize);
    final files = await runWithProgress(
        context,
        _isPdf ? 'Creating PDF' : 'Creating images',
        (_) async => _isPdf
            ? [await repo.exportPdf(widget.document, options)]
            : await repo.exportJpgs(widget.document, options));
    if (files == null || !mounted) return;
    try {
      if (await use(files) && mounted) Navigator.pop(context);
    } catch (error) {
      if (!mounted) return;
      Navigator.pop(context);
      showMessage(context, 'Could not finish the export: $error');
    }
  }

  Future<bool> _save(List<File> files) async {
    final messenger = ScaffoldMessenger.of(context);
    final message = _isPdf
        ? await _savePdf(files.single)
        : hasCamera
            ? await _saveToGallery(files)
            : await _saveToFolder(files);
    if (message == null) return false;
    messenger.showSnackBar(SnackBar(content: Text(message)));
    return true;
  }

  // Each of these returns what to tell the user, or null if they cancelled.

  Future<String?> _saveToGallery(List<File> images) async {
    if (!await Gal.hasPermission() && !await Gal.requestPermission()) {
      return 'LocalScan is not allowed to add photos to the gallery';
    }
    for (final image in images) {
      await Gal.putImage(image.path);
    }
    return images.length == 1
        ? 'Image saved to your gallery'
        : '${images.length} images saved to your gallery';
  }

  Future<String?> _saveToFolder(List<File> images) async {
    final folder = await FilePicker.pickDirectory(
        dialogTitle: 'Choose a folder for the images');
    if (folder == null) return null;
    for (final image in images) {
      await image.copy(await _freePath(folder.toFilePath(), image.path));
    }
    return images.length == 1 ? 'Image saved' : '${images.length} images saved';
  }

  /// Never overwrites a file that is already in the folder.
  Future<String> _freePath(String folder, String source) async {
    final name = p.basenameWithoutExtension(source);
    var path = p.join(folder, '$name.jpg');
    for (var i = 2; await File(path).exists(); i++) {
      path = p.join(folder, '$name ($i).jpg');
    }
    return path;
  }

  Future<String?> _savePdf(File pdf) async {
    final saved = await FilePicker.saveFile(
      dialogTitle: 'Save PDF',
      fileName: p.basename(pdf.path),
      bytes: await pdf.readAsBytes(),
      mimeType: 'application/pdf',
      windowsOptions: const WindowsOptions(saveExtensions: ['pdf']),
      linuxOptions: const LinuxOptions(saveExtensions: ['pdf']),
      darwinOptions: const DarwinOptions(saveExtensions: ['pdf']),
    );
    return saved == null ? null : 'PDF saved';
  }

  Future<bool> _share(List<File> files) async {
    // iPads and Macs show the share sheet next to this rectangle.
    final box = _shareKey.currentContext?.findRenderObject() as RenderBox?;
    await SharePlus.instance.share(ShareParams(
      files: [
        for (final file in files)
          XFile(file.path,
              mimeType: _isPdf ? 'application/pdf' : 'image/jpeg'),
      ],
      subject: widget.document.name,
      sharePositionOrigin:
          box == null ? null : box.localToGlobal(Offset.zero) & box.size,
    ));
    return true;
  }

  Future<bool> _print(List<File> files) async {
    final bytes = await files.single.readAsBytes();
    return Printing.layoutPdf(
        name: widget.document.name,
        dynamicLayout: false,
        onLayout: (_) => bytes);
  }

  Widget _choice<T>(String title, List<T> values, T selected,
          String Function(T) label, void Function(T) onSelected) =>
      Padding(
        padding: const EdgeInsets.only(top: 16),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(title, style: Theme.of(context).textTheme.titleSmall),
          const SizedBox(height: 8),
          Wrap(spacing: 8, runSpacing: 8, children: [
            for (final value in values)
              ChoiceChip(
                  label: Text(label(value)),
                  selected: value == selected,
                  onSelected: (_) => setState(() => onSelected(value))),
          ]),
        ]),
      );

  @override
  Widget build(BuildContext context) {
    // Cards are always placed on paper.
    final sizes = _isCard
        ? const [PdfPageSize.a4, PdfPageSize.letter]
        : PdfPageSize.values;
    return SafeArea(
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(24, 0, 24, 24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('Share or save', style: Theme.of(context).textTheme.titleLarge),
            _choice('Format', ExportFormat.values, _format, (v) => v.label,
                (v) => _format = v),
            if (_isPdf || _isCard)
              _choice('Page size', sizes,
                  sizes.contains(_size) ? _size : PdfPageSize.a4,
                  (v) => v.label, (v) => _size = v),
            if (_isCard)
              _choice('Card size', CardSize.values, _cardSize, (v) => v.label,
                  (v) => _cardSize = v),
            _choice('Quality', PdfQuality.values, _quality, (v) => v.label,
                (v) => _quality = v),
            const SizedBox(height: 24),
            if (hasCamera) ...[
              Text('Share sends it to WhatsApp, Messenger, Drive, email or any '
                  'other app on your phone.',
                  style: Theme.of(context).textTheme.bodySmall),
              const SizedBox(height: 12),
            ],
            Wrap(spacing: 12, runSpacing: 12, children: [
              // The share plugin cannot send files on Linux.
              if (_canShare)
                FilledButton.icon(
                    key: _shareKey,
                    onPressed: () => _run(_share),
                    icon: const Icon(Icons.share_outlined),
                    label: const Text('Share')),
              OutlinedButton.icon(
                  onPressed: () => _run(_save),
                  icon: const Icon(Icons.save_alt),
                  label: Text(!_isPdf && hasCamera ? 'Save to gallery' : 'Save')),
              if (_isPdf)
                OutlinedButton.icon(
                    onPressed: () => _run(_print),
                    icon: const Icon(Icons.print_outlined),
                    label: const Text('Print')),
            ]),
          ],
        ),
      ),
    );
  }
}
