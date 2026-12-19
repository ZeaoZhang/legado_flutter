// GENERATED CODE - DO NOT MODIFY BY HAND

part of 'book_group.dart';

// **************************************************************************
// JsonSerializableGenerator
// **************************************************************************

BookGroup _$BookGroupFromJson(Map<String, dynamic> json) => BookGroup(
  groupId: (json['group_id'] as num).toInt(),
  groupName: json['group_name'] as String? ?? '',
  cover: json['cover'] as String?,
  order: (json['order'] as num?)?.toInt() ?? 0,
  enableRefresh: json['enable_refresh'] as bool? ?? true,
  show: json['show'] as bool? ?? true,
  bookSort: (json['book_sort'] as num?)?.toInt() ?? -1,
);

Map<String, dynamic> _$BookGroupToJson(BookGroup instance) => <String, dynamic>{
  'group_id': instance.groupId,
  'group_name': instance.groupName,
  'cover': instance.cover,
  'order': instance.order,
  'enable_refresh': instance.enableRefresh,
  'show': instance.show,
  'book_sort': instance.bookSort,
};
