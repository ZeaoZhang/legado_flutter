import 'dart:async';
import 'dart:math' as math;

import 'package:dio/dio.dart';
import 'package:legado_ios/exceptions/needs_login_exception.dart';
import 'package:legado_ios/models/book_source.dart';
import 'package:legado_ios/models/search_book.dart';
import 'package:legado_ios/services/book_source_service.dart';
import 'package:legado_ios/services/javascript/js_engine.dart';
import 'package:legado_ios/utils/logger.dart';

class FullSourceSearchStatus {
  static const String searching = 'searching';
  static const String completed = 'completed';
  static const String cancelled = 'cancelled';
  static const String failed = 'failed';
}

class FullSourceSearchError {
  final String sourceName;
  final String sourceUrl;
  final String type;
  final String message;
  final DateTime timestamp;

  const FullSourceSearchError({
    required this.sourceName,
    required this.sourceUrl,
    required this.type,
    required this.message,
    required this.timestamp,
  });

  Map<String, dynamic> toJson() {
    return {
      'sourceName': sourceName,
      'sourceUrl': sourceUrl,
      'type': type,
      'errorType': type,
      'message': message,
      'timestamp': timestamp.toIso8601String(),
    };
  }
}

class FullSourceSearchSnapshot {
  final String sessionId;
  final String keyword;
  final String status;
  final int totalSources;
  final int completedSources;
  final List<SearchBook> results;
  final List<FullSourceSearchError> errors;
  final DateTime startedAt;
  final DateTime? completedAt;

  FullSourceSearchSnapshot({
    required this.sessionId,
    required this.keyword,
    required this.status,
    required this.totalSources,
    required this.completedSources,
    required List<SearchBook> results,
    required List<FullSourceSearchError> errors,
    required this.startedAt,
    this.completedAt,
  }) : results = List<SearchBook>.unmodifiable(results),
       errors = List<FullSourceSearchError>.unmodifiable(errors);

  factory FullSourceSearchSnapshot.initial({
    required String sessionId,
    required String keyword,
    required int totalSources,
  }) {
    return FullSourceSearchSnapshot(
      sessionId: sessionId,
      keyword: keyword,
      status: FullSourceSearchStatus.searching,
      totalSources: totalSources,
      completedSources: 0,
      results: const <SearchBook>[],
      errors: const <FullSourceSearchError>[],
      startedAt: DateTime.now(),
    );
  }

  int get resultCount => results.length;
  int get errorCount => errors.length;
  bool get isTerminal =>
      status == FullSourceSearchStatus.completed ||
      status == FullSourceSearchStatus.cancelled ||
      status == FullSourceSearchStatus.failed;

  FullSourceSearchSnapshot copyWith({
    String? status,
    int? completedSources,
    List<SearchBook>? results,
    List<FullSourceSearchError>? errors,
    DateTime? completedAt,
  }) {
    return FullSourceSearchSnapshot(
      sessionId: sessionId,
      keyword: keyword,
      status: status ?? this.status,
      totalSources: totalSources,
      completedSources: completedSources ?? this.completedSources,
      results: results ?? this.results,
      errors: errors ?? this.errors,
      startedAt: startedAt,
      completedAt: completedAt ?? this.completedAt,
    );
  }

  Map<String, dynamic> toJson({bool includeResults = true}) {
    return {
      'sessionId': sessionId,
      'keyword': keyword,
      'status': status,
      'totalSources': totalSources,
      'completedSources': completedSources,
      'resultCount': resultCount,
      'errorCount': errorCount,
      if (includeResults)
        'results': results.map((SearchBook book) => book.toJson()).toList(),
      'errors': errors.map((FullSourceSearchError error) {
        return error.toJson();
      }).toList(),
      'startedAt': startedAt.toIso8601String(),
      'completedAt': completedAt?.toIso8601String(),
    };
  }
}

typedef FullSourceSearchUpdate =
    void Function(FullSourceSearchSnapshot snapshot);

typedef FullSourceSearchBatch =
    void Function(List<SearchBook> books, FullSourceSearchSnapshot snapshot);

class FullSourceSearchRunner {
  FullSourceSearchRunner({required BookSourceService bookSourceService})
    : _bookSourceService = bookSourceService;

  static const int _jsHeavyMaxConcurrency = 1;

  final BookSourceService _bookSourceService;

