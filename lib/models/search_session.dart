import 'dart:convert';
import 'package:legado_ios/models/book_source_candidate.dart';
import 'package:legado_ios/models/search_book.dart';
import 'package:legado_ios/models/search_options.dart';

/// 搜索会话状态枚举
enum SearchSessionStatus {
  /// 空闲状态
  idle,

  /// 搜索进行中
  running,

  /// 已暂停
  paused,

  /// 已完成
  completed,

  /// 出错
  error,
}

/// 搜索会话模型
/// 用于持久化搜索状态，支持暂停/恢复和结果缓存
class SearchSession {
  /// 唯一标识符
  final String id;

  /// 搜索关键词
  final String keyword;

  /// 搜索结果列表
  final List<SearchBook> results;

  /// 会话状态
  final SearchSessionStatus status;

  /// 搜索进度（0.0 - 1.0）
  final double progress;

  /// 已完成的书源数量
  final int completedSourceCount;

  /// 总书源数量
  final int totalSourceCount;

  /// 当前批次起始索引（用于恢复搜索）
  final int currentBatchStart;

  /// 创建时间
  final DateTime createdAt;

  /// 最后更新时间
  final DateTime updatedAt;

  /// 错误信息（如有）
  final String? errorMessage;

  /// 搜索配置快照（有效并发数等）
  final int batchSize;

  /// Frozen per-search request limits. Null means this snapshot predates the
  /// fields and should use the current setting when it is restored.
  final int? maxBooksPerSource;
  final int? searchTimeoutSeconds;
  final int? resultBatchSize;

  /// 已处理的书源URL列表（用于恢复时跳过）
  final Set<String> processedSourceUrls;

  /// Versioned execution snapshot. Version 1 and older did not preserve scope
  /// or the actual source queue, so they remain viewable but cannot be resumed.
  final int snapshotVersion;
  final List<String> sourceUrls;
  final List<String> waveSourceUrls;
  final Map<String, int> sourceNextPages;
  final Map<String, String> sourcePageFingerprints;
  final Map<String, Set<String>> sourcePageFingerprintHistory;
  final Map<String, int> sourceResultCounts;
  final Map<String, String> sourceFingerprints;
  final BookSearchOptions? options;
  final bool precisionSearch;
  final int currentPage;
  final String sortType;

  const SearchSession({
    required this.id,
    required this.keyword,
    required this.results,
    required this.status,
    required this.progress,
    required this.completedSourceCount,
    required this.totalSourceCount,
    required this.currentBatchStart,
    required this.createdAt,
    required this.updatedAt,
    this.errorMessage,
    this.batchSize = 20,
    this.maxBooksPerSource,
    this.searchTimeoutSeconds,
    this.resultBatchSize,
    this.processedSourceUrls = const {},
    this.snapshotVersion = 2,
    this.sourceUrls = const [],
    this.waveSourceUrls = const [],
    this.sourceNextPages = const {},
    this.sourcePageFingerprints = const {},
    this.sourcePageFingerprintHistory = const {},
    this.sourceResultCounts = const {},
    this.sourceFingerprints = const {},
    this.options,
    this.precisionSearch = true,
    this.currentPage = 1,
    this.sortType = 'defaultOrder',
  });

  /// 创建新的搜索会话
  factory SearchSession.create({
    required String keyword,
    required int totalSourceCount,
    int batchSize = 20,
  }) {
    final now = DateTime.now();
    return SearchSession(
      id: '${now.millisecondsSinceEpoch}_${keyword.hashCode}',
      keyword: keyword,
      results: const [],
      status: SearchSessionStatus.idle,
      progress: 0.0,
      completedSourceCount: 0,
      totalSourceCount: totalSourceCount,
      currentBatchStart: 0,
      createdAt: now,
      updatedAt: now,
      batchSize: batchSize,
      processedSourceUrls: const {},
    );
  }

