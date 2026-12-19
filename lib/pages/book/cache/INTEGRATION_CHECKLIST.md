# Cache Management Integration Checklist

## 集成步骤清单

### ✅ 第一步：添加依赖

在 `pubspec.yaml` 中添加：

```yaml
dependencies:
  archive: ^3.4.0  # 新增：ZIP压缩支持

  # 确保以下依赖已存在
  provider: ^6.0.0
  cached_network_image: ^3.3.0
  path_provider: ^2.1.0
  json_annotation: ^4.8.0

dev_dependencies:
  build_runner: ^2.4.0
  json_serializable: ^6.7.0
```

然后运行：
```bash
flutter pub get
```

---

### ✅ 第二步：生成JSON代码

运行代码生成器：

```bash
flutter pub run build_runner build --delete-conflicting-outputs
```

这将为 `lib/models/cache_info.dart` 生成 `cache_info.g.dart` 文件。

---

### ✅ 第三步：注册Provider

在 `lib/main.dart` 中添加 `CacheProvider`：

```dart
import 'package:provider/provider.dart';
import 'providers/cache_provider.dart';

void main() {
  runApp(
    MultiProvider(
      providers: [
        // ... 现有的providers
        ChangeNotifierProvider(create: (_) => CacheProvider()),
      ],
      child: const MyApp(),
    ),
  );
}
```

---

### ✅ 第四步：添加导航入口

#### 选项A：在书架页面添加缓存管理入口

```dart
// 在书架页面的AppBar或菜单中
IconButton(
  icon: const Icon(Icons.download),
  onPressed: () {
    Navigator.push(
      context,
      MaterialPageRoute(
        builder: (context) => const CacheListPage(),
      ),
    );
  },
  tooltip: '缓存管理',
)
```

#### 选项B：在设置页面添加

```dart
// 在设置页面的列表中
ListTile(
  leading: const Icon(Icons.download),
  title: const Text('缓存管理'),
  subtitle: const Text('管理章节缓存'),
  trailing: const Icon(Icons.chevron_right),
  onTap: () {
    Navigator.push(
      context,
      MaterialPageRoute(
        builder: (context) => const CacheListPage(),
      ),
    );
  },
)
```

#### 选项C：在书籍详情页添加

```dart
// 在书籍详情页的操作按钮中
IconButton(
  icon: const Icon(Icons.cloud_download),
  onPressed: () {
    Navigator.push(
      context,
      MaterialPageRoute(
        builder: (context) => CacheDetailPage(book: book),
      ),
    );
  },
  tooltip: '缓存管理',
)
```

---

### ✅ 第五步：验证数据库表

确保 `book_chapters` 表包含以下字段：

```sql
CREATE TABLE IF NOT EXISTS book_chapters (
  -- ... 其他字段
  is_cached INTEGER DEFAULT 0,
  chapter_size INTEGER DEFAULT 0,
  -- ... 其他字段
);
```

如果缺少，需要添加数据库迁移：

```dart
// 在 database_migrations.dart 中添加
if (oldVersion < [新版本号]) {
  await db.execute('''
    ALTER TABLE book_chapters ADD COLUMN is_cached INTEGER DEFAULT 0;
  ''');
  await db.execute('''
    ALTER TABLE book_chapters ADD COLUMN chapter_size INTEGER DEFAULT 0;
  ''');
}
```

---

### ✅ 第六步：添加必要的导入

在需要使用缓存功能的文件中添加导入：

```dart
// 缓存页面
import 'package:legado_ios/pages/book/cache/cache_list_page.dart';
import 'package:legado_ios/pages/book/cache/cache_detail_page.dart';
import 'package:legado_ios/pages/book/cache/cache_settings_page.dart';

// Provider
import 'package:legado_ios/providers/cache_provider.dart';

// 模型（如需要）
import 'package:legado_ios/models/cache_info.dart';
```

---

### ✅ 第七步：测试基本功能

#### 1. 打开缓存列表页面
```dart
// 应该能看到统计信息和已缓存书籍列表
Navigator.push(
  context,
  MaterialPageRoute(builder: (context) => const CacheListPage()),
);
```

