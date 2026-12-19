# 书架管理功能实现文档

## 概述
本模块实现了 Legado iOS 版本的书架管理功能，对齐 Android 版本的 `ui/book/manage` 模块。

## 目录结构

```
lib/pages/book/manage/
├── book_manage_page.dart           # 书架管理主页面
├── README.md                       # 本文档
└── widgets/
    ├── book_manage_item.dart       # 可选择的书籍列表项组件
    ├── book_manage_action_bar.dart # 底部操作栏组件
    └── sort_filter_dialog.dart     # 排序筛选对话框

lib/providers/
└── book_manage_provider.dart       # 书架管理状态管理

lib/repositories/
└── book_repository.dart            # 扩展了批量操作方法
```

## 核心功能

### 1. BookManageProvider (状态管理)

**位置**: `/lib/providers/book_manage_provider.dart`

**功能**:
- 选中状态管理 (单选、多选、全选、反选)
- 排序功能 (5种排序类型：书名、作者、更新时间、添加时间、阅读时间)
- 筛选功能 (分组、书源、类型、状态)
- 搜索功能
- 批量操作 (删除、移动分组、缓存、清除缓存、更新信息)

**排序类型**:
```dart
enum BookSortType {
  byName,        // 按书名
  byAuthor,      // 按作者
  byUpdate,      // 按更新时间
  byTimeAdd,     // 按添加时间
  byTimeRead,    // 按最近阅读
}
```

**筛选类型**:
```dart
enum BookTypeFilter {
  all, local, network, audio
}

enum BookStatusFilter {
  all, completed, serializing
}
```

### 2. BookManagePage (主界面)

**位置**: `/lib/pages/book/manage/book_manage_page.dart`

**UI 布局**:
- **AppBar**:
  - 标题: "书架管理" 或搜索输入框
  - 左侧: 返回按钮
  - 右侧: 全选/反选、排序筛选、搜索按钮
- **Body**: 可滚动的书籍列表，支持下拉刷新
- **BottomNavigationBar**: 操作栏，显示选中数量和操作按钮

**交互功能**:
- 点击列表项切换选中状态
- 长按显示书籍详情
- 下拉刷新列表
- 实时搜索

### 3. BookManageItem (列表项组件)

**位置**: `/lib/pages/book/manage/widgets/book_manage_item.dart`

**显示内容**:
- 复选框 (选中状态指示)
- 书籍封面 (48x64, 带圆角和阴影)
- 书名 (粗体, 单行溢出省略)
- 作者和书源标签
- 最新章节标题
- 更新时间 (相对时间显示)
- 阅读进度 (当前章节/总章节)

**样式特性**:
- 选中状态高亮背景
- 深色模式支持
- 响应式布局

### 4. BookManageActionBar (操作栏)

**位置**: `/lib/pages/book/manage/widgets/book_manage_action_bar.dart`

**操作按钮**:
- 移动到分组 (带分组选择对话框)
- 删除 (带确认对话框，支持完全删除)
- 缓存 (批量下载章节)
- 清除缓存 (带确认对话框)
- 更多操作 (底部弹出菜单)

**更多操作菜单**:
- 更新书籍信息 (从书源重新获取)
- 导出书籍 (导出到文件)
- 更换书源 (批量切换书源)

**状态管理**:
- 按钮根据选中数量启用/禁用
- 显示选中书籍数量提示

### 5. SortFilterDialog (排序筛选对话框)

**位置**: `/lib/pages/book/manage/widgets/sort_filter_dialog.dart`

**排序选项**:
- 5种排序方式 (单选)
- 升序/降序切换开关

**筛选选项**:
- 分组筛选 (下拉选择)
- 书源筛选 (下拉选择)
- 类型筛选 (全部/本地/网络/音频)
- 状态筛选 (全部/已完结/连载中)

**操作按钮**:
- 取消: 关闭对话框
- 重置: 恢复默认设置
- 应用: 应用筛选并关闭

### 6. BookRepository 扩展

**位置**: `/lib/repositories/book_repository.dart`

**新增方法**:

```dart
// 带筛选条件的查询
Future<List<Book>> getBooksWithFilter({
  int? groupId,
  String? origin,
  int? type,
  String? keyword,
  String? orderBy,
})

// 批量更新分组
Future<int> batchUpdateGroup(List<String> bookUrls, int groupId)

// 批量更新排序
Future<void> batchUpdateOrder(Map<String, int> bookOrderMap)

// 批量更新字段
Future<int> batchUpdateField(List<String> bookUrls, String fieldName, dynamic value)

// 获取唯一书源列表
Future<List<String>> getUniqueOrigins()

// 获取唯一类型列表
Future<List<int>> getUniqueTypes()
```

