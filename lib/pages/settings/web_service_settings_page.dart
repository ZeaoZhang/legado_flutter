import 'package:flutter/cupertino.dart';
import 'package:legado_ios/pages/settings/widgets/setting_save_feedback.dart';
import 'package:legado_ios/pages/settings/widgets/settings_content_sliver.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';
import 'package:qr_flutter/qr_flutter.dart';
import 'package:url_launcher/url_launcher.dart';
import 'package:legado_ios/apis/web/web_server_config.dart';
import 'package:legado_ios/apis/web/web_server_service.dart';
import 'package:legado_ios/pages/settings/widgets/setting_confirm_dialog.dart';
import 'package:legado_ios/pages/settings/widgets/setting_row_icon.dart';
import 'package:legado_ios/providers/web_service_provider.dart';
import 'package:legado_ios/providers/settings_provider.dart';
import 'package:legado_ios/pages/settings/widgets/setting_action_tile.dart';
import 'package:legado_ios/pages/settings/widgets/setting_section.dart';
import 'package:legado_ios/pages/settings/widgets/setting_switch.dart';
import 'package:legado_ios/widgets/common/app_color_tokens.dart';
import 'package:legado_ios/widgets/common/ios_style_widgets.dart';

/// Web服务设置页面
class WebServiceSettingsPage extends StatefulWidget {
  const WebServiceSettingsPage({super.key});

  @override
  State<WebServiceSettingsPage> createState() => _WebServiceSettingsPageState();
}

class _WebServiceSettingsPageState extends State<WebServiceSettingsPage> {
  final _config = WebServerConfig();
  bool _ready = false;
  bool _remote = false;
  bool _savingLan = false;
  bool _lanSaveFailed = false;

