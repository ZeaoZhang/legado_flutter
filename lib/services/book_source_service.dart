import 'dart:async';
import 'dart:typed_data';
import 'package:dio/dio.dart';
import 'package:legado_ios/models/book.dart';
import 'package:legado_ios/models/book_source.dart';
import 'package:legado_ios/models/book_chapter.dart';
import 'package:legado_ios/models/search_book.dart';
import 'package:legado_ios/models/search_book_result.dart';
import 'package:legado_ios/exceptions/book_source_exception.dart';
import 'package:legado_ios/exceptions/needs_login_exception.dart';
import 'package:legado_ios/repositories/book_source_repository.dart';
import 'package:legado_ios/apis/source/book_source_engine.dart';
import 'package:legado_ios/apis/source/book_source_request_context.dart';
import 'package:legado_ios/services/script/book_source_rule_analyzer.dart';
import 'package:legado_ios/services/source_evidence.dart';
import 'package:legado_ios/services/reading/pay_action_result.dart';
import 'package:legado_ios/services/network/adaptive_fetcher.dart';
import 'package:legado_ios/utils/logger.dart';
import 'package:legado_ios/utils/string_similarity.dart';
import 'package:legado_ios/utils/trial_book_url.dart';

/// Structured outcome type for a single source search.
enum BookSourceSearchOutcomeType {
  success,
  empty,
  failed,
  timedOut,
  cancelled,
  webViewUnavailable,
  ruleInvalid,
  needsLogin,
}

/// One structured failure outcome per source.
///
/// Carries a [traceId] for correlation, optional [searchId] for aggregation,
/// the enum [type], a sanitized [errorType], a sanitized [message],
/// [elapsedMs], source identity fields, and a [timestamp].
/// No plaintext keyword field — redaction is the caller's responsibility.
class BookSourceSearchFailure {
  final String traceId;
  final String? searchId;
  final BookSourceSearchOutcomeType type;
  final String errorType;
  final String message;
  final int elapsedMs;
  final String sourceName;
  final String sourceHost;

  /// URI host only — not the complete URL.
  final String sourceUrl;
  final DateTime timestamp;
  const BookSourceSearchFailure({
    required this.traceId,
    this.searchId,
    required this.type,
    required this.errorType,
    required this.message,
    required this.elapsedMs,
    required this.sourceName,
    required this.sourceUrl,
    required this.sourceHost,
    required this.timestamp,
  });
}

/// Canonical cancellation reasons that SHOULD be treated as expected
/// (no failure event, no error state).
const _expectedCancelReasons = <String>{
  'reset search view state',
  'user stopped search',
  'user paused search',
};

class BookSourceService {
  static Future<void> _variableStoreSaveQueue = Future<void>.value();

  /// Wait for saves already enqueued, without waiting for future requests.
  static Future<void> get pendingVariableSaves => _variableStoreSaveQueue;
  static final StreamController<BookSourceSearchFailure>
  _searchFailureController =
      StreamController<BookSourceSearchFailure>.broadcast(sync: true);

  final BookSourceRepository _bookSourceRepository;
  final BookSourceEngine _bookSourceEngine;
  final bool _awaitChapterContentTermination;

  static Stream<BookSourceSearchFailure> get searchFailures =>
      _searchFailureController.stream;

  static void reportSearchFailureForTesting(BookSourceSearchFailure failure) {
    _emitSearchFailure(failure);
  }

  BookSourceService(
    this._bookSourceRepository, {
    BookSourceEngine? bookSourceEngine,
    RuleAnalyzer? ruleAnalyzer,
    bool awaitChapterContentTermination = false,
  }) : _awaitChapterContentTermination = awaitChapterContentTermination,
       _bookSourceEngine =
           bookSourceEngine ?? BookSourceEngine(ruleAnalyzer: ruleAnalyzer);

