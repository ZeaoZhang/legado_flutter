import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';

/// 骨架屏类型枚举
///
/// 定义不同场景下的骨架屏样式
enum SkeletonType {
  /// 单行文本骨架
  text,

  /// 列表项骨架（图标+文本）
  listItem,

  /// 书籍封面骨架
  bookCover,

  /// 卡片骨架
  card,

  /// 章节列表骨架
  chapterList,
}

/// iOS 风格骨架屏加载组件
///
/// 提供流畅的闪烁动画效果，支持多种预设类型，
/// 自动适配深色/浅色模式。
///
/// 使用示例：
/// ```dart
/// IOSSkeletonLoader(
///   type: SkeletonType.bookCover,
///   width: 120,
///   height: 160,
/// )
/// ```
class IOSSkeletonLoader extends StatefulWidget {
  /// 骨架屏类型
  final SkeletonType type;

  /// 列表项数量（仅对 chapterList 类型有效）
  final int itemCount;

  /// 自定义宽度
  final double? width;

  /// 自定义高度
  final double? height;

  /// 圆角半径
  final double borderRadius;

  const IOSSkeletonLoader({
    super.key,
    this.type = SkeletonType.text,
    this.itemCount = 3,
    this.width,
    this.height,
    this.borderRadius = 4.0,
  });

  @override
  State<IOSSkeletonLoader> createState() => _IOSSkeletonLoaderState();
}

class _IOSSkeletonLoaderState extends State<IOSSkeletonLoader>
    with SingleTickerProviderStateMixin {
  late AnimationController _shimmerController;

  @override
  void initState() {
    super.initState();
    _shimmerController = AnimationController(
      duration: const Duration(milliseconds: 1500),
      vsync: this,
    )..repeat();
  }

  @override
  void dispose() {
    _shimmerController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final Brightness brightness =
        CupertinoTheme.of(context).brightness ?? Brightness.light;
    final bool isDark = brightness == Brightness.dark;
    final Color baseColor = isDark
        ? Colors.grey.shade800
        : Colors.grey.shade300;
    final Color highlightColor = isDark
        ? Colors.grey.shade700
        : Colors.grey.shade100;

    return AnimatedBuilder(
      animation: _shimmerController,
      builder: (BuildContext context, Widget? child) {
        return ShaderMask(
          blendMode: BlendMode.srcATop,
          shaderCallback: (Rect bounds) => LinearGradient(
            colors: <Color>[baseColor, highlightColor, baseColor],
            stops: <double>[
              (_shimmerController.value - 0.3).clamp(0.0, 1.0),
              _shimmerController.value,
              (_shimmerController.value + 0.3).clamp(0.0, 1.0),
            ],
            begin: const Alignment(-1.0, -0.3),
            end: const Alignment(1.0, 0.3),
          ).createShader(bounds),
          child: _buildContent(baseColor),
        );
      },
    );
  }

  Widget _buildContent(Color baseColor) {
    switch (widget.type) {
      case SkeletonType.text:
        return _buildTextSkeleton(baseColor);
      case SkeletonType.listItem:
        return _buildListItemSkeleton(baseColor);
      case SkeletonType.bookCover:
        return _buildBookCoverSkeleton(baseColor);
      case SkeletonType.card:
        return _buildCardSkeleton(baseColor);
      case SkeletonType.chapterList:
        return _buildChapterListSkeleton(baseColor);
    }
  }

  /// 构建单行文本骨架
  Widget _buildTextSkeleton(Color baseColor) {
    return Container(
      width: widget.width ?? double.infinity,
      height: widget.height ?? 16,
      decoration: BoxDecoration(
        color: baseColor,
        borderRadius: BorderRadius.circular(widget.borderRadius),
      ),
    );
  }

  /// 构建列表项骨架（图标+文本）
  Widget _buildListItemSkeleton(Color baseColor) {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
      child: Row(
        children: <Widget>[
          // 左侧图标/头像占位
          Container(
            width: 48,
            height: 64,
            decoration: BoxDecoration(
              color: baseColor,
              borderRadius: BorderRadius.circular(6),
            ),
          ),
          const SizedBox(width: 12),
          // 右侧文本区域
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                // 标题行
                Container(
                  width: double.infinity,
                  height: 16,
                  decoration: BoxDecoration(
                    color: baseColor,
                    borderRadius: BorderRadius.circular(widget.borderRadius),
                  ),
                ),
                const SizedBox(height: 8),
                // 副标题行
                Container(
                  width: 180,
                  height: 14,
                  decoration: BoxDecoration(
                    color: baseColor,
                    borderRadius: BorderRadius.circular(widget.borderRadius),
                  ),
                ),
                const SizedBox(height: 6),
                // 第三行（描述）
                Container(
                  width: 120,
                  height: 12,
                  decoration: BoxDecoration(
                    color: baseColor,
                    borderRadius: BorderRadius.circular(widget.borderRadius),
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  /// 构建书籍封面骨架
  Widget _buildBookCoverSkeleton(Color baseColor) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.center,
      children: <Widget>[
        // 封面图片占位
        Container(
          width: widget.width ?? 90,
          height: widget.height ?? 120,
          decoration: BoxDecoration(
            color: baseColor,
            borderRadius: BorderRadius.circular(6),
          ),
        ),
        const SizedBox(height: 8),
        // 书名占位
        Container(
          width: (widget.width ?? 90) * 0.9,
          height: 14,
          decoration: BoxDecoration(
            color: baseColor,
            borderRadius: BorderRadius.circular(widget.borderRadius),
          ),
        ),
      ],
    );
  }

  /// 构建卡片骨架
  Widget _buildCardSkeleton(Color baseColor) {
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: baseColor.withValues(alpha: 0.3),
        borderRadius: BorderRadius.circular(12),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          // 标题
          Container(
            width: double.infinity,
            height: 20,
            decoration: BoxDecoration(
              color: baseColor,
              borderRadius: BorderRadius.circular(widget.borderRadius),
            ),
          ),
          const SizedBox(height: 12),
          // 内容行1
          Container(
            width: double.infinity,
            height: 14,
            decoration: BoxDecoration(
              color: baseColor,
              borderRadius: BorderRadius.circular(widget.borderRadius),
            ),
          ),
          const SizedBox(height: 8),
          // 内容行2
          Container(
            width: 200,
            height: 14,
            decoration: BoxDecoration(
              color: baseColor,
              borderRadius: BorderRadius.circular(widget.borderRadius),
            ),
          ),
        ],
      ),
    );
  }

  /// 构建章节列表骨架
  Widget _buildChapterListSkeleton(Color baseColor) {
    return Column(
      children: List<Widget>.generate(widget.itemCount, (int index) {
        // 错落效果：奇偶行宽度不同
        final double lineWidth = index.isEven ? 220.0 : 180.0;
        return Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
          child: Container(
            width: lineWidth,
            height: 16,
            decoration: BoxDecoration(
              color: baseColor,
              borderRadius: BorderRadius.circular(widget.borderRadius),
            ),
          ),
        );
      }),
    );
  }
}

