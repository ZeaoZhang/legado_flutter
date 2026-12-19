// GENERATED CODE - DO NOT MODIFY BY HAND

part of 'interface_settings.dart';

// **************************************************************************
// JsonSerializableGenerator
// **************************************************************************

InterfaceSettings _$InterfaceSettingsFromJson(Map<String, dynamic> json) =>
    InterfaceSettings(
      themeMode: json['themeMode'] as String? ?? '0',
      transparentStatusBar: json['transparentStatusBar'] as bool? ?? true,
      immNavigationBar: json['immNavigationBar'] as bool? ?? true,
      screenOrientation: json['screenOrientation'] as String?,
      systemTypefaces: (json['systemTypefaces'] as num?)?.toInt() ?? 0,
      elevation: (json['elevation'] as num?)?.toInt() ?? 4,
      useDefaultCover: json['useDefaultCover'] as bool? ?? false,
      loadCoverOnlyWifi: json['loadCoverOnlyWifi'] as bool? ?? false,
      optimizeRender: json['optimizeRender'] as bool? ?? false,
      showMangaUi: json['showMangaUi'] as bool? ?? true,
    );

Map<String, dynamic> _$InterfaceSettingsToJson(InterfaceSettings instance) =>
    <String, dynamic>{
      'themeMode': instance.themeMode,
      'transparentStatusBar': instance.transparentStatusBar,
      'immNavigationBar': instance.immNavigationBar,
      'screenOrientation': instance.screenOrientation,
      'systemTypefaces': instance.systemTypefaces,
      'elevation': instance.elevation,
      'useDefaultCover': instance.useDefaultCover,
      'loadCoverOnlyWifi': instance.loadCoverOnlyWifi,
      'optimizeRender': instance.optimizeRender,
      'showMangaUi': instance.showMangaUi,
    };
