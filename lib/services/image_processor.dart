import 'dart:isolate';
import 'dart:math';
import 'dart:typed_data';

import 'package:opencv_dart/opencv.dart' as cv;

import '../data/models.dart';
import 'card_layout.dart';

class ImageDecodeException implements Exception {
  const ImageDecodeException();
  @override
  String toString() => 'This file is not an image scaniT can read.';
}

/// OpenCV image processing. The public methods run in a background isolate.
class ImageProcessor {
  const ImageProcessor();

  /// Whether a photo is probably too blurry to read.
  Future<bool> isBlurry(Uint8List image) => Isolate.run(
      () => (sharpnessSync(image) ?? 1) < blurryBelow);

  Future<Corners> detectCorners(Uint8List image) =>
      Isolate.run(() => detectCornersSync(image));

  /// A smaller copy of a photo, still good for printing at A4 size.
  Future<Uint8List> compact(Uint8List image) =>
      Isolate.run(() => _encode(_shrink(_decode(image), 2600), 85));

  /// Warps, filters and rotates [image] and returns it as a JPEG. With
  /// [maxSide] the photo is shrunk first, which is much faster for previews.
  Future<Uint8List> process(
    Uint8List image, {
    required Corners corners,
    required ScanFilter filter,
    int rotation = 0,
    int? maxSide,
  }) =>
      Isolate.run(() => processSync(image,
          corners: corners,
          filter: filter,
          rotation: rotation,
          maxSide: maxSide));
}

/// Finds the page in a photo, or returns [Corners.full] if there is none.
Corners detectCornersSync(Uint8List bytes) {
  final small = _shrink(_decode(bytes), 700);
  final gray = cv.cvtColor(small, cv.COLOR_BGR2GRAY);
  final saturation = cv.split(cv.cvtColor(small, cv.COLOR_BGR2HSV))[1];
  final kernel = cv.getStructuringElement(cv.MORPH_RECT, (3, 3));

  // Strong edges first. The weaker passes help with low contrast, such as a
  // white page on a pale table; saturation helps on coloured surfaces.
  for (final (channel, low, high) in [
    (gray, 75.0, 200.0),
    (gray, 30.0, 90.0),
    (saturation, 50.0, 150.0),
    (gray, 12.0, 36.0),
  ]) {
    final blurred = cv.gaussianBlur(channel, (5, 5), 0);
    final edges =
        cv.dilate(cv.canny(blurred, low, high), kernel, iterations: 2);
    final quad = _largestQuad(edges);
    if (quad != null) return quad;
  }
  return Corners.full;
}

Corners? _largestQuad(cv.Mat edges) {
  final (contours, _) =
      cv.findContours(edges, cv.RETR_LIST, cv.CHAIN_APPROX_SIMPLE);
  final imageArea = edges.rows * edges.cols;
  Corners? best;
  var bestArea = imageArea * 0.15;
  for (final contour in contours) {
    if (cv.contourArea(contour) <= bestArea) continue;
    final approx =
        cv.approxPolyDP(contour, 0.02 * cv.arcLength(contour, true), true);
    if (approx.length != 4 || !cv.isContourConvex(approx)) continue;
    // Tracing thickened edges puts the outline just outside the page.
    final inside = _inset(
        [for (final pt in approx) Point(pt.x.toDouble(), pt.y.toDouble())], 3.5);
    final corners = Corners.ordered([
      for (final pt in inside)
        Point((pt.x / (edges.cols - 1)).clamp(0.0, 1.0),
            (pt.y / (edges.rows - 1)).clamp(0.0, 1.0)),
    ]);
    if (!corners.isValid) continue;
    best = corners;
    bestArea = cv.contourArea(contour);
  }
  return best;
}

/// Moves every side of a convex polygon inwards by [distance].
List<Point<double>> _inset(List<Point<double>> points, double distance) {
  Point<double> unit(Point<double> from, Point<double> to) =>
      (to - from) * (1 / from.distanceTo(to));
  final n = points.length;
  return [
    for (var i = 0; i < n; i++)
      () {
        final a = unit(points[i], points[(i + 1) % n]);
        final b = unit(points[i], points[(i + n - 1) % n]);
        final sine = (a.x * b.y - a.y * b.x).abs();
        return points[i] + (a + b) * (distance / max(sine, 0.2));
      }(),
  ];
}

