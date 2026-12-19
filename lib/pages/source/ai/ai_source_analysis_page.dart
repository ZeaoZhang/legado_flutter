import 'dart:async';
import 'dart:convert';
import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:legado_ios/pages/source/ai/ai_source_consent.dart';
import 'package:legado_ios/services/ai/multi_agent/multi_agent_service.dart';
import 'package:legado_ios/services/ai/multi_agent/shared/agent_base.dart';
import 'package:legado_ios/services/ai/multi_agent/shared/generation_context.dart';
import 'package:legado_ios/services/ai/multi_agent/orchestrator/orchestrator_agent.dart';
import 'package:legado_ios/apis/source/book_source_debug_service.dart';
import 'package:legado_ios/repositories/book_source_repository.dart';
import 'package:legado_ios/repositories/rss_source_repository.dart';
import 'package:legado_ios/models/book_source.dart';
import 'package:legado_ios/models/rss_source.dart';
import 'package:legado_ios/models/rss_source_compat.dart';
import 'package:legado_ios/ui/theme/app_spacing.dart';
import 'package:legado_ios/widgets/common/ios_navigation_back_button.dart';
import 'package:legado_ios/widgets/common/ios_style_widgets.dart';
import 'package:legado_ios/widgets/common/app_color_tokens.dart';
import 'package:legado_ios/utils/logger.dart';

/// AI 书源分析页面
///
/// 提供 AI 辅助生成书源和 RSS 源的功能
/// 支持一键复制、导入、测试
class AiSourceAnalysisPage extends StatefulWidget {
  const AiSourceAnalysisPage({super.key, this.createService});

  final MultiAgentSourceService Function(LLMConfig config)? createService;

  @override
  State<AiSourceAnalysisPage> createState() => _AiSourceAnalysisPageState();
}

class _AiSourceAnalysisPageState extends State<AiSourceAnalysisPage> {
  // 表单控制器
  final _apiKeyController = TextEditingController();
  final _baseUrlController = TextEditingController(
    text: 'https://api.openai.com/v1',
  );
  final _modelController = TextEditingController(text: 'gpt-4o');
  final _urlController = TextEditingController();
  final _testKeywordController = TextEditingController();

  // 服务
  MultiAgentSourceService? _service;
  StreamSubscription<GenerationProgress>? _progressSubscription;
  final _bookSourceRepository = BookSourceRepository();
  final _rssSourceRepository = RssSourceRepository.instance;
  final _debugService = BookSourceDebugService.instance;

  // 状态
  String? _configuredEndpoint;
  bool get _isConfigured => _configuredEndpoint != null;
  bool _confirmingUpload = false;
  bool _isGenerating = false;
  bool _isTesting = false;
  bool _isImporting = false;
  bool _showApiFields = true;
  String? _configuredModel;
  String? _configurationError;
  String? _generationInputError;
  ({String message, bool isError})? _resultFeedback;
  SourceType _sourceType = SourceType.book;
  String _statusMessage = '';
  GenerationPhase? _currentPhase;
  Map<String, dynamic>? _generatedSource;
  SourceType? _generatedType;
  String? _testResult;

  @override
  void dispose() {
    _apiKeyController.dispose();
    _baseUrlController.dispose();
    _modelController.dispose();
    _urlController.dispose();
    _testKeywordController.dispose();
    _progressSubscription?.cancel();
    _service?.dispose();
    super.dispose();
  }

  /// 配置 LLM
  void _configure() {
    if (_confirmingUpload || _isGenerating) return;
    final apiKey = _apiKeyController.text.trim();
    final baseUrl = _baseUrlController.text.trim();
    final model = _modelController.text.trim();

    if (apiKey.isEmpty) {
      setState(() => _configurationError = '请输入 API Key');
      return;
    }

    final config = LLMConfig(
      apiKey: apiKey,
      baseUrl: baseUrl.isEmpty ? 'https://api.openai.com/v1' : baseUrl,
      model: model.isEmpty ? 'gpt-4o' : model,
    );
    final endpoint = Uri.tryParse(config.baseUrl);
    if (endpoint == null ||
        endpoint.scheme != 'https' ||
        endpoint.host.isEmpty ||
        endpoint.authority.contains('@') ||
        endpoint.hasQuery ||
        endpoint.hasFragment) {
      setState(() {
        _configurationError = '请输入有效的 HTTPS API 地址（无凭据、查询参数或片段）';
      });
      return;
    }

    _service?.dispose();
    _service =
        widget.createService?.call(config) ??
        MultiAgentSourceService(llmConfig: config);

    FocusManager.instance.primaryFocus?.unfocus();
    setState(() {
      _configuredEndpoint = config.baseUrl;
      _configuredModel = config.model;
      _configurationError = null;
      if (_generationInputError == '请先配置 API') _generationInputError = null;
      _showApiFields = false;
    });
  }

