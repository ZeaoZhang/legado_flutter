import 'dart:io';

import 'package:legado_ios/apis/web/web_server_service.dart' as api_web;
import 'package:legado_ios/repositories/book_repository.dart';
import 'package:legado_ios/repositories/book_source_repository.dart';
import 'package:legado_ios/utils/logger.dart';

/// Web 服务兼容层。
///
/// 设置页和 Provider 仍依赖这个历史路径，实际服务能力统一委托给
/// `lib/apis/web/web_server_service.dart`，避免出现 UI 启动的是精简版、
/// 文档和控制器却维护的是完整版的分叉。
class WebServerService {
  WebServerService({
    BookRepository? bookRepository,
    BookSourceRepository? bookSourceRepository,
    api_web.WebServerService? delegate,
  }) : _delegate = delegate ?? api_web.WebServerService();

  final api_web.WebServerService _delegate;

  /// 服务器是否正在运行
  bool get isRunning => _delegate.isRunning;

  /// 当前端口
  int get port => _delegate.port;

  /// 服务器地址
  String? get serverAddress {
    final address = _delegate.primaryAddress;
    return address.isNotEmpty ? address : null;
  }

  /// 启动服务器
  Future<bool> startServer({int port = 1122}) async {
    if (_delegate.isRunning) {
      AppLogger.instance.debug('[WebServerService] 服务器已在运行');
      return false;
    }

    return _delegate.start(port: port);
  }

  /// 停止服务器
  Future<void> stopServer() async {
    await _delegate.stop();
  }

  /// 获取设备的本地 IP 地址列表
  static Future<List<String>> getLocalIpAddresses() async {
    final List<String> addresses = [];

    try {
      final interfaces = await NetworkInterface.list(
        type: InternetAddressType.IPv4,
      );

      for (final interface in interfaces) {
        for (final addr in interface.addresses) {
          if (!addr.address.startsWith('169.254')) {
            addresses.add(addr.address);
          }
        }
      }

      // 优先返回局域网地址（192.168.x.x 或 10.x.x.x）
      addresses.sort((a, b) {
        final isPrivateA = a.startsWith('192.168.') || a.startsWith('10.');
        final isPrivateB = b.startsWith('192.168.') || b.startsWith('10.');

        if (isPrivateA && !isPrivateB) return -1;
        if (!isPrivateA && isPrivateB) return 1;
        return 0;
      });
    } catch (e) {
      AppLogger.instance.debug('[WebServerService] 获取本地IP失败: $e');
    }

    return addresses;
  }

  /// 释放资源
  Future<void> dispose() async {
    await stopServer();
  }
}
