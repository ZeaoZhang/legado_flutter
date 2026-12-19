# 漫画阅读器（Manga Reader）

## 概述

本模块为Legado iOS实现了完整的漫画阅读功能，参考Android版本的实现，使用Flutter最佳实践进行开发。

## 核心功能

### 1. 图片展示与交互
- ✅ 支持网络图片加载和缓存
- ✅ 双击缩放（可配置）
- ✅ 捏合缩放（可配置）
- ✅ 拖动平移
- ✅ 三种缩放模式：适应宽度、适应高度、自由缩放

### 2. 翻页模式
- ✅ 水平翻页（PageView）
- ✅ 垂直滚动（ListView）
- ✅ 点击区域翻页（左/右/中间）
- ✅ 支持禁用点击翻页

### 3. 预加载机制
- ✅ 智能预加载前后N页（可配置1-10页）
- ✅ 基于CachedNetworkImage的缓存
- ✅ 内存管理和资源释放
- ✅ 预加载队列控制

### 4. 进度管理
- ✅ 自动保存当前章节和页码
- ✅ 恢复阅读位置
- ✅ 实时进度百分比计算

### 5. UI组件
- ✅ 页码指示器（可自定义显示内容）
- ✅ 设置面板
- ✅ 章节切换器
- ✅ 加载状态和错误处理

## 文件结构

```
lib/pages/book/manga/
├── config/
│   └── manga_config.dart              # 漫画阅读配置
├── entities/
│   ├── manga_chapter.dart             # 章节数据模型
│   ├── manga_loading_state.dart       # 加载状态枚举
│   └── manga_page.dart                # 页面数据模型
├── providers/
│   └── manga_provider.dart            # 状态管理（Provider模式）
├── services/
│   └── manga_image_service.dart       # 图片加载服务
├── widgets/
│   ├── manga_chapter_switcher.dart    # 章节切换器
│   ├── manga_image_widget.dart        # 图片展示组件
│   ├── manga_page_indicator.dart      # 页码指示器
│   └── manga_settings_panel.dart      # 设置面板
├── manga_exports.dart                 # 统一导出文件
├── manga_reader_page.dart             # 主阅读页面
└── README.md                          # 本文档
```

## 使用方法

### 1. 基本集成

```dart
import 'package:legado_ios/pages/book/manga/manga_exports.dart';
import 'package:provider/provider.dart';
import 'package:dio/dio.dart';

// 创建Provider
final MangaImageService imageService = MangaImageService(dio: Dio());
final MangaProvider mangaProvider = MangaProvider(imageService: imageService);

// 使用ChangeNotifierProvider
ChangeNotifierProvider<MangaProvider>(
  create: (_) => mangaProvider,
  child: MangaReaderPage(
    bookUrl: 'book_url',
    bookName: 'Book Name',
    totalChapterCount: 100,
    initialChapterIndex: 0,
    initialPageIndex: 0,
  ),
)
```

### 2. 加载章节内容

```dart
// 在外部获取章节内容后调用
await mangaProvider.loadChapter(
  chapterIndex,
  chapterName: '第1章',
  content: chapterContentString,
);
```

### 3. 配置选项

```dart
// 加载配置
final MangaConfig config = await MangaConfig.load();

// 修改配置
final MangaConfig newConfig = config.copyWith(
  direction: MangaDirection.horizontal,
  scaleMode: MangaScaleMode.fitWidth,
  preloadCount: 5,
);

// 保存配置
await newConfig.save();
```

## 与Android实现对比

### 相似之处

| Android | Flutter | 说明 |
|---------|---------|------|
| ReadManga.kt | MangaProvider | 核心状态管理 |
| MangaAdapter | ListView/PageView | 列表/翻页展示 |
| MangaVH | MangaImageWidget | 图片展示组件 |
| RecyclerViewPreloader | MangaImageService.preloadAroundPage | 预加载机制 |
| MangaConfig | MangaConfig | 配置管理 |
| MangaPage | MangaPage | 页面数据模型 |

### 主要差异

1. **状态管理**
   - Android: 使用LiveData + ViewModel
   - Flutter: 使用Provider + ChangeNotifier

2. **图片加载**
   - Android: Glide + ProgressManager
   - Flutter: CachedNetworkImage + precacheImage

3. **手势处理**
   - Android: PhotoView自定义组件
   - Flutter: InteractiveViewer + GestureDetector

4. **UI架构**
   - Android: RecyclerView + ViewHolder
   - Flutter: ListView/PageView + Builder

## 已知限制

1. **图片URL解析**
   - 当前实现了基本的HTML解析和按行分割
   - 复杂的书源规则需要集成JavaScript引擎（flutter_js）

2. **进度同步**
   - 尚未实现WebDAV同步功能
   - 需要集成WebDAV模块后才能实现云端进度同步

3. **图片特效**
   - Android版本的墨水屏优化（EpaperTransformation）
   - Android版本的灰度处理（GrayscaleTransformation）
   - 这些需要在Flutter中使用ColorFilter或自定义ImageProvider实现

4. **性能优化**
   - 大图片的内存管理可能需要进一步优化
   - 快速滚动时的预加载策略可调整

## 后续改进建议

### 短期（1-2周）

1. **集成书源系统**
   ```dart
   // 从BookSource解析图片URL列表
   final List<String> imageUrls = await bookSourceService.getChapterImages(
     bookSource: source,
     book: book,
     chapter: chapter,
   );
   ```

2. **添加图片滤镜**
   ```dart
   // 实现ColorMatrix滤镜
   ColorFiltered(
     colorFilter: ColorFilter.matrix(mangaColorMatrix),
     child: Image(...),
   )
   ```

3. **手势优化**
   - 实现更流畅的滑动动画
   - 添加快速滑动检测
   - 优化点击区域判定

### 中期（3-4周）

1. **进度同步**
   - 集成WebDAV模块
   - 实现阅读进度云同步
   - 多设备进度同步提示

2. **阅读记录**
   - 保存阅读时长
   - 统计阅读数据
   - 阅读历史记录

3. **性能优化**
   - 实现图片内存池
   - 优化大图加载策略
   - 实现渐进式加载

### 长期（1-2月）

1. **高级功能**
   - 长图分割显示
   - 双页模式（适合横屏）
   - 自动翻页
   - 语音朗读（集成TTS）

2. **用户体验**
   - 更多主题支持
   - 夜间模式优化
   - 护眼模式
   - 自定义手势

3. **扩展性**
   - 插件系统支持
   - 自定义书源规则
   - 脚本扩展功能

## 集成检查清单

- [x] 创建核心实体类
- [x] 实现配置管理
- [x] 实现图片加载服务
- [x] 实现状态管理Provider
- [x] 创建UI组件
- [x] 实现主阅读页面
- [ ] 集成书源系统
- [ ] 添加数据库持久化
- [ ] 实现进度同步
- [ ] 性能测试与优化
- [ ] 用户体验测试
- [ ] 文档完善

## 技术栈

- **状态管理**: Provider 6.1.0
- **图片加载**: cached_network_image 3.3.1
- **网络请求**: dio 5.7.0
- **持久化**: shared_preferences 2.3.4
- **UI框架**: Flutter Material Design 3

## 参考资料

- [Android版本实现](../../legado/app/src/main/java/io/legado/app/ui/book/manga/)
- [Flutter最佳实践](../../../flutter_code_rule.md)
- [Provider状态管理](https://pub.dev/packages/provider)
- [CachedNetworkImage文档](https://pub.dev/packages/cached_network_image)