  /// Search a single source for [name].
  ///
  /// [searchId] is copied into every outcome for aggregation.
  /// The [traceId] is taken from a per-request [BookSourceRequestContext].
  /// Externally supplied [requestId] is removed.
  Future<List<SearchBook>> searchBook(
    BookSource source,
    String name, {
    String? author,
    Duration timeout = const Duration(seconds: 30),
    CancelToken? cancelToken,
    int maxResults = 0,
    int page = 1,
    String? searchId,
  }) async {
    final startTime = DateTime.now();

    final requestContext = BookSourceRequestContext.create(
      variableStoreJson: source.variableStore,
      cancelToken: cancelToken,
      timeout: timeout,
      bookSourceUrl: source.bookSourceUrl,
      requestType: 'search',
    );

    try {
      final searchFuture = _bookSourceEngine.withRequestContext(
        requestContext,
        () => _bookSourceEngine.searchBooks(
          source,
          name,
          page: page,
          timeout: timeout,
          cancelToken: requestContext.cancelToken,
          maxResults: maxResults,
          requestContext: requestContext,
        ),
      );
      final results = await searchFuture.timeout(
        timeout,
        onTimeout: () async {
          final elapsedMs = DateTime.now().difference(startTime).inMilliseconds;
          final host =
              Uri.tryParse(source.bookSourceUrl)?.host ?? source.bookSourceUrl;
          _emitSearchFailure(
            BookSourceSearchFailure(
              traceId: requestContext.traceId,
              searchId: searchId,
              type: BookSourceSearchOutcomeType.timedOut,
              errorType: 'TimeoutException',
              message: '搜索超时(${timeout.inMilliseconds}ms)',
              elapsedMs: elapsedMs,
              sourceName: source.bookSourceName,
              sourceUrl: source.bookSourceUrl,
              sourceHost: host,
              timestamp: DateTime.now(),
            ),
          );
          requestContext.cancel('source search timeout');
          return _awaitTimedOutSearchCleanup(searchFuture);
        },
      );

      // A cancelled engine may still race to completion with parsed results.
      // Never publish them after user cancellation or the source deadline.
      if (requestContext.isCancelled) return <SearchBook>[];

      _persistRequestVariableStore(source, requestContext);
      return results;
    } on NeedsLoginException catch (e) {
      if (requestContext.isCancelled) return <SearchBook>[];
      final elapsedMs = DateTime.now().difference(startTime).inMilliseconds;
      AppLogger.instance.warning(
        '[BookSourceService] 搜索需要登录: ${source.bookSourceName}, 耗时: ${elapsedMs}ms, 原因: ${e.userFriendlyMessage}',
      );
      rethrow;
    } catch (e, stackTrace) {
      if (requestContext.isCancelled) return <SearchBook>[];
      return _handleSearchFailure(
        e,
        stackTrace,
        source,
        searchId,
        requestContext.traceId,
        startTime,
      );
    }
  }

  /// Classify the caught error and return the appropriate empty result.
  ///
  /// Emits exactly one [BookSourceSearchFailure] for genuine failures;
  /// returns `[]` silently for expected cancellation.
  List<SearchBook> _handleSearchFailure(
    Object error,
    StackTrace stackTrace,
    BookSource source,
    String? searchId,
    String traceId,
    DateTime startTime,
  ) {
    final elapsedMs = DateTime.now().difference(startTime).inMilliseconds;

    // 1. Expected cancellation — no failure event
    if (_isExpectedCancellation(error)) {
      return <SearchBook>[];
    }

    // 2. Classify and emit one structured outcome
    final outcome = _classifyOutcome(error);
    final sanitizedMessage = _sanitizeMessage(error.toString());

    AppLogger.instance.warning(
      '[BookSourceService] 搜索失败: ${source.bookSourceName}'
      ' type=${outcome.name} elapsed=${elapsedMs}ms msg=$sanitizedMessage',
    );

    final host =
        Uri.tryParse(source.bookSourceUrl)?.host ?? source.bookSourceUrl;
    _emitSearchFailure(
      BookSourceSearchFailure(
        traceId: traceId,
        searchId: searchId,
        type: outcome,
        errorType: error.runtimeType.toString(),
        message: sanitizedMessage,
        elapsedMs: elapsedMs,
        sourceName: source.bookSourceName,
        sourceUrl: source.bookSourceUrl,
        sourceHost: host,
        timestamp: DateTime.now(),
      ),
    );

    return <SearchBook>[];
  }

  /// Return the cancellation reason from a [DioException], reading from
  /// [DioException.error] first (where Dio 5.9.2 stores
  /// [CancelToken.cancel] reason), then falling back to [DioException.message].
  String _normalizeCancelReason(DioException error) {
    return error.error?.toString() ?? error.message ?? '';
  }

