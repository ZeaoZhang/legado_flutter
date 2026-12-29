import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:provider/provider.dart';
import 'package:legado_ios/utils/routes/route_constants.dart';
import 'package:legado_ios/models/book.dart';
import 'package:legado_ios/models/book_source.dart';
import 'package:legado_ios/models/search_book.dart';
import 'package:legado_ios/models/rss_source.dart';
import 'package:legado_ios/models/rss_article.dart';
import 'package:legado_ios/models/rss_article_list_scope.dart';
import 'package:legado_ios/models/source_login_result.dart';
import 'package:legado_ios/models/custom_theme.dart';
import 'package:legado_ios/models/bookmark.dart';
import 'package:legado_ios/models/dict_rule.dart';
import 'package:legado_ios/models/http_tts.dart';
import 'package:legado_ios/models/replace_rule.dart';
import 'package:legado_ios/services/qrcode/qrcode_service.dart';
import 'package:legado_ios/services/javascript/js_bridge.dart';
import 'package:legado_ios/providers/toc_provider.dart';
import 'package:legado_ios/providers/reader_provider.dart';
import 'package:legado_ios/providers/app_provider.dart';
import 'package:legado_ios/pages/import/book_import_screen.dart';

/// 导航扩展方法
extension AppNavigation on BuildContext {
  /// 安全返回，防止在导航动画进行中重复调用 pop 导致断言错误
  /// 使用 go_router 的 canPop 检查，并捕获可能的异常
  void safePop<T extends Object?>([T? result]) {
    try {
      if (canPop()) {
        pop(result);
      }
    } catch (e) {
      // 忽略 Navigator 锁定状态的断言错误
      debugPrint('[AppRouter] safePop failed: $e');
    }
  }

  /// 跳转到欢迎页
  void goToWelcome() => go(AppRouter.welcome);

  /// 跳转到书架
  void goToBookshelf() => push(AppRouter.bookshelf);

  /// 跳转到阅读器
  void goToReading(Book book) {
    push(AppRouter.mediaReader, extra: book);
  }

  /// 跳转到阅读器（兼容方法）
  void goToReader(Book book) {
    push(AppRouter.mediaReader, extra: book);
  }

  /// 跳转到阅读配置
  void goToReadingConfig() => push(AppRouter.readingConfig);

  /// 跳转到书源列表
  void goToSourceList() => push(AppRouter.sourceList);

  /// 跳转到书源编辑
  void goToSourceEdit([String? sourceUrl]) {
    if (sourceUrl != null) {
      push(
        '${AppRouter.sourceEdit}?sourceUrl=${Uri.encodeComponent(sourceUrl)}',
      );
    } else {
      push(AppRouter.sourceEdit);
    }
  }

  /// 跳转到书源调试
  void goToSourceDebug(BookSource source, {String? testInput}) {
    push(AppRouter.sourceDebug, extra: source);
  }

  /// 跳转到书源验证
  void goToSourceValidation([List<BookSource>? sources]) {
    if (sources != null) {
      push(AppRouter.sourceValidation, extra: sources);
    } else {
      push(AppRouter.sourceValidation);
    }
  }

  /// 跳转到书源导入/导出页面
  void goToSourceImportExport({String? initialTab}) {
    if (initialTab != null) {
      push('${AppRouter.sourceImportExport}?tab=$initialTab');
    } else {
      push(AppRouter.sourceImportExport);
    }
  }

  /// 跳转到规则订阅页面
  void goToRuleSubscription() => push(AppRouter.ruleSubscription);

  /// 跳转到 AI 书源分析页面
  void goToAiSourceAnalysis() => push(AppRouter.aiSourceAnalysis);

  /// 跳转到设置
  void goToSettings() => push(AppRouter.settings);

  /// 跳转到通用设置
  void goToSettingsGeneral() => push(AppRouter.settingsGeneral);

  /// 跳转到主题设置
  void goToSettingsTheme() => push(AppRouter.settingsTheme);

  /// 跳转到网络设置
  void goToSettingsNetwork() => push(AppRouter.settingsNetwork);

  /// 跳转到存储设置
  void goToSettingsStorage() => push(AppRouter.settingsStorage);

