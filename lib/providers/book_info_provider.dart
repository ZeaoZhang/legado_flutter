import 'package:flutter/foundation.dart';
import 'package:dio/dio.dart';
import 'package:legado_ios/utils/logger.dart';
import 'package:legado_ios/utils/cancellation_manager.dart';
import 'package:legado_ios/models/book.dart';
import 'package:legado_ios/models/book_chapter.dart';
import 'package:legado_ios/models/book_source.dart';
import 'package:legado_ios/models/book_type.dart';
import 'package:legado_ios/models/search_book.dart';
import 'package:legado_ios/models/book_source_candidate.dart';
import 'package:legado_ios/repositories/book_repository.dart';
import 'package:legado_ios/repositories/book_source_repository.dart';
import 'package:legado_ios/repositories/chapter_repository.dart';
import 'package:legado_ios/services/book_source_service.dart';
import 'package:legado_ios/services/verified_shelf_service.dart';
import 'package:legado_ios/exceptions/needs_login_exception.dart';
import 'package:legado_ios/utils/book_metadata_sanitizer.dart';
import 'package:legado_ios/utils/trial_book_url.dart';

enum _LoginBlockedRequest { bookInfo, metadata, chapters, enrichment }

/// 书籍详情页状态管理
class BookInfoProvider extends ChangeNotifier {
  final BookRepository _bookRepository;
  final BookSourceRepository _bookSourceRepository;
  final BookSourceService _bookSourceService;
  final ChapterRepository? _chapterRepository;

  /// 请求取消管理器
  final CancellationManager _cancellation = CancellationManager();
  CancelToken? _shelfAddToken;
  ({String origin, String url, CancelToken token, Future<Book?> request})?
  _pendingDetails;

  BookInfoProvider({
    required BookRepository bookRepository,
    required BookSourceRepository bookSourceRepository,
    required BookSourceService bookSourceService,
    ChapterRepository? chapterRepository,
  }) : _bookRepository = bookRepository,
       _bookSourceRepository = bookSourceRepository,
       _bookSourceService = bookSourceService,
       _chapterRepository = chapterRepository;

  // 当前书籍
  Book? _book;
  Book? get book => _book;

  // 是否已加入书架
  bool _isInBookshelf = false;

  // 书源信息
  BookSource? _bookSource;
  BookSource? get bookSource => _bookSource;

  // 加载状态
  bool _isLoading = false;
  bool get isLoading => _isLoading;

  // 刷新状态
  bool _isRefreshing = false;
  bool get isRefreshing => _isRefreshing;

  // 元数据修复状态
  bool _isFixingMetadata = false;
  bool get isFixingMetadata => _isFixingMetadata;

  // 错误信息
  String? _errorMessage;
  String? get errorMessage => _errorMessage;

  // 登录异常（用于触发 UI 登录引导）
  NeedsLoginException? _needsLoginException;
  NeedsLoginException? get needsLoginException => _needsLoginException;

  _LoginBlockedRequest? _loginBlockedRequest;
  String? _loginBlockedSource;
  SearchBook? _blockedSearchBook;
  bool _blockedCanReName = true;

  /// Retry only a request that explicitly required credentials for this source.
  Future<void> retryLoginBlockedRequest(String sourceUrl) async {
    if (_book?.origin != sourceUrl || _loginBlockedSource != sourceUrl) return;
    final request = _loginBlockedRequest;
    final searchBook = _blockedSearchBook;
    final canReName = _blockedCanReName;
    _clearLoginBlockedRequest();
    switch (request) {
      case _LoginBlockedRequest.bookInfo:
        await refreshBookInfo();
      case _LoginBlockedRequest.metadata:
        final previous = _book!;
        final repaired = await ensureMetadataReady(previous);
        if (repaired != null && identical(_book, previous)) {
          _book = repaired;
          notifyListeners();
        }
      case _LoginBlockedRequest.chapters:
        await validateChaptersAvailable();
      case _LoginBlockedRequest.enrichment:
        if (searchBook != null) {
          final token = _cancellation.createToken(
            'loginRetry_${searchBook.bookUrl}',
            scope: 'bookInfo',
          );
          await _enrichBookInfoFromSources(searchBook, token, canReName);
        }
      case null:
        break;
    }
  }

  void _clearLoginBlockedRequest() {
    _loginBlockedRequest = null;
    _loginBlockedSource = null;
    _blockedSearchBook = null;
    _blockedCanReName = true;
  }

  /// 加载书籍详情，试读书籍尚未入库时使用阅读器提供的书籍信息。
  Future<void> loadBookInfo(String bookUrl, {Book? snapshot}) async {
    _cancelEditionRequests();
    final token = _cancellation.createToken('loadBookInfo');
    _isLoading = true;
    _errorMessage = null;
    _needsLoginException = null;
    _clearLoginBlockedRequest();
    notifyListeners();

    try {
      // 试读使用独立的缓存键，详情和书架使用原始书籍链接。
      final sourceUrl = TrialBookUrl.sourceUrl(bookUrl);
      final stored = await _bookRepository.getBookByUrl(sourceUrl);
      if (token.isCancelled) return;
      final original = snapshot == null || snapshot.bookUrl == sourceUrl
          ? snapshot
          : snapshot.copyWith(bookUrl: sourceUrl);
      final shelved = original == null || _sameBookIdentity(stored, original)
          ? stored
          : null;
      final book = shelved ?? original;
      _book = book;
      _isInBookshelf = shelved != null;
      _bookSource = null;
      if (book == null) {
        _errorMessage = '书籍不存在';
        return;
      }

      if (book.origin != 'local') {
        final source = await _bookSourceRepository.getBookSourceByUrl(
          book.origin,
        );
        if (!token.isCancelled) _bookSource = source;
      }
    } catch (e) {
      if (token.isCancelled) return;
      _errorMessage = '加载失败: $e';
      AppLogger.instance.debug('Error loading book info: $e');
    } finally {
      if (!token.isCancelled) {
        _isLoading = false;
        notifyListeners();
      }
    }
  }