Uint8List processSync(
  Uint8List bytes, {
  required Corners corners,
  required ScanFilter filter,
  int rotation = 0,
  int? maxSide,
}) {
  var image = _decode(bytes);
  if (maxSide != null) image = _shrink(image, maxSide);
  image = _warp(image, corners);
  image = switch (filter) {
    ScanFilter.original => image,
    ScanFilter.enhanced => _enhance(image),
    ScanFilter.grayscale => cv.cvtColor(image, cv.COLOR_BGR2GRAY),
    ScanFilter.blackWhite => _blackWhite(image),
  };
  image = switch (rotation % 4) {
    1 => cv.rotate(image, cv.ROTATE_90_CLOCKWISE),
    2 => cv.rotate(image, cv.ROTATE_180),
    3 => cv.rotate(image, cv.ROTATE_90_COUNTERCLOCKWISE),
    _ => image,
  };
  return _encode(image, 92);
}

/// Shrinks and recompresses a processed page for export. Returns the bytes
/// unchanged at full quality.
Uint8List recompressSync(Uint8List bytes, PdfQuality quality) {
  final maxSide = quality.maxSide;
  if (maxSide == null) return bytes;
  return _encode(
      _shrink(_decode(bytes, flags: cv.IMREAD_ANYCOLOR), maxSide),
      quality.jpegQuality);
}

Uint8List _encode(cv.Mat image, int quality) {
  final (ok, bytes) = cv.imencode('.jpg', image,
      params: cv.VecI32.fromList([cv.IMWRITE_JPEG_QUALITY, quality]));
  if (!ok) throw StateError('Could not encode the page');
  return bytes;
}

/// Decodes to 8-bit colour. OpenCV applies the EXIF rotation of JPEGs.
cv.Mat _decode(Uint8List bytes, {int flags = cv.IMREAD_COLOR}) {
  if (bytes.isEmpty) throw const ImageDecodeException();
  final isPng = bytes.length > 4 && bytes[0] == 0x89 && bytes[1] == 0x50;
  if (isPng) {
    // A plain colour decode drops transparency and usually turns it black.
    final raw = cv.imdecode(bytes, cv.IMREAD_UNCHANGED);
    if (raw.isEmpty) throw const ImageDecodeException();
    if (raw.channels == 4) return _onWhite(raw);
  }
  final image = cv.imdecode(bytes, flags);
  if (image.isEmpty) throw const ImageDecodeException();
  return image;
}

cv.Mat _onWhite(cv.Mat bgra) {
  final eightBit = bgra.type.depth == cv.MatType.CV_16U
      ? bgra.convertTo(cv.MatType.CV_8UC4, alpha: 1 / 257)
      : bgra;
  final alpha =
      cv.cvtColor(cv.split(eightBit)[3], cv.COLOR_GRAY2BGR);
  final colour = cv.multiply(cv.cvtColor(eightBit, cv.COLOR_BGRA2BGR), alpha,
      scale: 1 / 255);
  return cv.add(colour, cv.bitwiseNOT(alpha));
}

cv.Mat _shrink(cv.Mat image, int maxSide) {
  final scale = maxSide / max(image.rows, image.cols);
  if (scale >= 1) return image;
  return cv.resize(
      image,
      (max(1, (image.cols * scale).round()), max(1, (image.rows * scale).round())),
      interpolation: cv.INTER_AREA);
}

