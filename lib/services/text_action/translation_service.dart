import 'package:legado_ios/utils/logger.dart';
import 'dart:convert';
import 'package:crypto/crypto.dart';
import 'package:dio/dio.dart';
import 'package:legado_ios/models/text_action/translation_result.dart';

/// 翻译服务
/// 提供多种翻译引擎的文本翻译功能
class TranslationService {
  /// 单例模式
  factory TranslationService() => _instance;
  TranslationService._() {
    _dio = Dio(
      BaseOptions(
        connectTimeout: const Duration(seconds: 15),
        receiveTimeout: const Duration(seconds: 15),
        headers: <String, dynamic>{
          'Content-Type': 'application/json',
          'User-Agent': 'Legado/1.0',
        },
      ),
    );
  }
  static final TranslationService _instance = TranslationService._();

  late Dio _dio;

  // 翻译历史记录
  final List<TranslationResult> _history = <TranslationResult>[];

  /// 翻译文本
  /// [text] 要翻译的文本
  /// [targetLang] 目标语言
  /// [engine] 翻译引擎配置
  /// [sourceLang] 源语言（可选，auto表示自动检测）
  Future<TranslationResult> translate(
    String text, {
    required String targetLang,
    required TranslationEngine engine,
    String sourceLang = 'auto',
  }) async {
    try {
      TranslationResult result;

      switch (engine.id) {
        case 'baidu':
          result = await _translateBaidu(text, targetLang, engine, sourceLang);
        case 'youdao':
          result = await _translateYoudao(text, targetLang, engine, sourceLang);
        default:
          throw Exception('不支持的翻译引擎: ${engine.id}');
      }

      // 添加到历史记录
      _history.insert(0, result);
      if (_history.length > 100) {
        _history.removeRange(100, _history.length);
      }

      return result;
    } catch (e) {
      AppLogger.instance.debug('翻译失败: $e');
      rethrow;
    }
  }

  /// 百度翻译API
  Future<TranslationResult> _translateBaidu(
    String text,
    String targetLang,
    TranslationEngine engine,
    String sourceLang,
  ) async {
    if (engine.appId == null || engine.apiKey == null) {
      throw Exception('百度翻译需要配置AppID和密钥');
    }

    try {
      // 生成签名
      final String salt = DateTime.now().millisecondsSinceEpoch.toString();
      final String sign = _generateBaiduSign(
        text,
        engine.appId!,
        salt,
        engine.apiKey!,
      );

      final Map<String, dynamic> params = <String, dynamic>{
        'q': text,
        'from': sourceLang,
        'to': targetLang,
        'appid': engine.appId,
        'salt': salt,
        'sign': sign,
      };

      final Response<dynamic> response = await _dio.get(
        engine.apiUrl,
        queryParameters: params,
      );

      if (response.statusCode == 200) {
        final Map<String, dynamic> data = response.data as Map<String, dynamic>;

        if (data.containsKey('error_code')) {
          throw Exception('百度翻译错误: ${data['error_msg']}');
        }

        if (data.containsKey('trans_result')) {
          final List<dynamic> results = data['trans_result'] as List<dynamic>;
          if (results.isNotEmpty) {
            final Map<String, dynamic> result =
                results[0] as Map<String, dynamic>;
            final String translated = result['dst'] as String;
            final String detectedFrom = data['from'] as String? ?? sourceLang;

            return TranslationResult(
              sourceText: text,
              translatedText: translated,
              sourceLang: detectedFrom,
              targetLang: targetLang,
              engine: engine.name,
            );
          }
        }

        throw Exception('百度翻译返回数据格式错误');
      } else {
        throw Exception('百度翻译请求失败: ${response.statusCode}');
      }
    } catch (e) {
      AppLogger.instance.debug('百度翻译失败: $e');
      rethrow;
    }
  }

  /// 生成百度翻译签名
  String _generateBaiduSign(
    String query,
    String appId,
    String salt,
    String key,
  ) {
    final String str = '$appId$query$salt$key';
    final List<int> bytes = utf8.encode(str);
    final Digest digest = md5.convert(bytes);
    return digest.toString();
  }

