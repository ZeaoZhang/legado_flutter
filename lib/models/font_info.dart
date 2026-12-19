import 'package:flutter/foundation.dart';

/// 字体类型枚举
enum FontType {
  /// 系统字体
  system,

  /// 自定义字体
  custom,

  /// 内置字体
  builtin,
}

/// 字体信息模型
@immutable
class FontInfo {
  const FontInfo({
    required this.id,
    required this.name,
    required this.family,
    required this.type,
    this.filePath,
    this.fileSize = 0,
    this.importTime,
    this.isDefault = false,
    this.previewTexts = const <String, String>{},
  });

  /// 唯一标识
  final String id;

  /// 显示名称
  final String name;

  /// 字体族名
  final String family;

  /// 字体类型
  final FontType type;

  /// 文件路径（自定义字体）
  final String? filePath;

  /// 文件大小（字节）
  final int fileSize;

  /// 导入时间
  final DateTime? importTime;

  /// 是否默认字体
  final bool isDefault;

  /// 多语言预览文本
  final Map<String, String> previewTexts;

  /// 从JSON创建实例
  factory FontInfo.fromJson(Map<String, dynamic> json) {
    return FontInfo(
      id: json['id'] as String,
      name: json['name'] as String,
      family: json['family'] as String,
      type: FontType.values[json['type'] as int? ?? 0],
      filePath: json['filePath'] as String?,
      fileSize: json['fileSize'] as int? ?? 0,
      importTime: json['importTime'] != null
          ? DateTime.parse(json['importTime'] as String)
          : null,
      isDefault: json['isDefault'] as bool? ?? false,
      previewTexts: json['previewTexts'] != null
          ? Map<String, String>.from(
              json['previewTexts'] as Map<dynamic, dynamic>,
            )
          : const <String, String>{},
    );
  }

  /// 转换为JSON
  Map<String, dynamic> toJson() {
    return <String, dynamic>{
      'id': id,
      'name': name,
      'family': family,
      'type': type.index,
      'filePath': filePath,
      'fileSize': fileSize,
      'importTime': importTime?.toIso8601String(),
      'isDefault': isDefault,
      'previewTexts': previewTexts,
    };
  }

  /// 复制并修改部分属性
  FontInfo copyWith({
    String? id,
    String? name,
    String? family,
    FontType? type,
    String? filePath,
    int? fileSize,
    DateTime? importTime,
    bool? isDefault,
    Map<String, String>? previewTexts,
  }) {
    return FontInfo(
      id: id ?? this.id,
      name: name ?? this.name,
      family: family ?? this.family,
      type: type ?? this.type,
      filePath: filePath ?? this.filePath,
      fileSize: fileSize ?? this.fileSize,
      importTime: importTime ?? this.importTime,
      isDefault: isDefault ?? this.isDefault,
      previewTexts: previewTexts ?? this.previewTexts,
    );
  }

  @override
  bool operator ==(Object other) {
    if (identical(this, other)) {
      return true;
    }
    if (other.runtimeType != runtimeType) {
      return false;
    }
    return other is FontInfo &&
        other.id == id &&
        other.name == name &&
        other.family == family &&
        other.type == type &&
        other.filePath == filePath &&
        other.fileSize == fileSize &&
        other.importTime == importTime &&
        other.isDefault == isDefault;
  }

  @override
  int get hashCode => Object.hash(
    id,
    name,
    family,
    type,
    filePath,
    fileSize,
    importTime,
    isDefault,
  );

  @override
  String toString() {
    return 'FontInfo(id: $id, name: $name, family: $family, type: $type, '
        'filePath: $filePath, fileSize: $fileSize, importTime: $importTime, '
        'isDefault: $isDefault)';
  }

  /// 获取格式化的文件大小
  String getFormattedFileSize() {
    if (fileSize == 0) {
      return '--';
    }
    const int kb = 1024;
    const int mb = kb * 1024;
    if (fileSize >= mb) {
      return '${(fileSize / mb).toStringAsFixed(1)} MB';
    } else if (fileSize >= kb) {
      return '${(fileSize / kb).toStringAsFixed(1)} KB';
    } else {
      return '$fileSize B';
    }
  }

  /// 获取格式化的导入时间
  String getFormattedImportTime() {
    if (importTime == null) {
      return '--';
    }
    final DateTime now = DateTime.now();
    final Duration diff = now.difference(importTime!);

    if (diff.inDays > 365) {
      return '${(diff.inDays / 365).floor()}年前';
    } else if (diff.inDays > 30) {
      return '${(diff.inDays / 30).floor()}个月前';
    } else if (diff.inDays > 0) {
      return '${diff.inDays}天前';
    } else if (diff.inHours > 0) {
      return '${diff.inHours}小时前';
    } else if (diff.inMinutes > 0) {
      return '${diff.inMinutes}分钟前';
    } else {
      return '刚刚';
    }
  }
}