  Future<FullSourceSearchSnapshot> run({
    required String sessionId,
    required String keyword,
    required List<BookSource> sources,
    int maxConcurrent = 5,
    Duration timeout = const Duration(seconds: 30),
    int maxResultsPerSource = 0,
    CancelToken? cancelToken,
    FullSourceSearchUpdate? onUpdate,
    FullSourceSearchBatch? onBatch,
  }) async {
    final concurrency = math.max(1, maxConcurrent);
    final results = <SearchBook>[];
    final errors = <FullSourceSearchError>[];
    final sourceUrls = sources.map((source) => source.bookSourceUrl).toSet();
    var snapshot = FullSourceSearchSnapshot.initial(
      sessionId: sessionId,
      keyword: keyword,
      totalSources: sources.length,
    );

    void publish() {
      onUpdate?.call(snapshot);
    }

    publish();
    if (sources.isEmpty) {
      snapshot = snapshot.copyWith(
        status: FullSourceSearchStatus.completed,
        completedAt: DateTime.now(),
      );
      publish();
      return snapshot;
    }

    var completedCount = 0;
    final pendingSources = List<BookSource>.of(sources);
    final activeTasks = <int, Completer<void>>{};
    final activeTaskIsJsHeavy = <int, bool>{};
    var taskIdCounter = 0;
    late final StreamSubscription<BookSourceSearchFailure> failureSubscription;

    failureSubscription = BookSourceService.searchFailures.listen((failure) {
      if (failure.searchId != sessionId ||
          !sourceUrls.contains(failure.sourceUrl)) {
        return;
      }
      final alreadyRecorded = errors.any((error) {
        return error.sourceUrl == failure.sourceUrl &&
            error.message == failure.message;
      });
      if (alreadyRecorded) {
        return;
      }
      errors.add(
        FullSourceSearchError(
          sourceName: failure.sourceName,
          sourceUrl: failure.sourceUrl,
          type: failure.type.name,
          message: failure.message,
          timestamp: failure.timestamp,
        ),
      );
      snapshot = snapshot.copyWith(results: results, errors: errors);
      publish();
    });

    Future<void> searchSource(BookSource source) async {
      final sourceCancelToken = CancelToken();
      void cancelSource(String reason) {
        if (!sourceCancelToken.isCancelled) {
          sourceCancelToken.cancel(reason);
        }
      }

      try {
        if (cancelToken?.isCancelled == true) {
          cancelSource('search cancelled before source started');
          return;
        }

        final upstreamCancel = cancelToken?.whenCancel.then((error) {
          cancelSource(error.error?.toString() ?? 'search cancelled');
        });
        unawaited(upstreamCancel ?? Future<void>.value());

        final books = await _bookSourceService.searchBook(
          source,
          keyword,
          timeout: timeout,
          cancelToken: sourceCancelToken,
          maxResults: maxResultsPerSource,
          searchId: sessionId,
        );
        if (books.isNotEmpty && cancelToken?.isCancelled != true) {
          results.addAll(books);
          snapshot = snapshot.copyWith(results: results);
          publish();
          onBatch?.call(List<SearchBook>.unmodifiable(books), snapshot);
        }
      } on NeedsLoginException catch (error) {
        errors.add(
          FullSourceSearchError(
            sourceName: source.bookSourceName,
            sourceUrl: source.bookSourceUrl,
            type: 'needs_login',
            message: error.userFriendlyMessage,
            timestamp: DateTime.now(),
          ),
        );
      } catch (error) {
        if (error is DioException &&
            error.type == DioExceptionType.cancel &&
            cancelToken?.isCancelled == true) {
          return;
        }
        errors.add(
          FullSourceSearchError(
            sourceName: source.bookSourceName,
            sourceUrl: source.bookSourceUrl,
            type: error.runtimeType.toString(),
            message: error.toString(),
            timestamp: DateTime.now(),
          ),
        );
      } finally {
        cancelSource('source search finished');
        completedCount++;
        snapshot = snapshot.copyWith(
          completedSources: completedCount,
          results: results,
          errors: errors,
        );
        AppLogger.instance.debug(
          '[FullSourceSearchRunner] progress $completedCount/${sources.length} - ${source.bookSourceName}',
        );
        publish();
      }
    }

    int activeJsHeavyTaskCount() {
      return activeTaskIsJsHeavy.values.where((isJsHeavy) => isJsHeavy).length;
    }

    bool canLaunchSource(BookSource source) {
      if (!_isJsHeavySearchSource(source)) {
        return true;
      }
      return activeJsHeavyTaskCount() < _jsHeavyMaxConcurrency;
    }

    int? nextLaunchableSourceIndex() {
      for (var index = 0; index < pendingSources.length; index++) {
        if (canLaunchSource(pendingSources[index])) {
          return index;
        }
      }
      return null;
    }

    void removeCompletedTasks() {
      activeTasks.removeWhere((taskId, Completer<void> completer) {
        final completed = completer.isCompleted;
        if (completed) {
          activeTaskIsJsHeavy.remove(taskId);
        }
        return completed;
      });
    }

    Future<void> waitForAnyActiveTask() async {
      if (activeTasks.isEmpty) {
        return;
      }
      await Future.any(
        activeTasks.values.map((Completer<void> completer) {
          return completer.future;
        }),
      );
      removeCompletedTasks();
    }

    JsEngine.suspendRecycle();
    try {
      while (pendingSources.isNotEmpty) {
        if (cancelToken?.isCancelled == true) {
          break;
        }

        while (activeTasks.length >= concurrency ||
            nextLaunchableSourceIndex() == null) {
          await waitForAnyActiveTask();
          if (activeTasks.isEmpty || cancelToken?.isCancelled == true) {
            break;
          }
        }

        if (cancelToken?.isCancelled == true) {
          break;
        }

        final launchIndex = nextLaunchableSourceIndex();
        if (launchIndex == null) {
          break;
        }
        final source = pendingSources.removeAt(launchIndex);
        final isJsHeavySource = _isJsHeavySearchSource(source);
        final taskId = taskIdCounter++;
        final completer = Completer<void>();
        activeTasks[taskId] = completer;
        activeTaskIsJsHeavy[taskId] = isJsHeavySource;

        unawaited(
          searchSource(source).whenComplete(() {
            if (!completer.isCompleted) {
              completer.complete();
            }
          }),
        );
      }

      await Future.wait(
        activeTasks.values.map((Completer<void> c) {
          return c.future;
        }),
      );

      final status = cancelToken?.isCancelled == true
          ? FullSourceSearchStatus.cancelled
          : FullSourceSearchStatus.completed;
      snapshot = snapshot.copyWith(status: status, completedAt: DateTime.now());
      publish();
      return snapshot;
    } catch (error, stackTrace) {
      AppLogger.instance.error(
        '[FullSourceSearchRunner] search failed',
        error,
        stackTrace,
      );
      snapshot = snapshot.copyWith(
        status: FullSourceSearchStatus.failed,
        errors: <FullSourceSearchError>[
          ...errors,
          FullSourceSearchError(
            sourceName: '',
            sourceUrl: '',
            type: error.runtimeType.toString(),
            message: error.toString(),
            timestamp: DateTime.now(),
          ),
        ],
        completedAt: DateTime.now(),
      );
      publish();
      return snapshot;
    } finally {
      await failureSubscription.cancel();
      JsEngine.resumeRecycle();
    }
  }