  /// 跳转到阅读设置
  void goToSettingsReading() => push(AppRouter.settingsReading);

  /// 跳转到备份设置
  void goToSettingsBackup() => push(AppRouter.settingsBackup);

  /// 跳转到同步设置
  void goToSettingsSync() => push(AppRouter.settingsSync);

  /// 跳转到高级设置
  void goToSettingsAdvanced() => push(AppRouter.settingsAdvanced);

  /// 跳转到预加载设置
  void goToPreloadSettings() => push(AppRouter.settingsPreload);

  /// 跳转到替换规则设置
  void goToReplaceRulesSettings() => push(AppRouter.settingsReplaceRules);

  /// 跳转到Web服务设置
  void goToWebServiceSettings() => push(AppRouter.settingsWebService);

  /// 跳转到隐私设置
  void goToPrivacySettings() => push(AppRouter.settingsPrivacy);

  /// 跳转到代理设置
  void goToProxySettings() => push(AppRouter.settingsProxy);

  /// 跳转到书源监控面板
  void goToSourceMonitor() => push(AppRouter.settingsSourceMonitor);

  /// 跳转到关于页面
  void goToAbout() => push(AppRouter.about);

  /// 跳转到开源协议页面
  void goToLicenses() => push(AppRouter.aboutLicenses);

  /// 跳转到贡献者页面
  void goToContributors() => push(AppRouter.aboutContributors);

  /// 跳转到更新日志页面
  void goToChangelog() => push(AppRouter.aboutChangelog);

  /// 仅在用户选择立即阅读时返回已保存的书籍。
  Future<Book?> goToImport() {
    final router = GoRouter.maybeOf(this);
    if (router != null) return router.push<Book>(AppRouter.import);
    return Navigator.of(this).push<Book>(
      MaterialPageRoute<Book>(builder: (_) => const BookImportScreen()),
    );
  }

  /// 跳转到书签页面
  void goToBookmark({String? bookName, String? bookAuthor}) {
    if (bookName != null || bookAuthor != null) {
      push(
        AppRouter.bookmark,
        extra: {'bookName': bookName, 'bookAuthor': bookAuthor},
      );
    } else {
      push(AppRouter.bookmark);
    }
  }

  /// 跳转到书签页面 (push 以便获取返回值)
  Future<Map<String, int>?> pushToBookmarkPage({
    String? bookName,
    String? bookAuthor,
  }) async {
    return push<Map<String, int>>(
      AppRouter.bookmark,
      extra: {'bookName': bookName, 'bookAuthor': bookAuthor},
    );
  }

  /// 跳转到文件管理页面
  void goToFileManagement() => push(AppRouter.fileManagement);

  /// 跳转到替换规则管理页面
  void goToReplaceRuleManagement() => push(AppRouter.replaceRuleManagement);

  /// 跳转到 RSS 源管理页面
  void goToRssSourceManagement({bool importSources = false}) => push(
    importSources
        ? '${AppRouter.rssSourceManagement}?action=import'
        : AppRouter.rssSourceManagement,
  );

  /// 跳转到 RSS 文章阅读页面
  void goToRssArticleReader({
    required RssSource source,
    required RssArticle article,
  }) {
    push(
      AppRouter.rssArticleReader,
      extra: {'source': source, 'article': article},
    );
  }

  /// 跳转到 RSS 文章搜索页面
  void goToRssArticleSearch(RssSource source) {
    push(AppRouter.rssArticleSearch, extra: source);
  }

  /// 跳转到 RSS 源编辑页面 (push 以便获取返回值)
  Future<RssSource?> pushToRssSourceEdit([RssSource? source]) async {
    return push<RssSource>(AppRouter.rssSourceEdit, extra: source);
  }

  /// 跳转到 RSS 源调试页面
  void goToRssSourceDebug(RssSource source) {
    push(AppRouter.rssSourceDebug, extra: source);
  }

  /// 跳转到 RSS 文章列表 scope
  void goToRssArticleListScope(RssArticleListScope scope) {
    push(AppRouter.rssArticleList, extra: scope);
  }

  /// 跳转到 RSS 收藏页面
  void goToRssFavorites() =>
      goToRssArticleListScope(const RssArticleListScope.starred());

