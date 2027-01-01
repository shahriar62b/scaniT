import 'dart:io';

import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:localscan/data/database.dart';
import 'package:localscan/data/document_repository.dart';
import 'package:localscan/services/storage_manager.dart';
import 'package:localscan/services/storage_service.dart';
import 'package:opencv_dart/opencv.dart' as cv;
import 'package:path/path.dart' as p;

import 'sample_images.dart';

void main() {
  late Directory temp, root, cache;
  late DateTime now;

  setUp(() async {
    temp = await Directory.systemTemp.createTemp('storage_test');
    root = Directory(p.join(temp.path, 'app'));
    cache = await Directory(p.join(temp.path, 'cache')).create();
    now = DateTime.now();
  });
  tearDown(() => temp.delete(recursive: true));

  StorageManager create({bool withCache = true}) => StorageManager(
      root: root,
      settings: File(p.join(root.path, 'settings.json')),
      cache: withCache ? cache : null,
      now: () => now);

  Future<File> file(Directory folder, String name, {int ageHours = 0}) async {
    final file = File(p.join(folder.path, name));
    await file.create(recursive: true);
    await file.writeAsBytes(List.filled(1000, 1));
    await file.setLastModified(now.subtract(Duration(hours: ageHours)));
    return file;
  }

  test('automatic cleaning removes old temporary files, never scans', () async {
    final original =
        await file(root, 'documents/a/originals/1.jpg', ageHours: 999);
    final page = await file(root, 'documents/a/processed/1.jpg', ageHours: 999);
    final database = await file(root, 'localscan.sqlite', ageHours: 999);
    final oldExport = await file(root, 'documents/a/exports/a.pdf', ageHours: 30);
    final newExport = await file(root, 'documents/b/exports/b.pdf', ageHours: 2);
    final oldPhoto = await file(cache, 'CAP1.jpg', ageHours: 30);
    final shared = await file(cache, 'share_plus/b.pdf', ageHours: 2);

    final manager = create();
    expect(await manager.measure(), (scans: 2000, temporary: 4000));
    await manager.cleanInBackground();
    expect([for (final f in [oldExport, oldPhoto]) f.existsSync()],
        everyElement(isFalse));
    expect([
      for (final f in [original, page, database, newExport, shared])
        f.existsSync()
    ], everyElement(isTrue));

    await manager.cleanNow();
    expect(await manager.measure(), (scans: 2000, temporary: 0));
    expect(database.existsSync(), isTrue);
  });

  test('cleans at most twice a day, and not when turned off', () async {
    final manager = create();
    await manager.cleanInBackground();
    final later = await file(cache, 'later.jpg', ageHours: 30);
    await manager.cleanInBackground();
    expect(later.existsSync(), isTrue);
    now = now.add(const Duration(hours: 13));
    await manager.cleanInBackground();
    expect(later.existsSync(), isFalse);

    await manager.setAutomatic(false);
    final kept = await file(cache, 'kept.jpg', ageHours: 30);
    final restarted = create();
    expect(restarted.automatic, isFalse);
    await restarted.cleanInBackground();
    expect(kept.existsSync(), isTrue);
    await restarted.setAutomatic(true);
    expect(kept.existsSync(), isFalse, reason: 'cleans when turned on');
  });

  test('without a cache of its own, only exports are temporary', () async {
    final other = await file(cache, 'another program.tmp', ageHours: 999);
    final manager = create(withCache: false);
    await manager.cleanNow();
    await manager.discard([other.path]);
    expect(other.existsSync(), isTrue);
  });

  group('importing', () {
    late AppDatabase db;
    setUp(() => db = AppDatabase(NativeDatabase.memory()));
    tearDown(() => db.close());

    test('removes camera photos afterwards, but not the user\'s own', () async {
      final repo = DocumentRepository(
          db: db, storage: StorageService(root), space: create());
      final bytes = encode(solid(300, 400, cv.Scalar.all(200)));
      final camera = await File(p.join(cache.path, 'CAP.jpg')).writeAsBytes(bytes);
      final own = await File(p.join(temp.path, 'own.jpg')).writeAsBytes(bytes);
      final id = (await repo.createDocument([camera.path, own.path])).id!;
      expect(camera.existsSync(), isFalse);
      expect(own.existsSync(), isTrue);
      final pages = await db.getPages(id);
      expect(pages, hasLength(2));

      final retake = await File(p.join(cache.path, 'CAP2.jpg')).writeAsBytes(bytes);
      await repo.replacePage(pages.first.id, retake.path);
      expect(retake.existsSync(), isFalse);
      expect(repo.originalOf(await db.getPage(pages.first.id)).existsSync(), isTrue);
    });

    test('stores smaller photos only when asked', () async {
      final space = create();
      final repo =
          DocumentRepository(db: db, storage: StorageService(root), space: space);
      final photo = await File(p.join(temp.path, 'big.jpg'))
          .writeAsBytes(encode(solid(4000, 3000, cv.Scalar.all(200))));
      Future<cv.Mat> stored() async {
        final id = (await repo.createDocument([photo.path])).id!;
        final page = (await db.getPages(id)).single;
        return cv.imdecode(
            await repo.originalOf(page).readAsBytes(), cv.IMREAD_COLOR);
      }

      expect((await stored()).cols, 4000);
      await space.setCompactOriginals(true);
      final small = await stored();
      expect((small.cols, small.rows), (2600, 1950));
    });
  });

  test('sizes read well', () {
    expect([for (final n in [0, 400, 850000, 12400000, 2340000000]) describeSize(n)],
        ['0 MB', '1 KB', '850 KB', '12.4 MB', '2.34 GB']);
  });
}
