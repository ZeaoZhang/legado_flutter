import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:provider/provider.dart';
import 'package:legado_ios/models/book.dart';
import 'package:legado_ios/models/book_source.dart';
import 'package:legado_ios/models/book_type.dart';
import 'package:legado_ios/repositories/book_source_repository.dart';
import 'package:legado_ios/repositories/chapter_repository.dart';
import 'package:legado_ios/services/media/media_type_detector.dart' as media;
import 'package:legado_ios/utils/utils.dart';

/// 媒体阅读器路由页面
///
/// 负责检测媒体类型并重定向到对应的阅读器：
/// - 音频 (type=1) → AudioReaderPage
/// - 漫画/文本 (type=2/type=0) → ReaderPage（漫画由阅读器内部识别 <img> 渲染）
class MediaReaderPage extends StatefulWidget {
  /// 需要打开的书籍
  final Book book;
  final bool startReadAloud;

  const MediaReaderPage({
    super.key,
    required this.book,
    this.startReadAloud = false,
  });

  @override
  State<MediaReaderPage> createState() => _MediaReaderPageState();
}

class _MediaReaderPageState extends State<MediaReaderPage> {
  /// 错误信息
  String? _errorMessage;
  final media.MediaTypeDetector _mediaTypeDetector = media.MediaTypeDetector();