cv.Mat _warp(cv.Mat image, Corners corners) {
  if (corners == Corners.full) return image;
  final pts = [
    for (final c in corners.points)
      Point(c.x * (image.cols - 1), c.y * (image.rows - 1)),
  ];
  final width =
      max(pts[0].distanceTo(pts[1]), pts[3].distanceTo(pts[2])).round() + 1;
  final height =
      max(pts[0].distanceTo(pts[3]), pts[1].distanceTo(pts[2])).round() + 1;
  final w = width - 1.0, h = height - 1.0;
  final transform = cv.getPerspectiveTransform2f(
    cv.VecPoint2f.fromList([for (final p in pts) cv.Point2f(p.x, p.y)]),
    cv.VecPoint2f.fromList([
      cv.Point2f(0, 0),
      cv.Point2f(w, 0),
      cv.Point2f(w, h),
      cv.Point2f(0, h),
    ]),
  );
  return cv.warpPerspective(image, transform, (width, height),
      flags: cv.INTER_LINEAR, borderMode: cv.BORDER_REPLICATE);
}

/// Divides [channel] by its own background, which evens out the lighting and
/// removes shadows. The background is found on a small copy by growing the
/// bright areas until text disappears.
///
/// [floor] limits the brightening of dark areas, as a fraction of the
/// brightest background, so solid dark artwork is not washed out.
cv.Mat _flatten(cv.Mat channel, {double floor = 0}) {
  final small = _shrink(channel, 800);
  final kernel = cv.getStructuringElement(cv.MORPH_RECT, (15, 15));
  var background = cv.medianBlur(cv.dilate(small, kernel), 21);
  if (floor > 0) {
    final (_, brightest, _, _) = cv.minMaxLoc(background);
    background = cv.max(
        background,
        cv.Mat.fromScalar(background.rows, background.cols,
            cv.MatType.CV_8UC1, cv.Scalar.all(brightest * floor)));
  }
  final full = cv.resize(background, (channel.cols, channel.rows),
      interpolation: cv.INTER_LINEAR);
  return cv.divide(channel, full, scale: 255);
}

/// Even lighting, sharper print, clean paper and slightly richer colour.
/// These are plain contrast operations: unlike AI upscaling they cannot
/// invent or replace letters.
cv.Mat _enhance(cv.Mat image) {
  final lab = cv.split(cv.cvtColor(image, cv.COLOR_BGR2Lab));
  final flat = _flatten(lab[0], floor: 0.45);

  // Unsharp mask, after a light blur so that camera grain is not sharpened.
  // The radius follows the resolution, so previews look like the final page.
  final radius = (max(flat.rows, flat.cols) / 1300).clamp(0.8, 3.5);
  final base = cv.gaussianBlur(flat, (0, 0), radius * 0.35);
  final soft = cv.gaussianBlur(flat, (0, 0), radius * 1.6);
  const amount = 1.6;
  final sharp = cv.addWeighted(base, 1 + amount, soft, -amount, 0);

  // Stretch the range: ink towards black, paper grain into white.
  const black = 28.0, white = 232.0;
  const gain = 255 / (white - black);
  final lightness =
      sharp.convertTo(cv.MatType.CV_8UC1, alpha: gain, beta: -black * gain);

  const saturation = 1.15;
  cv.Mat boost(cv.Mat m) => cv
      .gaussianBlur(m, (0, 0), radius)
      .convertTo(cv.MatType.CV_8UC1,
          alpha: saturation, beta: 128 * (1 - saturation));
  return cv.cvtColor(
      cv.merge(cv.VecMat.fromList([lightness, boost(lab[1]), boost(lab[2])])),
      cv.COLOR_Lab2BGR);
}

cv.Mat _blackWhite(cv.Mat image) {
  final flat = _flatten(cv.cvtColor(image, cv.COLOR_BGR2GRAY));
  final smooth = cv.gaussianBlur(flat, (3, 3), 0);
  // Otsu picks a poor threshold on nearly blank pages, so keep it in a range
  // that suits a flattened page, where paper is close to 255.
  final (otsu, _) =
      cv.threshold(smooth, 0, 255, cv.THRESH_BINARY | cv.THRESH_OTSU);
  final (_, result) = cv.threshold(
      smooth, otsu.clamp(140.0, 205.0), 255, cv.THRESH_BINARY);
  return result;
}

