import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'package:go_router/go_router.dart';
import 'package:legado_ios/apis/source/book_source_debug_service.dart';
import 'package:legado_ios/models/book_source.dart';
import 'package:legado_ios/models/anti_crawler_config.dart';
import 'package:legado_ios/providers/book_source_provider.dart';
import 'package:legado_ios/utils/app_router.dart';
import 'package:legado_ios/utils/book_source_rule_validator.dart';
import 'package:legado_ios/pages/login/login_button_widget.dart';
import 'package:legado_ios/services/login/source_credential_store.dart';
import 'package:legado_ios/widgets/common/app_color_tokens.dart';
import 'package:legado_ios/widgets/common/ios_style_widgets.dart';
import 'package:legado_ios/widgets/source/book_source_widgets.dart';

/// 书源编辑页面
/// iOS 原生风格设计，使用分段选择器切换不同配置页
class SourceEditScreen extends StatefulWidget {
  final String? sourceUrl;

  const SourceEditScreen({super.key, this.sourceUrl});

  @override
  State<SourceEditScreen> createState() => _SourceEditScreenState();
}

class _SourceEditScreenState extends State<SourceEditScreen> {
  final _formKey = GlobalKey<FormState>();
  int _selectedSegment = 0;

  // 基本信息控制器
  final _nameController = TextEditingController();
  final _urlController = TextEditingController();
  final _groupController = TextEditingController();
  final _commentController = TextEditingController();
  final _bookUrlPatternController = TextEditingController();
  final _customOrderController = TextEditingController();
  final _weightController = TextEditingController();

  // 高级设置控制器
  final _searchUrlController = TextEditingController();
  final _exploreUrlController = TextEditingController();
  final _exploreScreenController = TextEditingController();
  final _headerController = TextEditingController();
  final _jsLibController = TextEditingController();
  final _variableCommentController = TextEditingController();
  final _concurrentRateController = TextEditingController();
  final _webViewDelayTimeController = TextEditingController();
  final _coverDecodeJsController = TextEditingController();

  // 登录配置控制器
  final _loginUrlController = TextEditingController();
  final _loginUiController = TextEditingController();
  final _loginCheckJsController = TextEditingController();

  // 搜索规则控制器
  final _searchCheckKeyWordController = TextEditingController();
  final _searchBookListController = TextEditingController();
  final _searchNameController = TextEditingController();
  final _searchAuthorController = TextEditingController();
  final _searchKindController = TextEditingController();
  final _searchWordCountController = TextEditingController();
  final _searchLastChapterController = TextEditingController();
  final _searchUpdateTimeController = TextEditingController();
  final _searchIntroController = TextEditingController();
  final _searchCoverUrlController = TextEditingController();
  final _searchBookUrlController = TextEditingController();

  // 发现规则控制器
  final _exploreBookListController = TextEditingController();
  final _exploreNameController = TextEditingController();
  final _exploreAuthorController = TextEditingController();
  final _exploreKindController = TextEditingController();
  final _exploreWordCountController = TextEditingController();
  final _exploreLastChapterController = TextEditingController();
  final _exploreUpdateTimeController = TextEditingController();
  final _exploreIntroController = TextEditingController();
  final _exploreCoverUrlController = TextEditingController();
  final _exploreBookUrlController = TextEditingController();

  // 详情规则控制器
  final _bookInfoInitController = TextEditingController();
  final _bookInfoNameController = TextEditingController();
  final _bookInfoAuthorController = TextEditingController();
  final _bookInfoKindController = TextEditingController();
  final _bookInfoWordCountController = TextEditingController();
  final _bookInfoLastChapterController = TextEditingController();
  final _bookInfoUpdateTimeController = TextEditingController();
  final _bookInfoIntroController = TextEditingController();
  final _bookInfoCoverUrlController = TextEditingController();
  final _bookInfoTocUrlController = TextEditingController();
  final _bookInfoCanReNameController = TextEditingController();
  final _bookInfoDownloadUrlsController = TextEditingController();

  // 目录规则控制器
  final _tocPreUpdateJsController = TextEditingController();
  final _tocChapterListController = TextEditingController();
  final _tocChapterNameController = TextEditingController();
  final _tocChapterUrlController = TextEditingController();
  final _tocFormatJsController = TextEditingController();
  final _tocIsVolumeController = TextEditingController();
  final _tocUpdateTimeController = TextEditingController();
  final _tocIsVipController = TextEditingController();
  final _tocIsPayController = TextEditingController();
  final _tocNextTocUrlController = TextEditingController();

  // 正文规则控制器
  final _contentController = TextEditingController();
  final _contentTitleController = TextEditingController();
  final _contentNextUrlController = TextEditingController();
  final _contentWebJsController = TextEditingController();
  final _contentSourceRegexController = TextEditingController();
  final _contentReplaceRegexController = TextEditingController();
  final _contentImageStyleController = TextEditingController();
  final _contentImageDecodeController = TextEditingController();
  final _contentPayActionController = TextEditingController();

  bool _enabled = true;
  bool _enabledExplore = true;
  bool _enabledCookieJar = true;
  bool _enableProxy = false;
  bool _rotateUserAgent = false;
  int _requestsPerMinute = 30;
  int _bookSourceType = 0;
  BookSource? _currentSource;
  bool _isModified = false;

  List<TextEditingController> get _allTextControllers => [
    _nameController,
    _urlController,
    _groupController,
    _commentController,
    _bookUrlPatternController,
    _customOrderController,
    _weightController,
    _searchUrlController,
    _exploreUrlController,
    _exploreScreenController,
    _headerController,
    _jsLibController,
    _variableCommentController,
    _concurrentRateController,
    _webViewDelayTimeController,
    _coverDecodeJsController,
    _loginUrlController,
    _loginUiController,
    _loginCheckJsController,
    _searchCheckKeyWordController,
    _searchBookListController,
    _searchNameController,
    _searchAuthorController,
    _searchKindController,
    _searchWordCountController,
    _searchLastChapterController,
    _searchUpdateTimeController,
    _searchIntroController,
    _searchCoverUrlController,
    _searchBookUrlController,
    _exploreBookListController,
    _exploreNameController,
    _exploreAuthorController,
    _exploreKindController,
    _exploreWordCountController,
    _exploreLastChapterController,
    _exploreUpdateTimeController,
    _exploreIntroController,
    _exploreCoverUrlController,
    _exploreBookUrlController,
    _bookInfoInitController,
    _bookInfoNameController,
    _bookInfoAuthorController,
    _bookInfoKindController,
    _bookInfoWordCountController,
    _bookInfoLastChapterController,
    _bookInfoUpdateTimeController,
    _bookInfoIntroController,
    _bookInfoCoverUrlController,
    _bookInfoTocUrlController,
    _bookInfoCanReNameController,
    _bookInfoDownloadUrlsController,
    _tocPreUpdateJsController,
    _tocChapterListController,
    _tocChapterNameController,
    _tocChapterUrlController,
    _tocFormatJsController,
    _tocIsVolumeController,
    _tocUpdateTimeController,
    _tocIsVipController,
    _tocIsPayController,
    _tocNextTocUrlController,
    _contentController,
    _contentTitleController,
    _contentNextUrlController,
    _contentWebJsController,
    _contentSourceRegexController,
    _contentReplaceRegexController,
    _contentImageStyleController,
    _contentImageDecodeController,
    _contentPayActionController,
  ];

  @override
  void initState() {
    super.initState();
    _addModificationListeners();
    if (widget.sourceUrl != null) {
      _loadSourceData();
    }
  }

  void _addModificationListeners() {
    for (final controller in _allTextControllers) {
      controller.addListener(_onModified);
    }
  }

