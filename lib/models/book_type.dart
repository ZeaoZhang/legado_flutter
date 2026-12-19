/// 书籍类型常量定义
class BookType {
  // 新版（Flutter）书籍类型
  static const int text = 0; // 文本类型
  static const int audio = 1; // 音频类型
  static const int image = 2; // 图片类型
  static const int file = 3; // 文件类型

  // 旧版（Android legado）位标记类型，兼容导入/同步历史数据
  static const int legacyText = 8;
  static const int legacyAudio = 32;
  static const int legacyImage = 64;
  static const int legacyFile = 128;

  // 书源标签
  static const String localTag = 'local'; // 本地书籍标签
  static const String onlineTag = 'online'; // 在线书籍标签

  /// 是否为音频书
  static bool isAudio(int? type) {
    if (type == null) return false;
    return type == audio || (type & legacyAudio) != 0;
  }

  /// 是否为图片/漫画书
  static bool isImage(int? type) {
    if (type == null) return false;
    return type == image || (type & legacyImage) != 0;
  }

  /// 是否为文件型书籍
  static bool isFile(int? type) {
    if (type == null) return false;
    return type == file || (type & legacyFile) != 0;
  }

  /// Whether a file-type book represents a remote WebFile source.
  static bool isWebFile(int? type, String? origin) =>
      isFile(type) && origin != localTag;

  /// 是否为文本书
  static bool isText(int? type) {
    if (type == null) return true;
    if (type == text) return true;
    if (isAudio(type) || isImage(type) || isFile(type)) {
      return false;
    }
    return (type & legacyText) != 0;
  }
}
