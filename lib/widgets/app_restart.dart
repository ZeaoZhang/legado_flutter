import 'package:flutter/widgets.dart';
import 'package:legado_ios/utils/logger.dart';

/// 应用“软重启”容器
///
/// 原理：通过替换子树的 key 触发整棵 Widget 子树重建，达到“重启应用”的效果。
/// 适用场景：
/// - 发生不可恢复的 UI 异常后，提供一键恢复入口
/// - 初始化失败/阅读卡死等场景，允许用户快速回到可用状态
class AppRestart extends StatefulWidget {
  /// 全局 Key，用于在无 BuildContext 的场景触发重启（例如全局错误处理器）
  // ignore: library_private_types_in_public_api
  static final GlobalKey<_AppRestartState> globalKey =
      GlobalKey<_AppRestartState>();

  final Widget child;

  const AppRestart({super.key, required this.child});

  /// 触发一次应用软重启
  ///
  /// 返回值表示是否成功触发（若 globalKey 未挂载则为 false）。
  static bool restart({String? reason}) {
    final state = globalKey.currentState;
    if (state == null) return false;
    state.restart(reason: reason);
    return true;
  }

  @override
  State<AppRestart> createState() => _AppRestartState();
}

class _AppRestartState extends State<AppRestart> {
  Key _subtreeKey = UniqueKey();
  DateTime? _lastRestartAt;

  /// 防止短时间内反复重启导致“重启风暴”
  static const Duration _minRestartInterval = Duration(seconds: 2);

  void restart({String? reason}) {
    final now = DateTime.now();
    if (_lastRestartAt != null &&
        now.difference(_lastRestartAt!) < _minRestartInterval) {
      AppLogger.instance.warning(
        '[AppRestart] 重启过于频繁，已忽略: ${reason ?? "unknown"}',
      );
      return;
    }
    _lastRestartAt = now;

    AppLogger.instance.error('[AppRestart] 触发应用重启: ${reason ?? "unknown"}');

    setState(() {
      _subtreeKey = UniqueKey();
    });
  }

  @override
  Widget build(BuildContext context) {
    return KeyedSubtree(key: _subtreeKey, child: widget.child);
  }
}
