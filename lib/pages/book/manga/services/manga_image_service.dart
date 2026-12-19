import 'package:legado_ios/utils/logger.dart';
import 'dart:async';

import 'package:cached_network_image/cached_network_image.dart';
import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:legado_ios/pages/book/manga/entities/manga_chapter.dart';
import 'package:legado_ios/pages/book/manga/entities/manga_page.dart';

/// 漫画图片加载服务
class MangaImageService {
  MangaImageService({required this.dio});

  final Dio dio;

  /// 预加载的图片URL集合
  final Set<String> _preloadedUrls = <String>{};

  /// 预加载任务队列
  final Map<String, Future<void>> _preloadTasks = <String, Future<void>>{};

  /// 从章节内容中解析图片URL列表
  /// Android实现参考: ContentProcessor 处理图片URL
  Future<List<String>> parseImageUrls({
    required String content,
    required String bookUrl,
    required String chapterUrl,
  }) async {
    final List<String> imageUrls = <String>[];

    try {
      // 移除HTML标签，提取图片URL
      final RegExp imageRegex = RegExp(
        r'<img[^>]+src=["'
        "'"
        r'](.+?)["'
        "'"
        r']',
        caseSensitive: false,
      );

      final Iterable<RegExpMatch> matches = imageRegex.allMatches(content);

      for (final RegExpMatch match in matches) {
        final String? url = match.group(1);
        if (url != null && url.isNotEmpty) {
          imageUrls.add(_resolveUrl(url, chapterUrl));
        }
      }

      // 如果没有找到img标签，尝试按行分割
      if (imageUrls.isEmpty) {
        final List<String> lines = content.split('\n');
        for (final String line in lines) {
          final String trimmed = line.trim();
          if (trimmed.isNotEmpty && _isImageUrl(trimmed)) {
            imageUrls.add(_resolveUrl(trimmed, chapterUrl));
          }
        }
      }
    } catch (e) {
      AppLogger.instance.debug('Error parsing image URLs: $e');
    }

    return imageUrls;
  }

  /// 构建MangaChapter对象
  MangaChapter buildMangaChapter({
    required int chapterIndex,
    required int chapterSize,
    required String chapterName,
    required List<String> imageUrls,
  }) {
    final List<MangaPage> pages = <MangaPage>[];

    for (int i = 0; i < imageUrls.length; i++) {
      pages.add(
        MangaPage(
          chapterIndex: chapterIndex,
          chapterSize: chapterSize,
          imageUrl: imageUrls[i],
          index: i,
          imageCount: imageUrls.length,
          chapterName: chapterName,
        ),
      );
    }

    return MangaChapter(
      chapterIndex: chapterIndex,
      chapterName: chapterName,
      pages: pages,
      imageCount: imageUrls.length,
    );
  }

  /// 预加载图片
  /// 参考Android的RecyclerViewPreloader机制
  Future<void> preloadImage(String url) async {
    if (_preloadedUrls.contains(url)) {
      return;
    }

    // 如果已经有预加载任务，直接返回
    if (_preloadTasks.containsKey(url)) {
      return _preloadTasks[url]!;
    }

    final Future<void> task = _doPreload(url);
    _preloadTasks[url] = task;

    try {
      await task;
      _preloadedUrls.add(url);
    } finally {
      _preloadTasks.remove(url);
    }
  }

  Future<void> _doPreload(String url) async {
    try {
      // 使用CachedNetworkImage的预缓存功能
      await precacheImage(
        CachedNetworkImageProvider(url),
        WidgetsBinding.instance.rootElement!,
      );
    } catch (e) {
      AppLogger.instance.debug('Error preloading image $url: $e');
    }
  }

  /// 批量预加载图片
  Future<void> preloadImages(List<String> urls) async {
    final List<Future<void>> tasks = <Future<void>>[];

    for (final String url in urls) {
      tasks.add(preloadImage(url));
    }

    await Future.wait(tasks);
  }

  /// 预加载指定页面周围的图片
  Future<void> preloadAroundPage({
    required List<MangaPage> allPages,
    required int currentIndex,
    required int preloadCount,
  }) async {
    final int start = (currentIndex - preloadCount).clamp(0, allPages.length);
    final int end = (currentIndex + preloadCount + 1).clamp(0, allPages.length);

    final List<String> urlsToPreload = <String>[];

    for (int i = start; i < end; i++) {
      if (i != currentIndex) {
        urlsToPreload.add(allPages[i].imageUrl);
      }
    }

    await preloadImages(urlsToPreload);
  }

  /// 清除预加载缓存
  void clearPreloadCache() {
    _preloadedUrls.clear();
    _preloadTasks.clear();
  }

  /// 判断是否为图片URL
  bool _isImageUrl(String url) {
    final String lowerUrl = url.toLowerCase();
    return lowerUrl.startsWith('http://') ||
        lowerUrl.startsWith('https://') ||
        lowerUrl.endsWith('.jpg') ||
        lowerUrl.endsWith('.jpeg') ||
        lowerUrl.endsWith('.png') ||
        lowerUrl.endsWith('.gif') ||
        lowerUrl.endsWith('.webp');
  }

  /// 解析相对URL为绝对URL
  String _resolveUrl(String url, String baseUrl) {
    if (url.startsWith('http://') || url.startsWith('https://')) {
      return url;
    }

    try {
      final Uri base = Uri.parse(baseUrl);
      final Uri resolved = base.resolve(url);
      return resolved.toString();
    } catch (e) {
      AppLogger.instance.debug('Error resolving URL: $e');
      return url;
    }
  }

  /// 释放资源
  void dispose() {
    clearPreloadCache();
  }
}
