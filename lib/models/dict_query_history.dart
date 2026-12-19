import 'package:json_annotation/json_annotation.dart';

part 'dict_query_history.g.dart';

/// Dictionary query history model
/// Stores user's word lookup history
@JsonSerializable()
class DictQueryHistory {
  // Query word (primary key)
  final String word;

  // Query timestamp
  @JsonKey(name: 'query_time')
  final int queryTime;

  // Query count
  @JsonKey(name: 'query_count')
  final int queryCount;

  // Dictionary name used for last query
  @JsonKey(name: 'dict_name')
  final String dictName;

  const DictQueryHistory({
    required this.word,
    required this.queryTime,
    this.queryCount = 1,
    this.dictName = '',
  });

  /// Create a new query history
  factory DictQueryHistory.create({
    required String word,
    String dictName = '',
  }) {
    return DictQueryHistory(
      word: word,
      queryTime: DateTime.now().millisecondsSinceEpoch,
      queryCount: 1,
      dictName: dictName,
    );
  }

  factory DictQueryHistory.fromJson(Map<String, dynamic> json) =>
      _$DictQueryHistoryFromJson(json);

  Map<String, dynamic> toJson() => _$DictQueryHistoryToJson(this);

  DictQueryHistory copyWith({
    String? word,
    int? queryTime,
    int? queryCount,
    String? dictName,
  }) {
    return DictQueryHistory(
      word: word ?? this.word,
      queryTime: queryTime ?? this.queryTime,
      queryCount: queryCount ?? this.queryCount,
      dictName: dictName ?? this.dictName,
    );
  }

  /// Increment query count and update time
  DictQueryHistory incrementCount({String? dictName}) {
    return copyWith(
      queryTime: DateTime.now().millisecondsSinceEpoch,
      queryCount: queryCount + 1,
      dictName: dictName ?? this.dictName,
    );
  }

  /// Get query time as DateTime
  DateTime get queryDateTime => DateTime.fromMillisecondsSinceEpoch(queryTime);

  /// Get formatted query time
  String get formattedQueryTime {
    final dateTime = queryDateTime;
    final now = DateTime.now();
    final diff = now.difference(dateTime);

    if (diff.inMinutes < 1) {
      return '刚刚';
    } else if (diff.inHours < 1) {
      return '${diff.inMinutes}分钟前';
    } else if (diff.inDays < 1) {
      return '${diff.inHours}小时前';
    } else if (diff.inDays < 7) {
      return '${diff.inDays}天前';
    } else {
      return '${dateTime.year}-${dateTime.month.toString().padLeft(2, '0')}-${dateTime.day.toString().padLeft(2, '0')}';
    }
  }

  @override
  String toString() {
    return 'DictQueryHistory(word: $word, queryCount: $queryCount)';
  }

  @override
  bool operator ==(Object other) {
    if (identical(this, other)) return true;
    return other is DictQueryHistory && other.word == word;
  }

  @override
  int get hashCode => word.hashCode;
}
