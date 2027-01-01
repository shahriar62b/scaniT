import 'dart:io';

import 'package:drift/drift.dart';
import 'package:path/path.dart' as p;
import 'package:uuid/uuid.dart';

import '../services/export_service.dart';
import '../services/image_processor.dart';
import '../services/storage_manager.dart';
import '../services/storage_service.dart';
import 'database.dart';
import 'models.dart';

typedef Progress = void Function(int done, int total);

/// Keeps the database and the files on disk in step.
class DocumentRepository {
  DocumentRepository({
    required this.db,
    required this.storage,
    this.space,
    this.processor = const ImageProcessor(),
    this.exporter = const ExportService(),
  });

  final AppDatabase db;
  final StorageService storage;
  final StorageManager? space;
  final ImageProcessor processor;
  final ExportService exporter;

  static const _uuid = Uuid();

  /// Cards start unfiltered: they are colourful and carry a portrait, which
  /// the clean-up for white paper would distort.
  static ScanFilter defaultFilter(DocumentLayout layout) =>
      layout == DocumentLayout.idCard
          ? ScanFilter.original
          : ScanFilter.enhanced;

  File originalOf(ScanPage page) =>
      storage.original(page.documentId, page.originalFile);
  File processedOf(ScanPage page) =>
      storage.processed(page.documentId, page.processedFile);

  /// Creates a document from image files. Returns a null id if none of them
  /// could be read. `failed` lists the names of unreadable files.
  Future<({String? id, List<String> failed})> createDocument(
      List<String> imagePaths,
      {DocumentLayout layout = DocumentLayout.pages,
      Progress? onProgress}) async {
    final id = _uuid.v4();
    final now = DateTime.now();
    await db.into(db.documents).insert(DocumentsCompanion.insert(
        id: id,
        name: defaultName(now, layout),
        createdAt: now,
        updatedAt: now,
        layout: Value(layout.name)));
    final failed = await addPages(id, imagePaths, onProgress: onProgress);
    if (failed.length == imagePaths.length) {
      await deleteDocument(id);
      return (id: null, failed: failed);
    }
    return (id: id, failed: failed);
  }

  /// Appends images as pages and returns the names of unreadable files.
  Future<List<String>> addPages(String documentId, List<String> imagePaths,
      {Progress? onProgress}) async {
    final failed = <String>[];
    final document = await (db.select(db.documents)
          ..where((d) => d.id.equals(documentId)))
        .getSingle();
    final filter = defaultFilter(DocumentLayout.parse(document.layout));
    // One at a time: full-size photos need a lot of memory.
    for (final (i, path) in imagePaths.indexed) {
      onProgress?.call(i, imagePaths.length);
      try {
        final files = await _importImage(documentId, path, filter);
        final existing = await db.getPages(documentId);
        await db.into(db.pages).insert(PagesCompanion.insert(
              id: _uuid.v4(),
              documentId: documentId,
              position: existing.isEmpty ? 0 : existing.last.position + 1,
              originalFile: files.original,
              processedFile: files.processed,
              corners: files.corners.encode(),
              filter: filter.name,
            ));
      } on ImageDecodeException {
        failed.add(p.basename(path));
      } on PathNotFoundException {
        failed.add(p.basename(path));
      }
    }
    await db.touch(documentId);
    await space?.discard(imagePaths);
    return failed;
  }

  Future<({String original, String processed, Corners corners})> _importImage(
      String documentId, String path, ScanFilter filter) async {
    var bytes = await File(path).readAsBytes();
    var extension = p.extension(path).toLowerCase();
    if (space?.compactOriginals ?? false) {
      final smaller = await processor.compact(bytes);
      if (smaller.length < bytes.length) {
        bytes = smaller;
        extension = '.jpg';
      }
    }
    final corners = await processor.detectCorners(bytes);
    final result =
        await processor.process(bytes, corners: corners, filter: filter);
    final original = '${_uuid.v4()}$extension';
    await storage.write(storage.original(documentId, original), bytes);
    return (
      original: original,
      processed: await _writeProcessed(documentId, result),
      corners: corners,
    );
  }

  /// Every result gets a new file name, so a cached old image is never shown.
  Future<String> _writeProcessed(String documentId, Uint8List bytes) async {
    final name = '${_uuid.v4()}.jpg';
    await storage.write(storage.processed(documentId, name), bytes);
    return name;
  }