  @override
  void initState() {
    super.initState();
    // 延迟一帧执行，确保 context 可用
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _detectAndRedirect();
    });
  }

  /// 检测媒体类型并重定向到对应的阅读器
  Future<void> _detectAndRedirect() async {
    try {
      setState(() {
        _errorMessage = null;
      });

      if (BookType.isWebFile(widget.book.type, widget.book.origin)) {
        setState(() {
          _errorMessage = '文件型书籍不支持章节阅读，请返回书籍详情下载文件';
        });
        return;
      }

      // 根据 book.type 判断媒体类型
      final type = await _determineMediaType(widget.book);

      if (!mounted) return;

      // 根据类型重定向到对应的阅读器
      switch (type) {
        case media.MediaContentType.audio:
          _goToAudioReader();
          break;
        case media.MediaContentType.video:
          _goToVideoReader();
          break;
        case media.MediaContentType.text:
          _goToTextReader();
          break;
        case media.MediaContentType.unknown:
          // 未知类型默认使用文本阅读器
          AppLogger.instance.warning(
            '未知的媒体类型，使用文本阅读器: book.type=${widget.book.type}',
          );
          _goToTextReader();
          break;
      }
    } catch (e, stackTrace) {
      AppLogger.instance.error('检测媒体类型失败', e, stackTrace);
      if (mounted) {
        setState(() {
          _errorMessage = '检测媒体类型失败: ${e.toString()}';
        });
      }
    }
  }

  /// 根据 Book.type 判断媒体内容类型
  ///
  /// 对齐 legado：
  /// - 1 -> 音频
  /// - 2 -> 漫画/图片（走文本阅读器，内部按 <img> 渲染）
  /// - 0 -> 文本
  ///
  /// 项目扩展：文本分支尝试从章节链接探测音频类型。
  Future<media.MediaContentType> _determineMediaType(Book book) async {
    // 1. 优先使用书籍 type（兼容旧版位标记）进行基础分流
    if (BookType.isAudio(book.type)) {
      return media.MediaContentType.audio;
    }

    // 2. 兜底：历史数据可能把媒体类型写成文本，尝试根据书源类型纠正
    if (book.origin.isNotEmpty && book.origin != BookType.localTag) {
      try {
        final sourceRepo = context.read<BookSourceRepository>();
        final source = await sourceRepo.getBookSourceByUrl(book.origin);
        if (source != null) {
          if (_isStartBrowserDrivenVideoSource(source)) {
            AppLogger.instance.info(
              '检测到 startBrowser 视频源，直接使用视频阅读器: source=${source.bookSourceName}',
            );
            return media.MediaContentType.video;
          }

          if (BookType.isAudio(source.bookSourceType)) {
            AppLogger.instance.info(
              '检测到书籍类型纠正: book.type=${book.type}, sourceType=${source.bookSourceType} -> 音频',
            );
            return media.MediaContentType.audio;
          }
          if (BookType.isImage(source.bookSourceType)) {
            AppLogger.instance.info(
              '检测到书籍类型纠正: book.type=${book.type}, sourceType=${source.bookSourceType} -> 漫画',
            );
            return media.MediaContentType.text;
          }
        }
      } catch (e) {
        AppLogger.instance.warning('读取书源类型失败，继续使用章节探测兜底: $e');
      }
    }

    // 2.1 book.type 为图片时默认按漫画文本阅读。
    // 放在书源判定之后，确保 startBrowser 视频源可优先走视频阅读器。
    if (BookType.isImage(book.type)) {
      return media.MediaContentType.text;
    }

    // 3. 扩展能力：通过章节缓存链接探测音频
    final chapterDetectedType = await _detectMediaTypeFromChapterCache(book);
    if (chapterDetectedType != media.MediaContentType.unknown) {
      AppLogger.instance.info(
        '通过章节链接探测到媒体类型: ${chapterDetectedType.name}, book=${book.name}',
      );
      return chapterDetectedType;
    }

    if (BookType.isText(book.type)) {
      return media.MediaContentType.text;
    }

    AppLogger.instance.warning('未知的 book.type: ${book.type}');
    return media.MediaContentType.unknown;
  }

  /// 判断是否为 startBrowser 驱动的视频书源
  ///
  /// 这类规则点击章节后应直接进入播放器，不应进入正文阅读流程。
  bool _isStartBrowserDrivenVideoSource(BookSource source) {
    final contentRule =
        source.ruleContent?.content?.toString().toLowerCase() ?? '';
    if (contentRule.isEmpty) return false;

    return contentRule.contains('startbrowser(') ||
        contentRule.contains('startbrowserawait(');
  }

  /// 通过章节缓存链接扩展名探测媒体类型（无网络请求）
  Future<media.MediaContentType> _detectMediaTypeFromChapterCache(
    Book book,
  ) async {
    try {
      final chapterRepo = context.read<ChapterRepository>();
      final chapters = await chapterRepo.getChaptersByBookUrl(
        book.bookUrl,
        orderBy: 'index_num ASC',
      );
      if (chapters.isEmpty) {
        return media.MediaContentType.unknown;
      }

      var targetIndex = book.durChapterIndex;
      if (targetIndex < 0 || targetIndex >= chapters.length) {
        targetIndex = 0;
      }
      final chapter = chapters[targetIndex];

      final candidateUrls = <String>[
        if (chapter.resourceUrl != null && chapter.resourceUrl!.isNotEmpty)
          chapter.resourceUrl!,
        if (chapter.url.isNotEmpty) chapter.url,
      ];
      for (final url in candidateUrls) {
        final detected = _mediaTypeDetector.detectFromExtension(url);
        if (detected == media.MediaContentType.audio) {
          return detected;
        }
      }
    } catch (e) {
      AppLogger.instance.warning('通过章节缓存探测媒体类型失败: $e');
    }
    return media.MediaContentType.unknown;
  }

  /// 跳转到音频阅读器
  void _goToAudioReader() {
    AppLogger.instance.info('跳转到音频阅读器: ${widget.book.name}');
    context.pushReplacement(AppRouter.audioReader, extra: widget.book);
  }

  /// 跳转到视频阅读器
  void _goToVideoReader() {
    AppLogger.instance.info('跳转到视频阅读器: ${widget.book.name}');
    context.pushReplacement(AppRouter.videoReader, extra: widget.book);
  }

  /// 跳转到文本阅读器
  void _goToTextReader() {
    AppLogger.instance.info('跳转到文本/漫画阅读器: ${widget.book.name}');
    // 使用现有的阅读器路由（通过 extra 传递 Book，避免路径参数导致路由不匹配）
    context.pushReplacement(
      AppRouter.reading,
      extra: widget.startReadAloud
          ? {'book': widget.book, 'startReadAloud': true}
          : widget.book,
    );
  }

  /// 重试检测
  void _retry() {
    _detectAndRedirect();
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;

    // 显示错误界面
    if (_errorMessage != null) {
      return Scaffold(
        appBar: AppBar(title: const Text('加载失败'), leading: const BackButton()),
        body: Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(24),
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Icon(Icons.error_outline, size: 64, color: colorScheme.error),
                const SizedBox(height: 16),
                Text(
                  _errorMessage!,
                  textAlign: TextAlign.center,
                  style: theme.textTheme.bodyLarge?.copyWith(
                    color: colorScheme.onSurface,
                  ),
                ),
                const SizedBox(height: 24),
                Wrap(
                  alignment: WrapAlignment.center,
                  spacing: 16,
                  children: [
                    if (!BookType.isWebFile(
                      widget.book.type,
                      widget.book.origin,
                    )) ...[
                      ElevatedButton.icon(
                        onPressed: _retry,
                        icon: const Icon(Icons.refresh),
                        label: const Text('重试'),
                      ),
                    ],
                    TextButton(
                      onPressed: () => context.pop(),
                      child: const Text('返回'),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
      );
    }

    // 显示加载界面
    return Scaffold(
      body: Container(
        decoration: BoxDecoration(
          gradient: LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            colors: [colorScheme.surface, colorScheme.surfaceContainerHighest],
          ),
        ),
        child: Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(24),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                // 加载指示器
                SizedBox(
                  width: 64,
                  height: 64,
                  child: CircularProgressIndicator(
                    strokeWidth: 3,
                    valueColor: AlwaysStoppedAnimation<Color>(
                      colorScheme.primary,
                    ),
                  ),
                ),
                const SizedBox(height: 32),
                // 书籍信息
                Text(
                  widget.book.name,
                  style: theme.textTheme.titleLarge?.copyWith(
                    fontWeight: FontWeight.bold,
                    color: colorScheme.onSurface,
                  ),
                  textAlign: TextAlign.center,
                ),
                const SizedBox(height: 8),
                Text(
                  widget.book.author.isNotEmpty ? widget.book.author : '未知作者',
                  style: theme.textTheme.bodyMedium?.copyWith(
                    color: colorScheme.onSurfaceVariant,
                  ),
                ),
                const SizedBox(height: 24),
                // 加载提示
                Text(
                  '正在检测媒体类型…',
                  style: theme.textTheme.bodyLarge?.copyWith(
                    color: colorScheme.onSurfaceVariant,
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
