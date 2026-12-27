import 'dart:convert';

import 'package:legado_ios/models/read_config.dart';
import 'package:legado_ios/repositories/config_repository.dart';
import 'package:synchronized/synchronized.dart';

class ReadingPreset {
  ReadingPreset._(this.name, Map<String, dynamic> typography)
    : typography = Map.unmodifiable(typography);

  final String name;
  final Map<String, dynamic> typography;

  ReadConfig applyTo(ReadConfig current) =>
      ReadConfig.fromJson(current.toJson()..addAll(typography));

  Map<String, dynamic> toJson() => {'name': name, 'typography': typography};
}

class ReadingPresetNameConflict extends StateError {
  ReadingPresetNameConflict() : super('A preset with this name already exists');
}

/// Local named snapshots of typography, independent of the active config.
class ReadingPresets {
  ReadingPresets(this._repository);

  static const storageKey = 'reading_typography_presets';
  static final _writeLock = Lock();
  static const maxNameLength = 40;
  static const _fields = {
    'text_size',
    'line_spacing',
    'paragraph_spacing',
    'text_font',
    'text_bold',
    'letter_spacing',
    'text_align',
    'padding_left',
    'padding_top',
    'padding_right',
    'padding_bottom',
  };

  final ConfigRepository _repository;

  static ReadingPreset snapshot(ReadConfig config, {String name = ''}) {
    final json = config.toJson();
    return ReadingPreset._(name, {
      for (final field in _fields) field: json[field],
    });
  }

  Future<List<ReadingPreset>> load() async {
    final raw = await _repository.getValue(storageKey);
    return raw == null ? [] : decode(raw);
  }

  static List<ReadingPreset> decode(String raw) {
    final json = jsonDecode(raw);
    if (json is! Map || json['version'] != 1 || json['presets'] is! List) {
      throw const FormatException('Unsupported reading presets format');
    }
    return [for (final item in json['presets'] as List) _decode(item)];
  }

  static ReadingPreset _decode(Object? item) {
    if (item is! Map || item['name'] is! String || item['typography'] is! Map) {
      throw const FormatException('Invalid reading preset');
    }
    final name = item['name'] as String;
    final typography = item['typography'] as Map;
    if (name.isEmpty || !_fields.every(typography.containsKey)) {
      throw const FormatException('Incomplete reading preset');
    }
    final fields = {for (final field in _fields) field: typography[field]};
    // Decode up front so malformed data cannot accidentally be overwritten.
    ReadConfig.fromJson(fields);
    return ReadingPreset._(name, fields);
  }

  Future<List<ReadingPreset>> save(String name, ReadConfig config) async {
    name = name.trim();
    if (name.isEmpty || name.length > maxNameLength) {
      throw ArgumentError.value(name, 'name', 'Invalid preset name');
    }
    return _writeLock.synchronized(() async {
      final presets = await load();
      if (presets.any((preset) => preset.name == name)) {
        throw ReadingPresetNameConflict();
      }
      presets.add(snapshot(config, name: name));
      await _write(presets);
      return presets;
    });
  }

  Future<List<ReadingPreset>> delete(String name) =>
      _writeLock.synchronized(() async {
        final presets = await load();
        presets.removeWhere((preset) => preset.name == name);
        await _write(presets);
        return presets;
      });

  Future<void> _write(List<ReadingPreset> presets) => _repository.setValue(
    storageKey,
    jsonEncode({'version': 1, 'presets': presets}),
  );
}
