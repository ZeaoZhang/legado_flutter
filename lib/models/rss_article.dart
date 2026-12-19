import 'dart:convert';

import 'package:any_date/any_date.dart';
import 'package:json_annotation/json_annotation.dart';
import 'package:legado_ios/services/script/rss_rule_analyzer.dart';
import 'package:legado_ios/utils/rss_html_utils.dart';

part 'rss_article.g.dart';

/// 全局日期解析器，支持 RFC 2822、ISO 8601 等多种格式
const _dateParser = AnyDate();

@JsonSerializable()
class RssArticle {
  // 源URL（与 origin 组成复合主键）
  final String origin;

  // 分组
  final String sort;

  // 文章标题
  final String title;

  // 排序
  final int order;

  // 文章链接（与 origin 组成复合主键）
  final String link;

  // 发布日期
  @JsonKey(name: 'pub_date')
  final String? pubDate;

  // 描述/摘要
  final String? description;

  // 正文内容
  final String? content;

  // 图片URL
  final String? image;

  // 分组名称
  final String group;

  // 是否已读
  final bool read;

  // 自定义变量
  final String? variable;

  const RssArticle({
    required this.origin,
    this.sort = '',
    this.title = '',
    this.order = 0,
    required this.link,
    this.pubDate,
    this.description,
    this.content,
    this.image,
    this.group = '默认分组',
    this.read = false,
    this.variable,
  });

  factory RssArticle.fromJson(Map<String, dynamic> json) =>
      _$RssArticleFromJson(json);

  Map<String, dynamic> toJson() => _$RssArticleToJson(this);

  RssArticle copyWith({
    String? origin,
    String? sort,
    String? title,
    int? order,
    String? link,
    String? pubDate,
    String? description,
    String? content,
    String? image,
    String? group,
    bool? read,
    String? variable,
  }) {
    return RssArticle(
      origin: origin ?? this.origin,
      sort: sort ?? this.sort,
      title: title ?? this.title,
      order: order ?? this.order,
      link: link ?? this.link,
      pubDate: pubDate ?? this.pubDate,
      description: description ?? this.description,
      content: content ?? this.content,
      image: image ?? this.image,
      group: group ?? this.group,
      read: read ?? this.read,
      variable: variable ?? this.variable,
    );
  }

  // 标记为已读
  RssArticle markAsRead() => copyWith(read: true);

  // 标记为未读
  RssArticle markAsUnread() => copyWith(read: false);

  // 获取发布时间的 DateTime 对象
  // 支持 RFC 2822 (如 "Tue, 23 Dec 2025 10:20:00 +0800") 和 ISO 8601 格式
  DateTime? get pubDateTime {
    if (pubDate == null || pubDate!.isEmpty) return null;
    try {
      // any_date 自动识别 RFC 2822、ISO 8601 等多种格式
      return _dateParser.parse(pubDate!);
    } catch (e) {
      return null;
    }
  }

  // 获取格式化的发布时间
  String get formattedPubDate {
    final dateTime = pubDateTime;
    if (dateTime == null) return '未知时间';

    return '${dateTime.year}-${dateTime.month.toString().padLeft(2, '0')}-${dateTime.day.toString().padLeft(2, '0')} '
        '${dateTime.hour.toString().padLeft(2, '0')}:${dateTime.minute.toString().padLeft(2, '0')}';
  }

  // 获取显示的描述（限制长度）
  String getDisplayDescription([int maxLength = 200]) {
    return stripRssHtmlForPreview(description, maxLength: maxLength);
  }

  // 检查是否有图片
  bool get hasImage => image != null && image!.isNotEmpty;

  // 检查是否有内容
  bool get hasContent => content != null && content!.isNotEmpty;

  // 检查是否有描述
  bool get hasDescription => description != null && description!.isNotEmpty;

  // 获取唯一键
  String get key => '$origin@$link';

  // 转换为收藏（RssStar）
  RssStar toStar() {
    return RssStar(
      origin: origin,
      sort: sort,
      title: title,
      starTime: DateTime.now().millisecondsSinceEpoch,
      link: link,
      pubDate: pubDate,
      description: description,
      content: content,
      image: image,
      group: group,
      variable: variable,
    );
  }

  @override
  String toString() {
    return 'RssArticle(title: $title, origin: $origin)';
  }

  @override
  bool operator ==(Object other) {
    if (identical(this, other)) return true;
    return other is RssArticle && other.origin == origin && other.link == link;
  }

  @override
  int get hashCode => key.hashCode;
}

@JsonSerializable()
class RssStar {
  // 源URL（与 link 组成复合主键）
  final String origin;

  // 分组
  final String sort;

  // 文章标题
  final String title;

  // 收藏时间（与 link 组成复合主键）
  @JsonKey(name: 'star_time')
  final int starTime;

  // 文章链接
  final String link;

  // 发布日期
  @JsonKey(name: 'pub_date')
  final String? pubDate;

  // 描述/摘要
  final String? description;

  // 正文内容
  final String? content;

  // 图片URL
  final String? image;

  // 分组名称
  final String group;

  // 自定义变量
  final String? variable;

  const RssStar({
    required this.origin,
    this.sort = '',
    this.title = '',
    required this.starTime,
    required this.link,
    this.pubDate,
    this.description,
    this.content,
    this.image,
    this.group = '默认分组',
    this.variable,
  });

  factory RssStar.fromJson(Map<String, dynamic> json) =>
      _$RssStarFromJson(json);

  Map<String, dynamic> toJson() => _$RssStarToJson(this);

