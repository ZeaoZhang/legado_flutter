import 'package:legado_ios/models/book_type.dart';

class ReaderImageStyleResolver {
  static const String defaultStyle = 'DEFAULT';
  static const String full = 'FULL';
  static const String text = 'TEXT';
  static const String single = 'SINGLE';

  static const Set<String> _supportedStyles = <String>{
    defaultStyle,
    full,
    text,
    single,
  };

  static String? normalize(String? style) {
    final normalized = style?.trim().toUpperCase();
    if (normalized == null || !_supportedStyles.contains(normalized)) {
      return null;
    }
    return normalized;
  }

  static String resolve({
    required int? bookType,
    String? bookSetting,
    String? userSetting,
    String? sourceRule,
  }) {
    return normalize(bookSetting) ??
        normalize(userSetting) ??
        normalize(sourceRule) ??
        (BookType.isImage(bookType) || BookType.isFile(bookType)
            ? full
            : defaultStyle);
  }
}
