// Siri Shortcuts service
// 使用 siri_shortcuts 包实现 Siri 快捷指令集成
// 参考: https://pub.dev/packages/siri_shortcuts

import 'package:flutter/foundation.dart';
import 'package:siri_shortcuts/siri_shortcuts.dart';
import 'package:legado_ios/utils/logger.dart';

enum SiriShortcutAction {
  continueReading('继续阅读', '继续阅读'),
  readAloud('朗读书籍', '朗读书籍'),
  openBookshelf('打开书架', '打开我的书架'),
  searchBook('搜索书籍', '搜索书籍');

  const SiriShortcutAction(this.title, this.invocationPhrase);

  final String title;
  final String invocationPhrase;
}

/// Siri Shortcuts 服务
/// 用于将应用的常用操作注册为 Siri 快捷指令
class SiriShortcutService {
  late final SiriShortcuts _siriShortcuts = SiriShortcuts();
  final ValueNotifier<bool> _isEditing = ValueNotifier(false);

  ValueListenable<bool> get isEditing => _isEditing;

  /// 单例实例
  static final SiriShortcutService _instance = SiriShortcutService._internal();
  static SiriShortcutService get instance => _instance;

  SiriShortcutService._internal();

  /// 默认构造函数（保持兼容性）
  factory SiriShortcutService() => _instance;

  static bool get isSupported =>
      !kIsWeb && defaultTargetPlatform == TargetPlatform.iOS;

  Future<CreateShortcutResult> editShortcut(SiriShortcutAction action) {
    return _edit(
      ShortcutOptions(
        activityType: 'com.legado.${action.name}',
        title: action.title,
        suggestedInvocationPhrase: action.invocationPhrase,
        userInfo: {'action': action.name},
      ),
    );
  }

  // Keep the guard in the singleton across settings route lifetimes.
  Future<CreateShortcutResult> _edit(ShortcutOptions options) async {
    if (!isSupported) {
      throw UnsupportedError('Siri shortcuts require iOS');
    }
    if (_isEditing.value) {
      throw StateError('A Siri shortcut editor is already open');
    }
    _isEditing.value = true;
    try {
      return await _siriShortcuts.createShortcut(options);
    } finally {
      _isEditing.value = false;
    }
  }

  /// 为特定书籍创建快捷指令
  Future<void> donateBookShortcut({
    required String bookId,
    required String bookName,
  }) async {
    if (!isSupported || _isEditing.value) {
      return;
    }

    try {
      final result = await _edit(
        ShortcutOptions(
          activityType: 'com.legado.openBook.$bookId',
          title: '阅读《$bookName》',
          suggestedInvocationPhrase: '阅读$bookName',
          userInfo: {
            'action': 'openBook',
            'bookId': bookId,
            'bookName': bookName,
          },
        ),
      );
      final error = result.errorMessage;
      if (error != null) {
        AppLogger.instance.debug(
          '[SiriShortcutService] Error donating book shortcut: $error',
        );
        return;
      }
      if (result.status != CreateShortcutStatus.added &&
          result.status != CreateShortcutStatus.updated) {
        return;
      }

      AppLogger.instance.debug(
        '[SiriShortcutService] Book shortcut donated: $bookName',
      );
    } catch (e) {
      AppLogger.instance.debug(
        '[SiriShortcutService] Error donating book shortcut: $e',
      );
    }
  }
}
