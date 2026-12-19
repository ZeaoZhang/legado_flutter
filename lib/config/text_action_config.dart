import 'dart:convert';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:legado_ios/models/text_action/search_engine.dart';
import 'package:legado_ios/models/text_action/dictionary_source.dart';
import 'package:legado_ios/models/text_action/translation_result.dart';
import 'package:legado_ios/services/text_action/dictionary_service.dart';

/// 文本操作配置管理
class TextActionConfig {
  TextActionConfig({
    List<String>? enabledActions,
    String? defaultSearchEngine,
    String? defaultDictionary,
    String? defaultTranslationEngine,
    List<SearchEngine>? searchEngines,
    List<DictionarySource>? dictionarySources,
    List<TranslationEngine>? translationEngines,
  }) : enabledActions = enabledActions ?? _defaultEnabledActions,
       defaultSearchEngine = defaultSearchEngine ?? 'baidu',
       defaultDictionary = defaultDictionary ?? 'youdao',
       defaultTranslationEngine = defaultTranslationEngine ?? 'baidu',
       searchEngines = searchEngines ?? DefaultSearchEngines.all,
       dictionarySources = dictionarySources ?? DefaultDictionarySources.all,
       translationEngines = translationEngines ?? DefaultTranslationEngines.all;

  static const List<String> _defaultEnabledActions = <String>[
    'copy',
    'search',
    'share',
    'dictionary',
    'translate',
    'bookmark',
  ];

  static const String _keyEnabledActions = 'text_action_enabled_actions';
  static const String _keyDefaultSearchEngine =
      'text_action_default_search_engine';
  static const String _keyDefaultDictionary = 'text_action_default_dictionary';
  static const String _keyDefaultTranslationEngine =
      'text_action_default_translation_engine';
  static const String _keySearchEngines = 'text_action_search_engines';
  static const String _keyDictionarySources = 'text_action_dictionary_sources';
  static const String _keyTranslationEngines =
      'text_action_translation_engines';

  List<String> enabledActions;
  String defaultSearchEngine;
  String defaultDictionary;
  String defaultTranslationEngine;
  List<SearchEngine> searchEngines;
  List<DictionarySource> dictionarySources;
  List<TranslationEngine> translationEngines;

  /// 保存配置到SharedPreferences
  Future<void> save() async {
    try {
      final SharedPreferences prefs = await SharedPreferences.getInstance();

      await prefs.setStringList(_keyEnabledActions, enabledActions);
      await prefs.setString(_keyDefaultSearchEngine, defaultSearchEngine);
      await prefs.setString(_keyDefaultDictionary, defaultDictionary);
      await prefs.setString(
        _keyDefaultTranslationEngine,
        defaultTranslationEngine,
      );

      // 保存搜索引擎列表
      final List<String> searchEnginesJson = searchEngines
          .map((SearchEngine e) => jsonEncode(e.toJson()))
          .toList();
      await prefs.setStringList(_keySearchEngines, searchEnginesJson);

      // 保存字典源列表
      final List<String> dictionarySourcesJson = dictionarySources
          .map((DictionarySource e) => jsonEncode(e.toJson()))
          .toList();
      await prefs.setStringList(_keyDictionarySources, dictionarySourcesJson);

      // 保存翻译引擎列表
      final List<String> translationEnginesJson = translationEngines
          .map((TranslationEngine e) => jsonEncode(e.toJson()))
          .toList();
      await prefs.setStringList(_keyTranslationEngines, translationEnginesJson);
    } catch (e) {
      throw Exception('保存文本操作配置失败: $e');
    }
  }