  /// 从搜索结果加载书籍详情
  ///
  /// 对齐 Android Legado 策略：
  /// - Phase 1: 立即用 SearchBook 数据构造 Book 并展示，不阻塞 UI
  /// - Phase 2: 后台从书源获取更完整的信息（封面、简介、目录URL等）
  ///   优先使用 searchBook.origin，失败后自动尝试 searchBook.origins 中的备选书源
  ///
  /// 即使在 Phase 2 中书源全部失败（含 token 过期等认证错误），
  /// Phase 1 已展示的基础页面仍然可用，不会变为空白错误页。
  Future<void> loadBookInfoFromSearchResult(
    SearchBook searchBook, {
    bool canReName = true,
  }) async {
    _cancelEditionRequests();
    final cancelToken = _cancellation.createToken(
      'loadBookInfo_${searchBook.bookUrl}',
      scope: 'bookInfo',
    );

    _isLoading = true;
    _errorMessage = null;
    _needsLoginException = null;
    _clearLoginBlockedRequest();
    notifyListeners();

    try {
      // 先检查数据库中是否已存在该书籍（已在书架）
      final existingBook = await _bookRepository.getBookByUrl(
        searchBook.bookUrl,
      );
      if (cancelToken.isCancelled) return;

      if (existingBook != null && existingBook.origin == searchBook.origin) {
        final source = await _bookSourceRepository.getBookSourceByUrl(
          existingBook.origin,
        );
        if (cancelToken.isCancelled) return;
        _book = existingBook;
        _isInBookshelf = true;
        _bookSource = source;
        return;
      }

      // [Phase 1] 立即从搜索数据构造 Book 并展示，不等待网络请求
      // 对齐 Android: bookData.postValue(book) 先于 loadBookInfo()
      _book = _createBookFromSearchBook(searchBook);
      _bookSource = null;
      _isInBookshelf = false;
      _isLoading = false;
      notifyListeners();

      // [Phase 2] 后台从书源获取更完整的信息
      await _enrichBookInfoFromSources(searchBook, cancelToken, canReName);
    } on DioException catch (e) {
      if (e.type == DioExceptionType.cancel) {
        AppLogger.instance.debug('Load book info cancelled');
        return;
      }
      // Phase 1 已展示基础页面，仅记录日志，不清空 _book
      AppLogger.instance.debug('Dio error loading book info: $e');
    } catch (e) {
      // Phase 1 已展示基础页面，仅记录日志，不清空 _book
      AppLogger.instance.debug(
        'Error loading book info from search result: $e',
      );
    } finally {
      if (!cancelToken.isCancelled) {
        _isLoading = false;
        notifyListeners();
      }
    }
  }

  /// 后台从多个书源获取更完整的书籍信息
  ///
  /// 成功时静默更新 _book 和 _bookSource。
  /// 失败时（含 NeedsLoginException）不弹出登录对话框，
  /// 仅记录异常供后续用户主动操作（如加入书架、开始阅读）时使用。
  Future<void> _enrichBookInfoFromSources(
    SearchBook searchBook,
    CancelToken cancelToken,
    bool canReName,
  ) async {
    final candidatesToTry = _collectCandidatesToTry(searchBook);
    if (candidatesToTry.isEmpty) return;

    final result = await _tryFetchBookInfoFromOrigins(
      candidatesToTry,
      searchBook,
      cancelToken,
      canReName,
    );

    if (cancelToken.isCancelled ||
        _book?.bookUrl != searchBook.bookUrl ||
        _book?.origin != searchBook.origin ||
        _isInBookshelf) {
      return;
    }

    if (result.book != null) {
      _book = result.book;
      _bookSource = result.bookSource;
    }

    // 即使有 NeedsLoginException，也不在此处设置 _needsLoginException
    // 避免 build 中的 _tryHandleNeedsLogin 自动弹出登录对话框
    // 仅在用户明确操作（加入书架、开始阅读）失败时才触发登录引导
    if (result.needsLoginException != null &&
        result.needsLoginException!.bookSourceUrl == _book?.origin) {
      _loginBlockedRequest = _LoginBlockedRequest.enrichment;
      _loginBlockedSource = result.needsLoginException!.bookSourceUrl;
      _blockedSearchBook = searchBook;
      _blockedCanReName = canReName;
    }
    if (result.needsLoginException != null) {
      AppLogger.instance.debug('[BookInfoProvider] 部分书源需要登录，已使用基础信息展示');
    }

    notifyListeners();
  }

  /// Collect complete source-specific routes, keeping the primary source first.
  List<BookSourceCandidate> _collectCandidatesToTry(SearchBook searchBook) {
    final candidatesByUrl = <String, BookSourceCandidate>{
      for (final candidate in searchBook.sourceCandidates)
        if (candidate.sourceUrl.isNotEmpty) candidate.sourceUrl: candidate,
    };
    final primary = candidatesByUrl.remove(searchBook.origin);
    final candidates = <BookSourceCandidate>[];
    if (primary != null) {
      candidates.add(primary);
    } else if (searchBook.origin.isNotEmpty) {
      candidates.add(
        BookSourceCandidate(
          sourceUrl: searchBook.origin,
          sourceName: searchBook.originName,
          bookUrl: searchBook.bookUrl,
          tocUrl: searchBook.tocUrl,
          variable: searchBook.variable,
          type: searchBook.type,
        ),
      );
    }
    candidates.addAll(candidatesByUrl.values);
    return candidates;
  }

  /// 逐个尝试书源获取书籍信息的结果
  _FetchBookInfoResult _emptyFetchResult() => _FetchBookInfoResult(
    book: null,
    bookSource: null,
    needsLoginException: null,
  );

