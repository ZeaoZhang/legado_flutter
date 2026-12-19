import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:legado_ios/utils/logger.dart';

/// 书源变更通知器（全局单例）
///
/// 目标：
/// - 在“导入/编辑/删除/同步/订阅更新”等对书源表的写操作后，统一广播“书源已变更”
/// - 由 BookSourceProvider / ExploreProvider 等订阅后自动刷新 UI
///
/// 设计要点：
/// - 使用去抖（debounce）合并高频变更（例如批量导入 N 个书源时避免触发 N 次刷新）
class BookSourceChangeNotifier extends ChangeNotifier {
  static final BookSourceChangeNotifier instance =
      BookSourceChangeNotifier._internal();

  BookSourceChangeNotifier._internal();

  int _revision = 0;
  int get revision => _revision;

  DateTime? _lastChangedAt;
  DateTime? get lastChangedAt => _lastChangedAt;

  String? _lastReason;
  String? get lastReason => _lastReason;

  Timer? _debounceTimer;

  /// 触发一次“书源已变更”通知（带去抖）
  ///
  /// [reason] 用于日志与排查（可选）
  /// [debounce] 合并窗口（默认 120ms）
  void notifyChanged({
    String? reason,
    Duration debounce = const Duration(milliseconds: 120),
  }) {
    _revision++;
    _lastChangedAt = DateTime.now();
    _lastReason = reason;

    _debounceTimer?.cancel();
    _debounceTimer = Timer(debounce, () {
      AppLogger.instance.debug(
        '[BookSourceChange] 通知刷新 rev=$_revision reason=${_lastReason ?? ""}',
      );
      notifyListeners();
    });
  }
}
