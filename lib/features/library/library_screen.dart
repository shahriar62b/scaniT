import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/dialogs.dart';
import '../../app/providers.dart';
import '../../app/shortcuts.dart';
import '../../data/database.dart';
import '../../data/models.dart';
import '../capture/capture.dart';
import '../capture/scan_type.dart';
import '../../services/app_lock.dart';
import '../document/document_screen.dart';
import '../../services/updater.dart';
import '../export/export_sheet.dart';
import '../update/update_banner.dart';

class LibraryScreen extends ConsumerStatefulWidget {
  const LibraryScreen({super.key});

  @override
  ConsumerState<LibraryScreen> createState() => _LibraryScreenState();
}

class _LibraryScreenState extends ConsumerState<LibraryScreen> {
  final _search = TextEditingController();
  final _searchFocus = FocusNode();

  @override
  void dispose() {
    _search.dispose();
    _searchFocus.dispose();
    super.dispose();
  }

  Future<void> _create(List<String> paths,
      [DocumentLayout layout = DocumentLayout.pages]) async {
    if (paths.isEmpty || !mounted) return;
    final result = await runWithProgress(
        context,
        'Preparing pages',
        (progress) => ref
            .read(repositoryProvider)
            .createDocument(paths, layout: layout, onProgress: progress));
    if (result == null || !mounted) return;
    if (result.failed.isNotEmpty) {
      showMessage(context, describeFailures(result.failed));
    }
    if (result.id != null) _open(result.id!);
  }

  Future<void> _import() => _start(importImages);
  Future<void> _scan() => _start(takePhotos);

  Future<void> _start(
      Future<List<String>> Function(BuildContext, ScanType) getImages) async {
    final type = await askScanType(context);
    if (type == null || !mounted) return;
    await _create(await getImages(context, type), type.layout);
  }

  Updater get _updater => ref.read(updaterProvider);

  Future<void> _checkForUpdates() async {
    final result = await runWithProgress(context, 'Checking for updates',
        (_) async => (release: await _updater.check()));
    if (result == null || !mounted) return;
    if (result.release case final release?) {
      await offerUpdate(context, _updater, release);
    } else {
      showMessage(context, 'You have the latest version');
    }
  }

  void _showAbout() => showAboutDialog(
        context: context,
        applicationName: 'scaniT',
        applicationVersion: 'Version ${_updater.currentVersion}',
        applicationIcon: Image.asset('assets/logo.png', width: 56),
        applicationLegalese: 'Free and open source under the MIT License\n'
            'github.com/shahriar62b/scaniT',
      );

  Future<void> _toggleLock() async {
    final lock = ref.read(appLockProvider);
    final result = await lock.setEnabled(!lock.enabled);
    if (!mounted) return;
    showMessage(
        context,
        switch (result) {
          AuthResult.success => lock.enabled
              ? 'App lock is on. scaniT locks after a minute away.'
              : 'App lock is off',
          AuthResult.notSetUp =>
            "Set up a screen lock or fingerprint in your device's settings "
                'first',
          AuthResult.failed => 'Not confirmed, so nothing was changed',
        });
  }

  void _open(String id) => Navigator.push(context,
      MaterialPageRoute<void>(builder: (_) => DocumentScreen(documentId: id)));

  @override
  Widget build(BuildContext context) {
    final library = ref.watch(libraryProvider);
    return ScreenShortcuts(
      bindings: {
        primaryKey(LogicalKeyboardKey.keyO): _import,
        primaryKey(LogicalKeyboardKey.keyF): _searchFocus.requestFocus,
      },
      child: Scaffold(
        appBar: AppBar(title: const Text('scaniT'), actions: [
          PopupMenuButton<VoidCallback>(
            tooltip: 'Settings',
            onSelected: (action) => action(),
            itemBuilder: (_) => [
              if (AppLock.available)
                CheckedPopupMenuItem(
                    checked: ref.read(appLockProvider).enabled,
                    value: _toggleLock,
                    child: const Text('App lock')),
              if (Updater.supported) ...[
                CheckedPopupMenuItem(
                    checked: _updater.automatic,
                    value: () => _updater.setAutomatic(!_updater.automatic),
                    child: const Text('Check for updates daily')),
                PopupMenuItem(
                    value: _checkForUpdates,
                    child: const Text('Check for updates now')),
              ],
              PopupMenuItem(
                  value: _showAbout, child: const Text('About scaniT')),
            ],
          ),
        ]),
        floatingActionButton: hasCamera
            ? Column(mainAxisSize: MainAxisSize.min, children: [
                FloatingActionButton.small(
                    heroTag: 'import',
                    tooltip: 'Import images',
                    onPressed: _import,
                    child: const Icon(Icons.photo_library_outlined)),
                const SizedBox(height: 12),
                FloatingActionButton(
                    heroTag: 'scan',
                    tooltip: 'Scan with camera',
                    onPressed: _scan,
                    child: const Icon(Icons.camera_alt_outlined)),
              ])
            : FloatingActionButton.extended(
                tooltip: 'Import images',
                onPressed: _import,
                icon: const Icon(Icons.add_photo_alternate_outlined),
                label: const Text('Import images')),
        body: ImageDropArea(
          onImages: _create,
          child: Column(children: [
            const UpdateBanner(),
            Expanded(
              child: library.when(
            loading: () => const Center(child: CircularProgressIndicator()),
            error: (error, _) =>
                Center(child: Text('Could not open the library: $error')),
            data: _buildLibrary,
              ),
            ),
          ]),
        ),
      ),
    );
  }

