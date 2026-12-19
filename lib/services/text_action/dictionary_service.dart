import 'package:legado_ios/utils/logger.dart';
import 'package:dio/dio.dart';
import 'package:legado_ios/models/text_action/dictionary_source.dart';

/// 字典服务
/// 提供字典查询功能，支持多个字典源
class DictionaryService {
  /// 单例模式
  factory DictionaryService() => _instance;
  DictionaryService._() {
    _dio = Dio(
      BaseOptions(
        connectTimeout: const Duration(seconds: 10),
        receiveTimeout: const Duration(seconds: 10),
        headers: <String, dynamic>{
          'Content-Type': 'application/json',
          'User-Agent': 'Legado/1.0',
        },
      ),
    );
  }
  static final DictionaryService _instance = DictionaryService._();

  late Dio _dio;

  // 查询缓存（避免重复查询）
  final Map<String, DictionaryResult> _cache = <String, DictionaryResult>{};

  /// 查询单词
  /// [word] 要查询的单词
  /// [source] 字典源配置
  /// [useCache] 是否使用缓存
  Future<DictionaryResult> queryWord(
    String word, {
    required DictionarySource source,
    bool useCache = true,
  }) async {
    final String cacheKey = '${source.id}_$word';

    // 检查缓存
    if (useCache && _cache.containsKey(cacheKey)) {
      return _cache[cacheKey]!;
    }

    try {
      DictionaryResult result;

      switch (source.sourceType) {
        case DictionarySourceType.online:
          result = await _queryOnline(word, source);
        case DictionarySourceType.local:
          result = await _queryLocal(word, source);
        case DictionarySourceType.custom:
          result = await _queryCustom(word, source);
      }

      // 缓存结果
      _cache[cacheKey] = result;

      return result;
    } catch (e) {
      AppLogger.instance.debug('字典查询失败: $e');
      rethrow;
    }
  }

  /// 在线字典查询
  Future<DictionaryResult> _queryOnline(
    String word,
    DictionarySource source,
  ) async {
    try {
      // 根据不同的字典源ID使用不同的API
      switch (source.id) {
        case 'youdao':
          return await _queryYoudao(word, source);
        case 'jinshan':
          return await _queryJinshan(word, source);
        default:
          return await _queryGeneric(word, source);
      }
    } catch (e) {
      AppLogger.instance.debug('在线字典查询失败: $e');
      rethrow;
    }
  }

  /// 有道字典API查询
  Future<DictionaryResult> _queryYoudao(
    String word,
    DictionarySource source,
  ) async {
    try {
      // 这里需要配置有道字典API
      // 示例实现，需要根据实际API文档调整
      final Map<String, dynamic> params = <String, dynamic>{
        'q': word,
        'key': source.apiKey ?? '',
      };

      final Response<dynamic> response = await _dio.get(
        source.apiUrl,
        queryParameters: params,
      );

      if (response.statusCode == 200) {
        final Map<String, dynamic> data = response.data as Map<String, dynamic>;
        return _parseYoudaoResponse(data, word, source.name);
      } else {
        throw Exception('查询失败: ${response.statusCode}');
      }
    } catch (e) {
      AppLogger.instance.debug('有道字典查询失败: $e');
      rethrow;
    }
  }

  /// 金山词霸API查询
  Future<DictionaryResult> _queryJinshan(
    String word,
    DictionarySource source,
  ) async {
    try {
      // 允许用户自定义API地址
      final String apiUrl = source.apiUrl.isNotEmpty
          ? source.apiUrl
          : 'https://dict-co.iciba.com/api/dictionary.php';

      final Map<String, dynamic> params = <String, dynamic>{
        'w': word,
        'type': 'json',
        'key': source.apiKey ?? '',
      };

      final Response<dynamic> response = await _dio.get(
        apiUrl,
        queryParameters: params,
      );

      if (response.statusCode == 200) {
        final Map<String, dynamic> data = response.data is String
            ? <String, dynamic>{}
            : response.data as Map<String, dynamic>;
        return _parseJinshanResponse(data, word, source.name);
      } else {
        throw Exception('金山词霸查询失败: ${response.statusCode}');
      }
    } catch (e) {
      AppLogger.instance.debug('金山词霸查询失败: $e');
      rethrow;
    }
  }

