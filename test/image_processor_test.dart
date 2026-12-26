import 'dart:math';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:localscan/data/models.dart';
import 'package:localscan/services/image_processor.dart';
import 'package:opencv_dart/opencv.dart' as cv;

import 'sample_images.dart';

extension on Point<int> {
  Point<double> toDouble() => Point(x.toDouble(), y.toDouble());
}

void expectPageFound(Uint8List photo) {
  final corners = detectCornersSync(photo);
  for (final (i, p) in corners.points.indexed) {
    final distance = Point(p.x * 1200, p.y * 1600).distanceTo(pageCorners[i].toDouble());
    expect(distance, lessThan(15), reason: 'corner $i of ${corners.points}');
  }
}

cv.Mat decode(Uint8List bytes) => cv.imdecode(bytes, cv.IMREAD_COLOR);
double grey(cv.Mat image, int x, int y) =>
    cv.mean(image.region(cv.Rect(x - 4, y - 4, 8, 8))).val1;

void main() {
  test('finds a page on a dark surface',
      () => expectPageFound(photoOfPage()));
  test('finds a page on a pale surface',
      () => expectPageFound(photoOfPage(surface: 215)));

  test('an automatic crop leaves no border', () {
    for (final surface in [60.0, 215.0]) {
      final photo = photoOfPage(surface: surface);
      final page = decode(processSync(photo,
          corners: detectCornersSync(photo), filter: ScanFilter.blackWhite));
      final (w, h) = (page.cols, page.rows);
      for (final side in [
        cv.Rect(0, 0, w, 4),
        cv.Rect(0, h - 4, w, 4),
        cv.Rect(0, 0, 4, h),
        cv.Rect(w - 4, 0, 4, h),
      ]) {
        expect(cv.mean(page.region(side)).val1, greaterThan(250),
            reason: 'surface , side ');
      }
    }
  });

  test('uses the whole photo when there is no page', () {
    expect(detectCornersSync(encode(solid(800, 600, cv.Scalar.all(128)))),
        Corners.full);
  });

  test('straightens the page and rotates it', () {
    final photo = photoOfPage();
    final corners = Corners([
      for (final p in pageCorners) Point(p.x / 1199, p.y / 1599),
    ]);
    final flat = decode(processSync(photo,
        corners: corners, filter: ScanFilter.original));
    expect(flat.cols, closeTo(794, 2));
    expect(flat.rows, closeTo(1053, 2));
    // Paper right into the corners, no surface left over.
    for (final (x, y) in [(8, 8), (780, 8), (780, 1040), (8, 1040)]) {
      expect(grey(flat, x, y), greaterThan(225));
    }
    final turned = decode(processSync(photo,
        corners: corners, filter: ScanFilter.original, rotation: 1));
    expect((turned.cols, turned.rows), (flat.rows, flat.cols));
  });

  test('rotation turns clockwise', () {
    final image = solid(400, 200, cv.Scalar.all(255));
    cv.rectangle(image, cv.Rect(0, 0, 60, 60), cv.Scalar.all(0), thickness: -1);
    Uint8List turn(int n) => processSync(encode(image),
        corners: Corners.full, filter: ScanFilter.original, rotation: n);
    expect(grey(decode(turn(1)), 180, 20), lessThan(20));
    expect(grey(decode(turn(2)), 380, 180), lessThan(20));
    expect(grey(decode(turn(3)), 20, 380), lessThan(20));
  });

  group('clean-up', () {
    late Uint8List shadowed;
    setUp(() {
      // Paper that fades from bright to dark, with text across it.
      final image = solid(1000, 800, cv.Scalar.all(0));
      for (var x = 0; x < 1000; x += 10) {
        final paper = 240 - x * 0.14;
        cv.rectangle(image, cv.Rect(x, 0, 10, 800), cv.Scalar.all(paper),
            thickness: -1);
        cv.rectangle(image, cv.Rect(x, 400, 10, 10), cv.Scalar.all(paper * 0.3),
            thickness: -1);
      }
      shadowed = encode(image);
    });

    test('black and white removes shadows and keeps text', () {
      final result = decode(processSync(shadowed,
          corners: Corners.full, filter: ScanFilter.blackWhite));
      for (final x in [50, 500, 950]) {
        expect(grey(result, x, 200), greaterThan(250));
        expect(grey(result, x, 405), lessThan(40));
      }
    });

    test('enhanced evens out the lighting', () {
      final result = decode(processSync(shadowed,
          corners: Corners.full, filter: ScanFilter.enhanced));
      for (final x in [50, 500, 950]) {
        expect(grey(result, x, 200), greaterThan(240));
        expect(grey(result, x, 405), lessThan(110));
      }
    });

    test('enhanced sharpens soft print, keeping faint lines and colour', () {
      final page = solid(1000, 1300, cv.Scalar.all(225));
      void line(int y, cv.Scalar ink) => cv.rectangle(
          page, cv.Rect(100, y, 800, 6), ink, thickness: -1);
      line(300, cv.Scalar.all(50));
      line(600, cv.Scalar.all(165)); // faint pencil
      line(900, cv.Scalar(40, 40, 200)); // red, as BGR
      final photo = encode(cv.gaussianBlur(page, (0, 0), 2.5));
      cv.Mat run(ScanFilter filter) => decode(
          processSync(photo, corners: Corners.full, filter: filter));

      // The biggest brightness step between neighbouring rows.
      double steepest(cv.Mat image, int y) => [
            for (var i = y - 12; i < y + 18; i++)
              (cv.mean(image.region(cv.Rect(400, i, 100, 1))).val1 -
                      cv.mean(image.region(cv.Rect(400, i + 1, 100, 1))).val1)
                  .abs(),
          ].reduce(max);
      final before = run(ScanFilter.original), after = run(ScanFilter.enhanced);
      expect(steepest(after, 300), greaterThan(steepest(before, 300) * 1.5));
      expect(steepest(after, 600), greaterThan(steepest(before, 600) * 1.5));
      final red = cv.mean(after.region(cv.Rect(400, 902, 100, 2)));
      expect(red.val3, greaterThan(red.val1 + 80));
    });

    test('a blank page stays blank in black and white', () {
      final noisy = solid(600, 800, cv.Scalar.all(200));
      final random = Random(1);
      for (var i = 0; i < 4000; i++) {
        cv.rectangle(
            noisy,
            cv.Rect(random.nextInt(598), random.nextInt(798), 2, 2),
            cv.Scalar.all(190 + random.nextInt(20).toDouble()),
            thickness: -1);
      }
      final result = decode(processSync(encode(noisy),
          corners: Corners.full, filter: ScanFilter.blackWhite));
      expect(cv.mean(result).val1, greaterThan(254));
    });
  });

  test('transparent PNG areas become white', () {
    final clear = cv.Mat.fromScalar(
        100, 100, cv.MatType.CV_8UC4, cv.Scalar(0, 0, 0, 0));
    final result = decode(processSync(encode(clear, '.png'),
        corners: Corners.full, filter: ScanFilter.original));
    expect(cv.mean(result).val1, greaterThan(253));
  });

  test('rejects files that are not images', () {
    for (final bytes in [
      Uint8List(0),
      Uint8List.fromList('not an image'.codeUnits),
      Uint8List.fromList([0x89, 0x50, 0x4e, 0x47, 1, 2, 3]),
    ]) {
      expect(() => detectCornersSync(bytes),
          throwsA(isA<ImageDecodeException>()));
    }
  });

  test('previews are smaller', () {
    final result = decode(processSync(photoOfPage(),
        corners: Corners.full, filter: ScanFilter.grayscale, maxSide: 400));
    expect((result.cols, result.rows), (300, 400));
  });

  test('tells sharp photos from blurry ones', () {
    // A phone-sized photo of print, on noisy paper.
    final page = solid(3000, 4000, cv.Scalar.all(215));
    for (var y = 200; y < 3900; y += 80) {
      cv.putText(page, 'Invoice 38651 total 4,980.75 ' * 6, cv.Point(100, y),
          cv.FONT_HERSHEY_SIMPLEX, 1.2, cv.Scalar.all(50),
          thickness: 3, lineType: cv.LINE_AA);
    }
    double score(double blur) => sharpnessSync(encode(
        blur == 0 ? page : cv.gaussianBlur(page, (0, 0), blur)))!;
    expect(score(0), greaterThan(blurryBelow + 0.15));
    expect(score(1.5), greaterThan(blurryBelow));
    expect(score(5), lessThan(blurryBelow));
    // A hand shaking sideways.
    expect(sharpnessSync(encode(cv.blur(page, (25, 1)))), lessThan(blurryBelow));
    // An empty page has nothing to judge.
    expect(sharpnessSync(encode(solid(3000, 4000, cv.Scalar.all(215)))), isNull);
  });
}