  /// 逐个尝试书源获取完整书籍信息
  ///
  /// 遍历 [candidatesToTry] 中的完整来源候选，避免来源与地址错配。
  /// - 任一书源成功返回有效数据即停止尝试
  /// - 记录首个 NeedsLoginException，在所有书源都失败时使用
  /// - 其他错误静默跳过，继续尝试下一个书源
  Future<_FetchBookInfoResult> _tryFetchBookInfoFromOrigins(
    List<BookSourceCandidate> candidatesToTry,
    SearchBook searchBook,
    CancelToken cancelToken,
    bool canReName,
  ) async {
    NeedsLoginException? firstNeedsLoginException;

    for (final candidate in candidatesToTry) {
      final originUrl = candidate.sourceUrl;
      if (cancelToken.isCancelled) {
        return _emptyFetchResult();
      }

      final source = await _bookSourceRepository.getBookSourceByUrl(originUrl);
      if (cancelToken.isCancelled) return _emptyFetchResult();
      if (source == null) {
        AppLogger.instance.debug('[BookInfoProvider] 书源不存在: $originUrl，跳过');
        continue;
      }

      try {
        final candidateSearchBook = searchBook.copyWith(
          bookUrl: candidate.bookUrl,
          tocUrl: candidate.tocUrl,
          variable: candidate.variable,
          type: candidate.type,
          origin: candidate.sourceUrl,
          originName: candidate.sourceName.isNotEmpty
              ? candidate.sourceName
              : source.bookSourceName,
        );
        final request = _bookSourceService.getBookInfo(
          source,
          candidate.bookUrl,
          cancelToken: cancelToken,
        );
        // The add button is usable while search-result enrichment is loading.
        // Share only this edition's in-flight lookup, never a completed result.
        _pendingDetails = (
          origin: originUrl,
          url: candidate.bookUrl,
          token: cancelToken,
          request: request,
        );
        final Book? bookInfo;
        try {
          bookInfo = await request;
        } finally {
          if (identical(_pendingDetails?.request, request)) {
            _pendingDetails = null;
          }
        }

        if (bookInfo != null) {
          final book =
              _mergeWithSearchBookIfNeeded(
                bookInfo,
                candidateSearchBook,
                canReName:
                    canReName &&
                    source.ruleBookInfo?.canReName?.trim().isNotEmpty == true,
              ).copyWith(
                bookUrl: candidate.bookUrl,
                tocUrl: candidate.tocUrl?.trim().isNotEmpty == true
                    ? candidate.tocUrl
                    : bookInfo.tocUrl,
                origin: candidate.sourceUrl,
                originName: candidateSearchBook.originName,
                type: candidate.type,
                variable: candidate.variable,
              );

          if (originUrl != searchBook.origin ||
              candidate.bookUrl != searchBook.bookUrl) {
            AppLogger.instance.debug(
              '[BookInfoProvider] 主书源不可用，已切换到备选书源: ${source.bookSourceName}',
            );
          }

          return _FetchBookInfoResult(
            book: book,
            bookSource: source,
            needsLoginException: null,
          );
        }
      } on NeedsLoginException catch (e) {
        firstNeedsLoginException ??= e;
        AppLogger.instance.debug(
          '[BookInfoProvider] 书源 ${source.bookSourceName} 需要登录: ${e.message}，尝试下一个书源',
        );
        continue;
      } on DioException catch (e) {
        if (e.type == DioExceptionType.cancel) {
          return _emptyFetchResult();
        }
        AppLogger.instance.debug(
          '[BookInfoProvider] 书源 ${source.bookSourceName} 网络错误: ${e.message}，尝试下一个书源',
        );
        continue;
      } catch (e) {
        AppLogger.instance.debug(
          '[BookInfoProvider] 书源 ${source.bookSourceName} 获取失败: $e，尝试下一个书源',
        );
        continue;
      }
    }

    // 所有书源都失败，回退到从搜索数据创建
    AppLogger.instance.debug('[BookInfoProvider] 所有书源均失败，使用搜索数据创建临时 Book');
    return _FetchBookInfoResult(
      book: _createBookFromSearchBook(searchBook),
      bookSource: null,
      needsLoginException: firstNeedsLoginException,
    );
  }

  static const _applyChangedBookKey = 'applyChangedBook';

  void _cancelEditionRequests({bool cancelApply = true}) {
    if (cancelApply) _cancellation.cancel(_applyChangedBookKey);
    _cancellation.cancel('loadBookInfo');
    _cancellation.cancelScope('bookInfo');
    _cancellation.cancel(_chapterValidationKey);
    _cancellation.cancel('prepareBookForRead');
    _pendingDetails = null;
    _isRefreshing = false;
    _isValidatingChapters = false;
    _isFixingMetadata = false;
  }

  /// 应用外部更新后的书籍对象（如：换源成功后返回的新 Book）
  ///
  /// - 若新书籍已存在于数据库，则视为“已在书架”
  /// - 若不存在，则仅更新当前详情页展示，不会自动加入书架
  Future<void> applyChangedBook(Book book) async {
    final token = _cancellation.createToken(_applyChangedBookKey);
    _cancelEditionRequests(cancelApply: false);
    final sourceUrl = TrialBookUrl.sourceUrl(book.bookUrl);
    if (sourceUrl != book.bookUrl) book = book.copyWith(bookUrl: sourceUrl);

    Book? existing;
    try {
      existing = await _bookRepository.getBookByUrl(sourceUrl);
    } catch (e) {
      AppLogger.instance.debug('Changed book shelf lookup failed: $e');
    }
    if (token.isCancelled) return;

    BookSource? source;
    if (book.origin != 'local') {
      try {
        source = await _bookSourceRepository.getBookSourceByUrl(book.origin);
      } catch (e) {
        AppLogger.instance.debug('Changed book source lookup failed: $e');
      }
    }
    if (token.isCancelled) return;

    // Keep the previous edition intact until the replacement can be published.
    // A failed lookup must not carry the old edition's shelf or source state.
    _cancelEditionRequests(cancelApply: false);
    _clearLoginBlockedRequest();
    _needsLoginException = null;
    _errorMessage = null;
    _isLoading = false;
    _isInBookshelf = _sameBookIdentity(existing, book);
    _book = _isInBookshelf ? existing : book;
    _bookSource = source;
    notifyListeners();
  }

