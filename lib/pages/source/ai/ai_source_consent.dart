import 'package:flutter/cupertino.dart';

/// Consent applies only to the generation request described in this dialog.
Future<bool> confirmAiSourceUpload(
  BuildContext context, {
  required String endpoint,
  required String targetUrl,
  required String? testKeyword,
}) async {
  return await showCupertinoDialog<bool>(
        context: context,
        builder: (dialogContext) => CupertinoAlertDialog(
          title: const Text('允许向 AI 服务发送数据？'),
          content: Text(
            '接收方：你配置的 AI 服务\n$endpoint\n\n'
            '应用会访问目标网站 $targetUrl，并可能将网站 URL、抓取的网页内容或片段、'
            '分析提示及规则验证结果发送给该服务。'
            '${testKeyword == null ? '' : '\n搜索测试词：$testKeyword。'}\n'
            'API Key 将作为请求凭据发送给该服务，不会发送给目标网站。'
            '接收方可能按其政策处理或保留这些数据。请勿提交敏感网址或内容。\n\n'
            '仅授权本次生成。',
          ),
          actions: [
            CupertinoDialogAction(
              isDefaultAction: true,
              onPressed: () => Navigator.of(dialogContext).pop(false),
              child: const Text('取消'),
            ),
            CupertinoDialogAction(
              onPressed: () => Navigator.of(dialogContext).pop(true),
              child: const Text('同意并发送'),
            ),
          ],
        ),
      ) ==
      true;
}