  /// 生成源
  Future<void> _generate() async {
    if (_confirmingUpload || _isGenerating || _isTesting || _isImporting) {
      return;
    }
    final url = _urlController.text.trim();
    if (url.isEmpty) {
      setState(() => _generationInputError = '请输入网站 URL');
      return;
    }

    final service = _service;
    final endpoint = _configuredEndpoint;
    if (endpoint == null || service == null) {
      setState(() {
        _showApiFields = true;
        _generationInputError = '请先配置 API';
      });
      return;
    }

    final sourceType = _sourceType;
    final keyword = _testKeywordController.text.trim();
    final testKeyword = sourceType == SourceType.book
        ? (keyword.isEmpty ? '斗破苍穹' : keyword)
        : null;
    FocusManager.instance.primaryFocus?.unfocus();
    _confirmingUpload = true;
    final bool confirmed;
    try {
      confirmed = await confirmAiSourceUpload(
        context,
        endpoint: endpoint,
        targetUrl: url,
        testKeyword: testKeyword,
      );
    } finally {
      _confirmingUpload = false;
    }
    if (!mounted || !confirmed) return;

    setState(() {
      _isGenerating = true;
      _statusMessage = '正在准备生成…';
      _generationInputError = null;
      _currentPhase = GenerationPhase.starting;
      _generatedSource = null;
      _generatedType = null;
      _resultFeedback = null;
      _testResult = null;
    });

    // 监听进度
    _progressSubscription?.cancel();
    _progressSubscription = service.progressStream.listen((progress) {
      if (mounted) {
        setState(() {
          _currentPhase = progress.phase;
          _statusMessage = _getPhaseMessage(progress.phase);
        });
      }
    });

    try {
      final SourceGenerationResult result;
      if (sourceType == SourceType.book) {
        result = await service.generateBookSource(
          url: url,
          testKeyword: testKeyword,
        );
      } else {
        result = await service.generateRssSource(url: url);
      }
      if (!mounted) return;

      if (result.success && result.source != null) {
        setState(() {
          _generatedSource = result.source;
          _generatedType = sourceType;
          _statusMessage = '生成成功';
          _currentPhase = GenerationPhase.completed;
        });
      } else {
        setState(() {
          _statusMessage = result.error ?? '生成失败';
          _currentPhase = GenerationPhase.failed;
        });
      }
    } catch (e) {
      AppLogger.instance.error('[AiSourceAnalysisPage] 生成失败', e);
      if (!mounted) return;
      setState(() {
        _statusMessage = '生成失败，请重试';
        _currentPhase = GenerationPhase.failed;
      });
    } finally {
      _progressSubscription?.cancel();
      if (mounted) {
        setState(() {
          _isGenerating = false;
        });
      }
    }
  }

  /// 获取阶段显示文本
  String _getPhaseMessage(GenerationPhase phase) {
    switch (phase) {
      case GenerationPhase.starting:
        return '正在准备生成…';
      case GenerationPhase.analyzing:
        return '正在分析网站结构…';
      case GenerationPhase.generatingSearch:
        return '正在生成搜索规则…';
      case GenerationPhase.generatingBookInfo:
        return '正在生成详情规则…';
      case GenerationPhase.generatingToc:
        return '正在生成目录规则…';
      case GenerationPhase.generatingContent:
        return '正在生成正文规则…';
      case GenerationPhase.validating:
        return '正在验证规则…';
      case GenerationPhase.fixing:
        return '正在修复规则…';
      case GenerationPhase.completed:
        return '生成完成';
      case GenerationPhase.failed:
        return '生成失败';
      case GenerationPhase.cancelled:
        return '已取消';
    }
  }

