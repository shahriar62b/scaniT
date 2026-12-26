import 'dart:convert';
import 'dart:io';

import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:localscan/data/database.dart';
import 'package:localscan/data/document_repository.dart';
import 'package:localscan/data/models.dart';
import 'package:localscan/services/export_service.dart';
import 'package:localscan/services/image_processor.dart';
import 'package:localscan/services/storage_service.dart';
import 'package:opencv_dart/opencv.dart' as cv;
import 'package:path/path.dart' as p;

import 'sample_images.dart';

void main() {
  late Directory temp;
  late AppDatabase db;
  late DocumentRepository repo;

  setUp(() async {
    temp = await Directory.systemTemp.createTemp('localscan_test');
    db = AppDatabase(NativeDatabase.memory());
    repo = DocumentRepository(
        db: db, storage: StorageService(Directory(p.join(temp.path, 'app'))));
  });
  tearDown(() async {
    await db.close();
    await temp.delete(recursive: true);
  });

  Future<String> imageFile(String name, {int width = 300, int height = 400}) async {
    final file = File(p.join(temp.path, name));
    await file.writeAsBytes(encode(solid(width, height, cv.Scalar.all(200))));
    return file.path;
  }

  Future<String> textFile(String name) async =>
      (await File(p.join(temp.path, name)).writeAsString('hello')).path;

  Future<(String, List<ScanPage>)> create(int pages) async {
    final result = await repo.createDocument(
        [for (var i = 0; i < pages; i++) await imageFile('$i.jpg')]);
    return (result.id!, await db.getPages(result.id!));
  }

  List<File> files() => Directory(p.join(temp.path, 'app'))
      .listSync(recursive: true)
      .whereType<File>()
      .toList();

  test('imports images, reports bad files, and keeps the original', () async {
    final good = await imageFile('ছবি.jpg');
    final result = await repo.createDocument(
        [good, await textFile('bad.jpg'), p.join(temp.path, 'missing.png')]);
    expect(result.failed, ['bad.jpg', 'missing.png']);
    final page = (await db.getPages(result.id!)).single;
    expect(await repo.originalOf(page).readAsBytes(),
        await File(good).readAsBytes());
    expect(await repo.processedOf(page).exists(), isTrue);
  });

  test('leaves nothing behind when no file could be read', () async {
    final result = await repo.createDocument([await textFile('bad.png')]);
    expect(result.id, isNull);
    expect(await db.watchLibrary().first, isEmpty);
  });

  test('reorders and deletes pages', () async {
    final (id, pages) = await create(3);
    final [a, b, c] = [for (final page in pages) page.id];
    Future<List<String>> order() async =>
        [for (final page in await db.getPages(id)) page.id];

    await repo.movePage(id, a, 2);
    expect(await order(), [b, c, a]);
    await repo.movePage(id, a, 0);
    expect(await order(), [a, b, c]);
    await repo.deletePage(b);
    expect(await order(), [a, c]);
    await repo.addPages(id, [await imageFile('new.jpg')]);
    expect((await order()).take(2), [a, c]);
    expect(files(), hasLength(6));
  });

  test('editing rebuilds from the original and removes the old result',
      () async {
    final (id, [page]) = await create(1);
    await repo.updatePage(page.id, rotation: 1, filter: ScanFilter.blackWhite);
    final edited = (await db.getPages(id)).single;
    expect((edited.rotation, edited.filter), (1, 'blackWhite'));
    expect(edited.originalFile, page.originalFile);
    expect(await repo.processedOf(page).exists(), isFalse);
    final image =
        cv.imdecode(await repo.processedOf(edited).readAsBytes(), cv.IMREAD_COLOR);
    expect((image.cols, image.rows), (400, 300));

    // Four turns lead back to the start.
    await repo.updatePage(page.id, rotation: 4);
    expect((await db.getPages(id)).single.rotation, 0);
  });

  test('replacing keeps the position; a bad file changes nothing', () async {
    final (id, pages) = await create(2);
    await expectLater(repo.replacePage(pages[0].id, await textFile('bad.jpg')),
        throwsA(isA<ImageDecodeException>()));
    expect(await db.getPages(id), pages);

    await repo.replacePage(pages[0].id, await imageFile('new.jpg', width: 500));
    final after = await db.getPages(id);
    expect([for (final page in after) page.id], [pages[0].id, pages[1].id]);
    expect(after[0].originalFile, isNot(pages[0].originalFile));
    expect(files(), hasLength(4));
  });

  test('library shows names, counts and covers; delete removes files',
      () async {
    final (id, pages) = await create(2);
    await repo.rename(id, '  Tax 2026 ');
    await repo.rename(id, '   ');
    final entry = (await db.watchLibrary().first).single;
    expect(entry.document.name, 'Tax 2026');
    expect(entry.pageCount, 2);
    expect(entry.coverFile, pages.first.processedFile);

    await repo.deleteDocument(id);
    expect(await db.watchLibrary().first, isEmpty);
    expect(await db.getPages(id), isEmpty);
    expect(files(), isEmpty);
  });

  test('exports a PDF with the right paper, replacing earlier exports',
      () async {
    final id = (await repo.createDocument([
      await imageFile('tall.jpg'),
      await imageFile('wide.jpg', width: 400, height: 300),
    ]))
        .id!;
    Future<(File, String)> export(PdfPageSize size, PdfQuality quality) async {
      final doc = (await db.watchDocument(id).first)!;
      final file = await repo.exportPdf(
          doc, ExportOptions(pageSize: size, quality: quality));
      return (file, latin1.decode(await file.readAsBytes()));
    }

    List<(int, int)> boxes(String pdf) => [
          for (final m in RegExp(r'/MediaBox\s*\[\s*0 0 ([\d.]+) ([\d.]+)')
              .allMatches(pdf))
            (double.parse(m[1]!).round(), double.parse(m[2]!).round()),
        ];

    final (first, a4) = await export(PdfPageSize.a4, PdfQuality.high);
    expect(a4, startsWith('%PDF'));
    expect(boxes(a4), [(595, 842), (842, 595)]);

    await repo.rename(id, 'Renamed');
    final (second, letter) =
        await export(PdfPageSize.letter, PdfQuality.small);
    expect(boxes(letter), [(612, 792), (792, 612)]);
    expect(p.basename(second.path), 'Renamed.pdf');
    expect(await first.exists(), isFalse);

    final (_, fit) = await export(PdfPageSize.fit, PdfQuality.medium);
    expect(boxes(fit), [(631, 842), (842, 631)]);
  });

  test('exports numbered JPGs, one per page', () async {
    final (id, pages) = await create(2);
    await repo.rename(id, 'Notes');
    final doc = (await db.watchDocument(id).first)!;
    final files = await repo.exportJpgs(doc);
    expect([for (final f in files) p.basename(f.path)],
        ['Notes 1.jpg', 'Notes 2.jpg']);
    expect(await files.first.readAsBytes(),
        await repo.processedOf(pages.first).readAsBytes());
  });

  group('ID card', () {
    Future<ScanDocument> createCard() async {
      Future<String> card(String name, cv.Scalar colour) async =>
          (await File(p.join(temp.path, name)).writeAsBytes(cardImage(colour)))
              .path;
      final result = await repo.createDocument([
        await card('front.jpg', cv.Scalar(200, 60, 40)),
        await card('back.jpg', cv.Scalar(40, 60, 200)),
      ], layout: DocumentLayout.idCard);
      return (await db.watchDocument(result.id!).first)!;
    }

    test('starts without a filter, to keep the colours', () async {
      final doc = await createCard();
      expect(doc.name, startsWith('ID card '));
      expect({for (final page in await db.getPages(doc.id)) page.filter},
          {'original'});
    });

    test('front and back share one PDF page', () async {
      final doc = await createCard();
      final pdf = latin1.decode(await (await repo.exportPdf(doc)).readAsBytes());
      expect('/MediaBox'.allMatches(pdf), hasLength(1));
      await repo.setLayout(doc.id, DocumentLayout.pages);
      final split = (await db.watchDocument(doc.id).first)!;
      final two = latin1.decode(await (await repo.exportPdf(split)).readAsBytes());
      expect('/MediaBox'.allMatches(two), hasLength(2));
    });

    test('front and back share one A4 JPG, front on top', () async {
      final doc = await createCard();
      final file = (await repo.exportJpgs(doc)).single;
      final sheet = cv.imdecode(await file.readAsBytes(), cv.IMREAD_COLOR);
      expect((sheet.cols, sheet.rows), (2480, 3508));
      cv.Scalar colourAt(int y) =>
          cv.mean(sheet.region(cv.Rect(1240 - 20, y, 40, 40)));
      final front = colourAt(1300), back = colourAt(2150);
      expect(front.val1, greaterThan(front.val3 + 100)); // blue
      expect(back.val3, greaterThan(back.val1 + 100)); // red
      expect(colourAt(100).val1, greaterThan(250));
      expect(colourAt(1734).val1, greaterThan(250)); // the gap
    });
  });

  test('a library from version 1 opens with its documents', () async {
    final old = AppDatabase(NativeDatabase.memory(setup: (raw) {
      raw.execute('CREATE TABLE documents (id TEXT NOT NULL, name TEXT NOT NULL, '
          'created_at INTEGER NOT NULL, updated_at INTEGER NOT NULL, '
          'PRIMARY KEY (id))');
      raw.execute('CREATE TABLE pages (id TEXT NOT NULL, document_id TEXT NOT '
          'NULL REFERENCES documents (id) ON DELETE CASCADE, position INTEGER '
          'NOT NULL, original_file TEXT NOT NULL, processed_file TEXT NOT NULL, '
          'corners TEXT NOT NULL, filter TEXT NOT NULL, rotation INTEGER NOT '
          'NULL DEFAULT 0, PRIMARY KEY (id))');
      raw.execute("INSERT INTO documents VALUES ('d', 'Old scan', 1, 2)");
      raw.execute("INSERT INTO pages VALUES "
          "('p', 'd', 0, 'o.jpg', 'p.jpg', '0,0,1,0,1,1,0,1', 'enhanced', 0)");
      raw.execute('PRAGMA user_version = 1');
    }));
    addTearDown(old.close);
    final entry = (await old.watchLibrary().first).single;
    expect(entry.document.name, 'Old scan');
    expect(entry.document.layout, 'pages');
    expect(entry.coverFile, 'p.jpg');
  });
}