  Widget _buildLibrary(List<DocumentSummary> all) {
    if (all.isEmpty) {
      return _Message(
        icon: Icons.document_scanner_outlined,
        title: 'No documents yet',
        text: hasCamera
            ? 'Scan a page with the camera or import a photo.'
            : 'Import photos of a document, or drop them here.',
      );
    }
    final query = _search.text.trim().toLowerCase();
    final shown = [
      for (final item in all)
        if (item.document.name.toLowerCase().contains(query)) item,
    ];
    return Column(children: [
      Padding(
        padding: const EdgeInsets.fromLTRB(16, 4, 16, 8),
        child: TextField(
          controller: _search,
          focusNode: _searchFocus,
          onChanged: (_) => setState(() {}),
          decoration: InputDecoration(
            hintText: 'Search documents',
            prefixIcon: const Icon(Icons.search),
            suffixIcon: _search.text.isEmpty
                ? null
                : IconButton(
                    tooltip: 'Clear search',
                    icon: const Icon(Icons.close),
                    onPressed: () => setState(_search.clear)),
            border:
                OutlineInputBorder(borderRadius: BorderRadius.circular(28)),
            isDense: true,
          ),
        ),
      ),
      Expanded(
        child: shown.isEmpty
            ? const _Message(
                icon: Icons.search_off,
                title: 'No matches',
                text: 'Try a different name.')
            : GridView.builder(
                padding: const EdgeInsets.fromLTRB(16, 8, 16, 120),
                gridDelegate: const SliverGridDelegateWithMaxCrossAxisExtent(
                    maxCrossAxisExtent: 220,
                    mainAxisExtent: 270,
                    crossAxisSpacing: 12,
                    mainAxisSpacing: 12),
                itemCount: shown.length,
                itemBuilder: (_, i) => _DocumentCard(
                    key: ValueKey(shown[i].document.id),
                    summary: shown[i],
                    onOpen: () => _open(shown[i].document.id)),
              ),
      ),
    ]);
  }
}

class _DocumentCard extends ConsumerWidget {
  const _DocumentCard({super.key, required this.summary, required this.onOpen});
  final DocumentSummary summary;
  final VoidCallback onOpen;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final repo = ref.read(repositoryProvider);
    final doc = summary.document;
    final theme = Theme.of(context);
    final date = MaterialLocalizations.of(context).formatShortDate(doc.updatedAt);
    final count = summary.pageCount;
    final contents = doc.layout == DocumentLayout.idCard.name
        ? 'ID card'
        : '$count ${count == 1 ? 'page' : 'pages'}';
    return Card(
      clipBehavior: Clip.antiAlias,
      margin: EdgeInsets.zero,
      child: InkWell(
        onTap: onOpen,
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Expanded(
            child: ColoredBox(
              color: theme.colorScheme.surfaceContainerHighest,
              child: summary.coverFile == null
                  ? const Icon(Icons.insert_drive_file_outlined, size: 48)
                  : Image.file(repo.storage.processed(doc.id, summary.coverFile!),
                      fit: BoxFit.cover,
                      alignment: Alignment.topCenter,
                      cacheWidth: 440,
                      errorBuilder: (_, _, _) =>
                          const Icon(Icons.broken_image_outlined, size: 48)),
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(12, 6, 0, 6),
            child: Row(children: [
              Expanded(
                child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(doc.name,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: theme.textTheme.titleSmall),
                      Text('$contents · $date',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: theme.textTheme.bodySmall),
                    ]),
              ),
              PopupMenuButton<VoidCallback>(
                tooltip: 'Document options',
                onSelected: (action) => action(),
                itemBuilder: (_) => [
                  PopupMenuItem(
                      value: () => showExportSheet(context, doc),
                      child: const Text('Share or save')),
                  PopupMenuItem(
                      value: () async {
                        final name = await askForName(context, doc.name);
                        if (name != null) await repo.rename(doc.id, name);
                      },
                      child: const Text('Rename')),
                  PopupMenuItem(
                      value: () async {
                        if (await confirm(context,
                            title: 'Delete document?',
                            message:
                                '"${doc.name}" and its original photos will be '
                                'deleted from scaniT. This cannot be undone.',
                            action: 'Delete')) {
                          await repo.deleteDocument(doc.id);
                        }
                      },
                      child: const Text('Delete')),
                ],
              ),
            ]),
          ),
        ]),
      ),
    );
  }
}

class _Message extends StatelessWidget {
  const _Message({required this.icon, required this.title, required this.text});
  final IconData icon;
  final String title;
  final String text;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(32),
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          Icon(icon, size: 64, color: theme.colorScheme.outline),
          const SizedBox(height: 16),
          Text(title, style: theme.textTheme.titleLarge),
          const SizedBox(height: 8),
          Text(text, textAlign: TextAlign.center),
        ]),
      ),
    );
  }
}