  void _showResultFeedback(String message, {bool isError = false}) {
    if (!mounted) return;
    setState(() => _resultFeedback = (message: message, isError: isError));
  }

  Future<void> _copySource() async {
    final source = _generatedSource;
    if (source == null) return;

    try {
      final json = const JsonEncoder.withIndent('  ').convert(source);
      await Clipboard.setData(ClipboardData(text: json));
      if (identical(source, _generatedSource)) {
        _showResultFeedback('已复制到剪贴板');
      }
    } catch (e) {
      if (identical(source, _generatedSource)) {
        _showResultFeedback('复制失败：$e', isError: true);
      }
    }
  }

  Future<void> _importSource() async {
    final source = _generatedSource;
    final sourceType = _generatedType;
    if (source == null || sourceType == null || _isImporting || _isTesting) {
      return;
    }

    setState(() {
      _isImporting = true;
      _resultFeedback = null;
    });
    try {
      if (sourceType == SourceType.book) {
        final book = BookSource.fromJson(source);
        if (book.bookSourceUrl.trim().isEmpty) {
          _showResultFeedback('缺少书源地址，无法导入', isError: true);
          return;
        }
        await _bookSourceRepository.insertOrUpdateBookSource(book);
        _showResultFeedback('书源已导入');
      } else {
        // The generator emits camelCase, while the RSS model reads snake_case.
        final rss = RssSource.fromJson(
          RssSourceCompat.normalizeMapWithValues({
            ...source,
            if (source['ruleDate'] case final date?)
              if (!source.containsKey('rulePubDate') &&
                  !source.containsKey('rule_pub_date'))
                'rulePubDate': date,
          }),
        );
        if (rss.sourceUrl.trim().isEmpty) {
          _showResultFeedback('缺少 RSS 源地址，无法导入', isError: true);
          return;
        }
        await _rssSourceRepository.insertOrUpdate(rss);
        _showResultFeedback('RSS 源已导入');
      }
    } catch (e) {
      _showResultFeedback('导入失败：$e', isError: true);
    } finally {
      if (mounted) setState(() => _isImporting = false);
    }
  }

  Future<void> _testSource() async {
    final source = _generatedSource;
    if (source == null ||
        _generatedType != SourceType.book ||
        _isTesting ||
        _isImporting) {
      return;
    }

    setState(() {
      _isTesting = true;
      _testResult = null;
    });

    try {
      final keyword = _testKeywordController.text.trim();
      final result = await _debugService.startDebugSession(
        BookSource.fromJson(source),
        customInput: keyword.isEmpty ? '斗破苍穹' : keyword,
        config: const DebugConfig(timeout: Duration(seconds: 30)),
      );
      if (!mounted) return;
      final firstFailure = result.logs
          .where((l) => l.status == DebugStepStatus.failed)
          .firstOrNull;
      setState(() {
        _testResult = result.isSuccessful
            ? '测试通过'
            : firstFailure != null
            ? '测试失败：${firstFailure.message}'
            : '测试失败';
      });
    } catch (e) {
      AppLogger.instance.error('[AiSourceAnalysisPage] 测试失败', e);
      if (mounted) setState(() => _testResult = '测试异常：$e');
    } finally {
      if (mounted) setState(() => _isTesting = false);
    }
  }

  void _clearResult() {
    setState(() {
      _generatedSource = null;
      _generatedType = null;
      _currentPhase = null;
      _statusMessage = '';
      _resultFeedback = null;
      _testResult = null;
    });
  }

