import 'package:json_annotation/json_annotation.dart';
import 'package:legado_ios/utils/lenient_json_decoder.dart';

part 'explore_kind.g.dart';

/// 发现类型模型（对应 Android 的 ExploreKind）
/// 从 BookSource.exploreUrl 解析而来
@JsonSerializable()
class ExploreKind {
  /// 规则标题（如"热门推荐"、"完本精品"）
  final String title;

  /// 发现URL
  final String url;

  /// 展示样式（0: 列表，1: 网格）
  final int style;

  const ExploreKind({required this.title, required this.url, this.style = 0});

  /// 从 BookSource.exploreUrl 解析发现规则列表（同步版本）
  /// 支持多种格式：
  /// - 旧格式：标题1::URL1\n标题2::URL2 或 标题1::URL1&&标题2::URL2
  /// - JSON 数组：`[{"title":"分类","url":"/path/{{page}}","style":{...}}, ...]`
  /// - JS 动态生成：以 `<js>` 或 `@js:` 开头（返回空列表，需要异步执行）
  ///
  /// 注意：此方法不支持 JS 动态生成，请使用 parseFromExploreUrlAsync
  static List<ExploreKind> parseFromExploreUrl(String? exploreUrl) {
    if (exploreUrl == null || exploreUrl.isEmpty) {
      return [];
    }

    final text = exploreUrl.trim();

    // 检查是否为 JS 动态生成（需要异步执行）
    if (_isJsExploreUrl(text)) {
      // JS 脚本需要异步解析，同步方法返回空列表
      // 调用方应使用 parseFromExploreUrlAsync
      return [];
    }

    return _parseExploreRuleStr(text);
  }

  /// 从 BookSource.exploreUrl 解析发现规则列表（异步版本）
  /// 支持 JS 动态生成
  ///
  /// [exploreUrl] 发现规则字符串
  /// [jsEvaluator] JS 执行器函数，用于执行 JS 代码生成规则
  ///   - 参数：JS 代码字符串
  ///   - 返回：JS 执行结果字符串
  static Future<List<ExploreKind>> parseFromExploreUrlAsync(
    String? exploreUrl, {
    Future<String> Function(String jsCode)? jsEvaluator,
  }) async {
    if (exploreUrl == null || exploreUrl.isEmpty) {
      return [];
    }

    final text = exploreUrl.trim();

    // 检查是否为 JS 动态生成
    if (_isJsExploreUrl(text)) {
      if (jsEvaluator == null) {
        // 未提供 JS 执行器，无法解析 JS 脚本
        return [];
      }

      // 提取并执行 JS 代码，不捕获异常让错误向上传递
      // 调用方应该处理异常并向用户展示错误信息
      final jsCode = _extractJsCode(text);
      final jsResult = await jsEvaluator(jsCode);

      // 解析 JS 返回的规则字符串
      return _parseExploreRuleStr(jsResult.trim());
    }

    return _parseExploreRuleStr(text);
  }

  /// 检查 exploreUrl 是否为 JS 脚本
  static bool _isJsExploreUrl(String text) {
    final lower = text.toLowerCase();
    return lower.startsWith('<js>') || lower.startsWith('@js:');
  }

  /// 从 exploreUrl 中提取 JS 代码
  static String _extractJsCode(String text) {
    final lower = text.toLowerCase();
    if (lower.startsWith('@js:')) {
      return text.substring(4);
    } else if (lower.startsWith('<js>')) {
      // 查找 </js> 结束标签
      final endIndex = text.toLowerCase().lastIndexOf('</js>');
      if (endIndex > 4) {
        return text.substring(4, endIndex);
      }
      // 没有结束标签，使用剩余部分
      return text.substring(4);
    }
    return text;
  }

  /// 解析规则字符串（非 JS）
  static List<ExploreKind> _parseExploreRuleStr(String ruleStr) {
    if (ruleStr.isEmpty) {
      return [];
    }

    // JSON 数组 - 使用宽松 JSON 解析器
    if (ruleStr.startsWith('[')) {
      final decoded = LenientJsonDecoder.decodeList(ruleStr);
      if (decoded != null) {
        return _parseJsonArray(decoded);
      }
      // JSON 解析失败，静默 fallback 到旧格式
    }

    // 旧格式：使用 && 或换行分隔（与 Android "(&&|\n)+" 正则一致）
    final rules = <ExploreKind>[];
    // 先按 && 分割，再按换行分割
    final segments = ruleStr.split(RegExp(r'(&&|\n)+'));

    for (final raw in segments) {
      final line = raw.trim();
      if (line.isEmpty) continue;

      final parts = line.split('::');
      if (parts.length < 2) continue;

      final title = parts[0].trim();
      final url = parts[1].trim();
      final style = parts.length >= 3 ? int.tryParse(parts[2].trim()) ?? 0 : 0;

      if (title.isNotEmpty && url.isNotEmpty) {
        rules.add(ExploreKind(title: title, url: url, style: style));
      }
    }
    return rules;
  }

  /// 解析 JSON 数组为 ExploreKind 列表
  static List<ExploreKind> _parseJsonArray(List decoded) {
    return decoded
        .whereType<Map<String, dynamic>>()
        .map((item) {
          final title = (item['title'] ?? '').toString().trim();
          final url = (item['url'] ?? '').toString().trim();
          final styleVal = item['style'];
          int styleIndex = 0;
          if (styleVal is int) {
            styleIndex = styleVal;
          } else if (styleVal is Map) {
            // Android FlexChildStyle 格式，暂时忽略具体样式
            styleIndex = 0;
          }
          // title 和 url 都不能为空
          return (title.isNotEmpty && url.isNotEmpty)
              ? ExploreKind(title: title, url: url, style: styleIndex)
              : null;
        })
        .whereType<ExploreKind>()
        .toList();
  }

  /// 检查 exploreUrl 是否需要 JS 执行
  static bool requiresJsExecution(String? exploreUrl) {
    if (exploreUrl == null || exploreUrl.isEmpty) {
      return false;
    }
    return _isJsExploreUrl(exploreUrl.trim());
  }

  /// 构建带分页的URL
  /// 支持占位符：&lt;page&gt;, {{page}}, {{page-1}}
  String buildPageUrl(int page) {
    return url
        .replaceAll('<page>', page.toString())
        .replaceAll('{{page}}', page.toString())
        .replaceAll('{{page-1}}', (page - 1).toString());
  }

  /// 判断是否支持分页
  bool get supportsPagination {
    return url.contains('<page>') ||
        url.contains('{{page}}') ||
        url.contains('{{page-1}}');
  }

  /// 判断是否使用网格布局
  bool get isGridStyle => style == 1;

  factory ExploreKind.fromJson(Map<String, dynamic> json) =>
      _$ExploreKindFromJson(json);

  Map<String, dynamic> toJson() => _$ExploreKindToJson(this);

  ExploreKind copyWith({String? title, String? url, int? style}) {
    return ExploreKind(
      title: title ?? this.title,
      url: url ?? this.url,
      style: style ?? this.style,
    );
  }

  @override
  String toString() {
    return 'ExploreKind(title: $title, url: $url, style: $style)';
  }

  @override
  bool operator ==(Object other) {
    if (identical(this, other)) return true;
    return other is ExploreKind &&
        other.title == title &&
        other.url == url &&
        other.style == style;
  }

  @override
  int get hashCode => Object.hash(title, url, style);
}