  /// 跳转到 RSS 全局搜索页面
  void goToRssGlobalSearch() => push(AppRouter.rssGlobalSearch);

  /// 跳转到 RSS 自动刷新设置页面
  void goToRssAutoRefreshSettings() => push(AppRouter.rssAutoRefreshSettings);

  /// 跳转到 RSS 分栏视图页面
  void goToRssSplitView(RssSource source) {
    push(AppRouter.rssSplitView, extra: source);
  }

  /// 跳转到搜索页面
  void goToSearch() => push(AppRouter.search);

  /// 跳转到书籍分组管理页面
  void goToBookGroup() => push(AppRouter.bookGroup);

  /// 跳转到书籍详情页
  Future<void> goToBookInfo(Book book, {ReadBookProvider? reader}) {
    return push<void>(
      AppRouter.bookInfo,
      extra: reader == null ? book : {'book': book, 'reader': reader},
    );
  }

  /// 跳转到换源页面，返回实际提交的书籍，即使页面已被关闭。
  Future<Book?> pushToChangeSource(Book book, {ReadBookProvider? reader}) async {
    final bookUrl = Uri.encodeComponent(book.bookUrl);
    Future<Book?>? pendingChange;
    final result = await push<Book>(
      '/book/$bookUrl/change-source',
      extra: {
        'book': book,
        'reader': reader,
        'onSourceChangeStarted': (Future<Book?> change) {
          pendingChange = change;
        },
      },
    );
    return result ?? await pendingChange;
  }

  /// 返回首页，可指定主界面应恢复的一级标签页。
  void goHome({int? mainTabIndex}) {
    if (mainTabIndex != null) {
      try {
        read<AppProvider>().setCurrentMainTabIndex(mainTabIndex);
      } on ProviderNotFoundException catch (_) {
        // Lightweight route tests may not install the root app provider.
      }
    }
    go(AppRouter.home);
  }

  /// 跳转到 TTS 配置页面
  void goToTtsConfig() => push(AppRouter.ttsConfig);

  /// 跳转到主题库页面
  void goToThemeGallery({
    bool showPresetsOnly = false,
    bool showCustomOnly = false,
  }) {
    push(
      AppRouter.themeGallery,
      extra: {
        'showPresetsOnly': showPresetsOnly,
        'showCustomOnly': showCustomOnly,
      },
    );
  }

  /// 跳转到主题定时切换页面
  void goToThemeSchedule() => push(AppRouter.themeSchedule);

  /// 跳转到主题编辑页面
  void goToThemeEditor([CustomTheme? theme]) {
    push(AppRouter.themeEditor, extra: theme);
  }

  /// 跳转到书籍信息编辑页面 (push 以便获取返回值)
  Future<Book?> pushToBookInfoEdit(Book book) async {
    return push<Book>(AppRouter.bookInfoEdit, extra: book);
  }

  /// 跳转到书源发现页面
  void goToExploreSource(BookSource source) {
    push(AppRouter.exploreSource, extra: source);
  }

  /// 跳转到缓存列表页面
  void goToCacheList() => push(AppRouter.cacheList);

  /// 跳转到缓存详情页面
  void goToCacheDetail(Book book) {
    push(AppRouter.cacheDetail, extra: book);
  }

  /// 跳转到缓存设置页面
  void goToCacheSettings() => push(AppRouter.cacheSettings);

  /// 跳转到音频阅读页面
  void goToAudioReader(Book book) {
    push(AppRouter.audioReader, extra: book);
  }

  /// 跳转到视频阅读页面
  void goToVideoReader(Book book) {
    push(AppRouter.videoReader, extra: book);
  }

  /// 跳转到媒体阅读器（自动检测类型）
  void goToMediaReader(Book book, {ValueChanged<Book>? onSourceChanged}) {
    push(
      AppRouter.mediaReader,
      extra: onSourceChanged == null
          ? book
          : {'book': book, 'onSourceChanged': onSourceChanged},
    );
  }