  /// 从搜索结果创建临时 Book 对象
  static Book _createBookFromSearchBook(SearchBook searchBook) {
    final rawBook = Book(
      bookUrl: searchBook.bookUrl,
      tocUrl:
          searchBook.tocUrl ??
          '', // Use tocUrl from SearchBook, provide default if null
      origin: searchBook.origin,
      originName: searchBook.originName,
      name: searchBook.name,
      author: searchBook.author,
      kind: searchBook.kind,
      customTag: null,
      coverUrl: searchBook.coverUrl,
      customCoverUrl: null,
      intro: searchBook.intro,
      customIntro: null,
      charset: null,
      type: searchBook.type,
      group: 0,
      wordCount: searchBook.wordCount,
      latestChapterTitle: searchBook.latestChapterTitle,
      latestChapterTime:
          searchBook.latestChapterTime ?? DateTime.now().millisecondsSinceEpoch,
      lastCheckTime: DateTime.now().millisecondsSinceEpoch,
      lastCheckCount: 0,
      totalChapterNum: 0,
      durChapterIndex: 0,
      durChapterPos: 0,
      durChapterTime: DateTime.now().millisecondsSinceEpoch,
      durChapterTitle: null,
      canUpdate: true,
      order: 0,
      originOrder: searchBook.originOrder,
      variable: searchBook.variable,
      readConfig: null,
    );

    // 清洗元数据,过滤占位符
    return BookMetadataSanitizer.sanitizeBook(
      rawBook,
      fallbackUrl: searchBook.bookUrl,
    );
  }

  /// 按 canReName 规则合并详情与搜索结果数据
  Book _mergeWithSearchBookIfNeeded(
    Book book,
    SearchBook searchBook, {
    required bool canReName,
  }) {
    // 规则未允许重命名时，保留搜索阶段已确定的字段；旧值为空则用详情结果填充。
    final nameNeedsFix =
        searchBook.name.isNotEmpty &&
        (book.name.isEmpty ||
            book.name.startsWith('未知书名') ||
            book.name == '佚名' ||
            (!canReName && book.name != searchBook.name));

    final authorNeedsFix =
        searchBook.author.isNotEmpty &&
        (book.author.isEmpty ||
            book.author == '佚名' ||
            (!canReName && book.author != searchBook.author));

    // 检测 coverUrl 是否为空但 SearchBook 有值
    final coverNeedsFix =
        (book.coverUrl == null || book.coverUrl!.isEmpty) &&
        searchBook.coverUrl != null &&
        searchBook.coverUrl!.isNotEmpty;

    // 检测 intro 是否为空但 SearchBook 有值
    final introNeedsFix =
        (book.intro == null || book.intro!.isEmpty) &&
        searchBook.intro != null &&
        searchBook.intro!.isNotEmpty;

    // 检测 type 是否丢失（例如详情接口返回默认文本类型）
    final typeNeedsFix = book.type == 0 && searchBook.type != 0;

    // 如果不需要修复，直接返回原 Book
    if (!nameNeedsFix &&
        !authorNeedsFix &&
        !coverNeedsFix &&
        !introNeedsFix &&
        !typeNeedsFix) {
      return book;
    }

    // 记录合并日志
    AppLogger.instance.debug('[BookInfoProvider] 根据重命名规则或字段有效性合并搜索元数据');
    if (nameNeedsFix) {
      AppLogger.instance.debug(
        '  - name: "${book.name}" -> "${searchBook.name}"',
      );
    }
    if (authorNeedsFix) {
      AppLogger.instance.debug(
        '  - author: "${book.author}" -> "${searchBook.author}"',
      );
    }
    if (coverNeedsFix) {
      AppLogger.instance.debug(
        '  - coverUrl: "${book.coverUrl}" -> "${searchBook.coverUrl}"',
      );
    }
    if (introNeedsFix) {
      AppLogger.instance.debug('  - intro: 使用 SearchBook 的简介');
    }
    if (typeNeedsFix) {
      AppLogger.instance.debug('  - type: ${book.type} -> ${searchBook.type}');
    }

    // 使用 SearchBook 数据补充缺失字段
    return book.copyWith(
      name: nameNeedsFix ? searchBook.name : book.name,
      author: authorNeedsFix ? searchBook.author : book.author,
      coverUrl: coverNeedsFix ? searchBook.coverUrl : book.coverUrl,
      intro: introNeedsFix ? searchBook.intro : book.intro,
      type: typeNeedsFix ? searchBook.type : book.type,
      kind: (book.kind == null || book.kind!.isEmpty)
          ? searchBook.kind
          : book.kind,
      latestChapterTitle:
          (book.latestChapterTitle == null || book.latestChapterTitle!.isEmpty)
          ? searchBook.latestChapterTitle
          : book.latestChapterTitle,
    );
  }