#### 2. 测试缓存功能
- 选择一本书
- 点击缓存按钮
- 选择"缓存全部"或"缓存未读"
- 查看任务列表，确认任务状态

#### 3. 测试清理功能
- 清理单本书缓存
- 验证文件已删除
- 验证统计信息更新

---

## 快速验证步骤

### 1. 编译检查

```bash
flutter analyze
```

应该没有错误。

### 2. 运行应用

```bash
flutter run
```

### 3. 功能测试

1. **打开缓存管理页面**
   - 应该能看到"暂无缓存"或已有缓存列表

2. **创建缓存任务**
   - 选择一本书
   - 点击缓存
   - 观察任务进度

3. **查看缓存详情**
   - 点击已缓存的书籍
   - 应该看到章节列表和缓存状态

4. **打开设置**
   - 应该能修改并发数、清理天数等

---

## 常见集成问题

### 问题1：编译错误 - 找不到 cache_info.g.dart

**解决方案：**
```bash
flutter pub run build_runner build --delete-conflicting-outputs
```

### 问题2：Provider not found

**解决方案：**
确保在 `main.dart` 中正确注册了 `CacheProvider`。

### 问题3：导航错误

**解决方案：**
检查导入路径是否正确：
```dart
import 'package:legado_ios/pages/book/cache/cache_list_page.dart';
```

### 问题4：数据库字段缺失

**解决方案：**
添加数据库迁移或在数据库创建时包含这些字段。

### 问题5：缓存失败

**解决方案：**
1. 检查书源规则是否正确
2. 验证网络连接
3. 查看日志错误信息

---

## 可选：高级集成

### 1. 添加快捷操作

在书架列表项中添加长按菜单：

```dart
PopupMenuButton(
  itemBuilder: (context) => [
    const PopupMenuItem(
      value: 'cache',
      child: Row(
        children: [
          Icon(Icons.download),
          SizedBox(width: 8),
          Text('缓存章节'),
        ],
      ),
    ),
  ],
  onSelected: (value) {
    if (value == 'cache') {
      Navigator.push(
        context,
        MaterialPageRoute(
          builder: (context) => CacheDetailPage(book: book),
        ),
      );
    }
  },
)
```

### 2. 添加缓存状态指示器

在书架列表项中显示缓存状态：

```dart
Consumer<CacheProvider>(
  builder: (context, provider, child) {
    final cacheInfo = provider.getBookCacheInfo(book.bookUrl);

    if (cacheInfo != null && cacheInfo.isFullyCached) {
      return const Icon(Icons.download_done, color: Colors.green);
    } else if (cacheInfo != null && cacheInfo.isPartiallyCached) {
      return const Icon(Icons.downloading, color: Colors.orange);
    }

    return const SizedBox.shrink();
  },
)
```

### 3. 添加后台任务通知

监听缓存任务完成：

```dart
final provider = context.read<CacheProvider>();
final task = await provider.cacheAllChapters(book);

// 监听任务完成
provider.getTaskStream(task.taskId)?.listen((updatedTask) {
  if (updatedTask.isCompleted) {
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          updatedTask.isSuccess
              ? '《${updatedTask.bookName}》缓存完成'
              : '《${updatedTask.bookName}》缓存失败',
        ),
      ),
    );
  }
});
```

---

## 完成检查

全部完成后，应该能够：

- [ ] 打开缓存管理页面
- [ ] 查看缓存统计信息
- [ ] 创建缓存任务
- [ ] 查看任务进度
- [ ] 暂停/继续/取消任务
- [ ] 查看书籍缓存详情
- [ ] 选择章节缓存
- [ ] 清理缓存
- [ ] 修改缓存设置
- [ ] 验证缓存完整性
- [ ] 导出导入缓存（UI待完善）

---

## 下一步

1. **完善导出导入UI**
   - 集成文件选择器
   - 添加导出进度提示

2. **优化用户体验**
   - 添加更多快捷操作
   - 改进错误提示
   - 优化加载动画

3. **扩展功能**
   - WebDAV同步
   - 智能预缓存
   - 缓存分析

---

**如有问题，请参考：**
- [完整文档](README.md)
- [实施总结](../../../CACHE_MANAGEMENT_IMPLEMENTATION.md)
