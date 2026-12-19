/// 日期时间工具类
/// 提供日期格式化、相对时间等功能
library;

/// 格式化时间戳为易读的字符串
String formatTimestamp(int timestamp) {
  final dateTime = DateTime.fromMillisecondsSinceEpoch(timestamp);
  final now = DateTime.now();
  final difference = now.difference(dateTime);

  // 同一天
  if (difference.inDays == 0) {
    if (difference.inHours == 0) {
      if (difference.inMinutes == 0) {
        return '刚刚';
      }
      return '${difference.inMinutes}分钟前';
    }
    return '${difference.inHours}小时前';
  }

  // 昨天
  if (difference.inDays == 1) {
    return '昨天';
  }

  // 7天内
  if (difference.inDays < 7) {
    return '${difference.inDays}天前';
  }

  // 今年
  if (dateTime.year == now.year) {
    return '${dateTime.month}月${dateTime.day}日';
  }

  // 其他年份
  return '${dateTime.year}年${dateTime.month}月${dateTime.day}日';
}

/// 格式化日期为标准格式
String formatDate(DateTime dateTime, {String format = 'yyyy-MM-dd'}) {
  final year = dateTime.year.toString();
  final month = dateTime.month.toString().padLeft(2, '0');
  final day = dateTime.day.toString().padLeft(2, '0');
  final hour = dateTime.hour.toString().padLeft(2, '0');
  final minute = dateTime.minute.toString().padLeft(2, '0');
  final second = dateTime.second.toString().padLeft(2, '0');

  return format
      .replaceAll('yyyy', year)
      .replaceAll('MM', month)
      .replaceAll('dd', day)
      .replaceAll('HH', hour)
      .replaceAll('mm', minute)
      .replaceAll('ss', second);
}

/// 格式化文件大小
String formatFileSize(int bytes) {
  if (bytes < 1024) {
    return '${bytes}B';
  } else if (bytes < 1024 * 1024) {
    return '${(bytes / 1024).toStringAsFixed(1)}KB';
  } else if (bytes < 1024 * 1024 * 1024) {
    return '${(bytes / (1024 * 1024)).toStringAsFixed(1)}MB';
  } else {
    return '${(bytes / (1024 * 1024 * 1024)).toStringAsFixed(2)}GB';
  }
}
