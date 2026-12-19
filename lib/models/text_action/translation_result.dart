/// 翻译结果模型
class TranslationResult {
  TranslationResult({
    required this.sourceText,
    required this.translatedText,
    required this.sourceLang,
    required this.targetLang,
    required this.engine,
    DateTime? timestamp,
  }) : timestamp = timestamp ?? DateTime.now();

  factory TranslationResult.fromJson(Map<String, dynamic> json) {
    return TranslationResult(
      sourceText: json['sourceText'] as String,
      translatedText: json['translatedText'] as String,
      sourceLang: json['sourceLang'] as String,
      targetLang: json['targetLang'] as String,
      engine: json['engine'] as String,
      timestamp: json['timestamp'] != null
          ? DateTime.parse(json['timestamp'] as String)
          : null,
    );
  }

  final String sourceText;
  final String translatedText;
  final String sourceLang;
  final String targetLang;
  final String engine;
  final DateTime timestamp;

  Map<String, dynamic> toJson() {
    return <String, dynamic>{
      'sourceText': sourceText,
      'translatedText': translatedText,
      'sourceLang': sourceLang,
      'targetLang': targetLang,
      'engine': engine,
      'timestamp': timestamp.toIso8601String(),
    };
  }

  @override
  String toString() {
    return 'TranslationResult{sourceLang: $sourceLang, targetLang: $targetLang, engine: $engine}';
  }
}

/// 翻译引擎配置
class TranslationEngine {
  TranslationEngine({
    required this.id,
    required this.name,
    required this.apiUrl,
    this.apiKey,
    this.appId,
    this.isEnabled = true,
    this.order = 0,
  });

  factory TranslationEngine.fromJson(Map<String, dynamic> json) {
    return TranslationEngine(
      id: json['id'] as String,
      name: json['name'] as String,
      apiUrl: json['apiUrl'] as String,
      apiKey: json['apiKey'] as String?,
      appId: json['appId'] as String?,
      isEnabled: json['isEnabled'] as bool? ?? true,
      order: json['order'] as int? ?? 0,
    );
  }

  final String id;
  final String name;
  final String apiUrl;
  final String? apiKey;
  final String? appId;
  final bool isEnabled;
  final int order;

  Map<String, dynamic> toJson() {
    return <String, dynamic>{
      'id': id,
      'name': name,
      'apiUrl': apiUrl,
      'apiKey': apiKey,
      'appId': appId,
      'isEnabled': isEnabled,
      'order': order,
    };
  }

  TranslationEngine copyWith({
    String? id,
    String? name,
    String? apiUrl,
    String? apiKey,
    String? appId,
    bool? isEnabled,
    int? order,
  }) {
    return TranslationEngine(
      id: id ?? this.id,
      name: name ?? this.name,
      apiUrl: apiUrl ?? this.apiUrl,
      apiKey: apiKey ?? this.apiKey,
      appId: appId ?? this.appId,
      isEnabled: isEnabled ?? this.isEnabled,
      order: order ?? this.order,
    );
  }

  @override
  bool operator ==(Object other) {
    if (identical(this, other)) {
      return true;
    }
    if (other.runtimeType != runtimeType) {
      return false;
    }
    return other is TranslationEngine && other.id == id;
  }

  @override
  int get hashCode => id.hashCode;

  @override
  String toString() {
    return 'TranslationEngine{id: $id, name: $name, isEnabled: $isEnabled}';
  }
}

/// 预设翻译引擎
class DefaultTranslationEngines {
  static List<TranslationEngine> get all => <TranslationEngine>[baidu, youdao];

  static TranslationEngine baidu = TranslationEngine(
    id: 'baidu',
    name: '百度翻译',
    apiUrl: 'https://fanyi-api.baidu.com/api/trans/vip/translate',
    order: 0,
  );

  static TranslationEngine youdao = TranslationEngine(
    id: 'youdao',
    name: '有道翻译',
    apiUrl: 'https://openapi.youdao.com/api',
    order: 1,
  );
}