  void _loadSourceData() {
    final provider = Provider.of<BookSourceProvider>(context, listen: false);
    _currentSource = provider.sources.cast<BookSource?>().firstWhere(
      (source) => source?.bookSourceUrl == widget.sourceUrl,
      orElse: () => null,
    );

    if (_currentSource != null) {
      _nameController.text = _currentSource!.bookSourceName;
      _urlController.text = _currentSource!.bookSourceUrl;
      _groupController.text = _currentSource!.bookSourceGroup ?? '';
      _commentController.text = _currentSource!.bookSourceComment ?? '';
      _bookUrlPatternController.text = _currentSource!.bookUrlPattern ?? '';
      _customOrderController.text = _currentSource!.customOrder == 0
          ? ''
          : _currentSource!.customOrder.toString();
      _weightController.text = _currentSource!.weight == 0
          ? ''
          : _currentSource!.weight.toString();
      _searchUrlController.text = _currentSource!.searchUrl ?? '';
      _exploreUrlController.text = _currentSource!.exploreUrl ?? '';
      _exploreScreenController.text = _currentSource!.exploreScreen ?? '';
      _headerController.text = _currentSource!.header ?? '';
      _jsLibController.text = _currentSource!.jsLib ?? '';
      _variableCommentController.text = _currentSource!.variableComment ?? '';
      _concurrentRateController.text = _currentSource!.concurrentRate ?? '';
      _webViewDelayTimeController.text =
          _currentSource!.webViewDelayTime?.toString() ?? '';
      _coverDecodeJsController.text = _currentSource!.coverDecodeJs ?? '';
      _loginUrlController.text = _currentSource!.loginUrl ?? '';
      _loginUiController.text = _currentSource!.loginUi ?? '';
      _loginCheckJsController.text = _currentSource!.loginCheckJs ?? '';
      _enabled = _currentSource!.enabled;
      _enabledExplore = _currentSource!.enabledExplore;
      _enabledCookieJar = _currentSource!.enabledCookieJar;
      _bookSourceType = _currentSource!.bookSourceType;

      final ruleSearch = _currentSource!.ruleSearch;
      _searchCheckKeyWordController.text = ruleSearch?.checkKeyWord ?? '';
      _searchBookListController.text = ruleSearch?.bookList ?? '';
      _searchNameController.text = ruleSearch?.name ?? '';
      _searchAuthorController.text = ruleSearch?.author ?? '';
      _searchKindController.text = ruleSearch?.kind ?? '';
      _searchWordCountController.text = ruleSearch?.wordCount ?? '';
      _searchLastChapterController.text = ruleSearch?.lastChapter ?? '';
      _searchUpdateTimeController.text = ruleSearch?.updateTime ?? '';
      _searchIntroController.text = ruleSearch?.intro ?? '';
      _searchCoverUrlController.text = ruleSearch?.coverUrl ?? '';
      _searchBookUrlController.text = ruleSearch?.bookUrl ?? '';

      final ruleExplore = _currentSource!.ruleExplore;
      _exploreBookListController.text = ruleExplore?.bookList ?? '';
      _exploreNameController.text = ruleExplore?.name ?? '';
      _exploreAuthorController.text = ruleExplore?.author ?? '';
      _exploreKindController.text = ruleExplore?.kind ?? '';
      _exploreWordCountController.text = ruleExplore?.wordCount ?? '';
      _exploreLastChapterController.text = ruleExplore?.lastChapter ?? '';
      _exploreUpdateTimeController.text = ruleExplore?.updateTime ?? '';
      _exploreIntroController.text = ruleExplore?.intro ?? '';
      _exploreCoverUrlController.text = ruleExplore?.coverUrl ?? '';
      _exploreBookUrlController.text = ruleExplore?.bookUrl ?? '';

      final ruleBookInfo = _currentSource!.ruleBookInfo;
      _bookInfoInitController.text = ruleBookInfo?.init ?? '';
      _bookInfoNameController.text = ruleBookInfo?.name ?? '';
      _bookInfoAuthorController.text = ruleBookInfo?.author ?? '';
      _bookInfoKindController.text = ruleBookInfo?.kind ?? '';
      _bookInfoWordCountController.text = ruleBookInfo?.wordCount ?? '';
      _bookInfoLastChapterController.text = ruleBookInfo?.lastChapter ?? '';
      _bookInfoUpdateTimeController.text = ruleBookInfo?.updateTime ?? '';
      _bookInfoIntroController.text = ruleBookInfo?.intro ?? '';
      _bookInfoCoverUrlController.text = ruleBookInfo?.coverUrl ?? '';
      _bookInfoTocUrlController.text = ruleBookInfo?.tocUrl ?? '';
      _bookInfoCanReNameController.text = ruleBookInfo?.canReName ?? '';
      _bookInfoDownloadUrlsController.text = ruleBookInfo?.downloadUrls ?? '';

      final ruleToc = _currentSource!.ruleToc;
      _tocPreUpdateJsController.text = ruleToc?.preUpdateJs ?? '';
      _tocChapterListController.text = ruleToc?.chapterList ?? '';
      _tocChapterNameController.text = ruleToc?.chapterName ?? '';
      _tocChapterUrlController.text = ruleToc?.chapterUrl ?? '';
      _tocFormatJsController.text = ruleToc?.formatJs ?? '';
      _tocIsVolumeController.text = ruleToc?.isVolume ?? '';
      _tocUpdateTimeController.text = ruleToc?.updateTime ?? '';
      _tocIsVipController.text = ruleToc?.isVip ?? '';
      _tocIsPayController.text = ruleToc?.isPay ?? '';
      _tocNextTocUrlController.text = ruleToc?.nextTocUrl ?? '';

      final ruleContent = _currentSource!.ruleContent;
      _contentController.text = ruleContent?.content ?? '';
      _contentTitleController.text = ruleContent?.title ?? '';
      _contentNextUrlController.text = ruleContent?.nextContentUrl ?? '';
      _contentWebJsController.text = ruleContent?.webJs ?? '';
      _contentSourceRegexController.text = ruleContent?.sourceRegex ?? '';
      _contentReplaceRegexController.text = ruleContent?.replaceRegex ?? '';
      _contentImageStyleController.text = ruleContent?.imageStyle ?? '';
      _contentImageDecodeController.text = ruleContent?.imageDecode ?? '';
      _contentPayActionController.text = ruleContent?.payAction ?? '';

      // 加载反爬虫配置
      if (_currentSource!.antiCrawlerConfig != null &&
          _currentSource!.antiCrawlerConfig!.isNotEmpty) {
        try {
          final config = AntiCrawlerConfig.fromJsonString(
            _currentSource!.antiCrawlerConfig!,
          );
          _enableProxy = config.enableProxy;
          _rotateUserAgent = config.rotateUserAgent;
          _requestsPerMinute = config.requestsPerMinute;
        } catch (e) {
          // 解析失败使用默认值
        }
      }

      _isModified = false;
    }
  }

  @override
  void dispose() {
    for (final controller in _allTextControllers) {
      controller.removeListener(_onModified);
      controller.dispose();
    }
    super.dispose();
  }

  void _onModified() {
    setState(() => _isModified = true);
  }

  Future<bool> _onWillPop() async {
    if (!_isModified) return true;

    final result = await showCupertinoDialog<bool>(
      context: context,
      builder: (context) => CupertinoAlertDialog(
        title: const Text('放弃修改？'),
        content: const Padding(
          padding: EdgeInsets.only(top: 8),
          child: Text('您有未保存的修改，确定要离开吗？'),
        ),
        actions: [
          CupertinoDialogAction(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('继续编辑'),
          ),
          CupertinoDialogAction(
            isDestructiveAction: true,
            onPressed: () => Navigator.pop(context, true),
            child: const Text('放弃修改'),
          ),
        ],
      ),
    );

    return result ?? false;
  }

  void _saveSource() async {
    if (!_formKey.currentState!.validate()) {
      return;
    }

    // 验证必填字段
    if (_nameController.text.trim().isEmpty) {
      _showToast('请输入书源名称');
      return;
    }
    if (_urlController.text.trim().isEmpty) {
      _showToast('请输入书源URL');
      return;
    }

    final source = _buildDraftSource();
    final validation = BookSourceRuleValidator.validate(source);
    if (validation.errors.isNotEmpty) {
      _showValidationDialog(validation.errors);
      return;
    }

    final provider = Provider.of<BookSourceProvider>(context, listen: false);

    try {
      if (_currentSource != null) {
        await provider.updateSource(source);
        if (!mounted) return;
        _showToast('书源更新成功');
      } else {
        await provider.addSource(source);
        if (!mounted) return;
        _showToast('书源添加成功');
      }

      if (!mounted) return;
      setState(() => _isModified = false);

      if (context.canPop()) {
        context.pop();
      } else {
        context.go(AppRouter.sourceList);
      }
    } catch (e) {
      if (!mounted) return;
      _showToast('保存失败: $e');
    }
  }

  BookSource _buildDraftSource() {
    // 构建反爬虫配置
    String? antiCrawlerConfigJson;
    if (_enableProxy || _rotateUserAgent || _requestsPerMinute != 30) {
      final config = AntiCrawlerConfig(
        enableProxy: _enableProxy,
        rotateUserAgent: _rotateUserAgent,
        requestsPerMinute: _requestsPerMinute,
      );
      antiCrawlerConfigJson = config.toJsonString();
    }

    return BookSource(
      bookSourceName: _nameController.text.trim(),
      bookSourceUrl: _urlController.text.trim(),
      bookSourceGroup: _groupController.text.trim().isEmpty
          ? null
          : _groupController.text.trim(),
      bookSourceComment: _commentController.text.trim().isEmpty
          ? null
          : _commentController.text.trim(),
      bookUrlPattern: _optionalText(_bookUrlPatternController),
      enabled: _enabled,
      enabledExplore: _enabledExplore,
      bookSourceType: _bookSourceType,
      customOrder: _optionalInt(_customOrderController) ?? 0,
      enabledCookieJar: _enabledCookieJar,
      concurrentRate: _optionalText(_concurrentRateController),
      webViewDelayTime: _optionalInt(_webViewDelayTimeController),
      weight: _optionalInt(_weightController) ?? 0,
      respondTime: _currentSource?.respondTime ?? 5000,
      lastUpdateTime: DateTime.now().millisecondsSinceEpoch,
      variableComment: _optionalText(_variableCommentController),
      jsLib: _optionalText(_jsLibController),
      header: _headerController.text.trim().isEmpty
          ? null
          : _headerController.text.trim(),
      loginUrl: _loginUrlController.text.trim().isEmpty
          ? null
          : _loginUrlController.text.trim(),
      loginUi: _loginUiController.text.trim().isEmpty
          ? null
          : _loginUiController.text.trim(),
      loginCheckJs: _loginCheckJsController.text.trim().isEmpty
          ? null
          : _loginCheckJsController.text.trim(),
      coverDecodeJs: _optionalText(_coverDecodeJsController),
      searchUrl: _searchUrlController.text.trim().isEmpty
          ? null
          : _searchUrlController.text.trim(),
      exploreUrl: _exploreUrlController.text.trim().isEmpty
          ? null
          : _exploreUrlController.text.trim(),
      exploreScreen: _optionalText(_exploreScreenController),
      ruleSearch: _buildSearchRule(),
      ruleExplore: _buildExploreRule(),
      ruleBookInfo: _buildBookInfoRule(),
      ruleToc: _buildTocRule(),
      ruleContent: _buildContentRule(),
      cookies: _currentSource?.cookies,
      antiCrawlerConfig: antiCrawlerConfigJson,
      variableStore: _currentSource?.bookSourceUrl == _urlController.text.trim()
          ? _currentSource?.variableStore
          : null,
      localVariables: true,
    );
  }