  /// 刷新书籍信息（从书源重新获取）
  Future<bool> refreshBookInfo() async {
    final book = _book;
    if (book == null) return false;
    if (book.origin == 'local') {
      _errorMessage = '本地书籍无法刷新';
      notifyListeners();
      return false;
    }

    // 创建取消令牌
    final cancelToken = _cancellation.createToken(
      'refreshBookInfo_${book.bookUrl}',
      scope: 'bookInfo',
    );

    _isRefreshing = true;
    _errorMessage = null;
    _needsLoginException = null;
    _clearLoginBlockedRequest();
    notifyListeners();

    try {
      // 获取书源
      final bookSource = await _bookSourceRepository.getBookSourceByUrl(
        book.origin,
      );
      if (cancelToken.isCancelled) return false;
      if (bookSource == null) {
        _errorMessage = '书源不存在';
        return false;
      }

      // 从书源获取最新信息
      final refreshedBook = await _bookSourceService.getBookInfo(
        bookSource,
        book.bookUrl,
        cancelToken: cancelToken,
      );

      if (cancelToken.isCancelled) return false;
      if (refreshedBook == null) {
        _errorMessage = '刷新失败，无法获取书籍信息';
        return false;
      }

      // 合并信息（保留用户自定义数据和阅读进度）
      final updatedBook = _book!.copyWith(
        intro: refreshedBook.intro,
        coverUrl: refreshedBook.coverUrl,
        kind: refreshedBook.kind,
        latestChapterTitle: refreshedBook.latestChapterTitle,
        latestChapterTime: refreshedBook.latestChapterTime,
        totalChapterNum: refreshedBook.totalChapterNum,
        downloadUrls: refreshedBook.downloadUrls,
        clearDownloadUrls: refreshedBook.downloadUrls == null,
        lastCheckTime: DateTime.now().millisecondsSinceEpoch,
      );

      // Trial metadata belongs to the selected edition only.
      if (_isInBookshelf) await _bookRepository.updateBook(updatedBook);
      if (cancelToken.isCancelled) return false;
      _book = updatedBook;

      return true;
    } on NeedsLoginException catch (e) {
      if (cancelToken.isCancelled) return false;
      _needsLoginException = e;
      _loginBlockedRequest = _LoginBlockedRequest.bookInfo;
      _loginBlockedSource = e.bookSourceUrl;
      _errorMessage = e.userFriendlyMessage;
      return false;
    } on DioException catch (e) {
      if (cancelToken.isCancelled || e.type == DioExceptionType.cancel) {
        AppLogger.instance.debug('Refresh book info cancelled');
        return false;
      }
      _errorMessage = '刷新失败: $e';
      AppLogger.instance.debug('Dio error refreshing book info: $e');
      return false;
    } catch (e) {
      if (cancelToken.isCancelled) return false;
      _errorMessage = '刷新失败: $e';
      AppLogger.instance.debug('Error refreshing book info: $e');
      return false;
    } finally {
      if (!cancelToken.isCancelled) {
        _isRefreshing = false;
        notifyListeners();
      }
    }
  }

  /// 确保书籍元数据准备就绪
  ///
  /// 当书籍为远程类型且元数据无效时,自动触发刷新
  /// 返回修复后的 Book 对象,如果修复失败则返回 null
  Future<Book?> ensureMetadataReady(Book book) => _ensureMetadataReady(book);

  Future<Book?> _ensureMetadataReady(
    Book book, {
    CancelToken? validationToken,
  }) async {
    // 本地书籍不需要验证
    if (book.origin == 'local') {
      return book;
    }

    // 检查元数据是否有效
    if (BookMetadataSanitizer.isBookMetadataValid(book)) {
      return book;
    }

    final cancelToken =
        validationToken ??
        _cancellation.createToken(
          'ensureMetadata_${book.bookUrl}',
          scope: 'bookInfo',
        );

    // 元数据无效,尝试刷新
    AppLogger.instance.debug('[元数据修复] 检测到无效元数据,尝试重新获取书籍信息');
    AppLogger.instance.debug(
      '[元数据修复] 书名: ${book.name}, tocUrl: ${book.tocUrl}',
    );

    _isFixingMetadata = true;
    _errorMessage = null;
    _needsLoginException = null;
    _clearLoginBlockedRequest();
    notifyListeners();

    try {
      // 获取书源
      final bookSource = await _bookSourceRepository.getBookSourceByUrl(
        book.origin,
      );
      if (cancelToken.isCancelled) return null;
      if (bookSource == null) {
        _errorMessage = '书源不存在,无法修复元数据';
        AppLogger.instance.debug('[元数据修复] 失败: 书源不存在 (${book.origin})');
        return null;
      }

      // 从书源重新获取书籍信息
      final refreshedBook = await _bookSourceService.getBookInfo(
        bookSource,
        book.bookUrl,
        cancelToken: cancelToken,
      );

      if (cancelToken.isCancelled) return null;
      if (refreshedBook == null) {
        _errorMessage = '无法获取书籍信息,元数据修复失败';
        AppLogger.instance.debug('[元数据修复] 失败: 无法获取书籍信息');
        return null;
      }

      // 验证刷新后的元数据
      if (!BookMetadataSanitizer.isBookMetadataValid(refreshedBook)) {
        _errorMessage = '书源返回的元数据仍然无效';
        AppLogger.instance.debug('[元数据修复] 失败: 刷新后元数据仍然无效');
        AppLogger.instance.debug('[元数据修复] tocUrl: ${refreshedBook.tocUrl}');
        return null;
      }

      // 合并信息并保存到数据库
      final updatedBook = book.copyWith(
        name: refreshedBook.name,
        author: refreshedBook.author,
        tocUrl: refreshedBook.tocUrl,
        coverUrl: refreshedBook.coverUrl,
        intro: refreshedBook.intro,
        kind: refreshedBook.kind,
        latestChapterTitle: refreshedBook.latestChapterTitle,
        latestChapterTime: refreshedBook.latestChapterTime,
        lastCheckTime: DateTime.now().millisecondsSinceEpoch,
      );

      if (_isInBookshelf) await _bookRepository.updateBook(updatedBook);
      if (cancelToken.isCancelled) return null;
      AppLogger.instance.debug('[元数据修复] 成功: ${updatedBook.name}');
      AppLogger.instance.debug('[元数据修复] 修复后 tocUrl: ${updatedBook.tocUrl}');

      return updatedBook;
    } on NeedsLoginException catch (e) {
      if (cancelToken.isCancelled) return null;
      _needsLoginException = e;
      _loginBlockedRequest = _LoginBlockedRequest.metadata;
      _loginBlockedSource = e.bookSourceUrl;
      _errorMessage = e.userFriendlyMessage;
      AppLogger.instance.debug('[元数据修复] 需要登录: $e');
      return null;
    } on DioException catch (e) {
      if (cancelToken.isCancelled || e.type == DioExceptionType.cancel) {
        AppLogger.instance.debug('[元数据修复] 已取消');
        return null;
      }
      _errorMessage = '元数据修复失败: $e';
      AppLogger.instance.debug('[元数据修复] Dio异常: $e');
      return null;
    } catch (e) {
      if (cancelToken.isCancelled) return null;
      _errorMessage = '元数据修复失败: $e';
      AppLogger.instance.debug('[元数据修复] 异常: $e');
      return null;
    } finally {
      if (!cancelToken.isCancelled) {
        _isFixingMetadata = false;
        notifyListeners();
      }
    }
  }

