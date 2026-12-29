import 'dart:async';

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'package:legado_ios/providers/tts_config_provider.dart';
import 'package:legado_ios/services/tts/tts_service.dart';
import 'package:legado_ios/models/http_tts.dart';
import 'package:legado_ios/pages/login/login_button_widget.dart';
import 'package:legado_ios/services/tts/http_speech_session.dart';
import 'package:legado_ios/utils/app_router.dart';
import 'package:legado_ios/widgets/common/adaptive_dropdown_form_field.dart';

class TTSConfigScreen extends StatefulWidget {
  const TTSConfigScreen({super.key});

  @override
  State<TTSConfigScreen> createState() => _TTSConfigScreenState();
}

class _TTSConfigScreenState extends State<TTSConfigScreen> {
  bool _isLoading = true;
  String? _error;
  TTSConfigProvider? _config;

  @override
  void dispose() {
    final config = _config;
    if (config != null) unawaited(config.stopPreview());
    super.dispose();
  }

  @override
  void initState() {
    super.initState();
    _initialize();
  }

  Future<void> _initialize() async {
    try {
      setState(() {
        _isLoading = true;
        _error = null;
      });

      final provider = context.read<TTSConfigProvider>();
      _config = provider;
      await provider.initialize();

      if (!mounted) return;
      setState(() => _isLoading = false);
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _isLoading = false;
        _error = e.toString();
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('朗读设置'),
        actions: [
          IconButton(
            tooltip: '刷新朗读设置',
            icon: const Icon(Icons.refresh),
            onPressed: _isLoading ? null : _initialize,
          ),
        ],
      ),
      body: _isLoading
          ? const Center(child: CircularProgressIndicator())
          : _error != null
          ? Center(
              child: SingleChildScrollView(
                padding: const EdgeInsets.all(24),
                child: Column(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    Text('加载失败: $_error'),
                    const SizedBox(height: 16),
                    ElevatedButton(
                      onPressed: _initialize,
                      child: const Text('重试'),
                    ),
                  ],
                ),
              ),
            )
          : Consumer<TTSConfigProvider>(
              builder: (context, config, child) {
                return ListView(
                  padding: const EdgeInsets.all(16),
                  children: [
                    if (config.saveError case final message?)
                      Text(
                        message,
                        style: TextStyle(
                          color: Theme.of(context).colorScheme.error,
                        ),
                      ),
                    _buildEngineSection(config),
                    const SizedBox(height: 24),
                    _buildVoiceSection(config),
                    const SizedBox(height: 24),
                    _buildSpeedSection(config),
                    const SizedBox(height: 24),
                    _buildVolumeSection(config),
                    const SizedBox(height: 24),
                    _buildPitchSection(config),
                    const SizedBox(height: 24),
                    _buildHttpTTSSection(config),
                    const SizedBox(height: 24),
                    _buildOtherSettingsSection(config),
                    const SizedBox(height: 24),
                    _buildTestSection(config),
                  ],
                );
              },
            ),
    );
  }

  Widget _buildEngineSection(TTSConfigProvider config) {
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text(
              '朗读引擎',
              style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold),
            ),
            const SizedBox(height: 12),
            RadioGroup<TTSEngine>(
              groupValue: config.engine,
              onChanged: (engine) {
                if (engine == TTSEngine.http &&
                    config.selectedHttpTTS == null) {
                  if (config.httpTTSList.isEmpty) {
                    _addHttpTTS();
                  } else {
                    ScaffoldMessenger.of(context).showSnackBar(
                      const SnackBar(content: Text('请先编辑并启用网络朗读服务')),
                    );
                  }
                  return;
                }
                if (engine != null) {
                  config.setEngine(engine);
                }
              },
              child: Column(
                children: [
                  const RadioListTile<TTSEngine>(
                    title: Text('系统TTS'),
                    subtitle: Text('使用系统内置的语音合成'),
                    value: TTSEngine.system,
                  ),
                  RadioListTile<TTSEngine>(
                    title: const Text('网络TTS'),
                    subtitle: Text(
                      config.selectedHttpTTS == null
                          ? '请先添加或启用网络朗读服务'
                          : '朗读文字将发送到 ${config.selectedHttpTTS!.name}',
                    ),
                    value: TTSEngine.http,
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildVoiceSection(TTSConfigProvider config) {
    if (config.engine != TTSEngine.system) return const SizedBox.shrink();

    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text(
              '语音设置',
              style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold),
            ),
            const SizedBox(height: 12),
            AdaptiveDropdownFormField<String>(
              isExpanded: true,
              decoration: const InputDecoration(
                labelText: '语言',
                border: OutlineInputBorder(),
              ),
              key: ValueKey(config.language),
              initialValue: config.availableLanguages.contains(config.language)
                  ? config.language
                  : '',
              items: [
                const DropdownMenuItem(value: '', child: Text('系统默认')),
                for (final lang in config.availableLanguages)
                  if (lang.isNotEmpty)
                    DropdownMenuItem(value: lang, child: Text(lang)),
              ],
              onChanged: (value) =>
                  config.setLanguage(value == '' ? null : value),
            ),
            const SizedBox(height: 12),
            AdaptiveDropdownFormField<String>(
              isExpanded: true,
              decoration: const InputDecoration(
                labelText: '语音',
                border: OutlineInputBorder(),
              ),
              key: ValueKey((config.language, config.voice)),
              initialValue: config.availableVoices.contains(config.voice)
                  ? config.voice
                  : '',
              items: [
                const DropdownMenuItem(value: '', child: Text('系统默认')),
                for (final voice in config.availableVoices)
                  if (voice.isNotEmpty)
                    DropdownMenuItem(
                      value: voice,
                      child: Text(
                        voice,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
              ],
              onChanged: (value) => config.setVoice(value == '' ? null : value),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildSpeedSection(TTSConfigProvider config) {
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              '语速: ${config.speechRate.toStringAsFixed(1)}',
              style: const TextStyle(fontSize: 18, fontWeight: FontWeight.bold),
            ),
            Slider(
              value: config.speechRate,
              min: 0.1,
              max: 3.0,
              divisions: 29,
              label: config.speechRate.toStringAsFixed(1),
              onChanged: (value) => config.setSpeechRate(value),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildVolumeSection(TTSConfigProvider config) {
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              '音量: ${(config.volume * 100).round()}%',
              style: const TextStyle(fontSize: 18, fontWeight: FontWeight.bold),
            ),
            Slider(
              value: config.volume,
              min: 0.0,
              max: 1.0,
              divisions: 10,
              label: '${(config.volume * 100).round()}%',
              onChanged: (value) => config.setVolume(value),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildPitchSection(TTSConfigProvider config) {
    if (config.engine != TTSEngine.system) return const SizedBox.shrink();

    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              '音调: ${config.pitch.toStringAsFixed(1)}',
              style: const TextStyle(fontSize: 18, fontWeight: FontWeight.bold),
            ),
            Slider(
              value: config.pitch,
              min: 0.5,
              max: 2.0,
              divisions: 15,
              label: config.pitch.toStringAsFixed(1),
              onChanged: (value) => config.setPitch(value),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildHttpTTSSection(TTSConfigProvider config) {
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                const Expanded(
                  child: Text(
                    '网络TTS服务',
                    style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold),
                  ),
                ),
                IconButton(
                  tooltip: '添加网络朗读服务',
                  icon: const Icon(Icons.add),
                  onPressed: () => _addHttpTTS(),
                ),
              ],
            ),
            const SizedBox(height: 12),
            if (config.httpTTSList.isEmpty)
              Center(
                child: Text(
                  '暂无网络TTS服务\n点击右上角 + 号添加',
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    color: Theme.of(context).colorScheme.onSurfaceVariant,
                  ),
                ),
              )
            else ...[
              if (config.engine == TTSEngine.http)
                AdaptiveDropdownFormField<HttpTTS>(
                  key: ValueKey(config.selectedHttpTTS?.id),
                  isExpanded: true,
                  decoration: const InputDecoration(
                    labelText: '选择TTS服务',
                    border: OutlineInputBorder(),
                  ),
                  initialValue: config.selectedHttpTTS,
                  items: config.httpTTSList
                      .where((voice) => voice.canPlay)
                      .map(
                        (tts) => DropdownMenuItem(
                          value: tts,
                          child: Text(
                            tts.name,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                      )
                      .toList(),
                  displayTextBuilder: (tts) => tts?.name,
                  onChanged: (value) => config.setSelectedHttpTTS(value),
                ),
              const SizedBox(height: 12),
              ...config.httpTTSList.map(
                (tts) => ListTile(
                  selected: config.selectedHttpTTS == tts,
                  title: Text(tts.name),
                  subtitle: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        tts.enabled
                            ? (speechEndpoint(tts.url)?.host ?? '地址无效，请编辑')
                            : '已停用',
                      ),
                      if (tts.hasLoginConfig && tts.enabled)
                        if (tts.loginSource case final source?)
                          LoginButtonWidget(bookSource: source, compact: true),
                    ],
                  ),
                  trailing: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      IconButton(
                        tooltip: '编辑 ${tts.name}',
                        icon: const Icon(Icons.edit),
                        onPressed: () => _editHttpTTS(tts),
                      ),
                      IconButton(
                        tooltip: '删除 ${tts.name}',
                        icon: const Icon(Icons.delete),
                        onPressed: () => _deleteHttpTTS(tts),
                      ),
                    ],
                  ),
                  onTap: tts.canPlay
                      ? () => config.setSelectedHttpTTS(tts)
                      : null,
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }

  Widget _buildOtherSettingsSection(TTSConfigProvider config) {
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text(
              '其他设置',
              style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold),
            ),
            const SizedBox(height: 12),
            SwitchListTile(
              title: const Text('自动播放下一章'),
              subtitle: const Text('章节朗读完成后自动播放下一章'),
              value: config.autoPlayNext,
              onChanged: (value) => config.setAutoPlayNext(value),
            ),
            SwitchListTile(
              title: const Text('保持屏幕常亮'),
              subtitle: const Text('朗读时防止屏幕休眠'),
              value: config.wakeLock,
              onChanged: (value) => config.setWakeLock(value),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildTestSection(TTSConfigProvider config) {
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text(
              '测试朗读',
              style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold),
            ),
            const SizedBox(height: 12),
            Row(
              children: [
                Expanded(
                  child: ElevatedButton(
                    onPressed: () => config.testTTS(
                      onError: (error) {
                        if (!mounted) return;
                        ScaffoldMessenger.of(
                          context,
                        ).showSnackBar(SnackBar(content: Text('试听失败: $error')));
                      },
                    ),
                    child: const Text('测试朗读'),
                  ),
                ),
                IconButton(
                  tooltip: '停止试听',
                  onPressed: config.stopPreview,
                  icon: const Icon(Icons.stop),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: ElevatedButton(
                    onPressed: () => config.resetToDefaults(),
                    style: ElevatedButton.styleFrom(
                      backgroundColor: Theme.of(context).colorScheme.error,
                      foregroundColor: Theme.of(context).colorScheme.onError,
                    ),
                    child: const Text('恢复默认'),
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _addHttpTTS() async {
    final provider = context.read<TTSConfigProvider>();
    final result = await context.pushToHttpTtsEdit(null);

    if (!mounted) return;
    if (result == true) {
      await provider.refreshHttpTTSList();
    }
  }

  Future<void> _editHttpTTS(HttpTTS httpTTS) async {
    final provider = context.read<TTSConfigProvider>();
    final result = await context.pushToHttpTtsEdit(httpTTS);

    if (!mounted) return;
    if (result == true) {
      await provider.refreshHttpTTSList();
    }
  }

  Future<void> _deleteHttpTTS(HttpTTS httpTTS) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('删除确认'),
        content: Text('确定要删除 "${httpTTS.name}" 吗？'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('取消'),
          ),
          TextButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('删除'),
          ),
        ],
      ),
    );

    if (!mounted) return;
    if (confirmed == true) {
      try {
        await context.read<TTSConfigProvider>().deleteHttpTTS(httpTTS.id);
        if (!mounted) return;
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(const SnackBar(content: Text('删除成功')));
      } catch (e) {
        if (!mounted) return;
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text('删除失败: $e')));
      }
    }
  }
}
