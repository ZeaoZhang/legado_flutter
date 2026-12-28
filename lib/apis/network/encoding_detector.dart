import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:charset/charset.dart' show gbk;
import 'package:legado_ios/apis/network/charset_recognizer.dart';
import 'package:legado_ios/utils/logger.dart';

/// 编码检测和内容解压缩工具
///
/// 功能：
/// 1. 自动检测并转换中文编码（GBK、GB18030、GB2312）为 UTF-8
/// 2. 自动解压 gzip、deflate 压缩的响应内容
class EncodingDetector {
  /// 支持的字符编码
  static const List<String> supportedEncodings = [
    'utf-8',
    'utf8',
    'gbk',
    'gb2312',
    'gb18030',
    'big5',
    'iso-8859-1',
    'windows-1252',
  ];

  /// 检测内容是否为 gzip 压缩格式
  ///
  /// gzip 魔数: 0x1F 0x8B
  static bool isGzipCompressed(Uint8List bytes) {
    if (bytes.length < 2) return false;
    return bytes[0] == 0x1F && bytes[1] == 0x8B;
  }

  /// 检测内容是否为 zlib/deflate 压缩格式
  ///
  /// zlib 头部特征: 第一个字节通常是 0x78 (CMF)
  /// 常见组合: 0x78 0x01 (无压缩), 0x78 0x9C (默认压缩), 0x78 0xDA (最佳压缩)
  static bool isZlibCompressed(Uint8List bytes) {
    if (bytes.length < 2) return false;
    // CMF 字节检查: 压缩方法为 deflate (低4位为8)
    if (bytes[0] != 0x78) return false;
    // FLG 字节检查: 常见值为 0x01, 0x5E, 0x9C, 0xDA
    final flg = bytes[1];
    return flg == 0x01 || flg == 0x5E || flg == 0x9C || flg == 0xDA;
  }

  /// 解压 gzip 压缩的数据
  static Uint8List? decompressGzip(Uint8List bytes) {
    try {
      final decompressed = gzip.decode(bytes);
      if (kDebugMode) {
        AppLogger.instance.debug(
          '[EncodingDetector] gzip 解压成功: ${bytes.length} -> ${decompressed.length} 字节',
        );
      }
      return Uint8List.fromList(decompressed);
    } catch (e) {
      if (kDebugMode) {
        // 说明：
        // - 部分客户端（Dio/HttpClient）可能已自动解压，但仍保留 Content-Encoding 头
        // - 或服务器错误地声明了 gzip，但实际返回未压缩内容
        // 这些情况都不应中断请求流程，因此仅记录调试日志并返回 null
        AppLogger.instance.debug('[EncodingDetector] gzip 解压失败（将回退到原始数据）: $e');
      }
      return null;
    }
  }

  /// 解压 zlib/deflate 压缩的数据
  static Uint8List? decompressZlib(Uint8List bytes) {
    try {
      final decompressed = zlib.decode(bytes);
      if (kDebugMode) {
        AppLogger.instance.debug(
          '[EncodingDetector] zlib 解压成功: ${bytes.length} -> ${decompressed.length} 字节',
        );
      }
      return Uint8List.fromList(decompressed);
    } catch (e) {
      if (kDebugMode) {
        AppLogger.instance.debug('[EncodingDetector] zlib 解压失败（将回退到原始数据）: $e');
      }
      return null;
    }
  }