  /// 更新书籍信息
  Future<bool> updateBook(Book updatedBook) async {
    try {
      if (_isInBookshelf) await _bookRepository.updateBook(updatedBook);
      _book = updatedBook;
      notifyListeners();
      return true;
    } catch (e) {
      _errorMessage = '更新失败: $e';
      AppLogger.instance.debug('Error updating book: $e');
      notifyListeners();
      return false;
    }
  }

  /// 更新书源的Cookies
  Future<bool> updateBookSourceCookies(String cookies) async {
    if (_bookSource == null) return false;

    try {
      await _bookSourceRepository.updateCookies(
        _bookSource!.bookSourceUrl,
        cookies,
      );
      _bookSource = _bookSource!.copyWith(cookies: cookies);
      notifyListeners();
      return true;
    } catch (e) {
      _errorMessage = '更新Cookies失败: $e';
      AppLogger.instance.debug('Error updating cookies: $e');
      notifyListeners();
      return false;
    }
  }

  /// 删除书籍
  /// [deleteCache] 是否删除缓存（章节和阅读记录）
  Future<bool> deleteBook({bool deleteCache = false}) async {
    if (_book == null || !_isInBookshelf) return false;

    try {
      // 删除书籍记录
      await _bookRepository.deleteBook(_book!.bookUrl);
      _isInBookshelf = false;

      if (deleteCache) {
        // await _chapterRepository.deleteChaptersByBookUrl(_book!.bookUrl);
        // await _readingProgressRepository.deleteProgress(_book!.bookUrl);
      }

      return true;
    } catch (e) {
      _errorMessage = '删除失败: $e';
      AppLogger.instance.debug('Error deleting book: $e');
      notifyListeners();
      return false;
    }
  }

  /// Prepare a selected search route without enrichment or source fallback.
  void prepareSearchBookForShelf(SearchBook searchBook) =>
      prepareBookForShelf(_createBookFromSearchBook(searchBook));

  void prepareBookForShelf(Book book) {
    _cancelEditionRequests();
    _isLoading = false;
    _book = book;
    _bookSource = null;
    _isInBookshelf = false;
    notifyListeners();
  }

  Future<VerifiedShelfResult> addVerifiedBook(CancelToken cancelToken) async {
    final book = _book;
    final chapters = _chapterRepository;
    if (book == null || chapters == null) {
      throw StateError('加架前需要加载书籍和目录仓储');
    }
    if (_shelfAddToken != null) {
      return (
        status: VerifiedShelfStatus.cancelled,
        book: null,
        error: null,
        loginSource: null,
      );
    }
    _shelfAddToken = cancelToken;
    try {
      final details = _pendingDetails;
      final result =
          await VerifiedShelfService(
            books: _bookRepository,
            chapters: chapters,
            sources: _bookSourceRepository,
            sourceService: _bookSourceService,
          ).add(
            book,
            cancelToken,
            pendingDetails:
                details != null &&
                    !details.token.isCancelled &&
                    details.origin == book.origin &&
                    details.url == book.bookUrl
                ? details.request
                : null,
          );
      if (result.book != null &&
          _book?.bookUrl == book.bookUrl &&
          _book?.origin == book.origin &&
          !cancelToken.isCancelled) {
        _book = result.book;
        _isInBookshelf = true;
        notifyListeners();
      }
      return result;
    } finally {
      _shelfAddToken = null;
    }
  }

  /// Adds the loaded book; false means it was already present.
  Future<bool> addToBookshelf() async {
    final book = _book;
    if (book == null) throw StateError('书籍信息未加载');
    if (BookType.isWebFile(book.type, book.origin)) {
      throw StateError('文件书籍需要先下载');
    }

    final inserted = await _bookRepository.insertBookIfAbsent(book);
    if (!inserted) {
      final existing = await _bookRepository.getBookByUrl(book.bookUrl);
      if (existing != null && existing.origin != book.origin) {
        throw StateError('同一书址的另一书源版本已在书架');
      }
      _book = existing ?? book;
    }
    _isInBookshelf = true;
    notifyListeners();
    return inserted;
  }

  /// 加入/移出书架
  Future<bool> toggleBookshelf() async {
    if (_book == null) return false;

    try {
      if (_isInBookshelf) {
        // 书架内：移出书架（删除书籍记录）
        await _bookRepository.deleteBook(_book!.bookUrl);
        _isInBookshelf = false;
        notifyListeners();
      } else {
        await addToBookshelf();
      }

      return true;
    } catch (e) {
      _errorMessage = '操作失败: $e';
      AppLogger.instance.debug('Error toggling bookshelf: $e');
      notifyListeners();
      return false;
    }
  }

