import 'dart:async';
import 'dart:convert';
import 'dart:ffi' show Abi;
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:path/path.dart' as p;

/// A published version that can be installed on this device.
class Release {
  const Release(
      {required this.version,
      required this.notes,
      required this.fileName,
      required this.url,
      required this.size,
      required this.sha256});

  final String version;
  final String notes;
  final String fileName;
  final Uri url;
  final int size;
  final String sha256;

  /// Reads GitHub's answer and picks the file for this device: the first of
  /// [suffixes] that the release has. Returns null if it has none complete,
  /// for example while it is still being uploaded.
  static Release? parse(Map<String, dynamic> json, List<String> suffixes) {
    final version = (json['tag_name'] as String).replaceFirst('v', '');
    for (final suffix in suffixes) {
      for (final asset in json['assets'] as List) {
        final name = asset['name'] as String;
        final digest = asset['digest'] as String? ?? '';
        if (name.endsWith(suffix) &&
            asset['state'] == 'uploaded' &&
            digest.startsWith('sha256:')) {
          return Release(
            version: version,
            notes: json['body'] as String? ?? '',
            fileName: p.basename(name),
            url: Uri.parse(asset['browser_download_url'] as String),
            size: asset['size'] as int,
            sha256: digest.substring(7).toLowerCase(),
          );
        }
      }
    }
    return null;
  }
}

/// Whether version [a] is newer than [b]. Both look like `1.2.3`.
bool isNewer(String a, String b) {
  List<int> parts(String v) =>
      [for (final n in v.split('+').first.split('.')) int.tryParse(n) ?? 0];
  final x = parts(a), y = parts(b);
  for (var i = 0; i < 3; i++) {
    final m = i < x.length ? x[i] : 0, n = i < y.length ? y[i] : 0;
    if (m != n) return m > n;
  }
  return false;
}

class UpdateException implements Exception {
  const UpdateException(this.message);
  final String message;
  @override
  String toString() => message;
}

/// Finds new versions on GitHub and installs them when the user agrees. This
/// is the only part of scaniT that uses the internet. It sends nothing about
/// the user or their documents.
class Updater extends ChangeNotifier {
  Updater({
    required this.currentVersion,
    required this._settings,
    required this._downloads,
    Uri? api,
    List<String>? suffixes,
    DateTime Function()? now,
  })  : _api = api ??
            Uri.parse(
                'https://api.github.com/repos/shahriar62b/scaniT/releases/latest'),
        _suffixes = suffixes ?? _deviceSuffixes,
        _now = now ?? DateTime.now {
    try {
      final saved = jsonDecode(_settings.readAsStringSync()) as Map;
      _automatic = saved['automatic'] as bool? ?? true;
      _skipped = saved['skipped'] as String?;
      _lastCheck = DateTime.tryParse(saved['lastCheck'] as String? ?? '');
    } catch (_) {
      // No settings yet, or unreadable ones: use the defaults.
    }
  }

  static const _interval = Duration(hours: 20);
  static const _timeout = Duration(seconds: 20);

  /// Other platforms cannot install a downloaded file.
  static bool get supported => Platform.isAndroid || Platform.isWindows;

  /// The small file for this phone's processor, or the one for all phones.
  static List<String> get _deviceSuffixes => Platform.isAndroid
      ? [
          if (Abi.current() == Abi.androidArm64) '-android-arm64.apk',
          if (Abi.current() == Abi.androidArm) '-android-arm32.apk',
          '-android.apk',
        ]
      : const ['-windows-setup.exe'];

  final String currentVersion;
  final File _settings;
  final Directory _downloads;
  final Uri _api;
  final List<String> _suffixes;
  final DateTime Function() _now;
  bool _automatic = true;
  String? _skipped;
  DateTime? _lastCheck;
  Release? _available;

  bool get automatic => _automatic;

  /// The new version to offer, if there is one.
  Release? get available => _available;

  Future<void> _save() async {
    await _settings.parent.create(recursive: true);
    await _settings.writeAsString(jsonEncode({
      'automatic': _automatic,
      'skipped': _skipped,
      'lastCheck': _lastCheck?.toIso8601String(),
    }));
  }

