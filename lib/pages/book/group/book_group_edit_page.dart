import 'package:flutter/material.dart';
import 'package:legado_ios/widgets/common/confirm_discard.dart';
import 'package:provider/provider.dart';
import 'package:legado_ios/models/book_group.dart';
import 'package:legado_ios/providers/book_group_provider.dart';

/// 分组编辑页面
///
/// 用于创建新分组或编辑现有分组
/// 支持配置:
/// - 分组名称
/// - 封面URL(可选)
/// - 是否启用刷新
/// - 书籍排序方式
class BookGroupEditPage extends StatefulWidget {
  /// 要编辑的分组,如果为null则是新建模式
  final BookGroup? group;

  const BookGroupEditPage({super.key, this.group});

  @override
  State<BookGroupEditPage> createState() => _BookGroupEditPageState();
}

class _BookGroupEditPageState extends State<BookGroupEditPage> {
  final _formKey = GlobalKey<FormState>();
  final _nameController = TextEditingController();
  final _coverController = TextEditingController();

  bool _enableRefresh = true;
  int _bookSort = -1; // -1表示使用默认排序
  bool _isLoading = false;

  bool get isEditMode => widget.group != null;

  bool get _hasChanges =>
      _nameController.text.trim() != (widget.group?.groupName ?? '') ||
      _coverController.text.trim() != (widget.group?.cover ?? '') ||
      _enableRefresh != (widget.group?.enableRefresh ?? true) ||
      _bookSort != (widget.group?.bookSort ?? -1);

  @override
  void initState() {
    super.initState();
    // 如果是编辑模式,填充现有数据
    if (isEditMode) {
      _nameController.text = widget.group!.groupName;
      _coverController.text = widget.group!.cover ?? '';
      _enableRefresh = widget.group!.enableRefresh;
      _bookSort = widget.group!.bookSort;
    }
  }

  @override
  void dispose() {
    _nameController.dispose();
    _coverController.dispose();
    super.dispose();
  }

