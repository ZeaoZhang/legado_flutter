import 'dart:convert';
import 'package:crypto/crypto.dart';

/// 缓存 Key 生成工具
///
/// 统一所有缓存目录/文件的 key 生成规则，避免不同模块使用不一致的策略导致缓存污染。
class CacheKeyUtils {
  CacheKeyUtils._();

  /// 生成书籍缓存目录名
  ///
  /// 使用 MD5 哈希确保：
  /// 1. 目录名安全（无特殊字符如 :// / 等）
  /// 2. 固定长度（32字符）
  /// 3. 跨模块一致性
  ///
  /// [bookUrl] 书籍URL（唯一标识）
  /// 返回 MD5 哈希字符串
  static String generateBookCacheKey(String bookUrl) {
    final bytes = utf8.encode(bookUrl);
    final digest = md5.convert(bytes);
    return digest.toString();
  }

  /// 生成章节缓存文件名
  ///
  /// [chapterIndex] 章节索引
  /// 返回形如 "chapter_0.txt" 的文件名
  static String generateChapterFileName(int chapterIndex) {
    return 'chapter_$chapterIndex.txt';
  }
}
