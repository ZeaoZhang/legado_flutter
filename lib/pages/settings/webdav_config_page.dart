import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import 'package:legado_ios/models/webdav_config.dart';
import 'package:legado_ios/services/webdav/webdav_service.dart';
import 'package:legado_ios/providers/sync_provider.dart';
import 'package:legado_ios/widgets/common/app_color_tokens.dart';

class WebDavConfigPage extends StatefulWidget {
  const WebDavConfigPage({super.key});

  @override
  State<WebDavConfigPage> createState() => _WebDavConfigPageState();
}

class _WebDavConfigPageState extends State<WebDavConfigPage> {
  final _formKey = GlobalKey<FormState>();
  final _urlController = TextEditingController();
  final _userController = TextEditingController();
  final _passController = TextEditingController();

  bool _isLoading = false;
  bool _dirty = false;

  void _markEdited(String _) {
    if (!_dirty) setState(() => _dirty = true);
  }

  Future<void> _confirmDiscard() async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('放弃未保存的设置？'),
        content: const Text('本次编辑不会保存。'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('继续编辑'),
          ),
          TextButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('放弃'),
          ),
        ],
      ),
    );
    if (confirmed == true && mounted) Navigator.of(context).pop();
  }

  @override
  void initState() {
    super.initState();
    final webDavService = context.read<SyncProvider>().webDavService;
    webDavService.init().then((_) {
      final config = webDavService.config;
      // A slow reconnect must never fill old credentials into a new server.
      if (!mounted || _dirty || _isLoading) return;
      _urlController.text = config?.url ?? '';
      _userController.text = config?.username ?? '';
      _passController.text = config?.password ?? '';
    });
  }

  @override
  void dispose() {
    _urlController.dispose();
    _userController.dispose();
    _passController.dispose();
    super.dispose();
  }

  Future<void> _testConnection() async {
    if (_formKey.currentState?.validate() ?? false) {
      setState(() => _isLoading = true);

      final candidate = WebDavConfig(
        url: _urlController.text.trim(),
        username: _userController.text.trim(),
        password: _passController.text,
      );
      bool success = false;
      String? errorMessage;

      try {
        success = await WebDavService.probe(candidate);
      } catch (e) {
        success = false;
        errorMessage = '连接失败: $e';
      }

      if (!mounted) return;
      setState(() => _isLoading = false);

      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(errorMessage ?? (success ? '连接成功' : '连接失败')),
            backgroundColor: success
                ? AppColorTokens.of(context).success
                : AppColorTokens.of(context).error,
          ),
        );
      }
    }
  }

  Future<void> _saveConfig() async {
    if (_formKey.currentState?.validate() ?? false) {
      setState(() => _isLoading = true);
      final provider = context.read<SyncProvider>();
      final webDavService = provider.webDavService;
      try {
        await webDavService.configure(
          WebDavConfig(
            url: _urlController.text.trim(),
            username: _userController.text.trim(),
            password: _passController.text,
          ),
        );
        provider.clearError();
        if (mounted) {
          setState(() => _dirty = false);
          ScaffoldMessenger.of(
            context,
          ).showSnackBar(const SnackBar(content: Text('设置已保存')));
          Navigator.of(context).pop();
        }
      } catch (e) {
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
              content: Text('保存失败: $e'),
              backgroundColor: AppColorTokens.of(context).error,
            ),
          );
        }
      } finally {
        if (mounted) setState(() => _isLoading = false);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('WebDAV 服务器'),
        actions: [
          IconButton(
            icon: const Icon(Icons.save),
            onPressed: _isLoading ? null : _saveConfig,
            tooltip: '保存',
          ),
        ],
      ),
      body: Form(
        canPop: !_dirty && !_isLoading,
        onPopInvokedWithResult: (didPop, _) {
          if (!didPop && _dirty && !_isLoading) _confirmDiscard();
        },
        key: _formKey,
        child: ListView(
          padding: const EdgeInsets.all(16.0),
          children: [
            TextFormField(
              controller: _urlController,
              enabled: !_isLoading,
              onChanged: _markEdited,
              decoration: const InputDecoration(
                labelText: '服务器地址',
                hintText:
                    'https://your-webdav-server.com/remote.php/dav/files/username',
                border: OutlineInputBorder(),
              ),
              validator: (value) {
                if (value == null || value.isEmpty) {
                  return '请输入服务器地址';
                }
                final uri = Uri.tryParse(value);
                if (uri == null ||
                    !['https', 'http'].contains(uri.scheme) ||
                    uri.host.isEmpty ||
                    uri.userInfo.isNotEmpty) {
                  return '请输入有效的URL';
                }
                return null;
              },
            ),
            const SizedBox(height: 16),
            TextFormField(
              controller: _userController,
              enabled: !_isLoading,
              onChanged: _markEdited,
              decoration: const InputDecoration(
                labelText: '用户名',
                border: OutlineInputBorder(),
              ),
              validator: (value) {
                if (value == null || value.trim().isEmpty) {
                  return '请输入用户名';
                }
                return null;
              },
            ),
            const SizedBox(height: 16),
            TextFormField(
              controller: _passController,
              enabled: !_isLoading,
              onChanged: _markEdited,
              decoration: const InputDecoration(
                labelText: '密码',
                border: OutlineInputBorder(),
              ),
              obscureText: true,
              validator: (value) {
                if (value == null || value.isEmpty) {
                  return '请输入密码';
                }
                return null;
              },
            ),
            const SizedBox(height: 24),
            ElevatedButton.icon(
              onPressed: _isLoading ? null : _testConnection,
              icon: _isLoading
                  ? const SizedBox(
                      width: 20,
                      height: 20,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    )
                  : const Icon(Icons.cloud_sync_outlined),
              label: const Text('测试连接'),
            ),
            TextButton(
              onPressed: _isLoading
                  ? null
                  : () async {
                      final confirmed = await showDialog<bool>(
                        context: context,
                        builder: (context) => AlertDialog(
                          title: const Text('清除本机登录信息？'),
                          content: const Text('将删除本机保存的 WebDAV 地址、用户名和密码。'),
                          actions: [
                            TextButton(
                              onPressed: () => Navigator.pop(context, false),
                              child: const Text('取消'),
                            ),
                            TextButton(
                              onPressed: () => Navigator.pop(context, true),
                              style: TextButton.styleFrom(
                                foregroundColor: Theme.of(
                                  context,
                                ).colorScheme.error,
                              ),
                              child: const Text('清除'),
                            ),
                          ],
                        ),
                      );
                      if (confirmed != true || !context.mounted) return;
                      final provider = context.read<SyncProvider>();
                      setState(() => _isLoading = true);
                      try {
                        await provider.webDavService.clearConfiguration();
                        provider.clearError();
                        if (!context.mounted) return;
                        _urlController.clear();
                        _userController.clear();
                        _passController.clear();
                        setState(() => _dirty = false);
                        ScaffoldMessenger.of(context).showSnackBar(
                          const SnackBar(content: Text('已清除本机 WebDAV 登录信息')),
                        );
                      } catch (_) {
                        if (context.mounted) {
                          ScaffoldMessenger.of(context).showSnackBar(
                            const SnackBar(content: Text('未能清除，请重试')),
                          );
                        }
                      } finally {
                        if (mounted) setState(() => _isLoading = false);
                      }
                    },
              child: const Text('清除本机登录信息'),
            ),
          ],
        ),
      ),
    );
  }
}
