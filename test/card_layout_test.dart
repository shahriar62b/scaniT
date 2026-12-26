import 'package:flutter_test/flutter_test.dart';
import 'package:localscan/services/card_layout.dart';

void main() {
  const card = (width: 1712, height: 1080);
  const upright = (width: 1080, height: 1712);
  List<CardRect> onA4(List<({int width, int height})> cards, [double scale = 1]) =>
      layoutCards(cards,
          sheetWidth: 210, sheetHeight: 297, unit: 1, scale: scale);

  test('cards are life size, centred and in order', () {
    final [front, back] = onA4([card, card]);
    expect(front.width, closeTo(85.6, 0.01));
    expect(front.height, closeTo(54, 0.01));
    expect(front.left, closeTo((210 - 85.6) / 2, 0.01));
    expect(back.top - (front.top + front.height), closeTo(12, 0.01));
    expect(front.top, closeTo(297 - (back.top + back.height), 0.01));
  });

  test('everything stays on the sheet, even upright and enlarged', () {
    for (final cards in [
      [card],
      [card, upright],
      [upright, upright],
    ]) {
      for (final rect in layoutCards(cards,
          sheetWidth: 216, sheetHeight: 279, unit: 1, scale: 1.6)) {
        expect(rect.left, greaterThanOrEqualTo(10));
        expect(rect.top, greaterThanOrEqualTo(9.99));
        expect(rect.top + rect.height, lessThanOrEqualTo(269.01));
      }
    }
  });

  test('pages are paired into sheets', () {
    expect(cardSheets([1, 2, 3]), [
      [1, 2],
      [3],
    ]);
  });
}
