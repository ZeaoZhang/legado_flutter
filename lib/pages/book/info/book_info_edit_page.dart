import 'package:legado_ios/utils/logger.dart';
import 'package:flutter/material.dart';
import 'package:legado_ios/widgets/common/confirm_discard.dart';
import 'package:provider/provider.dart';
import 'package:legado_ios/models/book.dart';
import 'package:legado_ios/models/book_group.dart';
import 'package:legado_ios/repositories/book_repository.dart';
import 'package:legado_ios/widgets/common/adaptive_dropdown_form_field.dart';

/// 书籍信息编辑页面
class BookInfoEditPage extends StatefulWidget {
  final Book book;

  const BookInfoEditPage({super.key, required this.book});

  @override
  State<BookInfoEditPage> createState() => _BookInfoEditPageState();
}

class _BookInfoEditPageState extends State<BookInfoEditPage> {
  final _formKey = GlobalKey<FormState>();

  late TextEditingController _nameController;
  late TextEditingController _authorController;
  late TextEditingController _kindController;
  late TextEditingController _customTagController;
  late TextEditingController _introController;
  late TextEditingController _customIntroController;
  late TextEditingController _tocRuleController;

  bool _useCustomIntro = false;
  int _selectedGroup = 0;
  List<BookGroup> _groups = [];

  bool get _hasChanges =>
      _nameController.text.trim() != widget.book.name ||
      _authorController.text.trim() != widget.book.author ||
      _kindController.text.trim() != (widget.book.kind ?? '') ||
      _customTagController.text.trim() != (widget.book.customTag ?? '') ||
      _tocRuleController.text.trim() != (widget.book.tocRule ?? '') ||
      _customIntroController.text.trim() != (widget.book.customIntro ?? '') ||
      _useCustomIntro != (widget.book.customIntro?.isNotEmpty ?? false) ||
      _selectedGroup != widget.book.group;

  @override
  void initState() {
    super.initState();

    // 初始化控制器
    _nameController = TextEditingController(text: widget.book.name);
    _authorController = TextEditingController(text: widget.book.author);
    _kindController = TextEditingController(text: widget.book.kind ?? '');
    _customTagController = TextEditingController(
      text: widget.book.customTag ?? '',
    );
    _introController = TextEditingController(text: widget.book.intro ?? '');
    _customIntroController = TextEditingController(
      text: widget.book.customIntro ?? '',
    );
    _tocRuleController = TextEditingController(text: widget.book.tocRule ?? '');

    _useCustomIntro =
        widget.book.customIntro != null && widget.book.customIntro!.isNotEmpty;
    _selectedGroup = widget.book.group;

    // 加载分组列表
    _loadGroups();
  }

  @override
  void dispose() {
    _nameController.dispose();
    _authorController.dispose();
    _kindController.dispose();
    _customTagController.dispose();
    _introController.dispose();
    _customIntroController.dispose();
    _tocRuleController.dispose();
    super.dispose();
  }

