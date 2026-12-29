import 'package:flutter/cupertino.dart';
import 'package:legado_ios/pages/settings/widgets/settings_content_sliver.dart';
import 'package:flutter/material.dart';
import 'package:legado_ios/ui/components/app_status_panel.dart';
import 'package:legado_ios/widgets/common/ios_style_widgets.dart';
import 'package:provider/provider.dart';
import 'package:uuid/uuid.dart';
import 'package:legado_ios/pages/settings/widgets/setting_row_icon.dart';
import 'package:legado_ios/providers/proxy_provider.dart' as proxy;
import 'package:legado_ios/apis/network/proxy_config.dart';
import 'package:legado_ios/apis/network/proxy_transport.dart';
import 'package:legado_ios/pages/settings/widgets/setting_section.dart';
import 'package:legado_ios/pages/settings/widgets/setting_action_tile.dart';
import 'package:legado_ios/pages/settings/widgets/setting_switch.dart';
import 'package:legado_ios/widgets/common/app_color_tokens.dart';
import 'package:legado_ios/widgets/common/confirm_discard.dart';

/// 代理设置页面
/// iOS 原生风格设计
class ProxySettingsPage extends StatefulWidget {
  const ProxySettingsPage({super.key});

  @override
  State<ProxySettingsPage> createState() => _ProxySettingsPageState();
}

