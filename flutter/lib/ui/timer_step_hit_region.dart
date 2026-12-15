import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';

/// Routes the transparent 48 dp area of an inline timer to its ordinary InkWell.
/// The paragraph keeps the compact visual height; the surrounding step owns the
/// hit region, so overflowing targets remain reachable without changing lines.
class TimerStepHitRegion extends SingleChildRenderObjectWidget {
  const TimerStepHitRegion({super.key, required super.child});

  @override
  RenderObject createRenderObject(BuildContext context) => _TimerStepRegion();
}

class _TimerStepRegion extends RenderProxyBox {
  List<_TimerChipTarget> _targets = const [];
  List<RenderTimerChipVisual> _visuals = const [];
  bool _geometryDirty = true;

  @override
  void performLayout() {
    super.performLayout();
    final targets = <_TimerChipTarget>[];
    final visuals = <RenderTimerChipVisual>[];
    void visit(RenderObject node) {
      if (node is _TimerChipTarget) targets.add(node);
      if (node is RenderTimerChipVisual) visuals.add(node);
      node.visitChildren(visit);
    }

    child?.visitChildren(visit);
    _targets = targets;
    _visuals = visuals;
    _geometryDirty = true;
  }

  void _updateVisualEdges() {
    final visuals = _visuals;
    final bounds = [
      for (final visual in visuals)
        MatrixUtils.transformRect(
          visual.getTransformTo(this),
          Offset.zero & visual.size,
        ),
    ];
    final tops = List<double>.filled(visuals.length, 0);
    final bottoms = List<double>.filled(visuals.length, 0);
    for (var i = 0; i < visuals.length; i++) {
      final first = bounds[i];
      for (var j = i + 1; j < visuals.length; j++) {
        final second = bounds[j];
        if (first.right <= second.left || second.right <= first.left) continue;
        final upper = first.center.dy < second.center.dy ? i : j;
        final lower = upper == i ? j : i;
        final gap = bounds[lower].top - bounds[upper].bottom;
        // Only neighboring line boxes whose vertical edges meet need trimming.
        // The glyphs and layout boxes retain their original size and baseline.
        if (gap.abs() > .01) continue;
        final upperScale = bounds[upper].height / visuals[upper].size.height;
        final lowerScale = bounds[lower].height / visuals[lower].size.height;
        final halfGap = (upperScale + lowerScale - gap) / 2;
        final upperTrim = halfGap / upperScale;
        final lowerTrim = halfGap / lowerScale;
        if (upperTrim > bottoms[upper]) bottoms[upper] = upperTrim;
        if (lowerTrim > tops[lower]) tops[lower] = lowerTrim;
      }
    }
    for (var i = 0; i < visuals.length; i++) {
      visuals[i].setEdgeTrims(tops[i], bottoms[i]);
    }
  }

  @override
  void paint(PaintingContext context, Offset offset) {
    if (_geometryDirty) {
      // Descendant sizes/transforms are complete now. Read them outside layout
      // instead of violating Flutter's direct-parent size-access contract.
      _updateVisualEdges();
      _geometryDirty = false;
    }
    super.paint(context, offset);
  }

  @override
  bool hitTestChildren(BoxHitTestResult result, {required Offset position}) {
    _TimerChipTarget? closest;
    var distance = double.infinity;
    for (final target in _targets) {
      if (!target.hasSize) continue;
      final bounds = MatrixUtils.transformRect(
        target.getTransformTo(this),
        Offset.zero & target.size,
      );
      if (!bounds.contains(position)) continue;
      final score = (bounds.center - position).distanceSquared;
      if (score < distance) {
        closest = target;
        distance = score;
      }
    }
    if (closest != null &&
        result.addWithPaintTransform(
          transform: closest.getTransformTo(this),
          position: position,
          hitTest: (result, local) => closest!.hitTest(result, position: local),
        )) {
      return true;
    }
    return super.hitTestChildren(result, position: position);
  }
}

class TimerChipHitTarget extends SingleChildRenderObjectWidget {
  const TimerChipHitTarget({super.key, required super.child});
  @override
  RenderObject createRenderObject(BuildContext context) => _TimerChipTarget();
}

class _TimerChipTarget extends RenderProxyBox {}

/// A line-sized chip whose shared edges can be trimmed without relayout.
class TimerChipVisual extends SingleChildRenderObjectWidget {
  const TimerChipVisual({super.key, required this.color, required super.child});
  final Color color;

  @override
  RenderTimerChipVisual createRenderObject(BuildContext context) =>
      RenderTimerChipVisual(color);

  @override
  void updateRenderObject(
    BuildContext context,
    RenderTimerChipVisual renderObject,
  ) => renderObject.color = color;
}

class RenderTimerChipVisual extends RenderProxyBox {
  RenderTimerChipVisual(this._color);
  Color _color;
  double _top = 0, _bottom = 0;

  set color(Color value) {
    if (value == _color) return;
    _color = value;
    markNeedsPaint();
  }

  Rect get visualBounds =>
      Rect.fromLTRB(0, _top, size.width, size.height - _bottom);

  void setEdgeTrims(double top, double bottom) {
    if (_top == top && _bottom == bottom) return;
    _top = top;
    _bottom = bottom;
  }

  @override
  void paint(PaintingContext context, Offset offset) {
    final rect = visualBounds;
    context.canvas.drawRRect(
      RRect.fromRectAndRadius(rect.shift(offset), const Radius.circular(6)),
      Paint()..color = _color,
    );
    // Keep the content centered inside the painted shape after an edge trim.
    super.paint(context, offset + Offset(0, (_top - _bottom) / 2));
  }

  @override
  void applyPaintTransform(RenderBox child, Matrix4 transform) {
    super.applyPaintTransform(child, transform);
    transform.translateByDouble(0, (_top - _bottom) / 2, 0, 1);
  }
}

/// An inline placeholder uses the same baseline as the step's plain text.
class TimerInlineBaseline extends SingleChildRenderObjectWidget {
  const TimerInlineBaseline({
    super.key,
    required this.baseline,
    required super.child,
  });
  final double baseline;
  @override
  RenderObject createRenderObject(BuildContext context) =>
      _TimerInlineBaseline(baseline);
  @override
  void updateRenderObject(
    BuildContext context,
    covariant RenderObject renderObject,
  ) {
    (renderObject as _TimerInlineBaseline).baseline = baseline;
  }
}

class _TimerInlineBaseline extends RenderProxyBox {
  _TimerInlineBaseline(this._baseline);
  double _baseline;

  set baseline(double value) {
    if (_baseline == value) return;
    _baseline = value;
    markNeedsLayout();
  }

  @override
  double computeDistanceToActualBaseline(TextBaseline baseline) => _baseline;
  @override
  double computeDryBaseline(
    BoxConstraints constraints,
    TextBaseline baseline,
  ) => _baseline;
}
