import 'dart:async';

import 'package:flutter/material.dart';
import 'package:legado_ios/services/rss/rss_video_extractor.dart';
import 'package:video_player/video_player.dart';

/// RSS 原生视频播放页
class RssNativeVideoPlayerPage extends StatefulWidget {
  const RssNativeVideoPlayerPage({
    super.key,
    required this.mediaItems,
    this.title,
    this.httpHeaders,
    this.fallbackLabel,
    this.onOpenFallback,
  });

  final List<RssMediaItem> mediaItems;
  final String? title;
  final Map<String, String>? httpHeaders;
  final String? fallbackLabel;
  final VoidCallback? onOpenFallback;

  @override
  State<RssNativeVideoPlayerPage> createState() =>
      _RssNativeVideoPlayerPageState();
}

class _RssNativeVideoPlayerPageState extends State<RssNativeVideoPlayerPage> {
  VideoPlayerController? _controller;
  bool _loadFailed = false;
  int _selectedIndex = 0;

  @override
  void initState() {
    super.initState();
    if (widget.mediaItems.isNotEmpty) _initializePlayer();
  }

  RssMediaItem get _selectedMedia => widget.mediaItems[_selectedIndex];

  Future<void> _initializePlayer() async {
    final previous = _controller;
    final controller = VideoPlayerController.networkUrl(
      Uri.parse(_selectedMedia.url),
      httpHeaders: widget.httpHeaders ?? const <String, String>{},
    );
    setState(() {
      _controller = controller;
      _loadFailed = false;
    });
    try {
      if (previous != null) unawaited(_disposeController(previous));
      if (!mounted || _controller != controller) return;
      await controller.initialize().timeout(const Duration(seconds: 15));
      if (!mounted || _controller != controller) return;
      await controller.setLooping(false);
      if (!mounted || _controller != controller) return;
      await controller.play();
      if (!mounted || _controller != controller) return;
      if (controller.value.hasError) {
        unawaited(_showLoadFailure(controller));
        return;
      }
      controller.addListener(() {
        if (controller.value.hasError) {
          // Dispose only after ValueNotifier finishes notifying listeners.
          scheduleMicrotask(() => _showLoadFailure(controller));
        }
      });
      setState(() {});
    } catch (_) {
      unawaited(_showLoadFailure(controller));
    }
  }

  Future<void> _showLoadFailure(VideoPlayerController controller) async {
    if (!mounted || _controller != controller) return;
    setState(() {
      _loadFailed = true;
      _controller = null;
    });
    await _disposeController(controller);
  }

  Future<void> _disposeController(VideoPlayerController controller) async {
    // Do not block the retry/browser controls on a stuck platform load.
    try {
      await controller.dispose();
    } catch (error) {
      debugPrint('[RSS] Media controller disposal failed: $error');
    }
  }

  @override
  void dispose() {
    final controller = _controller;
    if (controller != null) unawaited(_disposeController(controller));
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final controller = _controller;
    final backgroundColor = Theme.of(context).scaffoldBackgroundColor;
    final mediaSelector = widget.mediaItems.length > 1
        ? _buildMediaSelector(context, backgroundColor)
        : null;

    return Scaffold(
      appBar: AppBar(
        backgroundColor: backgroundColor,
        surfaceTintColor: Colors.transparent,
        elevation: 0,
        scrolledUnderElevation: 0,
        title: Text(widget.title ?? '视频播放'),
      ),
      body: Builder(
        builder: (context) {
          if (widget.mediaItems.isEmpty) {
            return const Center(child: Text('没有可播放的媒体'));
          }

          return SafeArea(
            child: Column(
              children: [
                ?mediaSelector,
                Expanded(child: _buildBodyContent(controller)),
              ],
            ),
          );
        },
      ),
    );
  }

  Widget _buildBodyContent(VideoPlayerController? controller) {
    if (_loadFailed) {
      return Center(
        key: const ValueKey('rss-native-video-player-error'),
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text('无法加载媒体', style: Theme.of(context).textTheme.titleMedium),
              const SizedBox(height: 8),
              const Text('链接可能已失效，或此设备不支持该格式。', textAlign: TextAlign.center),
              const SizedBox(height: 12),
              Wrap(
                alignment: WrapAlignment.center,
                spacing: 8,
                runSpacing: 8,
                children: [
                  OutlinedButton(
                    onPressed: _initializePlayer,
                    child: const Text('重试'),
                  ),
                  if (widget.onOpenFallback != null) _buildBrowserFallback(),
                ],
              ),
            ],
          ),
        ),
      );
    }

    if (controller == null || !controller.value.isInitialized) {
      return Center(
        key: const ValueKey('rss-native-video-player-loading'),
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const CircularProgressIndicator(),
              const SizedBox(height: 12),
              const Text('正在加载媒体…'),
              if (widget.onOpenFallback != null) ...[
                const SizedBox(height: 12),
                _buildBrowserFallback(),
              ],
            ],
          ),
        ),
      );
    }

    return Center(
      child: Column(
        children: [
          Expanded(
            child: Center(
              child: AspectRatio(
                key: const ValueKey('rss-native-video-player-ready'),
                aspectRatio: controller.value.aspectRatio,
                child: VideoPlayer(controller),
              ),
            ),
          ),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
            child: VideoProgressIndicator(
              controller,
              allowScrubbing: true,
              padding: const EdgeInsets.symmetric(vertical: 22),
            ),
          ),
          Padding(
            padding: const EdgeInsets.only(bottom: 16),
            child: IconButton(
              key: const ValueKey('rss-native-video-player-toggle'),
              tooltip: controller.value.isPlaying ? '暂停' : '播放',
              iconSize: 48,
              icon: Icon(
                controller.value.isPlaying
                    ? Icons.pause_circle_filled
                    : Icons.play_circle_fill,
              ),
              onPressed: () async {
                if (controller.value.isPlaying) {
                  await controller.pause();
                } else {
                  await controller.play();
                }
                if (mounted) setState(() {});
              },
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildBrowserFallback() => FilledButton.icon(
    onPressed: widget.onOpenFallback,
    icon: const Icon(Icons.open_in_new_rounded),
    label: Text(widget.fallbackLabel ?? '用浏览器打开'),
  );

  Widget _buildMediaSelector(BuildContext context, Color backgroundColor) {
    return Container(
      width: double.infinity,
      color: backgroundColor,
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 4),
      child: Wrap(
        spacing: 8,
        runSpacing: 8,
        children: List<Widget>.generate(widget.mediaItems.length, (index) {
          final media = widget.mediaItems[index];
          return ChoiceChip(
            label: Text(_mediaLabel(media, index)),
            selected: index == _selectedIndex,
            onSelected: index == _selectedIndex
                ? null
                : (_) {
                    _selectedIndex = index;
                    _initializePlayer();
                  },
          );
        }),
      ),
    );
  }

  String _mediaLabel(RssMediaItem media, int index) {
    if (media.label != null && media.label!.trim().isNotEmpty) {
      return media.label!.trim();
    }

    if (media.kind == RssMediaKind.audio) {
      return '音频 ${index + 1}';
    }

    if (media.url.contains('m3u8')) {
      return '流媒体 ${index + 1}';
    }

    if (media.kind == RssMediaKind.iframe) {
      return '嵌入 ${index + 1}';
    }

    return '媒体 ${index + 1}';
  }
}
