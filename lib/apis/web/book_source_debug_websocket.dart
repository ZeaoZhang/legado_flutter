import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'package:dio/dio.dart';
import 'package:legado_ios/apis/source/book_source_engine.dart';
import 'package:legado_ios/apis/web/utils/error_message_helper.dart';
import 'package:legado_ios/apis/web/utils/debug_session_manager.dart';
import 'package:legado_ios/apis/web/utils/debug_statistics.dart';
import 'package:legado_ios/models/book.dart';
import 'package:legado_ios/models/book_chapter.dart';
import 'package:legado_ios/models/book_source.dart';
import 'package:legado_ios/models/search_book.dart';
import 'package:legado_ios/repositories/book_source_repository.dart';
import 'package:legado_ios/utils/logger.dart';

/// 书源调试 WebSocket 处理器
///
/// 对标原版 Legado 的 BookSourceDebugWebSocket.kt
///
/// 功能：
/// - 接收调试请求：{"tag": "书源URL", "key": "搜索关键词或测试URL"}
/// - 智能识别测试模式（搜索/详情/发现/目录/正文）
/// - 实时推送调试日志
/// - 日志格式与原版保持一致
class BookSourceDebugWebSocket {
  final WebSocket webSocket;
  final BookSourceRepository _repository;
  final BookSourceEngine _engine;
  final DebugSessionManager _sessionManager = DebugSessionManager();

  /// 当前调试的书源 URL
  String? _currentSourceUrl;

  /// 调试开始时间
  DateTime? _startTime;

  /// 性能统计
  DebugStatistics? _statistics;

  /// 心跳定时器
  Timer? _heartbeatTimer;

  /// 取消令牌 - 用于取消正在执行的异步任务
  CancelToken? _cancelToken;

  /// 不打印的状态码（保持与原版一致）
  static const _notPrintStates = [10, 20, 30, 40];

  BookSourceDebugWebSocket(
    this.webSocket, {
    BookSourceRepository? repository,
    BookSourceEngine? engine,
  }) : _repository = repository ?? BookSourceRepository(),
       _engine = engine ?? BookSourceEngine() {
    _initialize();
  }

  /// 初始化 WebSocket 连接
  void _initialize() {
    AppLogger.instance.debug('[BookSourceDebugWebSocket] 客户端已连接');

    // 启动心跳检测（每 30 秒发送一次 ping）
    _startHeartbeat();

    // 监听客户端消息
    webSocket.listen(
      _handleMessage,
      onDone: _handleClose,
      onError: _handleError,
      cancelOnError: false,
    );
  }

  /// 启动心跳检测
  void _startHeartbeat() {
    _heartbeatTimer = Timer.periodic(const Duration(seconds: 30), (timer) {
      if (webSocket.readyState == WebSocket.open) {
        try {
          webSocket.add('ping');
        } catch (e) {
          AppLogger.instance.error('[BookSourceDebugWebSocket] 心跳发送失败: $e');
          timer.cancel();
        }
      } else {
        timer.cancel();
      }
    });
  }

  /// 处理客户端消息
  Future<void> _handleMessage(dynamic data) async {
    try {
      final message = jsonDecode(data as String) as Map<String, dynamic>;
      final tag = message['tag'] as String?;
      final key = message['key'] as String?;

      if (tag == null || tag.isEmpty) {
        _sendLog(-1, '书源 URL 不能为空');
        _close();
        return;
      }

      if (key == null || key.isEmpty) {
        _sendLog(-1, '测试关键词不能为空');
        _close();
        return;
      }

      // 查找书源
      final bookSource = await _repository.getBookSourceByUrl(tag);
      if (bookSource == null) {
        _sendLog(-1, '书源不存在: $tag');
        _close();
        return;
      }

      // 注册会话
      try {
        _sessionManager.registerBookSourceSession(tag, webSocket);
        _currentSourceUrl = tag;
      } catch (e) {
        _sendLog(-1, e.toString());
        _close();
        return;
      }

      // 开始调试
      await _startDebug(bookSource, key);
    } catch (e) {
      AppLogger.instance.error('[BookSourceDebugWebSocket] 消息处理失败: $e');
      _sendLog(-1, '消息格式错误: ${e.toString()}');
      _close();
    }
  }