  /// True when the error is a user-initiated or system-level expected
  /// cancellation that SHOULD NOT produce a failure event or error state.
  bool _isExpectedCancellation(Object error) {
    if (error is DioException && error.type == DioExceptionType.cancel) {
      final msg = _normalizeCancelReason(error);
      // Internal timeout is NOT expected — it's classified as timedOut above.
      if (msg == 'source search timeout') return false;
      if (_expectedCancelReasons.contains(msg)) return true;
      // Any other cancel from a known reason phrase is also expected.
      if (msg.startsWith('user ') || msg.startsWith('reset ')) return true;
      // Broad fallback: if it's a cancel but not our timeout marker, treat as expected.
      return true;
    }
    return false;
  }

  /// Classify an error into the appropriate [BookSourceSearchOutcomeType].
  ///
  /// Priority: timeout → WebView → rule/config/JSON/JS → login → generic.
  BookSourceSearchOutcomeType _classifyOutcome(Object error) {
    if (error is DioException &&
        error.type == DioExceptionType.cancel &&
        _normalizeCancelReason(error) == 'source search timeout') {
      return BookSourceSearchOutcomeType.timedOut;
    }
    if (error is WebViewUnavailableException) {
      return BookSourceSearchOutcomeType.webViewUnavailable;
    }
    if (WebViewUnavailableException.isWebViewUnavailableError(error)) {
      return BookSourceSearchOutcomeType.webViewUnavailable;
    }
    if (error is BookSourceConfigException ||
        error is BookSourceJsException ||
        error is BookSourceParseException) {
      return BookSourceSearchOutcomeType.ruleInvalid;
    }
    if (error is FormatException || error is ArgumentError) {
      return BookSourceSearchOutcomeType.ruleInvalid;
    }
    if (error is NeedsLoginException) {
      return BookSourceSearchOutcomeType.needsLogin;
    }
    return BookSourceSearchOutcomeType.failed;
  }

  /// Truncate and sanitize error messages — no raw keyword/URL/header/body.
  /// Redacts URL user-info, query values, cookie/authorization headers, and
  /// caps at 200 characters.
  static String _sanitizeMessage(String raw) {
    var text = raw;
    // Fold control characters
    text = text.replaceAll(RegExp(r'[\x00-\x08\x0B\x0C\x0E-\x1F\x7F]'), '');
    // Redact URL user-info (user:password@host)
    text = text.replaceAllMapped(
      RegExp(r'(https?://)([^:@/\s]+):([^@/\s]+)@'),
      (m) => '${m[1]}***:***@',
    );
    // Redact query parameter values
    text = text.replaceAllMapped(
      RegExp(r'([?&])([^=&\s]+)=([^&\s]*)'),
      (m) => '${m[1]}${m[2]}=***',
    );
    // Redact Cookie / Authorization header values
    text = _redactSensitiveHeaderText(text);
    // Cap at 200 characters
    if (text.length > 200) {
      return '${text.substring(0, 197)}...';
    }
    return text;
  }

  /// Redact Cookie / Authorization / Set-Cookie header values (both header
  /// format and JSON-embedded format).
  static String _redactSensitiveHeaderText(String text) {
    final patterns = [
      RegExp(r'(Cookie\s*:\s*)[^\r\n]+', caseSensitive: false),
      RegExp(r'(Set-Cookie\s*:\s*)[^\r\n]+', caseSensitive: false),
      RegExp(r'(Authorization\s*:\s*)[^\r\n]+', caseSensitive: false),
      RegExp(r'("Cookie"\s*:\s*")[^"]+', caseSensitive: false),
      RegExp(r'("Set-Cookie"\s*:\s*")[^"]+', caseSensitive: false),
      RegExp(r'("Authorization"\s*:\s*")[^"]+', caseSensitive: false),
    ];
    for (final p in patterns) {
      text = text.replaceAllMapped(p, (m) => '${m[1]}***');
    }
    return text;
  }

  static void _emitSearchFailure(BookSourceSearchFailure failure) {
    if (!_searchFailureController.isClosed) {
      _searchFailureController.add(failure);
    }
  }

  Future<List<SearchBook>> _awaitTimedOutSearchCleanup(
    Future<List<SearchBook>> searchFuture,
  ) async {
    try {
      // Do not release the caller's per-source concurrency slot while the
      // engine still owns request resources. The timeout handler has already
      // cancelled the request context; HTTP/AJAX work should now settle via
      // its cancellation token or its transport timeout.
      await searchFuture;
    } catch (error) {
      if (error is DioException && error.type == DioExceptionType.cancel) {
        return <SearchBook>[];
      }
      // Cleanup errors are silent — the timeout outcome is already emitted.
      return <SearchBook>[];
    }
    return <SearchBook>[];
  }