  /// 为已验证的书籍准备阅读，续读使用同一书源的最新书架记录。
  Future<Book?> prepareBookForRead(Book validatedBook) async {
    final initialBook = _book;
    final cancelToken = _cancellation.createToken('prepareBookForRead');
    try {
      final stored = await _bookRepository.getBookByUrl(validatedBook.bookUrl);
      if (cancelToken.isCancelled) return null;
      final shelved = _sameBookIdentity(stored, validatedBook) ? stored : null;
      final currentBook = _book;
      final matchesCurrent = _sameBookIdentity(currentBook, validatedBook);
      final ready = shelved ?? (matchesCurrent ? currentBook! : validatedBook);
      // A cached TOC can open its book while the detail page switches sources.
      // Keep the prepared book separate from any newer detail state.
      if (matchesCurrent && identical(currentBook, initialBook)) {
        _book = ready;
        _isInBookshelf = shelved != null;
        notifyListeners();
      }
      return shelved != null || ready.origin == 'local'
          ? ready
          : _trialBook(ready);
    } catch (e) {
      if (cancelToken.isCancelled) return null;
      AppLogger.instance.debug('Error preparing book for read: $e');
      if (identical(_book, initialBook) &&
          _sameBookIdentity(initialBook, validatedBook)) {
        _errorMessage = '读取书籍失败: $e';
        notifyListeners();
      }
      return null;
    }
  }

  static Book _trialBook(Book book) => book.copyWith(
    bookUrl: TrialBookUrl.scoped(book.bookUrl, book.origin),
    tocUrl: book.tocUrl.trim().isEmpty ? book.bookUrl : book.tocUrl,
  );

  static bool _sameBookIdentity(Book? current, Book expected) =>
      current?.bookUrl == expected.bookUrl &&
      current?.origin == expected.origin;

  /// 获取显示用的封面URL（优先使用自定义封面）
  String? get displayCoverUrl {
    if (_book == null) return null;
    return _book!.customCoverUrl ?? _book!.coverUrl;
  }

  /// 获取显示用的简介（优先使用自定义简介）
  String? get displayIntro {
    if (_book == null) return null;
    return _book!.customIntro ?? _book!.intro;
  }

  /// 是否在书架中
  bool get isInBookshelf {
    if (_book == null) return false;
    return _isInBookshelf;
  }

  static const _chapterValidationKey = 'validateChapters';
  static const _cancelledValidation = (
    success: false,
    validatedBook: null,
    chapters: <BookChapter>[],
    errorMessage: '验证已取消',
  );

  // 章节验证状态
  bool _isValidatingChapters = false;
  bool get isValidatingChapters => _isValidatingChapters;

  /// 验证章节是否可用
  ///
  /// 在进入阅读页或加入书架前调用，确保书籍有可用的章节
  /// 返回值：
  /// - success: 是否验证成功
  /// - validatedBook: 章节对应的书籍（验证成功时）
  /// - chapters: 获取到的章节列表（验证成功时）
  /// - errorMessage: 错误信息（验证失败时）
  Future<
    ({
      bool success,
      Book? validatedBook,
      List<BookChapter> chapters,
      String? errorMessage,
    })
  >
  validateChaptersAvailable({Future<void>? beforeRemote}) async {
    final book = _book;
    if (book == null) {
      return (
        success: false,
        validatedBook: null,
        chapters: <BookChapter>[],
        errorMessage: '书籍信息未加载',
      );
    }

    // 本地书籍暂时跳过验证（需要单独处理）
    if (book.origin == 'local') {
      return (
        success: true,
        validatedBook: book,
        chapters: <BookChapter>[],
        errorMessage: null,
      );
    }

    final cancelToken = _cancellation.createToken(_chapterValidationKey);
    _isValidatingChapters = true;
    _isFixingMetadata = false;
    _errorMessage = null;
    _needsLoginException = null;
    _clearLoginBlockedRequest();
    notifyListeners();

    return Future.any([
      _validateChapters(book, cancelToken, beforeRemote),
      cancelToken.whenCancel.then((_) => _cancelledValidation),
    ]);
  }

