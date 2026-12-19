import 'package:flutter/widgets.dart';

/// 导航安全工具
///
/// 统一处理“返回上一级”行为：
/// - 只在可返回时执行 pop
/// - 不做“返回主界面”的兜底跳转
/// 这样既符合用户预期，也避免在只剩一个页面时 pop 触发断言。
extension SafeNavigation on BuildContext {
  /// 返回上一级：仅在可返回时执行 pop。
  ///
  /// 返回 `true` 表示已 pop，`false` 表示当前无上一页可返回。
  bool popIfPossible<T extends Object?>([T? result]) {
    final navigator = Navigator.of(this);
    if (!navigator.canPop()) {
      return false;
    }
    navigator.pop(result);
    return true;
  }
}
