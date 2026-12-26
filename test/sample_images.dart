import 'dart:math';
import 'dart:typed_data';

import 'package:opencv_dart/opencv.dart' as cv;

/// Corners of the page drawn by [photoOfPage], in pixels of a 1200x1600 photo.
const pageCorners = [
  Point(220, 260),
  Point(1010, 330),
  Point(930, 1380),
  Point(160, 1290),
];

Uint8List encode(cv.Mat image, [String extension = '.jpg']) =>
    cv.imencode(extension, image).$2;

cv.Mat solid(int width, int height, cv.Scalar colour) =>
    cv.Mat.fromScalar(height, width, cv.MatType.CV_8UC3, colour);

/// A tilted page with text-like bars. [surface] is the grey level behind it.
Uint8List photoOfPage({double surface = 60, double paper = 235}) {
  final image = solid(1200, 1600, cv.Scalar.all(surface));
  cv.fillPoly(
      image,
      cv.VecVecPoint.fromList([
        [for (final p in pageCorners) cv.Point(p.x, p.y)],
      ]),
      cv.Scalar.all(paper));
  for (var y = 480; y < 1200; y += 60) {
    cv.rectangle(image, cv.Rect(330, y, 460, 12), cv.Scalar.all(30),
        thickness: -1);
  }
  return encode(image);
}

/// A flat card photo in one colour, so front and back can be told apart.
Uint8List cardImage(cv.Scalar colour, {int width = 856, int height = 540}) =>
    encode(solid(width, height, colour));