  Future<
    ({
      bool success,
      Book? validatedBook,
      List<BookChapter> chapters,
      String? errorMessage,
    })
  >
  _validateChapters(
    Book book,
    CancelToken cancelToken,
    Future<void>? beforeRemote,
  ) async {
    try {
      if (cancelToken.isCancelled) return _cancelledValidation;
      final shelved = await _bookRepository.getBookByUrl(book.bookUrl);
      if (cancelToken.isCancelled) return _cancelledValidation;
      var isShelved = _sameBookIdentity(shelved, book);
      if (_sameBookIdentity(_book, book)) _isInBookshelf = isShelved;
      final directoryBook = isShelved ? shelved! : _trialBook(book);
      if (_chapterRepository != null) {
        final cachedChapters = await _chapterRepository.getChaptersByBookUrl(
          directoryBook.bookUrl,
          orderBy: 'index_num ASC',
        );
        if (cancelToken.isCancelled) return _cancelledValidation;
        // A nonempty prefix or a gapped TOC is not a complete offline copy.
        // Never clear it while attempting to repair the missing entries.
        final usable =
            cachedChapters.isNotEmpty &&
            cachedChapters.length >= directoryBook.totalChapterNum &&
            cachedChapters.indexed.every((entry) => entry.$1 == entry.$2.index);
        if (usable) {
          AppLogger.instance.debug('[章节验证] 从数据库获取到 ${cachedChapters.length} 章');
          return (
            success: true,
            validatedBook: book,
            chapters: cachedChapters,
            errorMessage: null,
          );
        }
      }

      // Wait for enrichment only when a remote TOC is needed. Enrichment can
      // replace the source and TOC URL, so use the resulting book for the fetch.
      if (beforeRemote != null) {
        await beforeRemote;
        if (cancelToken.isCancelled) return _cancelledValidation;
        final enriched = _book!;
        if (!_sameBookIdentity(enriched, book)) {
          final stored = await _bookRepository.getBookByUrl(enriched.bookUrl);
          if (cancelToken.isCancelled) return _cancelledValidation;
          isShelved = _sameBookIdentity(stored, enriched);
        }
        book = enriched;
      }
      if (!_sameBookIdentity(_book, book)) return _cancelledValidation;
      _isInBookshelf = isShelved;
      _cancellation.cancelScope('bookInfo');

      // 目录为空或不完整，获取成功后再替换。
      final source = _bookSource?.bookSourceUrl == book.origin
          ? _bookSource
          : await _bookSourceRepository.getBookSourceByUrl(book.origin);
      if (cancelToken.isCancelled) return _cancelledValidation;
      _bookSource = source;

      if (source == null) {
        _errorMessage = '书源不存在';
        return (
          success: false,
          validatedBook: null,
          chapters: <BookChapter>[],
          errorMessage: '书源不存在，无法获取章节',
        );
      }

      // 验证元数据
      if (!BookMetadataSanitizer.isBookMetadataValid(book)) {
        AppLogger.instance.debug('[章节验证] 元数据无效，尝试修复...');
        final fixedBook = await _ensureMetadataReady(
          book,
          validationToken: cancelToken,
        );
        if (cancelToken.isCancelled) return _cancelledValidation;
        if (fixedBook == null) {
          _errorMessage = '元数据无效，无法获取章节';
          return (
            success: false,
            validatedBook: null,
            chapters: <BookChapter>[],
            errorMessage: '书籍元数据无效，无法获取目录链接',
          );
        }
        _book = book = fixedBook;
      }

      // 从书源获取章节列表
      AppLogger.instance.debug('[章节验证] 从书源获取章节...');
      final chapters = await _bookSourceService.getChapterList(
        source,
        book,
        cancelToken: cancelToken,
      );
      if (cancelToken.isCancelled) return _cancelledValidation;

      if (chapters.isEmpty) {
        _errorMessage = '书源返回的章节列表为空';
        return (
          success: false,
          validatedBook: null,
          chapters: <BookChapter>[],
          errorMessage: '无法获取章节列表，请尝试换源',
        );
      }

      AppLogger.instance.debug('[章节验证] 成功获取 ${chapters.length} 章');

      if (_chapterRepository != null) {
        final updated = await _chapterRepository.replaceToc(
          isShelved ? book : _trialBook(book),
          chapters,
          cancelToken: cancelToken,
          reversed: BookType.isAudio(book.type) ? false : null,
        );
        if (cancelToken.isCancelled) return _cancelledValidation;
        if (!_sameBookIdentity(_book, book)) {
          return _cancelledValidation;
        }
        // Preserve detail enrichment that completed while the TOC was loading.
        _book = book = _book!.copyWith(
          totalChapterNum: updated.totalChapterNum,
          latestChapterTitle: updated.latestChapterTitle,
          durChapterIndex: updated.durChapterIndex,
          durChapterTitle: updated.durChapterTitle,
          durChapterPos: updated.durChapterPos,
        );
      }

      return (
        success: true,
        validatedBook: book,
        chapters: chapters,
        errorMessage: null,
      );
    } on NeedsLoginException catch (e) {
      if (cancelToken.isCancelled) return _cancelledValidation;
      _needsLoginException = e;
      _loginBlockedRequest = _LoginBlockedRequest.chapters;
      _loginBlockedSource = e.bookSourceUrl;
      _errorMessage = e.userFriendlyMessage;
      return (
        success: false,
        validatedBook: null,
        chapters: <BookChapter>[],
        errorMessage: e.userFriendlyMessage,
      );
    } on DioException catch (e) {
      if (cancelToken.isCancelled || e.type == DioExceptionType.cancel) {
        return _cancelledValidation;
      }
      final msg = '网络请求失败: ${e.message}';
      _errorMessage = msg;
      return (
        success: false,
        validatedBook: null,
        chapters: <BookChapter>[],
        errorMessage: msg,
      );
    } catch (e) {
      if (cancelToken.isCancelled) return _cancelledValidation;
      final msg = '获取章节失败: $e';
      _errorMessage = msg;
      AppLogger.instance.error('[章节验证] 异常: $e');
      return (
        success: false,
        validatedBook: null,
        chapters: <BookChapter>[],
        errorMessage: msg,
      );
    } finally {
      if (!cancelToken.isCancelled) {
        _isValidatingChapters = false;
        notifyListeners();
      }
    }
  }

  void cancelChapterValidation() {
    if (!_isValidatingChapters) return;
    _cancellation.cancel(_chapterValidationKey);
    _isValidatingChapters = false;
    _isFixingMetadata = false;
    notifyListeners();
  }

  /// 清除错误信息
  void clearError() {
    _errorMessage = null;
    notifyListeners();
  }

  /// 清除登录异常（用于关闭登录引导状态）
  void clearNeedsLoginException() {
    _needsLoginException = null;
    _clearLoginBlockedRequest();
    notifyListeners();
  }

  /// 取消所有进行中的请求
  void cancelAllRequests() {
    _shelfAddToken?.cancel('User cancelled');
    _cancellation.cancelAll(reason: 'User cancelled');
    _isValidatingChapters = false;
    _isLoading = false;
    _isRefreshing = false;
    _isFixingMetadata = false;
    notifyListeners();
  }

  /// 重置状态
  void reset() {
    // 取消所有进行中的请求
    _shelfAddToken?.cancel('Provider reset');
    _cancellation.cancelAll(reason: 'Provider reset');
    _isValidatingChapters = false;
    _isFixingMetadata = false;

    _book = null;
    _bookSource = null;
    _isInBookshelf = false;
    _isLoading = false;
    _isRefreshing = false;
    _errorMessage = null;
    notifyListeners();
  }

  @override
  void dispose() {
    _shelfAddToken?.cancel('BookInfoProvider disposed');
    // 取消所有进行中的请求
    _cancellation.cancelAll(reason: 'Provider disposed');
    super.dispose();
  }
}

/// 书源尝试获取书籍信息的结果
class _FetchBookInfoResult {
  final Book? book;
  final BookSource? bookSource;
  final NeedsLoginException? needsLoginException;

  _FetchBookInfoResult({
    required this.book,
    required this.bookSource,
    required this.needsLoginException,
  });
}
