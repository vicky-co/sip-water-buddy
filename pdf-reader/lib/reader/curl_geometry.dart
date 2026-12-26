import 'dart:math' as math;
import 'dart:ui';

/// Where the paper folds, in page coordinates: (0,0) is the top of the spine.
class CurlGeometry {
  const CurlGeometry(this.fold, this.normal, this.radius);

  /// A page lying flat: the fold is pushed past the free edge.
  factory CurlGeometry.flat(Size page) =>
      CurlGeometry(Offset(page.width * 100, 0), const Offset(1, 0), 0);

  /// Drags the right-hand corner at height [cornerY] (0 or the page height)
  /// toward [target].
  factory CurlGeometry.drag(Size page, double cornerY, Offset target) {
    final t = constrain(page, cornerY, target);
    final corner = Offset(page.width, cornerY);
    final pull = corner - t;
    final length = pull.distance;
    if (length < 0.5) return CurlGeometry.flat(page);
    final normal = pull / length;
    // The axis may not pass the spine, or the binding would lift: this caps
    // how much paper can lie beyond it, and so how round the curl can be.
    double reachTo(double y) {
      final v = corner - Offset(0, y);
      return v.dx * normal.dx + v.dy * normal.dy;
    }

    final limit = math.min(reachTo(cornerY), reachTo(page.height - cornerY));
    final radius = math.max(
      0.0,
      math.min(
        page.width * 0.09,
        math.min(length, 2 * limit - length) / math.pi,
      ),
    );
    // Paper beyond the axis, so that the corner lands exactly on the target.
    final beyond = (length + math.pi * radius) / 2;
    return CurlGeometry(corner - normal * beyond, normal, radius);
  }

  final Offset fold;
  final Offset normal;
  final double radius;

  /// Keeps the corner where bound paper could actually reach: no further from
  /// either end of the spine than it is when the page is flat.
  static Offset constrain(Size page, double cornerY, Offset target) {
    Offset within(Offset p, Offset anchor, double reach) {
      final v = p - anchor;
      return v.distance <= reach ? p : anchor + v * (reach / v.distance);
    }

    final near = Offset(0, cornerY);
    final far = Offset(0, page.height - cornerY);
    final diagonal = Offset(page.width, page.height).distance;
    return within(within(target, far, diagonal), near, page.width);
  }

  /// Where the point of paper at [paper] ends up on screen.
  Offset project(Offset paper) {
    final s = (paper - fold).dx * normal.dx + (paper - fold).dy * normal.dy;
    if (s <= 0) return paper;
    final d = s < math.pi * radius
        ? radius * math.sin(s / radius)
        : math.pi * radius - s;
    return paper + normal * (d - s);
  }
}
