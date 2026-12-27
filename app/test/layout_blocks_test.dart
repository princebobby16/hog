import 'dart:math';
import 'dart:ui';

import 'package:app/layout_blocks.dart';
import 'package:flutter_test/flutter_test.dart';

double area(Rect r) => r.width * r.height;

void check(List<double> weights, Size size) {
  final rects = layoutBlocks(weights, size);
  final total = weights.fold(0.0, (a, b) => a + b);
  final whole = size.width * size.height;
  final reason = '$weights in $size gave $rects';
  expect(rects, hasLength(weights.length), reason: reason);

  // Fills the space.
  final sum = rects.fold(0.0, (a, r) => a + area(r));
  expect(sum, closeTo(whole, whole * 1e-6), reason: reason);
  for (final (i, r) in rects.indexed) {
    expect(r.left >= -1e-6 && r.top >= -1e-6, isTrue, reason: reason);
    expect(r.right <= size.width + 1e-6, isTrue, reason: reason);
    expect(r.bottom <= size.height + 1e-6, isTrue, reason: reason);

    // Matches its share.
    expect(
      area(r),
      closeTo(weights[i] / total * whole, whole * 1e-6),
      reason: reason,
    );

    // Doesn't overlap.
    for (final other in rects.skip(i + 1)) {
      final shared = r.intersect(other);
      final overlap = max(0.0, shared.width) * max(0.0, shared.height);
      expect(overlap, closeTo(0, whole * 1e-6), reason: reason);
    }
  }
}

void main() {
  test('blocks fill the space, match their share and do not overlap', () {
    const size = Size(904, 330);
    check([1], size);
    check([1, 1], size);
    check([6, 6, 4, 3, 2, 2, 1], const Size(6, 4)); // the method's own example
    check([2900, 1200, 900, 700, 300, 200, 120, 40, 1], size);
    check([1000, 0.001], size);

    final random = Random(1);
    for (var i = 0; i < 300; i++) {
      final weights = [
        for (var n = 0; n <= random.nextInt(12); n++)
          pow(random.nextDouble(), 3) * 1000 + 0.01,
      ]..sort((a, b) => b.compareTo(a));
      check(
        weights,
        Size(random.nextDouble() * 1500 + 1, random.nextDouble() * 900 + 1),
      );
    }
  });

  test('blocks are close to square', () {
    final rects = layoutBlocks([6, 6, 4, 3, 2, 2, 1], const Size(600, 400));
    for (final r in rects) {
      expect(r.longestSide / r.shortestSide, lessThan(3));
    }
  });

  test('odd input', () {
    expect(layoutBlocks([], const Size(10, 10)), isEmpty);
    expect(layoutBlocks([1, 2], Size.zero), [Rect.zero, Rect.zero]);
    final idle = layoutBlocks([0, 0], const Size(100, 50)); // no use at all
    expect(idle.map(area), everyElement(closeTo(2500, 1e-6)));
    expect(layoutBlocks([5, 0], const Size(100, 50)).map(area).toList(), [
      closeTo(5000, 1e-6),
      closeTo(0, 1e-6),
    ]);
  });
}
