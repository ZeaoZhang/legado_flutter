# 翻页动画系统 (Page Animation System)

## 概述

这是 Legado iOS 阅读器的翻页动画系统，提供5种不同的翻页效果。

## 动画类型

1. **覆盖翻页 (Cover)** - `cover_page_delegate.dart`
   - 新页面从侧边滑入覆盖旧页面
   - 带阴影效果
   - 适合大多数阅读场景

2. **滑动翻页 (Slide)** - `slide_page_delegate.dart`
   - 新旧页面同时滑动
   - 类似PageView效果
   - 动画流畅自然

3. **仿真翻页 (Simulation)** - `simulation_page_delegate.dart`
   - 模拟真实书本翻页
   - 当前为简化版本
   - 后续可优化为真实卷曲效果

4. **滚动翻页 (Scroll)** - `scroll_page_delegate.dart`
   - 垂直滚动
   - 类似ListView
   - 支持回弹动画

5. **无动画 (None)** - `none_page_delegate.dart`
   - 直接切换页面
   - 性能最优
   - 适合快速阅读

## 使用方法

### 1. 在ReadingView中使用

```dart
import 'package:legado_ios/pages/reader/widgets/reading_view.dart';
import 'package:legado_ios/models/reading/page_animation_config.dart';

ReadingView(
  currentPage: provider.currentPage,
  previousPage: provider.prevPage,
  nextPage: provider.nextPage,
  config: provider.readConfig, // 包含动画类型配置
  onTap: _handleTap,
  onPageChange: (direction) {
    // 处理页面切换
    if (direction == PageDirection.next) {
      provider.goToNextPage();
    }
  },
)
```

### 2. 切换动画类型

```dart
// 方法1：通过Provider
provider.setAnimationType(PageAnimationType.slide);

// 方法2：通过ReadConfig
final newConfig = config.copyWith(pageAnim: 1); // 1 = slide
provider.updateReadConfig(newConfig);
```

### 3. 创建自定义Delegate

```dart
import 'package:legado_ios/pages/reader/delegates/page_delegate_base.dart';

class MyCustomPageDelegate extends PageDelegateBase {
  MyCustomPageDelegate({
    required super.animationController,
    required super.config,
    required super.pageSize,
    super.onPageChange,
  });

  @override
  void onDragStart(DragStartDetails details) {
    // 处理拖拽开始
  }

  @override
  void onDragUpdate(DragUpdateDetails details) {
    // 处理拖拽更新
  }

  @override
  PageDirection onDragEnd(DragEndDetails details) {
    // 处理拖拽结束，返回翻页方向
    return PageDirection.next;
  }

  @override
  void drawPage(Canvas canvas, Size size, TextPage? currentPage,
      TextPage? nextPage, TextPage? previousPage) {
    // 使用统一的绘制方法
    if (currentPage != null) {
      drawTextPage(canvas, size, currentPage, Offset.zero);
    }
  }
}
```

## 架构

```
ReadingView
    ↓
PagePainter (CustomPainter)
    ↓
PageDelegateBase (抽象基类)
    ↓
具体Delegate实现 (Cover/Slide/Scroll/None/Simulation)
    ↓
drawTextPage() 统一绘制
```

## 核心方法

### PageDelegateBase

- `onPanStart()` - 处理拖拽开始
- `onPanUpdate()` - 处理拖拽更新
- `onPanEnd()` - 处理拖拽结束
- `drawPage()` - 绘制页面
- `drawTextPage()` - 统一的文本绘制方法
- `startAnimation()` - 开始翻页动画
- `cancelAnimation()` - 取消翻页动画

### PageDelegateFactory

- `createDelegate()` - 根据配置创建对应的Delegate

## 测试

运行测试：
```bash
flutter test test/pages/reader/delegates/page_delegate_test.dart
```

## 性能考虑

- 使用 CustomPainter 提高绘制效率
- TextPainter 应该被缓存（待优化）
- 动画时长设置为 300ms
- 支持硬件加速

## 后续优化

- [ ] 仿真翻页的真实卷曲效果
- [ ] TextPainter 缓存机制
- [ ] RepaintBoundary 隔离重绘
- [ ] 更多动画类型
- [ ] 动画参数可配置

## 参考

- Android Legado: `/legado/app/src/main/java/io/legado/app/ui/book/read/page/delegate/`
- Flutter CustomPainter: https://api.flutter.dev/flutter/rendering/CustomPainter-class.html
- Flutter Animation: https://docs.flutter.dev/development/ui/animations

## 作者

Claude (AI Assistant)

## 许可

MIT License
