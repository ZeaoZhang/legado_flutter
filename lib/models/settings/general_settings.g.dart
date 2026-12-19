// GENERATED CODE - DO NOT MODIFY BY HAND

part of 'general_settings.dart';

// **************************************************************************
// JsonSerializableGenerator
// **************************************************************************

GeneralSettings _$GeneralSettingsFromJson(
  Map<String, dynamic> json,
) => GeneralSettings(
  showUnread: json['showUnread'] as bool? ?? true,
  showLastUpdateTime: json['showLastUpdateTime'] as bool? ?? false,
  showWaitUpCount: json['showWaitUpCount'] as bool? ?? false,
  showDiscovery: json['showDiscovery'] as bool? ?? true,
  showRSS: json['showRSS'] as bool? ?? true,
  autoRefreshBook: json['autoRefreshBook'] as bool? ?? false,
  enableReview: json['enableReview'] as bool? ?? false,
  threadCount: (json['threadCount'] as num?)?.toInt() ?? 16,
  enableReadRecord: json['enableReadRecord'] as bool? ?? true,
  bookshelfLayout: (json['bookshelfLayout'] as num?)?.toInt() ?? 0,
  bookGroupStyle: (json['bookGroupStyle'] as num?)?.toInt() ?? 0,
  bookshelfSort: (json['bookshelfSort'] as num?)?.toInt() ?? 0,
  showBookshelfFastScroller:
      json['showBookshelfFastScroller'] as bool? ?? false,
  defaultHomePage: json['defaultHomePage'] as String? ?? 'bookshelf',
  saveTabPosition: (json['saveTabPosition'] as num?)?.toInt() ?? 0,
  chineseConverterType: (json['chineseConverterType'] as num?)?.toInt() ?? 0,
  openBookInfoByClickTitle: json['openBookInfoByClickTitle'] as bool? ?? true,
  showAddToShelfAlert: json['showAddToShelfAlert'] as bool? ?? true,
  autoUpdateSubscription: json['autoUpdateSubscription'] as bool? ?? true,
  subscriptionUpdateInterval:
      (json['subscriptionUpdateInterval'] as num?)?.toInt() ?? 60,
);

Map<String, dynamic> _$GeneralSettingsToJson(GeneralSettings instance) =>
    <String, dynamic>{
      'showUnread': instance.showUnread,
      'showLastUpdateTime': instance.showLastUpdateTime,
      'showWaitUpCount': instance.showWaitUpCount,
      'showDiscovery': instance.showDiscovery,
      'showRSS': instance.showRSS,
      'autoRefreshBook': instance.autoRefreshBook,
      'enableReview': instance.enableReview,
      'threadCount': instance.threadCount,
      'enableReadRecord': instance.enableReadRecord,
      'bookshelfLayout': instance.bookshelfLayout,
      'bookGroupStyle': instance.bookGroupStyle,
      'bookshelfSort': instance.bookshelfSort,
      'showBookshelfFastScroller': instance.showBookshelfFastScroller,
      'defaultHomePage': instance.defaultHomePage,
      'saveTabPosition': instance.saveTabPosition,
      'chineseConverterType': instance.chineseConverterType,
      'openBookInfoByClickTitle': instance.openBookInfoByClickTitle,
      'showAddToShelfAlert': instance.showAddToShelfAlert,
      'autoUpdateSubscription': instance.autoUpdateSubscription,
      'subscriptionUpdateInterval': instance.subscriptionUpdateInterval,
    };
