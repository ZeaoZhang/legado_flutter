import 'package:legado_ios/utils/logger.dart';
import 'package:flutter/foundation.dart';
import 'package:legado_ios/models/book_source.dart';
import 'package:legado_ios/models/book.dart';
import 'package:legado_ios/models/book_chapter.dart';
import 'package:legado_ios/services/javascript/rule_js_executor.dart';

/// Rule Hook executor for book source JavaScript hooks
///
/// Handles execution of various JS hooks defined in book sources:
/// - loginCheckJs: Login verification
/// - coverDecodeJs: Cover image decoding
/// - TocRule.preUpdateJs: TOC pre-processing
/// - TocRule.formatJs: TOC formatting
/// - ContentRule.webJs: Content WebView injection
/// - ContentRule.imageDecode: Image decoding
class RuleHookExecutor {
  RuleHookExecutor({RuleJsExecutor? jsExecutor})
    : _jsExecutor = jsExecutor ?? RuleJsExecutor.instance;

  final RuleJsExecutor _jsExecutor;

  /// Execute loginCheckJs hook
  ///
  /// Checks if user is logged in by executing the loginCheckJs script.
  /// Returns true if logged in, false otherwise.
  Future<bool> executeLoginCheck({
    required BookSource source,
    required String responseBody,
    String? baseUrl,
  }) async {
    final loginCheckJs = source.loginCheckJs;
    if (loginCheckJs == null || loginCheckJs.isEmpty) {
      // No login check defined, assume logged in
      return true;
    }

    try {
      final context = RuleContext(
        source: source,
        result: responseBody,
        baseUrl: baseUrl,
      );

      final result = await _jsExecutor.execute(loginCheckJs, context);

      // Convert result to boolean
      if (result == null) return false;
      if (result is bool) return result;
      if (result is String) {
        final lower = result.toLowerCase();
        return lower == 'true' || lower == '1' || lower == 'yes';
      }
      if (result is num) return result != 0;

      return false;
    } catch (e) {
      if (kDebugMode) {
        AppLogger.instance.debug(
          '[RuleHookExecutor] loginCheckJs execution failed: $e',
        );
      }
      // On error, assume not logged in for safety
      return false;
    }
  }

  /// Execute coverDecodeJs hook
  ///
  /// Decodes/transforms a cover URL using the coverDecodeJs script.
  /// Returns the decoded URL, or the original URL if no hook is defined.
  Future<String> executeCoverDecode({
    required BookSource source,
    required String coverUrl,
    String? baseUrl,
  }) async {
    final coverDecodeJs = source.coverDecodeJs;
    if (coverDecodeJs == null || coverDecodeJs.isEmpty) {
      return coverUrl; // No decoding needed
    }

    try {
      final context = RuleContext(
        source: source,
        result: coverUrl,
        baseUrl: baseUrl,
      );

      final result = await _jsExecutor.execute(coverDecodeJs, context);
      return result?.toString() ?? coverUrl;
    } catch (e) {
      if (kDebugMode) {
        AppLogger.instance.debug(
          '[RuleHookExecutor] coverDecodeJs execution failed: $e',
        );
      }
      // Return original URL on error
      return coverUrl;
    }
  }

  /// Execute TocRule.preUpdateJs hook
  ///
  /// Pre-processes the TOC (table of contents) HTML before parsing.
  /// Returns the processed HTML.
  Future<String> executeTocPreUpdate({
    required BookSource source,
    required String tocHtml,
    required Book book,
    String? baseUrl,
  }) async {
    final preUpdateJs = source.ruleToc?.preUpdateJs;
    if (preUpdateJs == null || preUpdateJs.isEmpty) {
      return tocHtml; // No pre-processing needed
    }

    try {
      final context = RuleContext(
        source: source,
        book: book,
        result: tocHtml,
        baseUrl: baseUrl,
      );

      final result = await _jsExecutor.execute(preUpdateJs, context);
      return result?.toString() ?? tocHtml;
    } catch (e) {
      if (kDebugMode) {
        AppLogger.instance.debug(
          '[RuleHookExecutor] preUpdateJs execution failed: $e',
        );
      }
      // Return original HTML on error
      return tocHtml;
    }
  }

  /// Execute TocRule.formatJs hook
  ///
  /// Formats a chapter title using the formatJs script.
  /// Returns the formatted title.
  Future<String> executeTocFormat({
    required BookSource source,
    required String chapterTitle,
    required Book book,
    String? baseUrl,
  }) async {
    final formatJs = source.ruleToc?.formatJs;
    if (formatJs == null || formatJs.isEmpty) {
      return chapterTitle; // No formatting needed
    }

    try {
      final context = RuleContext(
        source: source,
        book: book,
        result: chapterTitle,
        title: chapterTitle,
        baseUrl: baseUrl,
      );

      final result = await _jsExecutor.execute(formatJs, context);
      return result?.toString() ?? chapterTitle;
    } catch (e) {
      if (kDebugMode) {
        AppLogger.instance.debug(
          '[RuleHookExecutor] formatJs execution failed: $e',
        );
      }
      // Return original title on error
      return chapterTitle;
    }
  }

