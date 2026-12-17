// Dormant leaf ported from Ares v5.5.0 (composer_context_status.dart,
// ComposerWholeRows section only); no caller yet. MIT, Sam Russell and
// contributors (see upstream LICENSE).
import 'dart:math' as math;

import 'package:flutter/rendering.dart';
import 'package:flutter/widgets.dart';

/// Lays [children] out top to bottom at full width and shows only the leading
/// rows that fit whole inside [maxHeight]. The first row that would be cut,
/// and every row after it, is left out (not painted, hit-tested or announced)
/// rather than clipped, so a status chip is never half-hidden behind the
/// composer when the keyboard is up.
class ComposerWholeRows extends MultiChildRenderObjectWidget {
  const ComposerWholeRows({
    super.key,
    required this.maxHeight,
    required super.children,
  });

  final double maxHeight;

  @override
  RenderComposerWholeRows createRenderObject(BuildContext context) =>
      RenderComposerWholeRows(maxHeight);

  @override
  void updateRenderObject(
    BuildContext context,
    RenderComposerWholeRows renderObject,
  ) {
    renderObject.maxRowsHeight = maxHeight;
  }
}

class _WholeRowsParentData extends ContainerBoxParentData<RenderBox> {
  bool shown = false;
}

class RenderComposerWholeRows extends RenderBox
    with
        ContainerRenderObjectMixin<RenderBox, _WholeRowsParentData>,
        RenderBoxContainerDefaultsMixin<RenderBox, _WholeRowsParentData> {
  RenderComposerWholeRows(this._maxRowsHeight);

  double _maxRowsHeight;
  set maxRowsHeight(double value) {
    if (value == _maxRowsHeight) return;
    _maxRowsHeight = value;
    markNeedsLayout();
  }

  /// How many leading rows are shown after the last layout.
  int get shownRows {
    var count = 0;
    var child = firstChild;
    while (child != null) {
      final data = child.parentData! as _WholeRowsParentData;
      if (data.shown) count++;
      child = data.nextSibling;
    }
    return count;
  }

  /// Whether [descendant] sits in a row that is shown (false when it is not
  /// inside this box at all).
  bool shows(RenderObject descendant) {
    RenderObject? node = descendant;
    while (node != null && node.parent != this) {
      node = node.parent;
    }
    final data = node?.parentData;
    return data is _WholeRowsParentData && data.shown;
  }

  @override
  void setupParentData(RenderBox child) {
    if (child.parentData is! _WholeRowsParentData) {
      child.parentData = _WholeRowsParentData();
    }
  }

  // A hairline of tolerance so rounding never drops a row that fits.
  static const _epsilon = 0.5;

  BoxConstraints _rowConstraints(BoxConstraints constraints) =>
      constraints.hasBoundedWidth
      ? BoxConstraints.tightFor(width: constraints.maxWidth)
      : const BoxConstraints();

  double _limit(BoxConstraints constraints) =>
      math.min(_maxRowsHeight, constraints.maxHeight);

  Size _measure(
    BoxConstraints constraints,
    Size Function(RenderBox child, BoxConstraints rowConstraints) sizeOf, {
    bool place = false,
  }) {
    final limit = _limit(constraints);
    final rowConstraints = _rowConstraints(constraints);
    var height = 0.0;
    var width = 0.0;
    var fitting = true;
    var child = firstChild;
    while (child != null) {
      final data = child.parentData! as _WholeRowsParentData;
      final size = sizeOf(child, rowConstraints);
      fitting = fitting && height + size.height <= limit + _epsilon;
      if (place) {
        data.shown = fitting;
        data.offset = Offset(0, fitting ? height : 0);
      }
      if (fitting) {
        height += size.height;
        width = math.max(width, size.width);
      }
      child = data.nextSibling;
    }
    return constraints.constrain(
      Size(constraints.hasBoundedWidth ? constraints.maxWidth : width, height),
    );
  }

  @override
  void performLayout() {
    final before = shownRows;
    size = _measure(constraints, (child, rowConstraints) {
      child.layout(rowConstraints, parentUsesSize: true);
      return child.size;
    }, place: true);
    // Rows that appear or drop out change what is announced, not only what
    // is painted.
    if (shownRows != before) markNeedsSemanticsUpdate();
  }

  @override
  Size computeDryLayout(covariant BoxConstraints constraints) => _measure(
    constraints,
    (child, rowConstraints) => child.getDryLayout(rowConstraints),
  );

  double _intrinsicHeight(double width, bool max) {
    final limit = _maxRowsHeight;
    var height = 0.0;
    var child = firstChild;
    while (child != null) {
      final row = max
          ? child.getMaxIntrinsicHeight(width)
          : child.getMinIntrinsicHeight(width);
      if (height + row > limit + _epsilon) break;
      height += row;
      child = childAfter(child);
    }
    return height;
  }

  @override
  double computeMinIntrinsicHeight(double width) =>
      _intrinsicHeight(width, false);

  @override
  double computeMaxIntrinsicHeight(double width) =>
      _intrinsicHeight(width, true);

  double _intrinsicWidth(double height, bool max) {
    var width = 0.0;
    var child = firstChild;
    while (child != null) {
      width = math.max(
        width,
        max
            ? child.getMaxIntrinsicWidth(double.infinity)
            : child.getMinIntrinsicWidth(double.infinity),
      );
      child = childAfter(child);
    }
    return width;
  }

  @override
  double computeMinIntrinsicWidth(double height) =>
      _intrinsicWidth(height, false);

  @override
  double computeMaxIntrinsicWidth(double height) =>
      _intrinsicWidth(height, true);

  @override
  void paint(PaintingContext context, Offset offset) {
    var child = firstChild;
    while (child != null) {
      final data = child.parentData! as _WholeRowsParentData;
      if (data.shown) context.paintChild(child, offset + data.offset);
      child = data.nextSibling;
    }
  }

  @override
  bool hitTestChildren(BoxHitTestResult result, {required Offset position}) {
    var child = lastChild;
    while (child != null) {
      final data = child.parentData! as _WholeRowsParentData;
      if (data.shown &&
          result.addWithPaintOffset(
            offset: data.offset,
            position: position,
            hitTest: (result, transformed) =>
                child!.hitTest(result, position: transformed),
          )) {
        return true;
      }
      child = data.previousSibling;
    }
    return false;
  }

  @override
  void visitChildrenForSemantics(RenderObjectVisitor visitor) {
    var child = firstChild;
    while (child != null) {
      final data = child.parentData! as _WholeRowsParentData;
      if (data.shown) visitor(child);
      child = data.nextSibling;
    }
  }
}