  Future<void> _setLAN(bool enabled) async {
    if (enabled &&
        !await SettingConfirmDialog.show(
          context,
          title: '允许局域网访问？',
          content: '配对后，浏览器可读写书架和书源。局域网连接未加密，请仅在可信网络使用。关闭服务会使配对失效。',
          confirmText: '允许',
        )) {
      return;
    }
    if (!mounted || _savingLan) return;
    final provider = context.read<WebServiceProvider>();
    if (provider.isLoading) return;
    setState(() => _savingLan = true);
    try {
      if (provider.isRunning) await provider.stopServer();
      if (provider.isRunning) return;
      await _config.setAllowRemoteAccess(enabled);
      _remote = enabled;
      _lanSaveFailed = false;
    } catch (_) {
      _lanSaveFailed = true;
      try {
        // SharedPreferences updates its cache before the platform write.
        await _config.reload();
        _remote = _config.allowRemoteAccess;
      } catch (_) {
        // Retain the last verified value if the store cannot be read either.
      }
    } finally {
      if (mounted) setState(() => _savingLan = false);
    }
  }

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) async {
      if (!mounted) return;
      final provider = context.read<WebServiceProvider>();
      await _config.initialize();
      if (!mounted) return;
      await provider.initialize();
      if (!mounted) return;
      setState(() {
        _remote = _config.allowRemoteAccess;
        _ready = true;
      });
    });
  }

  Future<void> _openExternal(BuildContext context, Uri uri) async {
    try {
      if (await launchUrl(uri, mode: LaunchMode.externalApplication)) return;
    } catch (_) {
      // The platform can throw instead of returning false.
    }
    if (context.mounted) {
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(const SnackBar(content: Text('无法打开浏览器')));
    }
  }

  @override
  Widget build(BuildContext context) {
    final backgroundColor = Theme.of(context).scaffoldBackgroundColor;
    final tokens = AppColorTokens.of(context);
    final configuredPort = context.select<SettingsProvider, int>(
      (provider) => provider.webService.webPort,
    );

    return Scaffold(
      backgroundColor: backgroundColor,
      body: Consumer<WebServiceProvider>(
        builder: (context, webService, child) {
          final canChange = _ready && !_savingLan && !webService.isLoading;
          final browserUri = webService.browserUri();
          final requiresPairing = browserUri.path == '/pair';
          return CustomScrollView(
            slivers: [
              settingsNavigationBar(context, 'Web 服务设置'),
              SettingsContentSliver(
                child: Column(
                  children: [
                    const SizedBox(height: 16),
                    if (webService.error != null) ...[
                      SettingSection(
                        title: '错误提示',
                        children: [
                          IOSListTile(
                            leading: SettingRowIcon(
                              CupertinoIcons.exclamationmark_triangle,
                              color: tokens.error,
                            ),
                            title: '服务错误',
                            subtitle: webService.error,
                            titleColor: tokens.error,
                            showChevron: false,
                          ),
                        ],
                      ),
                      const SizedBox(height: 16),
                    ],
                    SettingSection(
                      title: '服务状态',
                      children: [
                        SettingSwitch(
                          key: const ValueKey('web-service-enabled-switch'),
                          title: '启用 Web 服务',
                          subtitle: webService.isRunning ? '服务已启动' : '服务已停止',
                          leading: SettingRowIcon(
                            CupertinoIcons.power,
                            color: webService.isRunning
                                ? tokens.success
                                : tokens.systemGray,
                          ),
                          value: webService.isRunning,
                          enabled: canChange && !_lanSaveFailed,
                          onChanged: (bool value) async {
                            await webService.toggleServer(
                              port: context
                                  .read<SettingsProvider>()
                                  .webService
                                  .webPort,
                            );
                          },
                        ),
                        if (webService.isLoading)
                          const IOSListTile(
                            leading: SizedBox(
                              width: 30,
                              height: 30,
                              child: CupertinoActivityIndicator(),
                            ),
                            title: '正在更新服务状态...',
                            showChevron: false,
                          ),
                      ],
                    ),
                    const SizedBox(height: 16),
                    SettingSection(
                      title: '服务配置',
                      children: [
                        SettingSwitch(
                          title: '允许局域网访问',
                          subtitle: _remote ? '启动后扫码配对，关闭服务即撤销' : '仅本机可访问',
                          value: _remote,
                          enabled: canChange,
                          onChanged: _setLAN,
                        ),
                        if (_lanSaveFailed)
                          const IOSListTile(
                            title: '无法保存局域网设置，Web 服务保持停止。请重试。',
                            showChevron: false,
                          ),
                        SettingActionTile(
                          key: const ValueKey('web-service-port-tile'),
                          title: '服务端口',
                          subtitle: webService.isRunning
                              ? webService.port == configuredPort
                                    ? '当前使用 ${webService.port}'
                                    : '当前使用 ${webService.port}，下次启动使用 $configuredPort'
                              : '下次启动使用 $configuredPort',
                          leading: const SettingRowIcon(CupertinoIcons.number),
                          onTap: canChange
                              ? () => _showPortDialog(context)
                              : null,
                        ),
                      ],
                    ),
                    if (webService.isRunning) ...[
                      const SizedBox(height: 16),
                      SettingSection(
                        title: '访问地址',
                        children: [
                          IOSListTile(
                            leading: const SettingRowIcon(CupertinoIcons.link),
                            title: '浏览器地址',
                            subtitle: requiresPairing
                                ? '${webService.fullAddress} · 打开或复制配对链接'
                                : webService.fullAddress,
                            trailing: CupertinoButton(
                              padding: EdgeInsets.zero,
                              minimumSize: const Size(44, 44),
                              onPressed: () {
                                Clipboard.setData(
                                  ClipboardData(text: browserUri.toString()),
                                );
                                ScaffoldMessenger.of(context).showSnackBar(
                                  const SnackBar(content: Text('已复制到剪贴板')),
                                );
                              },
                              child: Icon(
                                CupertinoIcons.doc_on_doc,
                                size: 20,
                                color: tokens.primary,
                                semanticLabel: '复制浏览器地址',
                              ),
                            ),
                            onTap: () => _openExternal(context, browserUri),
                            showChevron: false,
                          ),
                        ],
                      ),
                      if (requiresPairing)
                        _buildQrCodeSection(context, browserUri.toString()),
                      const SizedBox(height: 8),
                      SettingSection(
                        title: '可访问模块',
                        children: [
                          _buildModuleTile(
                            context,
                            title: '书架 Web',
                            webService: webService,
                            module: WebModule.shelf,
                            icon: CupertinoIcons.square_grid_2x2,
                          ),
                          _buildModuleTile(
                            context,
                            title: '阅读界面',
                            webService: webService,
                            module: WebModule.reader,
                            icon: CupertinoIcons.book,
                          ),
                          _buildModuleTile(
                            context,
                            title: '书源管理',
                            webService: webService,
                            module: WebModule.bookSource,
                            icon: CupertinoIcons.globe,
                          ),
                          _buildModuleTile(
                            context,
                            title: 'RSS 源管理',
                            webService: webService,
                            module: WebModule.rssSource,
                            icon: CupertinoIcons.antenna_radiowaves_left_right,
                          ),
                        ],
                      ),
                    ],
                    const SizedBox(height: 16),
                    Consumer<SettingsProvider>(
                      builder: (context, settingsProvider, _) {
                        final settings = settingsProvider.webService;
                        return SettingSection(
                          title: '高级选项',
                          children: [
                            SettingSwitch(
                              key: const ValueKey(
                                'web-service-auto-start-switch',
                              ),
                              title: '随应用自动启动',
                              subtitle: '打开应用时自动启动 Web 服务',
                              leading: const SettingRowIcon(
                                CupertinoIcons.arrow_clockwise_circle,
                              ),
                              value: settings.autoStart,
                              onChanged: (value) async {
                                await saveSettingResult(
                                  context,
                                  settingsProvider.updateWebServiceResult(
                                    (latest) =>
                                        latest.copyWith(autoStart: value),
                                  ),
                                  label: '自动启动设置',
                                );
                              },
                            ),
                          ],
                        );
                      },
                    ),
                    const SizedBox(height: 16),
                    SettingSection(
                      title: '说明',
                      children: [
                        IOSListTile(
                          leading: const SettingRowIcon(
                            CupertinoIcons.info_circle,
                          ),
                          title: '使用说明',
                          subtitle: '默认仅本机可访问。切换局域网访问会先停止服务，重新启动后生效。',
                          showChevron: false,
                        ),
                        IOSListTile(
                          leading: SettingRowIcon(CupertinoIcons.lock_shield),
                          title: '安全提示',
                          subtitle:
                              '扫码或复制的配对链接允许访问本次会话的书库，请勿转发。仅在可信网络使用，结束后请关闭服务。',
                          showChevron: false,
                        ),
                      ],
                    ),
                    const SizedBox(height: 32),
                  ],
                ),
              ),
            ],
          );
        },
      ),
    );
  }

  Widget _buildModuleTile(
    BuildContext context, {
    required String title,
    required WebServiceProvider webService,
    required WebModule module,
    required IconData icon,
  }) {
    final tokens = AppColorTokens.of(context);
    final uri = webService.browserUri(module: module);
    final url = Uri.parse(webService.fullAddress).resolve(module.destination);

    return SettingActionTile(
      leading: SettingRowIcon(icon),
      title: title,
      subtitle: url.toString(),
      showChevron: false,
      trailing: CupertinoButton(
        padding: EdgeInsets.zero,
        minimumSize: const Size(44, 44),
        onPressed: () {
          Clipboard.setData(ClipboardData(text: uri.toString()));
          ScaffoldMessenger.of(
            context,
          ).showSnackBar(const SnackBar(content: Text('已复制到剪贴板')));
        },
        child: Icon(
          CupertinoIcons.doc_on_doc,
          size: 20,
          color: tokens.primary,
          semanticLabel: '复制$title地址',
        ),
      ),
      onTap: () => _openExternal(context, uri),
    );
  }

  /// 构建 QR 码显示区域
  Widget _buildQrCodeSection(BuildContext context, String address) {
    final tokens = AppColorTokens.of(context);

    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
      child: Container(
        width: double.infinity,
        padding: const EdgeInsets.all(16),
        decoration: BoxDecoration(
          color: tokens.cardBackground,
          borderRadius: BorderRadius.circular(10),
        ),
        child: Column(
          children: [
            Text(
              '扫描二维码访问',
              style: Theme.of(
                context,
              ).textTheme.bodyLarge?.copyWith(fontWeight: FontWeight.w500),
            ),
            const SizedBox(height: 12),
            CupertinoButton(
              padding: EdgeInsets.zero,
              onPressed: () => _showQrCodeDialog(context, address),
              child: DecoratedBox(
                decoration: BoxDecoration(
                  color: Colors.white,
                  borderRadius: BorderRadius.circular(8),
                ),
                child: Padding(
                  padding: const EdgeInsets.all(10),
                  child: QrImageView(
                    data: address,
                    semanticsLabel: '放大配对二维码',
                    version: QrVersions.auto,
                    size: 180,
                    backgroundColor: Colors.white,
                    errorCorrectionLevel: QrErrorCorrectLevel.M,
                  ),
                ),
              ),
            ),
            const SizedBox(height: 8),
            Text(
              '点击放大',
              style: Theme.of(
                context,
              ).textTheme.bodySmall?.copyWith(color: tokens.subtitleText),
            ),
          ],
        ),
      ),
    );
  }

  /// 显示 QR 码放大对话框
  void _showQrCodeDialog(BuildContext context, String address) {
    showDialog(
      context: context,
      builder: (context) {
        final qrSize = (MediaQuery.sizeOf(context).shortestSide * 0.64).clamp(
          180.0,
          280.0,
        );
        return Dialog(
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(16),
          ),
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(24),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                const Text(
                  '扫描二维码访问',
                  style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold),
                ),
                const SizedBox(height: 16),
                QrImageView(
                  data: address,
                  version: QrVersions.auto,
                  size: qrSize,
                  backgroundColor: Colors.white,
                  errorCorrectionLevel: QrErrorCorrectLevel.H,
                ),
                const SizedBox(height: 16),
                Text(
                  address,
                  style: Theme.of(context).textTheme.bodyMedium,
                  textAlign: TextAlign.center,
                ),
                const SizedBox(height: 16),
                Wrap(
                  alignment: WrapAlignment.center,
                  spacing: 12,
                  runSpacing: 8,
                  children: [
                    TextButton.icon(
                      onPressed: () {
                        Clipboard.setData(ClipboardData(text: address));
                        ScaffoldMessenger.of(context).showSnackBar(
                          const SnackBar(content: Text('已复制到剪贴板')),
                        );
                      },
                      icon: const Icon(Icons.content_copy),
                      label: const Text('复制'),
                    ),
                    TextButton.icon(
                      onPressed: () => Navigator.pop(context),
                      icon: const Icon(Icons.close),
                      label: const Text('关闭'),
                    ),
                  ],
                ),
              ],
            ),
          ),
        );
      },
    );
  }

  Future<void> _showPortDialog(BuildContext context) async {
    final service = context.read<WebServiceProvider>();
    final settings = context.read<SettingsProvider>();
    final initial = settings.webService.webPort;
    var input = initial.toString();
    var saving = false;
    String? error;
    await showDialog<void>(
      context: context,
      barrierDismissible: false,
      builder: (dialogContext) => StatefulBuilder(
        builder: (context, refresh) {
          Future<void> save() async {
            if (saving) return;
            final port = int.tryParse(input.trim());
            if (port == null || port < 1024 || port > 65535) {
              refresh(() => error = '端口号必须在 1024-65535 之间');
              return;
            }

            refresh(() {
              saving = true;
              error = null;
            });
            final saved =
                port == initial ||
                await settings.updateWebService(
                  (latest) => latest.copyWith(webPort: port),
                );
            if (!context.mounted) return;
            if (!saved) {
              refresh(() {
                saving = false;
                error = settings.lastSaveMayHaveChanged
                    ? '端口保存状态未确认，请重试'
                    : '端口未保存，请重试';
              });
              return;
            }
            final restart = service.isRunning && service.port != port;
            if (restart) await service.updatePort(port);
            if (!context.mounted) return;
            Navigator.pop(dialogContext);
            if (!mounted) return;
            final failed =
                restart && (!service.isRunning || service.port != port);
            final message = failed
                ? '配置已保存，Web 服务未能切换端口，请检查端口占用'
                : restart
                ? 'Web 服务已切换到端口 $port'
                : '已保存端口 $port';
            ScaffoldMessenger.of(
              this.context,
            ).showSnackBar(SnackBar(content: Text(message)));
          }

          return PopScope(
            canPop: !saving,
            child: AlertDialog(
              title: const Text('设置端口'),
              content: TextFormField(
                initialValue: initial.toString(),
                enabled: !saving,
                onChanged: (value) => input = value,
                onFieldSubmitted: (_) => save(),
                keyboardType: TextInputType.number,
                decoration: InputDecoration(
                  labelText: '端口号',
                  hintText: '1024-65535',
                  errorText: error,
                ),
              ),
              actions: [
                TextButton(
                  onPressed: saving ? null : () => Navigator.pop(context),
                  child: const Text('取消'),
                ),
                TextButton(
                  onPressed: saving ? null : save,
                  child: const Text('确定'),
                ),
              ],
            ),
          );
        },
      ),
    );
  }
}
