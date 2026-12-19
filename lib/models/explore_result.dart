import 'package:legado_ios/models/search_book.dart';

/// 发现结果错误类型
enum ExploreErrorType {
  /// 网络错误或超时
  networkError,

  /// 规则不匹配或站点结构变更
  ruleMismatch,

  /// 防爬未通过(Cloudflare/登录/探针页)
  antiBotBlocked,

  /// 未知错误
  unknown,
}

/// 发现结果模型
class ExploreResult {
  /// 书籍列表
  final List<SearchBook> books;

  /// 下一页URL
  final String? nextPageUrl;

  /// 是否有更多内容
  final bool hasMore;

  /// 当前页码
  final int currentPage;

  /// 错误信息
  final String? error;

  /// 错误类型
  final ExploreErrorType? errorType;

  const ExploreResult({
    required this.books,
    this.nextPageUrl,
    required this.hasMore,
    required this.currentPage,
    this.error,
    this.errorType,
  });

  /// 创建空结果
  factory ExploreResult.empty() {
    return const ExploreResult(books: [], hasMore: false, currentPage: 0);
  }

  /// 创建成功结果
  factory ExploreResult.success({
    required List<SearchBook> books,
    String? nextPageUrl,
    required int currentPage,
  }) {
    return ExploreResult(
      books: books,
      nextPageUrl: nextPageUrl,
      hasMore: nextPageUrl != null && books.isNotEmpty,
      currentPage: currentPage,
    );
  }

  /// 创建错误结果
  factory ExploreResult.error({
    required String error,
    ExploreErrorType errorType = ExploreErrorType.unknown,
    int currentPage = 0,
  }) {
    return ExploreResult(
      books: const [],
      hasMore: false,
      currentPage: currentPage,
      error: error,
      errorType: errorType,
    );
  }

  /// 是否成功
  bool get isSuccess => error == null;

  /// 是否为空
  bool get isEmpty => books.isEmpty;

  /// 书籍数量
  int get bookCount => books.length;

  /// 合并结果（用于分页加载）
  ExploreResult merge(ExploreResult other) {
    final allBooks = [...books];

    // 去重：根据 bookUrl 和 origin 去重
    final existingKeys = books.map((b) => b.fullBookKey).toSet();
    for (final book in other.books) {
      if (!existingKeys.contains(book.fullBookKey)) {
        allBooks.add(book);
      }
    }

    return ExploreResult(
      books: allBooks,
      nextPageUrl: other.nextPageUrl,
      hasMore: other.hasMore,
      currentPage: other.currentPage,
      error: other.error,
    );
  }

  ExploreResult copyWith({
    List<SearchBook>? books,
    String? nextPageUrl,
    bool? hasMore,
    int? currentPage,
    String? error,
    ExploreErrorType? errorType,
  }) {
    return ExploreResult(
      books: books ?? this.books,
      nextPageUrl: nextPageUrl ?? this.nextPageUrl,
      hasMore: hasMore ?? this.hasMore,
      currentPage: currentPage ?? this.currentPage,
      error: error ?? this.error,
      errorType: errorType ?? this.errorType,
    );
  }

  @override
  String toString() {
    return 'ExploreResult(books: ${books.length}, currentPage: $currentPage, hasMore: $hasMore, error: $error, errorType: $errorType)';
  }

  @override
  bool operator ==(Object other) {
    if (identical(this, other)) return true;
    return other is ExploreResult &&
        other.books.length == books.length &&
        other.currentPage == currentPage &&
        other.hasMore == hasMore &&
        other.error == error &&
        other.errorType == errorType;
  }

  @override
  int get hashCode =>
      Object.hash(books.length, currentPage, hasMore, error, errorType);
}
