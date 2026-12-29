import 'dart:async';

import 'package:connectivity_plus/connectivity_plus.dart';
import 'package:dio/dio.dart';
import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'package:legado_ios/apis/network/http_client.dart' as network;
import 'package:legado_ios/models/settings/network_settings.dart';
import 'package:legado_ios/pages/settings/widgets/setting_row_icon.dart';
import 'package:legado_ios/pages/settings/widgets/settings_content_sliver.dart';
import 'package:legado_ios/providers/settings_provider.dart';
import 'package:legado_ios/repositories/book_source_repository.dart';
import 'package:legado_ios/pages/settings/widgets/setting_section.dart';
import 'package:legado_ios/pages/settings/widgets/setting_switch.dart';
import 'package:legado_ios/pages/settings/widgets/setting_text_field.dart';
import 'package:legado_ios/pages/settings/widgets/setting_action_tile.dart';

/// 网络设置页面
/// iOS 原生风格设计
class NetworkSettingsScreen extends StatefulWidget {
  final Dio? dio;
  final Future<List<ConnectivityResult>> Function()? checkConnectivity;
  final BookSourceRepository? bookSourceRepository;

  const NetworkSettingsScreen({
    super.key,
    this.dio,
    this.checkConnectivity,
    this.bookSourceRepository,
  });

  @override
  State<NetworkSettingsScreen> createState() => _NetworkSettingsScreenState();
}

class _NetworkSettingsScreenState extends State<NetworkSettingsScreen> {
  Dio? _localDio;
  Dio get _dio => widget.dio ?? (_localDio ??= Dio());

  @override
  void dispose() {
    _localDio?.close(force: true);
    super.dispose();
  }

  Future<List<ConnectivityResult>> Function() get _checkConnectivity =>
      widget.checkConnectivity ?? Connectivity().checkConnectivity;

  BookSourceRepository get _bookSourceRepo =>
      widget.bookSourceRepository ?? BookSourceRepository();

  Future<void> _saveNetwork(
    NetworkSettings Function(NetworkSettings) update,
  ) async {
    final settings = context.read<SettingsProvider>();
    final saved = await settings.updateNetwork(update);
    if (saved || !mounted) return;
    final message = settings.lastSaveMayHaveChanged
        ? '网络设置保存状态未确认，请重新打开应用检查'
        : '网络设置未保存，请重试';
    ScaffoldMessenger.of(
      context,
    ).showSnackBar(SnackBar(content: Text(message)));
  }

  @override
  Widget build(BuildContext context) {
    final backgroundColor = Theme.of(context).scaffoldBackgroundColor;

    return Scaffold(
      backgroundColor: backgroundColor,
      body: CustomScrollView(
        slivers: [
          settingsNavigationBar(context, '网络设置'),
          // 内容
          SettingsContentSliver(
            child: Consumer<SettingsProvider>(
              builder: (context, settingsProvider, child) {
                final networkSettings = settingsProvider.network;

                return Column(
                  children: [
                    const SizedBox(height: 16),
                    // 基础网络设置
                    SettingSection(
                      title: '基础设置',
                      children: [
                        SettingTextField(
                          title: 'User-Agent',
                          subtitle:
                              networkSettings.effectiveUserAgent ==
                                  const NetworkSettings().userAgent
                              ? '默认浏览器标识'
                              : '自定义浏览器标识',
                          leading: const SettingRowIcon(CupertinoIcons.globe),
                          value: networkSettings.userAgent,
                          hint: '留空使用默认标识',
                          maxLines: 4,
                          keyboardType: TextInputType.url,
                          validator: (input) {
                            if (input != null &&
                                (input.length > 2048 ||
                                    input.contains(RegExp(r'[\r\n]')))) {
                              return '请输入一行不超过 2048 个字符的标识';
                            }
                            return null;
                          },
                          onChanged: (value) {
                            _saveNetwork(
                              (latest) =>
                                  latest.copyWith(userAgent: value.trim()),
                            );
                          },
                        ),
                        SettingSwitch(
                          title: '书源使用 WebView',
                          subtitle: '在网页中加载书源，可能增加耗电量',
                          leading: const SettingRowIcon(
                            CupertinoIcons.desktopcomputer,
                          ),
                          value: networkSettings.forceWebView,
                          onChanged: (value) {
                            _saveNetwork(
                              (latest) => latest.copyWith(forceWebView: value),
                            );
                          },
                        ),
                      ],
                    ),
                    const SizedBox(height: 16),

                    // 网络诊断
                    SettingSection(
                      title: '网络诊断',
                      children: [
                        SettingActionTile(
                          title: '网络连接测试',
                          subtitle: '测试当前网络连接状态',
                          leading: const SettingRowIcon(CupertinoIcons.wifi),
                          onTap: () => _testNetworkConnection(context),
                        ),
                        SettingActionTile(
                          title: '书源连接测试',
                          subtitle: '测试书源服务器的可访问性',
                          leading: const SettingRowIcon(CupertinoIcons.book),
                          onTap: () => _testBookSourceConnection(context),
                        ),
                      ],
                    ),
                    const SizedBox(height: 32),
                  ],
                );
              },
            ),
          ),
        ],
      ),
    );
  }

