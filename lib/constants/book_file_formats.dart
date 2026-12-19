class BookFileFormats {
  BookFileFormats._();

  static const List<String> extensions = <String>['txt', 'epub', 'pdf'];
  static const List<String> dottedExtensions = <String>[
    '.txt',
    '.epub',
    '.pdf',
  ];
  static const String displayNames = 'TXT、EPUB、PDF';
  static const String acceptAttribute = '.txt,.epub,.pdf';

  static String extensionOf(String filePath) {
    final name = filePath.toLowerCase().split('/').last.split('\\').last;
    final dotIndex = name.lastIndexOf('.');
    return dotIndex >= 0 ? name.substring(dotIndex) : '';
  }

  static bool isSupported(String filePath) {
    return dottedExtensions.contains(extensionOf(filePath));
  }

  static bool hasSupportedExtension(String fileName) {
    return isSupported(fileName);
  }
}
