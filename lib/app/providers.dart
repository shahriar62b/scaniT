import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../data/database.dart';
import '../data/document_repository.dart';
import '../services/app_lock.dart';
import '../services/storage_manager.dart';
import '../services/updater.dart';

/// Overridden in `main` once the storage folder is known.
final repositoryProvider = Provider<DocumentRepository>(
    (ref) => throw UnimplementedError('Override repositoryProvider'));

/// Also overridden in `main`.
final appLockProvider = Provider<AppLock>(
    (ref) => throw UnimplementedError('Override appLockProvider'));

final updaterProvider = Provider<Updater>(
    (ref) => throw UnimplementedError('Override updaterProvider'));

final storageManagerProvider = Provider<StorageManager>(
    (ref) => throw UnimplementedError('Override storageManagerProvider'));

final libraryProvider = StreamProvider<List<DocumentSummary>>(
    (ref) => ref.watch(repositoryProvider).db.watchLibrary());

final documentProvider = StreamProvider.autoDispose
    .family<ScanDocument?, String>(
        (ref, id) => ref.watch(repositoryProvider).db.watchDocument(id));

final pagesProvider = StreamProvider.autoDispose.family<List<ScanPage>, String>(
    (ref, id) => ref.watch(repositoryProvider).db.watchPages(id));