  /// 从 JSON 反序列化
  factory SearchSession.fromJson(Map<String, dynamic> json) {
    return SearchSession(
      id: json['id'] as String,
      keyword: json['keyword'] as String,
      results:
          (json['results'] as List<dynamic>?)?.map((value) {
            final item = value as Map<String, dynamic>;
            final book = SearchBook.fromJson(item);
            final candidates = (item['sourceCandidates'] as List<dynamic>?)
                ?.map(
                  (candidate) => BookSourceCandidate.fromJson(
                    candidate as Map<String, dynamic>,
                  ),
                )
                .toList();
            final origins = (item['origins'] as List<dynamic>?)
                ?.map((origin) => origin as String)
                .toSet();
            return book.copyWith(
              sourceCandidates: candidates,
              origins: origins,
              mergedLatestChapterTime: item['mergedLatestChapterTime'] as int?,
            );
          }).toList() ??
          const [],
      status: SearchSessionStatus.values.firstWhere(
        (e) => e.name == json['status'],
        orElse: () => SearchSessionStatus.idle,
      ),
      progress: (json['progress'] as num?)?.toDouble() ?? 0.0,
      completedSourceCount: json['completedSourceCount'] as int? ?? 0,
      totalSourceCount: json['totalSourceCount'] as int? ?? 0,
      currentBatchStart: json['currentBatchStart'] as int? ?? 0,
      createdAt: DateTime.parse(json['createdAt'] as String),
      updatedAt: DateTime.parse(json['updatedAt'] as String),
      errorMessage: json['errorMessage'] as String?,
      batchSize: json['batchSize'] as int? ?? 20,
      maxBooksPerSource: json['maxBooksPerSource'] as int?,
      searchTimeoutSeconds: json['searchTimeoutSeconds'] as int?,
      resultBatchSize: json['resultBatchSize'] as int?,
      processedSourceUrls:
          (json['processedSourceUrls'] as List<dynamic>?)
              ?.map((e) => e as String)
              .toSet() ??
          const {},
      snapshotVersion: json['snapshotVersion'] as int? ?? 1,
      sourceUrls:
          (json['sourceUrls'] as List<dynamic>?)
              ?.map((url) => url as String)
              .toList() ??
          const [],
      waveSourceUrls:
          (json['waveSourceUrls'] as List<dynamic>?)
              ?.map((url) => url as String)
              .toList() ??
          const [],
      sourceNextPages:
          (json['sourceNextPages'] as Map<String, dynamic>?)?.map(
            (key, value) => MapEntry(key, (value as num).toInt()),
          ) ??
          const {},
      sourcePageFingerprints:
          (json['sourcePageFingerprints'] as Map<String, dynamic>?)?.map(
            (key, value) => MapEntry(key, value as String),
          ) ??
          const {},
      sourcePageFingerprintHistory:
          (json['sourcePageFingerprintHistory'] as Map<String, dynamic>?)?.map(
            (key, value) => MapEntry(
              key,
              (value as List<dynamic>).map((item) => item as String).toSet(),
            ),
          ) ??
          (json['sourcePageFingerprints'] as Map<String, dynamic>?)?.map(
            (key, value) => MapEntry(key, <String>{value as String}),
          ) ??
          const {},
      sourceResultCounts:
          (json['sourceResultCounts'] as Map<String, dynamic>?)?.map(
            (key, value) => MapEntry(key, (value as num).toInt()),
          ) ??
          const {},
      sourceFingerprints:
          (json['sourceFingerprints'] as Map<String, dynamic>?)?.map(
            (key, value) => MapEntry(key, value as String),
          ) ??
          const {},
      options: _optionsFromJson(json['options'] as Map<String, dynamic>?),
      precisionSearch: json['precisionSearch'] as bool? ?? true,
      currentPage: json['currentPage'] as int? ?? 1,
      sortType: json['sortType'] as String? ?? 'defaultOrder',
    );
  }

