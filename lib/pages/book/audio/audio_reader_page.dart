import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'package:legado_ios/repositories/chapter_repository.dart'
    as chapter_repo;
import 'package:legado_ios/models/book.dart';
import 'package:legado_ios/providers/audio_player_provider.dart';
import 'package:legado_ios/repositories/book_repository.dart';
import 'package:legado_ios/repositories/book_source_repository.dart';
import 'package:legado_ios/services/book_source_service.dart';
import 'package:legado_ios/pages/book/audio/audio_play_state.dart';
import 'package:legado_ios/pages/book/audio/widgets/audio_chapter_list.dart';
import 'package:legado_ios/pages/book/audio/widgets/audio_player_controls.dart';
import 'package:legado_ios/pages/book/audio/widgets/audio_progress_bar.dart';
import 'package:legado_ios/pages/book/audio/widgets/audio_speed_selector.dart';
import 'package:legado_ios/pages/book/audio/widgets/audio_timer_dialog.dart';
import 'package:legado_ios/utils/app_router.dart';

/// 音频阅读页面
class AudioReaderPage extends StatefulWidget {
  final Book book;

  const AudioReaderPage({super.key, required this.book});

  @override
  State<AudioReaderPage> createState() => _AudioReaderPageState();
}

class _AudioReaderPageState extends State<AudioReaderPage> {
  late AudioPlayerProvider _provider;

