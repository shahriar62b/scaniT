import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/dialogs.dart';
import '../../app/providers.dart';
import '../../app/shortcuts.dart';
import '../../data/database.dart';
import '../../data/document_repository.dart';
import '../../data/models.dart';
import '../capture/capture.dart';
import '../capture/scan_type.dart';
import '../editor/editor_screen.dart';
import '../export/export_sheet.dart';

/// The pages of one document: add, reorder, rotate, replace, delete, export.
class DocumentScreen extends ConsumerStatefulWidget {
  const DocumentScreen({super.key, required this.documentId});
  final String documentId;

  @override
  ConsumerState<DocumentScreen> createState() => _DocumentScreenState();
}

class _DocumentScreenState extends ConsumerState<DocumentScreen> {
  String get _id => widget.documentId;
  DocumentRepository get _repo => ref.read(repositoryProvider);
  bool get _isCard =>
      ref.read(documentProvider(_id)).value?.layout ==
      DocumentLayout.idCard.name;

  Future<void> _add(List<String> paths) async {
    if (paths.isEmpty || !mounted) return;
    final failed = await runWithProgress(context, 'Preparing pages',
        (progress) => _repo.addPages(_id, paths, onProgress: progress));
    if (failed != null && failed.isNotEmpty && mounted) {
      showMessage(context, describeFailures(failed));
    }
  }

  Future<void> _import() async => _add(await pickImages());
  Future<void> _scan() async => _add(await takePhotos(context,
      _isCard ? ScanType.idCard : ScanType.book));

  Future<void> _replace(ScanPage page, {required bool camera}) async {
    final paths = camera
        ? await takePhotos(context, ScanType.single)
        : await pickImages(multiple: false);
    if (paths.isEmpty || !mounted) return;
    await runWithProgress(context, 'Replacing page',
        (_) => _repo.replacePage(page.id, paths.first));
  }

  Future<void> _rotate(ScanPage page) => runWithProgress(context, 'Rotating',
      (_) => _repo.updatePage(page.id, rotation: page.rotation + 1));

  Future<void> _delete(ScanPage page, int index) async {
    if (await confirm(context,
        title: 'Delete page ${index + 1}?',
        message: 'The page and its original photo will be deleted. '
            'This cannot be undone.',
        action: 'Delete')) {
      await _repo.deletePage(page.id);
    }
  }

  Future<void> _filterAll() async {
    final filter = await showDialog<ScanFilter>(
      context: context,
      builder: (context) => SimpleDialog(
        title: const Text('Filter for all pages'),
        children: [
          for (final filter in ScanFilter.values)
            SimpleDialogOption(
                onPressed: () => Navigator.pop(context, filter),
                child: Padding(
                    padding: const EdgeInsets.symmetric(vertical: 6),
                    child: Text(filter.label))),
        ],
      ),
    );
    if (filter == null || !mounted) return;
    await runWithProgress(context, 'Applying filter',
        (progress) => _repo.applyFilterToAll(_id, filter, onProgress: progress));
  }

  Future<void> _rename(ScanDocument doc) async {
    final name = await askForName(context, doc.name);
    if (name != null) await _repo.rename(_id, name);
  }

  Future<void> _export() async {
    final doc = ref.read(documentProvider(_id)).value;
    final pages = ref.read(pagesProvider(_id)).value ?? const [];
    if (doc == null || pages.isEmpty) return;
    await showExportSheet(context, doc);
  }

  void _edit(ScanPage page) => Navigator.push(context,
      MaterialPageRoute<void>(builder: (_) => EditorScreen(page: page)));

  @override
  Widget build(BuildContext context) {
    final doc = ref.watch(documentProvider(_id)).value;
    final pages = ref.watch(pagesProvider(_id));
    final isCard = doc?.layout == DocumentLayout.idCard.name;
    final hasPages = pages.value?.isNotEmpty ?? false;
    return ScreenShortcuts(
      bindings: {
        primaryKey(LogicalKeyboardKey.keyO): _import,
        primaryKey(LogicalKeyboardKey.keyE): _export,
        primaryKey(LogicalKeyboardKey.keyP): _export,
        const SingleActivator(LogicalKeyboardKey.escape): () =>
            Navigator.maybePop(context),
      },
      child: Scaffold(
        appBar: AppBar(
          title: Text(doc?.name ?? ''),
          actions: [
            if (hasCamera)
              IconButton(
                  tooltip: 'Scan more pages',
                  icon: const Icon(Icons.add_a_photo_outlined),
                  onPressed: _scan),
            IconButton(
                tooltip: 'Import more pages',
                icon: const Icon(Icons.add_photo_alternate_outlined),
                onPressed: _import),
            PopupMenuButton<VoidCallback>(
              tooltip: 'More options',
              onSelected: (action) => action(),
              itemBuilder: (_) => [
                PopupMenuItem(
                    enabled: doc != null,
                    value: () => _rename(doc!),
                    child: const Text('Rename')),
                PopupMenuItem(
                    enabled: hasPages,
                    value: _filterAll,
                    child: const Text('Filter for all pages')),
                CheckedPopupMenuItem(
                    enabled: doc != null,
                    checked: isCard,
                    value: () => _repo.setLayout(_id,
                        isCard ? DocumentLayout.pages : DocumentLayout.idCard),
                    child: const Text('Two on one page (ID card)')),
              ],
            ),
          ],
        ),
        floatingActionButton: hasPages
            ? FloatingActionButton.extended(
                onPressed: _export,
                icon: const Icon(Icons.share),
                label: const Text('Share or save'))
            : null,
        body: ImageDropArea(
          onImages: _add,
          child: pages.when(
            loading: () => const Center(child: CircularProgressIndicator()),
            error: (error, _) =>
                Center(child: Text('Could not load the pages: $error')),
            data: (pages) => pages.isEmpty
                ? const Center(child: Text('This document has no pages.'))
                : GridView.builder(
                    padding: const EdgeInsets.fromLTRB(16, 8, 16, 100),
                    gridDelegate:
                        const SliverGridDelegateWithMaxCrossAxisExtent(
                            maxCrossAxisExtent: 240,
                            mainAxisExtent: 310,
                            crossAxisSpacing: 12,
                            mainAxisSpacing: 12),
                    itemCount: pages.length,
                    itemBuilder: (_, i) => _buildTile(pages, i, isCard),
                  ),
          ),
        ),
      ),
    );
  }

