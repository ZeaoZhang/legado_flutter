import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';
import 'package:legado_ios/pages/book/manga/config/manga_config.dart';
import 'package:legado_ios/pages/book/manga/entities/manga_page.dart';
import 'package:legado_ios/utils/url_option_parser.dart';

/// 漫画图片展示组件
/// 参考Android的PhotoView和MangaVH实现
class MangaImageWidget extends StatefulWidget {
  const MangaImageWidget({
    required this.page,
    required this.scaleMode,
    required this.enableDoubleTapZoom,
    required this.enablePinchZoom,
    super.key,
  });

  final MangaPage page;
  final MangaScaleMode scaleMode;
  final bool enableDoubleTapZoom;
  final bool enablePinchZoom;

  @override
  State<MangaImageWidget> createState() => _MangaImageWidgetState();
}

class _MangaImageWidgetState extends State<MangaImageWidget> {
  final TransformationController _transformationController =
      TransformationController();
  TapDownDetails? _doubleTapDetails;

  @override
  void dispose() {
    _transformationController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onDoubleTapDown: widget.enableDoubleTapZoom ? _handleDoubleTapDown : null,
      onDoubleTap: widget.enableDoubleTapZoom ? _handleDoubleTap : null,
      child: InteractiveViewer(
        transformationController: _transformationController,
        minScale: 1.0,
        maxScale: 4.0,
        panEnabled: widget.enablePinchZoom,
        scaleEnabled: widget.enablePinchZoom,
        child: Center(child: _buildImage()),
      ),
    );
  }

  Widget _buildImage() {
    final parsed = UrlOptionParser.parseUrlWithHeaders(widget.page.imageUrl);

    return CachedNetworkImage(
      imageUrl: parsed.url,
      httpHeaders: parsed.headers,
      fit: _getBoxFit(),
      placeholder: (BuildContext context, String url) => Center(
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: <Widget>[
            const CircularProgressIndicator(),
            const SizedBox(height: 16),
            Text(
              '加载中... ${widget.page.index + 1}/${widget.page.imageCount}',
              style: const TextStyle(color: Colors.white70),
            ),
          ],
        ),
      ),
      errorWidget: (BuildContext context, String url, Object error) => Center(
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: <Widget>[
            const Icon(Icons.error_outline, color: Colors.red, size: 48),
            const SizedBox(height: 16),
            Text(
              '图片加载失败\n${widget.page.index + 1}/${widget.page.imageCount}',
              textAlign: TextAlign.center,
              style: const TextStyle(color: Colors.white70),
            ),
            const SizedBox(height: 16),
            ElevatedButton(
              onPressed: () {
                // 触发重试
                setState(() {});
              },
              child: const Text('重试'),
            ),
          ],
        ),
      ),
    );
  }

  BoxFit _getBoxFit() {
    switch (widget.scaleMode) {
      case MangaScaleMode.fitWidth:
        return BoxFit.fitWidth;
      case MangaScaleMode.fitHeight:
        return BoxFit.fitHeight;
      case MangaScaleMode.free:
        return BoxFit.contain;
    }
  }

  void _handleDoubleTapDown(TapDownDetails details) {
    _doubleTapDetails = details;
  }

  void _handleDoubleTap() {
    if (_doubleTapDetails == null) {
      return;
    }

    final double currentScale = _transformationController.value
        .getMaxScaleOnAxis();

    if (currentScale > 1.0) {
      // 已经放大，恢复原始大小
      _transformationController.value = Matrix4.identity();
    } else {
      // 放大到2倍
      final Offset position = _doubleTapDetails!.localPosition;
      const double scale = 2.0;

      final double x = -position.dx * (scale - 1);
      final double y = -position.dy * (scale - 1);

      _transformationController.value = Matrix4.identity()
        ..translateByDouble(x, y, 0.0, 1.0)
        ..scaleByDouble(scale, scale, 1.0, 1.0);
    }

    setState(() {
      _doubleTapDetails = null;
    });
  }
}