/// Draws cards on a white sheet at 300 dpi and returns it as a JPEG.
/// [sheetWidth] and [sheetHeight] are in millimetres.
Uint8List composeCardsSync(List<Uint8List> cards,
    {required double sheetWidth,
    required double sheetHeight,
    required CardSize size,
    required PdfQuality quality}) {
  const unit = 300 / 25.4; // pixels in a millimetre
  final images = [for (final card in cards) _decode(card)];
  final sheet = cv.Mat.fromScalar((sheetHeight * unit).round(),
      (sheetWidth * unit).round(), cv.MatType.CV_8UC3, cv.Scalar.all(255));
  final rects = layoutCards(
      [for (final image in images) (width: image.cols, height: image.rows)],
      sheetWidth: sheet.cols.toDouble(),
      sheetHeight: sheet.rows.toDouble(),
      unit: unit,
      scale: size.scale);
  for (final (i, rect) in rects.indexed) {
    final width = rect.width.round(), height = rect.height.round();
    final shrinking = width < images[i].cols;
    cv
        .resize(images[i], (width, height),
            interpolation: shrinking ? cv.INTER_AREA : cv.INTER_CUBIC)
        .copyTo(sheet
            .region(cv.Rect(rect.left.round(), rect.top.round(), width, height)));
  }
  final maxSide = quality.maxSide;
  return _encode(
      maxSide == null ? sheet : _shrink(sheet, maxSide), quality.jpegQuality);
}

/// How crisp the edges in a photo are, from 0 to 1, or null if there is too
/// little on it to tell. Print in focus scores well above [blurryBelow].
///
/// At every strong edge this compares the brightness step between neighbours
/// with the whole step of the edge. A sharp edge makes it at once; a blurred
/// one spreads it out. Both directions count, because a shaky hand often
/// blurs only one.
double? sharpnessSync(Uint8List bytes) {
  // Enough detail to judge print, and much faster than decoding everything.
  var gray = _decode(bytes, flags: cv.IMREAD_REDUCED_GRAYSCALE_2);
  if (max(gray.rows, gray.cols) < 1400) {
    gray = _decode(bytes, flags: cv.IMREAD_GRAYSCALE);
  }
  if (gray.channels != 1) gray = cv.cvtColor(gray, cv.COLOR_BGR2GRAY);
  gray = _shrink(gray, 2000);
  // The page is in the middle; the table around it does not matter.
  final w = gray.cols, h = gray.rows;
  gray = cv.gaussianBlur(
      gray.region(cv.Rect(w ~/ 10, h ~/ 10, w * 8 ~/ 10, h * 8 ~/ 10)),
      (3, 3),
      0);

  double? along(bool horizontal) {
    Uint8List range(int size) {
      final kernel = cv.getStructuringElement(
          cv.MORPH_RECT, horizontal ? (size, 1) : (1, size));
      final result = cv.subtract(
          cv.dilate(gray, kernel, borderType: cv.BORDER_REPLICATE),
          // By default this binding erodes from a black border.
          cv.erode(gray, kernel, borderType: cv.BORDER_REPLICATE));
      // `data` is a view of native memory that is freed with the Mat, so copy
      // it, and use the Mat afterwards to keep it alive until then.
      final copy = Uint8List.fromList(result.data);
      result.dispose();
      return copy;
    }

    final step = range(3), whole = range(15);
    final histogram = List.filled(256, 0);
    var edges = 0;
    for (var i = 0; i < whole.length; i++) {
      if (whole[i] < 50) continue;
      histogram[step[i] * 255 ~/ whole[i]]++;
      edges++;
    }
    if (edges < whole.length / 500) return null;
    // The crispest tenth: most pixels near an edge are not on it.
    var remaining = edges ~/ 10;
    for (var value = 255; value > 0; value--) {
      remaining -= histogram[value];
      if (remaining < 0) return value / 255;
    }
    return 0;
  }

  final x = along(true), y = along(false);
  if (x == null || y == null) return x ?? y;
  return min(x, y);
}

/// Photos scoring below this are worth taking again.
const blurryBelow = 0.42;