  Widget _buildTile(List<ScanPage> pages, int index, bool isCard) {
    final page = pages[index];
    void moveTo(int to) => _repo.movePage(_id, page.id, to);
    final card = _PageCard(
      image: Image.file(_repo.processedOf(page),
          key: ValueKey(page.processedFile),
          fit: BoxFit.contain,
          cacheWidth: 480,
          gaplessPlayback: true,
          errorBuilder: (_, _, _) =>
              const Icon(Icons.broken_image_outlined, size: 48)),
      label: !isCard
          ? '${index + 1}'
          : '${pages.length > 2 ? 'Card ${index ~/ 2 + 1} ' : ''}'
              '${index.isEven ? 'Front' : 'Back'}',
      onTap: () => _edit(page),
      onRotate: () => _rotate(page),
      menu: [
        PopupMenuItem(value: () => _edit(page), child: const Text('Edit')),
        if (hasCamera)
          PopupMenuItem(
              value: () => _replace(page, camera: true),
              child: const Text('Retake')),
        PopupMenuItem(
            value: () => _replace(page, camera: false),
            child: const Text('Replace image')),
        PopupMenuItem(
            enabled: index > 0,
            value: () => moveTo(index - 1),
            child: const Text('Move earlier')),
        PopupMenuItem(
            enabled: index < pages.length - 1,
            value: () => moveTo(index + 1),
            child: const Text('Move later')),
        PopupMenuItem(
            value: () => _delete(page, index), child: const Text('Delete')),
      ],
    );
    final feedback = Opacity(
        opacity: 0.85, child: SizedBox(width: 200, height: 270, child: card));
    final placeholder = Opacity(opacity: 0.3, child: card);
    return DragTarget<String>(
      key: ValueKey(page.id),
      onWillAcceptWithDetails: (details) => details.data != page.id,
      onAcceptWithDetails: (details) =>
          _repo.movePage(_id, details.data, index),
      builder: (context, candidates, _) => DecoratedBox(
        position: DecorationPosition.foreground,
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(12),
          border: candidates.isEmpty
              ? null
              : Border.all(
                  color: Theme.of(context).colorScheme.primary, width: 3),
        ),
        // On touch screens a plain drag has to scroll the list.
        child: isDesktop
            ? Draggable<String>(
                data: page.id,
                feedback: feedback,
                childWhenDragging: placeholder,
                child: card)
            : LongPressDraggable<String>(
                data: page.id,
                feedback: feedback,
                childWhenDragging: placeholder,
                child: card),
      ),
    );
  }
}

class _PageCard extends StatelessWidget {
  const _PageCard({
    required this.image,
    required this.label,
    required this.onTap,
    required this.onRotate,
    required this.menu,
  });
  final Widget image;
  final String label;
  final VoidCallback onTap;
  final VoidCallback onRotate;
  final List<PopupMenuEntry<VoidCallback>> menu;

  @override
  Widget build(BuildContext context) => Card(
        clipBehavior: Clip.antiAlias,
        margin: EdgeInsets.zero,
        child: InkWell(
          onTap: onTap,
          child: Column(children: [
            Expanded(
                child: Padding(
                    padding: const EdgeInsets.fromLTRB(8, 8, 8, 0),
                    child: Center(child: image))),
            Row(children: [
              const SizedBox(width: 12),
              Expanded(
                  child: Text(label,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: Theme.of(context).textTheme.titleSmall)),
              IconButton(
                  tooltip: 'Rotate',
                  icon: const Icon(Icons.rotate_right),
                  onPressed: onRotate),
              PopupMenuButton<VoidCallback>(
                  tooltip: 'Page options',
                  onSelected: (action) => action(),
                  itemBuilder: (_) => menu),
            ]),
          ]),
        ),
      );
}