  /// 保存分组
  Future<void> _saveGroup() async {
    if (!_formKey.currentState!.validate()) {
      return;
    }

    setState(() {
      _isLoading = true;
    });

    final provider = context.read<BookGroupProvider>();
    final groupName = _nameController.text.trim();
    final cover = _coverController.text.trim();

    bool success;
    if (isEditMode) {
      // 编辑模式
      final updatedGroup = widget.group!.copyWith(
        groupName: groupName,
        cover: cover.isEmpty ? null : cover,
        enableRefresh: _enableRefresh,
        bookSort: _bookSort,
      );
      success = await provider.updateGroup(updatedGroup);
    } else {
      // 新建模式
      success = await provider.addGroup(
        groupName: groupName,
        cover: cover.isEmpty ? null : cover,
        enableRefresh: _enableRefresh,
        bookSort: _bookSort,
      );
    }

    setState(() {
      _isLoading = false;
    });

    if (success) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(isEditMode ? '分组已更新' : '分组已创建'),
            backgroundColor: Colors.green,
          ),
        );
        Navigator.of(context).pop(true);
      }
    } else {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(provider.error ?? '操作失败'),
            backgroundColor: Colors.red,
          ),
        );
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;

    return Scaffold(
      appBar: AppBar(
        title: Text(isEditMode ? '编辑分组' : '新建分组'),
        actions: [
          if (!_isLoading)
            TextButton(onPressed: _saveGroup, child: const Text('保存'))
          else
            const Center(
              child: Padding(
                padding: EdgeInsets.all(16.0),
                child: SizedBox(
                  width: 20,
                  height: 20,
                  child: CircularProgressIndicator(strokeWidth: 2),
                ),
              ),
            ),
        ],
      ),
      body: Form(
        key: _formKey,
        onChanged: () => setState(() {}),
        canPop: !_hasChanges,
        onPopInvokedWithResult: (didPop, result) async {
          if (didPop) return;
          await confirmDiscardAndPop(context, '未保存的分组修改将丢失。');
        },
        child: ListView(
          padding: const EdgeInsets.all(16),
          children: [
            // 分组名称
            Card(
              child: Padding(
                padding: const EdgeInsets.all(16),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Wrap(
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: [
                        Icon(Icons.label, color: colorScheme.primary, size: 20),
                        const SizedBox(width: 8),
                        Text(
                          '分组名称',
                          style: theme.textTheme.titleMedium?.copyWith(
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                        Text(' *', style: TextStyle(color: colorScheme.error)),
                      ],
                    ),
                    const SizedBox(height: 12),
                    TextFormField(
                      controller: _nameController,
                      decoration: const InputDecoration(
                        hintText: '请输入分组名称',
                        border: OutlineInputBorder(),
                        prefixIcon: Icon(Icons.edit),
                      ),
                      validator: (value) {
                        if (value == null || value.trim().isEmpty) {
                          return '分组名称不能为空';
                        }
                        if (value.trim().length > 20) {
                          return '分组名称不能超过20个字符';
                        }
                        return null;
                      },
                      maxLength: 20,
                    ),
                  ],
                ),
              ),
            ),
            const SizedBox(height: 16),

            // 分组封面
            Card(
              child: Padding(
                padding: const EdgeInsets.all(16),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Wrap(
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: [
                        Icon(Icons.image, color: colorScheme.primary, size: 20),
                        const SizedBox(width: 8),
                        Text(
                          '分组封面',
                          style: theme.textTheme.titleMedium?.copyWith(
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                        const SizedBox(width: 8),
                        Text(
                          '(可选)',
                          style: theme.textTheme.bodySmall?.copyWith(
                            color: colorScheme.onSurface.withValues(alpha: 0.6),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 12),
                    TextFormField(
                      controller: _coverController,
                      decoration: const InputDecoration(
                        hintText: '请输入封面URL',
                        border: OutlineInputBorder(),
                        prefixIcon: Icon(Icons.link),
                      ),
                      maxLines: 2,
                    ),
                  ],
                ),
              ),
            ),
            const SizedBox(height: 16),

            // 高级设置
            Card(
              child: Padding(
                padding: const EdgeInsets.all(16),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Wrap(
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: [
                        Icon(
                          Icons.settings,
                          color: colorScheme.primary,
                          size: 20,
                        ),
                        const SizedBox(width: 8),
                        Text(
                          '高级设置',
                          style: theme.textTheme.titleMedium?.copyWith(
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 16),

                    // 启用刷新开关
                    SwitchListTile(
                      title: const Text('启用自动刷新'),
                      subtitle: const Text('在全局更新时是否更新该分组的书籍'),
                      value: _enableRefresh,
                      onChanged: (value) {
                        setState(() {
                          _enableRefresh = value;
                        });
                      },
                      contentPadding: EdgeInsets.zero,
                    ),
                    const Divider(),

                    // 书籍排序方式
                    Semantics(
                      container: true,
                      child: ListTile(
                        title: const Text('书籍排序方式'),
                        subtitle: Text(_getBookSortName(_bookSort)),
                        trailing: const Icon(Icons.arrow_forward_ios, size: 16),
                        contentPadding: EdgeInsets.zero,
                        onTap: _showBookSortDialog,
                      ),
                    ),
                  ],
                ),
              ),
            ),
            const SizedBox(height: 32),

            // 底部说明
            Container(
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: colorScheme.primaryContainer.withValues(alpha: 0.3),
                borderRadius: BorderRadius.circular(8),
              ),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Icon(
                    Icons.info_outline,
                    color: colorScheme.primary,
                    size: 20,
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      '分组用于组织和管理书籍。您可以将书籍添加到不同的分组中,方便查找和管理。',
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: colorScheme.onSurface.withValues(alpha: 0.7),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  /// 获取书籍排序方式名称
  String _getBookSortName(int sort) {
    switch (sort) {
      case -1:
        return '使用默认排序';
      case 0:
        return '按书名排序';
      case 1:
        return '按最近阅读排序';
      case 2:
        return '按更新时间排序';
      case 3:
        return '按添加时间排序';
      default:
        return '使用默认排序';
    }
  }

  /// 显示书籍排序方式选择对话框
  Future<void> _showBookSortDialog() async {
    final result = await showDialog<int>(
      context: context,
      builder: (context) => RadioGroup<int>(
        groupValue: _bookSort,
        onChanged: (value) {
          if (value != null) {
            Navigator.of(context).pop(value);
          }
        },
        child: SimpleDialog(
          title: const Text('选择书籍排序方式'),
          children: [
            _buildSortOption(-1, '使用默认排序'),
            _buildSortOption(0, '按书名排序'),
            _buildSortOption(1, '按最近阅读排序'),
            _buildSortOption(2, '按更新时间排序'),
            _buildSortOption(3, '按添加时间排序'),
          ],
        ),
      ),
    );

    if (result != null) {
      setState(() {
        _bookSort = result;
      });
    }
  }

  /// 构建排序选项
  Widget _buildSortOption(int value, String label) {
    return RadioListTile<int>(title: Text(label), value: value);
  }
}
