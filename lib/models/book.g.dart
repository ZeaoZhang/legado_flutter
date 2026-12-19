// GENERATED CODE - DO NOT MODIFY BY HAND

part of 'book.dart';

// **************************************************************************
// JsonSerializableGenerator
// **************************************************************************

Book _$BookFromJson(Map<String, dynamic> json) => Book(
  bookUrl: json['book_url'] as String,
  tocUrl: json['toc_url'] as String? ?? '',
  origin: json['origin'] as String? ?? 'local',
  originName: json['origin_name'] as String? ?? '',
  name: json['name'] as String? ?? '',
  author: json['author'] as String? ?? '',
  kind: json['kind'] as String?,
  customTag: json['custom_tag'] as String?,
  coverUrl: json['cover_url'] as String?,
  customCoverUrl: json['custom_cover_url'] as String?,
  intro: json['intro'] as String?,
  customIntro: json['custom_intro'] as String?,
  charset: json['charset'] as String?,
  type: (json['type'] as num?)?.toInt() ?? 0,
  group: (json['group'] as num?)?.toInt() ?? 0,
  latestChapterTitle: json['latest_chapter_title'] as String?,
  latestChapterTime: (json['latest_chapter_time'] as num?)?.toInt() ?? 0,
  lastCheckTime: (json['last_check_time'] as num?)?.toInt() ?? 0,
  lastCheckCount: (json['last_check_count'] as num?)?.toInt() ?? 0,
  totalChapterNum: (json['total_chapter_num'] as num?)?.toInt() ?? 0,
  durChapterTitle: json['dur_chapter_title'] as String?,
  durChapterIndex: (json['dur_chapter_index'] as num?)?.toInt() ?? 0,
  durChapterPos: (json['dur_chapter_pos'] as num?)?.toInt() ?? 0,
  durChapterTime: (json['dur_chapter_time'] as num?)?.toInt() ?? 0,
  wordCount: json['word_count'] as String?,
  canUpdate: json['can_update'] as bool? ?? true,
  order: (json['order'] as num?)?.toInt() ?? 0,
  originOrder: (json['origin_order'] as num?)?.toInt() ?? 0,
  variable: json['variable'] as String?,
  readConfig: json['read_config'] == null
      ? null
      : ReadConfig.fromJson(json['read_config'] as Map<String, dynamic>),
  syncTime: (json['sync_time'] as num?)?.toInt() ?? 0,
  tocRule: json['toc_rule'] as String?,
);

Map<String, dynamic> _$BookToJson(Book instance) => <String, dynamic>{
  'book_url': instance.bookUrl,
  'toc_url': instance.tocUrl,
  'origin': instance.origin,
  'origin_name': instance.originName,
  'name': instance.name,
  'author': instance.author,
  'kind': instance.kind,
  'custom_tag': instance.customTag,
  'cover_url': instance.coverUrl,
  'custom_cover_url': instance.customCoverUrl,
  'intro': instance.intro,
  'custom_intro': instance.customIntro,
  'charset': instance.charset,
  'type': instance.type,
  'group': instance.group,
  'latest_chapter_title': instance.latestChapterTitle,
  'latest_chapter_time': instance.latestChapterTime,
  'last_check_time': instance.lastCheckTime,
  'last_check_count': instance.lastCheckCount,
  'total_chapter_num': instance.totalChapterNum,
  'dur_chapter_title': instance.durChapterTitle,
  'dur_chapter_index': instance.durChapterIndex,
  'dur_chapter_pos': instance.durChapterPos,
  'dur_chapter_time': instance.durChapterTime,
  'word_count': instance.wordCount,
  'can_update': instance.canUpdate,
  'order': instance.order,
  'origin_order': instance.originOrder,
  'variable': instance.variable,
  'read_config': instance.readConfig?.toJson(),
  'sync_time': instance.syncTime,
  'toc_rule': instance.tocRule,
};
