import 'package:legado_ios/pages/source/login/source_login_page.dart';
import 'package:legado_ios/services/login/login_service.dart';
import 'package:legado_ios/models/source_login_result.dart';
import 'package:legado_ios/utils/source_login_flow_helper.dart';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'package:legado_ios/models/book_source.dart';
import 'package:legado_ios/models/login/login_ui.dart';
import 'package:legado_ios/providers/login_provider.dart';
import 'package:legado_ios/pages/login/webview_login_page.dart';
import 'package:legado_ios/widgets/common/app_color_tokens.dart';
import 'package:legado_ios/widgets/common/adaptive_dropdown_form_field.dart';

/// 通用登录页面
///
/// 根据书源的loginUi配置动态生成登录界面
/// 支持表单登录和WebView登录两种方式
class UniversalLoginPage extends StatelessWidget {
  final BookSource bookSource;
  const UniversalLoginPage({super.key, required this.bookSource});
  @override
  Widget build(BuildContext context) {
    final config = LoginService().parseLoginUi(bookSource.loginUi);
    if (config?.isForm != true) {
      return SourceLoginPage(
        loginUrl: config?.webviewUrl ?? bookSource.loginUrl?.trim() ?? '',
        baseUrl: bookSource.bookSourceUrl,
        source: bookSource,
        onLoginCompleted: (loginContext, result) async {
          final saved = await SourceLoginFlowHelper.persistLoginResult(
            result,
            sourceUrl: bookSource.bookSourceUrl,
          );
          if (!loginContext.mounted) return;
          if (saved) {
            Navigator.of(loginContext).pop(true);
          } else {
            ScaffoldMessenger.of(
              loginContext,
            ).showSnackBar(const SnackBar(content: Text('登录信息保存失败，请重试')));
          }
        },
      );
    }
    return ChangeNotifierProvider(
      create: (_) => LoginProvider(),
      child: _UniversalLoginBody(bookSource: bookSource),
    );
  }
}

class _UniversalLoginBody extends StatefulWidget {
  final BookSource bookSource;

  const _UniversalLoginBody({required this.bookSource});

  @override
  State<_UniversalLoginBody> createState() => _UniversalLoginPageState();
}

