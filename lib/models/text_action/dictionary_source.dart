/// 字典源配置模型
class DictionarySource {
  DictionarySource({
    required this.id,
    required this.name,
    required this.apiUrl,
    this.apiKey,
    this.isEnabled = true,
    this.order = 0,
    this.sourceType = DictionarySourceType.online,
  });

  factory DictionarySource.fromJson(Map<String, dynamic> json) {
    return DictionarySource(
      id: json['id'] as String,
      name: json['name'] as String,
      apiUrl: json['apiUrl'] as String,
      apiKey: json['apiKey'] as String?,
      isEnabled: json['isEnabled'] as bool? ?? true,
      order: json['order'] as int? ?? 0,
      sourceType: DictionarySourceType.values.firstWhere(
        (DictionarySourceType e) =>
            e.toString() == 'DictionarySourceType.${json['sourceType']}',
        orElse: () => DictionarySourceType.online,
      ),
    );
  }

  final String id;
  final String name;
  final String apiUrl;
  final String? apiKey;
  final bool isEnabled;
  final int order;
  final DictionarySourceType sourceType;

  Map<String, dynamic> toJson() {
    return <String, dynamic>{
      'id': id,
      'name': name,
      'apiUrl': apiUrl,
      'apiKey': apiKey,
      'isEnabled': isEnabled,
      'order': order,
      'sourceType': sourceType.toString().split('.').last,
    };
  }

  DictionarySource copyWith({
    String? id,
    String? name,
    String? apiUrl,
    String? apiKey,
    bool? isEnabled,
    int? order,
    DictionarySourceType? sourceType,
  }) {
    return DictionarySource(
      id: id ?? this.id,
      name: name ?? this.name,
      apiUrl: apiUrl ?? this.apiUrl,
      apiKey: apiKey ?? this.apiKey,
      isEnabled: isEnabled ?? this.isEnabled,
      order: order ?? this.order,
      sourceType: sourceType ?? this.sourceType,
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
    return other is DictionarySource && other.id == id;
  }

  @override
  int get hashCode => id.hashCode;

  @override
  String toString() {
    return 'DictionarySource{id: $id, name: $name, isEnabled: $isEnabled}';
  }
}

/// 字典源类型
enum DictionarySourceType {
  online, // 在线字典
  local, // 本地字典
  custom, // 自定义
}

/// 字典查询结果
class DictionaryResult {
  DictionaryResult({
    required this.word,
    this.phonetic,
    this.definitions = const <Definition>[],
    this.examples = const <String>[],
    required this.source,
    this.translation,
  });

  factory DictionaryResult.fromJson(Map<String, dynamic> json) {
    return DictionaryResult(
      word: json['word'] as String,
      phonetic: json['phonetic'] as String?,
      definitions:
          (json['definitions'] as List<dynamic>?)
              ?.map(
                (dynamic e) => Definition.fromJson(e as Map<String, dynamic>),
              )
              .toList() ??
          const <Definition>[],
      examples:
          (json['examples'] as List<dynamic>?)
              ?.map((dynamic e) => e as String)
              .toList() ??
          const <String>[],
      source: json['source'] as String,
      translation: json['translation'] as String?,
    );
  }

  final String word;
  final String? phonetic;
  final List<Definition> definitions;
  final List<String> examples;
  final String source;
  final String? translation;

  Map<String, dynamic> toJson() {
    return <String, dynamic>{
      'word': word,
      'phonetic': phonetic,
      'definitions': definitions.map((Definition e) => e.toJson()).toList(),
      'examples': examples,
      'source': source,
      'translation': translation,
    };
  }

  @override
  String toString() {
    return 'DictionaryResult{word: $word, phonetic: $phonetic, source: $source}';
  }
}

/// 词义定义
class Definition {
  Definition({
    required this.partOfSpeech,
    required this.meaning,
    this.examples = const <String>[],
  });

  factory Definition.fromJson(Map<String, dynamic> json) {
    return Definition(
      partOfSpeech: json['partOfSpeech'] as String,
      meaning: json['meaning'] as String,
      examples:
          (json['examples'] as List<dynamic>?)
              ?.map((dynamic e) => e as String)
              .toList() ??
          const <String>[],
    );
  }

  final String partOfSpeech; // 词性（名词、动词等）
  final String meaning; // 释义
  final List<String> examples; // 例句

  Map<String, dynamic> toJson() {
    return <String, dynamic>{
      'partOfSpeech': partOfSpeech,
      'meaning': meaning,
      'examples': examples,
    };
  }

  @override
  String toString() {
    return 'Definition{partOfSpeech: $partOfSpeech, meaning: $meaning}';
  }
}
