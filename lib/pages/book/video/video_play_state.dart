/// 视频播放状态
enum VideoPlayState {
  /// 停止
  stop,

  /// 播放中
  playing,

  /// 暂停
  paused,

  /// 缓冲中
  buffering,

  /// 加载中
  loading,

  /// 错误
  error,
}

/// 视频播放模式
enum VideoPlayMode {
  /// 列表播放结束后停止
  listEndStop,

  /// 单视频循环
  singleLoop,

  /// 列表循环
  listLoop,
}

extension VideoPlayModeExtension on VideoPlayMode {
  /// 获取播放模式的中文显示名称
  String get displayName {
    switch (this) {
      case VideoPlayMode.listEndStop:
        return '列表播放';
      case VideoPlayMode.singleLoop:
        return '单视频循环';
      case VideoPlayMode.listLoop:
        return '列表循环';
    }
  }

  /// 获取下一个播放模式，实现模式循环切换
  /// 切换顺序: listEndStop -> singleLoop -> listLoop -> listEndStop
  VideoPlayMode get next {
    switch (this) {
      case VideoPlayMode.listEndStop:
        return VideoPlayMode.singleLoop;
      case VideoPlayMode.singleLoop:
        return VideoPlayMode.listLoop;
      case VideoPlayMode.listLoop:
        return VideoPlayMode.listEndStop;
    }
  }
}

/// 视频播放器错误信息
/// 用于统一处理视频播放过程中的各类错误
class VideoPlayerError {
  /// 错误描述信息
  final String message;

  /// 错误代码，便于定位特定错误类型
  final String? code;

  /// 原始错误对象，保留堆栈跟踪信息
  final Object? originalError;

  const VideoPlayerError({
    required this.message,
    this.code,
    this.originalError,
  });

  @override
  String toString() =>
      'VideoPlayerError(message: $message, code: $code, originalError: $originalError)';
}
