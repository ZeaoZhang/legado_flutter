import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'package:legado_ios/models/rss_source.dart';
import 'package:legado_ios/providers/rss_management_provider.dart';
import 'package:legado_ios/providers/rss_star_provider.dart';
import 'package:legado_ios/utils/app_router.dart';
import 'package:legado_ios/services/rss/rss_category_detector.dart';

class RssSourceEditScreen extends StatefulWidget {
  final RssSource? rssSource;

  final RssCategoryDetector? categoryDetector;

  const RssSourceEditScreen({super.key, this.rssSource, this.categoryDetector});

  @override
  State<RssSourceEditScreen> createState() => _RssSourceEditScreenState();
}

class _RssSourceEditScreenState extends State<RssSourceEditScreen>
    with SingleTickerProviderStateMixin {
  late TabController _tabController;
  final _formKey = GlobalKey<FormState>();
  bool _isLoading = false;
  late final List<Object?> _initialValues;
  bool _confirmingExit = false;

  // Basic info controllers
  late TextEditingController _sourceUrlController;
  late TextEditingController _sourceNameController;
  late TextEditingController _sourceIconController;
  late TextEditingController _sourceGroupController;
  late TextEditingController _sourceCommentController;
  bool _enabled = true;

  // Login controllers
  late TextEditingController _loginUrlController;
  late TextEditingController _loginUiController;
  late TextEditingController _loginCheckJsController;

  // 内容过滤 controllers
  final TextEditingController _contentWhitelistController =
      TextEditingController();
  final TextEditingController _contentBlacklistController =
      TextEditingController();
  final TextEditingController _shouldOverrideUrlLoadingController =
      TextEditingController();

  // Rules controllers
  late TextEditingController _ruleArticlesController;
  late TextEditingController _ruleNextPageController;
  late TextEditingController _ruleTitleController;
  late TextEditingController _rulePubDateController;
  late TextEditingController _ruleDescriptionController;
  late TextEditingController _ruleImageController;
  late TextEditingController _ruleLinkController;
  late TextEditingController _ruleContentController;

  // Advanced controllers
  late TextEditingController _headerController;
  late TextEditingController _jsLibController;
  late TextEditingController _styleController;
  late TextEditingController _injectJsController;
  late TextEditingController _concurrentRateController;
  late TextEditingController _sortUrlController;
  late TextEditingController _variableCommentController;
  bool _enabledCookieJar = true;
  bool _singleUrl = false;
  int _articleStyle = 0;
  int _contentRenderMode = 0;
  bool _enableJs = true;
  bool _loadWithBaseUrl = true;

  // 智能分类检测
  RssCategoryDetector? _categoryDetector;
  bool _isDetectingCategories = false;
  CategoryDetectionResult? _detectionResult;

  bool get _isEditing => widget.rssSource != null;

  RssCategoryDetector get _categoryDetectorInstance {
    return _categoryDetector ??=
        widget.categoryDetector ?? RssCategoryDetector();
  }

  // Imported rule-based origins may not be plain HTTP URLs. A rename must
  // not force the user to replace an unchanged source identifier.
  bool get _addressChanged =>
      _sourceUrlController.text != widget.rssSource?.sourceUrl;

  /// 解析并校验 HTTP/HTTPS URL
  Uri? _parseHttpUrl(String rawValue) {
    final normalized = rawValue.trim();
    if (normalized.isEmpty) {
      return null;
    }
    final uri = Uri.tryParse(normalized);
    if (uri == null || !uri.isAbsolute || uri.host.isEmpty) {
      return null;
    }
    final scheme = uri.scheme.toLowerCase();
    if (scheme != 'http' && scheme != 'https') {
      return null;
    }
    return uri;
  }

  @override
  void initState() {
    super.initState();
    _tabController = TabController(length: 5, vsync: this);
    _initializeControllers();

    _contentWhitelistController.text = widget.rssSource?.contentWhitelist ?? '';
    _contentBlacklistController.text = widget.rssSource?.contentBlacklist ?? '';
    _shouldOverrideUrlLoadingController.text =
        widget.rssSource?.shouldOverrideUrlLoading ?? '';
    _initialValues = _formValues;
  }

  List<Object?> get _formValues => [
    _sourceUrlController.text,
    _sourceNameController.text,
    _sourceIconController.text,
    _sourceGroupController.text,
    _sourceCommentController.text,
    _loginUrlController.text,
    _loginUiController.text,
    _loginCheckJsController.text,
    _ruleArticlesController.text,
    _ruleNextPageController.text,
    _ruleTitleController.text,
    _rulePubDateController.text,
    _ruleDescriptionController.text,
    _ruleImageController.text,
    _ruleLinkController.text,
    _ruleContentController.text,
    _headerController.text,
    _jsLibController.text,
    _styleController.text,
    _injectJsController.text,
    _concurrentRateController.text,
    _sortUrlController.text,
    _variableCommentController.text,
    _contentWhitelistController.text,
    _contentBlacklistController.text,
    _shouldOverrideUrlLoadingController.text,
    _enabled,
    _enabledCookieJar,
    _singleUrl,
    _articleStyle,
    _contentRenderMode,
    _enableJs,
    _loadWithBaseUrl,
  ];

  bool get _hasUnsavedChanges => !listEquals(_initialValues, _formValues);

  Future<void> _confirmDiscard() async {
    if (_isLoading || _confirmingExit) return;
    _confirmingExit = true;
    final discard = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('放弃未保存的修改？'),
        content: const Text('本次修改尚未保存，离开后将丢失。'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('继续编辑'),
          ),
          TextButton(
            onPressed: () => Navigator.pop(context, true),
            style: TextButton.styleFrom(
              foregroundColor: Theme.of(context).colorScheme.error,
            ),
            child: const Text('放弃修改'),
          ),
        ],
      ),
    );
    _confirmingExit = false;
    if (discard == true && mounted) Navigator.pop(context);
  }

  void _initializeControllers() {
    final source = widget.rssSource;

    // Basic info
    _sourceUrlController = TextEditingController(text: source?.sourceUrl ?? '');
    _sourceNameController = TextEditingController(
      text: source?.sourceName ?? '',
    );
    _sourceIconController = TextEditingController(
      text: source?.sourceIcon ?? '',
    );
    _sourceGroupController = TextEditingController(
      text: source?.sourceGroup ?? '',
    );
    _sourceCommentController = TextEditingController(
      text: source?.sourceComment ?? '',
    );
    _enabled = source?.enabled ?? true;

    // Login
    _loginUrlController = TextEditingController(text: source?.loginUrl ?? '');
    _loginUiController = TextEditingController(text: source?.loginUi ?? '');
    _loginCheckJsController = TextEditingController(
      text: source?.loginCheckJs ?? '',
    );

    // Rules
    _ruleArticlesController = TextEditingController(
      text: source?.ruleArticles ?? '',
    );
    _ruleNextPageController = TextEditingController(
      text: source?.ruleNextPage ?? '',
    );
    _ruleTitleController = TextEditingController(text: source?.ruleTitle ?? '');
    _rulePubDateController = TextEditingController(
      text: source?.rulePubDate ?? '',
    );
    _ruleDescriptionController = TextEditingController(
      text: source?.ruleDescription ?? '',
    );
    _ruleImageController = TextEditingController(text: source?.ruleImage ?? '');
    _ruleLinkController = TextEditingController(text: source?.ruleLink ?? '');
    _ruleContentController = TextEditingController(
      text: source?.ruleContent ?? '',
    );

    // Advanced
    _headerController = TextEditingController(text: source?.header ?? '');
    _jsLibController = TextEditingController(text: source?.jsLib ?? '');
    _styleController = TextEditingController(text: source?.style ?? '');
    _injectJsController = TextEditingController(text: source?.injectJs ?? '');
    _concurrentRateController = TextEditingController(
      text: source?.concurrentRate ?? '',
    );
    _sortUrlController = TextEditingController(text: source?.sortUrl ?? '');
    _variableCommentController = TextEditingController(
      text: source?.variableComment ?? '',
    );
    _enabledCookieJar = source?.enabledCookieJar ?? true;
    _singleUrl = source?.singleUrl ?? false;
    _articleStyle = source?.articleStyle ?? 0;
    _contentRenderMode = source?.contentRenderMode ?? 0;
    _enableJs = source?.enableJs ?? true;
    _loadWithBaseUrl = source?.loadWithBaseUrl ?? true;
  }

  @override
  void dispose() {
    _tabController.dispose();
    _sourceUrlController.dispose();
    _sourceNameController.dispose();
    _sourceIconController.dispose();
    _sourceGroupController.dispose();
    _sourceCommentController.dispose();
    _loginUrlController.dispose();
    _loginUiController.dispose();
    _loginCheckJsController.dispose();
    _ruleArticlesController.dispose();
    _ruleNextPageController.dispose();
    _ruleTitleController.dispose();
    _rulePubDateController.dispose();
    _ruleDescriptionController.dispose();
    _ruleImageController.dispose();
    _ruleLinkController.dispose();
    _ruleContentController.dispose();
    _headerController.dispose();
    _jsLibController.dispose();
    _styleController.dispose();
    _injectJsController.dispose();
    _concurrentRateController.dispose();
    _sortUrlController.dispose();
    _variableCommentController.dispose();
    _contentWhitelistController.dispose();
    _contentBlacklistController.dispose();
    _shouldOverrideUrlLoadingController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final backgroundColor = theme.scaffoldBackgroundColor;
    final scheme = theme.colorScheme;
    final border = UnderlineInputBorder(
      borderSide: BorderSide(color: scheme.outlineVariant),
    );

    final scaler = MediaQuery.textScalerOf(context);
    final tabHeight = (scaler.scale(22) + 16).clamp(48.0, double.infinity);
    final scaffold = Scaffold(
      appBar: AppBar(
        backgroundColor: backgroundColor,
        surfaceTintColor: Colors.transparent,
        elevation: 0,
        scrolledUnderElevation: 0,
        foregroundColor: scheme.onSurface,
        title: Text(_isEditing ? '编辑RSS源' : '添加RSS源'),
        bottom: TabBar(
          controller: _tabController,
          isScrollable: true,
          tabAlignment: TabAlignment.start,
          padding: const EdgeInsets.symmetric(horizontal: 20),
          dividerColor: scheme.outlineVariant,
          labelColor: scheme.onSurface,
          unselectedLabelColor: scheme.onSurfaceVariant,
          indicatorColor: scheme.onSurface,
          tabs: [
            for (final label in const ['基本信息', '规则设置', '高级设置', '登录设置', '内容过滤'])
              Tab(text: label, height: tabHeight),
          ],
        ),
        actions: [
          if (_isLoading)
            const Padding(
              padding: EdgeInsets.all(16),
              child: SizedBox(
                width: 20,
                height: 20,
                child: CircularProgressIndicator(strokeWidth: 2),
              ),
            )
          else
            IconButton(
              icon: const Icon(Icons.bug_report),
              tooltip: '调试规则',
              constraints: const BoxConstraints(minWidth: 48, minHeight: 48),
              onPressed: () {
                context.goToRssSourceDebug(_draft());
              },
            ),
          if (!_isLoading)
            if (scaler.scale(14) > 21)
              IconButton(
                tooltip: '保存',
                constraints: const BoxConstraints(minWidth: 48, minHeight: 48),
                onPressed: _save,
                icon: const Icon(Icons.check),
              )
            else
              TextButton(
                onPressed: _save,
                child: Text(
                  '保存',
                  style: TextStyle(
                    color: scheme.onSurface,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
        ],
      ),
      body: Theme(
        data: theme.copyWith(
          textSelectionTheme: theme.textSelectionTheme.copyWith(
            cursorColor: scheme.onSurface,
            selectionColor: scheme.onSurface.withValues(alpha: 0.18),
            selectionHandleColor: scheme.onSurface,
          ),
          inputDecorationTheme: theme.inputDecorationTheme.copyWith(
            filled: false,
            border: border,
            enabledBorder: border,
            focusedBorder: UnderlineInputBorder(
              borderSide: BorderSide(color: scheme.onSurface, width: 2),
            ),
            errorBorder: UnderlineInputBorder(
              borderSide: BorderSide(color: scheme.error),
            ),
            focusedErrorBorder: UnderlineInputBorder(
              borderSide: BorderSide(color: scheme.error, width: 2),
            ),
            floatingLabelStyle: WidgetStateTextStyle.resolveWith(
              (states) => TextStyle(
                color: states.contains(WidgetState.error)
                    ? scheme.error
                    : scheme.onSurfaceVariant,
              ),
            ),
            contentPadding: const EdgeInsets.symmetric(vertical: 12),
            helperMaxLines: 3,
            errorMaxLines: 3,
          ),
        ),
        child: Form(
          key: _formKey,
          onChanged: () => setState(() {}),
          child: TabBarView(
            controller: _tabController,
            children: [
              _buildBasicTab(),
              _buildRulesTab(),
              _buildAdvancedTab(),
              _buildLoginTab(),
              _buildFilterTab(),
            ],
          ),
        ),
      ),
    );
    return PopScope(
      canPop: !_isLoading && !_hasUnsavedChanges,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) _confirmDiscard();
      },
      child: AbsorbPointer(absorbing: _isLoading, child: scaffold),
    );
  }

  Widget _buildBasicTab() {
    return SingleChildScrollView(
      padding: const EdgeInsets.fromLTRB(20, 16, 20, 24),
      child: Column(
        children: [
          TextFormField(
            controller: _sourceNameController,
            decoration: const InputDecoration(
              labelText: '源名称 *',
              hintText: '例如：新浪新闻',
            ),
            validator: (value) {
              if (value == null || value.trim().isEmpty) {
                return '请输入源名称';
              }
              return null;
            },
          ),
          const SizedBox(height: 16),
          TextFormField(
            controller: _sourceUrlController,
            decoration: const InputDecoration(
              labelText: '源地址 *',
              hintText: '例如：https://rss.sina.com.cn/news.xml',
            ),
            validator: (value) {
              final normalized = value?.trim() ?? '';
              if (normalized.isEmpty) {
                return '请输入源地址';
              }
              if (_addressChanged && _parseHttpUrl(normalized) == null) {
                return '请输入有效的URL';
              }
              return null;
            },
          ),
          const SizedBox(height: 16),
          TextFormField(
            controller: _sourceIconController,
            decoration: const InputDecoration(
              labelText: '源图标',
              hintText: '图标URL（可选）',
            ),
          ),
          const SizedBox(height: 16),
          TextFormField(
            controller: _sourceGroupController,
            decoration: const InputDecoration(
              labelText: '分组',
              hintText: '多个分组用逗号分隔',
            ),
          ),
          const SizedBox(height: 16),
          TextFormField(
            controller: _sourceCommentController,
            decoration: const InputDecoration(
              labelText: '源注释',
              hintText: '对此RSS源的说明',
            ),
            maxLines: 3,
          ),
          const SizedBox(height: 16),
          // sortUrl 分类设置
          TextFormField(
            controller: _sortUrlController,
            decoration: InputDecoration(
              labelText: '分类URL',
              hintText: '分类1::url1&&分类2::url2',
              helperText: '格式：分类名::URL，多个用&&分隔',
              helperMaxLines: 6,
              suffixIcon: _isDetectingCategories
                  ? const Padding(
                      padding: EdgeInsets.all(12),
                      child: SizedBox(
                        width: 20,
                        height: 20,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      ),
                    )
                  : IconButton(
                      icon: const Icon(Icons.auto_fix_high),
                      tooltip: '智能检测分类',
                      constraints: const BoxConstraints(
                        minWidth: 48,
                        minHeight: 48,
                      ),
                      onPressed: _detectCategories,
                    ),
            ),
            maxLines: 5,
          ),
          // 检测结果提示
          if (_detectionResult != null) ...[
            const SizedBox(height: 8),
            _buildDetectionResultCard(),
          ],
          const SizedBox(height: 16),
          DropdownButtonFormField<int>(
            isExpanded: true,
            initialValue:
                const [
                  ContentRenderMode.auto,
                  ContentRenderMode.native,
                  ContentRenderMode.webView,
                ].contains(_contentRenderMode)
                ? _contentRenderMode
                : null,
            hint: Text('保留原模式（$_contentRenderMode）'),
            decoration: InputDecoration(
              labelText: '正文渲染',
              helperText: ContentRenderMode.getDescription(_contentRenderMode),
              helperMaxLines: 6,
            ),
            items: [
              DropdownMenuItem(
                value: ContentRenderMode.auto,
                child: Text(ContentRenderMode.getName(ContentRenderMode.auto)),
              ),
              DropdownMenuItem(
                value: ContentRenderMode.webView,
                child: Text(
                  ContentRenderMode.getName(ContentRenderMode.webView),
                ),
              ),
              DropdownMenuItem(
                value: ContentRenderMode.native,
                child: Text(
                  ContentRenderMode.getName(ContentRenderMode.native),
                ),
              ),
            ],
            onChanged: (value) {
              setState(() {
                _contentRenderMode = value ?? 0;
              });
            },
          ),
          const SizedBox(height: 16),
          SwitchListTile(
            contentPadding: EdgeInsets.zero,
            activeThumbColor: Theme.of(context).colorScheme.surface,
            activeTrackColor: Theme.of(context).colorScheme.onSurface,
            title: const Text('启用此RSS源'),
            value: _enabled,
            onChanged: (value) {
              setState(() {
                _enabled = value;
              });
            },
          ),
        ],
      ),
    );
  }

  Widget _buildRulesTab() {
    return SingleChildScrollView(
      padding: const EdgeInsets.fromLTRB(20, 16, 20, 24),
      child: Column(
        children: [
          DropdownButtonFormField<int>(
            isExpanded: true,
            initialValue: _articleStyle == 3 ? 3 : 0,
            decoration: const InputDecoration(labelText: '列表样式'),
            items: const [
              DropdownMenuItem(value: 0, child: Text('平衡')),
              DropdownMenuItem(value: 3, child: Text('紧凑')),
            ],
            onChanged: (value) {
              setState(() {
                _articleStyle = value ?? 0;
              });
            },
          ),
          const SizedBox(height: 16),
          TextFormField(
            controller: _ruleArticlesController,
            decoration: const InputDecoration(
              labelText: '列表规则',
              hintText: '用于提取文章列表的规则',
            ),
            maxLines: 3,
          ),
          const SizedBox(height: 16),
          TextFormField(
            controller: _ruleNextPageController,
            decoration: const InputDecoration(
              labelText: '下一页规则',
              hintText: '用于获取下一页链接的规则',
            ),
          ),
          const SizedBox(height: 16),
          TextFormField(
            controller: _ruleTitleController,
            decoration: const InputDecoration(
              labelText: '标题规则',
              hintText: '用于提取文章标题的规则',
            ),
          ),
          const SizedBox(height: 16),
          TextFormField(
            controller: _rulePubDateController,
            decoration: const InputDecoration(
              labelText: '发布日期规则',
              hintText: '用于提取发布时间的规则',
            ),
          ),
          const SizedBox(height: 16),
          TextFormField(
            controller: _ruleDescriptionController,
            decoration: const InputDecoration(
              labelText: '描述规则',
              hintText: '用于提取文章描述的规则',
            ),
          ),
          const SizedBox(height: 16),
          TextFormField(
            controller: _ruleImageController,
            decoration: const InputDecoration(
              labelText: '图片规则',
              hintText: '用于提取缩略图的规则',
            ),
          ),
          const SizedBox(height: 16),
          TextFormField(
            controller: _ruleLinkController,
            decoration: const InputDecoration(
              labelText: '链接规则',
              hintText: '用于提取文章链接的规则',
            ),
          ),
          const SizedBox(height: 16),
          TextFormField(
            controller: _ruleContentController,
            decoration: const InputDecoration(
              labelText: '正文规则',
              hintText: '用于提取文章正文的规则',
            ),
            maxLines: 4,
          ),
        ],
      ),
    );
  }

  Widget _buildAdvancedTab() {
    return SingleChildScrollView(
      padding: const EdgeInsets.fromLTRB(20, 16, 20, 24),
      child: Column(
        children: [
          TextFormField(
            controller: _headerController,
            decoration: const InputDecoration(
              labelText: '请求头',
              hintText: 'JSON格式或每行一个键值对',
            ),
            maxLines: 4,
          ),
          const SizedBox(height: 16),
          TextFormField(
            controller: _concurrentRateController,
            decoration: const InputDecoration(
              labelText: '并发率',
              hintText: '0表示无限制',
            ),
            keyboardType: TextInputType.number,
          ),
          const SizedBox(height: 16),
          SwitchListTile(
            contentPadding: EdgeInsets.zero,
            activeThumbColor: Theme.of(context).colorScheme.surface,
            activeTrackColor: Theme.of(context).colorScheme.onSurface,
            title: const Text('启用Cookie Jar'),
            subtitle: const Text('自动管理Cookie'),
            value: _enabledCookieJar,
            onChanged: (value) {
              setState(() {
                _enabledCookieJar = value;
              });
            },
          ),
          SwitchListTile(
            contentPadding: EdgeInsets.zero,
            activeThumbColor: Theme.of(context).colorScheme.surface,
            activeTrackColor: Theme.of(context).colorScheme.onSurface,
            title: const Text('单URL源'),
            subtitle: const Text('是否为单一URL的RSS源'),
            value: _singleUrl,
            onChanged: (value) {
              setState(() {
                _singleUrl = value;
              });
            },
          ),
          SwitchListTile(
            contentPadding: EdgeInsets.zero,
            activeThumbColor: Theme.of(context).colorScheme.surface,
            activeTrackColor: Theme.of(context).colorScheme.onSurface,
            title: const Text('启用JavaScript'),
            subtitle: const Text('允许执行JavaScript代码'),
            value: _enableJs,
            onChanged: (value) {
              setState(() {
                _enableJs = value;
              });
            },
          ),
          SwitchListTile(
            contentPadding: EdgeInsets.zero,
            activeThumbColor: Theme.of(context).colorScheme.surface,
            activeTrackColor: Theme.of(context).colorScheme.onSurface,
            title: const Text('使用BaseUrl加载'),
            subtitle: const Text('使用源地址作为基础URL'),
            value: _loadWithBaseUrl,
            onChanged: (value) {
              setState(() {
                _loadWithBaseUrl = value;
              });
            },
          ),
          const SizedBox(height: 16),
          TextFormField(
            controller: _jsLibController,
            decoration: const InputDecoration(
              labelText: 'JavaScript库',
              hintText: '自定义JavaScript代码库',
            ),
            maxLines: 5,
          ),
          const SizedBox(height: 16),
          TextFormField(
            controller: _styleController,
            decoration: const InputDecoration(
              labelText: 'WebView样式',
              hintText: 'CSS样式代码',
            ),
            maxLines: 4,
          ),
          const SizedBox(height: 16),
          TextFormField(
            controller: _injectJsController,
            decoration: const InputDecoration(
              labelText: '注入JavaScript',
              hintText: '注入到页面的JavaScript代码',
            ),
            maxLines: 4,
          ),
        ],
      ),
    );
  }

  Widget _buildLoginTab() {
    return SingleChildScrollView(
      padding: const EdgeInsets.fromLTRB(20, 16, 20, 24),
      child: Column(
        children: [
          TextFormField(
            controller: _loginUrlController,
            decoration: const InputDecoration(
              labelText: '登录地址',
              hintText: '需要登录时的登录URL',
            ),
          ),
          const SizedBox(height: 16),
          TextFormField(
            controller: _loginUiController,
            decoration: const InputDecoration(
              labelText: '登录UI配置',
              hintText: 'JSON格式的登录表单配置',
            ),
            maxLines: 8,
          ),
          const SizedBox(height: 16),
          TextFormField(
            controller: _loginCheckJsController,
            decoration: const InputDecoration(
              labelText: '登录检测JavaScript',
              hintText: '检测是否已登录的JavaScript代码',
            ),
            maxLines: 5,
          ),
        ],
      ),
    );
  }

  Widget _buildFilterTab() {
    return SingleChildScrollView(
      padding: const EdgeInsets.fromLTRB(20, 16, 20, 24),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text(
            '内容过滤规则',
            style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold),
          ),
          const SizedBox(height: 8),
          Text(
            '用于过滤广告、追踪脚本等不需要的内容。支持逗号或换行分隔多个规则。',
            style: TextStyle(
              color: Theme.of(context).colorScheme.onSurfaceVariant,
              fontSize: 12,
            ),
          ),
          const SizedBox(height: 16),

          // 内容白名单
          TextFormField(
            controller: _contentWhitelistController,
            decoration: const InputDecoration(
              labelText: '内容白名单',
              hintText:
                  '只允许加载这些 URL（留空则不限制）\n示例：example.com,cdn.example.com,regex:.*\\.jpg',
              helperText: '支持普通字符串匹配和 regex: 前缀的正则表达式',
            ),
            maxLines: 5,
          ),
          const SizedBox(height: 16),

          // 内容黑名单
          TextFormField(
            controller: _contentBlacklistController,
            decoration: const InputDecoration(
              labelText: '内容黑名单',
              hintText:
                  '拦截这些 URL（优先级高于白名单）\n示例：ads.com,tracker.io,regex:.*\\.ad\\.',
              helperText: '支持普通字符串匹配和 regex: 前缀的正则表达式',
            ),
            maxLines: 5,
          ),
          const SizedBox(height: 16),

          // URL 拦截 JavaScript
          TextFormField(
            controller: _shouldOverrideUrlLoadingController,
            decoration: const InputDecoration(
              labelText: 'URL 拦截 JavaScript',
              hintText:
                  '返回 true 拦截，false 允许\n示例：url.includes("ads") || url.includes("tracker")',
              helperText: 'JavaScript 代码，可使用 url 变量。返回 true 表示拦截此 URL',
            ),
            maxLines: 8,
          ),
          const SizedBox(height: 16),

          // 帮助文本
          Builder(
            builder: (context) {
              final primaryColor = Theme.of(context).colorScheme.onSurface;
              return Container(
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: primaryColor.withValues(alpha: 0.1),
                  borderRadius: BorderRadius.circular(8),
                ),
                child: const Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text('使用提示', style: TextStyle(fontWeight: FontWeight.bold)),
                    SizedBox(height: 8),
                    Text('• 黑名单优先级高于白名单'),
                    Text('• 支持普通字符串包含匹配'),
                    Text('• 支持 regex: 前缀的正则表达式'),
                    Text('• JavaScript 中可使用 url 变量'),
                    Text('• 多个规则用逗号或换行分隔'),
                  ],
                ),
              );
            },
          ),
        ],
      ),
    );
  }

  /// 智能检测分类
  Future<void> _detectCategories() async {
    final sourceUrl = _sourceUrlController.text.trim();
    if (sourceUrl.isEmpty) {
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(const SnackBar(content: Text('请先输入源地址')));
      return;
    }

    setState(() {
      _isDetectingCategories = true;
      _detectionResult = null;
    });

    try {
      // 从 RSS URL 提取网站 URL
      final uri = _parseHttpUrl(sourceUrl);
      if (uri == null) {
        throw Exception('请输入有效的 HTTP/HTTPS URL');
      }
      final result = await _categoryDetectorInstance.detect(uri.origin);

      // 修复：异步返回后必须检查 mounted，避免 setState after dispose
      if (!mounted) return;

      setState(() {
        _detectionResult = result;
      });

      // 区分检测失败与未检测到分类
      if (!result.isSuccess) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('检测失败: ${result.error ?? "未知错误"}')),
        );
        return;
      }

      if (result.categories.isEmpty) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(const SnackBar(content: Text('未检测到分类')));
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text('检测失败: $e')));
      }
    } finally {
      if (mounted) {
        setState(() {
          _isDetectingCategories = false;
        });
      }
    }
  }

  /// 构建检测结果卡片
  Widget _buildDetectionResultCard() {
    final result = _detectionResult!;
    final primaryColor = Theme.of(context).colorScheme.onSurface;
    final errorColor = Theme.of(context).colorScheme.error;
    final hasError = !result.isSuccess;

    return Card(
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Wrap(
              spacing: 8,
              runSpacing: 4,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                Icon(
                  hasError
                      ? Icons.error_outline
                      : (result.isWordPress ? Icons.wordpress : Icons.language),
                  color: hasError ? errorColor : primaryColor,
                  size: 20,
                ),
                Text(
                  hasError
                      ? '检测失败'
                      : (result.isWordPress ? 'WordPress 博客' : '普通网站'),
                  style: TextStyle(
                    fontWeight: FontWeight.bold,
                    color: hasError ? errorColor : primaryColor,
                  ),
                ),
                if (!hasError && result.supportsPagination)
                  Chip(
                    label: const Text('支持分页'),
                    labelStyle: Theme.of(context).textTheme.labelSmall,
                    padding: EdgeInsets.zero,
                    materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
                  ),
              ],
            ),
            // 错误信息显示
            if (hasError && result.error != null) ...[
              const SizedBox(height: 8),
              Text(
                result.error!,
                style: TextStyle(fontSize: 12, color: errorColor),
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
              ),
            ],
            if (!hasError && result.feedUrl != null) ...[
              const SizedBox(height: 8),
              Text(
                'Feed: ${result.feedUrl}',
                style: Theme.of(context).textTheme.bodySmall,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
            ],
            if (!hasError && result.categories.isNotEmpty) ...[
              const SizedBox(height: 8),
              Text(
                '检测到 ${result.categories.length} 个分类：',
                style: const TextStyle(fontSize: 12),
              ),
              const SizedBox(height: 4),
              Wrap(
                spacing: 4,
                runSpacing: 4,
                children: result.categories.take(10).map((cat) {
                  return ActionChip(
                    avatar: const Icon(Icons.add, size: 16),
                    label: Text(cat.name),
                    tooltip: '添加分类：${cat.name}',
                    onPressed: () => _appendCategories([cat]),
                  );
                }).toList(),
              ),
              const SizedBox(height: 8),
              Row(
                children: [
                  Expanded(
                    child: OutlinedButton.icon(
                      icon: const Icon(Icons.add_circle_outline, size: 16),
                      label: const Text('添加全部'),
                      onPressed: () => _appendCategories(result.categories),
                    ),
                  ),
                  const SizedBox(width: 8),
                  IconButton(
                    icon: const Icon(Icons.close),
                    tooltip: '关闭分类检测结果',
                    constraints: const BoxConstraints(
                      minWidth: 48,
                      minHeight: 48,
                    ),
                    onPressed: () {
                      setState(() {
                        _detectionResult = null;
                      });
                    },
                  ),
                ],
              ),
            ],
          ],
        ),
      ),
    );
  }

  void _appendCategories(List<DetectedCategory> categories) {
    final result = _detectionResult!;
    final original = _sortUrlController.text;
    final messenger = ScaffoldMessenger.of(context);
    if (original.trimLeft().startsWith('<js>') ||
        original.trimLeft().startsWith('@js:')) {
      messenger.showSnackBar(
        const SnackBar(content: Text('当前分类由脚本生成，未修改脚本。请手动编辑分类规则。')),
      );
      return;
    }
    final existing = <String>{};
    for (final entry in original.split(RegExp(r'&&|\n'))) {
      final separator = entry.indexOf('::');
      if (separator >= 0) existing.add(entry.substring(separator + 2).trim());
    }
    final additions = <String>[];
    for (final category in categories) {
      final url = result.categoryUrl(category);
      if (existing.add(url.trim())) additions.add('${category.name}::$url');
    }
    if (additions.isNotEmpty) {
      final separator =
          original.trim().isEmpty || original.trimRight().endsWith('&&')
          ? ''
          : '&&';
      _sortUrlController.text = '$original$separator${additions.join('&&')}';
    }
    messenger.showSnackBar(
      SnackBar(
        content: Text(
          additions.isEmpty ? '分类已存在' : '已添加 ${additions.length} 个分类',
        ),
      ),
    );
  }

  // Preview and save must preserve the same draft, including opaque scripts,
  // legacy styles, and the distinction between empty and absent fields.
  RssSource _draft() {
    final source = widget.rssSource;
    String? field(TextEditingController controller, String? previous) {
      final text = controller.text;
      if (text == (previous ?? '')) return previous;
      return text.trim().isEmpty ? null : text;
    }

    return RssSource(
      sourceUrl: _addressChanged
          ? _sourceUrlController.text.trim()
          : _sourceUrlController.text,
      sourceName: _sourceNameController.text == source?.sourceName
          ? source!.sourceName
          : _sourceNameController.text.trim(),
      sourceIcon: field(_sourceIconController, source?.sourceIcon) ?? '',
      sourceGroup: field(_sourceGroupController, source?.sourceGroup),
      sourceComment: field(_sourceCommentController, source?.sourceComment),
      enabled: _enabled,
      sortUrl: field(_sortUrlController, source?.sortUrl),
      variableComment: field(
        _variableCommentController,
        source?.variableComment,
      ),
      loginUrl: field(_loginUrlController, source?.loginUrl),
      loginUi: field(_loginUiController, source?.loginUi),
      loginCheckJs: field(_loginCheckJsController, source?.loginCheckJs),
      coverDecodeJs: source?.coverDecodeJs,
      ruleArticles: field(_ruleArticlesController, source?.ruleArticles),
      ruleNextPage: field(_ruleNextPageController, source?.ruleNextPage),
      ruleTitle: field(_ruleTitleController, source?.ruleTitle),
      rulePubDate: field(_rulePubDateController, source?.rulePubDate),
      ruleDescription: field(
        _ruleDescriptionController,
        source?.ruleDescription,
      ),
      ruleImage: field(_ruleImageController, source?.ruleImage),
      ruleLink: field(_ruleLinkController, source?.ruleLink),
      ruleContent: field(_ruleContentController, source?.ruleContent),
      header: field(_headerController, source?.header),
      jsLib: field(_jsLibController, source?.jsLib),
      style: field(_styleController, source?.style),
      injectJs: field(_injectJsController, source?.injectJs),
      contentWhitelist: field(
        _contentWhitelistController,
        source?.contentWhitelist,
      ),
      contentBlacklist: field(
        _contentBlacklistController,
        source?.contentBlacklist,
      ),
      shouldOverrideUrlLoading: field(
        _shouldOverrideUrlLoadingController,
        source?.shouldOverrideUrlLoading,
      ),
      concurrentRate: field(_concurrentRateController, source?.concurrentRate),
      enabledCookieJar: _enabledCookieJar,
      singleUrl: _singleUrl,
      articleStyle: _articleStyle,
      contentRenderMode: _contentRenderMode,
      enableJs: _enableJs,
      loadWithBaseUrl: _loadWithBaseUrl,
      lastUpdateTime: DateTime.now().millisecondsSinceEpoch,
      customOrder: source?.customOrder ?? 0,
    );
  }

  Future<void> _save() async {
    if (_isLoading) return;
    // TabBarView may have unmounted the basic fields during rule editing.
    if (_sourceNameController.text.trim().isEmpty ||
        (_addressChanged &&
            _parseHttpUrl(_sourceUrlController.text.trim()) == null)) {
      _tabController.animateTo(0);
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(const SnackBar(content: Text('请填写源名称和有效的 HTTP/HTTPS 地址')));
      return;
    }
    if (!_formKey.currentState!.validate()) {
      return;
    }

    setState(() {
      _isLoading = true;
    });

    try {
      final rssSource = _draft();
      final provider = context.read<RSSManagementProvider>();
      final original = widget.rssSource;
      var updateOutcome = RssSourceUpdateOutcome.updated;
      if (original != null) {
        updateOutcome = await provider.updateRssSource(original, rssSource);
        if (mounted && original.sourceUrl != rssSource.sourceUrl) {
          await context.read<RssStarProvider?>()?.reloadStars();
        }
      } else {
        await provider.addRssSource(rssSource);
      }

      if (mounted) {
        final text =
            updateOutcome ==
                RssSourceUpdateOutcome.updatedWithVariableCleanupPending
            ? (provider.lastUpdateWarning ?? '订阅地址已更新，但模板变量需要检查')
            : (_isEditing ? '更新成功' : '添加成功');
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text(text)));
        Navigator.pop(context, rssSource);
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text('保存失败: $e')));
      }
    } finally {
      if (mounted) {
        setState(() {
          _isLoading = false;
        });
      }
    }
  }
}