  @override
  Widget build(BuildContext context) {
    final backgroundColor = Theme.of(context).scaffoldBackgroundColor;

    return Scaffold(
      backgroundColor: backgroundColor,
      body: CustomScrollView(
        keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
        slivers: [
          CupertinoSliverNavigationBar(
            largeTitle: const Text('AI 书源生成'),
            leading: iosNavigationBackButton(context),
            backgroundColor: backgroundColor,
            border: null,
          ),
          SliverSafeArea(
            top: false,
            sliver: SliverToBoxAdapter(
              child: Center(
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 640),
                  child: Padding(
                    padding: const EdgeInsets.fromLTRB(
                      AppSpacing.md,
                      AppSpacing.sm,
                      AppSpacing.md,
                      AppSpacing.xl,
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        _buildApiConfig(),
                        const SizedBox(height: AppSpacing.lg),
                        _buildGenerator(),
                        if (_generatedSource case final source?) ...[
                          const SizedBox(height: AppSpacing.lg),
                          _buildResult(source),
                        ],
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildApiConfig() {
    return _SourceFormSection(
      title: 'AI 服务',
      children: [
        IOSListTile(
          title: 'API 配置',
          subtitle: _isConfigured ? '已配置 · $_configuredModel' : '未配置',
          showChevron: false,
          trailing: ExcludeSemantics(
            child: Icon(
              _showApiFields
                  ? CupertinoIcons.chevron_up
                  : CupertinoIcons.chevron_down,
              size: 15,
              color: Theme.of(context).colorScheme.onSurfaceVariant,
            ),
          ),
          contentPadding: const EdgeInsets.symmetric(
            horizontal: AppSpacing.md,
            vertical: AppSpacing.sm,
          ),
          onTap: _isGenerating
              ? null
              : () {
                  FocusManager.instance.primaryFocus?.unfocus();
                  setState(() => _showApiFields = !_showApiFields);
                },
        ),
        if (_showApiFields) ...[
          _SourceInput(
            key: const Key('ai-source-api-key'),
            label: 'API Key',
            controller: _apiKeyController,
            placeholder: '输入你的 API Key',
            obscureText: true,
            enabled: !_isGenerating,
            textInputAction: TextInputAction.next,
          ),
          _SourceInput(
            label: 'API 地址',
            controller: _baseUrlController,
            keyboardType: TextInputType.url,
            enabled: !_isGenerating,
            textInputAction: TextInputAction.next,
          ),
          _SourceInput(
            label: '模型',
            controller: _modelController,
            enabled: !_isGenerating,
            onSubmitted: (_) => _configure(),
          ),
          if (_configurationError case final error?)
            Padding(
              padding: const EdgeInsets.fromLTRB(
                AppSpacing.md,
                AppSpacing.sm,
                AppSpacing.md,
                0,
              ),
              child: _SourceStatus(message: error, isError: true),
            ),
          Align(
            alignment: AlignmentDirectional.centerStart,
            child: IOSTextButton(
              label: '保存配置',
              onPressed: _isGenerating ? null : _configure,
            ),
          ),
        ],
      ],
    );
  }

  Widget _buildGenerator() {
    final scheme = Theme.of(context).colorScheme;
    final busy = _isGenerating || _isTesting || _isImporting;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _SourceFormSection(
          title: '生成来源',
          children: [
            Padding(
              padding: const EdgeInsets.all(AppSpacing.sm),
              child: SizedBox(
                width: double.infinity,
                child: CupertinoSlidingSegmentedControl<SourceType>(
                  groupValue: _sourceType,
                  disabledChildren: busy
                      ? SourceType.values.toSet()
                      : const <SourceType>{},
                  backgroundColor: scheme.surfaceContainer,
                  thumbColor: scheme.surface,
                  onValueChanged: (value) {
                    if (value == null || busy) return;
                    setState(() => _sourceType = value);
                  },
                  children: const {
                    SourceType.book: _SourceSegment(label: '书源'),
                    SourceType.rss: _SourceSegment(label: 'RSS 源'),
                  },
                ),
              ),
            ),
            _SourceInput(
              key: const Key('ai-source-website'),
              label: '网站地址',
              controller: _urlController,
              placeholder: 'https://example.com',
              keyboardType: TextInputType.url,
              enabled: !busy,
              textInputAction: _sourceType == SourceType.book
                  ? TextInputAction.next
                  : TextInputAction.done,
              onSubmitted: _sourceType == SourceType.rss
                  ? (_) => _generate()
                  : null,
              onChanged: (_) {
                if (_generationInputError != null) {
                  setState(() => _generationInputError = null);
                }
              },
            ),
            if (_sourceType == SourceType.book)
              _SourceInput(
                key: const Key('ai-source-keyword'),
                label: '测试关键词',
                controller: _testKeywordController,
                placeholder: '可选，默认：斗破苍穹',
                keyboardType: TextInputType.text,
                enabled: !busy,
                onSubmitted: (_) => _generate(),
              ),
          ],
        ),
        const SizedBox(height: AppSpacing.sm),
        if (_generationInputError case final error?) ...[
          _SourceStatus(message: error, isError: true),
          const SizedBox(height: AppSpacing.sm),
        ],
        if (_isGenerating || _currentPhase == GenerationPhase.failed) ...[
          _SourceStatus(
            key: const Key('ai-source-generation-status'),
            message: _statusMessage,
            isError: _currentPhase == GenerationPhase.failed,
            isLoading: _isGenerating,
          ),
          const SizedBox(height: AppSpacing.sm),
        ],
        if (!_isGenerating)
          if (_generatedSource != null)
            IOSTextButton(label: '开始生成', onPressed: busy ? null : _generate)
          else
            IOSFilledButton(label: '开始生成', onPressed: busy ? null : _generate),
      ],
    );
  }

  Widget _buildResult(Map<String, dynamic> source) {
    final theme = Theme.of(context);
    final isBook = _generatedType == SourceType.book;
    final isBusy = _isTesting || _isImporting;
    final name = isBook
        ? source['bookSourceName']?.toString()
        : (source['sourceName'] ?? source['source_name'])?.toString();
    final url = isBook
        ? source['bookSourceUrl']?.toString()
        : (source['sourceUrl'] ?? source['source_url'])?.toString();

    return _SourceFormSection(
      title: isBook ? '生成的书源' : '生成的 RSS 源',
      children: [
        Padding(
          padding: const EdgeInsetsDirectional.fromSTEB(
            AppSpacing.md,
            AppSpacing.sm,
            AppSpacing.sm,
            AppSpacing.sm,
          ),
          child: Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      name?.isNotEmpty == true ? name! : '生成成功',
                      style: theme.textTheme.titleMedium,
                    ),
                    if (url?.isNotEmpty == true)
                      Text(
                        url!,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: theme.textTheme.bodyMedium?.copyWith(
                          color: theme.colorScheme.onSurfaceVariant,
                        ),
                      ),
                  ],
                ),
              ),
              const SizedBox(width: AppSpacing.xs),
              CupertinoButton(
                minimumSize: const Size(44, 44),
                padding: EdgeInsets.zero,
                onPressed: isBusy ? null : _clearResult,
                child: Icon(
                  CupertinoIcons.xmark,
                  semanticLabel: '清除生成结果',
                  color: isBusy
                      ? theme.disabledColor
                      : theme.colorScheme.onSurfaceVariant,
                  size: 18,
                ),
              ),
            ],
          ),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(
            AppSpacing.md,
            AppSpacing.sm,
            AppSpacing.md,
            AppSpacing.sm,
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              if (_testResult case final result?)
                _SourceStatus(message: result, isError: result != '测试通过'),
              if (_resultFeedback case final feedback?)
                _SourceStatus(
                  message: feedback.message,
                  isError: feedback.isError,
                ),
              if (_isTesting)
                const _SourceStatus(message: '正在测试…', isLoading: true),
              if (_isImporting)
                const _SourceStatus(message: '正在导入…', isLoading: true),
              const SizedBox(height: AppSpacing.sm),
              IOSFilledButton(
                label: '导入',
                onPressed: isBusy ? null : _importSource,
              ),
              Wrap(
                alignment: WrapAlignment.center,
                children: [
                  IOSTextButton(label: '复制', onPressed: _copySource),
                  if (isBook)
                    IOSTextButton(
                      label: '测试',
                      onPressed: isBusy ? null : _testSource,
                    ),
                ],
              ),
            ],
          ),
        ),
      ],
    );
  }
}