  @override
  void initState() {
    super.initState();

    // 初始化 Provider
    _provider = AudioPlayerProvider(
      bookRepository: context.read<BookRepository>(),
      bookSourceRepository: context.read<BookSourceRepository>(),
      bookSourceService: context.read<BookSourceService>(),
      chapterRepository: context.read<chapter_repo.ChapterRepository>(),
    );

    // 加载并播放
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _provider.loadAndPlay(widget.book.bookUrl, fallbackBook: widget.book);
    });
  }

  @override
  void dispose() {
    _provider.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return ChangeNotifierProvider<AudioPlayerProvider>.value(
      value: _provider,
      child: Consumer<AudioPlayerProvider>(
        builder: (context, provider, child) {
          return Scaffold(
            appBar: _buildAppBar(context, provider),
            body: _buildBody(context, provider),
          );
        },
      ),
    );
  }

  /// 构建 AppBar
  PreferredSizeWidget _buildAppBar(
    BuildContext context,
    AudioPlayerProvider provider,
  ) {
    return AppBar(
      leading: IconButton(
        icon: const Icon(Icons.arrow_back),
        onPressed: () => _handleBack(context),
        tooltip: '返回',
      ),
      title: Text(
        provider.book?.name ?? '音频播放',
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
      ),
      actions: [
        // 章节列表
        const AudioChapterListButton(),

        // 定时关闭
        const AudioTimerButton(),

        // 更多菜单
        PopupMenuButton<String>(
          tooltip: '更多操作',
          onSelected: (value) => _handleMenuAction(context, provider, value),
          itemBuilder: (context) => [
            const PopupMenuItem(
              value: 'play_mode',
              child: Row(
                children: [
                  Icon(Icons.repeat),
                  SizedBox(width: 8),
                  Text('播放模式'),
                ],
              ),
            ),
            const PopupMenuItem(
              value: 'change_source',
              child: Row(
                children: [
                  Icon(Icons.swap_horiz),
                  SizedBox(width: 8),
                  Text('更换书源'),
                ],
              ),
            ),
            const PopupMenuItem(
              value: 'book_info',
              child: Row(
                children: [
                  Icon(Icons.info_outline),
                  SizedBox(width: 8),
                  Text('书籍详情'),
                ],
              ),
            ),
          ],
        ),
      ],
    );
  }

  /// 构建主体内容
  Widget _buildBody(BuildContext context, AudioPlayerProvider provider) {
    if (provider.isLoading && provider.book == null) {
      return const Center(child: CircularProgressIndicator());
    }

    if (provider.errorMessage != null && provider.book == null) {
      return Center(
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Icon(
              Icons.error_outline,
              size: 64,
              color: Theme.of(context).colorScheme.error,
            ),
            const SizedBox(height: 16),
            Text(
              provider.errorMessage!,
              style: Theme.of(context).textTheme.bodyLarge,
              textAlign: TextAlign.center,
            ),
            const SizedBox(height: 16),
            ElevatedButton.icon(
              onPressed: () => provider.loadAndPlay(
                widget.book.bookUrl,
                fallbackBook: widget.book,
              ),
              icon: const Icon(Icons.refresh),
              label: const Text('重试'),
            ),
          ],
        ),
      );
    }

    final details = Column(
      children: [
        const SizedBox(height: 32),
        _buildCover(context, provider),
        const SizedBox(height: 24),
        _buildBookInfo(context, provider),
        const SizedBox(height: 24),
        _buildChapterInfo(context, provider),
        const SizedBox(height: 32),
      ],
    );
    final controls = _buildPlaybackControls(context, provider);
    return LayoutBuilder(
      builder: (context, constraints) {
        if (constraints.maxHeight < 420 ||
            MediaQuery.textScalerOf(context).scale(14) > 24) {
          return ListView(children: [details, controls]);
        }
        return Column(
          children: [
            Expanded(child: SingleChildScrollView(child: details)),
            controls,
          ],
        );
      },
    );
  }

  /// 构建封面
  Widget _buildCover(BuildContext context, AudioPlayerProvider provider) {
    final coverUrl = provider.book?.customCoverUrl ?? provider.book?.coverUrl;
    final screenWidth = MediaQuery.sizeOf(context).width;
    final coverSize = (screenWidth - 48).clamp(180.0, 240.0);

    return SizedBox(
      width: coverSize,
      height: coverSize,
      child: Container(
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(16),
          boxShadow: [
            BoxShadow(
              color: Colors.black.withValues(alpha: 0.2),
              blurRadius: 16,
              offset: const Offset(0, 8),
            ),
          ],
        ),
        child: ClipRRect(
          borderRadius: BorderRadius.circular(16),
          child: coverUrl != null && coverUrl.isNotEmpty
              ? CachedNetworkImage(
                  imageUrl: coverUrl,
                  fit: BoxFit.cover,
                  placeholder: (context, url) => Container(
                    color: Theme.of(
                      context,
                    ).colorScheme.surfaceContainerHighest,
                    child: const Center(child: CircularProgressIndicator()),
                  ),
                  errorWidget: (context, url, error) => Container(
                    color: Theme.of(
                      context,
                    ).colorScheme.surfaceContainerHighest,
                    child: const Icon(Icons.headset, size: 80),
                  ),
                )
              : Container(
                  color: Theme.of(context).colorScheme.surfaceContainerHighest,
                  child: const Icon(Icons.headset, size: 80),
                ),
        ),
      ),
    );
  }

  /// 构建书籍信息
  Widget _buildBookInfo(BuildContext context, AudioPlayerProvider provider) {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 24),
      child: Column(
        children: [
          Text(
            provider.book?.name ?? '',
            style: Theme.of(
              context,
            ).textTheme.headlineSmall?.copyWith(fontWeight: FontWeight.bold),
            textAlign: TextAlign.center,
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
          ),
          const SizedBox(height: 8),
          Text(
            provider.book?.author ?? '',
            style: Theme.of(context).textTheme.bodyLarge?.copyWith(
              color: Theme.of(context).colorScheme.onSurfaceVariant,
            ),
            textAlign: TextAlign.center,
          ),
        ],
      ),
    );
  }

  /// 构建章节信息
  Widget _buildChapterInfo(BuildContext context, AudioPlayerProvider provider) {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 24),
      child: Column(
        children: [
          Text(
            provider.currentChapter?.title ?? '加载中...',
            style: Theme.of(
              context,
            ).textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w500),
            textAlign: TextAlign.center,
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
          ),
          if (provider.chapters.isNotEmpty)
            Padding(
              padding: const EdgeInsets.only(top: 4),
              child: Text(
                '${provider.currentChapterIndex + 1} / ${provider.chapters.length}',
                style: Theme.of(context).textTheme.bodySmall?.copyWith(
                  color: Theme.of(context).colorScheme.onSurfaceVariant,
                ),
              ),
            ),
        ],
      ),
    );
  }

  /// 构建播放控制区域
  Widget _buildPlaybackControls(
    BuildContext context,
    AudioPlayerProvider provider,
  ) {
    return Container(
      decoration: BoxDecoration(
        color: Theme.of(context).colorScheme.surface,
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.1),
            blurRadius: 8,
            offset: const Offset(0, -2),
          ),
        ],
      ),
      child: SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            // 进度条
            const AudioProgressBar(),

            const SizedBox(height: 8),

            // 播放控制按钮和播放模式、倍速
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16),
              child: LayoutBuilder(
                builder: (context, constraints) {
                  final playModeButton = IconButton(
                    icon: Icon(_getPlayModeIcon(provider.playMode)),
                    onPressed: () => provider.togglePlayMode(),
                    tooltip: '切换播放模式，当前${provider.playMode.displayName}',
                  );

                  if (constraints.maxWidth < 400 ||
                      MediaQuery.textScalerOf(context).scale(14) > 18) {
                    return Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        const SizedBox(
                          width: double.infinity,
                          child: AudioPlayerControls(),
                        ),
                        const SizedBox(height: 8),
                        Wrap(
                          alignment: WrapAlignment.spaceBetween,
                          crossAxisAlignment: WrapCrossAlignment.center,
                          spacing: 16,
                          children: [
                            playModeButton,
                            const AudioSpeedSelector(),
                          ],
                        ),
                      ],
                    );
                  }

                  return Row(
                    children: [
                      playModeButton,
                      const SizedBox(width: 8),
                      const Expanded(child: AudioPlayerControls()),
                      const SizedBox(width: 8),
                      const AudioSpeedSelector(),
                    ],
                  );
                },
              ),
            ),

            const SizedBox(height: 8),
          ],
        ),
      ),
    );
  }

  /// 获取播放模式图标
  IconData _getPlayModeIcon(AudioPlayMode mode) {
    switch (mode) {
      case AudioPlayMode.listEndStop:
        return Icons.playlist_play;
      case AudioPlayMode.singleLoop:
        return Icons.repeat_one;
      case AudioPlayMode.random:
        return Icons.shuffle;
      case AudioPlayMode.listLoop:
        return Icons.repeat;
    }
  }

  /// 处理菜单操作
  void _handleMenuAction(
    BuildContext context,
    AudioPlayerProvider provider,
    String action,
  ) {
    switch (action) {
      case 'play_mode':
        provider.togglePlayMode();
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('播放模式: ${provider.playMode.displayName}'),
            duration: const Duration(seconds: 1),
          ),
        );
        break;
      case 'change_source':
        _openChangeSource(context, provider);
        break;
      case 'book_info':
        _openBookInfo(context, provider.book);
        break;
    }
  }

  void _openChangeSource(BuildContext context, AudioPlayerProvider provider) {
    final currentBook = provider.book ?? widget.book;
    context.pushToChangeSource(currentBook).then((newBook) async {
      if (newBook != null && context.mounted) {
        // 重新加载音频章节与播放状态
        await provider.loadAndPlay(newBook.bookUrl, fallbackBook: newBook);
        if (!context.mounted) return;
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(const SnackBar(content: Text('书源已更换，已重新加载音频章节')));
      }
    });
  }

  void _openBookInfo(BuildContext context, Book? book) {
    final targetBook = book ?? widget.book;
    context.goToBookInfo(targetBook);
  }

  /// 统一返回处理：优先返回上一页，无法返回时回到首页
  void _handleBack(BuildContext context) {
    if (Navigator.of(context).canPop()) {
      Navigator.of(context).pop();
      return;
    }
    context.goHome();
  }
}
