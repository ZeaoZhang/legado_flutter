import 'package:legado_ios/utils/logger.dart';
import 'dart:io';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:path_provider/path_provider.dart';
import 'package:path/path.dart' as p;

class FontLoaderService {
  final List<String> _customFontFamilies = [];

  List<String> get customFontFamilies => _customFontFamilies;

  Future<void> loadCustomFonts() async {
    if (kIsWeb) {
      AppLogger.instance.debug('Custom font loading is skipped on web');
      return;
    }

    final fontsDir = await _getFontsDirectory();
    final fontFiles = await fontsDir
        .list()
        .where((item) => item is File)
        .cast<File>()
        .toList();

    for (final fontFile in fontFiles) {
      final fontFamily = p.basenameWithoutExtension(fontFile.path);
      if (!_customFontFamilies.contains(fontFamily)) {
        try {
          final fontLoader = FontLoader(fontFamily);
          // Convert Uint8List to ByteData
          final bytes = await fontFile.readAsBytes();
          final byteData = ByteData.sublistView(Uint8List.fromList(bytes));
          fontLoader.addFont(Future.value(byteData));
          await fontLoader.load();
          _customFontFamilies.add(fontFamily);
          AppLogger.instance.debug('Loaded custom font: $fontFamily');
        } catch (e) {
          AppLogger.instance.debug('Failed to load font $fontFamily: $e');
        }
      }
    }
  }

  Future<Directory> _getFontsDirectory() async {
    final appDir = await getApplicationDocumentsDirectory();
    final fontsDir = Directory(p.join(appDir.path, 'fonts'));
    if (!await fontsDir.exists()) {
      await fontsDir.create(recursive: true);
    }
    return fontsDir;
  }
}
