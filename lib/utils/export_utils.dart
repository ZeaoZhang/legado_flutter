import 'dart:io';
import 'dart:math';
import 'package:path_provider/path_provider.dart';

/// Utility class for export-related validations and helpers
class ExportValidationUtils {
  /// Regular expression for validating chapter scope input
  static final RegExp _scopeRegex = RegExp(r'^\d+(-\d+)?(,\d+(-\d+)?)*$');

  /// Validate if the scope string is in correct format
  /// Examples: "1", "1-5", "1,3,5", "1-3,5-7,10"
  static bool isValidScope(String scope) {
    final sanitizedScope = scope.replaceAll(RegExp(r'\s+'), '');
    if (sanitizedScope.isEmpty) return false;
    return _scopeRegex.hasMatch(sanitizedScope);
  }

  /// Parse scope string and return list of chapter indices (0-based)
  static List<int> parseScope(String scope, int totalChapters) {
    if (!isValidScope(scope)) {
      throw ArgumentError('Invalid scope format: $scope');
    }

    final result = <int>{};
    final ranges = scope.split(',');

    for (final range in ranges) {
      final trimmed = range.trim();
      if (trimmed.contains('-')) {
        final parts = trimmed.split('-');
        if (parts.length == 2) {
          final start = int.parse(parts[0].trim());
          final end = int.parse(parts[1].trim());
          if (start > end) {
            throw ArgumentError('Invalid range: $start-$end (start > end)');
          }
          for (int i = start; i <= end && i <= totalChapters; i++) {
            if (i > 0) result.add(i - 1); // Convert to 0-based
          }
        }
      } else {
        final chapter = int.parse(trimmed);
        if (chapter > 0 && chapter <= totalChapters) {
          result.add(chapter - 1); // Convert to 0-based
        }
      }
    }

    return result.toList()..sort();
  }

  /// Calculate optimal EPUB split size based on total chapters
  static int calculateOptimalSplitSize(int totalChapters) {
    if (totalChapters <= 50) return totalChapters;
    if (totalChapters <= 200) return 50;
    if (totalChapters <= 500) return 100;
    return 200;
  }

  /// Validate file name for export
  static String sanitizeFileName(String fileName) {
    return fileName
        .replaceAll(RegExp(r'[<>:"/\\|?*]'), '')
        .replaceAll(RegExp(r'\s+'), '_')
        .replaceAll(RegExp(r'[^\w\s\-_\.]'), '')
        .trim();
  }

  /// Check if directory is writable
  static Future<bool> isDirectoryWritable(String path) async {
    try {
      final directory = Directory(path);
      if (!await directory.exists()) {
        await directory.create(recursive: true);
      }

      // Try to create a test file
      final testFile = File('$path/.write_test');
      await testFile.writeAsString('test');
      await testFile.delete();
      return true;
    } catch (e) {
      return false;
    }
  }

  /// Get available storage space in bytes
  static Future<int> getAvailableSpace(String path) async {
    try {
      // This is a simplified implementation
      // In a real app, you'd need platform-specific code to get actual free space
      return 1024 * 1024 * 1024; // Return 1GB as placeholder
    } catch (e) {
      return 0;
    }
  }

  /// Estimate export file size based on content
  static int estimateExportSize({
    required List<Map<String, dynamic>> chapters,
    required String format,
    bool includeImages = false,
  }) {
    int totalSize = 0;

    for (final chapter in chapters) {
      final content = chapter['content'] as String? ?? '';

      switch (format.toLowerCase()) {
        case 'txt':
          totalSize += content.length;
          break;
        case 'epub':
          // EPUB has overhead for structure, CSS, metadata
          totalSize += (content.length * 1.5).round();
          break;
        case 'html':
          // HTML has markup overhead
          totalSize += (content.length * 1.3).round();
          break;
        case 'pdf':
          // PDF has significant overhead
          totalSize += (content.length * 2.0).round();
          break;
        default:
          totalSize += content.length;
      }
    }

    // Add estimated image size if included
    if (includeImages) {
      totalSize +=
          chapters.length * 50 * 1024; // Estimate 50KB per chapter for images
    }

    return totalSize;
  }

  /// Get human-readable file size
  static String formatFileSize(int bytes) {
    if (bytes < 1024) return '$bytes B';
    if (bytes < 1024 * 1024) return '${(bytes / 1024).toStringAsFixed(1)} KB';
    if (bytes < 1024 * 1024 * 1024) {
      return '${(bytes / (1024 * 1024)).toStringAsFixed(1)} MB';
    }
    return '${(bytes / (1024 * 1024 * 1024)).toStringAsFixed(1)} GB';
  }

  /// Validate export configuration
  static List<String> validateExportConfig({
    required String outputPath,
    required String format,
    required List<Map<String, dynamic>> chapters,
    String? scope,
    int? epubSize,
  }) {
    final errors = <String>[];

    // Validate output path
    if (outputPath.trim().isEmpty) {
      errors.add('输出路径不能为空');
    }

    // Validate format
    final supportedFormats = ['txt', 'epub', 'html', 'json', 'pdf'];
    if (!supportedFormats.contains(format.toLowerCase())) {
      errors.add('不支持的导出格式: $format');
    }

    // Validate chapters
    if (chapters.isEmpty) {
      errors.add('没有可导出的章节');
    }

    // Validate scope if provided
    if (scope != null && scope.isNotEmpty) {
      if (!isValidScope(scope)) {
        errors.add('章节范围格式错误: $scope');
      } else {
        try {
          final parsedScope = parseScope(scope, chapters.length);
          if (parsedScope.isEmpty) {
            errors.add('章节范围无效或超出范围');
          }
        } catch (e) {
          errors.add('章节范围解析错误: ${e.toString()}');
        }
      }
    }

    // Validate EPUB size if provided
    if (format.toLowerCase() == 'epub' && epubSize != null) {
      if (epubSize <= 0) {
        errors.add('EPUB分卷大小必须大于0');
      }
      if (epubSize > 1000) {
        errors.add('EPUB分卷大小不建议超过1000章');
      }
    }

    return errors;
  }

