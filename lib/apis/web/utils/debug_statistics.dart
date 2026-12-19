/// 调试性能统计
///
/// 记录每个调试步骤的耗时和性能指标
class DebugStatistics {
  final DateTime startTime;
  DateTime? endTime;

  // 各步骤耗时（毫秒）
  int? searchTime;
  int? bookInfoTime;
  int? tocTime;
  int? contentTime;
  int? exploreTime;

  // 网络统计
  int networkRequests = 0;
  int totalBytes = 0;

  // 解析结果统计
  int? searchResultCount;
  int? chapterCount;
  int? contentLength;

  DebugStatistics({DateTime? startTime})
    : startTime = startTime ?? DateTime.now();

  /// 标记结束
  void markEnd() {
    endTime = DateTime.now();
  }

  /// 总耗时（毫秒）
  int get totalDuration {
    final end = endTime ?? DateTime.now();
    return end.difference(startTime).inMilliseconds;
  }

  /// 生成统计报告
  String generateReport() {
    final buffer = StringBuffer();
    buffer.writeln('═══════════════════════════════════════');
    buffer.writeln('           调试性能报告');
    buffer.writeln('═══════════════════════════════════════');

    if (searchTime != null) {
      buffer.writeln('搜索耗时: ${searchTime}ms');
      if (searchResultCount != null) {
        buffer.writeln('  └─ 找到书籍: $searchResultCount 本');
      }
    }

    if (bookInfoTime != null) {
      buffer.writeln('详情解析: ${bookInfoTime}ms');
    }

    if (tocTime != null) {
      buffer.writeln('目录解析: ${tocTime}ms');
      if (chapterCount != null) {
        buffer.writeln('  └─ 章节数量: $chapterCount 章');
      }
    }

    if (contentTime != null) {
      buffer.writeln('正文解析: ${contentTime}ms');
      if (contentLength != null) {
        buffer.writeln('  └─ 内容长度: $contentLength 字');
      }
    }

    if (exploreTime != null) {
      buffer.writeln('发现页解析: ${exploreTime}ms');
    }

    buffer.writeln('───────────────────────────────────────');
    buffer.writeln('总耗时: ${totalDuration}ms');
    buffer.writeln('网络请求数: $networkRequests 次');
    if (totalBytes > 0) {
      buffer.writeln('总流量: ${_formatBytes(totalBytes)}');
    }
    buffer.writeln('═══════════════════════════════════════');

    return buffer.toString();
  }

  /// 格式化字节数
  String _formatBytes(int bytes) {
    if (bytes < 1024) {
      return '$bytes B';
    } else if (bytes < 1024 * 1024) {
      return '${(bytes / 1024).toStringAsFixed(2)} KB';
    } else {
      return '${(bytes / 1024 / 1024).toStringAsFixed(2)} MB';
    }
  }

  /// 转为 JSON
  Map<String, dynamic> toJson() {
    return {
      'startTime': startTime.toIso8601String(),
      'endTime': endTime?.toIso8601String(),
      'totalDuration': totalDuration,
      'searchTime': searchTime,
      'bookInfoTime': bookInfoTime,
      'tocTime': tocTime,
      'contentTime': contentTime,
      'exploreTime': exploreTime,
      'networkRequests': networkRequests,
      'totalBytes': totalBytes,
      'searchResultCount': searchResultCount,
      'chapterCount': chapterCount,
      'contentLength': contentLength,
    };
  }
}