  void _persistRequestVariableStore(
    BookSource source,
    BookSourceRequestContext requestContext,
  ) {
    final updatedVariableStore = requestContext.updatedVariableStoreJson;
    if (updatedVariableStore == null ||
        updatedVariableStore == source.variableStore) {
      return;
    }
    _scheduleVariableStoreSave(
      source,
      updatedVariableStore,
      requestContext.traceId,
    );
  }

  Future<T> _executeWithRequestContext<T>({
    required BookSource source,
    required Duration timeout,
    required CancelToken? cancelToken,
    required String requestType,
    required String cancelReason,
    required String timeoutMessage,
    required Future<T> Function(BookSourceRequestContext) execute,
  }) async {
    final requestContext = BookSourceRequestContext.create(
      variableStoreJson: source.variableStore,
      cancelToken: cancelToken,
      timeout: timeout,
      bookSourceUrl: source.bookSourceUrl,
      requestType: requestType,
    );
    final requestFuture = _bookSourceEngine.withRequestContext(
      requestContext,
      () => execute(requestContext),
    );

    final result = await requestFuture.timeout(
      timeout,
      onTimeout: () async {
        requestContext.cancel(cancelReason);
        try {
          await requestFuture;
        } catch (_) {
          // The timeout already represents the request outcome.
        }
        throw TimeoutException(timeoutMessage);
      },
    );
    _persistRequestVariableStore(source, requestContext);
    return result;
  }

  void _scheduleVariableStoreSave(
    BookSource source,
    String updatedVarStore,
    String traceId,
  ) {
    AppLogger.instance.debug(
      '[BookSourceService] 检测到 variableStore 更新，加入后台保存队列 (traceId: $traceId)',
    );

    _variableStoreSaveQueue = _variableStoreSaveQueue.catchError((_) {}).then((
      _,
    ) async {
      try {
        await _bookSourceRepository.saveRequestVariables(
          source,
          updatedVarStore,
        );
      } catch (error) {
        // SQLite errors may include bound rule text and credentials.
        AppLogger.instance.error(
          '[BookSourceService] 保存 variableStore 失败: ${error.runtimeType}',
        );
      }
    });

    unawaited(_variableStoreSaveQueue);
  }

  /// 并发搜索多个书源
  ///
  /// [sources] 书源列表
  /// [name] 书名
  /// [author] 作者(可选)
  /// [maxConcurrent] 最大并发数(默认5)
  /// [timeout] 单个书源超时时间
  /// [onProgress] 进度回调(已完成数量,书源名称)
  /// [loadChapterCount] 是否异步加载章节数量(默认false,换源时建议true)
  /// [onChapterCountLoaded] 章节数量加载完成回调
  ///
  /// 返回所有书源的搜索结果
  Future<List<SearchBookResult>> searchBookParallel(
    List<BookSource> sources,
    String name, {
    String? author,
    int maxConcurrent = 5,
    Duration timeout = const Duration(seconds: 30),
    void Function(int count, String sourceName)? onProgress,
    bool loadChapterCount = false, // 是否异步加载章节数量
    void Function(SearchBookResult result)? onChapterCountLoaded, // 章节加载完成回调
    CancelToken? cancelToken,
  }) async {
    if (sources.isEmpty) return [];

    final results = <SearchBookResult>[];
    // 使用 Map 跟踪活跃任务，key 为任务 ID，value 为 Completer
    final activeTasks = <int, Completer<void>>{};
    int taskIdCounter = 0;
    int completedCount = 0;

    for (final source in sources) {
      if (cancelToken?.isCancelled == true) break;

      // 控制并发数量：等待任意一个任务完成
      if (activeTasks.length >= maxConcurrent) {
        final waiters = <Future<void>>[
          ...activeTasks.values.map((c) => c.future),
          if (cancelToken != null) cancelToken.whenCancel.then<void>((_) {}),
        ];
        await Future.any<void>(waiters);
        // 移除已完成的任务
        activeTasks.removeWhere((_, completer) => completer.isCompleted);
        if (cancelToken?.isCancelled == true) break;
      }

      final taskId = taskIdCounter++;
      final completer = Completer<void>();
      activeTasks[taskId] = completer;

      // 启动搜索任务
      _searchAndProcess(
            source,
            name,
            author: author,
            timeout: timeout,
            cancelToken: cancelToken,
          )
          .then((searchResults) {
            if (cancelToken?.isCancelled == true) return;

            // 计算相似度并创建 SearchBookResult
            for (final searchBook in searchResults) {
              final similarity = StringSimilarity.calculateBookSimilarity(
                name,
                author ?? '',
                searchBook.name,
                searchBook.author,
              );

              final result = SearchBookResult.fromSearchBook(
                searchBook,
                similarity: similarity,
                sourceScore: source.weight,
              );

              results.add(result);

              // 如果需要加载章节数量，异步加载（不阻塞搜索）
              if (loadChapterCount) {
                _loadChapterCountAsync(
                  result,
                  source,
                  searchBook,
                  onChapterCountLoaded,
                );
              }
            }

            completedCount++;
            onProgress?.call(completedCount, source.bookSourceName);
          })
          .catchError((e) {
            if (cancelToken?.isCancelled == true) return;
            AppLogger.instance.error(
              '[BookSourceService] Error in parallel search for ${source.bookSourceName}: $e',
            );
            completedCount++;
            onProgress?.call(completedCount, source.bookSourceName);
          })
          .whenComplete(() {
            // 标记任务完成
            if (!completer.isCompleted) {
              completer.complete();
            }
          });
    }

    // 等待所有剩余任务完成
    await Future.wait(activeTasks.values.map((c) => c.future));

    return results;
  }

