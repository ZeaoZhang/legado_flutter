# 更换封面功能 (Change Cover)

## 功能概述

书籍封面更换功能，支持三种方式更换书籍封面：
1. **从相册选择** - 从手机相册中选择图片作为封面
2. **自定义URL** - 输入网络图片URL作为封面
3. **恢复默认** - 清除自定义封面，使用书源原始封面

## 目录结构

```
changecover/
├── change_cover_page.dart          # 封面更换主页面
├── widgets/
│   ├── cover_source_selector.dart  # 封面来源选择器
│   ├── cover_preview.dart          # 封面预览组件
│   └── cover_url_input.dart        # URL输入组件
└── README.md                       # 本文档
```

## 使用方法

### 1. 在书籍详情页集成

```dart
import 'package:legado_ios/pages/book/changecover/change_cover_page.dart';

// 在书籍详情页添加按钮
IconButton(
  icon: const Icon(Icons.edit),
  tooltip: '更换封面',
  onPressed: () async {
    final result = await Navigator.push(
      context,
      MaterialPageRoute(
        builder: (context) => ChangeCoverPage(book: book),
      ),
    );

    // 如果返回 true 表示封面已更新，刷新页面
    if (result == true) {
      setState(() {
        // 重新加载书籍数据
      });
    }
  },
)
```

### 2. 在书架长按菜单集成

```dart
import 'package:legado_ios/pages/book/changecover/change_cover_page.dart';

PopupMenuButton<String>(
  itemBuilder: (context) => [
    const PopupMenuItem(
      value: 'changeCover',
      child: Text('更换封面'),
    ),
    // 其他菜单项...
  ],
  onSelected: (value) {
    if (value == 'changeCover') {
      Navigator.push(
        context,
        MaterialPageRoute(
          builder: (context) => ChangeCoverPage(book: book),
        ),
      );
    }
  },
)
```

## 核心组件说明

### ChangeCoverProvider

状态管理类，负责：
- 管理封面来源切换
- 处理相册选择逻辑
- 验证自定义URL
- 保存封面到数据库
- 加载状态和错误处理

### ChangeCoverPage

主页面，包含：
- 当前封面显示（原始 + 自定义）
- 封面来源选择器
- 新封面预览
- 保存/取消操作

### CoverSourceSelector

封面来源选择器，提供三个选项：
- 从相册选择
- 自定义URL
- 恢复默认封面

### CoverPreview

封面预览组件，支持：
- 网络图片预览
- 本地图片预览
- 加载状态显示
- 错误提示

### CoverUrlInput

URL输入组件，功能：
- URL输入框
- 实时验证
- 剪贴板粘贴
- 预览功能

## 数据流

```
用户操作 → ChangeCoverProvider → BookRepository → 数据库
                ↓
           notifyListeners()
                ↓
            UI 更新
```

## 权限配置

### iOS (Info.plist)

已添加以下权限：
```xml
<key>NSPhotoLibraryUsageDescription</key>
<string>需要访问相册以选择书籍封面</string>
<key>NSPhotoLibraryAddUsageDescription</key>
<string>需要保存封面图片到相册</string>
<key>NSCameraUsageDescription</key>
<string>需要使用相机拍摄书籍封面</string>
```

### Android (AndroidManifest.xml)

如需支持Android，需添加：
```xml
<uses-permission android:name="android.permission.READ_EXTERNAL_STORAGE"/>
<uses-permission android:name="android.permission.WRITE_EXTERNAL_STORAGE"/>
<uses-permission android:name="android.permission.CAMERA"/>
```

## 依赖项

```yaml
dependencies:
  image_picker: ^1.0.0      # 相册和相机选择
  dio: ^5.7.0               # 网络请求（已有）
  path_provider: ^2.1.5     # 本地存储（已有）
  provider: ^6.1.0          # 状态管理（已有）
```

## 存储说明

### 本地图片存储

从相册选择的图片会被保存到：
```
{ApplicationDocumentsDirectory}/covers/{bookUrl.hashCode}_{timestamp}.jpg
```

### 数据库字段

使用 `books` 表的 `custom_cover_url` 字段：
- 存储自定义封面URL（网络或本地路径）
- 为 null 时使用 `cover_url`（原始封面）

## 特性

### 已实现
- ✅ 从相册选择图片
- ✅ 自定义URL输入
- ✅ 恢复默认封面
- ✅ 封面预览
- ✅ URL验证
- ✅ 本地存储
- ✅ 错误处理
- ✅ 加载状态

### 未实现（后续优化）
- ⬜ 网络搜索封面（需要图片搜索API）
- ⬜ 图片裁剪功能
- ⬜ 图片压缩优化
- ⬜ 缓存管理
- ⬜ 批量更换封面

## 性能考虑

1. **图片大小限制**：选择的图片限制在 5MB 以内
2. **图片质量**：保存时压缩质量设为 85%
3. **图片尺寸**：最大宽度 1200px，最大高度 1600px
4. **内存管理**：及时释放大图资源

## 错误处理

Provider 提供统一的错误处理：
- 相册权限拒绝
- 图片文件过大
- URL验证失败
- 网络请求超时
- 保存失败

所有错误都会通过 `errorMessage` 暴露给UI层。

## 测试建议

### 功能测试
1. 从相册选择正常大小的图片
2. 从相册选择超大图片（>5MB）
3. 输入有效的图片URL
4. 输入无效的URL
5. 恢复默认封面
6. 保存和取消操作

### 边界测试
1. 无网络环境下的URL输入
2. 权限被拒绝的情况
3. 本地存储空间不足
4. 图片格式不支持

### UI测试
1. 加载状态显示
2. 错误提示显示
3. 深色模式适配
4. 不同屏幕尺寸适配

## 对齐Android版本

与Android版本 `ui/book/changecover` 功能对齐程度：

| 功能 | Android | iOS | 备注 |
|------|---------|-----|------|
| 从相册选择 | ❌ | ✅ | iOS新增 |
| 网络搜索封面 | ✅ | ⬜ | 待实现 |
| 自定义URL | ✅ | ✅ | 已对齐 |
| 恢复默认 | ✅ | ✅ | 已对齐 |
| 封面预览 | ✅ | ✅ | 已对齐 |
| 书源搜索 | ✅ | ⬜ | 待实现 |

## 相关文件

- Provider: `/lib/providers/change_cover_provider.dart`
- Repository: `/lib/repositories/book_repository.dart`
- Model: `/lib/models/book.dart`

## 维护者

- 创建时间: 2025-09-30
- Flutter版本: ^3.9.2
- 依赖 Android 版本参考: `legado/app/src/main/java/io/legado/app/ui/book/changecover/`