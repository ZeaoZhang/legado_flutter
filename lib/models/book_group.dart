import 'package:json_annotation/json_annotation.dart';

part 'book_group.g.dart';

@JsonSerializable()
class BookGroup {
  // 分组ID
  @JsonKey(name: 'group_id')
  final int groupId;

  // 分组名称
  @JsonKey(name: 'group_name')
  final String groupName;

  // 封面
  final String? cover;

  // 排序
  final int order;

  // 是否启用刷新
  @JsonKey(name: 'enable_refresh')
  final bool enableRefresh;

  // 是否显示
  final bool show;

  // 书籍排序方式
  @JsonKey(name: 'book_sort')
  final int bookSort;

  // 常量定义
  static const int idRoot = -100;
  static const int idAll = -1;
  static const int idLocal = -2;
  static const int idAudio = -3;
  static const int idNetNone = -4;
  static const int idLocalNone = -5;
  static const int idError = -11;

  const BookGroup({
    required this.groupId,
    this.groupName = '',
    this.cover,
    this.order = 0,
    this.enableRefresh = true,
    this.show = true,
    this.bookSort = -1,
  });

  factory BookGroup.fromJson(Map<String, dynamic> json) =>
      _$BookGroupFromJson(json);

  Map<String, dynamic> toJson() => _$BookGroupToJson(this);

  BookGroup copyWith({
    int? groupId,
    String? groupName,
    String? cover,
    int? order,
    bool? enableRefresh,
    bool? show,
    int? bookSort,
  }) {
    return BookGroup(
      groupId: groupId ?? this.groupId,
      groupName: groupName ?? this.groupName,
      cover: cover ?? this.cover,
      order: order ?? this.order,
      enableRefresh: enableRefresh ?? this.enableRefresh,
      show: show ?? this.show,
      bookSort: bookSort ?? this.bookSort,
    );
  }

  // 获取管理名称（根据不同分组ID返回不同描述）
  String getManageName() {
    switch (groupId) {
      case idAll:
        return '$groupName(全部)';
      case idAudio:
        return '$groupName(音频)';
      case idLocal:
        return '$groupName(本地)';
      case idNetNone:
        return '$groupName(网络未分组)';
      case idLocalNone:
        return '$groupName(本地未分组)';
      case idError:
        return '$groupName(更新书籍失败)';
      default:
        return groupName;
    }
  }

  // 获取真实的书籍排序方式
  int getRealBookSort([int? defaultSort]) {
    if (bookSort < 0) {
      return defaultSort ?? 0; // 使用默认排序，这里可以从配置中获取
    }
    return bookSort;
  }

  @override
  String toString() {
    return 'BookGroup(groupId: $groupId, groupName: $groupName)';
  }

  @override
  bool operator ==(Object other) {
    if (identical(this, other)) return true;
    return other is BookGroup &&
        other.groupId == groupId &&
        other.groupName == groupName &&
        other.cover == cover &&
        other.order == order &&
        other.enableRefresh == enableRefresh &&
        other.show == show &&
        other.bookSort == bookSort;
  }

  @override
  int get hashCode => groupId.hashCode;
}
