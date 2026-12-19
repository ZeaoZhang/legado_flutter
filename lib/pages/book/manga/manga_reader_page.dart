import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';

import 'package:legado_ios/pages/book/manga/config/manga_config.dart';
import 'package:legado_ios/pages/book/manga/providers/manga_provider.dart';
import 'package:legado_ios/pages/book/manga/widgets/manga_image_widget.dart';
import 'package:legado_ios/pages/book/manga/widgets/manga_page_indicator.dart';
import 'package:legado_ios/pages/book/manga/widgets/manga_settings_panel.dart';

/// 漫画阅读器主页面
/// 参考Android的ReadMangaActivity实现
class MangaReaderPage extends StatefulWidget {
  const MangaReaderPage({
    required this.bookUrl,
    required this.bookName,
    required this.totalChapterCount,
    required this.initialChapterIndex,
    this.initialPageIndex = 0,
    super.key,
  });

  final String bookUrl;
  final String bookName;
  final int totalChapterCount;
  final int initialChapterIndex;
  final int initialPageIndex;

  @override
  State<MangaReaderPage> createState() => _MangaReaderPageState();
}

class _MangaReaderPageState extends State<MangaReaderPage> {
  late PageController _pageController;
  late MangaProvider _provider;

  @override
  void initState() {
    super.initState();
    _pageController = PageController(initialPage: widget.initialPageIndex);
    _initializeManga();
  }

  Future<void> _initializeManga() async {
    _provider = context.read<MangaProvider>();
    await _provider.initialize(
      bookUrl: widget.bookUrl,
      bookName: widget.bookName,
      totalChapterCount: widget.totalChapterCount,
      initialChapterIndex: widget.initialChapterIndex,
      initialPageIndex: widget.initialPageIndex,
    );
  }

