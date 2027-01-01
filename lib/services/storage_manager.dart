import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:isolate';

import 'package:flutter/widgets.dart';
import 'package:path/path.dart' as p;

/// Bytes used by scans, and by files scaniT can do without.
typedef StorageUse = ({int scans, int temporary});

/// Keeps scaniT small: removes temporary files, and holds the settings about
/// storage. It never touches the photos and pages of saved documents.
///
/// Temporary files are photos the camera and file picker leave in the cache,
/// copies made for sharing, and exported PDFs and JPGs, which can be made
/// again from the pages.
class StorageManager extends ChangeNotifier with WidgetsBindingObserver {
  /// [cache] must belong to scaniT alone. It is null on desktop, where the
  /// temporary folder is shared with every other program.
  StorageManager(
      {required this.root,
      required this._settings,
      this.cache,
      DateTime Function()? now})
      : _now = now ?? DateTime.now {
    try {
      final saved = jsonDecode(_settings.readAsStringSync()) as Map;
      _automatic = saved['cleanAutomatically'] as bool? ?? true;
      _compact = saved['compactOriginals'] as bool? ?? false;
    } catch (_) {
      // No settings yet, or unreadable ones: use the defaults.
    }
  }

  /// Automatic cleaning spares newer files: another app may still be reading
  /// something that was just shared with it.
  static const keepFor = Duration(days: 1);
  static const _interval = Duration(hours: 12);

  final Directory root;
  final Directory? cache;
  final File _settings;
  final DateTime Function() _now;
  bool _automatic = true;
  bool _compact = false;
  DateTime? _lastClean;

  bool get automatic => _automatic;

  /// Whether new photos are stored smaller, with a little less detail.
  bool get compactOriginals => _compact;

  Future<void> setAutomatic(bool value) async {
    _automatic = value;
    _lastClean = null;
    await _save();
    await cleanInBackground();
  }

  Future<void> setCompactOriginals(bool value) async {
    _compact = value;
    await _save();
  }

  Future<void> _save() async {
    notifyListeners();
    await _settings.parent.create(recursive: true);
    await _settings.writeAsString(jsonEncode(
        {'cleanAutomatically': _automatic, 'compactOriginals': _compact}));
  }

  /// Runs at launch and when the app comes back, at most twice a day.
  Future<void> cleanInBackground() async {
    final last = _lastClean, now = _now();
    if (!_automatic ||
        (last != null && now.difference(last).abs() < _interval)) {
      return;
    }
    _lastClean = now;
    try {
      await _clean(now.subtract(keepFor));
    } catch (error) {
      debugPrint('Cleaning failed: $error');
    }
  }

  /// Removes every temporary file, including new ones.
  Future<void> cleanNow() => _clean(null);

  Future<void> _clean(DateTime? before) {
    final rootPath = root.path, cachePath = cache?.path;
    return Isolate.run(() {
      for (final file in _temporaryFiles(rootPath, cachePath)) {
        try {
          if (before == null || file.statSync().modified.isBefore(before)) {
            file.deleteSync();
          }
        } on FileSystemException {
          // In use or already gone. It can wait until next time.
        }
      }
    });
  }

  Future<StorageUse> measure() {
    final rootPath = root.path, cachePath = cache?.path;
    return Isolate.run(() {
      int size(Iterable<File> files) => files.fold(0, (sum, file) {
            final length = file.statSync().size;
            return length < 0 ? sum : sum + length;
          });
      final documents = _files(Directory(p.join(rootPath, 'documents')));
      return (
        scans: size(documents.where((file) => !_isExport(file))),
        temporary: size(_temporaryFiles(rootPath, cachePath)),
      );
    });
  }

  /// Deletes photos once they are saved in the library. Only files in
  /// scaniT's own cache: an imported photo may be the user's only copy.
  Future<void> discard(Iterable<String> paths) async {
    final cache = this.cache;
    if (cache == null) return;
    try {
      final folder = await cache.resolveSymbolicLinks();
      for (final path in paths) {
        final file = File(path);
        if (await file.exists() &&
            p.isWithin(folder, await file.resolveSymbolicLinks())) {
          await file.delete();
        }
      }
    } on FileSystemException {
      // Automatic cleaning will find it later.
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) unawaited(cleanInBackground());
  }

  static bool _isExport(File file) =>
      p.basename(file.parent.path) == 'exports';

  static List<File> _files(Directory folder) {
    try {
      return folder
          .listSync(recursive: true, followLinks: false)
          .whereType<File>()
          .toList();
    } on FileSystemException {
      return const [];
    }
  }

  static List<File> _temporaryFiles(String root, String? cache) => [
        ..._files(Directory(p.join(root, 'documents'))).where(_isExport),
        if (cache != null) ..._files(Directory(cache)),
      ];
}

/// A size for people: "850 KB", "12.4 MB".
String describeSize(int bytes) {
  if (bytes <= 0) return '0 MB';
  if (bytes < 1e6) return '${(bytes / 1e3).ceil()} KB';
  if (bytes < 1e9) return '${(bytes / 1e6).toStringAsFixed(1)} MB';
  return '${(bytes / 1e9).toStringAsFixed(2)} GB';
}
