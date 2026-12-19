import 'package:legado_ios/models/read_config.dart';

/// Theme information
class ThemeInfo {
  final String name;
  final String id;
  final ReadConfig config;

  const ThemeInfo({required this.name, required this.id, required this.config});

  @override
  String toString() {
    return 'ThemeInfo(name: $name, id: $id)';
  }
}