  void _showValidationDialog(List<String> errors) {
    showCupertinoDialog<void>(
      context: context,
      builder: (dialogContext) => CupertinoAlertDialog(
        title: const Text('规则校验未通过'),
        content: Padding(
          padding: const EdgeInsets.only(top: 8),
          child: Text(errors.take(6).join('\n')),
        ),
        actions: [
          CupertinoDialogAction(
            onPressed: () => Navigator.pop(dialogContext),
            child: const Text('返回修改'),
          ),
        ],
      ),
    );
  }

  void _showToast(String message) {
    showCupertinoDialog(
      context: context,
      barrierDismissible: true,
      builder: (dialogContext) {
        Future.delayed(const Duration(milliseconds: 1500), () {
          if (dialogContext.mounted && Navigator.of(dialogContext).canPop()) {
            Navigator.of(dialogContext).pop();
          }
        });
        return Center(
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 16),
            decoration: BoxDecoration(
              color: Colors.black.withValues(alpha: 0.7),
              borderRadius: BorderRadius.circular(12),
            ),
            child: Text(
              message,
              style: const TextStyle(color: Colors.white, fontSize: 15),
            ),
          ),
        );
      },
    );
  }

  String? _optionalText(TextEditingController controller) {
    final value = controller.text.trim();
    return value.isEmpty ? null : value;
  }

  int? _optionalInt(TextEditingController controller) {
    final value = controller.text.trim();
    return value.isEmpty ? null : int.tryParse(value);
  }

  bool _hasAnyText(Iterable<TextEditingController> controllers) {
    return controllers.any((controller) => controller.text.trim().isNotEmpty);
  }

  SearchRule? _buildSearchRule() {
    final controllers = [
      _searchCheckKeyWordController,
      _searchBookListController,
      _searchNameController,
      _searchAuthorController,
      _searchKindController,
      _searchWordCountController,
      _searchLastChapterController,
      _searchUpdateTimeController,
      _searchIntroController,
      _searchCoverUrlController,
      _searchBookUrlController,
    ];
    if (!_hasAnyText(controllers)) return null;
    return SearchRule(
      checkKeyWord: _optionalText(_searchCheckKeyWordController),
      bookList: _optionalText(_searchBookListController),
      name: _optionalText(_searchNameController),
      author: _optionalText(_searchAuthorController),
      kind: _optionalText(_searchKindController),
      wordCount: _optionalText(_searchWordCountController),
      lastChapter: _optionalText(_searchLastChapterController),
      updateTime: _optionalText(_searchUpdateTimeController),
      intro: _optionalText(_searchIntroController),
      coverUrl: _optionalText(_searchCoverUrlController),
      bookUrl: _optionalText(_searchBookUrlController),
    );
  }

  ExploreRule? _buildExploreRule() {
    final controllers = [
      _exploreBookListController,
      _exploreNameController,
      _exploreAuthorController,
      _exploreKindController,
      _exploreWordCountController,
      _exploreLastChapterController,
      _exploreUpdateTimeController,
      _exploreIntroController,
      _exploreCoverUrlController,
      _exploreBookUrlController,
    ];
    if (!_hasAnyText(controllers)) return null;
    return ExploreRule(
      bookList: _optionalText(_exploreBookListController),
      name: _optionalText(_exploreNameController),
      author: _optionalText(_exploreAuthorController),
      kind: _optionalText(_exploreKindController),
      wordCount: _optionalText(_exploreWordCountController),
      lastChapter: _optionalText(_exploreLastChapterController),
      updateTime: _optionalText(_exploreUpdateTimeController),
      intro: _optionalText(_exploreIntroController),
      coverUrl: _optionalText(_exploreCoverUrlController),
      bookUrl: _optionalText(_exploreBookUrlController),
    );
  }

  BookInfoRule? _buildBookInfoRule() {
    final controllers = [
      _bookInfoInitController,
      _bookInfoNameController,
      _bookInfoAuthorController,
      _bookInfoKindController,
      _bookInfoWordCountController,
      _bookInfoLastChapterController,
      _bookInfoUpdateTimeController,
      _bookInfoIntroController,
      _bookInfoCoverUrlController,
      _bookInfoTocUrlController,
      _bookInfoCanReNameController,
      _bookInfoDownloadUrlsController,
    ];
    if (!_hasAnyText(controllers)) return null;
    return BookInfoRule(
      init: _optionalText(_bookInfoInitController),
      name: _optionalText(_bookInfoNameController),
      author: _optionalText(_bookInfoAuthorController),
      kind: _optionalText(_bookInfoKindController),
      wordCount: _optionalText(_bookInfoWordCountController),
      lastChapter: _optionalText(_bookInfoLastChapterController),
      updateTime: _optionalText(_bookInfoUpdateTimeController),
      intro: _optionalText(_bookInfoIntroController),
      coverUrl: _optionalText(_bookInfoCoverUrlController),
      tocUrl: _optionalText(_bookInfoTocUrlController),
      canReName: _optionalText(_bookInfoCanReNameController),
      downloadUrls: _optionalText(_bookInfoDownloadUrlsController),
    );
  }

  TocRule? _buildTocRule() {
    final controllers = [
      _tocPreUpdateJsController,
      _tocChapterListController,
      _tocChapterNameController,
      _tocChapterUrlController,
      _tocFormatJsController,
      _tocIsVolumeController,
      _tocUpdateTimeController,
      _tocIsVipController,
      _tocIsPayController,
      _tocNextTocUrlController,
    ];
    if (!_hasAnyText(controllers)) return null;
    return TocRule(
      preUpdateJs: _optionalText(_tocPreUpdateJsController),
      chapterList: _optionalText(_tocChapterListController),
      chapterName: _optionalText(_tocChapterNameController),
      chapterUrl: _optionalText(_tocChapterUrlController),
      formatJs: _optionalText(_tocFormatJsController),
      isVolume: _optionalText(_tocIsVolumeController),
      updateTime: _optionalText(_tocUpdateTimeController),
      isVip: _optionalText(_tocIsVipController),
      isPay: _optionalText(_tocIsPayController),
      nextTocUrl: _optionalText(_tocNextTocUrlController),
    );
  }

  ContentRule? _buildContentRule() {
    final controllers = [
      _contentController,
      _contentTitleController,
      _contentNextUrlController,
      _contentWebJsController,
      _contentSourceRegexController,
      _contentReplaceRegexController,
      _contentImageStyleController,
      _contentImageDecodeController,
      _contentPayActionController,
    ];
    if (!_hasAnyText(controllers)) return null;
    return ContentRule(
      content: _optionalText(_contentController),
      title: _optionalText(_contentTitleController),
      nextContentUrl: _optionalText(_contentNextUrlController),
      webJs: _optionalText(_contentWebJsController),
      sourceRegex: _optionalText(_contentSourceRegexController),
      replaceRegex: _optionalText(_contentReplaceRegexController),
      imageStyle: _optionalText(_contentImageStyleController),
      imageDecode: _optionalText(_contentImageDecodeController),
      payAction: _optionalText(_contentPayActionController),
    );
  }

  BookSource? _buildDraftSourceForLogin() {
    final sourceUrl = _urlController.text.trim();
    if (sourceUrl.isEmpty) {
      return null;
    }
    final draft = _buildDraftSource();
    return draft.bookSourceName.trim().isEmpty
        ? draft.copyWith(bookSourceName: '未命名书源')
        : draft;
  }

  BookSource? _buildDebugSource() {
    final sourceUrl = _urlController.text.trim();
    if (sourceUrl.isEmpty) {
      return null;
    }
    return _buildDraftSource();
  }

  Future<void> _handleLoginSource() async {
    final source = _buildDraftSourceForLogin();
    if (source == null) {
      _showToast('请先填写书源URL');
      return;
    }
    if (!SourceCredentialStore.canLogin(source)) {
      _showToast('请先配置登录地址');
      return;
    }

    await LoginButtonWidget.manage(context, source);
  }

  Future<void> _handleClearSourceCookies() async {
    final source = _buildDraftSourceForLogin();
    if (source == null) {
      _showToast('请先填写书源URL');
      return;
    }

    await LoginButtonWidget.clear(context, source);
  }

  void _showTopActions() {
    showCupertinoModalPopup(
      context: context,
      builder: (popupContext) => CupertinoActionSheet(
        actions: [
          CupertinoActionSheetAction(
            onPressed: () {
              Navigator.pop(popupContext);
              _showSourceDebug(DebugStepType.search);
            },
            child: const Text('调试书源'),
          ),
          CupertinoActionSheetAction(
            onPressed: () {
              Navigator.pop(popupContext);
              _handleLoginSource();
            },
            child: const Text('登录设置'),
          ),
          CupertinoActionSheetAction(
            isDestructiveAction: true,
            onPressed: () {
              Navigator.pop(popupContext);
              _handleClearSourceCookies();
            },
            child: const Text('清除登录信息'),
          ),
          CupertinoActionSheetAction(
            onPressed: () {
              Navigator.pop(popupContext);
              _showHelp();
            },
            child: const Text('编辑帮助'),
          ),
        ],
        cancelButton: CupertinoActionSheetAction(
          onPressed: () => Navigator.pop(popupContext),
          child: const Text('取消'),
        ),
      ),
    );
  }

  void _showSourceDebug(DebugStepType stepType) {
    final source = _buildDebugSource();
    if (source == null) {
      _showToast('请先填写书源URL');
      return;
    }

    showDialog<void>(
      context: context,
      builder: (dialogContext) => SourceDebugDialog(
        source: source,
        initialStepType: stepType,
        initialInput: _defaultDebugInput(stepType),
      ),
    );
  }

  String? _defaultDebugInput(DebugStepType stepType) {
    switch (stepType) {
      case DebugStepType.search:
        return _searchCheckKeyWordController.text.trim().isEmpty
            ? null
            : _searchCheckKeyWordController.text.trim();
      case DebugStepType.explore:
        final firstLine = _exploreUrlController.text
            .split('\n')
            .map((line) => line.trim())
            .firstWhere((line) => line.isNotEmpty, orElse: () => '');
        return firstLine.isEmpty ? null : firstLine;
      case DebugStepType.bookInfo:
        return _bookInfoTocUrlController.text.trim().isEmpty
            ? null
            : _bookInfoTocUrlController.text.trim();
      case DebugStepType.toc:
        return _prefixedDebugInput('++', _tocNextTocUrlController.text);
      case DebugStepType.content:
        return _prefixedDebugInput('--', _contentNextUrlController.text);
      case DebugStepType.connectivity:
        return null;
    }
  }

  String? _prefixedDebugInput(String prefix, String value) {
    final trimmed = value.trim();
    if (trimmed.isEmpty) return prefix;
    return trimmed.startsWith(prefix) ? trimmed : '$prefix$trimmed';
  }

  @override
  Widget build(BuildContext context) {
    final backgroundColor = Theme.of(context).scaffoldBackgroundColor;
    final scheme = Theme.of(context).colorScheme;
    final isEditing = widget.sourceUrl != null;

    return PopScope(
      canPop: !_isModified,
      onPopInvokedWithResult: (didPop, result) async {
        if (didPop) return;
        final shouldPop = await _onWillPop();
        if (!mounted) return;
        if (shouldPop) {
          Navigator.of(this.context).pop();
        }
      },
      child: Scaffold(
        backgroundColor: backgroundColor,
        body: Form(
          key: _formKey,
          child: CustomScrollView(
            slivers: [
              // iOS 风格导航栏
              CupertinoSliverNavigationBar(
                largeTitle: Text(isEditing ? '编辑书源' : '新建书源'),
                backgroundColor: backgroundColor,
                border: null,
                brightness: Theme.of(context).brightness,
                leading: CupertinoButton(
                  padding: EdgeInsets.zero,
                  foregroundColor: scheme.onSurface,
                  onPressed: () async {
                    final shouldPop = await _onWillPop();
                    if (!mounted) return;
                    if (!shouldPop) return;

                    if (this.context.canPop()) {
                      this.context.pop();
                    } else {
                      this.context.go(AppRouter.sourceList);
                    }
                  },
                  child: const Text('取消'),
                ),
                trailing: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    CupertinoButton(
                      padding: EdgeInsets.zero,
                      foregroundColor: scheme.onSurface,
                      onPressed: _showTopActions,
                      child: const Icon(
                        CupertinoIcons.ellipsis_circle,
                        semanticLabel: '编辑书源操作',
                      ),
                    ),
                    CupertinoButton(
                      padding: EdgeInsets.zero,
                      foregroundColor: scheme.onSurface,
                      onPressed: _saveSource,
                      child: Text(
                        '保存',
                        style: TextStyle(
                          fontWeight: FontWeight.w600,
                          color: scheme.onSurface,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
              // 修改提示
              if (_isModified)
                SliverToBoxAdapter(
                  child: Padding(
                    padding: const EdgeInsets.fromLTRB(20, 4, 20, 8),
                    child: Row(
                      children: [
                        Icon(
                          CupertinoIcons.pencil,
                          size: 14,
                          color: scheme.onSurfaceVariant,
                        ),
                        const SizedBox(width: 8),
                        Flexible(
                          child: Text(
                            '有未保存的修改',
                            style: TextStyle(
                              fontSize: 13,
                              color: scheme.onSurfaceVariant,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              // 分段选择器
              SliverToBoxAdapter(
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(20, 8, 20, 16),
                  child: CupertinoSlidingSegmentedControl<int>(
                    groupValue: _selectedSegment,
                    onValueChanged: (value) {
                      if (value != null) {
                        setState(() => _selectedSegment = value);
                      }
                    },
                    children: const {
                      0: Padding(
                        padding: EdgeInsets.symmetric(horizontal: 8),
                        child: Text('基本', style: TextStyle(fontSize: 13)),
                      ),
                      1: Padding(
                        padding: EdgeInsets.symmetric(horizontal: 8),
                        child: Text('搜索', style: TextStyle(fontSize: 13)),
                      ),
                      2: Padding(
                        padding: EdgeInsets.symmetric(horizontal: 8),
                        child: Text('发现', style: TextStyle(fontSize: 13)),
                      ),
                      3: Padding(
                        padding: EdgeInsets.symmetric(horizontal: 8),
                        child: Text('高级', style: TextStyle(fontSize: 13)),
                      ),
                    },
                  ),
                ),
              ),
              // 内容区域
              _buildContent(context),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildContent(BuildContext context) {
    switch (_selectedSegment) {
      case 0:
        return _buildBasicInfoSection(context);
      case 1:
        return _buildSearchRulesSection(context);
      case 2:
        return _buildExploreRulesSection(context);
      case 3:
        return _buildAdvancedSettingsSection(context);
      default:
        return _buildBasicInfoSection(context);
    }
  }

  Widget _buildBasicInfoSection(BuildContext context) {
    return SliverToBoxAdapter(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // 书源信息
          IOSGroupedList(
            margin: const EdgeInsets.symmetric(horizontal: 20, vertical: 8),
            header: '书源信息',
            children: [
              _buildTextField(
                controller: _nameController,
                placeholder: '书源名称',
                icon: CupertinoIcons.tag,
                isRequired: true,
                context: context,
              ),
              _buildTextField(
                controller: _urlController,
                placeholder: '书源URL',
                icon: CupertinoIcons.link,
                isRequired: true,
                keyboardType: TextInputType.url,
                context: context,
              ),
              _buildTextField(
                controller: _groupController,
                placeholder: '书源分组',
                icon: CupertinoIcons.folder,
                helperText: '多个分组用逗号分隔',
                context: context,
              ),
              _buildTextField(
                controller: _commentController,
                placeholder: '书源说明',
                icon: CupertinoIcons.text_bubble,
                maxLines: 2,
                context: context,
              ),
              _buildTextField(
                controller: _bookUrlPatternController,
                placeholder: '链接验证正则',
                icon: CupertinoIcons.link_circle,
                helperText: '详情页域名和源域名不一致时使用',
                context: context,
              ),
            ],
          ),
          const SizedBox(height: 24),
          IOSGroupedList(
            margin: const EdgeInsets.symmetric(horizontal: 20, vertical: 8),
            header: '源类型',
            children: [_buildSourceTypePicker(context)],
          ),
          const SizedBox(height: 24),
          // 开关选项
          IOSGroupedList(
            margin: const EdgeInsets.symmetric(horizontal: 20, vertical: 8),
            header: '开关选项',
            children: [
              IOSListTile(
                leading: _buildRuleIcon(
                  CupertinoIcons.checkmark_circle,
                  context,
                ),
                title: '启用书源',
                subtitle: '关闭后将不会在搜索结果中显示',
                trailing: Semantics(
                  label: '启用书源',
                  child: CupertinoSwitch(
                    activeTrackColor: Theme.of(context).colorScheme.onSurface,
                    thumbColor: Theme.of(context).colorScheme.surface,
                    value: _enabled,
                    onChanged: (value) {
                      setState(() {
                        _enabled = value;
                        _isModified = true;
                      });
                    },
                  ),
                ),
              ),
              IOSListTile(
                leading: _buildRuleIcon(CupertinoIcons.compass, context),
                title: '启用发现',
                subtitle: '是否在发现页面显示此书源',
                trailing: Semantics(
                  label: '启用发现',
                  child: CupertinoSwitch(
                    activeTrackColor: Theme.of(context).colorScheme.onSurface,
                    thumbColor: Theme.of(context).colorScheme.surface,
                    value: _enabledExplore,
                    onChanged: (value) {
                      setState(() {
                        _enabledExplore = value;
                        _isModified = true;
                      });
                    },
                  ),
                ),
              ),
              IOSListTile(
                leading: _buildRuleIcon(CupertinoIcons.archivebox, context),
                title: 'CookieJar',
                subtitle: '自动保存并携带请求 Cookie',
                trailing: Semantics(
                  label: '自动保存并携带请求 Cookie',
                  child: CupertinoSwitch(
                    activeTrackColor: Theme.of(context).colorScheme.onSurface,
                    thumbColor: Theme.of(context).colorScheme.surface,
                    value: _enabledCookieJar,
                    onChanged: (value) {
                      setState(() {
                        _enabledCookieJar = value;
                        _isModified = true;
                      });
                    },
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 24),
          IOSGroupedList(
            margin: const EdgeInsets.symmetric(horizontal: 20, vertical: 8),
            header: '排序',
            children: [
              _buildTextField(
                controller: _weightController,
                placeholder: '搜索权重',
                icon: CupertinoIcons.arrow_up_arrow_down,
                keyboardType: TextInputType.number,
                context: context,
              ),
              _buildTextField(
                controller: _customOrderController,
                placeholder: '排序编号',
                icon: CupertinoIcons.sort_down,
                keyboardType: TextInputType.number,
                context: context,
              ),
            ],
          ),
          const SizedBox(height: 32),
        ],
      ),
    );
  }

  Widget _buildSearchRulesSection(BuildContext context) {
    return SliverToBoxAdapter(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // 搜索地址
          IOSGroupedList(
            margin: const EdgeInsets.symmetric(horizontal: 20, vertical: 8),
            header: '搜索配置',
            children: [
              _buildTextField(
                controller: _searchUrlController,
                placeholder: '搜索地址',
                icon: CupertinoIcons.search,
                helperText: '使用 {{key}} 作为搜索关键字占位符',
                maxLines: 3,
                keyboardType: TextInputType.url,
                validationIssues: () =>
                    BookSourceRuleValidator.validateRuleText(
                      _searchUrlController.text,
                    ),
                context: context,
              ),
            ],
          ),
          const SizedBox(height: 16),
          // 说明卡片
          _buildInfoCard(
            icon: CupertinoIcons.lightbulb,
            title: '搜索规则说明',
            content:
                '搜索地址中的 {{key}} 会被替换为实际的搜索关键字。\n'
                '例如搜索"玄幻小说"时，{{key}} 会被替换为 "玄幻小说"。',
            context: context,
          ),
          const SizedBox(height: 24),
          // 规则编辑按钮
          IOSGroupedList(
            margin: const EdgeInsets.symmetric(horizontal: 20, vertical: 8),
            header: '搜索规则',
            children: [
              IOSListTile(
                leading: _buildRuleIcon(CupertinoIcons.doc_text, context),
                title: '编辑搜索列表规则',
                subtitle: '配置搜索结果的解析规则',
                onTap: () => _showRuleEditor(
                  title: '搜索列表规则',
                  debugStepType: DebugStepType.search,
                  fields: [
                    _RuleField(
                      label: '校验文字',
                      controller: _searchCheckKeyWordController,
                      hint: '用于校验书源可用性的关键字',
                      syntaxHint: '普通关键字文本；调试搜索时会优先作为默认搜索词。',
                    ),
                    _RuleField(
                      label: '列表规则',
                      controller: _searchBookListController,
                      hint: '选择搜索结果书籍节点',
                      keyName: 'bookList',
                    ),
                  ],
                ),
              ),
              IOSListTile(
                leading: _buildRuleIcon(CupertinoIcons.text_alignleft, context),
                title: '编辑字段规则',
                subtitle: '配置书名、作者等字段的提取规则',
                onTap: () => _showRuleEditor(
                  title: '搜索字段规则',
                  debugStepType: DebugStepType.search,
                  fields: [
                    _RuleField(
                      label: '书名规则',
                      controller: _searchNameController,
                    ),
                    _RuleField(
                      label: '作者规则',
                      controller: _searchAuthorController,
                    ),
                    _RuleField(
                      label: '分类规则',
                      controller: _searchKindController,
                    ),
                    _RuleField(
                      label: '字数规则',
                      controller: _searchWordCountController,
                    ),
                    _RuleField(
                      label: '最新章节',
                      controller: _searchLastChapterController,
                    ),
                    _RuleField(
                      label: '更新时间',
                      controller: _searchUpdateTimeController,
                    ),
                    _RuleField(
                      label: '简介规则',
                      controller: _searchIntroController,
                    ),
                    _RuleField(
                      label: '封面规则',
                      controller: _searchCoverUrlController,
                    ),
                    _RuleField(
                      label: '详情地址',
                      controller: _searchBookUrlController,
                    ),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 32),
        ],
      ),
    );
  }

  Widget _buildExploreRulesSection(BuildContext context) {
    return SliverToBoxAdapter(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // 发现地址
          IOSGroupedList(
            margin: const EdgeInsets.symmetric(horizontal: 20, vertical: 8),
            header: '发现配置',
            children: [
              _buildTextField(
                controller: _exploreUrlController,
                placeholder: '发现地址',
                icon: CupertinoIcons.compass,
                helperText: '格式：分类名::URL，多个分类用换行或 && 分隔',
                minLines: 4,
                maxLines: 8,
                keyboardType: TextInputType.multiline,
                validationIssues: () =>
                    BookSourceRuleValidator.validateRuleText(
                      _exploreUrlController.text,
                      isExploreUrl: true,
                    ),
                context: context,
              ),
              _buildTextField(
                controller: _exploreScreenController,
                placeholder: '发现筛选规则',
                icon: CupertinoIcons.slider_horizontal_3,
                helperText: '用于发现页筛选面板的规则配置',
                minLines: 3,
                maxLines: 8,
                keyboardType: TextInputType.multiline,
                validationIssues: () =>
                    BookSourceRuleValidator.validateRuleText(
                      _exploreScreenController.text,
                    ),
                context: context,
              ),
            ],
          ),
          const SizedBox(height: 16),
          // 说明卡片
          _buildInfoCard(
            icon: CupertinoIcons.info_circle,
            title: '发现地址格式',
            content:
                '每行一个分类，格式为：\n'
                '分类名::URL\n\n'
                '示例：\n'
                '热门::https://example.com/hot\n'
                '完本::https://example.com/finish',
            context: context,
          ),
          const SizedBox(height: 24),
          // 规则编辑按钮
          IOSGroupedList(
            margin: const EdgeInsets.symmetric(horizontal: 20, vertical: 8),
            header: '发现规则',
            children: [
              IOSListTile(
                leading: _buildRuleIcon(CupertinoIcons.list_bullet, context),
                title: '编辑发现列表规则',
                subtitle: '配置发现页面的书籍列表规则',
                onTap: () => _showRuleEditor(
                  title: '发现列表规则',
                  debugStepType: DebugStepType.explore,
                  fields: [
                    _RuleField(
                      label: '列表规则',
                      controller: _exploreBookListController,
                      keyName: 'bookList',
                    ),
                    _RuleField(
                      label: '书名规则',
                      controller: _exploreNameController,
                    ),
                    _RuleField(
                      label: '作者规则',
                      controller: _exploreAuthorController,
                    ),
                    _RuleField(
                      label: '分类规则',
                      controller: _exploreKindController,
                    ),
                    _RuleField(
                      label: '字数规则',
                      controller: _exploreWordCountController,
                    ),
                    _RuleField(
                      label: '最新章节',
                      controller: _exploreLastChapterController,
                    ),
                    _RuleField(
                      label: '更新时间',
                      controller: _exploreUpdateTimeController,
                    ),
                    _RuleField(
                      label: '简介规则',
                      controller: _exploreIntroController,
                    ),
                    _RuleField(
                      label: '封面规则',
                      controller: _exploreCoverUrlController,
                    ),
                    _RuleField(
                      label: '详情地址',
                      controller: _exploreBookUrlController,
                    ),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 32),
        ],
      ),
    );
  }

  Widget _buildAdvancedSettingsSection(BuildContext context) {
    return SliverToBoxAdapter(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // 请求头配置
          IOSGroupedList(
            margin: const EdgeInsets.symmetric(horizontal: 20, vertical: 8),
            header: '请求配置',
            children: [
              _buildTextField(
                controller: _headerController,
                placeholder: '请求头 (Header)',
                icon: CupertinoIcons.globe,
                helperText: 'JSON格式的请求头配置',
                minLines: 3,
                maxLines: 8,
                keyboardType: TextInputType.multiline,
                context: context,
              ),
              _buildTextField(
                controller: _concurrentRateController,
                placeholder: '并发率',
                icon: CupertinoIcons.timer,
                helperText: '如 1000 或 1/1000',
                context: context,
              ),
              _buildTextField(
                controller: _webViewDelayTimeController,
                placeholder: 'WebView延迟时间',
                icon: CupertinoIcons.clock,
                helperText: '毫秒，URL 选项未指定时使用',
                keyboardType: TextInputType.number,
                context: context,
              ),
              _buildTextField(
                controller: _variableCommentController,
                placeholder: '变量说明',
                icon: CupertinoIcons.text_quote,
                minLines: 2,
                maxLines: 5,
                keyboardType: TextInputType.multiline,
                context: context,
              ),
              _buildTextField(
                controller: _jsLibController,
                placeholder: 'js库',
                icon: CupertinoIcons.chevron_left_slash_chevron_right,
                helperText: '可填写 JS 或 key-value object 获取在线 JS 文件',
                minLines: 4,
                maxLines: 10,
                keyboardType: TextInputType.multiline,
                context: context,
              ),
            ],
          ),
          const SizedBox(height: 16),
          // 说明卡片
          _buildInfoCard(
            icon: CupertinoIcons.shield,
            title: '请求头说明',
            content:
                '某些网站需要特定的请求头才能正常访问。\n'
                '请使用标准JSON格式配置，例如：\n'
                '{"User-Agent":"Mozilla/5.0"}',
            context: context,
          ),
          const SizedBox(height: 24),
          // 登录配置
          IOSGroupedList(
            margin: const EdgeInsets.symmetric(horizontal: 20, vertical: 8),
            header: '登录配置',
            children: [
              _buildTextField(
                controller: _loginUrlController,
                placeholder: '登录地址 (loginUrl)',
                icon: CupertinoIcons.person_crop_circle,
                helperText: '登录页面的URL地址',
                context: context,
              ),
              _buildTextField(
                controller: _loginUiController,
                placeholder: '登录UI配置 (loginUi)',
                icon: CupertinoIcons.rectangle_on_rectangle,
                helperText: 'JSON格式的自定义登录表单配置',
                minLines: 4,
                maxLines: 10,
                keyboardType: TextInputType.multiline,
                context: context,
              ),
              _buildTextField(
                controller: _loginCheckJsController,
                placeholder: '登录检测JS (loginCheckJs)',
                icon: CupertinoIcons.checkmark_shield,
                helperText: '用于检测登录状态的JavaScript代码',
                minLines: 3,
                maxLines: 8,
                keyboardType: TextInputType.multiline,
                context: context,
              ),
              _buildTextField(
                controller: _coverDecodeJsController,
                placeholder: '封面解密JS (coverDecodeJs)',
                icon: CupertinoIcons.photo,
                helperText: '用于处理加密封面链接或字节',
                minLines: 3,
                maxLines: 8,
                keyboardType: TextInputType.multiline,
                context: context,
              ),
            ],
          ),
          const SizedBox(height: 16),
          // 登录说明卡片
          _buildInfoCard(
            icon: CupertinoIcons.person_badge_plus,
            title: '登录配置说明',
            content:
                '• 登录地址：需要登录的网站地址\n'
                '• 登录UI：自定义登录表单的JSON配置\n'
                '• 登录检查脚本：处理实际请求的响应，不用于通用登录状态检测\n\n'
                '配置后可使用「登录设置」，保存的信息是否有效需通过实际访问确认',
            context: context,
          ),
          const SizedBox(height: 24),
          // 反爬虫设置
          IOSGroupedList(
            margin: const EdgeInsets.symmetric(horizontal: 20, vertical: 8),
            header: '反爬虫设置',
            children: [
              IOSListTile(
                leading: _buildRuleIcon(CupertinoIcons.lock_shield, context),
                title: '启用代理',
                subtitle: '通过代理服务器发送请求',
                trailing: Semantics(
                  label: '启用代理',
                  child: CupertinoSwitch(
                    activeTrackColor: Theme.of(context).colorScheme.onSurface,
                    thumbColor: Theme.of(context).colorScheme.surface,
                    value: _enableProxy,
                    onChanged: (value) {
                      setState(() {
                        _enableProxy = value;
                        _isModified = true;
                      });
                    },
                  ),
                ),
              ),
              IOSListTile(
                leading: _buildRuleIcon(
                  CupertinoIcons.arrow_2_squarepath,
                  context,
                ),
                title: 'User-Agent 轮换',
                subtitle: '每次请求使用不同的浏览器标识',
                trailing: Semantics(
                  label: 'User-Agent 轮换',
                  child: CupertinoSwitch(
                    activeTrackColor: Theme.of(context).colorScheme.onSurface,
                    thumbColor: Theme.of(context).colorScheme.surface,
                    value: _rotateUserAgent,
                    onChanged: (value) {
                      setState(() {
                        _rotateUserAgent = value;
                        _isModified = true;
                      });
                    },
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 16),
          // 频率限制
          IOSCard(
            margin: const EdgeInsets.symmetric(horizontal: 20, vertical: 8),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    _buildRuleIcon(CupertinoIcons.speedometer, context),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            '请求频率限制',
                            style: TextStyle(
                              fontSize: 16,
                              fontWeight: FontWeight.w500,
                              color: Theme.of(context).colorScheme.onSurface,
                            ),
                          ),
                          Text(
                            _requestsPerMinute == 0
                                ? '不限制'
                                : '$_requestsPerMinute 次/分钟',
                            style: TextStyle(
                              fontSize: 13,
                              color: Theme.of(
                                context,
                              ).colorScheme.onSurfaceVariant,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 12),
                SizedBox(
                  width: double.infinity,
                  child: CupertinoSlider(
                    activeColor: Theme.of(context).colorScheme.onSurface,
                    value: _requestsPerMinute.toDouble(),
                    min: 0,
                    max: 120,
                    divisions: 24,
                    onChanged: (value) {
                      setState(() {
                        _requestsPerMinute = value.toInt();
                        _isModified = true;
                      });
                    },
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 24),
          // 详细规则配置
          IOSGroupedList(
            margin: const EdgeInsets.symmetric(horizontal: 20, vertical: 8),
            header: '详细规则',
            children: [
              IOSListTile(
                leading: _buildRuleIcon(CupertinoIcons.book, context),
                title: '书籍详情规则',
                subtitle: '配置书籍详情页的解析规则',
                onTap: () => _showRuleEditor(
                  title: '书籍详情规则',
                  debugStepType: DebugStepType.bookInfo,
                  fields: [
                    _RuleField(
                      label: '预处理',
                      controller: _bookInfoInitController,
                    ),
                    _RuleField(
                      label: '书名规则',
                      controller: _bookInfoNameController,
                    ),
                    _RuleField(
                      label: '作者规则',
                      controller: _bookInfoAuthorController,
                    ),
                    _RuleField(
                      label: '分类规则',
                      controller: _bookInfoKindController,
                    ),
                    _RuleField(
                      label: '字数规则',
                      controller: _bookInfoWordCountController,
                    ),
                    _RuleField(
                      label: '最新章节',
                      controller: _bookInfoLastChapterController,
                    ),
                    _RuleField(
                      label: '更新时间',
                      controller: _bookInfoUpdateTimeController,
                    ),
                    _RuleField(
                      label: '简介规则',
                      controller: _bookInfoIntroController,
                    ),
                    _RuleField(
                      label: '封面规则',
                      controller: _bookInfoCoverUrlController,
                    ),
                    _RuleField(
                      label: '目录地址',
                      controller: _bookInfoTocUrlController,
                    ),
                    _RuleField(
                      label: '修改书籍',
                      controller: _bookInfoCanReNameController,
                    ),
                    _RuleField(
                      label: '下载URL',
                      controller: _bookInfoDownloadUrlsController,
                    ),
                  ],
                ),
              ),
              IOSListTile(
                leading: _buildRuleIcon(CupertinoIcons.list_number, context),
                title: '目录规则',
                subtitle: '配置章节目录的解析规则',
                onTap: () => _showRuleEditor(
                  title: '目录规则',
                  debugStepType: DebugStepType.toc,
                  fields: [
                    _RuleField(
                      label: '更新前JS',
                      controller: _tocPreUpdateJsController,
                    ),
                    _RuleField(
                      label: '列表规则',
                      controller: _tocChapterListController,
                      keyName: 'chapterList',
                    ),
                    _RuleField(
                      label: '章节名称',
                      controller: _tocChapterNameController,
                    ),
                    _RuleField(
                      label: '章节地址',
                      controller: _tocChapterUrlController,
                    ),
                    _RuleField(
                      label: '标题处理',
                      controller: _tocFormatJsController,
                    ),
                    _RuleField(
                      label: '卷名标识',
                      controller: _tocIsVolumeController,
                    ),
                    _RuleField(
                      label: '章节信息',
                      controller: _tocUpdateTimeController,
                    ),
                    _RuleField(label: '收费标识', controller: _tocIsVipController),
                    _RuleField(label: '购买标识', controller: _tocIsPayController),
                    _RuleField(
                      label: '翻页规则',
                      controller: _tocNextTocUrlController,
                      keyName: 'nextTocUrl',
                    ),
                  ],
                ),
              ),
              IOSListTile(
                leading: _buildRuleIcon(CupertinoIcons.doc_plaintext, context),
                title: '正文规则',
                subtitle: '配置章节内容的解析规则',
                onTap: () => _showRuleEditor(
                  title: '正文规则',
                  debugStepType: DebugStepType.content,
                  fields: [
                    _RuleField(label: '正文规则', controller: _contentController),
                    _RuleField(
                      label: '标题规则',
                      controller: _contentTitleController,
                    ),
                    _RuleField(
                      label: '翻页规则',
                      controller: _contentNextUrlController,
                      keyName: 'nextContentUrl',
                    ),
                    _RuleField(
                      label: '脚本注入',
                      controller: _contentWebJsController,
                      example:
                          '@js: document.querySelector("#content")?.innerText',
                    ),
                    _RuleField(
                      label: '资源正则',
                      controller: _contentSourceRegexController,
                    ),
                    _RuleField(
                      label: '替换规则',
                      controller: _contentReplaceRegexController,
                      isExploreUrl: false,
                    ),
                    _RuleField(
                      label: '图片样式',
                      controller: _contentImageStyleController,
                    ),
                    _RuleField(
                      label: '图片解密',
                      controller: _contentImageDecodeController,
                    ),
                    _RuleField(
                      label: '购买操作',
                      controller: _contentPayActionController,
                    ),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 32),
        ],
      ),
    );
  }

  Widget _buildTextField({
    required TextEditingController controller,
    required String placeholder,
    required IconData icon,
    String? helperText,
    bool isRequired = false,
    int minLines = 1,
    int? maxLines = 1,
    TextInputType keyboardType = TextInputType.text,
    List<String> Function()? validationIssues,
    required BuildContext context,
  }) {
    final tokens = AppColorTokens.of(context);
    final issues = validationIssues?.call() ?? const <String>[];
    final hasError = issues.isNotEmpty;

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Wrap(
            spacing: 8,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              Icon(
                icon,
                size: 18,
                color: Theme.of(context).colorScheme.onSurfaceVariant,
              ),
              Text(
                placeholder,
                style: TextStyle(
                  fontSize: 13,
                  color: Theme.of(context).colorScheme.onSurfaceVariant,
                ),
              ),
              if (isRequired)
                Text(' *', style: TextStyle(fontSize: 13, color: tokens.error)),
            ],
          ),
          const SizedBox(height: 8),
          CupertinoTextField(
            key: ValueKey('source-edit-field-$placeholder'),
            controller: controller,
            placeholder: placeholder,
            placeholderStyle: TextStyle(
              color: Theme.of(context).colorScheme.onSurfaceVariant,
            ),
            minLines: minLines,
            maxLines: maxLines,
            keyboardType: keyboardType,
            padding: const EdgeInsets.symmetric(vertical: 12),
            cursorColor: Theme.of(context).colorScheme.onSurface,
            decoration: BoxDecoration(
              border: Border(
                bottom: BorderSide(
                  color: hasError
                      ? tokens.error
                      : Theme.of(context).colorScheme.outlineVariant,
                  width: hasError ? 1 : 0.5,
                ),
              ),
            ),
            style: TextStyle(
              fontSize: 15,
              color: Theme.of(context).colorScheme.onSurface,
            ),
          ),
          if (helperText != null) ...[
            const SizedBox(height: 4),
            Text(
              helperText,
              style: TextStyle(
                fontSize: 12,
                color: Theme.of(context).colorScheme.onSurfaceVariant,
              ),
            ),
          ],
          if (issues.isNotEmpty) ...[
            const SizedBox(height: 4),
            for (final issue in issues)
              Padding(
                padding: const EdgeInsets.only(top: 2),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Icon(
                      CupertinoIcons.exclamationmark_circle,
                      size: 14,
                      color: tokens.error,
                    ),
                    const SizedBox(width: 6),
                    Expanded(
                      child: Text(
                        issue,
                        style: TextStyle(fontSize: 12, color: tokens.error),
                      ),
                    ),
                  ],
                ),
              ),
          ],
        ],
      ),
    );
  }

  Widget _buildInfoCard({
    required IconData icon,
    required String title,
    required String content,
    required BuildContext context,
  }) {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 12),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          _buildRuleIcon(icon, context),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  title,
                  style: TextStyle(
                    fontSize: 14,
                    fontWeight: FontWeight.w600,
                    color: Theme.of(context).colorScheme.onSurface,
                  ),
                ),
                const SizedBox(height: 6),
                Text(
                  content,
                  style: TextStyle(
                    fontSize: 13,
                    height: 1.4,
                    color: Theme.of(context).colorScheme.onSurfaceVariant,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildRuleIcon(IconData icon, BuildContext context) {
    return Icon(
      icon,
      color: Theme.of(context).colorScheme.onSurfaceVariant,
      size: 20,
    );
  }

  Widget _buildSourceTypePicker(BuildContext context) {
    const labels = <int, String>{0: '文本', 1: '音频', 2: '图片', 3: '文件'};

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(
                CupertinoIcons.square_grid_2x2,
                size: 18,
                color: Theme.of(context).colorScheme.onSurfaceVariant,
              ),
              const SizedBox(width: 8),
              Text(
                '源类型',
                style: TextStyle(
                  fontSize: 13,
                  color: Theme.of(context).colorScheme.onSurfaceVariant,
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          SizedBox(
            width: double.infinity,
            child: CupertinoSlidingSegmentedControl<int>(
              groupValue: _bookSourceType,
              onValueChanged: (value) {
                if (value == null) return;
                setState(() {
                  _bookSourceType = value;
                  _isModified = true;
                });
              },
              children: labels.map(
                (value, label) => MapEntry(
                  value,
                  Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 8),
                    child: Text(label, style: const TextStyle(fontSize: 13)),
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  void _showRuleEditor({
    required String title,
    required List<_RuleField> fields,
    DebugStepType? debugStepType,
  }) {
    showCupertinoModalPopup<void>(
      context: context,
      builder: (popupContext) => _RuleEditorSheet(
        title: title,
        fields: fields,
        debugStepType: debugStepType,
        onDebug: debugStepType == null
            ? null
            : () {
                Navigator.pop(popupContext);
                _showSourceDebug(debugStepType);
              },
      ),
    );
  }

  void _showHelp() {
    showCupertinoDialog(
      context: context,
      builder: (context) => CupertinoAlertDialog(
        title: const Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Icon(CupertinoIcons.question_circle, size: 20),
            SizedBox(width: 8),
            Text('编辑帮助'),
          ],
        ),
        content: const Padding(
          padding: EdgeInsets.only(top: 12),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              Text('书源配置说明', style: TextStyle(fontWeight: FontWeight.bold)),
              SizedBox(height: 8),
              Text(
                '1. 基本信息：配置书源的名称、URL和分组\n'
                '2. 搜索规则：配置搜索功能的URL和解析规则\n'
                '3. 发现规则：配置发现页面的分类和规则\n'
                '4. 高级设置：配置请求头和详细的解析规则',
                textAlign: TextAlign.left,
              ),
              SizedBox(height: 16),
              Text('常用占位符', style: TextStyle(fontWeight: FontWeight.bold)),
              SizedBox(height: 8),
              Text(
                '{{key}} - 搜索关键字\n'
                '{{page}} - 页码\n'
                '{{host}} - 网站域名',
                textAlign: TextAlign.left,
              ),
            ],
          ),
        ),
        actions: [
          CupertinoDialogAction(
            onPressed: () => Navigator.pop(context),
            child: const Text('知道了'),
          ),
        ],
      ),
    );
  }
}

class _RuleField {
  final String label;
  final TextEditingController controller;
  final String? hint;
  final String? keyName;
  final String? syntaxHint;
  final String? example;
  final bool isExploreUrl;

  const _RuleField({
    required this.label,
    required this.controller,
    this.hint,
    this.keyName,
    this.syntaxHint,
    this.example,
    this.isExploreUrl = false,
  });

  String get displayKeyName => keyName ?? _defaultKeyName(label);

  String get displaySyntaxHint => syntaxHint ?? _defaultSyntaxHint(label);

  String? get displayExample => example ?? _defaultExample(label);

  List<String> validate() {
    return BookSourceRuleValidator.validateRuleText(
      controller.text,
      isExploreUrl: isExploreUrl,
    );
  }

  static String _defaultKeyName(String label) {
    return switch (label) {
      '校验文字' => 'checkKeyWord',
      '列表规则' => 'bookList / chapterList',
      '书名规则' => 'name',
      '作者规则' => 'author',
      '分类规则' => 'kind',
      '字数规则' => 'wordCount',
      '最新章节' => 'lastChapter',
      '更新时间' => 'updateTime',
      '简介规则' => 'intro',
      '封面规则' => 'coverUrl',
      '详情地址' => 'bookUrl',
      '预处理' => 'init',
      '目录地址' => 'tocUrl',
      '修改书籍' => 'canReName',
      '下载URL' => 'downloadUrls',
      '更新前JS' => 'preUpdateJs',
      '章节名称' => 'chapterName',
      '章节地址' => 'chapterUrl',
      '标题处理' => 'formatJs',
      '卷名标识' => 'isVolume',
      '章节信息' => 'updateTime',
      '收费标识' => 'isVip',
      '购买标识' => 'isPay',
      '翻页规则' => 'nextTocUrl / nextContentUrl',
      '正文规则' => 'content',
      '标题规则' => 'title',
      '脚本注入' => 'webJs',
      '资源正则' => 'sourceRegex',
      '替换规则' => 'replaceRegex',
      '图片样式' => 'imageStyle',
      '图片解密' => 'imageDecode',
      '购买操作' => 'payAction',
      _ => label,
    };
  }

  static String _defaultSyntaxHint(String label) {
    if (label.contains('JS') || label.contains('脚本') || label.contains('解密')) {
      return 'JavaScript 片段，支持 @js: 或 <js>...</js>，注意标签配对。';
    }
    if (label.contains('URL') || label.contains('地址') || label.contains('翻页')) {
      return 'URL 或 URL 提取规则，可使用 CSS、XPath、JSONPath、{{}} 模板和 JS。';
    }
    if (label.contains('正则') || label == '替换规则') {
      return '正则或替换规则，## 后的正则会做语法检查。';
    }
    if (label.contains('标识') || label == '修改书籍' || label == '购买操作') {
      return '布尔/动作规则，可返回 true、false 或使用选择器/JS 判断。';
    }
    return 'Legado 解析规则，支持 CSS、XPath、JSONPath、&&、||、@@、{{}} 和 JS。';
  }

  static String? _defaultExample(String label) {
    return switch (label) {
      '校验文字' => '玄幻',
      '列表规则' => '@css:.book-item',
      '书名规则' => '.title@text',
      '作者规则' => '.author@text',
      '详情地址' => 'a@href',
      '目录地址' => '.toc@href',
      '章节名称' => 'a@text',
      '章节地址' => 'a@href',
      '正文规则' => '#content@html##<br>##\\n',
      '脚本注入' => '@js: document.body.innerText',
      '替换规则' => '<br>##\\n',
      _ => null,
    };
  }
}

class _RuleEditorSheet extends StatefulWidget {
  final String title;
  final List<_RuleField> fields;
  final DebugStepType? debugStepType;
  final VoidCallback? onDebug;

  const _RuleEditorSheet({
    required this.title,
    required this.fields,
    this.debugStepType,
    this.onDebug,
  });

  @override
  State<_RuleEditorSheet> createState() => _RuleEditorSheetState();
}

class _RuleEditorSheetState extends State<_RuleEditorSheet> {
  @override
  void initState() {
    super.initState();
    for (final field in widget.fields) {
      field.controller.addListener(_onFieldChanged);
    }
  }

  @override
  void dispose() {
    for (final field in widget.fields) {
      field.controller.removeListener(_onFieldChanged);
    }
    super.dispose();
  }

  void _onFieldChanged() {
    if (mounted) {
      setState(() {});
    }
  }

  String get _debugLabel {
    switch (widget.debugStepType) {
      case DebugStepType.search:
        return '调试搜索';
      case DebugStepType.explore:
        return '调试发现';
      case DebugStepType.bookInfo:
        return '调试详情';
      case DebugStepType.toc:
        return '调试目录';
      case DebugStepType.content:
        return '调试正文';
      case DebugStepType.connectivity:
        return '调试连接';
      case null:
        return '调试';
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final tokens = AppColorTokens.of(context);
    final errorCount = widget.fields.fold<int>(
      0,
      (count, field) => count + field.validate().length,
    );

    return CupertinoPopupSurface(
      child: SafeArea(
        top: false,
        child: Material(
          color: theme.scaffoldBackgroundColor,
          child: SizedBox(
            height: MediaQuery.sizeOf(context).height * 0.82,
            child: Column(
              children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(20, 12, 20, 8),
                  child: Wrap(
                    spacing: 8,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    children: [
                      Text(
                        widget.title,
                        style: TextStyle(
                          fontSize: 18,
                          fontWeight: FontWeight.w600,
                          color: theme.colorScheme.onSurface,
                        ),
                      ),
                      if (errorCount > 0) _RuleIssueBadge(count: errorCount),
                      if (widget.onDebug != null)
                        CupertinoButton(
                          padding: const EdgeInsets.symmetric(horizontal: 8),
                          foregroundColor: theme.colorScheme.onSurface,
                          onPressed: widget.onDebug,
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              const Icon(CupertinoIcons.play_circle, size: 18),
                              const SizedBox(width: 4),
                              Text(_debugLabel),
                            ],
                          ),
                        ),
                      CupertinoButton(
                        padding: EdgeInsets.zero,
                        foregroundColor: theme.colorScheme.onSurface,
                        onPressed: () => Navigator.pop(context),
                        child: const Text('完成'),
                      ),
                    ],
                  ),
                ),
                Divider(height: 1, color: tokens.separator),
                Expanded(
                  child: ListView.separated(
                    padding: const EdgeInsets.fromLTRB(20, 16, 20, 24),
                    itemBuilder: (context, index) {
                      final field = widget.fields[index];
                      return _RuleFieldEditor(field: field);
                    },
                    separatorBuilder: (_, _) => const SizedBox(height: 16),
                    itemCount: widget.fields.length,
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _RuleFieldEditor extends StatelessWidget {
  final _RuleField field;

  const _RuleFieldEditor({required this.field});

  @override
  Widget build(BuildContext context) {
    final tokens = AppColorTokens.of(context);
    final issues = field.validate();
    final hasError = issues.isNotEmpty;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Wrap(
          spacing: 8,
          runSpacing: 6,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            Text(
              field.label,
              style: TextStyle(
                fontSize: 13,
                color: Theme.of(context).colorScheme.onSurfaceVariant,
              ),
            ),
            _RuleKeyChip(text: field.displayKeyName),
          ],
        ),
        const SizedBox(height: 8),
        Semantics(
          container: true,
          // Cupertino already exposes the visible placeholder on an empty field.
          label:
              field.controller.text.isEmpty &&
                  (field.hint ?? field.label) == field.label
              ? null
              : field.label,
          child: CupertinoTextField(
            key: ValueKey('source-rule-field-${field.label}'),
            controller: field.controller,
            placeholder: field.hint ?? field.label,
            placeholderStyle: TextStyle(
              color: Theme.of(context).colorScheme.onSurfaceVariant,
            ),
            minLines: 1,
            maxLines: 6,
            keyboardType: TextInputType.multiline,
            padding: const EdgeInsets.symmetric(vertical: 12),
            cursorColor: Theme.of(context).colorScheme.onSurface,
            decoration: BoxDecoration(
              border: Border(
                bottom: BorderSide(
                  color: hasError
                      ? tokens.error
                      : Theme.of(context).colorScheme.outlineVariant,
                  width: hasError ? 1 : 0.5,
                ),
              ),
            ),
            style: TextStyle(
              fontSize: 15,
              color: Theme.of(context).colorScheme.onSurface,
            ),
          ),
        ),
        const SizedBox(height: 6),
        Text(
          field.displaySyntaxHint,
          style: TextStyle(
            fontSize: 12,
            color: Theme.of(context).colorScheme.onSurfaceVariant,
          ),
        ),
        if (field.displayExample != null) ...[
          const SizedBox(height: 4),
          Text(
            '示例：${field.displayExample}',
            style: TextStyle(
              fontSize: 12,
              fontFamily: 'monospace',
              color: Theme.of(context).colorScheme.onSurfaceVariant,
            ),
          ),
        ],
        if (issues.isNotEmpty) ...[
          const SizedBox(height: 6),
          for (final issue in issues)
            Padding(
              padding: const EdgeInsets.only(top: 2),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Icon(
                    CupertinoIcons.exclamationmark_circle,
                    size: 14,
                    color: tokens.error,
                  ),
                  const SizedBox(width: 6),
                  Expanded(
                    child: Text(
                      issue,
                      style: TextStyle(fontSize: 12, color: tokens.error),
                    ),
                  ),
                ],
              ),
            ),
        ],
      ],
    );
  }
}

class _RuleKeyChip extends StatelessWidget {
  final String text;

  const _RuleKeyChip({required this.text});

  @override
  Widget build(BuildContext context) {
    final tokens = AppColorTokens.of(context);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 3),
      decoration: BoxDecoration(
        color: tokens.secondaryBackground,
        borderRadius: BorderRadius.circular(6),
        border: Border.all(color: tokens.separator, width: 0.5),
      ),
      child: Text(
        text,
        style: TextStyle(
          fontSize: 11,
          fontFamily: 'monospace',
          color: tokens.subtitleText,
        ),
      ),
    );
  }
}

class _RuleIssueBadge extends StatelessWidget {
  final int count;

  const _RuleIssueBadge({required this.count});

  @override
  Widget build(BuildContext context) {
    final tokens = AppColorTokens.of(context);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
      decoration: BoxDecoration(
        color: tokens.error.withValues(alpha: 0.12),
        borderRadius: BorderRadius.circular(6),
      ),
      child: Text(
        '$count 项错误',
        style: TextStyle(fontSize: 12, color: tokens.error),
      ),
    );
  }
}
