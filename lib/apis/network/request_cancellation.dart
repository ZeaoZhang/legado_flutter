import 'package:dio/dio.dart';

/// Source deadlines also use CancelToken to stop in-flight work. Preserve
/// them as failures, while leaving navigation and replacement requests quiet.
bool isDeadlineCancellation(Object? error) {
  if (error is! DioException || !CancelToken.isCancel(error)) return false;
  final reason = (error.error ?? error.message ?? '').toString().toLowerCase();
  return reason.contains('timeout') ||
      reason.contains('timed out') ||
      reason.contains('超时');
}

bool isExpectedRequestCancellation(Object? error) =>
    error is DioException &&
    CancelToken.isCancel(error) &&
    !isDeadlineCancellation(error);
