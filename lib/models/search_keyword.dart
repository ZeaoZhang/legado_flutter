import 'package:json_annotation/json_annotation.dart';

part 'search_keyword.g.dart';

@JsonSerializable()
class SearchKeyword {
  // 搜索关键词（主键）
  final String word;

  // 使用次数
  final int usage;

  // 最后使用时间
  @JsonKey(name: 'last_use_time')
  final int lastUseTime;

  const SearchKeyword({
    required this.word,
    this.usage = 1,
    required this.lastUseTime,
  });

  // 创建新搜索关键词
  factory SearchKeyword.create(String word) {
    return SearchKeyword(
      word: word,
      usage: 1,
      lastUseTime: DateTime.now().millisecondsSinceEpoch,
    );
  }

  factory SearchKeyword.fromJson(Map<String, dynamic> json) =>
      _$SearchKeywordFromJson(json);

  Map<String, dynamic> toJson() => _$SearchKeywordToJson(this);

  SearchKeyword copyWith({String? word, int? usage, int? lastUseTime}) {
    return SearchKeyword(
      word: word ?? this.word,
      usage: usage ?? this.usage,
      lastUseTime: lastUseTime ?? this.lastUseTime,
    );
  }

  // 增加使用次数
  SearchKeyword incrementUsage() {
    return copyWith(
      usage: usage + 1,
      lastUseTime: DateTime.now().millisecondsSinceEpoch,
    );
  }

  // 更新最后使用时间
  SearchKeyword updateLastUseTime() {
    return copyWith(lastUseTime: DateTime.now().millisecondsSinceEpoch);
  }

  // 获取最后使用时间的 DateTime 对象
  DateTime get lastUsedDateTime =>
      DateTime.fromMillisecondsSinceEpoch(lastUseTime);

  // 获取格式化的最后使用时间
  String get formattedLastUseTime {
    final dateTime = lastUsedDateTime;
    final now = DateTime.now();
    final diff = now.difference(dateTime);

    if (diff.inDays == 0) {
      if (diff.inHours == 0) {
        if (diff.inMinutes == 0) {
          return '刚刚';
        }
        return '${diff.inMinutes}分钟前';
      }
      return '${diff.inHours}小时前';
    } else if (diff.inDays == 1) {
      return '昨天';
    } else if (diff.inDays < 7) {
      return '${diff.inDays}天前';
    } else {
      return '${dateTime.year}-${dateTime.month.toString().padLeft(2, '0')}-${dateTime.day.toString().padLeft(2, '0')}';
    }
  }

  // 检查是否是热门搜索（使用次数超过阈值）
  bool isHot([int threshold = 3]) => usage >= threshold;

  // 检查是否是最近搜索（1天内）
  bool isRecent() {
    final now = DateTime.now();
    final diff = now.difference(lastUsedDateTime);
    return diff.inDays == 0;
  }

  @override
  String toString() {
    return 'SearchKeyword(word: $word, usage: $usage, lastUseTime: $formattedLastUseTime)';
  }

  @override
  bool operator ==(Object other) {
    if (identical(this, other)) return true;
    return other is SearchKeyword && other.word == word;
  }

  @override
  int get hashCode => word.hashCode;
}
