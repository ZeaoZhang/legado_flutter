import 'package:legado_ios/models/book_source.dart';

/// 导入动作类型
enum ImportAction {
  /// 新增书源
  add,

  /// 更新现有书源
  update,

  /// 保留现有书源（跳过）
  keep,
}

/// 导入预览条目
/// 用于在导入前向用户展示每个书源的状态和建议操作
class ImportPreviewItem {
  /// 待导入的书源
  final BookSource source;

  /// 建议的导入动作
  final ImportAction suggestedAction;

  /// 用户选择的导入动作（初始值为建议动作）
  ImportAction selectedAction;

  /// 是否存在冲突（URL相同但内容不同）
  final bool hasConflict;

  /// 现有的书源（如果是更新或冲突）
  final BookSource? existingSource;

  /// 冲突描述（如果有）
  final List<String> conflicts;

  /// 校验警告列表（必填字段缺失等）
  final List<String> validationWarnings;

  /// 是否已被用户选中（用于批量操作）
  bool isSelected;

  ImportPreviewItem({
    required this.source,
    required this.suggestedAction,
    ImportAction? selectedAction,
    this.hasConflict = false,
    this.existingSource,
    this.conflicts = const [],
    this.validationWarnings = const [],
    this.isSelected = true,
  }) : selectedAction = selectedAction ?? suggestedAction;

  /// 获取显示的书源名称
  String get displayName => source.bookSourceName;

  /// 获取显示的书源URL
  String get displayUrl => source.bookSourceUrl;

  /// 获取显示的书源分组
  String get displayGroup => source.bookSourceGroup ?? '未分组';

  /// 获取动作描述
  String get actionDescription {
    switch (selectedAction) {
      case ImportAction.add:
        return '新增';
      case ImportAction.update:
        return '更新';
      case ImportAction.keep:
        return '保留';
    }
  }

  /// 获取动作颜色（用于UI显示）
  String get actionColor {
    switch (selectedAction) {
      case ImportAction.add:
        return 'green';
      case ImportAction.update:
        return 'orange';
      case ImportAction.keep:
        return 'grey';
    }
  }

  /// 获取冲突描述文本
  String get conflictDescription {
    if (!hasConflict || conflicts.isEmpty) {
      return '';
    }
    return conflicts.join('\n');
  }

  /// 是否有校验警告
  bool get hasValidationWarnings => validationWarnings.isNotEmpty;

  /// 获取校验警告描述文本
  String get validationWarningDescription {
    if (validationWarnings.isEmpty) {
      return '';
    }
    return validationWarnings.join('\n');
  }

  /// 是否应该导入（不是 keep 动作）
  bool get shouldImport => selectedAction != ImportAction.keep;

  /// 复制并修改选中状态
  ImportPreviewItem copyWith({
    BookSource? source,
    ImportAction? suggestedAction,
    ImportAction? selectedAction,
    bool? hasConflict,
    BookSource? existingSource,
    List<String>? conflicts,
    List<String>? validationWarnings,
    bool? isSelected,
  }) {
    return ImportPreviewItem(
      source: source ?? this.source,
      suggestedAction: suggestedAction ?? this.suggestedAction,
      selectedAction: selectedAction ?? this.selectedAction,
      hasConflict: hasConflict ?? this.hasConflict,
      existingSource: existingSource ?? this.existingSource,
      conflicts: conflicts ?? this.conflicts,
      validationWarnings: validationWarnings ?? this.validationWarnings,
      isSelected: isSelected ?? this.isSelected,
    );
  }

  @override
  String toString() {
    return 'ImportPreviewItem(name: $displayName, action: $actionDescription, hasConflict: $hasConflict)';
  }
}

/// 导入预览结果
/// 包含所有预览条目和统计信息
class ImportPreviewResult {
  /// 所有预览条目
  final List<ImportPreviewItem> items;

  /// 解析错误列表
  final List<String> errors;

  /// 警告列表
  final List<String> warnings;

  ImportPreviewResult({
    required this.items,
    this.errors = const [],
    this.warnings = const [],
  });

  /// 新增的书源数量
  int get newCount =>
      items.where((item) => item.suggestedAction == ImportAction.add).length;

  /// 更新的书源数量
  int get updateCount =>
      items.where((item) => item.suggestedAction == ImportAction.update).length;

  /// 保留的书源数量
  int get keepCount =>
      items.where((item) => item.suggestedAction == ImportAction.keep).length;

  /// 有冲突的书源数量
  int get conflictCount => items.where((item) => item.hasConflict).length;

  /// 有校验警告的书源数量
  int get warningCount =>
      items.where((item) => item.hasValidationWarnings).length;

  /// 总数量
  int get totalCount => items.length;

  /// 是否有错误
  bool get hasErrors => errors.isNotEmpty;

  /// 是否有警告
  bool get hasWarnings => warnings.isNotEmpty;

  /// 是否有冲突
  bool get hasConflicts => conflictCount > 0;

  /// 是否为空
  bool get isEmpty => items.isEmpty;

  /// 获取统计摘要
  String get summary {
    final parts = <String>[];
    if (newCount > 0) parts.add('新增 $newCount 个');
    if (updateCount > 0) parts.add('更新 $updateCount 个');
    if (keepCount > 0) parts.add('跳过 $keepCount 个');
    if (conflictCount > 0) parts.add('冲突 $conflictCount 个');

    if (parts.isEmpty) {
      return '无有效书源';
    }

    return parts.join('，');
  }

  @override
  String toString() {
    return 'ImportPreviewResult(total: $totalCount, new: $newCount, update: $updateCount, keep: $keepCount, conflicts: $conflictCount)';
  }
}
