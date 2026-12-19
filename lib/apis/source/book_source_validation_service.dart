import 'dart:async';
import 'dart:collection';
import 'dart:io';

import 'package:dio/dio.dart';
import 'package:legado_ios/exceptions/book_source_exception.dart';
import 'package:legado_ios/exceptions/needs_login_exception.dart';
import 'package:legado_ios/models/book.dart';
import 'package:legado_ios/models/book_chapter.dart';
import 'package:legado_ios/models/book_source.dart';
import 'package:legado_ios/models/book_type.dart';
import 'package:legado_ios/models/search_book.dart';
import 'package:legado_ios/services/book_source_explore_service.dart';
import 'package:legado_ios/services/source_evidence.dart';

import 'package:legado_ios/apis/source/book_source_engine.dart';
import 'package:legado_ios/apis/source/book_source_request_context.dart';

// Ordered from confirmed success to the most definitive failure.
enum ValidationOutcome {
  success,
  inconclusive,
  needsLogin,
  networkError,
  failure;

  bool get isFailure => this == networkError || this == failure;
}

class ValidationResult {
  final String sourceUrl;
  final ValidationOutcome outcome;
  final String status;
  final int responseTime;
  final String? errorMessage;
  final Map<String, dynamic>? testResults;

  bool get isValid => outcome == ValidationOutcome.success;
  bool get isFailure => outcome.isFailure;

  ValidationResult({
    required this.sourceUrl,
    required this.outcome,
    required this.status,
    required this.responseTime,
    this.errorMessage,
    this.testResults,
  });

  Map<String, dynamic> toJson() => {
    'sourceUrl': sourceUrl,
    'isValid': isValid,
    'outcome': outcome.name,
    'status': status,
    'responseTime': responseTime,
    'errorMessage': errorMessage,
    'testResults': testResults,
  };

  factory ValidationResult.fromJson(Map<String, dynamic> json) =>
      ValidationResult(
        sourceUrl: json['sourceUrl'],
        outcome: ValidationOutcome.values.byName(
          json['outcome'] ?? (json['isValid'] == true ? 'success' : 'failure'),
        ),
        status: json['status'],
        responseTime: json['responseTime'],
        errorMessage: json['errorMessage'],
        testResults: json['testResults']?.cast<String, dynamic>(),
      );
}

enum ValidationType { search, bookInfo, chapter, content, explore }

class ValidationConfig {
  final Duration timeout;
  final String testKeyword;
  final List<ValidationType> testTypes;

  const ValidationConfig({
    this.timeout = const Duration(seconds: 5),
    this.testKeyword = '测试',
    this.testTypes = const [],
  });
}

typedef _StepResult = ({ValidationOutcome outcome, String message});

/// Exercises the same requests and rules as search, discovery and reading.
class BookSourceValidationService {
  static final instance = BookSourceValidationService();

  final BookSourceEngine? _injectedEngine;
  late final BookSourceEngine _engine = _injectedEngine ?? BookSourceEngine();
  late final BookSourceExploreService _exploreService =
      BookSourceExploreService();
  final Map<String, ValidationResult> _validationCache = {};
  final Set<Timer> _validationTimers = {};

  BookSourceValidationService({BookSourceEngine? engine})
    : _injectedEngine = engine;

