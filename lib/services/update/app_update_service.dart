import 'package:legado_ios/utils/logger.dart';
import 'dart:io';
import 'package:dio/dio.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'package:url_launcher/url_launcher.dart';
import 'package:legado_ios/config/store_release.dart';

class AppUpdateService {
  AppUpdateService({
    Dio? dio,
    String githubRepository = defaultGithubRepository,
    String? updateCheckUrl,
  }) : _dio = dio ?? Dio(),
       _updateCheckUrl =
           updateCheckUrl ??
           'https://api.github.com/repos/$githubRepository/releases/latest';

  final Dio _dio;
  final String _updateCheckUrl;

  static const String defaultGithubRepository = 'ZeaoZhang/legado_flutter';

  /// 检查应用更新
  Future<AppUpdateInfo?> checkForUpdates() async {
    if (isStoreRelease) return null;

    try {
      final packageInfo = await PackageInfo.fromPlatform();
      final currentVersion = packageInfo.version;

      final response = await _dio.get(_updateCheckUrl);

      if (response.statusCode == 200) {
        final data = response.data;
        final latestVersion = data['tag_name'] as String?;

        if (latestVersion != null &&
            _isNewerVersion(currentVersion, latestVersion)) {
          return AppUpdateInfo(
            currentVersion: currentVersion,
            latestVersion: latestVersion,
            releaseNotes: data['body'] as String? ?? '',
            downloadUrl: _getDownloadUrl(data),
            isForced: false, // 可根据版本策略调整
          );
        }
      }

      return null;
    } on DioException catch (e) {
      final message = _describeDioError(e);
      AppLogger.instance.debug('检查应用更新失败: $message');
      throw AppUpdateException(message);
    } catch (e) {
      AppLogger.instance.debug('检查应用更新失败: $e');
      throw AppUpdateException(e.toString());
    }
  }

  String _describeDioError(DioException error) {
    final statusCode = error.response?.statusCode;
    if (statusCode != null) {
      final message = error.response?.data is Map
          ? (error.response!.data['message']?.toString())
          : null;
      return message == null || message.isEmpty
          ? '更新服务返回 HTTP $statusCode'
          : '更新服务返回 HTTP $statusCode: $message';
    }

    switch (error.type.name) {
      case 'connectionTimeout':
      case 'sendTimeout':
      case 'receiveTimeout':
      case 'transformTimeout':
        return '连接更新服务超时';
      case 'connectionError':
        return '无法连接更新服务';
      case 'badCertificate':
        return '更新服务证书无效';
      case 'cancel':
        return '更新检查已取消';
      case 'badResponse':
      case 'unknown':
      default:
        return error.message ?? error.toString();
    }
  }

  /// 比较版本号
  bool _isNewerVersion(String currentVersion, String latestVersion) {
    final current = _parseVersion(currentVersion);
    final latest = _parseVersion(latestVersion);

    for (int i = 0; i < 3; i++) {
      if (latest[i] > current[i]) return true;
      if (latest[i] < current[i]) return false;
    }

    return false;
  }

  /// 解析版本号
  List<int> _parseVersion(String version) {
    final cleanVersion = version.replaceFirst('v', '');
    final parts = cleanVersion.split('.');

    return [
      int.tryParse(parts.isNotEmpty ? parts[0] : '0') ?? 0,
      int.tryParse(parts.length > 1 ? parts[1] : '0') ?? 0,
      int.tryParse(parts.length > 2 ? parts[2] : '0') ?? 0,
    ];
  }

  /// 获取下载链接
  String? _getDownloadUrl(Map<String, dynamic> releaseData) {
    final assets = releaseData['assets'] as List?;

    if (assets != null) {
      for (final asset in assets) {
        final name = asset['name'] as String?;
        if (name != null) {
          if (Platform.isIOS && name.contains('.ipa')) {
            return asset['browser_download_url'] as String?;
          } else if (Platform.isAndroid && name.contains('.apk')) {
            return asset['browser_download_url'] as String?;
          }
        }
      }
    }

    return releaseData['html_url'] as String?;
  }

  /// 打开下载页面
  Future<void> openDownloadPage(String url) async {
    if (isStoreRelease) {
      throw AppUpdateException('商店版只能通过 App Store 更新');
    }
    final uri = Uri.parse(url);
    if (!await launchUrl(uri, mode: LaunchMode.externalApplication)) {
      throw AppUpdateException('无法打开下载链接');
    }
  }

  Future<void> openStorePage() async {
    final uri = storeReleaseMaterials.storeUri;
    if (uri == null) throw AppUpdateException('尚未配置 App Store 地址');
    if (!await launchUrl(uri, mode: LaunchMode.externalApplication)) {
      throw AppUpdateException('无法打开 App Store');
    }
  }

  /// 获取当前应用信息
  Future<AppInfo> getCurrentAppInfo() async {
    final packageInfo = await PackageInfo.fromPlatform();

    return AppInfo(
      appName: packageInfo.appName,
      packageName: packageInfo.packageName,
      version: packageInfo.version,
      buildNumber: packageInfo.buildNumber,
    );
  }
}

/// 应用更新信息
class AppUpdateInfo {
  final String currentVersion;
  final String latestVersion;
  final String releaseNotes;
  final String? downloadUrl;
  final bool isForced;

  AppUpdateInfo({
    required this.currentVersion,
    required this.latestVersion,
    required this.releaseNotes,
    this.downloadUrl,
    required this.isForced,
  });

  bool get hasUpdate => latestVersion != currentVersion;
}

/// 应用信息
class AppInfo {
  final String appName;
  final String packageName;
  final String version;
  final String buildNumber;

  AppInfo({
    required this.appName,
    required this.packageName,
    required this.version,
    required this.buildNumber,
  });

  @override
  String toString() {
    return '$appName v$version ($buildNumber)';
  }
}

class AppUpdateException implements Exception {
  final String message;

  AppUpdateException(this.message);

  @override
  String toString() => message;
}
