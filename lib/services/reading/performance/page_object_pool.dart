import 'package:legado_ios/utils/logger.dart';
import 'package:legado_ios/models/text_page.dart';
import 'package:legado_ios/models/text_line.dart';

/// TextPage 对象池
///
/// 复用 TextPage 对象，减少 GC 压力和内存分配
/// 参考 Android 版本的对象池模式
class PageObjectPool {
  /// 构造函数
  PageObjectPool({this.maxPoolSize = 20});

  /// 最大池大小（默认20个对象）
  final int maxPoolSize;

  /// 对象池（可复用的空闲对象）
  final List<TextPage> _pool = <TextPage>[];

  /// 对象池统计
  int _acquireCount = 0;
  int _releaseCount = 0;
  int _createCount = 0;
  int _reuseCount = 0;

  /// 获取一个 TextPage 对象
  ///
  /// 优先从对象池获取，如果池为空则创建新对象
  ///
  /// 返回: TextPage 对象（可能是新创建或复用的）
  TextPage acquire() {
    _acquireCount++;

    if (_pool.isNotEmpty) {
      final TextPage page = _pool.removeLast();
      _reuseCount++;
      AppLogger.instance.debug('对象池: 复用对象, 池剩余: ${_pool.length}');
      return page;
    }

    // 池为空，创建新对象
    _createCount++;
    AppLogger.instance.debug('对象池: 创建新对象, 总创建: $_createCount');
    return TextPage.empty();
  }

  /// 释放一个 TextPage 对象回池中
  ///
  /// 参数:
  /// - [page]: 要释放的对象
  ///
  /// 注意: 对象会被重置为初始状态
  void release(TextPage page) {
    if (_pool.length >= maxPoolSize) {
      // 池已满，直接丢弃
      AppLogger.instance.debug('对象池: 池已满(${_pool.length}/$maxPoolSize), 丢弃对象');
      return;
    }

    _releaseCount++;

    // 重置对象状态（清空数据，避免内存泄漏）
    const TextPage resetPage = TextPage(
      lines: <TextLine>[],
      title: '',
      pageIndex: 0,
      totalPages: 0,
      chapterIndex: 0,
      chapterTitle: '',
      width: 0,
      height: 0,
      textStart: 0,
      textEnd: 0,
    );

    _pool.add(resetPage);
    AppLogger.instance.debug('对象池: 释放对象, 池大小: ${_pool.length}');
  }

  /// 批量释放对象
  ///
  /// 参数:
  /// - [pages]: 要释放的对象列表
  void releaseAll(List<TextPage> pages) {
    for (final TextPage page in pages) {
      release(page);
    }
  }

  /// 清空对象池
  void clear() {
    _pool.clear();
    AppLogger.instance.debug('对象池: 清空');
  }

  /// 获取统计信息
  ///
  /// 返回: Map 包含对象池统计数据
  Map<String, dynamic> getStats() {
    return <String, dynamic>{
      'poolSize': _pool.length,
      'maxPoolSize': maxPoolSize,
      'acquireCount': _acquireCount,
      'releaseCount': _releaseCount,
      'createCount': _createCount,
      'reuseCount': _reuseCount,
      'reuseRate': _acquireCount > 0
          ? '${(_reuseCount / _acquireCount * 100).toStringAsFixed(2)}%'
          : '0%',
    };
  }

  /// 打印统计信息
  void printStats() {
    final Map<String, dynamic> stats = getStats();
    AppLogger.instance.debug('===== 对象池统计 =====');
    AppLogger.instance.debug(
      '当前池大小: ${stats['poolSize']}/${stats['maxPoolSize']}',
    );
    AppLogger.instance.debug('获取次数: ${stats['acquireCount']}');
    AppLogger.instance.debug('释放次数: ${stats['releaseCount']}');
    AppLogger.instance.debug('创建次数: ${stats['createCount']}');
    AppLogger.instance.debug('复用次数: ${stats['reuseCount']}');
    AppLogger.instance.debug('复用率: ${stats['reuseRate']}');
    AppLogger.instance.debug('====================');
  }

  /// 释放资源
  void dispose() {
    clear();
  }
}
