import 'dart:io';
import 'dart:isolate';
import 'dart:typed_data';

import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;

import '../data/models.dart';
import 'card_layout.dart';
import 'image_processor.dart';

class ExportOptions {
  const ExportOptions(
      {this.pageSize = PdfPageSize.a4,
      this.quality = PdfQuality.high,
      this.cardSize = CardSize.actual});
  final PdfPageSize pageSize;
  final PdfQuality quality;
  final CardSize cardSize;
}

/// Turns finished pages into PDF or JPEG files, in a background isolate.
class ExportService {
  const ExportService();

  Future<Uint8List> pdf(String title, List<String> imagePaths,
          DocumentLayout layout, ExportOptions options) =>
      Isolate.run(() async {
        final images = [
          for (final path in imagePaths)
            pw.MemoryImage(recompressSync(
                await File(path).readAsBytes(), options.quality)),
        ];
        final doc = pw.Document(title: title, creator: 'LocalScan');
        switch (layout) {
          case DocumentLayout.pages:
            for (final image in images) {
              doc.addPage(pw.Page(
                pageFormat: pageFormatFor(
                    options.pageSize, image.width!, image.height!),
                margin: pw.EdgeInsets.zero,
                build: (_) => pw.Center(child: pw.Image(image)),
              ));
            }
          case DocumentLayout.idCard:
            final sheet = _cardSheet(options.pageSize);
            for (final cards in cardSheets(images)) {
              final rects = layoutCards(
                  [for (final c in cards) (width: c.width!, height: c.height!)],
                  sheetWidth: sheet.width,
                  sheetHeight: sheet.height,
                  unit: PdfPageFormat.mm,
                  scale: options.cardSize.scale);
              doc.addPage(pw.Page(
                pageFormat: sheet,
                margin: pw.EdgeInsets.zero,
                build: (_) => pw.Stack(children: [
                  for (final (i, rect) in rects.indexed)
                    pw.Positioned(
                        left: rect.left,
                        top: rect.top,
                        child: pw.Image(cards[i],
                            width: rect.width, height: rect.height)),
                ]),
              ));
            }
        }
        return doc.save();
      });

  /// One JPEG per page, or per sheet for ID cards.
  Future<List<Uint8List>> jpgs(List<String> imagePaths, DocumentLayout layout,
          ExportOptions options) =>
      Isolate.run(() async {
        Future<Uint8List> read(String path) => File(path).readAsBytes();
        switch (layout) {
          case DocumentLayout.pages:
            return [
              for (final path in imagePaths)
                recompressSync(await read(path), options.quality),
            ];
          case DocumentLayout.idCard:
            final sheet = _cardSheet(options.pageSize);
            return [
              for (final paths in cardSheets(imagePaths))
                composeCardsSync([for (final path in paths) await read(path)],
                    sheetWidth: sheet.width / PdfPageFormat.mm,
                    sheetHeight: sheet.height / PdfPageFormat.mm,
                    size: options.cardSize,
                    quality: options.quality),
            ];
        }
      });
}

/// Cards need real paper, so "fit to image" means A4 for them.
PdfPageFormat _cardSheet(PdfPageSize size) {
  final format =
      size == PdfPageSize.letter ? PdfPageFormat.letter : PdfPageFormat.a4;
  return PdfPageFormat(format.width, format.height);
}

/// The paper for an image of this shape: landscape for wide images. "Fit"
/// keeps the image's shape, with the long side as long as A4's.
PdfPageFormat pageFormatFor(PdfPageSize size, int width, int height) {
  final landscape = width > height;
  PdfPageFormat turn(PdfPageFormat f) =>
      landscape ? PdfPageFormat(f.height, f.width) : PdfPageFormat(f.width, f.height);
  switch (size) {
    case PdfPageSize.a4:
      return turn(PdfPageFormat.a4);
    case PdfPageSize.letter:
      return turn(PdfPageFormat.letter);
    case PdfPageSize.fit:
      final scale =
          PdfPageFormat.a4.height / (landscape ? width : height);
      return PdfPageFormat(width * scale, height * scale);
  }
}