  /// 自动检测并解压内容
  ///
  /// 根据 Content-Encoding 头或内容特征自动解压
  /// [bytes] 原始字节数据
  /// [contentEncoding] Content-Encoding 响应头的值
  /// 返回解压后的数据，如果不需要解压或解压失败则返回原始数据
  static Uint8List decompress(Uint8List bytes, {String? contentEncoding}) {
    // 优先根据 Content-Encoding 头判断
    if (contentEncoding != null && contentEncoding.isNotEmpty) {
      final encoding = contentEncoding.toLowerCase().trim();
      if (kDebugMode) {
        AppLogger.instance.debug(
          '[EncodingDetector] Content-Encoding: $encoding',
        );
      }

      if (encoding.contains('gzip')) {
        // 有些响应会被底层网络库自动解压（但仍带着 gzip 头），此时字节流不再包含 gzip 魔数
        // 若不先判断魔数，重复解压会触发 FormatException: Filter error, bad data
        if (!isGzipCompressed(bytes)) {
          if (kDebugMode) {
            AppLogger.instance.debug(
              '[EncodingDetector] Content-Encoding=gzip，但未检测到 gzip 魔数，跳过解压（可能已自动解压）',
            );
          }
          return bytes;
        }
        final decompressed = decompressGzip(bytes);
        if (decompressed != null) return decompressed;
        // 服务器声明 gzip 但解压失败，可能服务器错误配置，返回原始数据
        if (kDebugMode) {
          AppLogger.instance.debug(
            '[EncodingDetector] gzip 解压失败，服务器可能错误配置，返回原始数据',
          );
        }
        return bytes;
      } else if (encoding.contains('deflate')) {
        // deflate 可能是 raw deflate 或 zlib wrapped deflate
        // 说明：部分响应可能已被底层网络库自动解压，即使这里解压失败也会回退到原始数据
        if (isZlibCompressed(bytes)) {
          final decompressed = decompressZlib(bytes);
          if (decompressed != null) return decompressed;
        }
        // 如果 zlib 解压失败，尝试 raw deflate（跳过 zlib 头）
        if (bytes.length > 2) {
          try {
            final rawInflate = RawZLibFilter.inflateFilter();
            rawInflate.process(bytes, 0, bytes.length);
            final result = rawInflate.processed();
            if (result != null) {
              if (kDebugMode) {
                AppLogger.instance.debug('[EncodingDetector] raw deflate 解压成功');
              }
              return Uint8List.fromList(result);
            }
          } catch (e) {
            if (kDebugMode) {
              AppLogger.instance.debug(
                '[EncodingDetector] raw deflate 解压失败: $e',
              );
            }
          }
        }
        // deflate 解压全部失败，返回原始数据
        if (kDebugMode) {
          AppLogger.instance.debug(
            '[EncodingDetector] deflate 解压失败，服务器可能错误配置，返回原始数据',
          );
        }
        return bytes;
      } else if (encoding.contains('br')) {
        // Brotli 压缩：Dart 标准库不支持，返回原始数据
        // 实际上大多数服务器在客户端不支持 br 时会降级
        if (kDebugMode) {
          AppLogger.instance.debug('[EncodingDetector] Brotli 压缩不支持，返回原始数据');
        }
        return bytes;
      }
    }

    // 根据内容特征自动检测
    if (isGzipCompressed(bytes)) {
      if (kDebugMode) {
        AppLogger.instance.debug('[EncodingDetector] 检测到 gzip 魔数，尝试解压');
      }
      final decompressed = decompressGzip(bytes);
      if (decompressed != null) return decompressed;
    }

    if (isZlibCompressed(bytes)) {
      if (kDebugMode) {
        AppLogger.instance.debug('[EncodingDetector] 检测到 zlib 头部，尝试解压');
      }
      final decompressed = decompressZlib(bytes);
      if (decompressed != null) return decompressed;
    }

    // 无需解压或解压失败，返回原始数据
    return bytes;
  }

  /// Detect encoding from HTTP headers
  ///
  /// Extracts charset from Content-Type header
  static String? detectFromContentType(String? contentType) {
    if (contentType == null || contentType.isEmpty) {
      return null;
    }

    final match = RegExp(
      r'charset\s*=\s*([^;,\s]+)',
      caseSensitive: false,
    ).firstMatch(contentType);

    if (match != null) {
      final charset = match.group(1)?.toLowerCase().trim();
      if (charset != null && charset.isNotEmpty) {
        return _normalizeEncoding(charset);
      }
    }

    return null;
  }

