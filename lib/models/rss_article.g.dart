// GENERATED CODE - DO NOT MODIFY BY HAND

part of 'rss_article.dart';

// **************************************************************************
// JsonSerializableGenerator
// **************************************************************************

RssArticle _$RssArticleFromJson(Map<String, dynamic> json) => RssArticle(
  origin: json['origin'] as String,
  sort: json['sort'] as String? ?? '',
  title: json['title'] as String? ?? '',
  order: (json['order'] as num?)?.toInt() ?? 0,
  link: json['link'] as String,
  pubDate: json['pub_date'] as String?,
  description: json['description'] as String?,
  content: json['content'] as String?,
  image: json['image'] as String?,
  group: json['group'] as String? ?? '默认分组',
  read: json['read'] as bool? ?? false,
  variable: json['variable'] as String?,
);

Map<String, dynamic> _$RssArticleToJson(RssArticle instance) =>
    <String, dynamic>{
      'origin': instance.origin,
      'sort': instance.sort,
      'title': instance.title,
      'order': instance.order,
      'link': instance.link,
      'pub_date': instance.pubDate,
      'description': instance.description,
      'content': instance.content,
      'image': instance.image,
      'group': instance.group,
      'read': instance.read,
      'variable': instance.variable,
    };

RssStar _$RssStarFromJson(Map<String, dynamic> json) => RssStar(
  origin: json['origin'] as String,
  sort: json['sort'] as String? ?? '',
  title: json['title'] as String? ?? '',
  starTime: (json['star_time'] as num).toInt(),
  link: json['link'] as String,
  pubDate: json['pub_date'] as String?,
  description: json['description'] as String?,
  content: json['content'] as String?,
  image: json['image'] as String?,
  group: json['group'] as String? ?? '默认分组',
  variable: json['variable'] as String?,
);

Map<String, dynamic> _$RssStarToJson(RssStar instance) => <String, dynamic>{
  'origin': instance.origin,
  'sort': instance.sort,
  'title': instance.title,
  'star_time': instance.starTime,
  'link': instance.link,
  'pub_date': instance.pubDate,
  'description': instance.description,
  'content': instance.content,
  'image': instance.image,
  'group': instance.group,
  'variable': instance.variable,
};

RssReadRecord _$RssReadRecordFromJson(Map<String, dynamic> json) =>
    RssReadRecord(
      record: json['record'] as String,
      readTime: (json['read_time'] as num).toInt(),
    );

Map<String, dynamic> _$RssReadRecordToJson(RssReadRecord instance) =>
    <String, dynamic>{
      'record': instance.record,
      'read_time': instance.readTime,
    };