  Future<ValidationResult> validateSource(
    BookSource source, {
    ValidationConfig? config,
    void Function(String)? onProgress,
    CancelToken? cancelToken,
  }) async {
    final settings = config ?? const ValidationConfig();
    final stopwatch = Stopwatch()..start();
    final token = CancelToken();
    var finished = false;
    if (cancelToken?.isCancelled == true) throw cancelToken!.cancelError!;
    unawaited(
      cancelToken?.whenCancel.then((error) {
        if (!finished) token.cancel(error);
      }),
    );
    final steps = <String, Map<String, dynamic>>{};

    _StepResult? summary;
    var timedOut = false;
    void record(ValidationType type, _StepResult result) {
      steps[type.name] = {
        'success': result.outcome == ValidationOutcome.success,
        'outcome': result.outcome.name,
        'message': result.message,
      };
      if (summary == null || result.outcome.index > summary!.outcome.index) {
        summary = result;
      }
    }

    ValidationResult finish(_StepResult result) {
      if (cancelToken?.isCancelled == true) throw cancelToken!.cancelError!;
      finished = true;
      final status = switch (result.outcome) {
        ValidationOutcome.success => '验证通过',
        ValidationOutcome.inconclusive => '未确定',
        ValidationOutcome.needsLogin => '需要登录',
        ValidationOutcome.networkError => '网络错误',
        ValidationOutcome.failure => '验证失败',
      };
      return _validationCache[source.bookSourceUrl] = ValidationResult(
        sourceUrl: source.bookSourceUrl,
        outcome: result.outcome,
        status: '$status：${result.message}',
        responseTime: stopwatch.elapsedMilliseconds,
        testResults: steps.isEmpty ? null : steps,
      );
    }

    void checkCancelled() {
      if (cancelToken?.isCancelled == true) throw cancelToken!.cancelError!;
      if (token.isCancelled) throw token.cancelError!;
    }

    BookSourceRequestContext contextFor(String operation) =>
        BookSourceRequestContext.create(
          variableStoreJson: source.variableStore,
          cancelToken: token,
          timeout: settings.timeout,
          bookSourceUrl: source.bookSourceUrl,
          requestType: operation,
        );

    Future<void> run(
      ValidationType type,
      String label,
      Future<_StepResult> Function() operation,
    ) async {
      if (timedOut) return;
      checkCancelled();
      onProgress?.call('验证$label');
      _StepResult result;
      try {
        result = await operation().timeout(
          settings.timeout,
          onTimeout: () {
            timedOut = true;
            token.cancel('书源验证超时');
            throw TimeoutException('书源验证超时', settings.timeout);
          },
        );
      } catch (error) {
        if (!timedOut) checkCancelled();
        if (error is DioException && error.type == DioExceptionType.cancel) {
          rethrow;
        }
        final outcome = switch (error) {
          NeedsLoginException() ||
          BookSourceNetworkException(
            statusCode: 401,
          ) => ValidationOutcome.needsLogin,
          BookSourceNetworkException(statusCode: int code)
              when code >= 200 && code < 300 =>
            ValidationOutcome.failure,
          BookSourceNetworkException() ||
          BookSourceTimeoutException() ||
          DioException() ||
          SocketException() ||
          TimeoutException() => ValidationOutcome.networkError,
          _ => ValidationOutcome.failure,
        };
        if (type == ValidationType.search) {
          SourceEvidence.instance.recordSearch(
            source,
            const [],
            failure: switch (outcome) {
              ValidationOutcome.needsLogin => '需登录',
              ValidationOutcome.networkError =>
                timedOut || error is BookSourceTimeoutException
                    ? '请求超时'
                    : '网络错误',
              _ => '解析失败',
            },
          );
        }
        result = (outcome: outcome, message: '$label：$error');
      }
      if (!timedOut) checkCancelled();
      record(type, result);
    }

    checkCancelled();
    final hasSearch = source.searchUrl?.trim().isNotEmpty == true;
    final hasExplore = source.exploreUrl?.trim().isNotEmpty == true;
    if (!hasSearch && !hasExplore) {
      return finish((
        outcome: ValidationOutcome.failure,
        message: '未配置搜索或发现地址',
      ));
    }
    final isFile = BookType.isFile(source.bookSourceType);
    final types = settings.testTypes.isEmpty
        ? [
            if (hasSearch || !hasExplore) ValidationType.search,
            if (hasExplore) ValidationType.explore,
            if (source.ruleBookInfo != null) ValidationType.bookInfo,
            if (!isFile && source.ruleToc != null) ValidationType.chapter,
            if (!isFile && source.ruleContent != null) ValidationType.content,
          ]
        : settings.testTypes;
    final needsBook =
        types.contains(ValidationType.bookInfo) ||
        types.contains(ValidationType.chapter) ||
        types.contains(ValidationType.content);
    final searchRequested = types.contains(ValidationType.search);
    final exploreRequested = types.contains(ValidationType.explore);

    SearchBook? sample;
    BookSourceRequestContext? sampleContext;

    if (searchRequested || (needsBook && (hasSearch || !hasExplore))) {
      final context = contextFor('search');
      await run(ValidationType.search, '搜索', () async {
        final books = await _engine.withRequestContext(
          context,
          () => _engine.searchBooks(
            source,
            settings.testKeyword,
            timeout: settings.timeout,
            maxResults: 1,
            requestContext: context,
          ),
        );
        checkCancelled();
        SourceEvidence.instance.recordSearch(
          source,
          books.map((book) => book.bookUrl),
        );
        if (books.isEmpty) {
          if (hasSearch && source.ruleSearch == null) {
            return (
              outcome: ValidationOutcome.failure,
              message: '未配置搜索规则，且未解析到直返详情',
            );
          }
          return (
            outcome: ValidationOutcome.inconclusive,
            message: '搜索“${settings.testKeyword}”未解析到书籍，可更换关键词重试',
          );
        }
        sample = books.first;
        sampleContext = context;
        return (outcome: ValidationOutcome.success, message: '搜索有结果');
      });
    }

    if (exploreRequested || (needsBook && sample == null && hasExplore)) {
      final context = contextFor('explore');
      await run(ValidationType.explore, '发现', () async {
        if (!hasExplore) {
          return (outcome: ValidationOutcome.inconclusive, message: '未配置发现入口');
        }
        final kinds = await _exploreService.getExploreKindsAsync(source);
        checkCancelled();
        final url = kinds
            .where((kind) => kind.url.trim().isNotEmpty)
            .firstOrNull
            ?.url;
        if (url == null) {
          return (outcome: ValidationOutcome.inconclusive, message: '未解析到发现分类');
        }
        final books = await _engine.withRequestContext(
          context,
          () => _engine.exploreBooks(source, url, requestContext: context),
        );
        if (books.isEmpty) {
          return (outcome: ValidationOutcome.inconclusive, message: '发现未解析到书籍');
        }
        sample ??= books.first;
        sampleContext ??= context;
        return (outcome: ValidationOutcome.success, message: '发现有结果');
      });
    }

    final selected = sample;
    final readingContext = sampleContext;
    if (needsBook && selected != null && readingContext != null) {
      var book = Book(
        bookUrl: selected.bookUrl,
        tocUrl: selected.tocUrl ?? '',
        name: selected.name,
        author: selected.author,
        kind: selected.kind,
        coverUrl: selected.coverUrl,
        intro: selected.intro,
        wordCount: selected.wordCount,
        latestChapterTitle: selected.latestChapterTitle,
        latestChapterTime: selected.latestChapterTime ?? 0,
        origin: selected.origin,
        originName: selected.originName,
        type: selected.type,
        variable: selected.variable,
      );
      final needsContent = types.contains(ValidationType.content);
      final needsToc = types.contains(ValidationType.chapter) || needsContent;
      if (types.contains(ValidationType.bookInfo) ||
          (needsToc && book.tocUrl.isEmpty && source.ruleBookInfo != null)) {
        await run(ValidationType.bookInfo, '详情', () async {
          final info = await _engine.withRequestContext(
            readingContext,
            () => _engine.getBookInfo(
              source,
              selected.bookUrl,
              requestContext: readingContext,
            ),
          );
          final hasName =
              info.name.trim().isNotEmpty &&
              info.name != '未知书名 [${source.bookSourceName}]';
          final hasAuthor =
              info.author.trim().isNotEmpty && info.author != '佚名';
          final hasToc =
              info.tocUrl.trim().isNotEmpty && info.tocUrl != info.bookUrl;
          final hasDetails =
              hasName ||
              hasAuthor ||
              hasToc ||
              info.downloadUrls?.isNotEmpty == true ||
              info.intro?.trim().isNotEmpty == true ||
              info.coverUrl?.trim().isNotEmpty == true ||
              info.latestChapterTitle?.trim().isNotEmpty == true ||
              info.kind?.trim().isNotEmpty == true ||
              info.wordCount?.trim().isNotEmpty == true;
          if (!hasDetails) {
            return (outcome: ValidationOutcome.failure, message: '详情未解析到可用信息');
          }
          book = info.copyWith(
            tocUrl: hasToc || book.tocUrl.isEmpty ? info.tocUrl : book.tocUrl,
            name: hasName ? info.name : book.name,
            author: hasAuthor ? info.author : book.author,
            kind: info.kind ?? book.kind,
            intro: info.intro ?? book.intro,
            coverUrl: info.coverUrl ?? book.coverUrl,
            wordCount: info.wordCount ?? book.wordCount,
            latestChapterTitle:
                info.latestChapterTitle ?? book.latestChapterTitle,
            latestChapterTime: info.latestChapterTime == 0
                ? book.latestChapterTime
                : info.latestChapterTime,
            variable: info.variable ?? book.variable,
          );
          return (outcome: ValidationOutcome.success, message: '详情解析成功');
        });
      }
      if (needsToc &&
          (steps['bookInfo']?['success'] != false || book.tocUrl.isNotEmpty)) {
        var chapters = const <BookChapter>[];
        await run(ValidationType.chapter, '目录', () async {
          chapters = await _engine.withRequestContext(
            readingContext,
            () => _engine.getBookChapters(
              source,
              book,
              requestContext: readingContext,
            ),
          );
          return chapters.isEmpty
              ? (outcome: ValidationOutcome.failure, message: '目录未解析到章节')
              : (
                  outcome: ValidationOutcome.success,
                  message: '目录解析到 ${chapters.length} 章',
                );
        });
        if (needsContent && chapters.isNotEmpty) {
          await run(ValidationType.content, '正文', () async {
            final index = chapters.indexWhere(
              (chapter) =>
                  !chapter.isVolume && !chapter.isVip && chapter.url.isNotEmpty,
            );
            if (index < 0) {
              return (
                outcome: ValidationOutcome.inconclusive,
                message: '目录中没有可用于验证的免费章节',
              );
            }
            final next = chapters
                .skip(index + 1)
                .where((chapter) => !chapter.isVolume && chapter.url.isNotEmpty)
                .firstOrNull;
            final content = await _engine.withRequestContext(
              readingContext,
              () => _engine.getChapterContent(
                source,
                chapters[index],
                book: book,
                nextChapterUrl: next?.url,
                requestContext: readingContext,
              ),
            );
            return content.trim().isEmpty
                ? (outcome: ValidationOutcome.failure, message: '正文解析为空')
                : (outcome: ValidationOutcome.success, message: '正文解析成功');
          });
        }
      }
    }

    return finish(
      summary ?? (outcome: ValidationOutcome.inconclusive, message: '未执行书源规则'),
    );
  }