  /// 有道翻译API
  Future<TranslationResult> _translateYoudao(
    String text,
    String targetLang,
    TranslationEngine engine,
    String sourceLang,
  ) async {
    if (engine.appId == null || engine.apiKey == null) {
      throw Exception('有道翻译需要配置AppKey和AppSecret');
    }

    try {
      // 生成签名
      final String salt = DateTime.now().millisecondsSinceEpoch.toString();
      final String curtime = (DateTime.now().millisecondsSinceEpoch ~/ 1000)
          .toString();
      final String sign = _generateYoudaoSign(
        text,
        engine.appId!,
        salt,
        curtime,
        engine.apiKey!,
      );

      final Map<String, dynamic> params = <String, dynamic>{
        'q': text,
        'from': sourceLang,
        'to': targetLang,
        'appKey': engine.appId,
        'salt': salt,
        'sign': sign,
        'signType': 'v3',
        'curtime': curtime,
      };

      final Response<dynamic> response = await _dio.get(
        engine.apiUrl,
        queryParameters: params,
      );

      if (response.statusCode == 200) {
        final Map<String, dynamic> data = response.data as Map<String, dynamic>;

        if (data.containsKey('errorCode') &&
            data['errorCode'] as String != '0') {
          throw Exception('有道翻译错误: ${data['errorCode']}');
        }

        if (data.containsKey('translation')) {
          final List<dynamic> translation =
              data['translation'] as List<dynamic>;
          if (translation.isNotEmpty) {
            final String translated = translation[0] as String;
            final String detectedFrom = data['l'] as String? ?? sourceLang;

            return TranslationResult(
              sourceText: text,
              translatedText: translated,
              sourceLang: detectedFrom.split('2')[0],
              targetLang: targetLang,
              engine: engine.name,
            );
          }
        }

        throw Exception('有道翻译返回数据格式错误');
      } else {
        throw Exception('有道翻译请求失败: ${response.statusCode}');
      }
    } catch (e) {
      AppLogger.instance.debug('有道翻译失败: $e');
      rethrow;
    }
  }

  /// 生成有道翻译签名
  String _generateYoudaoSign(
    String query,
    String appKey,
    String salt,
    String curtime,
    String appSecret,
  ) {
    String input;
    if (query.length <= 20) {
      input = query;
    } else {
      input =
          query.substring(0, 10) +
          query.length.toString() +
          query.substring(query.length - 10);
    }

    final String str = '$appKey$input$salt$curtime$appSecret';
    final List<int> bytes = utf8.encode(str);
    final Digest digest = sha256.convert(bytes);
    return digest.toString();
  }

  /// 自动检测语言
  Future<String> detectLanguage(String text) async {
    // 简单的语言检测
    // 可以根据字符判断是中文、英文还是其他语言
    if (RegExp(r'[\u4e00-\u9fa5]').hasMatch(text)) {
      return 'zh'; // 中文
    } else if (RegExp(r'^[a-zA-Z\s.,!?]+$').hasMatch(text)) {
      return 'en'; // 英文
    } else {
      return 'auto'; // 自动检测
    }
  }

  /// 获取翻译历史
  List<TranslationResult> get history => List<TranslationResult>.from(_history);

  /// 清除翻译历史
  void clearHistory() {
    _history.clear();
  }

  /// 删除指定的翻译历史
  void removeHistory(TranslationResult result) {
    _history.remove(result);
  }
}

/// 支持的语言代码
class LanguageCodes {
  static const String auto = 'auto';
  static const String zh = 'zh'; // 中文
  static const String en = 'en'; // 英文
  static const String jp = 'jp'; // 日文
  static const String kor = 'kor'; // 韩文
  static const String fra = 'fra'; // 法文
  static const String spa = 'spa'; // 西班牙文
  static const String ru = 'ru'; // 俄文
  static const String de = 'de'; // 德文

  static Map<String, String> get languageNames => <String, String>{
    auto: '自动检测',
    zh: '中文',
    en: '英文',
    jp: '日文',
    kor: '韩文',
    fra: '法文',
    spa: '西班牙文',
    ru: '俄文',
    de: '德文',
  };

  static List<String> get allLanguages => <String>[
    zh,
    en,
    jp,
    kor,
    fra,
    spa,
    ru,
    de,
  ];
}
