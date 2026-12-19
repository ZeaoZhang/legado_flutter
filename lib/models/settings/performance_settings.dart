import 'package:json_annotation/json_annotation.dart';

part 'performance_settings.g.dart';

/// Performance settings
@JsonSerializable(explicitToJson: true)
class PerformanceSettings {
  /// Update to variant
  final String updateToVariant;

  const PerformanceSettings({this.updateToVariant = 'default_version'});

  factory PerformanceSettings.fromJson(Map<String, dynamic> json) =>
      _$PerformanceSettingsFromJson(json);

  Map<String, dynamic> toJson() => _$PerformanceSettingsToJson(this);

  PerformanceSettings copyWith({String? updateToVariant}) {
    return PerformanceSettings(
      updateToVariant: updateToVariant ?? this.updateToVariant,
    );
  }
}
