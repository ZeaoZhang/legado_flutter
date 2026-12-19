import 'package:json_annotation/json_annotation.dart';

part 'privacy_settings.g.dart';

/// Privacy settings
@JsonSerializable(explicitToJson: true)
class PrivacySettings {
  /// Record log
  final bool recordLog;

  /// Record heap dump
  final bool recordHeapDump;

  const PrivacySettings({this.recordLog = false, this.recordHeapDump = false});

  factory PrivacySettings.fromJson(Map<String, dynamic> json) =>
      _$PrivacySettingsFromJson(json);

  Map<String, dynamic> toJson() => _$PrivacySettingsToJson(this);

  PrivacySettings copyWith({bool? recordLog, bool? recordHeapDump}) {
    return PrivacySettings(
      recordLog: recordLog ?? this.recordLog,
      recordHeapDump: recordHeapDump ?? this.recordHeapDump,
    );
  }
}