class _SourceFormSection extends StatelessWidget {
  const _SourceFormSection({required this.title, required this.children});

  final String title;
  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final tokens = AppColorTokens.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(
            AppSpacing.md,
            0,
            AppSpacing.md,
            AppSpacing.sm,
          ),
          child: Semantics(
            header: true,
            child: Text(
              title,
              style: theme.textTheme.titleSmall?.copyWith(
                color: theme.colorScheme.onSurfaceVariant,
              ),
            ),
          ),
        ),
        DecoratedBox(
          decoration: BoxDecoration(
            color: tokens.cardBackground,
            borderRadius: BorderRadius.circular(12),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              for (var i = 0; i < children.length; i++) ...[
                if (i > 0)
                  Divider(
                    height: 1,
                    thickness: 0.5,
                    indent: AppSpacing.md,
                    endIndent: AppSpacing.md,
                    color: tokens.separator,
                  ),
                children[i],
              ],
            ],
          ),
        ),
      ],
    );
  }
}

class _SourceSegment extends StatelessWidget {
  const _SourceSegment({required this.label});

  final String label;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return ConstrainedBox(
      constraints: const BoxConstraints(minHeight: 44),
      child: Padding(
        padding: const EdgeInsets.symmetric(
          horizontal: AppSpacing.sm,
          vertical: AppSpacing.xs,
        ),
        child: Center(
          child: Text(
            label,
            textAlign: TextAlign.center,
            style: theme.textTheme.titleSmall?.copyWith(
              color: theme.colorScheme.onSurface,
            ),
          ),
        ),
      ),
    );
  }
}