  /// Execute ContentRule.webJs hook
  ///
  /// Returns JavaScript code to be injected into WebView for content extraction.
  /// This is typically used for sources that require JavaScript execution in a browser.
  Future<String?> executeContentWebJs({
    required BookSource source,
    required Book book,
    required BookChapter chapter,
    String? baseUrl,
    String? html,
  }) async {
    final webJs = source.ruleContent?.webJs;
    if (webJs == null || webJs.isEmpty) {
      return null; // No WebView JS defined
    }

    try {
      final context = RuleContext(
        source: source,
        book: book,
        chapter: chapter,
        result: html,
        baseUrl: baseUrl,
      );

      final result = await _jsExecutor.execute(webJs, context);
      return result?.toString();
    } catch (e) {
      if (kDebugMode) {
        AppLogger.instance.debug(
          '[RuleHookExecutor] webJs execution failed: $e',
        );
      }
      return null;
    }
  }

  /// Execute ContentRule.imageDecode hook
  ///
  /// Decodes/transforms an image URL using the imageDecode script.
  /// Returns the decoded URL, or the original URL if no hook is defined.
  Future<String> executeImageDecode({
    required BookSource source,
    required String imageUrl,
    required Book book,
    required BookChapter chapter,
    String? baseUrl,
  }) async {
    final imageDecode = source.ruleContent?.imageDecode;
    if (imageDecode == null || imageDecode.isEmpty) {
      return imageUrl; // No decoding needed
    }

    try {
      final context = RuleContext(
        source: source,
        book: book,
        chapter: chapter,
        result: imageUrl,
        src: imageUrl,
        baseUrl: baseUrl,
      );

      final result = await _jsExecutor.execute(imageDecode, context);
      return result?.toString() ?? imageUrl;
    } catch (e) {
      if (kDebugMode) {
        AppLogger.instance.debug(
          '[RuleHookExecutor] imageDecode execution failed: $e',
        );
      }
      // Return original URL on error
      return imageUrl;
    }
  }

  /// Decodes raw image response bytes using ContentRule.imageDecode.
  Future<Uint8List> executeImageDecodeBytes({
    required BookSource source,
    required Uint8List imageBytes,
    required String imageUrl,
    required Book book,
    required BookChapter chapter,
    String? baseUrl,
  }) async {
    final imageDecode = source.ruleContent?.imageDecode;
    if (imageDecode == null || imageDecode.trim().isEmpty) return imageBytes;

    try {
      final result = await _jsExecutor.execute(
        imageDecode,
        RuleContext(
          source: source,
          book: book,
          chapter: chapter,
          baseUrl: baseUrl ?? chapter.url,
          src: imageUrl,
          resultBytes: imageBytes,
        ),
      );
      final decoded = _decodeImageBytes(result);
      return decoded == null || decoded.isEmpty ? imageBytes : decoded;
    } catch (error) {
      if (kDebugMode) {
        AppLogger.instance.debug(
          '[RuleHookExecutor] imageDecode bytes execution failed: $error',
        );
      }
      return imageBytes;
    }
  }

  static Uint8List? _decodeImageBytes(dynamic value) {
    if (value is Uint8List) return value;
    if (value is List) {
      final bytes = <int>[];
      for (final item in value) {
        if (item is! num || item != item.toInt()) return null;
        bytes.add(item.toInt() & 0xff);
      }
      return Uint8List.fromList(bytes);
    }
    if (value is Map) {
      final indexedBytes = <int, int>{};
      for (final entry in value.entries) {
        final index = int.tryParse(entry.key.toString());
        final item = entry.value;
        if (index == null ||
            index < 0 ||
            item is! num ||
            item != item.toInt()) {
          return null;
        }
        indexedBytes[index] = item.toInt() & 0xff;
      }
      if (indexedBytes.isEmpty) return null;
      final length = indexedBytes.length;
      if (indexedBytes.keys.any((index) => index >= length)) return null;
      return Uint8List.fromList(
        List<int>.generate(length, (index) => indexedBytes[index]!),
      );
    }
    return null;
  }

  /// Batch execute imageDecode for multiple image URLs
  ///
  /// Useful for processing all images in a chapter content at once.
  Future<List<String>> executeImageDecodeBatch({
    required BookSource source,
    required List<String> imageUrls,
    required Book book,
    required BookChapter chapter,
    String? baseUrl,
  }) async {
    final imageDecode = source.ruleContent?.imageDecode;
    if (imageDecode == null || imageDecode.isEmpty) {
      return imageUrls; // No decoding needed
    }

    final decodedUrls = <String>[];
    for (final url in imageUrls) {
      final decoded = await executeImageDecode(
        source: source,
        imageUrl: url,
        book: book,
        chapter: chapter,
        baseUrl: baseUrl,
      );
      decodedUrls.add(decoded);
    }

    return decodedUrls;
  }
}
