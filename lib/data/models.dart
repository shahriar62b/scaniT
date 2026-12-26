import 'dart:math';

/// Clean-up filters a page can use. Stored in the database by [name], so do
/// not rename the values.
enum ScanFilter {
  original('Original'),
  enhanced('Enhanced'),
  grayscale('Grayscale'),
  blackWhite('Black & white');

  const ScanFilter(this.label);
  final String label;

  static ScanFilter parse(String name) =>
      values.asNameMap()[name] ?? ScanFilter.original;
}

/// The four page corners in top-left, top-right, bottom-right, bottom-left
/// order. Coordinates are fractions (0..1) of the upright original photo.
class Corners {
  Corners(List<Point<double>> points) : points = List.unmodifiable(points) {
    if (points.length != 4) throw ArgumentError('Expected 4 corners');
  }

  static final full = Corners(const [
    Point(0, 0),
    Point(1, 0),
    Point(1, 1),
    Point(0, 1),
  ]);

  /// Puts four points into the expected order: clockwise from the top left.
  factory Corners.ordered(List<Point<double>> input) {
    final cx = input.map((p) => p.x).reduce((a, b) => a + b) / input.length;
    final cy = input.map((p) => p.y).reduce((a, b) => a + b) / input.length;
    // The y axis points down, so an increasing angle goes clockwise.
    final sorted = [...input]
      ..sort((a, b) =>
          atan2(a.y - cy, a.x - cx).compareTo(atan2(b.y - cy, b.x - cx)));
    var start = 0;
    for (var i = 1; i < sorted.length; i++) {
      if (sorted[i].x + sorted[i].y < sorted[start].x + sorted[start].y) {
        start = i;
      }
    }
    return Corners([for (var i = 0; i < 4; i++) sorted[(start + i) % 4]]);
  }

  factory Corners.decode(String text) {
    final n = text.split(',').map(double.parse).toList();
    return Corners([for (var i = 0; i < 8; i += 2) Point(n[i], n[i + 1])]);
  }

  final List<Point<double>> points;

  String encode() => points.map((p) => '${p.x},${p.y}').join(',');

  Corners withPoint(int index, Point<double> value) => Corners([
        for (var i = 0; i < 4; i++) i == index ? value : points[i],
      ]);

  /// Whether the corners form a usable shape: convex, clockwise, and with no
  /// corner almost on the line between its neighbours.
  bool get isValid {
    for (var i = 0; i < 4; i++) {
      final a = points[i], b = points[(i + 1) % 4], c = points[(i + 2) % 4];
      final cross = (b.x - a.x) * (c.y - b.y) - (b.y - a.y) * (c.x - b.x);
      if (cross < 0.002) return false;
    }
    return true;
  }

  @override
  bool operator ==(Object other) =>
      other is Corners && other.encode() == encode();

  @override
  int get hashCode => encode().hashCode;
}

enum PdfPageSize {
  a4('A4'),
  letter('Letter'),
  fit('Fit to image');

  const PdfPageSize(this.label);
  final String label;
}

enum PdfQuality {
  high('High', maxSide: null, jpegQuality: 92),
  medium('Medium', maxSide: 2200, jpegQuality: 80),
  small('Small file', maxSide: 1500, jpegQuality: 60);

  const PdfQuality(this.label,
      {required this.maxSide, required this.jpegQuality});
  final String label;
  final int? maxSide;
  final int jpegQuality;
}

/// How the pages of a document are put on paper. Stored in the database by
/// [name], so do not rename the values.
enum DocumentLayout {
  /// Every page on its own sheet.
  pages,

  /// Front and back of a card together on one sheet.
  idCard;

  static DocumentLayout parse(String name) =>
      values.asNameMap()[name] ?? DocumentLayout.pages;
}

/// Printed size of ID cards.
enum CardSize {
  actual('Actual size', 1),
  enlarged('Enlarged', 1.6);

  const CardSize(this.label, this.scale);
  final String label;
  final double scale;
}

enum ExportFormat {
  pdf('PDF'),
  jpg('JPG images');

  const ExportFormat(this.label);
  final String label;
}
