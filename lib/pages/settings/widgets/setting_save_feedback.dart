import 'package:flutter/material.dart';
import 'package:legado_ios/services/settings/settings_service.dart';

/// Keep a failed write visible even when the picker has already closed.
Future<void> saveSetting(
  BuildContext context,
  Future<bool> result, {
  String label = '设置',
}) async {
  if (await result || !context.mounted) return;
  _showSaveFailure(context, '$label保存失败，请重试');
}

/// Show feedback from this write, not from the provider's latest write.
Future<void> saveSettingResult(
  BuildContext context,
  Future<SettingsSaveResult> result, {
  String label = '设置',
}) async {
  final outcome = await result;
  if (outcome == SettingsSaveResult.saved || !context.mounted) return;
  _showSaveFailure(
    context,
    outcome == SettingsSaveResult.failedStateUncertain
        ? '$label保存失败，部分设置可能已变更，请重启应用后检查'
        : '$label保存失败，请重试',
  );
}

void _showSaveFailure(BuildContext context, String message) {
  ScaffoldMessenger.of(context)
    ..hideCurrentSnackBar()
    ..showSnackBar(SnackBar(content: Text(message)));
}