  /// 开始调试流程
  Future<void> _startDebug(BookSource bookSource, String key) async {
    _startTime = DateTime.now();
    _statistics = DebugStatistics(startTime: _startTime);

    // 创建新的取消令牌
    _cancelToken = CancelToken();

    try {
      // 智能识别测试模式
      if (_isAbsUrl(key)) {
        // 详情页测试：直接URL
        _sendLog(1, '⇒开始访问详情页:$key');
        final book = Book(
          name: '调试书籍',
          bookUrl: key,
          origin: bookSource.bookSourceUrl,
        );
        await _debugBookInfo(bookSource, book);
      } else if (key.contains('::')) {
        // 发现页测试：分类::URL
        final url = key.substring(key.indexOf('::') + 2);
        _sendLog(1, '⇒开始访问发现页:$url');
        await _debugExplore(bookSource, url);
      } else if (key.startsWith('++')) {
        // 目录页测试：++URL
        final url = key.substring(2);
        _sendLog(1, '⇒开始访问目录页:$url');
        final book = Book(
          name: '调试书籍',
          bookUrl: url,
          tocUrl: url,
          origin: bookSource.bookSourceUrl,
        );
        await _debugToc(bookSource, book);
      } else if (key.startsWith('--')) {
        // 正文页测试：--URL
        final url = key.substring(2);
        _sendLog(1, '⇒开始访问正文页:$url');
        final book = Book(
          name: '调试书籍',
          bookUrl: '',
          origin: bookSource.bookSourceUrl,
        );
        final chapter = BookChapter(
          bookUrl: '',
          title: '调试章节',
          url: url,
          index: 0,
        );
        await _debugContent(bookSource, book, chapter, null);
      } else {
        // 普通搜索
        _sendLog(1, '⇒开始搜索关键字:$key');
        await _debugSearch(bookSource, key);
      }
    } catch (e) {
      AppLogger.instance.error('[BookSourceDebugWebSocket] 调试失败: $e');
      _sendLog(-1, '调试失败: ${e.toString()}');
    }
  }

  /// 判断是否为绝对URL
  bool _isAbsUrl(String url) {
    return url.startsWith('http://') || url.startsWith('https://');
  }

  /// 将 SearchBook 转换为 Book 对象
  Book _searchBookToBook(SearchBook searchBook) {
    return Book(
      name: searchBook.name,
      author: searchBook.author,
      bookUrl: searchBook.bookUrl,
      origin: searchBook.origin,
      originName: searchBook.originName,
      coverUrl: searchBook.coverUrl,
      intro: searchBook.intro,
      kind: searchBook.kind,
      latestChapterTitle: searchBook.latestChapterTitle,
      tocUrl: searchBook.tocUrl ?? '',
      wordCount: searchBook.wordCount,
      type: searchBook.type,
    );
  }

  /// 调试搜索功能
  Future<void> _debugSearch(BookSource bookSource, String keyword) async {
    _sendLog(1, '︾开始解析搜索页');
    final stepStart = DateTime.now();

    try {
      _sendLog(1, '搜索关键词: $keyword');
      _sendLog(1, '书源: ${bookSource.bookSourceName}');

      // 调用真实的书源搜索引擎
      final results = await _engine
          .searchBooks(bookSource, keyword, page: 1, cancelToken: _cancelToken)
          .timeout(
            const Duration(seconds: 30),
            onTimeout: () {
              _sendLog(-1, '搜索超时（30秒）');
              return [];
            },
          );

      // 记录搜索耗时
      _statistics?.searchTime = DateTime.now()
          .difference(stepStart)
          .inMilliseconds;
      _statistics?.searchResultCount = results.length;
      _statistics?.networkRequests++;

      if (results.isEmpty) {
        _sendLog(-1, '︽未获取到书籍');
        _printStatistics();
        return;
      }

      _sendLog(1, '︽搜索页解析完成');
      _sendLog(1, '找到 ${results.length} 本书籍');
      _sendLog(1, '耗时: ${_statistics?.searchTime}ms');
      _sendLog(1, '', showTime: false);

      // 显示第一本书的信息
      final firstBook = results.first;
      _sendLog(1, '书名: ${firstBook.name}');
      _sendLog(1, '作者: ${firstBook.author}');
      _sendLog(1, '书籍URL: ${firstBook.bookUrl}');

      // 继续测试详情页
      _sendLog(1, '', showTime: false);
      await _debugBookInfo(bookSource, _searchBookToBook(firstBook));
    } catch (e) {
      final friendlyMessage = ErrorMessageHelper.getReadableError(e);
      final suggestion = ErrorMessageHelper.getDebugSuggestion(e);

      _sendLog(-1, '搜索失败: $friendlyMessage');
      if (suggestion.isNotEmpty) {
        _sendLog(1, suggestion);
      }
    }
  }

