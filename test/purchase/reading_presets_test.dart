import 'package:flutter_test/flutter_test.dart';
import 'package:legado_ios/models/read_config.dart';
import 'package:legado_ios/repositories/config_repository.dart';
import 'package:legado_ios/services/purchase/reading_presets.dart';

class MemoryConfig extends ConfigRepository {
  final values = <String, String>{};

  @override
  Future<String?> getValue(String key) async => values[key];

  @override
  Future<void> setValue(String key, String value) async {
    values[key] = value;
  }
}

void main() {
  test(
    'named snapshots survive reopening and only restore typography',
    () async {
      final repository = MemoryConfig();
      final presets = ReadingPresets(repository);
      final original = ReadConfig.fromJson({
        'text_size': 24,
        'text_font': null,
      });
      await presets.save(' 大字 ', original);
      await presets.save('紧凑', original.copyWith(textSize: 16));
      final reopened = ReadingPresets(repository);
      final saved = await reopened.load();
      expect(saved.map((p) => p.name), ['大字', '紧凑']);
      final current = ReadConfig.fromJson({
        'text_size': 19,
        'text_font': 'custom',
        'theme': 'dark',
        'volume_key_page': false,
      });
      final updated = saved.first.applyTo(current);
      expect(updated.textSize, 24);
      expect(updated.textFont, isNull);
      expect(updated.theme, 'dark');
      expect(updated.volumeKeyPage, isFalse);
      await expectLater(reopened.save('大字', current), throwsStateError);
      await reopened.delete('大字');
      expect((await presets.load()).map((p) => p.name), ['紧凑']);
    },
  );

  test(
    'overlapping saves from both entry points preserve both presets',
    () async {
      final repository = MemoryConfig();
      final standalone = ReadingPresets(repository);
      final reader = ReadingPresets(repository);
      final config = ReadConfig.defaultConfig;
      await Future.wait([
        standalone.save('夜读', config),
        reader.save('通勤', config),
      ]);
      expect((await reader.load()).map((preset) => preset.name), ['夜读', '通勤']);
    },
  );

  test('an unknown storage version is not silently overwritten', () async {
    final repository = MemoryConfig();
    final presets = ReadingPresets(repository);
    await presets.save('原预设', ReadConfig.defaultConfig);
    repository.values.updateAll((_, _) => '{"version":2,"presets":[]}');
    await expectLater(
      presets.save('新预设', ReadConfig.defaultConfig),
      throwsFormatException,
    );
    expect(repository.values.values.single, '{"version":2,"presets":[]}');
  });
}