class _ProxySettingsPageState extends State<ProxySettingsPage> {
  bool _checking = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) context.read<proxy.ProxyProvider>().initialize();
    });
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final backgroundColor = Theme.of(context).scaffoldBackgroundColor;
    final tokens = AppColorTokens.of(context);

    return Scaffold(
      backgroundColor: backgroundColor,
      body: Consumer<proxy.ProxyProvider>(
        builder: (context, proxyProvider, child) {
          final showList =
              !proxyProvider.isLoading &&
              !proxyProvider.loadFailed &&
              proxyProvider.proxies.isNotEmpty;
          final content = _buildContent(proxyProvider, isDark, tokens);
          return CustomScrollView(
            slivers: [
              settingsNavigationBar(
                context,
                '代理设置',
                trailing: !showList
                    ? null
                    : CupertinoButton(
                        padding: EdgeInsets.zero,
                        onPressed: () => _showAddProxyDialog(),
                        child: const Icon(
                          CupertinoIcons.add,
                          semanticLabel: '添加代理',
                        ),
                      ),
              ),
              if (showList)
                SettingsContentSliver(child: content)
              else
                SliverFillRemaining(
                  child: SafeArea(top: false, child: content),
                ),
            ],
          );
        },
      ),
    );
  }

  Widget _buildContent(
    proxy.ProxyProvider proxyProvider,
    bool isDark,
    AppColorTokens tokens,
  ) {
    if (proxyProvider.isLoading) {
      return const Center(child: CupertinoActivityIndicator(radius: 14));
    }

    if (proxyProvider.loadFailed) {
      return AppStatusPanel(
        icon: CupertinoIcons.exclamationmark_circle,
        title: '无法加载代理配置',
        message: proxyProvider.error,
        children: [
          const SizedBox(height: 16),
          OutlinedButton(
            onPressed: proxyProvider.initialize,
            child: const Text('重试'),
          ),
        ],
      );
    }

    final proxies = proxyProvider.proxies;
    if (proxies.isEmpty) {
      return AppStatusPanel(
        icon: CupertinoIcons.globe,
        title: '暂无代理配置',
        message: '添加代理后，在需要使用的书源编辑页打开“启用代理”。',
        children: [
          const SizedBox(height: 16),
          FilledButton.icon(
            onPressed: _showAddProxyDialog,
            icon: const Icon(CupertinoIcons.add),
            label: const Text('添加代理'),
          ),
        ],
      );
    }

    return Column(
      children: [
        const SizedBox(height: 16),
        _buildProxyList(proxies, proxyProvider, isDark, tokens),
        const SizedBox(height: 16),
        _buildStatisticsSection(proxyProvider.statistics, tokens),
        const SizedBox(height: 16),
        _buildActionsSection(proxyProvider, tokens),
        const SizedBox(height: 32),
      ],
    );
  }

  Widget _buildStatisticsSection(
    Map<String, dynamic> stats,
    AppColorTokens tokens,
  ) {
    Widget metric(IconData icon, String label, String value, {Color? color}) =>
        IOSListTile(
          leading: SettingRowIcon(icon, color: color),
          title: label,
          trailing: Text(value, style: TextStyle(color: tokens.subtitleText)),
        );
    return SettingSection(
      title: '代理统计',
      children: [
        metric(CupertinoIcons.globe, '代理总数', '${stats['total']}'),
        if (stats['unchecked'] > 0)
          metric(CupertinoIcons.clock, '未检查', '${stats['unchecked']}'),
        metric(CupertinoIcons.checkmark_circle, '健康代理', '${stats['healthy']}'),
        metric(
          CupertinoIcons.xmark_circle,
          '不健康代理',
          '${stats['unhealthy']}',
          color: tokens.error,
        ),
        if (stats['averageResponseTime'] > 0)
          metric(
            CupertinoIcons.speedometer,
            '平均响应时间',
            '${stats['averageResponseTime']} ms',
          ),
      ],
    );
  }

  /// 构建操作按钮区域
  Widget _buildActionsSection(
    proxy.ProxyProvider provider,
    AppColorTokens tokens,
  ) {
    return SettingSection(
      title: '操作',
      children: [
        SettingActionTile(
          title: _checking ? '正在检查…' : '健康检查',
          showChevron: false,
          subtitle: '通过已启用的代理访问 www.baidu.com',
          leading: const SettingRowIcon(CupertinoIcons.arrow_2_circlepath),
          onTap: () => _runHealthCheck(provider),
        ),
        SettingActionTile(
          title: '清空所有代理',
          showChevron: false,
          subtitle: '删除所有代理配置',
          leading: SettingRowIcon(CupertinoIcons.trash, color: tokens.error),
          onTap: () => _confirmClearAll(provider),
        ),
      ],
    );
  }

  /// 构建代理列表
  Widget _buildProxyList(
    List<ProxyConfig> proxies,
    proxy.ProxyProvider provider,
    bool isDark,
    AppColorTokens tokens,
  ) {
    return SettingSection(
      title: '代理列表',
      children: proxies.map((proxyConfig) {
        return _buildProxyTile(proxyConfig, provider, isDark, tokens);
      }).toList(),
    );
  }

  /// 构建单个代理条目
  Widget _buildProxyTile(
    ProxyConfig proxyConfig,
    proxy.ProxyProvider provider,
    bool isDark,
    AppColorTokens tokens,
  ) {
    final health = provider.getProxyHealth(proxyConfig.id);
    final checked =
        health != null && (health.successCount + health.totalFailureCount > 0);
    final statusColor = !proxyConfig.enabled || !checked
        ? tokens.systemGray
        : health.failureCount > 0
        ? tokens.error
        : tokens.success;

    return GestureDetector(
      onTap: () => _showEditProxyDialog(proxyConfig),
      onLongPress: () => _showProxyActionSheet(proxyConfig, provider),
      child: Container(
        padding: const EdgeInsets.symmetric(vertical: 12),
        child: Row(
          children: [
            // 状态图标
            Container(
              width: 28,
              height: 28,
              decoration: BoxDecoration(
                color: statusColor.withValues(alpha: 0.15),
                borderRadius: BorderRadius.circular(10),
              ),
              child: Icon(
                _getProxyIcon(proxyConfig.type),
                color: statusColor,
                size: 22,
              ),
            ),
            const SizedBox(width: 12),
            // 信息
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    '${proxyConfig.host}:${proxyConfig.port}',
                    style: TextStyle(
                      fontSize: 16,
                      fontWeight: FontWeight.w500,
                      color: proxyConfig.enabled
                          ? (isDark ? Colors.white : Colors.black)
                          : tokens.systemGray,
                      decoration: proxyConfig.enabled
                          ? null
                          : TextDecoration.lineThrough,
                    ),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    _getProxySubtitle(proxyConfig, health),
                    style: TextStyle(fontSize: 13, color: tokens.systemGray),
                  ),
                ],
              ),
            ),
            // 开关
            Semantics(
              label: '启用代理 ${proxyConfig.host}:${proxyConfig.port}',
              child: CupertinoSwitch(
                value: proxyConfig.enabled,
                activeTrackColor: tokens.success,
                onChanged: (value) async {
                  final saved = await provider.updateProxy(
                    proxyConfig.copyWith(enabled: value),
                  );
                  if (!saved && mounted) _showToast('代理配置未保存，请重试');
                },
              ),
            ),
          ],
        ),
      ),
    );
  }

  /// 获取代理类型图标
  IconData _getProxyIcon(ProxyType type) {
    switch (type) {
      case ProxyType.http:
        return CupertinoIcons.link;
      case ProxyType.https:
        return CupertinoIcons.lock;
      case ProxyType.socks5:
        return CupertinoIcons.shield;
    }
  }

  /// 获取代理副标题
  String _getProxySubtitle(ProxyConfig proxyConfig, ProxyHealth? health) {
    final parts = <String>[];

    parts.add(proxyConfig.type.name.toUpperCase());

    if (proxyConfig.description != null &&
        proxyConfig.description!.isNotEmpty) {
      parts.add(proxyConfig.description!);
    }

    if (!proxyConfig.enabled) {
      parts.add('已停用');
    } else if (health == null ||
        health.successCount + health.totalFailureCount == 0) {
      parts.add('未检查');
    } else if (health.failureCount > 0) {
      parts.add(health.isHealthy ? '上次连接失败' : '暂不可用');
    } else {
      parts.add('连接正常');
      if (health.averageResponseTime != null) {
        parts.add('${health.averageResponseTime} ms');
      }
    }

    return parts.join(' · ');
  }

  /// 显示代理操作菜单
  void _showProxyActionSheet(
    ProxyConfig proxyConfig,
    proxy.ProxyProvider provider,
  ) {
    showCupertinoModalPopup(
      context: context,
      builder: (context) => CupertinoActionSheet(
        title: Text('${proxyConfig.host}:${proxyConfig.port}'),
        actions: [
          CupertinoActionSheetAction(
            onPressed: () {
              Navigator.pop(context);
              _showEditProxyDialog(proxyConfig);
            },
            child: const Text('编辑'),
          ),
          CupertinoActionSheetAction(
            isDestructiveAction: true,
            onPressed: () {
              Navigator.pop(context);
              _confirmDeleteProxy(proxyConfig, provider);
            },
            child: const Text('删除'),
          ),
        ],
        cancelButton: CupertinoActionSheetAction(
          onPressed: () => Navigator.pop(context),
          child: const Text('取消'),
        ),
      ),
    );
  }

  /// 显示添加代理对话框
  void _showAddProxyDialog() => _showEditProxyDialog();

  void _showEditProxyDialog([ProxyConfig? existing]) {
    final provider = context.read<proxy.ProxyProvider>();
    Navigator.of(context).push(
      CupertinoPageRoute<void>(
        builder: (context) => _ProxyEditPage(
          existingProxy: existing,
          onSave: existing == null ? provider.addProxy : provider.updateProxy,
        ),
      ),
    );
  }

  /// 确认删除代理
  void _confirmDeleteProxy(
    ProxyConfig proxyConfig,
    proxy.ProxyProvider provider,
  ) {
    showCupertinoDialog(
      context: context,
      builder: (context) => CupertinoAlertDialog(
        title: const Text('删除代理'),
        content: Text('确定要删除代理 ${proxyConfig.host}:${proxyConfig.port} 吗?'),
        actions: [
          CupertinoDialogAction(
            onPressed: () => Navigator.pop(context),
            child: const Text('取消'),
          ),
          CupertinoDialogAction(
            isDestructiveAction: true,
            onPressed: () async {
              Navigator.pop(context);
              final removed = await provider.removeProxy(proxyConfig.id);
              if (mounted) _showToast(removed ? '代理已删除' : '删除失败，请重试');
            },
            child: const Text('删除'),
          ),
        ],
      ),
    );
  }

  /// 确认清空所有代理
  void _confirmClearAll(proxy.ProxyProvider provider) {
    showCupertinoDialog(
      context: context,
      builder: (context) => CupertinoAlertDialog(
        title: const Text('清空所有代理'),
        content: const Text('确定要删除所有代理配置吗？此操作不可恢复！'),
        actions: [
          CupertinoDialogAction(
            onPressed: () => Navigator.pop(context),
            child: const Text('取消'),
          ),
          CupertinoDialogAction(
            isDestructiveAction: true,
            onPressed: () async {
              Navigator.pop(context);
              final success = await provider.clearAll();
              if (mounted) {
                _showToast(success ? '所有代理已清空' : '清空失败');
              }
            },
            child: const Text('清空'),
          ),
        ],
      ),
    );
  }

  /// 运行健康检查
  Future<void> _runHealthCheck(proxy.ProxyProvider provider) async {
    if (_checking) return;
    if (provider.enabledProxyCount == 0) {
      _showToast('请先启用代理');
      return;
    }
    setState(() => _checking = true);
    await provider.checkAllProxies();
    if (!mounted) return;
    setState(() => _checking = false);
    final failed = provider.proxies
        .where(
          (proxy) =>
              proxy.enabled &&
              (provider.getProxyHealth(proxy.id)?.failureCount ?? 0) > 0,
        )
        .length;
    _showToast(
      provider.error ?? (failed == 0 ? '已启用的代理均可连接' : '$failed 个代理连接失败'),
    );
  }

  void _showToast(String message) {
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(message)));
  }
}

