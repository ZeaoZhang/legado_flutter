import 'package:legado_ios/models/rss_source.dart';

/// RSS 订阅源预览项
///
/// 用于导入预览界面，展示待导入的订阅源及其状态
class RssSourcePreviewItem {
  /// 待导入的订阅源
  final RssSource source;

  /// 是否已存在（数据库中已有相同 sourceUrl 的记录）
  final bool exists;

  /// 现有记录（仅当 exists = true 时有值）
  final RssSource? existing;

  /// 是否被勾选导入
  final bool selected;

  /// 校验错误列表（阻止导入）
  final List<String> validationErrors;

  /// 校验警告列表（不阻止导入）
  final List<String> validationWarnings;

  /// 字段保留策略
  ///
  /// key: 字段名，value: 是否保留原值
  /// true = 保留现有值，false = 使用新值覆盖
  ///
  /// 仅对已存在的订阅源有效，支持的字段：
  /// - sourceName: 源名称
  /// - sourceGroup: 源分组
  /// - enabled: 是否启用
  /// - customOrder: 自定义排序
  final Map<String, bool> preserveFields;

  RssSourcePreviewItem({
    required this.source,
    required this.exists,
    this.existing,
    this.selected = true,
    this.validationErrors = const [],
    this.validationWarnings = const [],
    Map<String, bool>? preserveFields,
  }) : preserveFields = preserveFields ?? _defaultPreserveFields(exists);

  /// 是否通过校验（无错误）
  bool get isValid => validationErrors.isEmpty;

  /// 是否有校验警告
  bool get hasWarnings => validationWarnings.isNotEmpty;

  /// 默认保留策略：已存在的源默认保留所有字段
  static Map<String, bool> _defaultPreserveFields(bool exists) {
    if (!exists) return {};

    return {
      'sourceName': true,
      'sourceGroup': true,
      'enabled': true,
      'customOrder': true,
    };
  }

  /// 创建副本并修改部分字段
  RssSourcePreviewItem copyWith({
    RssSource? source,
    bool? exists,
    RssSource? existing,
    bool? selected,
    List<String>? validationErrors,
    List<String>? validationWarnings,
    Map<String, bool>? preserveFields,
  }) {
    return RssSourcePreviewItem(
      source: source ?? this.source,
      exists: exists ?? this.exists,
      existing: existing ?? this.existing,
      selected: selected ?? this.selected,
      validationErrors: validationErrors ?? this.validationErrors,
      validationWarnings: validationWarnings ?? this.validationWarnings,
      preserveFields: preserveFields ?? this.preserveFields,
    );
  }

  /// 切换选中状态
  RssSourcePreviewItem toggleSelected() {
    return copyWith(selected: !selected);
  }

  /// 切换字段保留状态
  RssSourcePreviewItem togglePreserveField(String fieldName) {
    final newPreserveFields = Map<String, bool>.from(preserveFields);
    newPreserveFields[fieldName] = !(newPreserveFields[fieldName] ?? false);
    return copyWith(preserveFields: newPreserveFields);
  }

  /// 设置字段保留状态
  RssSourcePreviewItem setPreserveField(String fieldName, bool preserve) {
    final newPreserveFields = Map<String, bool>.from(preserveFields);
    newPreserveFields[fieldName] = preserve;
    return copyWith(preserveFields: newPreserveFields);
  }

  /// 应用保留策略，生成最终要保存的订阅源
  ///
  /// 对于已存在的源，根据 preserveFields 决定哪些字段保留原值
  RssSource applyPreservePolicy() {
    if (!exists || existing == null) {
      // 新源，直接返回
      return source;
    }

    // 已存在的源，应用保留策略
    return source.copyWith(
      sourceName: preserveFields['sourceName'] == true
          ? existing!.sourceName
          : source.sourceName,
      sourceGroup: preserveFields['sourceGroup'] == true
          ? existing!.sourceGroup
          : source.sourceGroup,
      enabled: preserveFields['enabled'] == true
          ? existing!.enabled
          : source.enabled,
      customOrder: preserveFields['customOrder'] == true
          ? existing!.customOrder
          : source.customOrder,
    );
  }

  /// 是否保留所有字段
  bool get preserveAll {
    if (!exists) return false;
    return preserveFields.values.every((preserve) => preserve);
  }

  /// 是否不保留任何字段（完全覆盖）
  bool get preserveNone {
    if (!exists) return true;
    return preserveFields.values.every((preserve) => !preserve);
  }

  /// 保留字段数量
  int get preserveCount {
    return preserveFields.values.where((preserve) => preserve).length;
  }

  @override
  String toString() {
    return 'RssSourcePreviewItem('
        'source: ${source.sourceName}, '
        'exists: $exists, '
        'selected: $selected, '
        'preserveFields: $preserveFields'
        ')';
  }
}
