import 'package:legado_ios/utils/result.dart';
import 'package:legado_ios/utils/logger.dart';

/// Future 结果扩展
///
/// 将 Future 转换为 Result，自动捕获异常
extension FutureResultExtension<T> on Future<T> {
  /// 将 Future 转换为 Result
  ///
  /// 自动捕获异常并可选择记录日志
  ///
  /// [context] 可选的上下文信息，用于日志记录
  ///
  /// 示例：
  /// ```dart
  /// final result = await fetchUser(id).toResult(context: '获取用户信息');
  /// ```
  Future<Result<T>> toResult({String? context}) async {
    try {
      return Result.success(await this);
    } catch (e, st) {
      if (context != null) {
        AppLogger.instance.error(context, e, st);
      }
      return Result.failure(e, st);
    }
  }

  /// 将 Future 转换为 Result，并在失败时自动记录日志
  ///
  /// [tag] 日志标签
  /// [message] 错误消息
  ///
  /// 示例：
  /// ```dart
  /// final result = await api.fetch().toResultWithLog('API', '网络请求失败');
  /// ```
  Future<Result<T>> toResultWithLog(String tag, String message) async {
    try {
      return Result.success(await this);
    } catch (e, st) {
      AppLogger.instance.error('[$tag] $message', e, st);
      return Result.failure(e, st);
    }
  }
}

/// Result 列表扩展
///
/// 提供批量操作结果的便捷方法
extension ResultListExtension<T> on Iterable<Result<T>> {
  /// 收集所有成功值
  ///
  /// 返回所有成功结果的值列表
  List<T> get successes =>
      where((r) => r.isSuccess).map((r) => r.valueOrNull as T).toList();

  /// 收集所有错误
  ///
  /// 返回所有失败结果的错误列表
  List<Object> get failures =>
      where((r) => r.isFailure).map((r) => r.errorOrNull!).toList();

  /// 检查是否全部成功
  bool get allSucceeded => every((r) => r.isSuccess);

  /// 检查是否有任何失败
  bool get anyFailed => any((r) => r.isFailure);

  /// 获取成功结果数量
  int get successCount => where((r) => r.isSuccess).length;

  /// 获取失败结果数量
  int get failureCount => where((r) => r.isFailure).length;

  /// 分区结果
  ///
  /// 将结果分为成功和失败两组
  ({List<T> successes, List<Object> failures}) partition() {
    final successList = <T>[];
    final failureList = <Object>[];

    for (final result in this) {
      result.when(
        success: (value) => successList.add(value),
        failure: (error, _) => failureList.add(error),
      );
    }

    return (successes: successList, failures: failureList);
  }
}

/// 可空值扩展
///
/// 将可空值转换为 Result
extension NullableResultExtension<T> on T? {
  /// 将可空值转为 Result
  ///
  /// 如果值不为 null，返回 Success
  /// 如果值为 null，返回 Failure
  ///
  /// [errorIfNull] 当值为 null 时使用的错误，默认为 StateError
  ///
  /// 示例：
  /// ```dart
  /// final name = user?.name.toResult(errorIfNull: ArgumentError('用户名不存在'));
  /// ```
  Result<T> toResult({Object? errorIfNull}) => this != null
      ? Result.success(this as T)
      : Result.failure(errorIfNull ?? StateError('Value is null'));
}

/// `Future<Result>` 链式操作扩展
///
/// 简化 `Future<Result>` 的链式调用
extension FutureResultChainExtension<T> on Future<Result<T>> {
  /// 异步映射成功值
  ///
  /// 如果是成功结果，则异步应用 [transform] 函数
  Future<Result<R>> thenMap<R>(R Function(T value) transform) async {
    final result = await this;
    return result.map(transform);
  }

  /// 异步扁平映射
  ///
  /// 如果是成功结果，则应用返回 Result 的异步 [transform] 函数
  Future<Result<R>> thenFlatMap<R>(
    Future<Result<R>> Function(T value) transform,
  ) async {
    final result = await this;
    return result.when(
      success: (value) => transform(value),
      failure: (error, stackTrace) async => Result.failure(error, stackTrace),
    );
  }

  /// 在成功时执行副作用
  Future<Result<T>> thenOnSuccess(void Function(T value) action) async {
    final result = await this;
    return result.onSuccess(action);
  }

  /// 在失败时执行副作用
  Future<Result<T>> thenOnFailure(
    void Function(Object error, StackTrace? stackTrace) action,
  ) async {
    final result = await this;
    return result.onFailure(action);
  }

  /// 获取值或默认值
  Future<T> getOrElse(T Function() defaultValue) async {
    final result = await this;
    return result.getOrElse(defaultValue);
  }

  /// 获取值或执行错误处理
  Future<T> getOrHandle(T Function(Object error) handler) async {
    final result = await this;
    return result.getOrHandle(handler);
  }
}

/// 多个 Result 组合扩展
extension ResultCombineExtension<T> on Result<T> {
  /// 组合两个 Result
  ///
  /// 如果两者都成功，则使用 [combine] 函数组合值
  /// 如果任一失败，则返回第一个失败
  Result<R> combine<U, R>(Result<U> other, R Function(T a, U b) combine) {
    return when(
      success: (a) => other.when(
        success: (b) => Result.success(combine(a, b)),
        failure: (error, stackTrace) => Result.failure(error, stackTrace),
      ),
      failure: (error, stackTrace) => Result.failure(error, stackTrace),
    );
  }
}

/// 静态工具方法
class Results {
  Results._();

  /// 执行可能失败的操作并返回 Result
  ///
  /// 示例：
  /// ```dart
  /// final result = Results.catching(() => int.parse(input));
  /// ```
  static Result<T> catching<T>(T Function() action) {
    try {
      return Result.success(action());
    } catch (e, st) {
      return Result.failure(e, st);
    }
  }

  /// 执行可能失败的异步操作并返回 Result
  static Future<Result<T>> catchingAsync<T>(Future<T> Function() action) async {
    try {
      return Result.success(await action());
    } catch (e, st) {
      return Result.failure(e, st);
    }
  }

  /// 将多个 Result 组合为一个包含列表的 Result
  ///
  /// 如果所有都成功，返回 Success 包含所有值的列表
  /// 如果任一失败，返回第一个 Failure
  static Result<List<T>> sequence<T>(Iterable<Result<T>> results) {
    final values = <T>[];
    for (final result in results) {
      if (result.isFailure) {
        return Result.failure(result.errorOrNull!, result.stackTraceOrNull);
      }
      values.add(result.valueOrNull as T);
    }
    return Result.success(values);
  }

  /// 将多个 `Future<Result>` 并行执行并组合结果
  ///
  /// 所有 Future 会并行执行，然后组合结果
  static Future<Result<List<T>>> all<T>(
    Iterable<Future<Result<T>>> futures,
  ) async {
    final results = await Future.wait(futures);
    return sequence(results);
  }
}
