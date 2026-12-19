import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:legado_ios/services/rss/rss_video_extractor.dart';
import 'package:video_player/video_player.dart';

typedef RssMediaHeaders = Map<String, String> Function(Uri uri);

/// An article-owned player. Full screen moves the presentation, not playback.
class RssInlineVideoPlayer extends StatefulWidget {
  const RssInlineVideoPlayer({
    super.key,
    required this.videos,
    required this.onOpenExternal,
    this.poster,
    this.headersForMedia,
    this.showOriginalAction = true,
  }) : assert(videos.length > 0);

  final List<RssMediaItem> videos;
  final VoidCallback onOpenExternal;
  final Uri? poster;
  final RssMediaHeaders? headersForMedia;
  final bool showOriginalAction;

  @override
  State<RssInlineVideoPlayer> createState() => _RssInlineVideoPlayerState();
}

class _RssInlineVideoPlayerState extends State<RssInlineVideoPlayer> {
  final _playback = ValueNotifier<_Playback>(const _Playback());
  bool _fullScreen = false;

  Future<void> _start([int? index]) async {
    final previous = _playback.value;
    final selected = (index ?? previous.index).clamp(
      0,
      widget.videos.length - 1,
    );
    if (previous.loading && index == null) return;
    final uri = Uri.parse(widget.videos[selected].url);
    final controller = VideoPlayerController.networkUrl(
      uri,
      httpHeaders: widget.headersForMedia?.call(uri) ?? const {},
    );
    _playback.value = _Playback(
      index: selected,
      controller: controller,
      loading: true,
    );
    if (previous.controller != null) {
      unawaited(_release(previous.controller!));
    }

    try {
      await controller.initialize().timeout(const Duration(seconds: 15));
      if (!_owns(controller)) return;
      await controller.play();
      if (!_owns(controller)) return;
      if (controller.value.hasError) {
        _reportFailure(controller);
        return;
      }
      controller.addListener(() {
        if (controller.value.hasError) {
          scheduleMicrotask(() => _reportFailure(controller));
        }
      });
      _playback.value = _Playback(index: selected, controller: controller);
    } catch (_) {
      _reportFailure(controller);
    }
  }

  bool _owns(VideoPlayerController controller) =>
      mounted && identical(_playback.value.controller, controller);

  void _reportFailure(VideoPlayerController controller) {
    if (!_owns(controller)) return;
    _playback.value = _Playback(index: _playback.value.index, failed: true);
    unawaited(_release(controller));
  }

  Future<void> _release(VideoPlayerController controller) async {
    // A previous platform load must not block retry or article navigation.
    try {
      await controller.dispose();
    } catch (error) {
      debugPrint('[RSS] Inline video disposal failed: $error');
    }
  }

  Future<void> _expand() async {
    if (_fullScreen || _playback.value.controller == null) return;
    setState(() => _fullScreen = true);
    try {
      await Navigator.of(context, rootNavigator: true).push<void>(
        MaterialPageRoute(
          fullscreenDialog: true,
          builder: (context) {
            void close() => Navigator.of(context).pop();
            return CallbackShortcuts(
              bindings: {
                const SingleActivator(LogicalKeyboardKey.escape): close,
              },
              child: Focus(
                autofocus: true,
                child: Scaffold(
                  key: const ValueKey('rss-video-fullscreen'),
                  backgroundColor: Colors.black,
                  body: SafeArea(
                    child: Column(
                      children: [
                        Align(
                          alignment: AlignmentDirectional.centerEnd,
                          child: IconButton(
                            color: Colors.white,
                            tooltip: '退出全屏',
                            onPressed: close,
                            icon: const Icon(Icons.fullscreen_exit_rounded),
                          ),
                        ),
                        Expanded(child: _presentation(fullScreen: true)),
                      ],
                    ),
                  ),
                ),
              ),
            );
          },
        ),
      );
    } finally {
      if (mounted) setState(() => _fullScreen = false);
    }
  }

  @override
  void dispose() {
    final controller = _playback.value.controller;
    if (controller != null) unawaited(_release(controller));
    _playback.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(bottom: 18),
    child: _presentation(fullScreen: false),
  );