// ============================================================================
// 预设骨架屏组件
// ============================================================================

/// 书架骨架屏
///
/// 用于书架页面加载时显示的网格骨架屏
///
/// 使用示例：
/// ```dart
/// BookshelfSkeleton(
///   itemCount: 9,
///   crossAxisCount: 3,
/// )
/// ```
class BookshelfSkeleton extends StatelessWidget {
  /// 骨架项数量
  final int itemCount;

  /// 每行显示数量
  final int crossAxisCount;

  const BookshelfSkeleton({
    super.key,
    this.itemCount = 9,
    this.crossAxisCount = 3,
  });

  @override
  Widget build(BuildContext context) {
    return GridView.builder(
      padding: const EdgeInsets.all(16),
      physics: const NeverScrollableScrollPhysics(),
      shrinkWrap: true,
      gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
        crossAxisCount: crossAxisCount,
        childAspectRatio: 0.65,
        crossAxisSpacing: 12,
        mainAxisSpacing: 16,
      ),
      itemCount: itemCount,
      itemBuilder: (BuildContext context, int index) =>
          const IOSSkeletonLoader(type: SkeletonType.bookCover),
    );
  }
}

/// 搜索结果骨架屏
///
/// 用于搜索结果加载时显示的列表骨架屏
///
/// 使用示例：
/// ```dart
/// SearchResultSkeleton(itemCount: 5)
/// ```
class SearchResultSkeleton extends StatelessWidget {
  /// 骨架项数量
  final int itemCount;

  const SearchResultSkeleton({super.key, this.itemCount = 5});

