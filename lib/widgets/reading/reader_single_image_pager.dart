import 'package:flutter/material.dart';

class ReaderSingleImagePager extends StatefulWidget {
  const ReaderSingleImagePager({
    super.key,
    required this.itemCount,
    required this.initialPage,
    required this.itemBuilder,
    this.onPageChanged,
  });

  final int itemCount;
  final int initialPage;
  final IndexedWidgetBuilder itemBuilder;
  final ValueChanged<int>? onPageChanged;

  @override
  State<ReaderSingleImagePager> createState() => _ReaderSingleImagePagerState();
}

class _ReaderSingleImagePagerState extends State<ReaderSingleImagePager> {
  late final PageController _controller = PageController(
    initialPage: widget.itemCount == 0
        ? 0
        : widget.initialPage.clamp(0, widget.itemCount - 1).toInt(),
  );

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return PageView.builder(
      controller: _controller,
      itemCount: widget.itemCount,
      itemBuilder: widget.itemBuilder,
      onPageChanged: widget.onPageChanged,
    );
  }
}