  /// 调试详情页
  Future<void> _debugBookInfo(BookSource bookSource, Book book) async {
    _sendLog(1, '︾开始解析详情页');

    try {
      // 如果已经有目录URL，跳过详情页
      if (book.tocUrl.isNotEmpty) {
        _sendLog(1, '≡已获取目录链接,跳过详情页');
        _sendLog(1, '', showTime: false);
        await _debugToc(bookSource, book);
        return;
      }

      // 调用真实的详情页解析
      final detailedBook = await _engine
          .getBookInfo(bookSource, book.bookUrl)
          .timeout(
            const Duration(seconds: 30),
            onTimeout: () {
              _sendLog(-1, '详情页解析超时（30秒）');
              throw TimeoutException('获取详情超时');
            },
          );

      _sendLog(1, '︽详情页解析完成');
      _sendLog(1, '书名: ${detailedBook.name}');
      _sendLog(1, '作者: ${detailedBook.author}');
      _sendLog(1, '分类: ${detailedBook.kind ?? "未知"}');
      _sendLog(1, '最新章节: ${detailedBook.latestChapterTitle ?? "未知"}');
      _sendLog(1, '', showTime: false);

      // 继续测试目录
      await _debugToc(bookSource, detailedBook);
    } catch (e) {
      final friendlyMessage = ErrorMessageHelper.getReadableError(e);
      final suggestion = ErrorMessageHelper.getDebugSuggestion(e);

      _sendLog(-1, '详情页解析失败: $friendlyMessage');
      if (suggestion.isNotEmpty) {
        _sendLog(1, suggestion);
      }
    }
  }

  /// 调试目录页
  Future<void> _debugToc(BookSource bookSource, Book book) async {
    _sendLog(1, '︾开始解析目录页');
    final stepStart = DateTime.now();

    try {
      // 调用真实的目录解析
      final chapters = await _engine
          .getBookChapters(bookSource, book)
          .timeout(
            const Duration(seconds: 30),
            onTimeout: () {
              _sendLog(-1, '目录解析超时（30秒）');
              return <BookChapter>[];
            },
          );

      // 记录目录耗时
      _statistics?.tocTime = DateTime.now()
          .difference(stepStart)
          .inMilliseconds;
      _statistics?.chapterCount = chapters.length;
      _statistics?.networkRequests++;

      if (chapters.isEmpty) {
        _sendLog(-1, '︽目录页解析完成，但没有章节');
        _printStatistics();
        return;
      }

      _sendLog(1, '︽目录页解析完成');
      _sendLog(1, '章节总数: ${chapters.length}');
      _sendLog(1, '耗时: ${_statistics?.tocTime}ms');
      _sendLog(1, '', showTime: false);

      // 过滤掉卷标，找到第一个真实章节
      final realChapters = chapters
          .where((c) => !(c.isVolume && c.url.startsWith(c.title)))
          .toList();

      if (realChapters.isEmpty) {
        _sendLog(1, '≡没有正文章节');
        _sendLog(1000, '调试完成');
        return;
      }

      // 显示第一章信息
      final firstChapter = realChapters.first;
      _sendLog(1, '第一章: ${firstChapter.title}');
      _sendLog(1, '章节URL: ${firstChapter.url}');

      // 继续测试正文
      _sendLog(1, '', showTime: false);
      final nextChapterUrl = realChapters.length > 1
          ? realChapters[1].url
          : firstChapter.url;
      await _debugContent(bookSource, book, firstChapter, nextChapterUrl);
    } catch (e) {
      final friendlyMessage = ErrorMessageHelper.getReadableError(e);
      _sendLog(-1, '目录页解析失败: $friendlyMessage');
    }
  }

  /// 调试正文页
  Future<void> _debugContent(
    BookSource bookSource,
    Book book,
    BookChapter chapter,
    String? nextChapterUrl,
  ) async {
    _sendLog(1, '︾开始解析正文页');
    final stepStart = DateTime.now();

    try {
      // 调用真实的正文解析
      final content = await _engine
          .getChapterContent(
            bookSource,
            chapter,
            book: book,
            nextChapterUrl: nextChapterUrl,
          )
          .timeout(
            const Duration(seconds: 30),
            onTimeout: () {
              _sendLog(-1, '正文解析超时（30秒）');
              return '';
            },
          );

      // 记录正文耗时
      _statistics?.contentTime = DateTime.now()
          .difference(stepStart)
          .inMilliseconds;
      _statistics?.contentLength = content.length;
      _statistics?.networkRequests++;

      if (content.isEmpty) {
        _sendLog(-1, '︽正文页解析完成，但内容为空');
        _printStatistics();
        return;
      }

      _sendLog(1, '︽正文页解析完成');
      final previewLength = content.length > 100 ? 100 : content.length;
      _sendLog(1, '内容长度: ${content.length} 字');
      _sendLog(1, '耗时: ${_statistics?.contentTime}ms');
      _sendLog(1, '内容预览: ${content.substring(0, previewLength)}...');
      _sendLog(1000, '调试完成');
    } catch (e) {
      final friendlyMessage = ErrorMessageHelper.getReadableError(e);
      _sendLog(-1, '正文页解析失败: $friendlyMessage');
    }
  }