class _UniversalLoginPageState extends State<_UniversalLoginBody> {
  final _formKey = GlobalKey<FormState>();
  final Map<String, TextEditingController> _controllers = {};
  final Map<String, bool> _passwordVisibility = {};

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _initLogin();
    });
  }

  Future<void> _initLogin() async {
    final provider = context.read<LoginProvider>();
    await provider.initLogin(widget.bookSource);

    // 如果已登录，提示用户
    if (provider.hasSavedCredentials && mounted) {
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(const SnackBar(content: Text('已有登录信息，请通过实际访问确认')));
    }

    // 初始化表单控制器
    if (provider.loginUi?.fields != null) {
      final initialFormData = <String, String>{};
      for (final field in provider.loginUi!.fields!) {
        final initialValue = _resolveInitialFieldValue(field);
        _controllers[field.name] = TextEditingController(
          text: initialValue ?? '',
        );
        if (initialValue != null) {
          initialFormData[field.name] = initialValue;
        }
      }
      if (initialFormData.isNotEmpty) {
        provider.updateFormData(initialFormData);
      }
    }
  }

  String? _resolveInitialFieldValue(LoginField field) {
    if (field.defaultValue != null && field.defaultValue!.isNotEmpty) {
      return field.defaultValue;
    }

    if (field.isSelect && field.options?.length == 1) {
      return field.options!.first.value;
    }

    return null;
  }

  @override
  void dispose() {
    // 清理控制器
    for (final controller in _controllers.values) {
      controller.dispose();
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: Text(
          '${widget.bookSource.bookSourceName} - 登录',
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
        ),
        actions: [
          Consumer<LoginProvider>(
            builder: (context, provider, child) {
              if (provider.hasSavedCredentials) {
                return IconButton(
                  icon: const Icon(Icons.logout),
                  tooltip: '清除登录信息',
                  onPressed: () => _handleLogout(provider),
                );
              }
              return const SizedBox.shrink();
            },
          ),
        ],
      ),
      body: Consumer<LoginProvider>(
        builder: (context, provider, child) {
          if (provider.isLoading) {
            return const Center(child: CircularProgressIndicator());
          }

          if (provider.loginUi == null) {
            return _buildErrorView('登录配置无效');
          }

          if (provider.loginUi!.isWebView) {
            return _buildWebViewLoginButton(provider);
          }

          return _buildFormLogin(provider);
        },
      ),
    );
  }

  /// 构建表单登录界面
  Widget _buildFormLogin(LoginProvider provider) {
    final colorTokens = AppColorTokens.of(context);
    final textScaleFactor = MediaQuery.textScalerOf(context).scale(14) / 14;
    return SingleChildScrollView(
      padding: const EdgeInsets.all(16.0),
      child: Form(
        key: _formKey,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            // 标题和描述
            if (provider.loginUi!.title != null) ...[
              Text(
                provider.loginUi!.title!,
                style: Theme.of(context).textTheme.headlineSmall,
                textAlign: TextAlign.center,
              ),
              const SizedBox(height: 8),
            ],
            if (provider.loginUi!.description != null) ...[
              Text(
                provider.loginUi!.description!,
                style: Theme.of(context).textTheme.bodyMedium,
                textAlign: TextAlign.center,
              ),
              const SizedBox(height: 24),
            ],

            // 登录状态提示
            if (provider.hasSavedCredentials) ...[
              Card(
                color: colorTokens.successLight,
                child: Padding(
                  padding: const EdgeInsets.all(12.0),
                  child: LayoutBuilder(
                    builder: (context, constraints) {
                      final compact =
                          constraints.maxWidth < 280 || textScaleFactor > 1.15;

                      if (compact) {
                        return Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Icon(
                              Icons.check_circle,
                              color: colorTokens.success,
                            ),
                            const SizedBox(height: 8),
                            const Text(
                              '已保存登录信息',
                              style: TextStyle(fontWeight: FontWeight.bold),
                            ),
                          ],
                        );
                      }

                      return Row(
                        children: [
                          Icon(Icons.check_circle, color: colorTokens.success),
                          const SizedBox(width: 12),
                          const Expanded(
                            child: Text(
                              '已保存登录信息',
                              style: TextStyle(fontWeight: FontWeight.bold),
                            ),
                          ),
                        ],
                      );
                    },
                  ),
                ),
              ),
              const SizedBox(height: 16),
            ],

            // 错误提示
            if (provider.error != null) ...[
              Card(
                color: colorTokens.errorLight,
                child: Padding(
                  padding: const EdgeInsets.all(12.0),
                  child: LayoutBuilder(
                    builder: (context, constraints) {
                      final compact =
                          constraints.maxWidth < 300 || textScaleFactor > 1.15;

                      if (compact) {
                        return Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Icon(Icons.error_outline, color: colorTokens.error),
                            const SizedBox(height: 8),
                            Text(
                              provider.error!,
                              style: TextStyle(color: colorTokens.error),
                            ),
                          ],
                        );
                      }

                      return Row(
                        children: [
                          Icon(Icons.error_outline, color: colorTokens.error),
                          const SizedBox(width: 12),
                          Expanded(
                            child: Text(
                              provider.error!,
                              style: TextStyle(color: colorTokens.error),
                            ),
                          ),
                        ],
                      );
                    },
                  ),
                ),
              ),
              const SizedBox(height: 16),
            ],

            // 表单字段
            if (provider.loginUi!.fields != null)
              ...provider.loginUi!.fields!.map(
                (field) => _buildFormField(field, provider),
              ),

            const SizedBox(height: 24),

            // 登录按钮
            ElevatedButton(
              onPressed: provider.isLoading
                  ? null
                  : () => _handleLogin(provider),
              style: ElevatedButton.styleFrom(
                padding: const EdgeInsets.symmetric(vertical: 16),
              ),
              child: Text(
                provider.loginUi!.submitText ?? '登录',
                style: const TextStyle(fontSize: 16),
              ),
            ),

            // Cookie查看按钮
            if (provider.hasSavedCredentials) ...[
              const SizedBox(height: 12),
              OutlinedButton.icon(
                onPressed: () => _showCookieDialog(provider),
                icon: const Icon(Icons.cookie),
                label: const Text('查看Cookie'),
              ),
            ],
          ],
        ),
      ),
    );
  }

  /// 构建表单字段
  Widget _buildFormField(LoginField field, LoginProvider provider) {
    final controller = _controllers[field.name];
    final colorTokens = AppColorTokens.of(context);
    final initialValue =
        provider.formData[field.name] ?? _resolveInitialFieldValue(field);

    return Padding(
      padding: const EdgeInsets.only(bottom: 16.0),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // 字段标签
          Wrap(
            crossAxisAlignment: WrapCrossAlignment.center,
            spacing: 2,
            runSpacing: 2,
            children: [
              Text(
                field.label,
                style: const TextStyle(
                  fontWeight: FontWeight.w500,
                  fontSize: 14,
                ),
              ),
              if (field.required)
                Text(' *', style: TextStyle(color: colorTokens.error)),
            ],
          ),
          const SizedBox(height: 8),

          // 根据字段类型构建不同的输入控件
          if (field.isCheckbox)
            CheckboxListTile(
              title: Text(field.label),
              value: initialValue == 'true',
              onChanged: (value) {
                provider.updateFormField(field.name, value.toString());
              },
              contentPadding: EdgeInsets.zero,
            )
          else if (field.isSelect && field.options != null)
            AdaptiveDropdownFormField<String>(
              initialValue: initialValue,
              decoration: InputDecoration(
                hintText: field.placeholder,
                border: const OutlineInputBorder(),
              ),
              items: field.options!.map((option) {
                return DropdownMenuItem(
                  value: option.value,
                  child: Text(
                    option.label,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                  ),
                );
              }).toList(),
              displayTextBuilder: (value) {
                final option = field.options!
                    .cast<LoginFieldOption?>()
                    .firstWhere(
                      (item) => item?.value == value,
                      orElse: () => null,
                    );
                return option?.label;
              },
              onChanged: (value) {
                if (value != null) {
                  provider.updateFormField(field.name, value);
                  controller?.text = value;
                }
              },
              validator: (value) => field.validate(value),
            )
          else
            TextFormField(
              controller: controller,
              obscureText:
                  field.isPassword &&
                  !(_passwordVisibility[field.name] ?? false),
              keyboardType: _getKeyboardType(field.type),
              decoration: InputDecoration(
                hintText: field.placeholder,
                border: const OutlineInputBorder(),
                suffixIcon: field.isPassword
                    ? IconButton(
                        tooltip: _passwordVisibility[field.name] == true
                            ? '隐藏密码'
                            : '显示密码',
                        icon: Icon(
                          _passwordVisibility[field.name] == true
                              ? Icons.visibility_off
                              : Icons.visibility,
                        ),
                        onPressed: () {
                          setState(() {
                            _passwordVisibility[field.name] =
                                !(_passwordVisibility[field.name] ?? false);
                          });
                        },
                      )
                    : null,
              ),
              maxLength: field.maxLength,
              validator: (value) => field.validate(value),
              onChanged: (value) {
                provider.updateFormField(field.name, value);
              },
            ),

          // 帮助文本
          if (field.helpText != null) ...[
            const SizedBox(height: 4),
            Text(
              field.helpText!,
              style: Theme.of(context).textTheme.bodySmall?.copyWith(
                color: Theme.of(context).colorScheme.onSurfaceVariant,
              ),
            ),
          ],
        ],
      ),
    );
  }

  /// 构建WebView登录按钮
  Widget _buildWebViewLoginButton(LoginProvider provider) {
    final primaryColor = Theme.of(context).colorScheme.primary;
    final colorTokens = AppColorTokens.of(context);
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(16.0),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Icon(Icons.web, size: 64, color: primaryColor),
            const SizedBox(height: 24),
            Text(
              '该书源使用网页登录',
              style: Theme.of(context).textTheme.titleLarge,
              textAlign: TextAlign.center,
            ),
            const SizedBox(height: 8),
            Text(
              '点击下方按钮在网页中完成登录',
              style: Theme.of(context).textTheme.bodyMedium,
              textAlign: TextAlign.center,
            ),
            const SizedBox(height: 32),
            ElevatedButton.icon(
              onPressed: () => _openWebViewLogin(provider),
              icon: const Icon(Icons.login),
              label: const Text('打开登录页面'),
              style: ElevatedButton.styleFrom(
                padding: const EdgeInsets.symmetric(
                  horizontal: 32,
                  vertical: 16,
                ),
              ),
            ),
            if (provider.hasSavedCredentials) ...[
              const SizedBox(height: 16),
              Text(
                '已保存登录信息',
                style: TextStyle(
                  color: colorTokens.success,
                  fontWeight: FontWeight.bold,
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }

  /// 构建错误视图
  Widget _buildErrorView(String message) {
    final colorTokens = AppColorTokens.of(context);
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(16.0),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Icon(Icons.error_outline, size: 64, color: colorTokens.error),
            const SizedBox(height: 16),
            Text(
              message,
              style: Theme.of(context).textTheme.titleMedium,
              textAlign: TextAlign.center,
            ),
          ],
        ),
      ),
    );
  }

  /// 处理登录
  Future<void> _handleLogin(LoginProvider provider) async {
    if (!_formKey.currentState!.validate()) {
      return;
    }

    final success = await provider.login();

    if (mounted) {
      if (success) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(const SnackBar(content: Text('登录信息已保存，请通过实际访问确认')));
        Navigator.of(context).pop(true);
      } else {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text(provider.error ?? '登录失败')));
      }
    }
  }

  /// 处理登出
  Future<void> _handleLogout(LoginProvider provider) async {
    final confirm = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('清除登录信息', textAlign: TextAlign.center),
        content: const Text('确定要清除该书源的登录信息吗？', textAlign: TextAlign.center),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(false),
            child: const Text('取消'),
          ),
          TextButton(
            onPressed: () => Navigator.of(context).pop(true),
            child: const Text('确定'),
          ),
        ],
      ),
    );

    if (confirm == true) {
      final cleared = await provider.logout();
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(cleared ? '已清除登录信息' : provider.error ?? '清除登录信息失败'),
          ),
        );
      }
    }
  }

  /// 打开WebView登录
  Future<void> _openWebViewLogin(LoginProvider provider) async {
    if (provider.loginUi?.webviewUrl == null) {
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(const SnackBar(content: Text('WebView URL配置错误')));
      return;
    }

    final result = await Navigator.of(context).push<SourceLoginResult>(
      MaterialPageRoute(
        builder: (context) => WebViewLoginPage(
          url: provider.loginUi!.webviewUrl!,
          bookSource: widget.bookSource,
        ),
      ),
    );

    if (result != null && mounted) {
      // 保存登录结果
      final success =
          result.hasCredentials &&
          await SourceLoginFlowHelper.persistLoginResult(
            result,
            sourceUrl: widget.bookSource.bookSourceUrl,
          );
      if (success) await provider.checkLoginStatus();
      if (!mounted) return;
      if (success) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(const SnackBar(content: Text('登录信息已保存，请通过实际访问确认')));
        Navigator.of(context).pop(true);
      }
    }
  }

  /// 显示Cookie对话框
  Future<void> _showCookieDialog(LoginProvider provider) async {
    final cookie = await provider.getCookie();

    if (!mounted) return;

    showDialog(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Cookie', textAlign: TextAlign.center),
        content: ConstrainedBox(
          constraints: BoxConstraints(
            maxWidth: 520,
            maxHeight: MediaQuery.sizeOf(context).height * 0.6,
          ),
          child: SingleChildScrollView(
            child: SelectableText(
              cookie ?? '无Cookie',
              style: const TextStyle(fontFamily: 'monospace'),
            ),
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(),
            child: const Text('关闭'),
          ),
        ],
      ),
    );
  }

  /// 获取键盘类型
  TextInputType _getKeyboardType(String fieldType) {
    switch (fieldType) {
      case 'email':
        return TextInputType.emailAddress;
      case 'number':
        return TextInputType.number;
      case 'phone':
        return TextInputType.phone;
      default:
        return TextInputType.text;
    }
  }
}