  /// 搜索并处理单个书源
  Future<List<SearchBook>> _searchAndProcess(
    BookSource source,
    String name, {
    String? author,
    Duration timeout = const Duration(seconds: 30),
    CancelToken? cancelToken,
  }) {
    return searchBook(
      source,
      name,
      author: author,
      timeout: timeout,
      cancelToken: cancelToken,
    );
  }

  /// 获取书籍详情信息
  ///
  /// [source] 书源对象
  /// [bookUrl] 书籍详情页URL
  /// [timeout] 超时时间
  /// [cancelToken] 取消令牌
  ///
  /// 返回完整的Book对象
  Future<Book?> getBookInfo(
    BookSource source,
    String bookUrl, {
    Duration timeout = const Duration(seconds: 5),
    CancelToken? cancelToken,
  }) async {
    final requestContext = BookSourceRequestContext.create(
      variableStoreJson: source.variableStore,
      cancelToken: cancelToken,
      timeout: timeout,
      bookSourceUrl: source.bookSourceUrl,
      requestType: 'bookInfo',
    );
    try {
      AppLogger.instance.debug(
        '[BookSourceService] Getting book info from ${source.bookSourceName}',
      );

      // 使用 BookSourceEngine 获取书籍信息
      final bookFuture = _bookSourceEngine.withRequestContext(
        requestContext,
        () => _bookSourceEngine.getBookInfo(
          source,
          TrialBookUrl.sourceUrl(bookUrl),
          requestContext: requestContext,
        ),
      );
      final book = await bookFuture.timeout(
        timeout,
        onTimeout: () async {
          AppLogger.instance.debug(
            '[BookSourceService] Get book info timeout for ${source.bookSourceName}',
          );
          requestContext.cancel('source book info timeout');
          try {
            await bookFuture;
          } catch (_) {
            // The timeout outcome is already represented by this request.
          }
          throw TimeoutException('Get book info timeout');
        },
      );

      if (requestContext.isCancelled) return null;
      _persistRequestVariableStore(source, requestContext);

      return book;
    } on NeedsLoginException {
      rethrow;
    } on BookSourceException {
      rethrow;
    } catch (e) {
      AppLogger.instance.error(
        '[BookSourceService] Error getting book info: $e',
      );
      return null;
    }
  }

