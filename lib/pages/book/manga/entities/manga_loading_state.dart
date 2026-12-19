/// 漫画加载状态
enum MangaLoadingState {
  /// 空闲状态
  idle,

  /// 加载中
  loading,

  /// 加载成功
  success,

  /// 加载失败
  error,

  /// 没有更多内容
  noMore,
}

/// 漫画加载信息
class MangaLoadingInfo {
  const MangaLoadingInfo({required this.state, this.message = ''});

  final MangaLoadingState state;
  final String message;

  bool get isLoading => state == MangaLoadingState.loading;

  bool get isError => state == MangaLoadingState.error;

  bool get isSuccess => state == MangaLoadingState.success;

  bool get isNoMore => state == MangaLoadingState.noMore;

  @override
  String toString() {
    return 'MangaLoadingInfo(state: $state, message: $message)';
  }
}