  /// Detect encoding from HTML meta tags
  ///
  /// Scans HTML content for charset declarations
  // ignore_for_file: unnecessary_null_comparison, dead_code
  static String? detectFromHtml(String html) {
    // Check for HTML5 meta charset
    final encoding1 = RegExp(
      r'<meta\s+charset\s*=\s*["'
      "'"
      r']?([^"'
      "'"
      r'>\s]+)',
      caseSensitive: false,
    ).firstMatch(html)?.group(1);

    if (encoding1 != null) {
      return _normalizeEncoding(encoding1);
    }

    // Check for older meta http-equiv
    final encoding2 = RegExp(
      r'<meta\s+http-equiv\s*=\s*["'
      "'"
      r']?content-type["'
      "'"
      r']?\s+content\s*=\s*["'
      "'"
      r']?[^"'
      "'"
      r']*charset\s*=\s*([^"'
      "'"
      r'>\s]+)',
      caseSensitive: false,
    ).firstMatch(html)?.group(1);

    if (encoding2 != null) {
      return _normalizeEncoding(encoding2);
    }

    // Alternative format
    final encoding3 = RegExp(
      r'<meta\s+content\s*=\s*["'
      "'"
      r']?[^"'
      "'"
      r']*charset\s*=\s*([^"'
      "'"
      r'>\s]+)["'
      "'"
      r']?\s+http-equiv\s*=\s*["'
      "'"
      r']?content-type',
      caseSensitive: false,
    ).firstMatch(html)?.group(1);

    if (encoding3 != null) {
      return _normalizeEncoding(encoding3);
    }

    return null;
  }

  /// Detect encoding from byte order mark (BOM)
  ///
  /// Checks for UTF-8, UTF-16, UTF-32 BOMs
  static String? detectFromBom(Uint8List bytes) {
    if (bytes.length < 2) return null;

    // UTF-8 BOM: EF BB BF
    if (bytes.length >= 3 &&
        bytes[0] == 0xEF &&
        bytes[1] == 0xBB &&
        bytes[2] == 0xBF) {
      return 'utf-8';
    }

    // UTF-16 BE BOM: FE FF
    if (bytes[0] == 0xFE && bytes[1] == 0xFF) {
      return 'utf-16be';
    }

    // UTF-16 LE BOM: FF FE
    if (bytes[0] == 0xFF && bytes[1] == 0xFE) {
      return 'utf-16le';
    }

    // UTF-32 BE BOM: 00 00 FE FF
    if (bytes.length >= 4 &&
        bytes[0] == 0x00 &&
        bytes[1] == 0x00 &&
        bytes[2] == 0xFE &&
        bytes[3] == 0xFF) {
      return 'utf-32be';
    }

    // UTF-32 LE BOM: FF FE 00 00
    if (bytes.length >= 4 &&
        bytes[0] == 0xFF &&
        bytes[1] == 0xFE &&
        bytes[2] == 0x00 &&
        bytes[3] == 0x00) {
      return 'utf-32le';
    }

    return null;
  }

  /// Heuristic detection from byte content
  ///
  /// Attempts to detect encodings by analyzing byte patterns using ICU4J-like algorithm
  static String? detectFromBytes(Uint8List bytes) {
    if (bytes.isEmpty) return null;

    // Check BOM first
    final bomEncoding = detectFromBom(bytes);
    if (bomEncoding != null) return bomEncoding;

    // 使用 CharsetRecognizer 进行统计检测
    final recognizer = CharsetRecognizer();
    final match = recognizer.detect(bytes);

    if (match != null && match.confidence > 20) {
      if (kDebugMode) {
        AppLogger.instance.debug(
          '[EncodingDetector] CharsetRecognizer detected: ${match.name} (confidence=${match.confidence})',
        );
      }
      return _normalizeEncoding(match.name);
    }

    // Fallback: 简单的启发式检测
    final sample = bytes.length > 1024 ? bytes.sublist(0, 1024) : bytes;

    // Count high bytes (>= 0x80)
    int highByteCount = 0;
    for (final byte in sample) {
      if (byte >= 0x80) highByteCount++;
    }

    // If mostly ASCII, assume UTF-8
    if (highByteCount < sample.length * 0.1) {
      return 'utf-8';
    }

    // Check for valid UTF-8 sequences
    bool isValidUtf8 = _isValidUtf8(sample);
    if (isValidUtf8) {
      return 'utf-8';
    }

    // Default to GBK for Chinese content
    if (highByteCount > sample.length * 0.3) {
      return 'gbk';
    }

    return 'utf-8'; // Fallback
  }

