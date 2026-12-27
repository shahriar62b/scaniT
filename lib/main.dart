import 'dart:async';
import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

import 'app/app.dart';
import 'app/providers.dart';
import 'data/database.dart';
import 'data/document_repository.dart';
import 'services/app_lock.dart';
import 'services/storage_service.dart';
import 'services/updater.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  final root = await getApplicationSupportDirectory();
  await root.create(recursive: true);
  final storage = StorageService(root);
  final repository = DocumentRepository(
      db: AppDatabase.open(storage.databaseFile), storage: storage);
  // Registered before the app, so that it hears about "back" first.
  final lock = AppLock(File(p.join(root.path, 'app_lock')));
  WidgetsBinding.instance.addObserver(lock);
  final updater = Updater(
    currentVersion: (await PackageInfo.fromPlatform()).version,
    settings: File(p.join(root.path, 'updates.json')),
    downloads: Directory(
        p.join((await getTemporaryDirectory()).path, 'scanit_updates')),
    // Only set in test builds, to try an update before publishing it.
    api: const bool.hasEnvironment('UPDATE_API')
        ? Uri.parse(const String.fromEnvironment('UPDATE_API'))
        : null,
  );
  if (Updater.supported) unawaited(updater.checkInBackground());
  runApp(ProviderScope(
    overrides: [
      repositoryProvider.overrideWithValue(repository),
      appLockProvider.overrideWithValue(lock),
      updaterProvider.overrideWithValue(updater),
    ],
    child: const ScanitApp(),
  ));
}