  /// 从SharedPreferences加载配置
  static Future<TextActionConfig> load() async {
    try {
      final SharedPreferences prefs = await SharedPreferences.getInstance();

      final List<String>? enabledActions = prefs.getStringList(
        _keyEnabledActions,
      );
      final String? defaultSearchEngine = prefs.getString(
        _keyDefaultSearchEngine,
      );
      final String? defaultDictionary = prefs.getString(_keyDefaultDictionary);
      final String? defaultTranslationEngine = prefs.getString(
        _keyDefaultTranslationEngine,
      );

      // 加载搜索引擎列表
      List<SearchEngine> searchEngines = DefaultSearchEngines.all;
      final List<String>? searchEnginesJson = prefs.getStringList(
        _keySearchEngines,
      );
      if (searchEnginesJson != null) {
        searchEngines = searchEnginesJson
            .map(
              (String json) => SearchEngine.fromJson(
                jsonDecode(json) as Map<String, dynamic>,
              ),
            )
            .toList();
      }

      // 加载字典源列表
      List<DictionarySource> dictionarySources = DefaultDictionarySources.all;
      final List<String>? dictionarySourcesJson = prefs.getStringList(
        _keyDictionarySources,
      );
      if (dictionarySourcesJson != null) {
        dictionarySources = dictionarySourcesJson
            .map(
              (String json) => DictionarySource.fromJson(
                jsonDecode(json) as Map<String, dynamic>,
              ),
            )
            .toList();
      }

      // 加载翻译引擎列表
      List<TranslationEngine> translationEngines =
          DefaultTranslationEngines.all;
      final List<String>? translationEnginesJson = prefs.getStringList(
        _keyTranslationEngines,
      );
      if (translationEnginesJson != null) {
        translationEngines = translationEnginesJson
            .map(
              (String json) => TranslationEngine.fromJson(
                jsonDecode(json) as Map<String, dynamic>,
              ),
            )
            .toList();
      }

      return TextActionConfig(
        enabledActions: enabledActions,
        defaultSearchEngine: defaultSearchEngine,
        defaultDictionary: defaultDictionary,
        defaultTranslationEngine: defaultTranslationEngine,
        searchEngines: searchEngines,
        dictionarySources: dictionarySources,
        translationEngines: translationEngines,
      );
    } catch (e) {
      // 如果加载失败，返回默认配置
      return TextActionConfig();
    }
  }

  /// 检查操作是否启用
  bool isActionEnabled(String action) {
    return enabledActions.contains(action);
  }

  /// 启用操作
  void enableAction(String action) {
    if (!enabledActions.contains(action)) {
      enabledActions.add(action);
    }
  }

  /// 禁用操作
  void disableAction(String action) {
    enabledActions.remove(action);
  }

  /// 获取默认搜索引擎
  SearchEngine? getDefaultSearchEngine() {
    return searchEngines.firstWhere(
      (SearchEngine e) => e.id == defaultSearchEngine,
      orElse: () => searchEngines.first,
    );
  }

  /// 获取默认字典源
  DictionarySource? getDefaultDictionarySource() {
    return dictionarySources.firstWhere(
      (DictionarySource e) => e.id == defaultDictionary,
      orElse: () => dictionarySources.first,
    );
  }

  /// 获取默认翻译引擎
  TranslationEngine? getDefaultTranslationEngine() {
    return translationEngines.firstWhere(
      (TranslationEngine e) => e.id == defaultTranslationEngine,
      orElse: () => translationEngines.first,
    );
  }

  /// 添加自定义搜索引擎
  void addSearchEngine(SearchEngine engine) {
    searchEngines.add(engine);
  }

  /// 删除搜索引擎
  void removeSearchEngine(String id) {
    searchEngines.removeWhere((SearchEngine e) => e.id == id);
  }

  /// 添加自定义字典源
  void addDictionarySource(DictionarySource source) {
    dictionarySources.add(source);
  }

  /// 删除字典源
  void removeDictionarySource(String id) {
    dictionarySources.removeWhere((DictionarySource e) => e.id == id);
  }

  /// 添加自定义翻译引擎
  void addTranslationEngine(TranslationEngine engine) {
    translationEngines.add(engine);
  }

  /// 删除翻译引擎
  void removeTranslationEngine(String id) {
    translationEngines.removeWhere((TranslationEngine e) => e.id == id);
  }

  TextActionConfig copyWith({
    List<String>? enabledActions,
    String? defaultSearchEngine,
    String? defaultDictionary,
    String? defaultTranslationEngine,
    List<SearchEngine>? searchEngines,
    List<DictionarySource>? dictionarySources,
    List<TranslationEngine>? translationEngines,
  }) {
    return TextActionConfig(
      enabledActions: enabledActions ?? this.enabledActions,
      defaultSearchEngine: defaultSearchEngine ?? this.defaultSearchEngine,
      defaultDictionary: defaultDictionary ?? this.defaultDictionary,
      defaultTranslationEngine:
          defaultTranslationEngine ?? this.defaultTranslationEngine,
      searchEngines: searchEngines ?? this.searchEngines,
      dictionarySources: dictionarySources ?? this.dictionarySources,
      translationEngines: translationEngines ?? this.translationEngines,
    );
  }
}