  /// 下载 source-aware WebFile bytes and return the server filename header.
  Future<({Uint8List bytes, String? contentDisposition})> downloadWebFile(
    BookSource source,
    Book book,
    String downloadUrl, {
    Duration timeout = const Duration(minutes: 5),
    CancelToken? cancelToken,
  }) async {
    try {
      return await _executeWithRequestContext(
        source: source,
        timeout: timeout,
        cancelToken: cancelToken,
        requestType: 'webFile',
        cancelReason: 'source webfile download timeout',
        timeoutMessage: 'Source WebFile download timeout',
        execute: (requestContext) => _bookSourceEngine.downloadWebFile(
          source,
          book,
          downloadUrl,
          requestContext: requestContext,
        ),
      );
    } on NeedsLoginException {
      rethrow;
    } on BookSourceException {
      rethrow;
    } catch (e) {
      AppLogger.instance.error(
        '[BookSourceService] WebFile download failed: $e',
      );
      rethrow;
    }
  }

  Future<Uint8List> downloadImageBytes(
    BookSource source,
    Book book,
    String imageUrl, {
    Map<String, String>? extraHeaders,
    Duration timeout = const Duration(seconds: 60),
    CancelToken? cancelToken,
  }) async {
    try {
      return await _executeWithRequestContext<Uint8List>(
        source: source,
        timeout: timeout,
        cancelToken: cancelToken,
        requestType: 'image',
        cancelReason: 'source image download timeout',
        timeoutMessage: 'Source image download timeout',
        execute: (requestContext) => _bookSourceEngine.downloadImageBytes(
          source,
          book,
          imageUrl,
          requestContext: requestContext,
          extraHeaders: extraHeaders,
        ),
      );
    } on NeedsLoginException {
      rethrow;
    } on BookSourceException {
      rethrow;
    } catch (e) {
      AppLogger.instance.error('[BookSourceService] Image download failed: $e');
      rethrow;
    }
  }

  Future<PayActionResult> executePayAction(
    BookSource source,
    Book book,
    BookChapter chapter, {
    Duration timeout = const Duration(seconds: 30),
    CancelToken? cancelToken,
  }) async {
    final payAction = source.ruleContent?.payAction?.trim();
    if (payAction == null || payAction.isEmpty) {
      return const PayActionResult.none();
    }

    final sourceUrl = TrialBookUrl.sourceUrl(book.bookUrl);
    if (sourceUrl != book.bookUrl) {
      book = book.copyWith(bookUrl: sourceUrl);
      chapter = chapter.copyWith(bookUrl: sourceUrl);
    }
    try {
      final rawResult = await _executeWithRequestContext<dynamic>(
        source: source,
        timeout: timeout,
        cancelToken: cancelToken,
        requestType: 'payAction',
        cancelReason: 'source payAction timeout',
        timeoutMessage: 'Source payAction timeout',
        execute: (requestContext) => _bookSourceEngine.executePayAction(
          source,
          book,
          chapter,
          requestContext: requestContext,
        ),
      );
      return PayActionResult.fromRuleValue(rawResult, baseUrl: chapter.url);
    } on NeedsLoginException {
      rethrow;
    } on BookSourceException {
      rethrow;
    } catch (error) {
      AppLogger.instance.error(
        '[BookSourceService] payAction failed (${error.runtimeType})',
      );
      rethrow;
    }
  }

  /// 获取书籍章节列表
  ///
  /// [source] 书源对象
  /// [book] 书籍对象
  /// [timeout] 超时时间
  /// [cancelToken] 取消令牌
  ///
  /// 返回章节列表
  Future<List<BookChapter>> getChapterList(
    BookSource source,
    Book book, {
    Duration timeout = const Duration(seconds: 30),
    CancelToken? cancelToken,
  }) async {
    final sourceUrl = TrialBookUrl.sourceUrl(book.bookUrl);
    if (sourceUrl != book.bookUrl) book = book.copyWith(bookUrl: sourceUrl);
    final requestContext = BookSourceRequestContext.create(
      variableStoreJson: source.variableStore,
      cancelToken: cancelToken,
      timeout: timeout,
      bookSourceUrl: source.bookSourceUrl,
      requestType: 'toc',
    );
    try {
      AppLogger.instance.debug(
        '[BookSourceService] Getting chapter list from ${source.bookSourceName}',
      );

      // 使用 BookSourceEngine 获取章节列表
      final chaptersFuture = _bookSourceEngine.withRequestContext(
        requestContext,
        () => _bookSourceEngine.getBookChapters(
          source,
          book,
          requestContext: requestContext,
        ),
      );
      final chapters = await chaptersFuture.timeout(
        timeout,
        onTimeout: () async {
          if (!requestContext.isCancelled) {
            SourceEvidence.instance.recordToc(
              source,
              book.bookUrl,
              failure: '请求超时',
            );
          }
          requestContext.cancel('source chapter list timeout');
          try {
            await chaptersFuture;
          } catch (_) {
            // The timeout outcome is already represented by this request.
          }
          throw BookSourceTimeoutException(
            message: '获取章节超时(${timeout.inSeconds}s)',
            bookSourceName: source.bookSourceName,
            bookSourceUrl: source.bookSourceUrl,
            timeout: timeout,
            operation: 'getChapterList',
          );
        },
      );

      if (requestContext.isCancelled) return <BookChapter>[];
      _persistRequestVariableStore(source, requestContext);

      return chapters;
    } on NeedsLoginException {
      rethrow;
    } on BookSourceException {
      rethrow;
    } catch (e, stackTrace) {
      if (requestContext.isCancelled) return <BookChapter>[];
      AppLogger.instance.error(
        '[BookSourceService] Error getting chapter list: $e',
        e,
        stackTrace,
      );
      throw BookSourceNetworkException(
        message: '获取章节失败: $e',
        bookSourceName: source.bookSourceName,
        bookSourceUrl: source.bookSourceUrl,
        cause: e,
        stackTrace: stackTrace,
      );
    }
  }