/// 代理编辑页面
/// iOS 原生风格
class _ProxyEditPage extends StatefulWidget {
  final ProxyConfig? existingProxy;
  final Future<bool> Function(ProxyConfig) onSave;

  const _ProxyEditPage({this.existingProxy, required this.onSave});

  @override
  State<_ProxyEditPage> createState() => _ProxyEditPageState();
}

class _ProxyEditPageState extends State<_ProxyEditPage> {
  late TextEditingController _hostController;
  late TextEditingController _portController;
  late TextEditingController _usernameController;
  late TextEditingController _passwordController;
  late TextEditingController _descriptionController;
  late ProxyType _selectedType;
  late bool _enabled;

  bool _saving = false;
  String? _hostError;
  String? _portError;

  bool get _hasChanges {
    final proxy = widget.existingProxy;
    return _hostController.text != (proxy?.host ?? '') ||
        _portController.text != (proxy?.port.toString() ?? '8080') ||
        _usernameController.text != (proxy?.username ?? '') ||
        _passwordController.text != (proxy?.password ?? '') ||
        _descriptionController.text != (proxy?.description ?? '') ||
        _selectedType != (proxy?.type ?? ProxyType.http) ||
        _enabled != (proxy?.enabled ?? true);
  }

  @override
  void initState() {
    super.initState();
    final proxyConfig = widget.existingProxy;

    _hostController = TextEditingController(text: proxyConfig?.host ?? '');
    _portController = TextEditingController(
      text: proxyConfig?.port.toString() ?? '8080',
    );
    _usernameController = TextEditingController(
      text: proxyConfig?.username ?? '',
    );
    _passwordController = TextEditingController(
      text: proxyConfig?.password ?? '',
    );
    _descriptionController = TextEditingController(
      text: proxyConfig?.description ?? '',
    );
    _selectedType = proxyConfig?.type ?? ProxyType.http;
    _enabled = proxyConfig?.enabled ?? true;
  }