  /// 解析金山词霸API响应
  DictionaryResult _parseJinshanResponse(
    Map<String, dynamic> data,
    String word,
    String sourceName,
  ) {
    final List<Definition> definitions = <Definition>[];
    final List<String> examples = <String>[];

    if (data.containsKey('symbols')) {
      final List<dynamic> symbols = data['symbols'] as List<dynamic>;
      for (final dynamic symbol in symbols) {
        final Map<String, dynamic> symbolData = symbol as Map<String, dynamic>;
        if (symbolData.containsKey('parts')) {
          final List<dynamic> parts = symbolData['parts'] as List<dynamic>;
          for (final dynamic part in parts) {
            final Map<String, dynamic> partData = part as Map<String, dynamic>;
            final String partOfSpeech = partData['part'] as String? ?? '';
            if (partData.containsKey('means')) {
              final List<dynamic> means = partData['means'] as List<dynamic>;
              for (final dynamic mean in means) {
                definitions.add(
                  Definition(
                    partOfSpeech: partOfSpeech,
                    meaning: mean is String ? mean : mean.toString(),
                  ),
                );
              }
            }
          }
        }
      }
    }

    String? phonetic;
    if (data.containsKey('symbols') &&
        (data['symbols'] as List<dynamic>).isNotEmpty) {
      final Map<String, dynamic> firstSymbol =
          (data['symbols'] as List<dynamic>).first as Map<String, dynamic>;
      phonetic =
          firstSymbol['ph_en'] as String? ?? firstSymbol['ph_am'] as String?;
    }

    return DictionaryResult(
      word: word,
      phonetic: phonetic,
      definitions: definitions,
      examples: examples,
      source: sourceName,
    );
  }

  /// 通用字典API查询
  Future<DictionaryResult> _queryGeneric(
    String word,
    DictionarySource source,
  ) async {
    try {
      String apiUrl = source.apiUrl;
      if (apiUrl.isEmpty) {
        throw Exception('通用字典未配置API URL');
      }

      apiUrl = apiUrl.replaceAll('{word}', Uri.encodeComponent(word));
      apiUrl = apiUrl.replaceAll('{key}', source.apiKey ?? '');

      final Response<dynamic> response = await _dio.get(apiUrl);

      if (response.statusCode == 200) {
        if (response.data is Map<String, dynamic>) {
          return _parseGenericResponse(
            response.data as Map<String, dynamic>,
            word,
            source,
          );
        } else {
          return DictionaryResult(
            word: word,
            definitions: <Definition>[
              Definition(partOfSpeech: '', meaning: response.data.toString()),
            ],
            examples: const <String>[],
            source: source.name,
          );
        }
      } else {
        throw Exception('通用字典查询失败: ${response.statusCode}');
      }
    } catch (e) {
      AppLogger.instance.debug('通用字典查询失败: $e');
      rethrow;
    }
  }

  /// 解析通用字典API响应
  DictionaryResult _parseGenericResponse(
    Map<String, dynamic> data,
    String word,
    DictionarySource source,
  ) {
    final List<Definition> definitions = <Definition>[];
    final List<String> examples = <String>[];

    const List<String> meaningFields = <String>[
      'definition',
      'meaning',
      'translation',
      'result',
      'trans',
    ];
    for (final String field in meaningFields) {
      if (data.containsKey(field)) {
        final dynamic value = data[field];
        if (value is String) {
          definitions.add(Definition(partOfSpeech: '', meaning: value));
        } else if (value is List) {
          for (final dynamic item in value) {
            definitions.add(
              Definition(partOfSpeech: '', meaning: item.toString()),
            );
          }
        }
        break;
      }
    }

    if (definitions.isEmpty) {
      definitions.add(Definition(partOfSpeech: '', meaning: data.toString()));
    }

    return DictionaryResult(
      word: word,
      definitions: definitions,
      examples: examples,
      source: source.name,
    );
  }

