import 'package:legado_ios/apis/network/http_client.dart';
import 'package:legado_ios/models/settings/network_settings.dart';

/// 网络运行时全局配置（不落盘）
///
/// 用于把 Settings 中的网络相关配置同步到运行时网络层，
/// 避免在每次请求时都去读取持久化配置。
class NetworkGlobalConfig {
  /// 强制书源请求使用 WebView（仅影响书源抓取链路）
  static bool forceBookSourceWebView = false;

  /// 应用网络设置到运行时
  static void apply(NetworkSettings settings) {
    // 同步全局 User-Agent（HTTP/WebView 都会使用）
    final ua = settings.userAgent.trim();
    UserAgentRotator.customUserAgent = ua.isEmpty ? null : ua;

    // 强制书源请求走 WebView
    forceBookSourceWebView = settings.forceWebView;
  }
}