  /// 跳转到书源登录页面 (push 以便获取返回的 cookie)
  Future<SourceLoginResult?> pushToSourceLogin({
    required String loginUrl,
    String? baseUrl,
    BookSource? source,
    String? sourceUrl,
    bool forceWebView = false,
  }) async {
    final key = source?.bookSourceUrl ?? sourceUrl;
    return push<SourceLoginResult>(
      AppRouter.sourceLogin,
      extra: {
        'loginUrl': loginUrl,
        'baseUrl': baseUrl,
        'source': ?source,
        'forceWebView': forceWebView,
        if (key != null) 'attempt': JsBridge.beginLoginAttempt(key),
      },
    );
  }

  /// 跳转到目录页面 (push 以便获取选中的章节索引)
  Future<int?> pushToToc({required Book book, int? currentChapterIndex}) async {
    return push<int>(
      AppRouter.toc,
      extra: {'book': book, 'currentChapterIndex': currentChapterIndex},
    );
  }

  /// 跳转到书签编辑页面 (push 以便获取编辑后的书签)
  Future<Bookmark?> pushToBookmarkEdit(Bookmark bookmark) async {
    return push<Bookmark>(AppRouter.bookmarkEdit, extra: bookmark);
  }

  /// 跳转到书籍详情页（从搜索结果）
  void goToBookInfoFromSearch(SearchBook searchResult) {
    push(AppRouter.bookInfoFromSearch, extra: searchResult);
  }

  /// 跳转到同步日志页面
  void goToSyncLog() => push(AppRouter.syncLog);

  /// 跳转到同步设置页面
  void goToSyncSettings() => push(AppRouter.syncSettings);

  /// 跳转到字典规则列表页面
  void goToDictRuleList() => push(AppRouter.dictRuleList);

  /// 跳转到字典规则编辑页面 (push 以便获取编辑后的规则)
  Future<DictRule?> pushToDictRuleEdit(DictRule? dictRule) async {
    return push<DictRule>(AppRouter.dictRuleEdit, extra: dictRule);
  }

  /// 跳转到字典查询历史页面
  void goToDictQueryHistory() => push(AppRouter.dictQueryHistory);

  /// 跳转到 HTTP TTS 编辑页面 (push 以便获取编辑结果)
  Future<bool?> pushToHttpTtsEdit(HttpTTS? httpTts) async {
    return push<bool>(AppRouter.httpTtsEdit, extra: httpTts);
  }

  /// 跳转到替换规则编辑页面 (push 以便获取编辑结果)
  Future<bool?> pushToReplaceRuleEdit(ReplaceRule? replaceRule) async {
    return push<bool>(AppRouter.replaceRuleEdit, extra: replaceRule);
  }

  /// 跳转到二维码生成页面
  void goToQrcodeGenerator({
    required String content,
    String? title,
    QRCodeType? type,
  }) {
    push(
      AppRouter.qrcodeGenerator,
      extra: {'content': content, 'title': title, 'type': type},
    );
  }

  /// 跳转到目录搜索页面 (push 以便获取选中的章节索引)
  Future<int?> pushToTocSearch({
    required Book book,
    required TocProvider provider,
  }) async {
    return push<int>(
      AppRouter.tocSearch,
      extra: {'book': book, 'provider': provider},
    );
  }

  /// 跳转到日志查看页面
  void goToLogsViewer() => push(AppRouter.logsViewer);

  /// 跳转到性能监控页面
  void goToPerformanceMonitor() => push(AppRouter.performanceMonitor);

  /// 跳转到配置二维码扫描页面 (push 以便获取扫描结果)
  Future<String?> pushToConfigQrScanner() async {
    return push<String>(AppRouter.configQrScanner);
  }

  /// 跳转到二维码扫描页面 (push 以便获取扫描结果)
  Future<QRCodeResult?> pushToQrCodeScanner() async {
    return push<QRCodeResult>(AppRouter.qrcodeScanner);
  }

  /// 跳转到内容搜索页面
  void goToSearchContent({required Book book, String? keyword}) {
    push(AppRouter.searchContent, extra: {'book': book, 'keyword': keyword});
  }

  /// 跳转到通用登录页面 (push 以便获取登录结果)
  Future<bool?> pushToUniversalLogin(BookSource bookSource) async {
    return push<bool>(AppRouter.universalLogin, extra: bookSource);
  }
}