  Future<void> setAutomatic(bool value) async {
    _automatic = value;
    await _save();
    notifyListeners();
  }

  /// Stops offering this version. A later one is offered again.
  Future<void> skip(Release release) async {
    _skipped = release.version;
    _available = null;
    await _save();
    notifyListeners();
  }

  /// The quiet check at launch: at most once a day, and silent about problems
  /// such as having no connection.
  Future<void> checkInBackground() async {
    try {
      if (await _downloads.exists()) await _downloads.delete(recursive: true);
    } on FileSystemException {
      // An old installer can wait until next time.
    }
    final last = _lastCheck;
    if (!_automatic ||
        (last != null && _now().difference(last).abs() < _interval)) {
      return;
    }
    try {
      final release = await _latest();
      if (release == null || release.version == _skipped) return;
      _available = release;
      notifyListeners();
    } catch (error) {
      debugPrint('Update check failed: $error');
    }
  }

  /// A check the user asked for. Also finds a version they skipped.
  Future<Release?> check() async {
    _available = await _latest();
    notifyListeners();
    return _available;
  }

  Future<Release?> _latest() => _withClient((client) async {
        final request = await client.getUrl(_api);
        request.headers
          ..set(HttpHeaders.acceptHeader, 'application/vnd.github+json')
          ..set(HttpHeaders.userAgentHeader, 'scaniT');
        final response = await request.close().timeout(_timeout);
        if (response.statusCode != 404 && response.statusCode != 200) {
          throw UpdateException(
              'GitHub answered with code ${response.statusCode}');
        }
        final body =
            await response.transform(utf8.decoder).join().timeout(_timeout);
        _lastCheck = _now();
        await _save();
        if (response.statusCode == 404) return null; // nothing published yet
        final release =
            Release.parse(jsonDecode(body) as Map<String, dynamic>, _suffixes);
        return release != null && isNewer(release.version, currentVersion)
            ? release
            : null;
      });

  /// Downloads the installer and checks it against GitHub's fingerprint.
  Future<File> download(
          Release release, void Function(double fraction) onProgress) =>
      _withClient((client) async {
        final response = await (await client.getUrl(release.url))
            .close()
            .timeout(_timeout);
        if (response.statusCode != 200) {
          throw UpdateException(
              'The download failed with code ${response.statusCode}');
        }
        await _downloads.create(recursive: true);
        final file = File(p.join(_downloads.path, release.fileName));
        final sink = file.openWrite();
        final hash = _DigestSink();
        final hasher = sha256.startChunkedConversion(hash);
        var received = 0;
        try {
          await for (final chunk in response.timeout(_timeout)) {
            received += chunk.length;
            if (received > release.size) break;
            hasher.add(chunk);
            sink.add(chunk);
            onProgress(received / release.size);
          }
        } finally {
          await sink.close();
        }
        hasher.close();
        if (received != release.size || '${hash.value}' != release.sha256) {
          await file.delete();
          throw const UpdateException(
              'The download was damaged. Please try again.');
        }
        return file;
      });

  Future<T> _withClient<T>(Future<T> Function(HttpClient) use) async {
    final client = HttpClient()..connectionTimeout = _timeout;
    try {
      return await use(client);
    } on SocketException {
      throw const UpdateException('No connection to GitHub');
    } on TimeoutException {
      throw const UpdateException('GitHub took too long to answer');
    } finally {
      client.close(force: true);
    }
  }

  /// Opens the system's installer, which asks the user to confirm on Android.
  /// On Windows scaniT closes, and the installer starts it again.
  Future<void> install(File file) async {
    if (Platform.isAndroid) {
      await const MethodChannel('localscan/updates')
          .invokeMethod<void>('install', file.path);
    } else {
      await Process.start(file.path, ['/SILENT', '/SP-'],
          mode: ProcessStartMode.detached);
      exit(0);
    }
  }
}

class _DigestSink implements Sink<Digest> {
  late Digest value;
  @override
  void add(Digest data) => value = data;
  @override
  void close() {}
}
