import 'dart:async';

import 'package:connectivity_plus/connectivity_plus.dart';
import 'package:dio/dio.dart';
import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:provider/provider.dart';
import 'package:legado_ios/pages/settings/widgets/setting_row_icon.dart';
import 'package:legado_ios/pages/settings/widgets/settings_content_sliver.dart';
import 'package:legado_ios/providers/settings_provider.dart';
import 'package:legado_ios/providers/web_service_provider.dart';
import 'package:legado_ios/repositories/book_source_repository.dart';
import 'package:legado_ios/pages/settings/widgets/setting_section.dart';
import 'package:legado_ios/pages/settings/widgets/setting_switch.dart';
import 'package:legado_ios/pages/settings/widgets/setting_text_field.dart';
import 'package:legado_ios/pages/settings/widgets/setting_action_tile.dart';
import 'package:legado_ios/utils/app_router.dart';
import 'package:legado_ios/widgets/common/app_color_tokens.dart';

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
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      context.read<WebServiceProvider>().initialize();
    });
  }

  Dio get _dio => widget.dio ?? Dio();

  Future<List<ConnectivityResult>> Function() get _checkConnectivity =>
      widget.checkConnectivity ?? Connectivity().checkConnectivity;

  BookSourceRepository get _bookSourceRepo =>
      widget.bookSourceRepository ?? BookSourceRepository();

  @override
  Widget build(BuildContext context) {
    final backgroundColor = Theme.of(context).scaffoldBackgroundColor;
    final tokens = AppColorTokens.of(context);

    return Scaffold(
      backgroundColor: backgroundColor,
      body: CustomScrollView(
        slivers: [
          // iOS 风格导航栏
          CupertinoSliverNavigationBar(
            largeTitle: const Text('网络设置'),
            backgroundColor: backgroundColor,
            border: null,
            leading: CupertinoButton(
              padding: EdgeInsets.zero,
              onPressed: () {
                if (context.canPop()) {
                  context.pop();
                }
              },
              child: const Icon(CupertinoIcons.back, semanticLabel: '返回'),
            ),
          ),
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
                          subtitle: '自定义浏览器标识',
                          leading: const SettingRowIcon(CupertinoIcons.globe),
                          value: networkSettings.userAgent,
                          hint: '留空使用默认User-Agent',
                          onChanged: (value) {
                            settingsProvider.updateNetwork(
                              (latest) => latest.copyWith(userAgent: value),
                            );
                          },
                        ),
                        SettingSwitch(
                          title: '使用Cronet',
                          subtitle: '使用Cronet网络库提升性能（实验性）',
                          leading: const SettingRowIcon(
                            CupertinoIcons.speedometer,
                          ),
                          value: networkSettings.useCronet,
                          onChanged: (value) {
                            settingsProvider.updateNetwork(
                              (latest) => latest.copyWith(useCronet: value),
                            );
                          },
                        ),
                        SettingSwitch(
                          title: '强制书源使用WebView',
                          subtitle: '启用后书源相关请求优先走WebView（更抗反爬，但更耗资源）',
                          leading: const SettingRowIcon(
                            CupertinoIcons.desktopcomputer,
                          ),
                          value: networkSettings.forceWebView,
                          onChanged: (value) {
                            settingsProvider.updateNetwork(
                              (latest) => latest.copyWith(forceWebView: value),
                            );
                          },
                        ),
                      ],
                    ),
                    const SizedBox(height: 16),

                    // Web服务器设置（统一入口，避免与“Web服务”页面重复配置）
                    Consumer<WebServiceProvider>(
                      builder: (context, webService, child) {
                        final status = webService.isRunning
                            ? '服务已启动 - ${webService.fullAddress}'
                            : '未启动';
                        return SettingSection(
                          title: 'WEB服务器',
                          children: [
                            SettingActionTile(
                              title: 'Web服务设置',
                              subtitle: status,
                              leading: SettingRowIcon(
                                webService.isRunning
                                    ? CupertinoIcons.cloud
                                    : CupertinoIcons.cloud_bolt,
                                color: webService.isRunning
                                    ? tokens.success
                                    : tokens.systemGray,
                              ),
                              onTap: () => context.goToWebServiceSettings(),
                            ),
                          ],
                        );
                      },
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
    String? sourceName;
    String? urlHost;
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
        urlHost = Uri.tryParse(url)?.host ?? url;

        final stopwatch = Stopwatch()..start();
        Response response;
        try {
          response = await _dio.head(
            url,
            options: Options(
              connectTimeout: const Duration(seconds: 5),
              receiveTimeout: const Duration(seconds: 5),
              validateStatus: (s) => s != null && s < 500,
            ),
          );
          if (response.statusCode == 405) {
            response = await _dio.get(
              url,
              options: Options(
                connectTimeout: const Duration(seconds: 5),
                receiveTimeout: const Duration(seconds: 5),
              ),
            );
          }
        } finally {
          stopwatch.stop();
          elapsed = '${stopwatch.elapsedMilliseconds}';
        }
        result = '${response.statusCode}';
      }
    } on DioException catch (e) {
      result = e.response != null ? '${e.response!.statusCode}' : '错误';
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
