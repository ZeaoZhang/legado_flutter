// GENERATED CODE - DO NOT MODIFY BY HAND

part of 'read_book_config.dart';

// **************************************************************************
// JsonSerializableGenerator
// **************************************************************************

ReadBookConfig _$ReadBookConfigFromJson(Map<String, dynamic> json) =>
    ReadBookConfig(
      name: json['name'] as String? ?? '默认配置',
      textSize: (json['text_size'] as num?)?.toInt() ?? 18,
      lineSpacing: (json['line_spacing'] as num?)?.toDouble() ?? 1.2,
      paragraphSpacing: (json['paragraph_spacing'] as num?)?.toDouble() ?? 8.0,
      paddingLeft: (json['padding_left'] as num?)?.toDouble() ?? 16.0,
      paddingRight: (json['padding_right'] as num?)?.toDouble() ?? 16.0,
      paddingTop: (json['padding_top'] as num?)?.toDouble() ?? 16.0,
      paddingBottom: (json['padding_bottom'] as num?)?.toDouble() ?? 16.0,
      bgColor: (json['bg_color'] as num?)?.toInt() ?? 0xFFFBF7E8,
      textColor: (json['text_color'] as num?)?.toInt() ?? 0xFF2B2B2B,
      textFont: json['text_font'] as String?,
      textBold: json['text_bold'] as bool? ?? false,
      pageAnim: (json['page_anim'] as num?)?.toInt() ?? 0,
      showTitle: json['show_title'] as bool? ?? true,
      showTime: json['show_time'] as bool? ?? true,
      showBattery: json['show_battery'] as bool? ?? true,
      showProgress: json['show_progress'] as bool? ?? true,
      screenTimeout: (json['screen_timeout'] as num?)?.toInt() ?? 0,
    );

Map<String, dynamic> _$ReadBookConfigToJson(ReadBookConfig instance) =>
    <String, dynamic>{
      'name': instance.name,
      'text_size': instance.textSize,
      'line_spacing': instance.lineSpacing,
      'paragraph_spacing': instance.paragraphSpacing,
      'padding_left': instance.paddingLeft,
      'padding_right': instance.paddingRight,
      'padding_top': instance.paddingTop,
      'padding_bottom': instance.paddingBottom,
      'bg_color': instance.bgColor,
      'text_color': instance.textColor,
      'text_font': instance.textFont,
      'text_bold': instance.textBold,
      'page_anim': instance.pageAnim,
      'show_title': instance.showTitle,
      'show_time': instance.showTime,
      'show_battery': instance.showBattery,
      'show_progress': instance.showProgress,
      'screen_timeout': instance.screenTimeout,
    };