  @override
  Widget build(BuildContext context) {
    return ListView.builder(
      physics: const NeverScrollableScrollPhysics(),
      shrinkWrap: true,
      itemCount: itemCount,
      itemBuilder: (BuildContext context, int index) =>
          const IOSSkeletonLoader(type: SkeletonType.listItem),
    );
  }
}

/// 章节列表骨架屏
///
/// 用于章节列表加载时显示的骨架屏，
/// 带有错落感的文本行布局
///
/// 使用示例：
/// ```dart
/// ChapterListSkeleton(itemCount: 10)
/// ```
class ChapterListSkeleton extends StatelessWidget {
  /// 骨架项数量
  final int itemCount;

  const ChapterListSkeleton({super.key, this.itemCount = 10});

  @override
  Widget build(BuildContext context) {
    return ListView.builder(
      physics: const NeverScrollableScrollPhysics(),
      shrinkWrap: true,
      itemCount: itemCount,
      itemBuilder: (BuildContext context, int index) => Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
        child: IOSSkeletonLoader(
          type: SkeletonType.text,
          // 错落感：奇偶行宽度不同
          width: index.isEven ? 200 : 180,
        ),
      ),
    );
  }
}

/// 阅读内容骨架屏
///
/// 用于阅读页面内容加载时显示的骨架屏，
/// 模拟段落文本的布局
///
/// 使用示例：
/// ```dart
/// ReadingContentSkeleton()
/// ```
class ReadingContentSkeleton extends StatelessWidget {
  /// 行数
  final int lineCount;

  const ReadingContentSkeleton({super.key, this.lineCount = 15});

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: List<Widget>.generate(lineCount, (int index) {
          // 最后一行较短，模拟段落结尾
          final bool isLastLine = index == lineCount - 1;
          return Padding(
            padding: const EdgeInsets.only(bottom: 12),
            child: IOSSkeletonLoader(
              type: SkeletonType.text,
              width: isLastLine ? 200 : null,
              height: 16,
            ),
          );
        }),
      ),
    );
  }
}

/// 发现页骨架屏
///
/// 用于发现页加载时显示的卡片骨架屏
///
/// 使用示例：
/// ```dart
/// ExploreSkeleton(itemCount: 3)
/// ```
class ExploreSkeleton extends StatelessWidget {
  /// 骨架项数量
  final int itemCount;

  const ExploreSkeleton({super.key, this.itemCount = 3});

  @override
  Widget build(BuildContext context) {
    return ListView.builder(
      physics: const NeverScrollableScrollPhysics(),
      shrinkWrap: true,
      padding: const EdgeInsets.all(16),
      itemCount: itemCount,
      itemBuilder: (BuildContext context, int index) => const Padding(
        padding: EdgeInsets.only(bottom: 16),
        child: IOSSkeletonLoader(type: SkeletonType.card),
      ),
    );
  }
}

/// RSS 文章列表骨架屏
///
/// 用于 RSS 文章列表加载时显示的骨架屏
///
/// 使用示例：
/// ```dart
/// RssArticleSkeleton(itemCount: 5)
/// ```
class RssArticleSkeleton extends StatelessWidget {
  /// 骨架项数量
  final int itemCount;

  const RssArticleSkeleton({super.key, this.itemCount = 5});

  @override
  Widget build(BuildContext context) {
    return ListView.builder(
      physics: const NeverScrollableScrollPhysics(),
      shrinkWrap: true,
      itemCount: itemCount,
      itemBuilder: (BuildContext context, int index) =>
          const _RssArticleSkeletonItem(),
    );
  }
}

/// RSS 文章骨架项
class _RssArticleSkeletonItem extends StatefulWidget {
  const _RssArticleSkeletonItem();

  @override
  State<_RssArticleSkeletonItem> createState() =>
      _RssArticleSkeletonItemState();
}