  /// 获取章节内容
  ///
  /// [source] 书源对象
  /// [book] 书籍对象
  /// [chapter] 章节对象
  /// [nextChapterUrl] 下一章节URL（用于多页内容边界检测）
  /// [timeout] 超时时间
  ///
  /// 返回章节文本内容
  Future<String?> getChapterContent(
    BookSource source,
    Book book,
    BookChapter chapter, {
    String? nextChapterUrl,
    Duration timeout = const Duration(seconds: 60),
    CancelToken? cancelToken,
  }) => _getChapterContent(
    source,
    book,
    chapter,
    nextChapterUrl: nextChapterUrl,
    timeout: timeout,
    cancelToken: cancelToken,
  );

  /// Probes the body without saving source variables until migration commits.
  Future<({String? content, void Function()? saveVariables})>
  probeChapterContent(
    BookSource source,
    Book book,
    BookChapter chapter, {
    String? nextChapterUrl,
    required Duration timeout,
  }) async {
    void Function()? saveVariables;
    final content = await _getChapterContent(
      source,
      book,
      chapter,
      nextChapterUrl: nextChapterUrl,
      timeout: timeout,
      deferVariableSave: (save) => saveVariables = save,
    );
    return (content: content, saveVariables: saveVariables);
  }

  Future<String?> _getChapterContent(
    BookSource source,
    Book book,
    BookChapter chapter, {
    required String? nextChapterUrl,
    required Duration timeout,
    CancelToken? cancelToken,
    void Function(void Function())? deferVariableSave,
  }) async {
    final sourceUrl = TrialBookUrl.sourceUrl(book.bookUrl);
    if (sourceUrl != book.bookUrl) {
      book = book.copyWith(bookUrl: sourceUrl);
      chapter = chapter.copyWith(bookUrl: sourceUrl);
    }
    final requestContext = BookSourceRequestContext.create(
      variableStoreJson: source.variableStore,
      cancelToken: cancelToken,
      timeout: timeout,
      bookSourceUrl: source.bookSourceUrl,
      requestType: 'chapterContent',
    );
    try {
      AppLogger.instance.debug(
        '[BookSourceService] Getting chapter content from ${source.bookSourceName}',
      );

      final contentFuture = _bookSourceEngine.withRequestContext(
        requestContext,
        () => _bookSourceEngine.getChapterContent(
          source,
          chapter,
          book: book,
          nextChapterUrl: nextChapterUrl,
          requestContext: requestContext,
        ),
      );
      // The cache owns the caller-facing deadline and tracks this future to
      // release its download slot. Do not hide unfinished work behind another
      // deadline in that path. Other callers retain the source timeout.
      final content = _awaitChapterContentTermination
          ? await contentFuture
          : await contentFuture.timeout(
              timeout,
              onTimeout: () {
                if (!requestContext.isCancelled && !chapter.isVolume) {
                  SourceEvidence.instance.recordContent(
                    source,
                    book.bookUrl,
                    chapter.url,
                    failure: '请求超时',
                  );
                }
                requestContext.cancel('source chapter content timeout');
                AppLogger.instance.debug(
                  '[BookSourceService] Get content timeout for ${source.bookSourceName}',
                );
                throw BookSourceTimeoutException(
                  message: '获取章节内容超时(${timeout.inSeconds}s)',
                  bookSourceName: source.bookSourceName,
                  bookSourceUrl: source.bookSourceUrl,
                  timeout: timeout,
                  operation: 'getChapterContent',
                );
              },
            );
      if (requestContext.isCancelled) return null;
      if (deferVariableSave == null) {
        _persistRequestVariableStore(source, requestContext);
      } else {
        final updated = requestContext.updatedVariableStoreJson;
        if (updated != null && updated != source.variableStore) {
          final traceId = requestContext.traceId;
          deferVariableSave(
            () => _scheduleVariableStoreSave(source, updated, traceId),
          );
        }
      }
      return content;
    } on BookSourceTimeoutException {
      rethrow;
    } on NeedsLoginException {
      if (requestContext.isCancelled) return null;
      rethrow;
    } on BookSourceException {
      if (requestContext.isCancelled) return null;
      rethrow;
    } catch (e, stackTrace) {
      if (requestContext.isCancelled) return null;
      AppLogger.instance.error(
        '[BookSourceService] Error getting chapter content: $e',
        e,
        stackTrace,
      );
      throw BookSourceNetworkException(
        message: '获取章节内容失败: $e',
        bookSourceName: source.bookSourceName,
        bookSourceUrl: source.bookSourceUrl,
        cause: e,
        stackTrace: stackTrace,
      );
    }
  }

