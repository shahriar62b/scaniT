import 'dart:io';
import 'dart:typed_data';

import 'package:path/path.dart' as p;

/// Reads and writes the files of each document under [root]:
/// `documents/<id>/{originals,processed,exports}`.
class StorageService {
  StorageService(this.root);
  final Directory root;

  File get databaseFile => File(p.join(root.path, 'localscan.sqlite'));

  Directory _documentDir(String id) =>
      Directory(p.join(root.path, 'documents', id));

  File original(String documentId, String name) =>
      File(p.join(_documentDir(documentId).path, 'originals', name));

  File processed(String documentId, String name) =>
      File(p.join(_documentDir(documentId).path, 'processed', name));

  Future<File> write(File file, Uint8List bytes) async {
    await file.parent.create(recursive: true);
    return file.writeAsBytes(bytes, flush: true);
  }

  /// Writes exported files, replacing earlier exports of the same document.
  Future<List<File>> writeExports(
      String documentId, Map<String, Uint8List> files) async {
    final dir = Directory(p.join(_documentDir(documentId).path, 'exports'));
    if (await dir.exists()) {
      await for (final old in dir.list()) {
        await deleteQuietly(old);
      }
    }
    return [
      for (final MapEntry(key: name, value: bytes) in files.entries)
        await write(File(p.join(dir.path, name)), bytes),
    ];
  }

  Future<void> deleteDocument(String id) => deleteQuietly(_documentDir(id));

  /// Deletes a file or folder. A leftover file (for example one that another
  /// program has open) only wastes space, so it is not treated as an error.
  Future<void> deleteQuietly(FileSystemEntity entity) async {
    try {
      if (await entity.exists()) await entity.delete(recursive: true);
    } on FileSystemException {
      // Left behind on purpose, see above.
    }
  }

  /// Turns a document name into a file name that is valid on every platform.
  static String safeFileName(String name) {
    var safe = name
        .replaceAll(RegExp(r'[<>:"/\\|?*\x00-\x1f]'), '_')
        .replaceAll(RegExp(r'[. ]+$'), '')
        .trim();
    // By code point, so an emoji is never cut in half.
    if (safe.runes.length > 80) {
      safe = String.fromCharCodes(safe.runes.take(80)).trim();
    }
    if (RegExp(r'^(con|prn|aux|nul|com\d|lpt\d)(\..*)?$', caseSensitive: false)
        .hasMatch(safe)) {
      safe = '_$safe';
    }
    return safe.isEmpty ? 'Scan' : safe;
  }
}