class _SourceInput extends StatelessWidget {
  const _SourceInput({
    super.key,
    required this.label,
    required this.controller,
    required this.enabled,
    this.placeholder,
    this.obscureText = false,
    this.keyboardType = TextInputType.text,
    this.textInputAction = TextInputAction.done,
    this.onChanged,
    this.onSubmitted,
  });

  final String label;
  final TextEditingController controller;
  final bool enabled;
  final String? placeholder;
  final bool obscureText;
  final TextInputType keyboardType;
  final TextInputAction textInputAction;
  final ValueChanged<String>? onChanged;
  final ValueChanged<String>? onSubmitted;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final labelStyle = theme.textTheme.bodyMedium?.copyWith(
      color: scheme.onSurfaceVariant,
    );
    final inputStyle = theme.textTheme.bodyLarge?.copyWith(
      color: enabled ? scheme.onSurface : scheme.onSurfaceVariant,
    );

    return Padding(
      padding: const EdgeInsets.fromLTRB(
        AppSpacing.md,
        AppSpacing.sm,
        AppSpacing.md,
        AppSpacing.xs,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          ExcludeSemantics(child: Text(label, style: labelStyle)),
          Semantics(
            label: label,
            child: ConstrainedBox(
              constraints: const BoxConstraints(minHeight: 44),
              child: CupertinoTextField(
                controller: controller,
                placeholder: placeholder,
                obscureText: obscureText,
                enabled: enabled,
                keyboardType: keyboardType,
                textInputAction: textInputAction,
                autocorrect: false,
                enableSuggestions: false,
                smartDashesType: SmartDashesType.disabled,
                smartQuotesType: SmartQuotesType.disabled,
                onChanged: onChanged,
                onSubmitted: onSubmitted,
                decoration: null,
                padding: const EdgeInsets.symmetric(vertical: AppSpacing.sm),
                style: inputStyle,
                placeholderStyle: inputStyle?.copyWith(
                  color: scheme.onSurfaceVariant,
                ),
                cursorColor: scheme.primary,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _SourceStatus extends StatelessWidget {
  const _SourceStatus({
    super.key,
    required this.message,
    this.isError = false,
    this.isLoading = false,
  });

  final String message;
  final bool isError;
  final bool isLoading;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final color = isError ? scheme.onErrorContainer : scheme.onSurfaceVariant;
    return DecoratedBox(
      decoration: BoxDecoration(
        color: isError ? scheme.errorContainer : scheme.surfaceContainerLow,
        borderRadius: BorderRadius.circular(10),
      ),
      child: Padding(
        padding: const EdgeInsets.symmetric(
          vertical: AppSpacing.sm,
          horizontal: AppSpacing.md,
        ),
        child: Semantics(
          liveRegion: true,
          child: Row(
            children: [
              ExcludeSemantics(
                child: isLoading
                    ? CupertinoActivityIndicator(radius: 8, color: color)
                    : Icon(
                        isError
                            ? CupertinoIcons.exclamationmark_circle
                            : CupertinoIcons.checkmark_circle,
                        color: color,
                        size: 17,
                      ),
              ),
              const SizedBox(width: AppSpacing.sm),
              Expanded(
                child: Text(
                  message,
                  style: theme.textTheme.bodyMedium?.copyWith(color: color),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
