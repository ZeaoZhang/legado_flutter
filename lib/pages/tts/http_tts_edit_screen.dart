import 'package:flutter/material.dart';
import 'package:legado_ios/widgets/common/confirm_discard.dart';
import 'package:provider/provider.dart';
import 'package:legado_ios/models/http_tts.dart';
import 'package:legado_ios/providers/tts_config_provider.dart';

class HttpTTSEditScreen extends StatefulWidget {
  final HttpTTS? httpTTS;

  const HttpTTSEditScreen({super.key, this.httpTTS});

  @override
  State<HttpTTSEditScreen> createState() => _HttpTTSEditScreenState();
}

class _HttpTTSEditScreenState extends State<HttpTTSEditScreen> {
  final _formKey = GlobalKey<FormState>();
  late TextEditingController _nameController;
  late TextEditingController _urlController;
  late TextEditingController _contentTypeController;
  late TextEditingController _concurrentRateController;
  late TextEditingController _loginUrlController;
  late TextEditingController _loginUiController;
  late TextEditingController _headerController;
  late TextEditingController _jsLibController;
  late TextEditingController _loginCheckJsController;

  bool _enabledCookieJar = false;
  bool _isLoading = false;
  bool _dirty = false;

  void _markChanged() {
    if (!_dirty) setState(() => _dirty = true);
  }

  Future<void> _confirmDiscard(bool didPop, Object? result) async {
    if (didPop || _isLoading || !_dirty) return;
    await confirmDiscardAndPop(context, '未保存的朗读服务配置将丢失。');
  }

  bool get _isEditing => widget.httpTTS != null;

  @override
  void initState() {
    super.initState();
    _initializeControllers();
  }

  void _initializeControllers() {
    final tts = widget.httpTTS;

    _nameController = TextEditingController(text: tts?.name ?? '');
    _urlController = TextEditingController(text: tts?.url ?? '');
    _contentTypeController = TextEditingController(
      text: tts?.contentType ?? '',
    );
    _concurrentRateController = TextEditingController(
      text: tts?.concurrentRate ?? '0',
    );
    _loginUrlController = TextEditingController(text: tts?.loginUrl ?? '');
    _loginUiController = TextEditingController(text: tts?.loginUi ?? '');
    _headerController = TextEditingController(text: tts?.header ?? '');
    _jsLibController = TextEditingController(text: tts?.jsLib ?? '');
    _loginCheckJsController = TextEditingController(
      text: tts?.loginCheckJs ?? '',
    );

    _enabledCookieJar = tts?.enabledCookieJar ?? false;
  }

  @override
  void dispose() {
    _nameController.dispose();
    _urlController.dispose();
    _contentTypeController.dispose();
    _concurrentRateController.dispose();
    _loginUrlController.dispose();
    _loginUiController.dispose();
    _headerController.dispose();
    _jsLibController.dispose();
    _loginCheckJsController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);