  Future<void> _loadGroups() async {
    try {
      final repository = context.read<BookRepository>();
      final groups = await repository.getAllGroups();
      if (mounted) {
        setState(() {
          _groups = groups;
        });
      }
    } catch (e) {
      AppLogger.instance.debug('Error loading groups: $e');
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);

    return Scaffold(
      backgroundColor: theme.colorScheme.surface,
      appBar: AppBar(
        backgroundColor: theme.colorScheme.surface,
        foregroundColor: theme.colorScheme.onSurface,
        surfaceTintColor: Colors.transparent,
        elevation: 0,
        scrolledUnderElevation: 0,
        shape: Border(
          bottom: BorderSide(color: theme.colorScheme.outlineVariant),
        ),
        titleTextStyle: theme.textTheme.titleMedium?.copyWith(
          color: theme.colorScheme.onSurface,
          fontWeight: FontWeight.w600,
        ),
        title: const Text('编辑书籍'),
        leading: IconButton(
          icon: const Icon(Icons.close),
          tooltip: '关闭',
          onPressed: () => Navigator.of(context).maybePop(),
        ),
        actions: [
          TextButton(
            onPressed: _handleSave,
            style: TextButton.styleFrom(
              foregroundColor: theme.colorScheme.onSurface,
            ),
            child: const Text('保存'),
          ),
        ],
      ),
      body: Form(
        key: _formKey,
        onChanged: () => setState(() {}),
        canPop: !_hasChanges,
        onPopInvokedWithResult: (didPop, result) async {
          if (didPop) return;
          await confirmDiscardAndPop(context, '未保存的书籍信息修改将丢失。');
        },
        child: SafeArea(
          top: false,
          child: Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 680),
              child: ListView(
                padding: const EdgeInsets.all(20),
                children: [
                  // 书名
                  TextFormField(
                    controller: _nameController,
                    decoration: const InputDecoration(
                      labelText: '书名',
                      border: OutlineInputBorder(),
                      prefixIcon: Icon(Icons.book),
                    ),
                    validator: (value) {
                      if (value == null || value.trim().isEmpty) {
                        return '请输入书名';
                      }
                      if (value.length > 100) {
                        return '书名不能超过100个字符';
                      }
                      return null;
                    },
                    maxLength: 100,
                  ),
                  const SizedBox(height: 16),

                  // 作者
                  TextFormField(
                    controller: _authorController,
                    decoration: const InputDecoration(
                      labelText: '作者',
                      border: OutlineInputBorder(),
                      prefixIcon: Icon(Icons.person),
                    ),
                    validator: (value) {
                      if (value == null || value.trim().isEmpty) {
                        return '请输入作者';
                      }
                      if (value.length > 50) {
                        return '作者名不能超过50个字符';
                      }
                      return null;
                    },
                    maxLength: 50,
                  ),
                  const SizedBox(height: 16),

                  // 分类
                  TextFormField(
                    controller: _kindController,
                    decoration: const InputDecoration(
                      labelText: '分类',
                      hintText: '例如：玄幻、都市、言情等',
                      border: OutlineInputBorder(),
                      prefixIcon: Icon(Icons.category),
                    ),
                    maxLength: 50,
                  ),
                  const SizedBox(height: 16),

                  // 自定义标签
                  TextFormField(
                    controller: _customTagController,
                    decoration: const InputDecoration(
                      labelText: '自定义标签',
                      hintText: '用逗号分隔多个标签',
                      border: OutlineInputBorder(),
                      prefixIcon: Icon(Icons.local_offer),
                    ),
                    maxLength: 100,
                  ),
                  const SizedBox(height: 16),

                  // 所属分组
                  AdaptiveDropdownFormField<int>(
                    initialValue: _selectedGroup,
                    decoration: const InputDecoration(
                      labelText: '所属分组',
                      border: OutlineInputBorder(),
                      prefixIcon: Icon(Icons.folder),
                    ),
                    items: [
                      const DropdownMenuItem(value: 0, child: Text('未分组')),
                      ..._groups.map(
                        (group) => DropdownMenuItem(
                          value: group.groupId,
                          child: Text(group.groupName),
                        ),
                      ),
                    ],
                    onChanged: (value) {
                      if (value != null) {
                        setState(() {
                          _selectedGroup = value;
                        });
                      }
                    },
                  ),
                  const SizedBox(height: 16),

                  // TOC Rule for TXT books
                  if (widget.book.type == 0) ...[
                    TextFormField(
                      controller: _tocRuleController,
                      decoration: const InputDecoration(
                        labelText: '目录规则 (正则表达式)',
                        hintText: '用于从TXT文件提取章节的正则表达式',
                        border: OutlineInputBorder(),
                        prefixIcon: Icon(Icons.rule),
                      ),
                      maxLines: 2,
                    ),
                    const SizedBox(height: 24),
                  ],

                  // 简介分隔符
                  Text(
                    '书籍简介',
                    style: theme.textTheme.titleMedium?.copyWith(
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                  const SizedBox(height: 8),

                  // 原始简介（只读）
                  TextFormField(
                    controller: _introController,
                    decoration: const InputDecoration(
                      labelText: '原始简介',
                      hintText: '从书源获取的简介',
                      border: OutlineInputBorder(),
                      helperText: '此简介为只读，无法编辑',
                    ),
                    maxLines: 5,
                    readOnly: true,
                    enabled: false,
                  ),
                  const SizedBox(height: 16),

                  // 使用自定义简介开关
                  SwitchListTile(
                    title: const Text('使用自定义简介'),
                    subtitle: const Text('启用后将优先显示自定义简介'),
                    value: _useCustomIntro,
                    onChanged: (value) {
                      setState(() {
                        _useCustomIntro = value;
                      });
                    },
                    contentPadding: EdgeInsets.zero,
                  ),
                  const SizedBox(height: 8),

                  // 自定义简介
                  if (_useCustomIntro) ...[
                    TextFormField(
                      controller: _customIntroController,
                      decoration: const InputDecoration(
                        labelText: '自定义简介',
                        hintText: '输入自定义的书籍简介',
                        border: OutlineInputBorder(),
                      ),
                      maxLines: 8,
                      maxLength: 500,
                      validator: (value) {
                        if (_useCustomIntro &&
                            (value == null || value.trim().isEmpty)) {
                          return '请输入自定义简介';
                        }
                        return null;
                      },
                    ),
                    const SizedBox(height: 16),
                  ],

                  // 提示信息
                  ColoredBox(
                    color: theme.colorScheme.surfaceContainer,
                    child: Padding(
                      padding: const EdgeInsets.all(12.0),
                      child: Row(
                        children: [
                          Icon(
                            Icons.info_outline,
                            size: 20,
                            color: theme.colorScheme.onSurfaceVariant,
                          ),
                          const SizedBox(width: 8),
                          Expanded(
                            child: Text(
                              '修改后的信息仅在本地生效，不影响书源数据',
                              style: theme.textTheme.bodySmall?.copyWith(
                                color: theme.colorScheme.onSurfaceVariant,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  /// 处理保存
  void _handleSave() {
    if (!_formKey.currentState!.validate()) {
      return;
    }

    // 创建更新后的书籍对象
    final updatedBook = widget.book.copyWith(
      name: _nameController.text.trim(),
      author: _authorController.text.trim(),
      kind: _kindController.text.trim().isEmpty
          ? null
          : _kindController.text.trim(),
      customTag: _customTagController.text.trim().isEmpty
          ? null
          : _customTagController.text.trim(),
      customIntro:
          _useCustomIntro && _customIntroController.text.trim().isNotEmpty
          ? _customIntroController.text.trim()
          : null,
      group: _selectedGroup,
      tocRule: _tocRuleController.text.trim().isEmpty
          ? null
          : _tocRuleController.text.trim(),
    );

    // 返回更新后的书籍
    Navigator.pop(context, updatedBook);
  }
}
