import 'dart:math';

import 'package:flutter_test/flutter_test.dart';
import 'package:localscan/data/models.dart';
import 'package:localscan/services/storage_service.dart';

void main() {
  test('corners are ordered clockwise from the top left', () {
    const tl = Point(0.1, 0.2), tr = Point(0.9, 0.1);
    const br = Point(0.8, 0.9), bl = Point(0.2, 0.8);
    for (final input in [
      [br, tl, bl, tr],
      [tr, br, bl, tl],
      [bl, br, tr, tl],
    ]) {
      expect(Corners.ordered(input).points, [tl, tr, br, bl]);
    }
  });

  test('corners survive being stored', () {
    final corners = Corners.full.withPoint(2, const Point(0.123456789, 0.5));
    expect(Corners.decode(corners.encode()), corners);
  });

  test('crossed and flattened shapes are invalid', () {
    expect(Corners.full.isValid, isTrue);
    expect(Corners.full.withPoint(0, const Point(1, 1)).isValid, isFalse);
    expect(Corners.full.withPoint(0, const Point(0.6, 0.6)).isValid, isFalse);
    expect(Corners.full.withPoint(0, const Point(0.5, 0.5)).isValid, isFalse);
  });

  test('document names become valid file names', () {
    String safe(String s) => StorageService.safeFileName(s);
    expect(safe('Rent: May/June?'), 'Rent_ May_June_');
    expect(safe('রসিদ ২০২৬'), 'রসিদ ২০২৬');
    expect(safe('CON'), '_CON');
    expect(safe('notes. '), 'notes');
    expect(safe('..'), 'Scan');
    expect(safe('😀' * 200).runes.length, 80);
  });
}