  Widget _presentation({required bool fullScreen}) =>
      ValueListenableBuilder<_Playback>(
        valueListenable: _playback,
        builder: (context, state, _) {
          final controller = state.controller;
          final ready = controller != null && !state.loading;
          final canRender = fullScreen || !_fullScreen;
          final screen = DecoratedBox(
            decoration: BoxDecoration(
              borderRadius: fullScreen ? null : BorderRadius.circular(14),
              color: Colors.black,
            ),
            child: Stack(
              fit: StackFit.expand,
              children: [
                if (ready && canRender)
                  Center(
                    child: AspectRatio(
                      aspectRatio: controller.value.aspectRatio,
                      child: VideoPlayer(controller),
                    ),
                  )
                else
                  RssVideoPoster(poster: widget.poster),
                if (!ready)
                  Center(
                    child: SingleChildScrollView(
                      padding: const EdgeInsets.all(8),
                      child: state.loading
                          ? const CircularProgressIndicator(color: Colors.white)
                          : state.failed
                          ? _failure()
                          : RssVideoWindowAction(
                              label: '应用内播放',
                              icon: Icons.play_arrow_rounded,
                              onPressed: _start,
                            ),
                    ),
                  ),
              ],
            ),
          );
          final visual = fullScreen
              ? Expanded(child: screen)
              : ClipRRect(
                  borderRadius: BorderRadius.circular(14),
                  child: AspectRatio(
                    key: const ValueKey('rss-inline-video-window'),
                    aspectRatio: 16 / 9,
                    child: screen,
                  ),
                );

          return Column(
            mainAxisSize: fullScreen ? MainAxisSize.max : MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              visual,
              if (ready)
                _RssTransport(
                  controller: controller,
                  fullScreen: fullScreen,
                  onExpand: _expand,
                ),
              if (!fullScreen && widget.videos.length > 1)
                Align(
                  alignment: AlignmentDirectional.centerStart,
                  child: PopupMenuButton<int>(
                    tooltip: '切换视频',
                    initialValue: state.index,
                    onSelected: (index) {
                      if (index != state.index) unawaited(_start(index));
                    },
                    itemBuilder: (_) => [
                      for (var i = 0; i < widget.videos.length; i++)
                        PopupMenuItem(
                          value: i,
                          child: Text(widget.videos[i].label ?? '视频 ${i + 1}'),
                        ),
                    ],
                    child: const Padding(
                      padding: EdgeInsets.all(10),
                      child: Text('切换视频'),
                    ),
                  ),
                ),
              if (!fullScreen && !state.failed && widget.showOriginalAction)
                Align(
                  alignment: AlignmentDirectional.centerStart,
                  child: TextButton.icon(
                    onPressed: _openExternal,
                    icon: const Icon(Icons.open_in_new_rounded),
                    label: const Text('打开原文'),
                  ),
                ),
            ],
          );
        },
      );

  void _openExternal() {
    final controller = _playback.value.controller;
    if (controller != null && controller.value.isPlaying) {
      unawaited(
        controller.pause().catchError((Object error) {
          debugPrint('[RSS] Video pause before opening browser failed: $error');
        }),
      );
    }
    widget.onOpenExternal();
  }

  Widget _failure() => Column(
    mainAxisSize: MainAxisSize.min,
    children: [
      const Text(
        '无法加载媒体',
        textAlign: TextAlign.center,
        style: TextStyle(color: Colors.white, fontWeight: FontWeight.w600),
      ),
      const SizedBox(height: 6),
      Wrap(
        alignment: WrapAlignment.center,
        spacing: 8,
        children: [
          TextButton(
            onPressed: _start,
            style: TextButton.styleFrom(foregroundColor: Colors.white),
            child: const Text('重试'),
          ),
          TextButton(
            onPressed: _openExternal,
            style: TextButton.styleFrom(foregroundColor: Colors.white),
            child: const Text('用浏览器打开原文'),
          ),
        ],
      ),
    ],
  );
}

class _Playback {
  const _Playback({
    this.index = 0,
    this.controller,
    this.loading = false,
    this.failed = false,
  });
  final int index;
  final VideoPlayerController? controller;
  final bool loading;
  final bool failed;
}

/// A poster fits the same video window even when only a platform page is known.
class RssVideoPoster extends StatelessWidget {
  const RssVideoPoster({super.key, this.poster});
  final Uri? poster;

  @override
  Widget build(BuildContext context) => Stack(
    fit: StackFit.expand,
    children: [
      const ColoredBox(color: Color(0xff18202a)),
      if (poster != null)
        Image.network(
          poster.toString(),
          fit: BoxFit.cover,
          excludeFromSemantics: true,
          errorBuilder: (_, _, _) => const SizedBox.shrink(),
        ),
      const DecoratedBox(
        decoration: BoxDecoration(
          gradient: LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            colors: [Color(0x30000000), Color(0x85000000)],
          ),
        ),
      ),
    ],
  );
}

class RssVideoWindowAction extends StatelessWidget {
  const RssVideoWindowAction({
    super.key,
    required this.label,
    required this.icon,
    required this.onPressed,
  });

