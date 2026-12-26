import 'dart:math';

/// Where to draw a card, in the units of the sheet passed to [layoutCards].
typedef CardRect = ({double left, double top, double width, double height});

// The standard size of bank cards, driving licences and smart NID cards.
const _longSideMm = 85.6, _shortSideMm = 54.0;
const _gapMm = 12.0, _marginMm = 10.0;

/// Stacks cards in the middle of a sheet. [images] are pixel sizes, [unit] is
/// the length of one millimetre in sheet units, and [scale] 1 is life size.
/// Everything shrinks together if it would not fit.
List<CardRect> layoutCards(List<({int width, int height})> images,
    {required double sheetWidth,
    required double sheetHeight,
    required double unit,
    double scale = 1}) {
  final sizes = [
    for (final image in images)
      () {
        final wide = image.width >= image.height;
        final fit = min((wide ? _longSideMm : _shortSideMm) / image.width,
            (wide ? _shortSideMm : _longSideMm) / image.height);
        final factor = fit * scale * unit;
        return (width: image.width * factor, height: image.height * factor);
      }(),
  ];
  final gap = _gapMm * unit;
  final widest = sizes.map((s) => s.width).reduce(max);
  final total =
      sizes.map((s) => s.height).reduce((a, b) => a + b) + gap * (sizes.length - 1);
  final margin = 2 * _marginMm * unit;
  final shrink = min(
      1.0, min((sheetWidth - margin) / widest, (sheetHeight - margin) / total));

  var top = (sheetHeight - total * shrink) / 2;
  return [
    for (final size in sizes)
      () {
        final width = size.width * shrink, height = size.height * shrink;
        final rect = (
          left: (sheetWidth - width) / 2,
          top: top,
          width: width,
          height: height
        );
        top += height + gap * shrink;
        return rect;
      }(),
  ];
}

/// Splits pages into sheets: front and back pairs.
List<List<T>> cardSheets<T>(List<T> pages) => [
      for (var i = 0; i < pages.length; i += 2)
        pages.sublist(i, min(i + 2, pages.length)),
    ];