  @override
  void dispose() {
    _pageController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: SystemUiOverlayStyle.light.copyWith(
        statusBarColor: Colors.transparent,
        systemNavigationBarColor: Colors.black,
      ),
      child: Scaffold(
        backgroundColor: Colors.black,
        body: Consumer<MangaProvider>(
          builder:
              (BuildContext context, MangaProvider provider, Widget? child) {
                return Stack(
                  children: <Widget>[
                    _buildContent(provider),
                    if (provider.config.showPageIndicator &&
                        !provider.isMenuVisible)
                      _buildPageIndicator(provider),
                    if (provider.isMenuVisible)
                      _buildMenu(provider)
                    else
                      Positioned(
                        top: 0,
                        right: 8,
                        child: SafeArea(
                          child: IconButton(
                            tooltip: '显示漫画菜单',
                            style: IconButton.styleFrom(
                              backgroundColor: Colors.black87,
                              foregroundColor: Colors.white,
                              minimumSize: const Size(48, 48),
                            ),
                            onPressed: provider.toggleMenu,
                            icon: const Icon(Icons.menu),
                          ),
                        ),
                      ),
                    if (provider.loadingInfo.isLoading) _buildLoadingOverlay(),
                    if (provider.loadingInfo.isError)
                      _buildErrorOverlay(provider.loadingInfo.message),
                  ],
                );
              },
        ),
      ),
    );
  }

  Widget _buildContent(MangaProvider provider) {
    if (provider.allPages.isEmpty) {
      return const Center(
        child: CircularProgressIndicator(color: Colors.white),
      );
    }

    if (provider.config.direction == MangaDirection.horizontal) {
      return _buildHorizontalView(provider);
    } else {
      return _buildVerticalView(provider);
    }
  }

  Widget _buildHorizontalView(MangaProvider provider) {
    return GestureDetector(
      excludeFromSemantics: true,
      onTap: provider.config.disableClickScroll ? null : provider.toggleMenu,
      child: PageView.builder(
        controller: _pageController,
        itemCount: provider.allPages.length,
        onPageChanged: (int index) {
          final int pageIndex = provider.allPages[index].index;
          provider.updateCurrentPage(pageIndex);
        },
        itemBuilder: (BuildContext context, int index) {
          return MangaImageWidget(
            page: provider.allPages[index],
            scaleMode: provider.config.scaleMode,
            enableDoubleTapZoom: provider.config.enableDoubleTapZoom,
            enablePinchZoom: provider.config.enablePinchZoom,
          );
        },
      ),
    );
  }

  Widget _buildVerticalView(MangaProvider provider) {
    return GestureDetector(
      excludeFromSemantics: true,
      onTap: provider.config.disableClickScroll ? null : provider.toggleMenu,
      child: ListView.builder(
        itemCount: provider.allPages.length,
        itemBuilder: (BuildContext context, int index) {
          return MangaImageWidget(
            page: provider.allPages[index],
            scaleMode: provider.config.scaleMode,
            enableDoubleTapZoom: provider.config.enableDoubleTapZoom,
            enablePinchZoom: provider.config.enablePinchZoom,
          );
        },
      ),
    );
  }

  Widget _buildPageIndicator(MangaProvider provider) {
    final String chapterName = provider.currentChapter?.chapterName ?? '';

    return Positioned(
      bottom: 16,
      left: 0,
      right: 0,
      child: SafeArea(
        top: false,
        child: Center(
          child: MangaPageIndicator(
            currentPage: provider.currentPageIndex,
            totalPages: provider.currentChapterImageCount,
            chapterName: chapterName,
            currentChapter: provider.currentChapterIndex,
            totalChapters: provider.totalChapterCount,
            showChapterName: provider.config.showChapterName,
            showProgressRatio: provider.config.showProgressRatio,
          ),
        ),
      ),
    );
  }

  Widget _buildMenu(MangaProvider provider) {
    return GestureDetector(
      excludeFromSemantics: true,
      onTap: provider.hideMenu,
      child: Container(
        color: Colors.black54,
        child: Column(
          children: <Widget>[
            AppBar(
              backgroundColor: Colors.black87,
              surfaceTintColor: Colors.transparent,
              title: Text(
                provider.bookName ?? '',
                style: const TextStyle(color: Colors.white),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
              leading: IconButton(
                tooltip: MaterialLocalizations.of(context).backButtonTooltip,
                icon: const Icon(Icons.arrow_back, color: Colors.white),
                onPressed: () {
                  Navigator.of(context).maybePop();
                },
              ),
              actions: <Widget>[
                IconButton(
                  tooltip: '隐藏漫画菜单',
                  icon: const Icon(Icons.close, color: Colors.white),
                  onPressed: provider.hideMenu,
                ),
                IconButton(
                  tooltip: '漫画设置',
                  icon: const Icon(Icons.settings, color: Colors.white),
                  onPressed: () {
                    _showSettingsPanel(context, provider);
                  },
                ),
              ],
            ),
            const Spacer(),
            _buildBottomControls(provider),
          ],
        ),
      ),
    );
  }

  Widget _buildBottomControls(MangaProvider provider) {
    return Container(
      color: Colors.black87,
      padding: const EdgeInsets.all(16),
      child: SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            SizedBox(
              width: double.infinity,
              child: Wrap(
                alignment: WrapAlignment.spaceBetween,
                spacing: 12,
                runSpacing: 4,
                children: <Widget>[
                  Text(
                    '${provider.currentPageIndex + 1}/${provider.currentChapterImageCount}',
                    style: const TextStyle(color: Colors.white),
                  ),
                  Text(
                    '章节 ${provider.currentChapterIndex + 1}/${provider.totalChapterCount}',
                    style: const TextStyle(color: Colors.white),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 16),
            SizedBox(
              width: double.infinity,
              child: Wrap(
                alignment: WrapAlignment.spaceEvenly,
                children: <Widget>[
                  IconButton(
                    tooltip: '上一章',
                    color: Colors.white,
                    disabledColor: Colors.white38,
                    icon: const Icon(Icons.skip_previous),
                    onPressed: provider.hasPreviousChapter
                        ? () async {
                            await provider.jumpTo(
                              chapterIndex: provider.currentChapterIndex - 1,
                            );
                          }
                        : null,
                  ),
                  IconButton(
                    tooltip: '上一页',
                    color: Colors.white,
                    disabledColor: Colors.white38,
                    icon: const Icon(Icons.arrow_back),
                    onPressed:
                        provider.currentPageIndex > 0 ||
                            provider.hasPreviousChapter
                        ? () async {
                            await provider.previousPage();
                          }
                        : null,
                  ),
                  IconButton(
                    tooltip: '下一页',
                    color: Colors.white,
                    disabledColor: Colors.white38,
                    icon: const Icon(Icons.arrow_forward),
                    onPressed:
                        provider.currentPageIndex <
                                provider.currentChapterImageCount - 1 ||
                            provider.hasNextChapter
                        ? () async {
                            await provider.nextPage();
                          }
                        : null,
                  ),
                  IconButton(
                    tooltip: '下一章',
                    color: Colors.white,
                    disabledColor: Colors.white38,
                    icon: const Icon(Icons.skip_next),
                    onPressed: provider.hasNextChapter
                        ? () async {
                            await provider.jumpTo(
                              chapterIndex: provider.currentChapterIndex + 1,
                            );
                          }
                        : null,
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildLoadingOverlay() {
    return Container(
      color: Colors.black54,
      child: const Center(
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: <Widget>[
            CircularProgressIndicator(color: Colors.white),
            SizedBox(height: 16),
            Text('加载中...', style: TextStyle(color: Colors.white)),
          ],
        ),
      ),
    );
  }

  Widget _buildErrorOverlay(String message) {
    return Container(
      color: Colors.black54,
      child: Center(
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: <Widget>[
            const Icon(Icons.error_outline, color: Colors.red, size: 64),
            const SizedBox(height: 16),
            Text(
              message,
              textAlign: TextAlign.center,
              style: const TextStyle(color: Colors.white),
            ),
            const SizedBox(height: 16),
            ElevatedButton(
              onPressed: () {
                // 重试加载
                _initializeManga();
              },
              child: const Text('重试'),
            ),
          ],
        ),
      ),
    );
  }

  void _showSettingsPanel(BuildContext context, MangaProvider provider) {
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      useSafeArea: true,
      builder: (BuildContext context) {
        return ListenableBuilder(
          listenable: provider,
          builder: (context, child) => MangaSettingsPanel(
            config: provider.config,
            onConfigChanged: provider.updateConfig,
          ),
        );
      },
    );
  }
}
