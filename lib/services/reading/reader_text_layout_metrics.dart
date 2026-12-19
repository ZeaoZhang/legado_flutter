import 'dart:math' as math;

import 'package:flutter/painting.dart';
import 'package:legado_ios/models/read_config.dart';

/// Shared reading-text layout metrics: content width, horizontal centering,
/// and top/bottom insets usable by both [TextPageFactory] (pagination) and
/// [TextPagePainter] (drawing).
class ReaderTextLayoutMetrics {
  /// Maximum content width on wide screens.
  static const double maxContentWidth = 720.0;

  /// Final (capped) content width — never greater than [maxContentWidth].
  final double contentWidth;

  /// Left inset: distance from page left edge to content column start.
  /// Preserves user-configured [ReadConfig.paddingLeft] even when the
  /// content column is capped, by adding half the excess width.
  final double leftInset;

  /// Right inset: distance from content column end to page right edge.
  /// Preserves user-configured [ReadConfig.paddingRight] with the same
  /// excess distribution as [leftInset].
  final double rightInset;

  /// Convenience alias: the smaller of [leftInset] and [rightInset],
  /// available for callers that only need one side (symmetric centering).
  final double horizontalInset;

  /// Total top inset: bottom of the visible content area starts here.
  final double topInset;

  /// Total bottom inset: visible content area ends here.
  final double bottomInset;

  const ReaderTextLayoutMetrics({
    required this.contentWidth,
    required this.leftInset,
    required this.rightInset,
    required this.topInset,
    required this.bottomInset,
  }) : horizontalInset = leftInset < rightInset ? leftInset : rightInset;

  /// Resolve layout metrics from configuration and page geometry.
  ///
  /// [bottomSafeArea] is the safe-area portion *already consumed* by a
  /// parent [SafeArea] widget.  Callers whose content is already inside a
  /// [SafeArea] should pass zero here.
  ///
  /// The footer (show progress / show battery / show time) bottom inset
  /// is the maximum of user-configured bottom margin and the overlay
  /// reservation + safe-area, so user margin is never silently discarded.
  static ReaderTextLayoutMetrics resolve(
    ReadConfig config,
    Size pageSize, {
    double bottomSafeArea = 0,
    double bottomOverlayHeight = 0,
    double topOverlayHeight = 0,
  }) {
    // Content width: subtract left + right margins, cap at maxContentWidth.
    final leftMargin = config.pageMargin.left;
    final rightMargin = config.pageMargin.right;
    final rawWidth = math.max(0.0, pageSize.width - leftMargin - rightMargin);
    final contentWidth = math.min(rawWidth, maxContentWidth);

    // Asymmetric insets: preserve configured left/right margins.
    // When capped, distribute excess symmetrically onto both sides
    // so the content column remains centered within the excess space
    // while respecting the original left/right arrangement.
    final excess = rawWidth - contentWidth;
    final halfExcess = excess / 2.0;
    final leftInset = pageSize.width > 0 ? leftMargin + halfExcess : 0.0;
    final rightInset = pageSize.width > 0
        ? pageSize.width - leftInset - contentWidth
        : 0.0;

    // Top inset: user top margin + top overlay reservation.
    final topInset = config.pageMargin.top + topOverlayHeight;

    // Bottom inset: if footer (progress/battery/time) is visible,
    // reserve both the footer overlay and any system inset that has not
    // already been consumed by an outer SafeArea. SafeArea-constrained
    // callers pass zero for [bottomSafeArea] to avoid double counting.
    final hasFooter =
        config.showProgress || config.showBattery || config.showTime;
    final bottomInset = hasFooter
        ? math.max(
            config.pageMargin.bottom,
            bottomOverlayHeight + bottomSafeArea,
          )
        : config.pageMargin.bottom;

    return ReaderTextLayoutMetrics(
      contentWidth: contentWidth,
      leftInset: leftInset,
      rightInset: rightInset,
      topInset: topInset,
      bottomInset: bottomInset,
    );
  }

  /// Transform a page-local (canvas) coordinate into content-local coordinates.
  ///
  /// On wide pages the content column is horizontally centered with
  /// [leftInset]; this subtracts that inset from `dx` so hit-test
  /// and selection can operate on content-relative positions.
  Offset toContentLocalOffset(Offset pageLocalOffset) {
    return Offset(pageLocalOffset.dx - leftInset, pageLocalOffset.dy);
  }
}
