import 'package:flutter/material.dart';
import 'package:legado_ios/services/web/webview_overlay_manager.dart';
import 'package:share_plus/share_plus.dart';

enum ShareOutcome { success, dismissed, failed }

class ShareHelper {
  static Future<bool> shareText(
    String text, {
    String? subject,
    BuildContext? context,
  }) => _share(context, text: text, subject: subject);

  static Future<bool> shareFile(
    String path, {
    String? text,
    String? subject,
    BuildContext? context,
  }) => _share(context, files: [XFile(path)], text: text, subject: subject);

  /// 区分分享完成、用户取消与失败，供需要分别提示的调用方使用。
  static Future<ShareOutcome> shareFileOutcome(
    String path, {
    String? text,
    String? subject,
    BuildContext? context,
    bool reportFailure = true,
  }) => _shareOutcome(
    context,
    files: [XFile(path)],
    text: text,
    subject: subject,
    reportFailure: reportFailure,
  );

  static Future<bool> shareFiles(
    List<String> paths, {
    String? text,
    String? subject,
    BuildContext? context,
  }) => _share(
    context,
    files: paths.map(XFile.new).toList(),
    text: text,
    subject: subject,
  );

  static Future<bool> _share(
    BuildContext? owner, {
    List<XFile>? files,
    String? text,
    String? subject,
  }) async =>
      await _shareOutcome(
        owner,
        files: files,
        text: text,
        subject: subject,
      ) ==
      ShareOutcome.success;

  static Future<ShareOutcome> _shareOutcome(
    BuildContext? owner, {
    List<XFile>? files,
    String? text,
    String? subject,
    bool reportFailure = true,
  }) async {
    // Services without a widget use the app's live navigator. Never substitute
    // a different route for a caller that has already gone away.
    final host = owner ?? WebViewOverlayManager.navigatorKey.currentContext;
    if (host == null ||
        !host.mounted ||
        ModalRoute.of(host)?.isCurrent == false) {
      return ShareOutcome.failed;
    }
    final box = host.findRenderObject();
    if (box is! RenderBox || !box.attached || !box.hasSize) {
      return ShareOutcome.failed;
    }
    final view = View.of(host);
    final window = Offset.zero & (view.physicalSize / view.devicePixelRatio);
    final visible = (box.localToGlobal(Offset.zero) & box.size).intersect(
      window,
    );
    if (!visible.isFinite || visible.isEmpty) return ShareOutcome.failed;
    // A page-sized sourceRect leaves no room for the iPad popover arrow.
    final origin = visible.height < window.height / 2
        ? visible
        : Rect.fromCenter(
            center: visible.center,
            width: 1,
            height: 1,
          ).intersect(visible);
    String message;
    try {
      final result = await SharePlus.instance.share(
        ShareParams(
          text: text,
          subject: subject,
          files: files,
          sharePositionOrigin: origin,
        ),
      );
      if (result.status == ShareResultStatus.success) {
        return ShareOutcome.success;
      }
      if (result.status == ShareResultStatus.dismissed) {
        return ShareOutcome.dismissed;
      }
      message = '无法确认分享结果';
    } catch (error) {
      message = '分享失败: $error';
    }
    if (reportFailure &&
        host.mounted &&
        ModalRoute.of(host)?.isCurrent != false) {
      ScaffoldMessenger.maybeOf(
        host,
      )?.showSnackBar(SnackBar(content: Text(message)));
    }
    return ShareOutcome.failed;
  }
}