## 与 Android 版本对齐

### 已实现功能
✅ 多选模式
✅ 全选/反选
✅ 批量删除 (支持完全删除)
✅ 批量移动分组
✅ 5种排序方式
✅ 升序/降序切换
✅ 分组筛选
✅ 书源筛选
✅ 类型筛选
✅ 状态筛选
✅ 搜索功能
✅ 下拉刷新

### 待完善功能
🔄 批量缓存 (需要集成缓存服务)
🔄 清除缓存 (需要集成缓存服务)
🔄 更新书籍信息 (需要集成书籍更新服务)
🔄 导出书籍 (需要实现导出逻辑)
🔄 更换书源 (需要实现书源切换逻辑)

## 集成方式

在书架页面添加管理入口:

```dart
// lib/pages/bookshelf/bookshelf_screen.dart
import '../book/manage/book_manage_page.dart';

// 在 AppBar 添加管理按钮
actions: [
  IconButton(
    icon: const Icon(Icons.edit),
    tooltip: '管理书架',
    onPressed: () {
      Navigator.push(
        context,
        MaterialPageRoute(
          builder: (context) => const BookManagePage(),
        ),
      );
    },
  ),
],
```

## 使用示例

### 基本使用

```dart
// 打开书架管理页面
Navigator.push(
  context,
  MaterialPageRoute(
    builder: (context) => const BookManagePage(),
  ),
);
```

### 指定初始分组

```dart
// 打开指定分组的管理页面
Navigator.push(
  context,
  MaterialPageRoute(
    builder: (context) => BookManagePage(
      initialGroupId: groupId,
    ),
  ),
);
```

### 监听选中状态

```dart
Consumer<BookManageProvider>(
  builder: (context, provider, _) {
    return Text('已选择 ${provider.selectedCount} 本书');
  },
)
```

## 性能优化建议

### 1. 列表性能
- 使用 `ListView.builder` 实现懒加载
- 封面图片使用缓存机制
- 避免在列表项中使用复杂的计算

### 2. 状态管理
- 使用 `Set<String>` 存储选中状态，O(1) 查询性能
- 筛选和排序在内存中进行，避免频繁数据库查询
- 使用 `notifyListeners()` 精确控制刷新时机

### 3. 批量操作
- 使用数据库事务提高批量操作效率
- 批量操作使用后台线程，避免阻塞 UI
- 操作完成后提供用户反馈

### 4. 内存管理
- 及时释放 Provider 资源 (`dispose`)
- 控制图片缓存大小
- 避免在内存中保存大量书籍数据

## 测试要点

### 功能测试
- [ ] 选中/取消选中单本书籍
- [ ] 全选/反选功能
- [ ] 各种排序方式正确性
- [ ] 各种筛选条件正确性
- [ ] 搜索功能实时响应
- [ ] 批量删除操作
- [ ] 批量移动分组操作

### UI 测试
- [ ] 深色模式显示正常
- [ ] 不同屏幕尺寸适配
- [ ] 选中状态视觉反馈清晰
- [ ] 长列表滚动流畅
- [ ] 对话框样式一致

### 边界测试
- [ ] 空列表显示
- [ ] 搜索无结果显示
- [ ] 网络错误处理
- [ ] 批量操作失败处理

## 依赖项

```yaml
dependencies:
  flutter:
    sdk: flutter
  provider: ^6.0.0
```

## 代码规范

- 遵循 Flutter 官方代码风格
- 使用 `dart format` 格式化代码
- 组件命名清晰表意
- 适当的代码注释
- 错误处理和日志记录

## 未来优化方向

1. **拖拽排序**: 支持长按拖拽调整书籍顺序
2. **批量编辑**: 批量修改书籍信息 (作者、标签等)
3. **自定义操作**: 允许用户自定义操作按钮
4. **导入导出**: 支持书籍信息导入导出
5. **云同步**: 与 WebDAV 集成，支持云端同步

## 相关文件

- Android 参考实现: `/legado/app/src/main/java/io/legado/app/ui/book/manage/`
- iOS 实现: `/legado_ios/lib/pages/book/manage/`
- 数据模型: `/legado_ios/lib/models/book.dart`
- 数据仓储: `/legado_ios/lib/repositories/book_repository.dart`

## 维护者

UI/UX Developer - Legado iOS Project

---

*最后更新: 2025-09-30*