  @override
  void dispose() {
    _hostController.dispose();
    _portController.dispose();
    _usernameController.dispose();
    _passwordController.dispose();
    _descriptionController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final backgroundColor = Theme.of(context).scaffoldBackgroundColor;
    final tokens = AppColorTokens.of(context);
    final isEdit = widget.existingProxy != null;

    return PopScope(
      canPop: !_saving && !_hasChanges,
      onPopInvokedWithResult: (didPop, result) async {
        if (!didPop && !_saving) {
          await confirmDiscardAndPop(context, '未保存的代理配置将丢失。');
        }
      },
      child: Scaffold(
        backgroundColor: backgroundColor,
        body: CustomScrollView(
          slivers: [
            // 导航栏
            CupertinoSliverNavigationBar(
              largeTitle: Text(isEdit ? '编辑代理' : '添加代理'),
              backgroundColor: backgroundColor,
              border: null,
              leading: CupertinoButton(
                padding: EdgeInsets.zero,
                onPressed: _saving ? null : () => Navigator.maybePop(context),
                child: const Text('取消'),
              ),
              trailing: CupertinoButton(
                padding: EdgeInsets.zero,
                onPressed: _saving ? null : _handleSave,
                child: const Text(
                  '保存',
                  style: TextStyle(fontWeight: FontWeight.w600),
                ),
              ),
            ),
            // 内容
            SettingsContentSliver(
              child: AbsorbPointer(
                absorbing: _saving,
                child: Column(
                  children: [
                    const SizedBox(height: 16),
                    // 基本信息
                    SettingSection(
                      title: '基本信息',
                      children: [
                        // 代理类型
                        SettingActionTile(
                          title: '代理类型',
                          subtitle: _selectedType.name.toUpperCase(),
                          leading: const SettingRowIcon(
                            CupertinoIcons.arrow_right_arrow_left,
                          ),
                          onTap: _showTypeSelector,
                        ),
                        // 主机地址
                        _buildTextField(
                          label: '主机地址',
                          placeholder: '例如: proxy.example.com',
                          controller: _hostController,
                          error: _hostError,
                          isDark: isDark,
                          tokens: tokens,
                        ),
                        // 端口
                        _buildTextField(
                          label: '端口',
                          placeholder: '1-65535',
                          controller: _portController,
                          keyboardType: TextInputType.number,
                          error: _portError,
                          isDark: isDark,
                          tokens: tokens,
                        ),
                      ],
                    ),
                    const SizedBox(height: 16),
                    // 认证信息
                    SettingSection(
                      title: '认证信息（可选）',
                      children: [
                        _buildTextField(
                          label: '用户名',
                          placeholder: '留空表示无需认证',
                          controller: _usernameController,
                          isDark: isDark,
                          tokens: tokens,
                        ),
                        _buildTextField(
                          label: '密码',
                          placeholder: '留空表示无需认证',
                          controller: _passwordController,
                          obscureText: true,
                          isDark: isDark,
                          tokens: tokens,
                        ),
                      ],
                    ),
                    const SizedBox(height: 16),
                    // 其他设置
                    SettingSection(
                      title: '其他设置',
                      children: [
                        _buildTextField(
                          label: '描述',
                          placeholder: '例如: 公司代理',
                          controller: _descriptionController,
                          isDark: isDark,
                          tokens: tokens,
                        ),
                        SettingSwitch(
                          title: '启用代理',
                          subtitle: '仅供已开启代理的书源使用。书源代理优先于全局 WebView 选项。',
                          leading: const SettingRowIcon(CupertinoIcons.power),
                          value: _enabled,
                          onChanged: (value) {
                            setState(() => _enabled = value);
                          },
                        ),
                      ],
                    ),
                    const SizedBox(height: 32),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  void _showTypeSelector() {
    final tokens = AppColorTokens.of(context);

    showCupertinoModalPopup(
      context: context,
      builder: (context) => CupertinoActionSheet(
        title: const Text('选择代理类型'),
        actions: ProxyType.values.map((type) {
          return CupertinoActionSheetAction(
            onPressed: () {
              Navigator.pop(context);
              setState(() => _selectedType = type);
            },
            child: Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                if (_selectedType == type)
                  Padding(
                    padding: const EdgeInsets.only(right: 8),
                    child: Icon(
                      CupertinoIcons.checkmark,
                      size: 18,
                      color: tokens.primary,
                    ),
                  ),
                Text(type.name.toUpperCase()),
              ],
            ),
          );
        }).toList(),
        cancelButton: CupertinoActionSheetAction(
          onPressed: () => Navigator.pop(context),
          child: const Text('取消'),
        ),
      ),
    );
  }

  Widget _buildTextField({
    required String label,
    required String placeholder,
    required TextEditingController controller,
    required bool isDark,
    required AppColorTokens tokens,
    TextInputType? keyboardType,
    bool obscureText = false,
    String? error,
  }) {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          ExcludeSemantics(
            child: Text(label, style: Theme.of(context).textTheme.bodyMedium),
          ),
          const SizedBox(height: 6),
          Semantics(
            label: label,
            child: CupertinoTextField(
              controller: controller,
              onChanged: (_) => setState(() {}),
              placeholder: placeholder,
              placeholderStyle: TextStyle(
                color: Theme.of(context).colorScheme.onSurfaceVariant,
              ),
              keyboardType: keyboardType,
              obscureText: obscureText,
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 12),
              decoration: BoxDecoration(
                color: tokens.cardBackground,
                borderRadius: BorderRadius.circular(8),
                border: error != null ? Border.all(color: tokens.error) : null,
              ),
            ),
          ),
          if (error != null)
            Padding(
              padding: const EdgeInsets.only(top: 4),
              child: Text(
                error,
                style: TextStyle(fontSize: 12, color: tokens.error),
              ),
            ),
        ],
      ),
    );
  }

  Future<void> _handleSave() async {
    if (_saving) return;
    // 验证
    setState(() {
      _hostError = null;
      _portError = null;
    });

    final host = _hostController.text.trim();
    final portText = _portController.text.trim();

    bool hasError = false;

    if (!isProxyHost(host)) {
      setState(() => _hostError = host.isEmpty ? '请输入主机地址' : '请仅填写域名或 IP 地址');
      hasError = true;
    }

    final port = int.tryParse(portText);
    if (portText.isEmpty) {
      setState(() => _portError = '请输入端口');
      hasError = true;
    } else if (port == null || port < 1 || port > 65535) {
      setState(() => _portError = '端口必须在1-65535之间');
      hasError = true;
    }

    if (hasError) return;
    if (_usernameController.text.trim().isEmpty !=
        _passwordController.text.isEmpty) {
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(const SnackBar(content: Text('请同时填写用户名和密码，或将两项留空')));
      return;
    }

    final config = ProxyConfig(
      id: widget.existingProxy?.id ?? const Uuid().v4(),
      host: host,
      port: port!,
      type: _selectedType,
      username: _usernameController.text.trim().isEmpty
          ? null
          : _usernameController.text.trim(),
      password: _passwordController.text.isEmpty
          ? null
          : _passwordController.text,
      description: _descriptionController.text.trim().isEmpty
          ? null
          : _descriptionController.text.trim(),
      enabled: _enabled,
    );

    setState(() => _saving = true);
    final saved = await widget.onSave(config);
    if (!mounted) return;
    if (saved) {
      Navigator.pop(context);
    } else {
      setState(() => _saving = false);
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(const SnackBar(content: Text('代理配置未保存，请重试')));
    }
  }
}
