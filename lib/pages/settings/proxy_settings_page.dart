import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:provider/provider.dart';
import 'package:uuid/uuid.dart';
import 'package:legado_ios/pages/settings/widgets/setting_row_icon.dart';
import 'package:legado_ios/providers/proxy_provider.dart' as proxy;
import 'package:legado_ios/apis/network/proxy_config.dart';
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
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      context.read<proxy.ProxyProvider>().initialize();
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
          return CustomScrollView(
            slivers: [
              // iOS 风格导航栏
              CupertinoSliverNavigationBar(
                largeTitle: const Text('代理设置'),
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
                trailing: CupertinoButton(
                  padding: EdgeInsets.zero,
                  onPressed: () => _showAddProxyDialog(),
                  child: const Icon(CupertinoIcons.add, semanticLabel: '添加代理'),
                ),
              ),
              // 内容
              SliverToBoxAdapter(
                child: _buildContent(proxyProvider, isDark, tokens),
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
      return const Padding(
        padding: EdgeInsets.all(64),
        child: Center(child: CupertinoActivityIndicator(radius: 14)),
      );
    }

    if (proxyProvider.error != null) {
      return _buildErrorState(proxyProvider, isDark, tokens);
    }

    final proxies = proxyProvider.proxies;
    final stats = proxyProvider.statistics;

    return Column(
      children: [
        const SizedBox(height: 16),
        // 统计信息
        _buildStatisticsSection(stats, isDark, tokens),
        const SizedBox(height: 24),
        // 操作按钮
        _buildActionsSection(proxyProvider, tokens),
        const SizedBox(height: 24),
        // 代理列表
        if (proxies.isEmpty)
          _buildEmptyState(isDark, tokens)
        else
          _buildProxyList(proxies, proxyProvider, isDark, tokens),
        const SizedBox(height: 32),
      ],
    );
  }

  /// 构建错误状态
  Widget _buildErrorState(
    proxy.ProxyProvider proxyProvider,
    bool isDark,
    AppColorTokens tokens,
  ) {
    return Padding(
      padding: const EdgeInsets.all(48),
      child: Column(
        children: [
          Icon(
            CupertinoIcons.exclamationmark_circle,
            size: 48,
            color: tokens.error,
          ),
          const SizedBox(height: 16),
          Text(
            proxyProvider.error!,
            style: TextStyle(fontSize: 15, color: tokens.systemGray),
            textAlign: TextAlign.center,
          ),
          const SizedBox(height: 24),
          CupertinoButton.filled(
            onPressed: () => proxyProvider.initialize(),
            child: const Text('重试'),
          ),
        ],
      ),
    );
  }

  /// 构建统计信息区域
  Widget _buildStatisticsSection(
    Map<String, dynamic> stats,
    bool isDark,
    AppColorTokens tokens,
  ) {
    return SettingSection(
      title: '代理统计',
      children: [
        _buildStatRow(
          icon: CupertinoIcons.globe,
          label: '代理总数',
          value: '${stats['total']}',
          isDark: isDark,
          tokens: tokens,
        ),
        _buildStatRow(
          icon: CupertinoIcons.checkmark_circle,
          label: '健康代理',
          value: '${stats['healthy']}',
          isDark: isDark,
          tokens: tokens,
        ),
        _buildStatRow(
          icon: CupertinoIcons.xmark_circle,
          iconColor: tokens.error,
          label: '不健康代理',
          value: '${stats['unhealthy']}',
          isDark: isDark,
          tokens: tokens,
        ),
        if (stats['averageResponseTime'] > 0)
          _buildStatRow(
            icon: CupertinoIcons.speedometer,
            iconColor: tokens.warning,
            label: '平均响应时间',
            value: '${stats['averageResponseTime']}ms',
            isDark: isDark,
            tokens: tokens,
          ),
      ],
    );
  }

  Widget _buildStatRow({
    required IconData icon,
    Color? iconColor,
    required String label,
    required String value,
    required bool isDark,
    required AppColorTokens tokens,
  }) {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
      child: Row(
        children: [
          SizedBox(width: 28, child: SettingRowIcon(icon, color: iconColor)),
          const SizedBox(width: 12),
          Expanded(
            child: Text(
              label,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                fontSize: 16,
                color: isDark ? Colors.white : Colors.black,
              ),
            ),
          ),
          const SizedBox(width: 12),
          Flexible(
            child: Text(
              value,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              textAlign: TextAlign.right,
              style: TextStyle(
                fontSize: 16,
                fontWeight: FontWeight.w600,
                color: tokens.systemGray,
              ),
            ),
          ),
        ],
      ),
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
          title: '健康检查',
          subtitle: '检查所有代理的可用性',
          leading: const SettingRowIcon(CupertinoIcons.arrow_2_circlepath),
          onTap: () => _runHealthCheck(provider),
        ),
        SettingActionTile(
          title: '清空所有代理',
          subtitle: '删除所有代理配置',
          leading: SettingRowIcon(CupertinoIcons.trash, color: tokens.error),
          onTap: () => _confirmClearAll(provider),
        ),
      ],
    );
  }

  /// 构建空状态提示
  Widget _buildEmptyState(bool isDark, AppColorTokens tokens) {
    return Padding(
      padding: const EdgeInsets.all(48),
      child: Column(
        children: [
          Icon(CupertinoIcons.cloud_bolt, size: 64, color: tokens.systemGray2),
          const SizedBox(height: 16),
          Text(
            '暂无代理配置',
            style: TextStyle(
              fontSize: 18,
              fontWeight: FontWeight.w500,
              color: tokens.systemGray,
            ),
          ),
          const SizedBox(height: 8),
          Text(
            '点击右上角 + 添加代理',
            style: TextStyle(fontSize: 14, color: tokens.systemGray2),
          ),
        ],
      ),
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
    final isHealthy = health?.isHealthy ?? true;

    return GestureDetector(
      onTap: () => _showEditProxyDialog(proxyConfig),
      onLongPress: () => _showProxyActionSheet(proxyConfig, provider),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
        child: Row(
          children: [
            // 状态图标
            Container(
              width: 40,
              height: 40,
              decoration: BoxDecoration(
                color: proxyConfig.enabled
                    ? (isHealthy
                          ? tokens.success.withValues(alpha: 0.15)
                          : tokens.error.withValues(alpha: 0.15))
                    : tokens.systemGray.withValues(alpha: 0.15),
                borderRadius: BorderRadius.circular(10),
              ),
              child: Icon(
                _getProxyIcon(proxyConfig.type),
                color: proxyConfig.enabled
                    ? (isHealthy ? tokens.success : tokens.error)
                    : tokens.systemGray,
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
                onChanged: (value) {
                  final updated = proxyConfig.copyWith(enabled: value);
                  provider.updateProxy(updated);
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

    if (health != null) {
      if (health.isHealthy) {
        parts.add('✓ 健康');
        if (health.averageResponseTime != null) {
          parts.add('${health.averageResponseTime}ms');
        }
      } else {
        parts.add('✗ 不健康');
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
  void _showAddProxyDialog() {
    Navigator.of(context).push(
      CupertinoPageRoute(
        builder: (context) => _ProxyEditPage(
          onSave: (config) {
            context.read<proxy.ProxyProvider>().addProxy(config);
          },
        ),
      ),
    );
  }

  /// 显示编辑代理对话框
  void _showEditProxyDialog(ProxyConfig proxyConfig) {
    Navigator.of(context).push(
      CupertinoPageRoute(
        builder: (context) => _ProxyEditPage(
          existingProxy: proxyConfig,
          onSave: (config) {
            context.read<proxy.ProxyProvider>().updateProxy(config);
          },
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
            onPressed: () {
              Navigator.pop(context);
              provider.removeProxy(proxyConfig.id);
              _showToast('代理已删除');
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
    _showToast('正在检查代理健康状态...');
    await provider.checkAllProxies();
    if (mounted) {
      _showToast('健康检查完成');
    }
  }

  void _showToast(String message) {
    showCupertinoModalPopup(
      context: context,
      builder: (dialogContext) {
        Future.delayed(const Duration(seconds: 2), () {
          if (dialogContext.mounted && Navigator.canPop(dialogContext)) {
            Navigator.pop(dialogContext);
          }
        });
        return Align(
          alignment: Alignment.bottomCenter,
          child: Container(
            margin: const EdgeInsets.only(bottom: 100),
            padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 12),
            decoration: BoxDecoration(
              color: Colors.black87,
              borderRadius: BorderRadius.circular(8),
            ),
            child: Text(
              message,
              style: const TextStyle(color: Colors.white, fontSize: 14),
            ),
          ),
        );
      },
    );
  }
}

/// 代理编辑页面
/// iOS 原生风格
class _ProxyEditPage extends StatefulWidget {
  final ProxyConfig? existingProxy;
  final Function(ProxyConfig) onSave;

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
      canPop: !_hasChanges,
      onPopInvokedWithResult: (didPop, result) async {
        if (!didPop) await confirmDiscardAndPop(context, '未保存的代理配置将丢失。');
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
                onPressed: () => Navigator.maybePop(context),
                child: const Text('取消'),
              ),
              trailing: CupertinoButton(
                padding: EdgeInsets.zero,
                onPressed: _handleSave,
                child: const Text(
                  '保存',
                  style: TextStyle(fontWeight: FontWeight.w600),
                ),
              ),
            ),
            // 内容
            SliverToBoxAdapter(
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
                  const SizedBox(height: 24),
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
                  const SizedBox(height: 24),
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
                        subtitle: '添加后立即启用此代理',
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

  void _handleSave() {
    // 验证
    setState(() {
      _hostError = null;
      _portError = null;
    });

    final host = _hostController.text.trim();
    final portText = _portController.text.trim();

    bool hasError = false;

    if (host.isEmpty) {
      setState(() => _hostError = '请输入主机地址');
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

    final config = ProxyConfig(
      id: widget.existingProxy?.id ?? const Uuid().v4(),
      host: host,
      port: port!,
      type: _selectedType,
      username: _usernameController.text.trim().isEmpty
          ? null
          : _usernameController.text.trim(),
      password: _passwordController.text.trim().isEmpty
          ? null
          : _passwordController.text.trim(),
      description: _descriptionController.text.trim().isEmpty
          ? null
          : _descriptionController.text.trim(),
      enabled: _enabled,
    );

    widget.onSave(config);
    Navigator.pop(context);
  }
}
