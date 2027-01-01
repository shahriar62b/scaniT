import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/rendering.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:localscan/app/app.dart';
import 'package:localscan/app/providers.dart';
import 'package:localscan/data/database.dart';
import 'package:localscan/data/document_repository.dart';
import 'package:localscan/data/models.dart';
import 'package:localscan/features/editor/corner_editor.dart';
import 'package:localscan/services/app_lock.dart';
import 'package:localscan/services/export_service.dart';
import 'package:localscan/services/storage_manager.dart';
import 'package:localscan/services/storage_service.dart';
import 'package:localscan/services/updater.dart';
import 'package:material_ui/material_ui.dart';
import 'package:opencv_dart/opencv.dart' as cv;
import 'package:path/path.dart' as p;
import 'package:printing/printing.dart';

import '../test/sample_images.dart';

/// Set with --dart-define=SCREENSHOTS=folder to save pictures of each step.
const _screenshots = String.fromEnvironment('SCREENSHOTS');

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();
  final boundary = GlobalKey();

  testWidgets('scan, edit, reorder, export and delete', (tester) async {
    // Never touches the user's real library.
    final temp = await Directory.systemTemp.createTemp('localscan_e2e');
    final storage = StorageService(temp);
    final space = StorageManager(
        root: temp, settings: File(p.join(temp.path, 'settings.json')));
    final repo = DocumentRepository(
        db: AppDatabase.open(storage.databaseFile),
        storage: storage,
        space: space);

    Future<void> shot(String name) async {
      if (_screenshots.isEmpty) return;
      final render = boundary.currentContext!.findRenderObject()!
          as RenderRepaintBoundary;
      final image = await render.toImage();
      final data = await image.toByteData(format: ui.ImageByteFormat.png);
      await File(p.join(_screenshots, '$name.png'))
          .writeAsBytes(data!.buffer.asUint8List());
    }

    /// Real isolates and files are at work, so wait for the result to show.
    Future<void> waitFor(Finder finder, {bool gone = false}) async {
      for (var i = 0; i < 300; i++) {
        await tester.pump(const Duration(milliseconds: 100));
        if (finder.evaluate().isEmpty == gone) {
          await tester.pump(const Duration(milliseconds: 500));
          return;
        }
      }
      final shown = [
        for (final text in tester.widgetList<Text>(find.byType(Text))) text.data,
      ];
      fail('Timed out waiting for $finder${gone ? ' to go away' : ''}. '
          'On screen: $shown');
    }

    await tester.pumpWidget(ProviderScope(
      overrides: [
        repositoryProvider.overrideWithValue(repo),
        appLockProvider
            .overrideWithValue(AppLock(File(p.join(temp.path, 'app_lock')))),
        updaterProvider.overrideWithValue(Updater(
            currentVersion: '0',
            settings: File(p.join(temp.path, 'updates.json')),
            downloads: Directory(p.join(temp.path, 'updates')))),
        storageManagerProvider.overrideWithValue(space),
      ],
      child: RepaintBoundary(key: boundary, child: const ScanitApp()),
    ));
    final startup = Stopwatch()..start();
    await waitFor(find.text('No documents yet'));
    debugPrint('Library opened in ${startup.elapsedMilliseconds} ms');
    await shot('1_empty');

    final photos = [
      for (final (i, surface) in [60.0, 215.0].indexed)
        (await File(p.join(temp.path, 'photo$i.jpg'))
                .writeAsBytes(photoOfPage(surface: surface)))
            .path,
    ];
    final id = (await repo.createDocument(photos)).id!;
    await repo.rename(id, 'Test lease');
    await waitFor(find.text('Test lease'));
    await shot('2_library');

    await tester.tap(find.text('Test lease'));
    await waitFor(find.text('Share or save'));
    await shot('3_document');

    // Edit the first page: black and white, turned, then look at the crop.
    final before = await repo.db.getPages(id);
    await tester.tap(find
        .ancestor(of: find.text('1'), matching: find.byType(InkWell))
        .first);
    await waitFor(find.text('Black & white'));
    await tester.tap(find.text('Black & white'));
    await tester.tap(find.byTooltip('Rotate right'));
    await tester.pump(const Duration(seconds: 2));
    await shot('4_editor');
    await tester.tap(find.text('Crop'));
    await waitFor(find.byType(CornerEditor));
    await shot('5_crop');
    await tester.tap(find.text('Save'));
    await waitFor(find.text('Edit page'), gone: true);
    final edited = (await repo.db.getPages(id)).first;
    expect(edited.filter, ScanFilter.blackWhite.name);
    expect(edited.rotation, 1);
    expect(edited.corners, before.first.corners);

    // Move page 1 after page 2 with the menu.
    await tester.tap(find.byTooltip('Page options').first);
    await waitFor(find.text('Move later'));
    await tester.tap(find.text('Move later'));
    await waitFor(find.text('Move later'), gone: true);
    expect([for (final page in await repo.db.getPages(id)) page.id],
        [before[1].id, before[0].id]);

    await tester.tap(find.text('Share or save'));
    await waitFor(find.text('Page size'));
    await shot('6_export');

    // The system dialogs cannot be driven from here, so check the PDF itself.
    final doc = (await repo.db.watchDocument(id).first)!;
    for (final quality in PdfQuality.values) {
      final pdf = await repo.exportPdf(doc, ExportOptions(quality: quality));
      final pages =
          await Printing.raster(await pdf.readAsBytes(), dpi: 50).toList();
      expect(pages, hasLength(2));
      expect(pages[0].height, greaterThan(pages[0].width));
      expect(pages[1].width, greaterThan(pages[1].height));
      for (final (i, page) in pages.indexed) {
        // Paper in the middle must be light: catches a broken colour space.
        final offset =
            (page.height ~/ 2 * page.width + page.width * 9 ~/ 10) * 4;
        expect(page.pixels[offset], greaterThan(200));
        if (_screenshots.isNotEmpty) {
          await File(p.join(_screenshots, 'pdf_${quality.name}_$i.png'))
              .writeAsBytes(await page.toPng());
        }
      }
    }

    await tester.tapAt(const Offset(20, 20));
    await waitFor(find.text('Page size'), gone: true);
    await tester.pageBack();
    await waitFor(find.byTooltip('Settings'));

    // Cleaning removes the exported PDF and nothing else.
    final exports = Directory(p.join(temp.path, 'documents', id, 'exports'));
    expect(exports.listSync(), isNotEmpty);
    await tester.tap(find.byTooltip('Settings'));
    await waitFor(find.text('Free up space'));
    await tester.pump(const Duration(seconds: 1));
    await shot('8_settings');
    await tester.tap(find.text('Free up space'));
    await waitFor(find.textContaining('Your scans are untouched'));
    expect(exports.listSync(), isEmpty);
    for (final page in await repo.db.getPages(id)) {
      expect(await repo.originalOf(page).exists(), isTrue);
      expect(await repo.processedOf(page).exists(), isTrue);
    }
    await tester.pageBack();
    await waitFor(find.byTooltip('Document options'));
    await tester.tap(find.byTooltip('Document options'));
    await waitFor(find.text('Delete'));
    await tester.tap(find.text('Delete'));
    await waitFor(find.text('Delete document?'));
    await tester.tap(find.widgetWithText(FilledButton, 'Delete'));
    await waitFor(find.text('No documents yet'));
    // The files go just after the library entry. They must really be gone.
    final folder = Directory(p.join(temp.path, 'documents', id));
    for (var i = 0; i < 50 && await folder.exists(); i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }
    expect(await folder.exists(), isFalse);

    // An ID card: both sides on one sheet.
    final sides = [
      for (final (i, colour)
          in [cv.Scalar(170, 120, 60), cv.Scalar(90, 150, 70)].indexed)
        (await File(p.join(temp.path, 'side$i.jpg'))
                .writeAsBytes(cardImage(colour)))
            .path,
    ];
    final cardId =
        (await repo.createDocument(sides, layout: DocumentLayout.idCard)).id!;
    await repo.rename(cardId, 'My NID');
    await waitFor(find.text('My NID'));
    expect(find.textContaining('ID card ·'), findsOneWidget);
    await tester.tap(find.text('My NID'));
    await waitFor(find.text('Front'));
    expect(find.text('Back'), findsOneWidget);
    await tester.tap(find.text('Share or save'));
    await waitFor(find.text('Card size'));
    await tester.tap(find.text('JPG images'));
    await tester.pump(const Duration(seconds: 1));
    expect(find.text('Print'), findsNothing);
    await shot('7_card_export');
    final card = (await repo.db.watchDocument(cardId).first)!;
    final cardPdf = await repo.exportPdf(card);
    final sheets =
        await Printing.raster(await cardPdf.readAsBytes(), dpi: 50).toList();
    expect(sheets, hasLength(1));
    if (_screenshots.isNotEmpty) {
      await File(p.join(_screenshots, 'card_pdf.png'))
          .writeAsBytes(await sheets.single.toPng());
    }

    // Closing waits for listeners, and covered screens pause theirs.
    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(seconds: 1));
    await repo.db.close().timeout(const Duration(seconds: 20));
    await temp.delete(recursive: true);
  });
}