  /// 序列化为 JSON
  Map<String, dynamic> toJson() {
    return {
      'id': id,
      'keyword': keyword,
      'results': results
          .map(
            (book) => {
              ...book.toJson(),
              'origins': book.origins.toList(),
              if (book.mergedLatestChapterTime != null)
                'mergedLatestChapterTime': book.mergedLatestChapterTime,
              'sourceCandidates': book.sourceCandidates
                  .map((candidate) => candidate.toJson())
                  .toList(),
            },
          )
          .toList(),
      'status': status.name,
      'progress': progress,
      'completedSourceCount': completedSourceCount,
      'totalSourceCount': totalSourceCount,
      'currentBatchStart': currentBatchStart,
      'createdAt': createdAt.toIso8601String(),
      'updatedAt': updatedAt.toIso8601String(),
      'errorMessage': errorMessage,
      'batchSize': batchSize,
      'maxBooksPerSource': maxBooksPerSource,
      'searchTimeoutSeconds': searchTimeoutSeconds,
      'resultBatchSize': resultBatchSize,
      'processedSourceUrls': processedSourceUrls.toList(),
      'snapshotVersion': snapshotVersion,
      'sourceUrls': sourceUrls,
      'waveSourceUrls': waveSourceUrls,
      'sourceNextPages': sourceNextPages,
      'sourcePageFingerprints': sourcePageFingerprints,
      'sourcePageFingerprintHistory': sourcePageFingerprintHistory.map(
        (key, value) => MapEntry(key, value.toList()),
      ),
      'sourceResultCounts': sourceResultCounts,
      'sourceFingerprints': sourceFingerprints,
      'options': _optionsToJson(options),
      'precisionSearch': precisionSearch,
      'currentPage': currentPage,
      'sortType': sortType,
    };
  }

  /// 复制并修改
  SearchSession copyWith({
    String? id,
    String? keyword,
    List<SearchBook>? results,
    SearchSessionStatus? status,
    double? progress,
    int? completedSourceCount,
    int? totalSourceCount,
    int? currentBatchStart,
    DateTime? createdAt,
    DateTime? updatedAt,
    String? errorMessage,
    int? batchSize,
    int? maxBooksPerSource,
    int? searchTimeoutSeconds,
    int? resultBatchSize,
    Set<String>? processedSourceUrls,
    int? snapshotVersion,
    List<String>? sourceUrls,
    List<String>? waveSourceUrls,
    Map<String, int>? sourceNextPages,
    Map<String, String>? sourcePageFingerprints,
    Map<String, Set<String>>? sourcePageFingerprintHistory,
    Map<String, int>? sourceResultCounts,
    Map<String, String>? sourceFingerprints,
    BookSearchOptions? options,
    bool? precisionSearch,
    int? currentPage,
    String? sortType,
  }) {
    return SearchSession(
      id: id ?? this.id,
      keyword: keyword ?? this.keyword,
      results: results ?? this.results,
      status: status ?? this.status,
      progress: progress ?? this.progress,
      completedSourceCount: completedSourceCount ?? this.completedSourceCount,
      totalSourceCount: totalSourceCount ?? this.totalSourceCount,
      currentBatchStart: currentBatchStart ?? this.currentBatchStart,
      createdAt: createdAt ?? this.createdAt,
      updatedAt: updatedAt ?? DateTime.now(),
      errorMessage: errorMessage ?? this.errorMessage,
      batchSize: batchSize ?? this.batchSize,
      maxBooksPerSource: maxBooksPerSource ?? this.maxBooksPerSource,
      searchTimeoutSeconds: searchTimeoutSeconds ?? this.searchTimeoutSeconds,
      resultBatchSize: resultBatchSize ?? this.resultBatchSize,
      processedSourceUrls: processedSourceUrls ?? this.processedSourceUrls,
      snapshotVersion: snapshotVersion ?? this.snapshotVersion,
      sourceUrls: sourceUrls ?? this.sourceUrls,
      waveSourceUrls: waveSourceUrls ?? this.waveSourceUrls,
      sourceNextPages: sourceNextPages ?? this.sourceNextPages,
      sourcePageFingerprints:
          sourcePageFingerprints ?? this.sourcePageFingerprints,
      sourcePageFingerprintHistory:
          sourcePageFingerprintHistory ?? this.sourcePageFingerprintHistory,
      sourceResultCounts: sourceResultCounts ?? this.sourceResultCounts,
      sourceFingerprints: sourceFingerprints ?? this.sourceFingerprints,
      options: options ?? this.options,
      precisionSearch: precisionSearch ?? this.precisionSearch,
      currentPage: currentPage ?? this.currentPage,
      sortType: sortType ?? this.sortType,
    );
  }