  /// Rebuilds a page from its untouched original with new settings.
  /// Also runs when nothing changed, so that saving an older page gives it the
  /// current version of its filter.
  Future<void> updatePage(String pageId,
      {Corners? corners, ScanFilter? filter, int? rotation}) async {
    final page = await db.getPage(pageId);
    final newCorners = corners ?? Corners.decode(page.corners);
    final newFilter = filter ?? ScanFilter.parse(page.filter);
    final newRotation = (rotation ?? page.rotation) % 4;
    final result = await processor.process(
      await originalOf(page).readAsBytes(),
      corners: newCorners,
      filter: newFilter,
      rotation: newRotation,
    );
    final name = await _writeProcessed(page.documentId, result);
    await _savePage(
        page,
        PagesCompanion(
          processedFile: Value(name),
          corners: Value(newCorners.encode()),
          filter: Value(newFilter.name),
          rotation: Value(newRotation),
        ));
    await storage.deleteQuietly(processedOf(page));
  }

  /// Swaps the photo of a page (retake), keeping its position and filter.
  /// Throws [ImageDecodeException] and changes nothing if it is unreadable.
  Future<void> replacePage(String pageId, String imagePath) async {
    final page = await db.getPage(pageId);
    final files = await _importImage(page.documentId, imagePath,
        ScanFilter.parse(page.filter));
    await _savePage(
        page,
        PagesCompanion(
          originalFile: Value(files.original),
          processedFile: Value(files.processed),
          corners: Value(files.corners.encode()),
          rotation: const Value(0),
        ));
    await space?.discard([imagePath]);
    await storage.deleteQuietly(originalOf(page));
    await storage.deleteQuietly(processedOf(page));
  }

  Future<void> _savePage(ScanPage page, PagesCompanion changes) async {
    await (db.update(db.pages)..where((t) => t.id.equals(page.id)))
        .write(changes);
    await db.touch(page.documentId);
  }

  Future<void> applyFilterToAll(String documentId, ScanFilter filter,
      {Progress? onProgress}) async {
    final pages = await db.getPages(documentId);
    for (final (i, page) in pages.indexed) {
      onProgress?.call(i, pages.length);
      await updatePage(page.id, filter: filter);
    }
  }

  Future<void> deletePage(String pageId) async {
    final page = await db.getPage(pageId);
    await (db.delete(db.pages)..where((t) => t.id.equals(pageId))).go();
    await db.touch(page.documentId);
    await storage.deleteQuietly(originalOf(page));
    await storage.deleteQuietly(processedOf(page));
  }

  /// Moves a page so that it ends up at index [to].
  Future<void> movePage(String documentId, String pageId, int to) async {
    final ids = [for (final page in await db.getPages(documentId)) page.id];
    if (!ids.remove(pageId)) return;
    ids.insert(to.clamp(0, ids.length), pageId);
    await db.setPageOrder(documentId, ids);
  }

  Future<void> rename(String documentId, String name) async {
    final trimmed = name.trim();
    if (trimmed.isEmpty) return;
    await (db.update(db.documents)..where((d) => d.id.equals(documentId)))
        .write(DocumentsCompanion(
            name: Value(trimmed), updatedAt: Value(DateTime.now())));
  }

  Future<void> deleteDocument(String documentId) async {
    await (db.delete(db.documents)..where((d) => d.id.equals(documentId)))
        .go();
    await storage.deleteDocument(documentId);
  }

  Future<void> setLayout(String documentId, DocumentLayout layout) =>
      (db.update(db.documents)..where((d) => d.id.equals(documentId))).write(
          DocumentsCompanion(
              layout: Value(layout.name), updatedAt: Value(DateTime.now())));

  Future<List<String>> _finishedPages(String documentId) async {
    final pages = await db.getPages(documentId);
    if (pages.isEmpty) throw StateError('The document has no pages');
    return [for (final page in pages) processedOf(page).path];
  }

  Future<File> exportPdf(ScanDocument document,
      [ExportOptions options = const ExportOptions()]) async {
    final bytes = await exporter.pdf(
        document.name,
        await _finishedPages(document.id),
        DocumentLayout.parse(document.layout),
        options);
    final name = StorageService.safeFileName(document.name);
    final files = await storage.writeExports(document.id, {'$name.pdf': bytes});
    return files.single;
  }

  /// Exports one JPEG per page, or per sheet for ID cards.
  Future<List<File>> exportJpgs(ScanDocument document,
      [ExportOptions options = const ExportOptions()]) async {
    final images = await exporter.jpgs(await _finishedPages(document.id),
        DocumentLayout.parse(document.layout), options);
    final name = StorageService.safeFileName(document.name);
    final digits = '${images.length}'.length;
    return storage.writeExports(document.id, {
      for (final (i, bytes) in images.indexed)
        images.length == 1
            ? '$name.jpg'
            : '$name ${'${i + 1}'.padLeft(digits, '0')}.jpg': bytes,
    });
  }

  static String defaultName(DateTime t,
      [DocumentLayout layout = DocumentLayout.pages]) {
    final kind = layout == DocumentLayout.idCard ? 'ID card' : 'Scan';
    String two(int n) => n.toString().padLeft(2, '0');
    return '$kind ${t.year}-${two(t.month)}-${two(t.day)} '
        '${two(t.hour)}.${two(t.minute)}';
  }
}