  /// Generate suggested file name based on book info
  static String generateFileName({
    required String bookTitle,
    required String format,
    String? author,
    DateTime? timestamp,
    int? partNumber,
    int? totalParts,
  }) {
    final buffer = StringBuffer();

    // Add book title
    buffer.write(sanitizeFileName(bookTitle));

    // Add author if provided
    if (author != null && author.isNotEmpty) {
      buffer.write('_');
      buffer.write(sanitizeFileName(author));
    }

    // Add part info if provided
    if (partNumber != null && totalParts != null && totalParts > 1) {
      buffer.write('_第$partNumber部分_共$totalParts部分');
    }

    // Add timestamp if provided
    if (timestamp != null) {
      final dateStr = timestamp.toIso8601String().split('T')[0];
      buffer.write('_$dateStr');
    }

    // Add extension
    buffer.write('.${format.toLowerCase()}');

    return buffer.toString();
  }

  /// Get platform-specific default export directory
  static Future<String> getDefaultExportDirectory() async {
    if (Platform.isAndroid) {
      try {
        // Try to use external storage
        return '/storage/emulated/0/Download/LegadoExports';
      } catch (e) {
        // Fallback to app documents
        final directory = await getApplicationDocumentsDirectory();
        return '${directory.path}/exports';
      }
    } else if (Platform.isIOS) {
      final directory = await getApplicationDocumentsDirectory();
      return '${directory.path}/exports';
    } else {
      final directory = await getApplicationDocumentsDirectory();
      return '${directory.path}/exports';
    }
  }

  /// Check if export is possible given current system resources
  static Future<Map<String, dynamic>> checkExportFeasibility({
    required String outputPath,
    required List<Map<String, dynamic>> chapters,
    required String format,
    bool includeImages = false,
  }) async {
    final result = <String, dynamic>{
      'feasible': true,
      'warnings': <String>[],
      'errors': <String>[],
    };

    try {
      // Check if output directory is writable
      if (!await isDirectoryWritable(outputPath)) {
        result['feasible'] = false;
        result['errors'].add('无法写入输出目录: $outputPath');
      }

      // Check available space
      final estimatedSize = estimateExportSize(
        chapters: chapters,
        format: format,
        includeImages: includeImages,
      );
      final availableSpace = await getAvailableSpace(outputPath);

      if (availableSpace < estimatedSize * 1.2) {
        // 20% buffer
        result['feasible'] = false;
        result['errors'].add(
          '磁盘空间不足。需要: ${formatFileSize(estimatedSize)}, 可用: ${formatFileSize(availableSpace)}',
        );
      } else if (availableSpace < estimatedSize * 2) {
        result['warnings'].add('磁盘空间紧张，建议清理后再导出');
      }

      // Check chapter count for performance warning
      if (chapters.length > 1000) {
        result['warnings'].add('章节数量较多(${chapters.length})，导出可能需要较长时间');
      }

      // Check for very large chapters
      final largeChapters = chapters.where((chapter) {
        final content = chapter['content'] as String? ?? '';
        return content.length > 100000; // 100KB
      }).length;

      if (largeChapters > 0) {
        result['warnings'].add('发现$largeChapters个大章节，可能影响导出速度');
      }
    } catch (e) {
      result['feasible'] = false;
      result['errors'].add('检查导出条件时发生错误: ${e.toString()}');
    }

    return result;
  }
}

/// Progress calculation utilities
class ExportProgressUtils {
  /// Calculate progress percentage for multi-part export
  static double calculateProgress({
    required int currentPart,
    required int totalParts,
    required int currentChapter,
    required int chaptersInCurrentPart,
  }) {
    if (totalParts == 0) return 0.0;

    final partProgress = currentPart / totalParts;
    final chapterProgress = chaptersInCurrentPart > 0
        ? (currentChapter / chaptersInCurrentPart) / totalParts
        : 0.0;

    return (partProgress + chapterProgress).clamp(0.0, 1.0);
  }

  /// Estimate remaining time based on current progress
  static Duration? estimateRemainingTime({
    required DateTime startTime,
    required double currentProgress,
  }) {
    if (currentProgress <= 0) return null;

    final elapsed = DateTime.now().difference(startTime);
    final totalEstimated = elapsed.inMilliseconds / currentProgress;
    final remaining = totalEstimated - elapsed.inMilliseconds;

    return Duration(milliseconds: max(0, remaining.round()));
  }

  /// Format duration for display
  static String formatDuration(Duration duration) {
    final hours = duration.inHours;
    final minutes = duration.inMinutes.remainder(60);
    final seconds = duration.inSeconds.remainder(60);

    if (hours > 0) {
      return '$hours时$minutes分$seconds秒';
    } else if (minutes > 0) {
      return '$minutes分$seconds秒';
    } else {
      return '$seconds秒';
    }
  }
}