  /// 是否可以恢复
  bool get canResume =>
      status == SearchSessionStatus.paused &&
      snapshotVersion >= 2 &&
      processedSourceUrls.length <
          (waveSourceUrls.isEmpty ? totalSourceCount : waveSourceUrls.length);

  /// 是否正在运行
  bool get isRunning => status == SearchSessionStatus.running;

  /// 是否已完成
  bool get isCompleted => status == SearchSessionStatus.completed;

  /// 是否已暂停
  bool get isPaused => status == SearchSessionStatus.paused;

  /// 获取剩余书源数量
  int get remainingSourceCount => totalSourceCount - completedSourceCount;

  /// 获取进度百分比字符串
  String get progressPercent => '${(progress * 100).toStringAsFixed(0)}%';

  static Map<String, dynamic>? _optionsToJson(BookSearchOptions? options) {
    if (options == null) return null;
    return {
      'scope': options.scope.name,
      'sourceUrl': options.sourceUrl,
      'groupName': options.groupName,
      if (options.groupNames != null) 'groupNames': options.groupNames,
      'sourceUrls': options.sourceUrls,
      'sourceType': options.sourceType?.name,
    };
  }

  static BookSearchOptions? _optionsFromJson(Map<String, dynamic>? json) {
    if (json == null) return null;
    final scope = SearchScope.values.firstWhere(
      (value) => value.name == json['scope'],
      orElse: () => SearchScope.all,
    );
    final typeName = json['sourceType'] as String?;
    final type = typeName == null
        ? null
        : BookSourceType.values.firstWhere(
            (value) => value.name == typeName,
            orElse: () => BookSourceType.text,
          );
    switch (scope) {
      case SearchScope.all:
        return BookSearchOptions.all(type: type);
      case SearchScope.singleSource:
        final url = json['sourceUrl'] as String?;
        return url == null
            ? null
            : BookSearchOptions.singleSource(url, type: type);
      case SearchScope.group:
        final group = json['groupName'] as String?;
        return group == null
            ? null
            : BookSearchOptions.group(group, type: type);
      case SearchScope.customList:
        final urls = (json['sourceUrls'] as List<dynamic>?)
            ?.map((value) => value as String)
            .toList();
        return urls == null
            ? null
            : BookSearchOptions.customList(
                urls,
                type: type,
                groupNames: (json['groupNames'] as List?)?.cast<String>(),
              );
    }
  }

  /// 获取状态描述
  String get statusDescription {
    switch (status) {
      case SearchSessionStatus.idle:
        return '准备中';
      case SearchSessionStatus.running:
        return '搜索中 $progressPercent';
      case SearchSessionStatus.paused:
        return '已暂停 ($completedSourceCount/$totalSourceCount)';
      case SearchSessionStatus.completed:
        return '已完成';
      case SearchSessionStatus.error:
        return '出错: ${errorMessage ?? "未知错误"}';
    }
  }

  @override
  String toString() {
    return 'SearchSession(id: $id, keyword: $keyword, status: $status, '
        'results: ${results.length}, progress: $progressPercent)';
  }

  /// 序列化为 JSON 字符串
  String toJsonString() => jsonEncode(toJson());

  /// 从 JSON 字符串反序列化
  static SearchSession fromJsonString(String jsonString) {
    return SearchSession.fromJson(
      jsonDecode(jsonString) as Map<String, dynamic>,
    );
  }
}