  Future<List<ValidationResult>> validateSources(
    List<BookSource> sources, {
    ValidationConfig? config,
    int? concurrency,
    void Function(ValidationResult)? onSourceCompleted,
    void Function(double)? onProgress,
    CancelToken? cancelToken,
  }) async {
    final results = <ValidationResult>[];
    final semaphore = _Semaphore(concurrency ?? 3);
    await Future.wait(
      sources.map((source) async {
        await semaphore.acquire();
        try {
          final result = await validateSource(
            source,
            config: config,
            cancelToken: cancelToken,
          );
          if (cancelToken?.isCancelled == true) throw cancelToken!.cancelError!;
          results.add(result);
          onSourceCompleted?.call(result);
          if (cancelToken?.isCancelled != true) {
            onProgress?.call(results.length / sources.length);
          }
        } finally {
          semaphore.release();
        }
      }),
    );
    return results;
  }

  ValidationResult? getCachedResult(String sourceUrl) =>
      _validationCache[sourceUrl];

  void clearCache([String? sourceUrl]) {
    if (sourceUrl == null) {
      _validationCache.clear();
    } else {
      _validationCache.remove(sourceUrl);
    }
  }

  void startPeriodicValidation(
    List<BookSource> sources, {
    Duration interval = const Duration(hours: 6),
    void Function(List<ValidationResult>)? onCompleted,
  }) {
    _validationTimers.add(
      Timer.periodic(interval, (timer) async {
        final results = await validateSources(sources);
        if (timer.isActive) onCompleted?.call(results);
      }),
    );
  }

  void dispose() {
    for (final timer in _validationTimers) {
      timer.cancel();
    }
    _validationTimers.clear();
    clearCache();
  }
}

class _Semaphore {
  int _count;
  final _waitQueue = Queue<Completer<void>>();

  _Semaphore(this._count);

  Future<void> acquire() async {
    if (_count > 0) {
      _count--;
      return;
    }
    final completer = Completer<void>();
    _waitQueue.addLast(completer);
    await completer.future;
  }

  void release() {
    if (_waitQueue.isNotEmpty) {
      _waitQueue.removeFirst().complete();
    } else {
      _count++;
    }
  }
}