class _RssArticleSkeletonItemState extends State<_RssArticleSkeletonItem>
    with SingleTickerProviderStateMixin {
  late AnimationController _shimmerController;

  @override
  void initState() {
    super.initState();
    _shimmerController = AnimationController(
      duration: const Duration(milliseconds: 1500),
      vsync: this,
    )..repeat();
  }

  @override
  void dispose() {
    _shimmerController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final Brightness brightness =
        CupertinoTheme.of(context).brightness ?? Brightness.light;
    final bool isDark = brightness == Brightness.dark;
    final Color baseColor = isDark
        ? Colors.grey.shade800
        : Colors.grey.shade300;
    final Color highlightColor = isDark
        ? Colors.grey.shade700
        : Colors.grey.shade100;

    return AnimatedBuilder(
      animation: _shimmerController,
      builder: (BuildContext context, Widget? child) {
        return ShaderMask(
          blendMode: BlendMode.srcATop,
          shaderCallback: (Rect bounds) => LinearGradient(
            colors: <Color>[baseColor, highlightColor, baseColor],
            stops: <double>[
              (_shimmerController.value - 0.3).clamp(0.0, 1.0),
              _shimmerController.value,
              (_shimmerController.value + 0.3).clamp(0.0, 1.0),
            ],
            begin: const Alignment(-1.0, -0.3),
            end: const Alignment(1.0, 0.3),
          ).createShader(bounds),
          child: _buildContent(baseColor),
        );
      },
    );
  }

  Widget _buildContent(Color baseColor) {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          // 左侧内容
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                // 标题（两行）
                Container(
                  width: double.infinity,
                  height: 18,
                  decoration: BoxDecoration(
                    color: baseColor,
                    borderRadius: BorderRadius.circular(4),
                  ),
                ),
                const SizedBox(height: 6),
                Container(
                  width: 180,
                  height: 18,
                  decoration: BoxDecoration(
                    color: baseColor,
                    borderRadius: BorderRadius.circular(4),
                  ),
                ),
                const SizedBox(height: 10),
                // 来源和时间
                Container(
                  width: 120,
                  height: 12,
                  decoration: BoxDecoration(
                    color: baseColor,
                    borderRadius: BorderRadius.circular(4),
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(width: 12),
          // 右侧缩略图
          Container(
            width: 80,
            height: 60,
            decoration: BoxDecoration(
              color: baseColor,
              borderRadius: BorderRadius.circular(6),
            ),
          ),
        ],
      ),
    );
  }
}

/// 通用骨架屏包装器
///
/// 将 shimmer 动画效果应用到任意子组件
///
/// 使用示例：
/// ```dart
/// SkeletonWrapper(
///   child: Container(
///     width: 100,
///     height: 20,
///     color: Colors.grey,
///   ),
/// )
/// ```
class SkeletonWrapper extends StatefulWidget {
  /// 子组件
  final Widget child;

  /// 是否启用动画
  final bool enabled;

  const SkeletonWrapper({super.key, required this.child, this.enabled = true});

  @override
  State<SkeletonWrapper> createState() => _SkeletonWrapperState();
}

class _SkeletonWrapperState extends State<SkeletonWrapper>
    with SingleTickerProviderStateMixin {
  late AnimationController _shimmerController;

  @override
  void initState() {
    super.initState();
    _shimmerController = AnimationController(
      duration: const Duration(milliseconds: 1500),
      vsync: this,
    );

    if (widget.enabled) {
      _shimmerController.repeat();
    }
  }

  @override
  void didUpdateWidget(SkeletonWrapper oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.enabled != oldWidget.enabled) {
      if (widget.enabled) {
        _shimmerController.repeat();
      } else {
        _shimmerController.stop();
      }
    }
  }

  @override
  void dispose() {
    _shimmerController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (!widget.enabled) {
      return widget.child;
    }

    final Brightness brightness =
        CupertinoTheme.of(context).brightness ?? Brightness.light;
    final bool isDark = brightness == Brightness.dark;
    final Color baseColor = isDark
        ? Colors.grey.shade800
        : Colors.grey.shade300;
    final Color highlightColor = isDark
        ? Colors.grey.shade700
        : Colors.grey.shade100;

    return AnimatedBuilder(
      animation: _shimmerController,
      builder: (BuildContext context, Widget? child) {
        return ShaderMask(
          blendMode: BlendMode.srcATop,
          shaderCallback: (Rect bounds) => LinearGradient(
            colors: <Color>[baseColor, highlightColor, baseColor],
            stops: <double>[
              (_shimmerController.value - 0.3).clamp(0.0, 1.0),
              _shimmerController.value,
              (_shimmerController.value + 0.3).clamp(0.0, 1.0),
            ],
            begin: const Alignment(-1.0, -0.3),
            end: const Alignment(1.0, 0.3),
          ).createShader(bounds),
          child: widget.child,
        );
      },
    );
  }
}