  /// 本地字典查询
  Future<DictionaryResult> _queryLocal(
    String word,
    DictionarySource source,
  ) async {
    try {
      AppLogger.instance.debug('本地字典查询: $word (源: ${source.name})');

      return DictionaryResult(
        word: word,
        definitions: <Definition>[
          Definition(partOfSpeech: '', meaning: '本地字典功能需要导入词典数据。请在设置中导入词典文件。'),
        ],
        examples: const <String>[],
        source: source.name,
      );
    } catch (e) {
      AppLogger.instance.debug('本地字典查询失败: $e');
      rethrow;
    }
  }

  /// 自定义字典查询
  Future<DictionaryResult> _queryCustom(
    String word,
    DictionarySource source,
  ) async {
    try {
      if (source.apiUrl.isEmpty) {
        throw Exception('自定义字典未配置API URL');
      }

      final String apiUrl = source.apiUrl
          .replaceAll('{word}', Uri.encodeComponent(word))
          .replaceAll('{key}', source.apiKey ?? '');

      final Response<dynamic> response = await _dio.get(apiUrl);

      if (response.statusCode == 200) {
        if (response.data is Map<String, dynamic>) {
          return _parseGenericResponse(
            response.data as Map<String, dynamic>,
            word,
            source,
          );
        } else {
          return DictionaryResult(
            word: word,
            definitions: <Definition>[
              Definition(partOfSpeech: '', meaning: response.data.toString()),
            ],
            examples: const <String>[],
            source: source.name,
          );
        }
      } else {
        throw Exception('自定义字典查询失败: ${response.statusCode}');
      }
    } catch (e) {
      AppLogger.instance.debug('自定义字典查询失败: $e');
      rethrow;
    }
  }

  /// 解析有道字典API响应
  DictionaryResult _parseYoudaoResponse(
    Map<String, dynamic> data,
    String word,
    String sourceName,
  ) {
    try {
      // 这里需要根据实际的有道API响应格式解析
      // 示例实现
      final List<Definition> definitions = <Definition>[];
      final List<String> examples = <String>[];

      // 解析基本释义
      if (data.containsKey('basic')) {
        final Map<String, dynamic> basic =
            data['basic'] as Map<String, dynamic>;
        if (basic.containsKey('explains')) {
          final List<dynamic> explains = basic['explains'] as List<dynamic>;
          for (final dynamic explain in explains) {
            definitions.add(
              Definition(partOfSpeech: '', meaning: explain as String),
            );
          }
        }
      }

      // 解析详细释义
      if (data.containsKey('web')) {
        final List<dynamic> web = data['web'] as List<dynamic>;
        for (final dynamic item in web) {
          final Map<String, dynamic> webItem = item as Map<String, dynamic>;
          if (webItem.containsKey('value')) {
            final List<dynamic> values = webItem['value'] as List<dynamic>;
            examples.add(values.join('; '));
          }
        }
      }

      String? phonetic;
      if (data.containsKey('basic') &&
          (data['basic'] as Map<String, dynamic>).containsKey('phonetic')) {
        phonetic =
            (data['basic'] as Map<String, dynamic>)['phonetic'] as String?;
      }

      return DictionaryResult(
        word: word,
        phonetic: phonetic,
        definitions: definitions,
        examples: examples,
        source: sourceName,
      );
    } catch (e) {
      AppLogger.instance.debug('解析有道字典响应失败: $e');
      rethrow;
    }
  }

  /// 清除缓存
  void clearCache() {
    _cache.clear();
  }

  /// 清除特定单词的缓存
  void clearWordCache(String word) {
    _cache.removeWhere(
      (String key, DictionaryResult value) => key.endsWith('_$word'),
    );
  }
}

/// 预设字典源
class DefaultDictionarySources {
  static List<DictionarySource> get all => <DictionarySource>[youdao, jinshan];

  static DictionarySource youdao = DictionarySource(
    id: 'youdao',
    name: '有道词典',
    apiUrl: 'https://openapi.youdao.com/api',
    sourceType: DictionarySourceType.online,
    order: 0,
  );

  static DictionarySource jinshan = DictionarySource(
    id: 'jinshan',
    name: '金山词霸',
    apiUrl: 'https://dict-co.iciba.com/api/dictionary.php',
    sourceType: DictionarySourceType.online,
    order: 1,
  );
}