  final String label;
  final IconData icon;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) => Column(
    mainAxisSize: MainAxisSize.min,
    children: [
      IconButton.filled(
        tooltip: label,
        onPressed: onPressed,
        style: IconButton.styleFrom(
          backgroundColor: Colors.white,
          foregroundColor: const Color(0xff161a20),
          minimumSize: const Size.square(48),
        ),
        iconSize: 28,
        icon: Icon(icon),
      ),
      const SizedBox(height: 6),
      GestureDetector(
        excludeFromSemantics: true,
        onTap: onPressed,
        child: Text(
          label,
          textAlign: TextAlign.center,
          style: const TextStyle(
            color: Colors.white,
            fontWeight: FontWeight.w600,
          ),
        ),
      ),
    ],
  );
}

class _RssTransport extends StatefulWidget {
  const _RssTransport({
    required this.controller,
    required this.fullScreen,
    required this.onExpand,
  });

  final VideoPlayerController controller;
  final bool fullScreen;
  final VoidCallback onExpand;

  @override
  State<_RssTransport> createState() => _RssTransportState();
}

class _RssTransportState extends State<_RssTransport> {
  double? _scrub;

  @override
  void didUpdateWidget(covariant _RssTransport oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.controller != oldWidget.controller) _scrub = null;
  }

  String _time(Duration duration) {
    final hours = duration.inHours;
    final minutes = (duration.inMinutes % 60).toString().padLeft(2, '0');
    final seconds = (duration.inSeconds % 60).toString().padLeft(2, '0');
    return hours == 0 ? '$minutes:$seconds' : '$hours:$minutes:$seconds';
  }

  Future<void> _seek(int targetMs) async {
    final controller = widget.controller;
    final duration = controller.value.duration.inMilliseconds;
    if (duration <= 0) return;
    try {
      await controller.seekTo(
        Duration(milliseconds: targetMs.clamp(0, duration)),
      );
    } catch (error) {
      debugPrint('[RSS] Video seek unavailable: $error');
      if (!mounted) return;
      ScaffoldMessenger.maybeOf(
        context,
      )?.showSnackBar(const SnackBar(content: Text('当前视频无法跳转到该进度')));
    }
  }

  Future<void> _toggle() async {
    final controller = widget.controller;
    try {
      if (controller.value.isPlaying) {
        await controller.pause();
      } else {
        await controller.play();
      }
    } catch (error) {
      debugPrint('[RSS] Video play/pause unavailable: $error');
    }
  }

  @override
  Widget build(BuildContext context) =>
      ValueListenableBuilder<VideoPlayerValue>(
        valueListenable: widget.controller,
        builder: (context, value, _) {
          final duration = value.duration.inMilliseconds;
          final seekable = duration > 0;
          final pos = seekable
              ? (_scrub ?? value.position.inMilliseconds.toDouble()).clamp(
                  0.0,
                  duration.toDouble(),
                )
              : 0.0;
          final color = widget.fullScreen
              ? Colors.white
              : Theme.of(context).colorScheme.onSurface;
          return Padding(
            padding: const EdgeInsets.symmetric(horizontal: 4),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                if (seekable) ...[
                  Slider(
                    key: const ValueKey('rss-video-progress'),
                    value: pos,
                    max: duration.toDouble(),
                    activeColor: widget.fullScreen ? Colors.white : null,
                    semanticFormatterCallback: (ms) =>
                        _time(Duration(milliseconds: ms.round())),
                    onChanged: (v) => setState(() => _scrub = v),
                    onChangeEnd: (v) async {
                      await _seek(v.round());
                      if (mounted && _scrub == v) setState(() => _scrub = null);
                    },
                  ),
                  Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 12),
                    child: Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        Flexible(
                          child: Text(
                            _time(Duration(milliseconds: pos.round())),
                            style: TextStyle(color: color),
                          ),
                        ),
                        Flexible(
                          child: Text(
                            _time(value.duration),
                            style: TextStyle(color: color),
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
                Wrap(
                  alignment: WrapAlignment.center,
                  children: [
                    if (seekable)
                      IconButton(
                        tooltip: '后退 10 秒',
                        color: color,
                        onPressed: () =>
                            _seek(value.position.inMilliseconds - 10000),
                        icon: const Icon(Icons.replay_10_rounded),
                      ),
                    IconButton(
                      tooltip: value.isPlaying ? '暂停' : '播放',
                      color: color,
                      onPressed: _toggle,
                      icon: Icon(
                        value.isPlaying
                            ? Icons.pause_rounded
                            : Icons.play_arrow_rounded,
                      ),
                    ),
                    if (seekable)
                      IconButton(
                        tooltip: '快进 10 秒',
                        color: color,
                        onPressed: () =>
                            _seek(value.position.inMilliseconds + 10000),
                        icon: const Icon(Icons.forward_10_rounded),
                      ),
                    if (!widget.fullScreen)
                      IconButton(
                        tooltip: '全屏',
                        color: color,
                        onPressed: widget.onExpand,
                        icon: const Icon(Icons.fullscreen_rounded),
                      ),
                  ],
                ),
              ],
            ),
          );
        },
      );
}