    return PopScope<Object?>(
      canPop: !_dirty && !_isLoading,
      onPopInvokedWithResult: _confirmDiscard,
      child: Scaffold(
        appBar: AppBar(
          title: Text(_isEditing ? '编辑TTS服务' : '添加TTS服务'),
          actions: [
            TextButton(
              onPressed: _isLoading ? null : _save,
              child: Text(
                '保存',
                style: TextStyle(
                  color: _isLoading
                      ? theme.colorScheme.onSurface.withValues(alpha: 0.4)
                      : theme.colorScheme.primary,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
          ],
        ),
        body: _isLoading
            ? const Center(child: CircularProgressIndicator())
            : Form(
                key: _formKey,
                onChanged: _markChanged,
                child: ListView(
                  padding: const EdgeInsets.all(16),
                  children: [
                    _buildBasicInfoSection(),
                    const SizedBox(height: 24),
                    _buildAdvancedSection(),
                    const SizedBox(height: 24),
                    _buildLoginSection(),
                    const SizedBox(height: 24),
                    _buildJavaScriptSection(),
                    const SizedBox(height: 24),
                    _buildHelpSection(),
                  ],
                ),
              ),
      ),
    );
  }

  Widget _buildBasicInfoSection() {
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text(
              '基本信息',
              style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold),
            ),
            const SizedBox(height: 16),
            TextFormField(
              controller: _nameController,
              decoration: const InputDecoration(
                labelText: '名称 *',
                hintText: '例如：讯飞语音',
                border: OutlineInputBorder(),
              ),
              validator: (value) {
                if (value == null || value.trim().isEmpty) {
                  return '请输入名称';
                }
                return null;
              },
            ),
            const SizedBox(height: 16),
            TextFormField(
              controller: _urlController,
              decoration: const InputDecoration(
                labelText: 'URL *',
                hintText: '例如：https://tts.example.com/api?text={text}',
                border: OutlineInputBorder(),
              ),
              maxLines: 2,
              validator: (value) {
                if (value == null || value.trim().isEmpty) {
                  return '请输入URL';
                }
                if (!value.startsWith('http')) {
                  return '请输入有效的HTTP/HTTPS URL';
                }
                return null;
              },
            ),
            const SizedBox(height: 16),
            TextFormField(
              controller: _contentTypeController,
              decoration: const InputDecoration(
                labelText: '内容类型',
                hintText: '例如：application/json',
                border: OutlineInputBorder(),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildAdvancedSection() {
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text(
              '高级设置',
              style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold),
            ),
            const SizedBox(height: 16),
            TextFormField(
              controller: _concurrentRateController,
              decoration: const InputDecoration(
                labelText: '并发率',
                hintText: '0表示无限制',
                border: OutlineInputBorder(),
              ),
              keyboardType: TextInputType.number,
            ),
            const SizedBox(height: 16),
            TextFormField(
              controller: _headerController,
              decoration: const InputDecoration(
                labelText: '请求头',
                hintText: 'JSON格式或每行一个键值对',
                border: OutlineInputBorder(),
              ),
              maxLines: 4,
            ),
            const SizedBox(height: 16),
            SwitchListTile(
              title: const Text('启用Cookie Jar'),
              subtitle: const Text('自动管理Cookie'),
              value: _enabledCookieJar,
              onChanged: (value) {
                setState(() {
                  _enabledCookieJar = value;
                  _dirty = true;
                });
              },
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildLoginSection() {
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text(
              '登录设置',
              style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold),
            ),
            const SizedBox(height: 16),
            TextFormField(
              controller: _loginUrlController,
              decoration: const InputDecoration(
                labelText: '登录URL',
                hintText: '需要登录时的登录地址',
                border: OutlineInputBorder(),
              ),
            ),
            const SizedBox(height: 16),
            TextFormField(
              controller: _loginUiController,
              decoration: const InputDecoration(
                labelText: '登录UI',
                hintText: 'JSON格式的登录表单配置',
                border: OutlineInputBorder(),
              ),
              maxLines: 4,
            ),
            const SizedBox(height: 16),
            TextFormField(
              controller: _loginCheckJsController,
              decoration: const InputDecoration(
                labelText: '登录检测JS',
                hintText: '检测是否已登录的JavaScript代码',
                border: OutlineInputBorder(),
              ),
              maxLines: 3,
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildJavaScriptSection() {
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text(
              'JavaScript设置',
              style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold),
            ),
            const SizedBox(height: 16),
            TextFormField(
              controller: _jsLibController,
              decoration: const InputDecoration(
                labelText: 'JS库',
                hintText: '自定义JavaScript库代码',
                border: OutlineInputBorder(),
              ),
              maxLines: 6,
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildHelpSection() {
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text(
              '使用说明',
              style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold),
            ),
            const SizedBox(height: 16),
            Text(
              '• URL中可使用 {text} 占位符代表要朗读的文本\n'
              '• 请求头可以是JSON格式，或每行一个键值对\n'
              '• 并发率为0表示无限制，建议设置适当的限制\n'
              '• 支持POST和GET请求，根据URL和内容类型自动判断\n'
              '• JavaScript库可用于复杂的数据处理',
              style: TextStyle(
                color: Theme.of(context).colorScheme.onSurfaceVariant,
                fontSize: 14,
              ),
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _save() async {
    if (!_formKey.currentState!.validate()) {
      return;
    }

    setState(() => _isLoading = true);

    try {
      final httpTTS = _isEditing
          ? widget.httpTTS!.copyWith(
              name: _nameController.text.trim(),
              url: _urlController.text.trim(),
              contentType: _contentTypeController.text.trim().isEmpty
                  ? null
                  : _contentTypeController.text.trim(),
              concurrentRate: _concurrentRateController.text.trim(),
              loginUrl: _loginUrlController.text.trim().isEmpty
                  ? null
                  : _loginUrlController.text.trim(),
              loginUi: _loginUiController.text.trim().isEmpty
                  ? null
                  : _loginUiController.text.trim(),
              header: _headerController.text.trim().isEmpty
                  ? null
                  : _headerController.text.trim(),
              jsLib: _jsLibController.text.trim().isEmpty
                  ? null
                  : _jsLibController.text.trim(),
              enabledCookieJar: _enabledCookieJar,
              loginCheckJs: _loginCheckJsController.text.trim().isEmpty
                  ? null
                  : _loginCheckJsController.text.trim(),
              lastUpdateTime: DateTime.now().millisecondsSinceEpoch,
            )
          : HttpTTS.create(
              name: _nameController.text.trim(),
              url: _urlController.text.trim(),
              contentType: _contentTypeController.text.trim().isEmpty
                  ? null
                  : _contentTypeController.text.trim(),
              concurrentRate: _concurrentRateController.text.trim(),
              loginUrl: _loginUrlController.text.trim().isEmpty
                  ? null
                  : _loginUrlController.text.trim(),
              loginUi: _loginUiController.text.trim().isEmpty
                  ? null
                  : _loginUiController.text.trim(),
              header: _headerController.text.trim().isEmpty
                  ? null
                  : _headerController.text.trim(),
              jsLib: _jsLibController.text.trim().isEmpty
                  ? null
                  : _jsLibController.text.trim(),
              enabledCookieJar: _enabledCookieJar,
              loginCheckJs: _loginCheckJsController.text.trim().isEmpty
                  ? null
                  : _loginCheckJsController.text.trim(),
            );

      final provider = context.read<TTSConfigProvider>();
      if (_isEditing) {
        await provider.updateHttpTTS(httpTTS);
      } else {
        await provider.addHttpTTS(httpTTS);
      }

      if (mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text(_isEditing ? '更新成功' : '添加成功')));
        Navigator.pop(context, true);
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text('保存失败: $e')));
      }
    } finally {
      if (mounted) {
        setState(() => _isLoading = false);
      }
    }
  }
}