  RssStar copyWith({
    String? origin,
    String? sort,
    String? title,
    int? starTime,
    String? link,
    String? pubDate,
    String? description,
    String? content,
    String? image,
    String? group,
    String? variable,
  }) {
    return RssStar(
      origin: origin ?? this.origin,
      sort: sort ?? this.sort,
      title: title ?? this.title,
      starTime: starTime ?? this.starTime,
      link: link ?? this.link,
      pubDate: pubDate ?? this.pubDate,
      description: description ?? this.description,
      content: content ?? this.content,
      image: image ?? this.image,
      group: group ?? this.group,
      variable: variable ?? this.variable,
    );
  }

  // 获取收藏时间的 DateTime 对象
  DateTime get starDateTime => DateTime.fromMillisecondsSinceEpoch(starTime);

  // 获取格式化的收藏时间
  String get formattedStarTime {
    final dateTime = starDateTime;
    return '${dateTime.year}-${dateTime.month.toString().padLeft(2, '0')}-${dateTime.day.toString().padLeft(2, '0')} '
        '${dateTime.hour.toString().padLeft(2, '0')}:${dateTime.minute.toString().padLeft(2, '0')}';
  }

  // 获取发布时间的 DateTime 对象
  // 支持 RFC 2822 (如 "Tue, 23 Dec 2025 10:20:00 +0800") 和 ISO 8601 格式
  DateTime? get pubDateTime {
    if (pubDate == null || pubDate!.isEmpty) return null;
    try {
      // any_date 自动识别 RFC 2822、ISO 8601 等多种格式
      return _dateParser.parse(pubDate!);
    } catch (e) {
      return null;
    }
  }

  // 检查是否有图片
  bool get hasImage => image != null && image!.isNotEmpty;

  // 检查是否有内容
  bool get hasContent => content != null && content!.isNotEmpty;

  // 获取唯一键
  String get key => '$origin@$link';

  // 转换为文章（RssArticle）
  RssArticle toArticle({bool read = false}) {
    return RssArticle(
      origin: origin,
      sort: sort,
      title: title,
      order: starTime,
      link: link,
      pubDate: pubDate,
      description: description,
      content: content,
      image: image,
      group: group,
      read: read,
      variable: variable,
    );
  }

  @override
  String toString() {
    return 'RssStar(title: $title, origin: $origin)';
  }

  @override
  bool operator ==(Object other) {
    if (identical(this, other)) return true;
    return other is RssStar && other.origin == origin && other.link == link;
  }

  @override
  int get hashCode => key.hashCode;
}

@JsonSerializable()
class RssReadRecord {
  // 记录URL（主键）
  final String record;

  // 已读时间
  @JsonKey(name: 'read_time')
  final int readTime;

  const RssReadRecord({required this.record, required this.readTime});

  factory RssReadRecord.create(String record) {
    return RssReadRecord(
      record: record,
      readTime: DateTime.now().millisecondsSinceEpoch,
    );
  }

  factory RssReadRecord.fromJson(Map<String, dynamic> json) =>
      _$RssReadRecordFromJson(json);

  Map<String, dynamic> toJson() => _$RssReadRecordToJson(this);

  RssReadRecord copyWith({String? record, int? readTime}) {
    return RssReadRecord(
      record: record ?? this.record,
      readTime: readTime ?? this.readTime,
    );
  }

  // 获取阅读时间的 DateTime 对象
  DateTime get readDateTime => DateTime.fromMillisecondsSinceEpoch(readTime);

  // 获取格式化的阅读时间
  String get formattedReadTime {
    final dateTime = readDateTime;
    return '${dateTime.year}-${dateTime.month.toString().padLeft(2, '0')}-${dateTime.day.toString().padLeft(2, '0')} '
        '${dateTime.hour.toString().padLeft(2, '0')}:${dateTime.minute.toString().padLeft(2, '0')}';
  }

  @override
  String toString() {
    return 'RssReadRecord(record: $record, readTime: $formattedReadTime)';
  }

  @override
  bool operator ==(Object other) {
    if (identical(this, other)) return true;
    return other is RssReadRecord && other.record == record;
  }

  @override
  int get hashCode => record.hashCode;
}

/// RSS 文章的变量扩展能力
extension RssArticleVariableExtension on RssArticle {
  /// 将 JSON 字符串变量解析为 Map
  Map<String, String> get variableMap {
    if (variable == null || variable!.isEmpty) {
      return <String, String>{};
    }
    try {
      final dynamic decoded = jsonDecode(variable!);
      if (decoded is Map) {
        return decoded.map(
          (key, value) => MapEntry(key.toString(), value?.toString() ?? ''),
        );
      }
    } catch (_) {
      // 忽略解析错误，回退为空 Map
    }
    return <String, String>{};
  }

  /// 基于新的变量 Map 创建不可变副本
  RssArticle copyWithVariables(Map<String, String> variables) {
    return copyWith(variable: variables.isEmpty ? null : jsonEncode(variables));
  }

  /// 创建规则数据适配器，便于规则执行阶段读写变量
  RssArticleRuleData createRuleData({
    void Function(Map<String, String> updatedVars)? onChanged,
  }) {
    return RssArticleRuleData(
      initialVariables: variableMap,
      onChanged: onChanged,
    );
  }
}

/// RssArticle 对应的规则数据适配器
class RssArticleRuleData implements RuleDataInterface {
  RssArticleRuleData({Map<String, String>? initialVariables, this.onChanged})
    : _variables = initialVariables != null
          ? Map<String, String>.from(initialVariables)
          : <String, String>{};

  final Map<String, String> _variables;
  final void Function(Map<String, String>)? onChanged;

  @override
  String? getVariable(String key) => _variables[key];

  @override
  void putVariable(String key, String value) {
    if (value.isEmpty) {
      _variables.remove(key);
    } else {
      _variables[key] = value;
    }
    onChanged?.call(_variables);
  }

  @override
  Map<String, String> get variables => _variables;
}
