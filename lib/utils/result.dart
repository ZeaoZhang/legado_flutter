/// 异步操作结果封装
///
/// 提供类型安全的成功/失败结果处理，避免裸露的 try-catch
///
/// 示例：
/// ```dart
/// final result = await fetchData().toResult();
/// result.when(
///   success: (data) => print('Got: $data'),
///   failure: (error) => print('Error: $error'),
/// );
/// ```
sealed class Result<T> {
  const Result();

  /// 创建成功结果
  const factory Result.success(T value) = Success<T>;

  /// 创建失败结果
  const factory Result.failure(Object error, [StackTrace? stackTrace]) =
      Failure<T>;

  /// 是否成功
  bool get isSuccess;

  /// 是否失败
  bool get isFailure;

  /// 获取值（失败时返回 null）
  T? get valueOrNull;

  /// 获取值（失败时抛出异常）
  T get valueOrThrow;

  /// 获取错误（成功时返回 null）
  Object? get errorOrNull;

  /// 获取堆栈追踪（成功时返回 null）
  StackTrace? get stackTraceOrNull;

  /// 模式匹配
  ///
  /// 根据结果类型执行对应的回调函数
  R when<R>({
    required R Function(T value) success,
    required R Function(Object error, StackTrace? stackTrace) failure,
  });

  /// 映射成功值
  ///
  /// 如果是成功结果，则对值应用 [transform] 函数
  /// 如果是失败结果，则保持原样
  Result<R> map<R>(R Function(T value) transform);

  /// 异步映射成功值
  ///
  /// 如果是成功结果，则异步应用 [transform] 函数
  /// 如果是失败结果，则保持原样
  Future<Result<R>> mapAsync<R>(Future<R> Function(T value) transform);

  /// 扁平映射
  ///
  /// 如果是成功结果，则应用返回 Result 的 [transform] 函数
  /// 如果是失败结果，则保持原样
  Result<R> flatMap<R>(Result<R> Function(T value) transform);

  /// 获取值或默认值
  ///
  /// 如果是成功结果，则返回值
  /// 如果是失败结果，则调用 [defaultValue] 获取默认值
  T getOrElse(T Function() defaultValue);

  /// 获取值或执行错误处理
  ///
  /// 如果是成功结果，则返回值
  /// 如果是失败结果，则调用 [handler] 处理错误并返回替代值
  T getOrHandle(T Function(Object error) handler);

  /// 在成功时执行副作用
  ///
  /// 不影响结果本身，用于日志记录等场景
  Result<T> onSuccess(void Function(T value) action);

  /// 在失败时执行副作用
  ///
  /// 不影响结果本身，用于错误日志记录等场景
  Result<T> onFailure(
    void Function(Object error, StackTrace? stackTrace) action,
  );
}

/// 成功结果
final class Success<T> extends Result<T> {
  /// 成功的值
  final T value;

  const Success(this.value);

  @override
  bool get isSuccess => true;

  @override
  bool get isFailure => false;

  @override
  T? get valueOrNull => value;

  @override
  T get valueOrThrow => value;

  @override
  Object? get errorOrNull => null;

  @override
  StackTrace? get stackTraceOrNull => null;

  @override
  R when<R>({
    required R Function(T value) success,
    required R Function(Object error, StackTrace? stackTrace) failure,
  }) {
    return success(value);
  }

  @override
  Result<R> map<R>(R Function(T value) transform) {
    try {
      return Result.success(transform(value));
    } catch (e, st) {
      return Result.failure(e, st);
    }
  }

  @override
  Future<Result<R>> mapAsync<R>(Future<R> Function(T value) transform) async {
    try {
      return Result.success(await transform(value));
    } catch (e, st) {
      return Result.failure(e, st);
    }
  }

  @override
  Result<R> flatMap<R>(Result<R> Function(T value) transform) {
    try {
      return transform(value);
    } catch (e, st) {
      return Result.failure(e, st);
    }
  }

  @override
  T getOrElse(T Function() defaultValue) => value;

  @override
  T getOrHandle(T Function(Object error) handler) => value;

  @override
  Result<T> onSuccess(void Function(T value) action) {
    action(value);
    return this;
  }

  @override
  Result<T> onFailure(
    void Function(Object error, StackTrace? stackTrace) action,
  ) {
    // 成功时不执行
    return this;
  }

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is Success<T> &&
          runtimeType == other.runtimeType &&
          value == other.value;

  @override
  int get hashCode => value.hashCode;

  @override
  String toString() => 'Success($value)';
}

/// 失败结果
final class Failure<T> extends Result<T> {
  /// 错误对象
  final Object error;

  /// 堆栈追踪
  final StackTrace? stackTrace;

  const Failure(this.error, [this.stackTrace]);

  @override
  bool get isSuccess => false;

  @override
  bool get isFailure => true;

  @override
  T? get valueOrNull => null;

  @override
  T get valueOrThrow {
    if (error is Exception || error is Error) {
      Error.throwWithStackTrace(error, stackTrace ?? StackTrace.current);
    }
    throw error;
  }

  @override
  Object? get errorOrNull => error;

  @override
  StackTrace? get stackTraceOrNull => stackTrace;

  @override
  R when<R>({
    required R Function(T value) success,
    required R Function(Object error, StackTrace? stackTrace) failure,
  }) {
    return failure(error, stackTrace);
  }

  @override
  Result<R> map<R>(R Function(T value) transform) {
    return Failure<R>(error, stackTrace);
  }

  @override
  Future<Result<R>> mapAsync<R>(Future<R> Function(T value) transform) async {
    return Failure<R>(error, stackTrace);
  }

  @override
  Result<R> flatMap<R>(Result<R> Function(T value) transform) {
    return Failure<R>(error, stackTrace);
  }

  @override
  T getOrElse(T Function() defaultValue) => defaultValue();

  @override
  T getOrHandle(T Function(Object error) handler) => handler(error);

  @override
  Result<T> onSuccess(void Function(T value) action) {
    // 失败时不执行
    return this;
  }

  @override
  Result<T> onFailure(
    void Function(Object error, StackTrace? stackTrace) action,
  ) {
    action(error, stackTrace);
    return this;
  }

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is Failure<T> &&
          runtimeType == other.runtimeType &&
          error == other.error;

  @override
  int get hashCode => error.hashCode;

  @override
  String toString() => 'Failure($error)';
}
