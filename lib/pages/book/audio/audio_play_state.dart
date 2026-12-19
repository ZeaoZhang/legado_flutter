/// 音频播放状态
enum AudioPlayState {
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

/// 播放模式
enum AudioPlayMode {
  /// 列表播放结束后停止
  listEndStop,

  /// 单章循环
  singleLoop,

  /// 随机播放
  random,

  /// 列表循环
  listLoop,
}

extension AudioPlayModeExtension on AudioPlayMode {
  String get displayName {
    switch (this) {
      case AudioPlayMode.listEndStop:
        return '列表播放';
      case AudioPlayMode.singleLoop:
        return '单章循环';
      case AudioPlayMode.random:
        return '随机播放';
      case AudioPlayMode.listLoop:
        return '列表循环';
    }
  }

  /// 获取下一个播放模式
  AudioPlayMode get next {
    switch (this) {
      case AudioPlayMode.listEndStop:
        return AudioPlayMode.singleLoop;
      case AudioPlayMode.singleLoop:
        return AudioPlayMode.random;
      case AudioPlayMode.random:
        return AudioPlayMode.listLoop;
      case AudioPlayMode.listLoop:
        return AudioPlayMode.listEndStop;
    }
  }
}