  /// 调试发现页
  Future<void> _debugExplore(BookSource bookSource, String exploreUrl) async {
    _sendLog(1, '︾开始解析发现页');

    try {
      _sendLog(1, '发现页URL: $exploreUrl');

      // 调用真实的发现页解析
      final results = await _engine
          .exploreBooks(
            bookSource,
            exploreUrl,
            page: 1,
            cancelToken: _cancelToken,
          )
          .timeout(
            const Duration(seconds: 30),
            onTimeout: () {
              _sendLog(-1, '发现页解析超时（30秒）');
              return [];
            },
          );

      if (results.isEmpty) {
        _sendLog(-1, '︽未获取到书籍');
        return;
      }

      _sendLog(1, '︽发现页解析完成');
      _sendLog(1, '找到 ${results.length} 本书籍');
      _sendLog(1, '', showTime: false);

      // 显示第一本书的信息
      final firstBook = results.first;
      _sendLog(1, '书名: ${firstBook.name}');
      _sendLog(1, '作者: ${firstBook.author}');

      // 继续测试详情页
      _sendLog(1, '', showTime: false);
      await _debugBookInfo(bookSource, _searchBookToBook(firstBook));
    } catch (e) {
      final friendlyMessage = ErrorMessageHelper.getReadableError(e);
      _sendLog(-1, '发现页解析失败: $friendlyMessage');
    }
  }

  /// 发送调试日志
  void _sendLog(int state, String message, {bool showTime = true}) {
    // 过滤不打印的状态
    if (_notPrintStates.contains(state)) {
      return;
    }

    String formattedMessage = message;

    // 添加时间戳
    if (showTime && _startTime != null) {
      final elapsed = DateTime.now().difference(_startTime!);
      final minutes = elapsed.inMinutes.toString().padLeft(2, '0');
      final seconds = (elapsed.inSeconds % 60).toString().padLeft(2, '0');
      final millis = (elapsed.inMilliseconds % 1000).toString().padLeft(3, '0');
      formattedMessage = '[$minutes:$seconds.$millis] $message';
    }

    // 发送到客户端
    try {
      if (webSocket.readyState == WebSocket.open) {
        webSocket.add(formattedMessage);

        // 如果是结束状态，打印统计信息并关闭连接
        if (state == -1 || state == 1000) {
          _printStatistics();
          Future.delayed(const Duration(milliseconds: 100), _close);
        }
      }
    } catch (e) {
      AppLogger.instance.error('[BookSourceDebugWebSocket] 发送日志失败: $e');
    }
  }

  /// 打印性能统计报告
  void _printStatistics() {
    if (_statistics == null) return;

    _statistics!.markEnd();
    final report = _statistics!.generateReport();

    // 逐行发送统计报告
    for (final line in report.split('\n')) {
      if (line.isNotEmpty) {
        _sendLog(1, line, showTime: false);
      }
    }
  }

  /// 处理连接关闭
  void _handleClose() {
    AppLogger.instance.debug('[BookSourceDebugWebSocket] 连接已关闭');
    _cleanup();
  }

  /// 处理错误
  void _handleError(dynamic error) {
    AppLogger.instance.error('[BookSourceDebugWebSocket] 连接错误: $error');
    _cleanup();
  }

  /// 主动关闭连接
  void _close() {
    try {
      if (webSocket.readyState == WebSocket.open) {
        webSocket.close(WebSocketStatus.normalClosure, '调试结束');
      }
    } catch (e) {
      AppLogger.instance.error('[BookSourceDebugWebSocket] 关闭连接失败: $e');
    } finally {
      _cleanup();
    }
  }

  /// 清理资源
  void _cleanup() {
    _heartbeatTimer?.cancel();
    _heartbeatTimer = null;

    // 取消所有正在执行的异步任务
    if (_cancelToken != null && !_cancelToken!.isCancelled) {
      _cancelToken!.cancel('调试会话已关闭');
    }
    _cancelToken = null;

    // 从会话管理器中注销
    if (_currentSourceUrl != null) {
      _sessionManager.unregisterBookSourceSession(_currentSourceUrl!);
    }

    AppLogger.instance.debug('[BookSourceDebugWebSocket] 资源已清理');
  }
}