  /// Convert bytes to UTF-8 string with encoding detection
  ///
  /// Tries multiple detection methods and converts to UTF-8
  static String decode({
    required Uint8List bytes,
    String? declaredEncoding,
    String? contentType,
  }) {
    if (bytes.isEmpty) return '';
    final declared = declaredEncoding == null
        ? null
        : _normalizeEncoding(declaredEncoding);
    final encoding =
        declared ?? detectFromBom(bytes) ?? detectFromContentType(contentType);
    if (encoding != null && encoding != 'utf-8') {
      final text = _decodeWithEncoding(bytes, encoding);
      if (text != null) return text;
    }

    // 有效 UTF-8 只解码一次，避免过期的 meta 和统计误判。
    try {
      return utf8.decode(bytes);
    } on FormatException {
      final head = latin1.decoder.convert(
        bytes,
        0,
        bytes.length.clamp(0, 4096),
      );
      final meta = detectFromHtml(head);
      if (meta != null && meta != 'utf-8') {
        final text = _decodeWithEncoding(bytes, meta);
        if (text != null) return text;
      }
      // HTML 前缀可能全是 ASCII，从首个非 ASCII 字节开始取样。
      final start = bytes.indexWhere((b) => b >= 0x80);
      final sample = Uint8List.sublistView(
        bytes,
        start,
        (start + 8000).clamp(start, bytes.length),
      );
      final detected = _hasChineseBytePairs(sample)
          ? 'gbk'
          : detectFromBytes(sample);
      if (detected != null && detected != 'utf-8') {
        final text = _decodeWithEncoding(bytes, detected);
        if (text != null) return text;
      }
      return utf8.decode(bytes, allowMalformed: true);
    }
  }

  // 短书名混在大量 HTML 中时，按字节占比统计会误判为 ASCII。
  // 仅在严格 UTF-8 已失败、且所有非 ASCII 字节都符合 GBK 时采用。
  static bool _hasChineseBytePairs(Uint8List sample) {
    var hanPairs = 0;
    for (var i = 0; i < sample.length; i++) {
      final lead = sample[i];
      if (lead < 0x80) continue;
      if (lead < 0x81 || lead > 0xfe || ++i == sample.length) return false;
      final trail = sample[i];
      if (trail < 0x40 || trail == 0x7f || trail > 0xfe) return false;
      if (lead >= 0xb0 && lead <= 0xf7 && trail >= 0xa1) hanPairs++;
    }
    return hanPairs >= 2;
  }

  /// Normalize encoding name to standard format
  static String? _normalizeEncoding(String encoding) {
    final normalized = encoding.toLowerCase().trim();

    // Map common variations to standard names
    switch (normalized) {
      case 'utf-8':
      case 'utf8':
        return 'utf-8';
      case 'gbk':
      case 'gb2312':
      case 'gb18030':
      case 'chinese':
      case 'cn-gb':
        return 'gbk'; // GBK codec handles all these
      case 'big5':
      case 'big-5':
        return 'big5';
      case 'shift_jis':
      case 'shift-jis':
      case 'sjis':
      case 'ms_kanji':
      case 'csshiftjis':
        return 'shift_jis';
      case 'euc-jp':
      case 'eucjp':
      case 'x-euc-jp':
        return 'euc-jp';
      case 'euc-kr':
      case 'euckr':
      case 'ks_c_5601-1987':
      case 'korean':
        return 'euc-kr';
      case 'iso-8859-1':
      case 'latin1':
      case 'latin-1':
        return 'iso-8859-1';
      case 'windows-1252':
      case 'cp1252':
        return 'windows-1252';
      case 'utf-16be':
      case 'utf16be':
        return 'utf-16be';
      case 'utf-16le':
      case 'utf16le':
        return 'utf-16le';
      case 'utf-32be':
      case 'utf32be':
        return 'utf-32be';
      case 'utf-32le':
      case 'utf32le':
        return 'utf-32le';
      default:
        if (normalized.startsWith('utf')) return 'utf-8';
        if (normalized.contains('gb')) return 'gbk';
        if (normalized.contains('shift') || normalized.contains('sjis')) {
          return 'shift_jis';
        }
        if (normalized.contains('euc') && normalized.contains('jp')) {
          return 'euc-jp';
        }
        if (normalized.contains('euc') && normalized.contains('kr')) {
          return 'euc-kr';
        }
        return null;
    }
  }