  bool _isJsHeavySearchSource(BookSource source) {
    bool hasExplicitJs(String? value) {
      final text = value?.trim() ?? '';
      return text.contains('@js:') || text.contains('<js>');
    }

    final rule = source.ruleSearch;
    return source.jsLib?.trim().isNotEmpty == true ||
        hasExplicitJs(source.searchUrl) ||
        _hasExecutableTemplateInSearchUrl(source.searchUrl) ||
        hasExplicitJs(rule?.bookList) ||
        hasExplicitJs(rule?.name) ||
        hasExplicitJs(rule?.author) ||
        hasExplicitJs(rule?.kind) ||
        hasExplicitJs(rule?.intro) ||
        hasExplicitJs(rule?.coverUrl) ||
        hasExplicitJs(rule?.bookUrl) ||
        hasExplicitJs(rule?.lastChapter) ||
        hasExplicitJs(rule?.updateTime) ||
        hasExplicitJs(rule?.wordCount) ||
        _hasExecutableTemplateInSearchUrl(rule?.bookList) ||
        _hasExecutableTemplateInSearchUrl(rule?.name) ||
        _hasExecutableTemplateInSearchUrl(rule?.author) ||
        _hasExecutableTemplateInSearchUrl(rule?.bookUrl) ||
        _hasExecutableTemplateInSearchUrl(rule?.coverUrl) ||
        _hasExecutableTemplateInSearchUrl(rule?.intro);
  }

  bool _hasExecutableTemplateInSearchUrl(String? value) {
    final text = value?.trim() ?? '';
    if (!text.contains('{{')) {
      return false;
    }

    final templatePattern = RegExp(r'\{\{([\s\S]*?)\}\}');
    for (final match in templatePattern.allMatches(text)) {
      final expression = match.group(1)?.trim() ?? '';
      if (expression.isEmpty || _isPlainSearchPlaceholder(expression)) {
        continue;
      }

      if (expression.contains('\n') ||
          expression.contains(';') ||
          expression.contains('java.') ||
          expression.contains('cookie.') ||
          expression.contains('source.') ||
          expression.contains('JSON.') ||
          expression.contains('org.') ||
          expression.contains('baseUrl') ||
          expression.contains('result') ||
          expression.contains('.match(') ||
          _containsAssignmentOperator(expression)) {
        return true;
      }
    }

    return false;
  }

  bool _isPlainSearchPlaceholder(String expression) {
    return expression == 'key' ||
        expression == 'page' ||
        expression == 'searchKey' ||
        expression == 'keyword';
  }

  bool _containsAssignmentOperator(String expression) {
    for (var index = 0; index < expression.length; index++) {
      if (expression.codeUnitAt(index) != 0x3d) {
        continue;
      }
      final previous = index > 0 ? expression[index - 1] : '';
      final next = index + 1 < expression.length ? expression[index + 1] : '';
      if (previous == '=' ||
          previous == '!' ||
          previous == '<' ||
          previous == '>' ||
          next == '=') {
        continue;
      }
      return true;
    }
    return false;
  }
}
