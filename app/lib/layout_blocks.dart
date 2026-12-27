import 'dart:math' as math;
import 'dart:ui';

/// Splits [size] into one Rect per weight, in the same order. Each area matches
/// its weight's share of the total. Give the heaviest weights first.
///
/// This is the squarified treemap method: fill a strip along the shorter side,
/// adding blocks for as long as that makes them squarer, then start a new strip
/// in the space that's left.
List<Rect> layoutBlocks(List<double> weights, Size size) {
  if (weights.isEmpty) return [];
  if (size.width <= 0 || size.height <= 0) {
    return List.filled(weights.length, Rect.zero);
  }

  final total = weights.fold(0.0, (sum, w) => sum + w);
  final area = size.width * size.height;
  final areas = [
    for (final w in weights)
      total > 0 ? w / total * area : area / weights.length,
  ];

  final rects = <Rect>[];
  var space = Offset.zero & size;
  var start = 0;
  while (start < areas.length) {
    final side = space.shortestSide;
    var end = start + 1;
    var strip = areas[start];
    var worst = _worstRatio(areas[start], areas[start], strip, side);
    while (end < areas.length) {
      final next = _worstRatio(
        areas[start],
        areas[end],
        strip + areas[end],
        side,
      );
      if (next > worst) break;
      worst = next;
      strip += areas[end];
      end++;
    }

    final last = end == areas.length;
    if (space.width >= space.height) {
      // A column down the left side. The last one takes all that's left, so
      // rounding can't leave a sliver.
      final width = last || space.height == 0
          ? space.width
          : math.min(strip / space.height, space.width);
      var top = space.top;
      for (var i = start; i < end; i++) {
        final bottom = i == end - 1
            ? space.bottom
            : top + (strip > 0 ? areas[i] / strip : 0) * space.height;
        rects.add(Rect.fromLTRB(space.left, top, space.left + width, bottom));
        top = bottom;
      }
      space = Rect.fromLTRB(
        space.left + width,
        space.top,
        space.right,
        space.bottom,
      );
    } else {
      // A row along the top.
      final height = last || space.width == 0
          ? space.height
          : math.min(strip / space.width, space.height);
      var left = space.left;
      for (var i = start; i < end; i++) {
        final right = i == end - 1
            ? space.right
            : left + (strip > 0 ? areas[i] / strip : 0) * space.width;
        rects.add(Rect.fromLTRB(left, space.top, right, space.top + height));
        left = right;
      }
      space = Rect.fromLTRB(
        space.left,
        space.top + height,
        space.right,
        space.bottom,
      );
    }
    start = end;
  }
  return rects;
}

/// How far the worst block in a strip is from square. 1 is a perfect square.
double _worstRatio(double largest, double smallest, double strip, double side) {
  if (smallest <= 0 || strip <= 0 || side <= 0) return double.infinity;
  final side2 = side * side, strip2 = strip * strip;
  return math.max(side2 * largest / strip2, strip2 / (side2 * smallest));
}