  /// Decode bytes with specific encoding
  static String? _decodeWithEncoding(Uint8List bytes, String encoding) {
    try {
      switch (encoding) {
        case 'utf-8':
          return utf8.decode(bytes, allowMalformed: false);

        case 'gbk':
          // Use the GBK mapping for the GB2312 family.
          return gbk.decode(bytes, allowMalformed: true);

        case 'iso-8859-1':
        case 'windows-1252':
          // These are similar, use Latin1
          return latin1.decode(bytes);

        case 'shift_jis':
        case 'euc-jp':
        case 'euc-kr':
        case 'big5':
          // 这些编码 Dart 原生不支持，尝试用 GBK 或 UTF-8 解码
          // 实际项目中可能需要引入额外的编码库
          // 这里先尝试 UTF-8 兼容模式
          try {
            return utf8.decode(bytes, allowMalformed: true);
          } catch (e) {
            // UTF-8 兼容模式解码失败时尝试 GBK 兜底
            if (kDebugMode) {
              AppLogger.instance.error(
                '[EncodingDetector] 亚洲编码 UTF-8 兜底解码失败: $e',
              );
            }
            try {
              return gbk.decode(bytes, allowMalformed: true);
            } catch (gbkError) {
              // GBK 兜底也失败时返回 null 交由上层处理
              if (kDebugMode) {
                AppLogger.instance.error(
                  '[EncodingDetector] 亚洲编码 GBK 兜底解码失败: $gbkError',
                );
              }
              return null;
            }
          }

        case 'utf-16be':
          return _decodeUtf16Be(bytes);

        case 'utf-16le':
          return _decodeUtf16Le(bytes);

        default:
          // Fallback to UTF-8
          return utf8.decode(bytes, allowMalformed: true);
      }
    } catch (e) {
      if (kDebugMode) {
        AppLogger.instance.error(
          '[EncodingDetector] Failed to decode with $encoding: $e',
        );
      }
      return null;
    }
  }

  /// 解码 UTF-16 BE
  static String _decodeUtf16Be(Uint8List bytes) {
    final buffer = StringBuffer();
    int start = 0;
    // 跳过 BOM
    if (bytes.length >= 2 && bytes[0] == 0xFE && bytes[1] == 0xFF) {
      start = 2;
    }
    for (int i = start; i < bytes.length - 1; i += 2) {
      int codeUnit = (bytes[i] << 8) | bytes[i + 1];
      buffer.writeCharCode(codeUnit);
    }
    return buffer.toString();
  }

  /// 解码 UTF-16 LE
  static String _decodeUtf16Le(Uint8List bytes) {
    final buffer = StringBuffer();
    int start = 0;
    // 跳过 BOM
    if (bytes.length >= 2 && bytes[0] == 0xFF && bytes[1] == 0xFE) {
      start = 2;
    }
    for (int i = start; i < bytes.length - 1; i += 2) {
      int codeUnit = bytes[i] | (bytes[i + 1] << 8);
      buffer.writeCharCode(codeUnit);
    }
    return buffer.toString();
  }

  /// Check if bytes form valid UTF-8 sequences
  static bool _isValidUtf8(Uint8List bytes) {
    try {
      utf8.decode(bytes, allowMalformed: false);
      return true;
    } catch (e) {
      return false;
    }
  }
}