  /// 网络连接测试
  void _testNetworkConnection(BuildContext ctx) {
    showCupertinoDialog(
      context: ctx,
      barrierDismissible: false,
      builder: (_) => const CupertinoAlertDialog(
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            CupertinoActivityIndicator(radius: 14),
            SizedBox(height: 16),
            Text('正在测试网络连接...'),
          ],
        ),
      ),
    );

    unawaited(_performNetworkTest(ctx));
  }

  Future<void> _performNetworkTest(BuildContext ctx) async {
    final agent = ctx.read<SettingsProvider>().network.effectiveUserAgent;
    final stopwatch = Stopwatch()..start();
    String networkStatus = '未连接';
    String connType = '未知';
    String httpStatus = '失败';
    String elapsed = '0';

    try {
      final results = await _checkConnectivity();
      final primary = results.isNotEmpty
          ? results.first
          : ConnectivityResult.none;
      if (primary != ConnectivityResult.none) {
        networkStatus = '已连接';
      }
      connType = primary.name;

      final response = await _dio.get(
        'https://www.baidu.com',
        options: Options(
          headers: {'User-Agent': agent},
          connectTimeout: const Duration(seconds: 5),
          receiveTimeout: const Duration(seconds: 5),
        ),
      );
      httpStatus = '${response.statusCode}';
    } on DioException {
      httpStatus = '失败';
    } catch (_) {
      networkStatus = '未连接';
      connType = '未知';
      httpStatus = '失败';
    } finally {
      stopwatch.stop();
      elapsed = '${stopwatch.elapsedMilliseconds}';
    }

    if (!ctx.mounted) return;
    Navigator.of(ctx).pop();
    showCupertinoDialog(
      context: ctx,
      builder: (_) => CupertinoAlertDialog(
        title: const Text('网络测试结果'),
        content: Padding(
          padding: const EdgeInsets.only(top: 16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text('网络状态: $networkStatus'),
              const SizedBox(height: 4),
              Text('连接类型: $connType'),
              const SizedBox(height: 4),
              Text('HTTP状态: $httpStatus'),
              const SizedBox(height: 4),
              Text('耗时: ${elapsed}ms'),
            ],
          ),
        ),
        actions: [
          CupertinoDialogAction(
            onPressed: () => Navigator.of(ctx).pop(),
            child: const Text('关闭'),
          ),
        ],
      ),
    );
  }

  /// 书源连接测试
  void _testBookSourceConnection(BuildContext ctx) {
    showCupertinoDialog(
      context: ctx,
      barrierDismissible: false,
      builder: (_) => const CupertinoAlertDialog(
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            CupertinoActivityIndicator(radius: 14),
            SizedBox(height: 16),
            Text('正在测试书源连接...'),
          ],
        ),
      ),
    );

    unawaited(_performBookSourceTest(ctx));
  }

  Future<void> _performBookSourceTest(BuildContext ctx) async {
    final agent = ctx.read<SettingsProvider>().network.effectiveUserAgent;
    String? sourceName;
    String? urlHost;
    bool viaProxy = false;
    String result = '失败';
    String elapsed = '0';

    try {
      final sources = await _bookSourceRepo.getEnabledBookSources();
      if (sources.isEmpty) {
        result = '无启用的书源';
      } else {
        final source = sources.firstWhere(
          (s) => s.bookSourceUrl.isNotEmpty,
          orElse: () => sources.first,
        );
        sourceName = source.bookSourceName;
        final url = source.bookSourceUrl;
        urlHost = Uri.tryParse(url)?.host;
        viaProxy = source.useProxy;

        Future<Response> probe(String method) {
          const timeout = Duration(seconds: 5);
          final headers = {'User-Agent': agent};
          if (viaProxy) {
            return network.HttpClient().request(
              url: url,
              method: method,
              headers: headers,
              enableProxy: true,
              sendStoredCookies: false,
              timeout: timeout,
            );
          }
          return _dio.request(
            url,
            options: Options(
              method: method,
              headers: headers,
              connectTimeout: timeout,
              receiveTimeout: timeout,
              validateStatus: (s) => s != null && s < 500,
            ),
          );
        }

        final stopwatch = Stopwatch()..start();
        Response response;
        try {
          response = await probe('HEAD');
          if (response.statusCode == 405) {
            response = await probe('GET');
          }
        } finally {
          stopwatch.stop();
          elapsed = '${stopwatch.elapsedMilliseconds}';
        }
        result = '${response.statusCode}';
      }
    } on DioException catch (e) {
      result = e.response != null ? '${e.response!.statusCode}' : '错误';
    } on StateError {
      result = viaProxy ? '无可用代理，请检查代理设置' : '错误';
    } catch (_) {
      result = '错误';
    }

    if (!ctx.mounted) return;
    Navigator.of(ctx).pop();
    showCupertinoDialog(
      context: ctx,
      builder: (_) => CupertinoAlertDialog(
        title: const Text('书源连接测试结果'),
        content: Padding(
          padding: const EdgeInsets.only(top: 16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              if (sourceName != null) ...[
                Text('书源名称: $sourceName'),
                const SizedBox(height: 4),
              ],
              if (urlHost != null) ...[
                Text('书源地址: $urlHost'),
                const SizedBox(height: 4),
              ],
              if (viaProxy) const Text('连接方式: 书源代理'),
              Text('HTTP状态: $result'),
              const SizedBox(height: 4),
              Text('耗时: ${elapsed}ms'),
            ],
          ),
        ),
        actions: [
          CupertinoDialogAction(
            onPressed: () => Navigator.of(ctx).pop(),
            child: const Text('关闭'),
          ),
        ],
      ),
    );
  }
}