  /// 获取书籍内容(别名方法)
  ///
  /// [source] 书源对象
  /// [book] 书籍对象
  /// [chapter] 章节对象
  ///
  /// 返回章节文本内容
  Future<String?> getBookContent(
    BookSource source,
    Book book,
    BookChapter chapter,
  ) async {
    return getChapterContent(source, book, chapter);
  }

  /// 测试书源是否可用
  ///
  /// [source] 书源对象
  ///
  /// 返回是否可用和响应时间(毫秒)
  Future<(bool, int)> testBookSource(BookSource source) async {
    final startTime = DateTime.now();

    try {
      // 尝试使用书源搜索一个常见书名
      final results = await searchBook(
        source,
        '测试',
        timeout: const Duration(seconds: 5),
      );

      final responseTime = DateTime.now().difference(startTime).inMilliseconds;

      return (results.isNotEmpty, responseTime);
    } catch (e) {
      final responseTime = DateTime.now().difference(startTime).inMilliseconds;
      return (false, responseTime);
    }
  }

  /// 获取所有启用的书源
  Future<List<BookSource>> getEnabledSources() async {
    return await _bookSourceRepository.getEnabledSources();
  }

  /// 根据分组获取启用的书源
  Future<List<BookSource>> getEnabledSourcesByGroup(String group) async {
    return await _bookSourceRepository.getSourcesByGroup(group);
  }

  /// 异步加载章节数量（不阻塞搜索流程）
  ///
  /// 用于换源场景：先快速返回搜索结果，然后异步加载章节信息
  void _loadChapterCountAsync(
    SearchBookResult result,
    BookSource source,
    SearchBook searchBook,
    void Function(SearchBookResult)? onLoaded,
  ) {
    // 异步执行，不阻塞主流程
    Future.microtask(() async {
      try {
        // 构建临时Book对象
        final tempBook = Book(
          bookUrl: searchBook.bookUrl,
          tocUrl: searchBook.tocUrl ?? '',
          origin: searchBook.origin,
          originName: searchBook.originName,
          name: searchBook.name,
          author: searchBook.author,
          type: searchBook.type,
        );

        // 获取章节列表（带超时）
        final chapters = await getChapterList(
          source,
          tempBook,
        ).timeout(const Duration(seconds: 5));

        if (chapters.isNotEmpty) {
          // 更新结果
          final updated = result.copyWith(
            chapterCount: chapters.length,
            tocLoaded: true,
          );

          // 通知回调
          onLoaded?.call(updated);

          AppLogger.instance.debug(
            '[BookSourceService] 章节数量加载完成: ${source.bookSourceName} - ${chapters.length}章',
          );
        }
      } catch (e) {
        AppLogger.instance.debug(
          '[BookSourceService] 章节数量加载失败: ${source.bookSourceName} - $e',
        );
        // 失败不影响搜索结果显示
      }
    });
  }
}
