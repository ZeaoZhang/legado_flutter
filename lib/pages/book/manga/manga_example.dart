// ignore_for_file: unused_local_variable

import 'package:legado_ios/utils/logger.dart';
import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:legado_ios/pages/book/manga/manga_exports.dart';
import 'package:provider/provider.dart';

/// 漫画阅读器使用示例
/// 展示如何集成和使用漫画阅读功能

/// 示例1: 基础集成
class MangaReaderExample extends StatelessWidget {
  const MangaReaderExample({super.key});

  @override
  Widget build(BuildContext context) {
    // 创建图片服务
    final MangaImageService imageService = MangaImageService(dio: Dio());

    // 创建漫画Provider
    final MangaProvider mangaProvider = MangaProvider(
      imageService: imageService,
    );

    return ChangeNotifierProvider<MangaProvider>(
      create: (_) => mangaProvider,
      child: const MangaReaderPage(
        bookUrl: 'https://example.com/book/123',
        bookName: '示例漫画',
        totalChapterCount: 50,
        initialChapterIndex: 0,
        initialPageIndex: 0,
      ),
    );
  }
}

/// 示例2: 从书籍详情页跳转到漫画阅读器
class BookDetailToMangaExample extends StatelessWidget {
  const BookDetailToMangaExample({
    required this.bookUrl,
    required this.bookName,
    required this.totalChapters,
    super.key,
  });

  final String bookUrl;
  final String bookName;
  final int totalChapters;

  void _openMangaReader(BuildContext context) {
    // 创建图片服务
    final MangaImageService imageService = MangaImageService(dio: Dio());

    // 创建Provider
    final MangaProvider mangaProvider = MangaProvider(
      imageService: imageService,
    );

    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (BuildContext context) =>
            ChangeNotifierProvider<MangaProvider>(
              create: (_) => mangaProvider,
              child: MangaReaderPage(
                bookUrl: bookUrl,
                bookName: bookName,
                totalChapterCount: totalChapters,
                initialChapterIndex: 0,
              ),
            ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: Text(bookName)),
      body: Center(
        child: ElevatedButton(
          onPressed: () => _openMangaReader(context),
          child: const Text('开始阅读'),
        ),
      ),
    );
  }
}

/// 示例3: 手动加载章节内容
class ManualChapterLoadingExample extends StatefulWidget {
  const ManualChapterLoadingExample({super.key});

  @override
  State<ManualChapterLoadingExample> createState() =>
      _ManualChapterLoadingExampleState();
}

class _ManualChapterLoadingExampleState
    extends State<ManualChapterLoadingExample> {
  late MangaProvider _mangaProvider;

  @override
  void initState() {
    super.initState();
    _loadChapterData();
  }

  Future<void> _loadChapterData() async {
    // 模拟从服务器获取章节内容
    final String chapterContent = await _fetchChapterContent(0);

    // 加载到Provider
    await _mangaProvider.loadChapter(
      0,
      chapterName: '第1章',
      content: chapterContent,
    );
  }

  Future<String> _fetchChapterContent(int chapterIndex) async {
    // 这里应该调用实际的API
    // 返回包含图片URL的内容
    return '''
      <img src="https://example.com/manga/ch1/page1.jpg" />
      <img src="https://example.com/manga/ch1/page2.jpg" />
      <img src="https://example.com/manga/ch1/page3.jpg" />
    ''';
  }

  @override
  Widget build(BuildContext context) {
    return Container(); // 实际UI实现
  }
}

/// 示例4: 自定义配置
class CustomConfigExample extends StatelessWidget {
  const CustomConfigExample({super.key});

  Future<void> _updateMangaConfig() async {
    // 加载当前配置
    final MangaConfig currentConfig = await MangaConfig.load();

    // 创建新配置
    final MangaConfig newConfig = currentConfig.copyWith(
      direction: MangaDirection.horizontal,
      scaleMode: MangaScaleMode.fitWidth,
      preloadCount: 5,
      enableDoubleTapZoom: true,
      enablePinchZoom: true,
      disableClickScroll: false,
      showPageIndicator: true,
      showChapterName: true,
      showProgressRatio: true,
    );

    // 保存配置
    await newConfig.save();
  }

  @override
  Widget build(BuildContext context) {
    return ElevatedButton(
      onPressed: _updateMangaConfig,
      child: const Text('更新配置'),
    );
  }
}

/// 示例5: 监听阅读进度变化
class ProgressTrackingExample extends StatefulWidget {
  const ProgressTrackingExample({super.key});

  @override
  State<ProgressTrackingExample> createState() =>
      _ProgressTrackingExampleState();
}

class _ProgressTrackingExampleState extends State<ProgressTrackingExample> {
  @override
  Widget build(BuildContext context) {
    return Consumer<MangaProvider>(
      builder: (BuildContext context, MangaProvider provider, Widget? child) {
        // 监听进度变化
        final int currentChapter = provider.currentChapterIndex;
        final int currentPage = provider.currentPageIndex;

        // 保存到数据库或同步到云端
        _saveProgress(currentChapter, currentPage);

        return Text('当前: 第${currentChapter + 1}章 - 第${currentPage + 1}页');
      },
    );
  }

  void _saveProgress(int chapter, int page) {
    // 实现进度保存逻辑
    AppLogger.instance.debug('Progress saved: Chapter $chapter, Page $page');
  }
}

/// 示例6: 集成书源系统
class BookSourceIntegrationExample {
  // 假设的BookSource服务
  Future<List<String>> getChapterImages({
    required String bookUrl,
    required String chapterUrl,
  }) async {
    // 1. 从书源规则获取章节内容
    final String content = await _getChapterContent(chapterUrl);

    // 2. 使用MangaImageService解析图片URL
    final MangaImageService imageService = MangaImageService(dio: Dio());

    final List<String> imageUrls = await imageService.parseImageUrls(
      content: content,
      bookUrl: bookUrl,
      chapterUrl: chapterUrl,
    );

    return imageUrls;
  }

  Future<String> _getChapterContent(String chapterUrl) async {
    // 实际的书源解析逻辑
    return '';
  }
}

/// 示例7: 错误处理
class ErrorHandlingExample extends StatelessWidget {
  const ErrorHandlingExample({super.key});

  @override
  Widget build(BuildContext context) {
    return Consumer<MangaProvider>(
      builder: (BuildContext context, MangaProvider provider, Widget? child) {
        // 监听加载状态
        if (provider.loadingInfo.isError) {
          return Center(
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              children: <Widget>[
                const Icon(Icons.error, size: 48, color: Colors.red),
                const SizedBox(height: 16),
                Text(provider.loadingInfo.message),
                const SizedBox(height: 16),
                ElevatedButton(
                  onPressed: () {
                    // 重试加载
                    provider.loadChapter(
                      provider.currentChapterIndex,
                      chapterName: 'Chapter Name',
                      content: '',
                    );
                  },
                  child: const Text('重试'),
                ),
              ],
            ),
          );
        }

        return const SizedBox.shrink();
      },
    );
  }
}
