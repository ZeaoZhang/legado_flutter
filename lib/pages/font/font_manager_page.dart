import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import 'package:legado_ios/models/font_info.dart';
import 'package:legado_ios/providers/font_manager_provider.dart';
import 'package:legado_ios/pages/font/dialogs/font_preview_dialog.dart';
import 'package:legado_ios/pages/font/widgets/font_list_item.dart';
import 'package:legado_ios/utils/responsive/responsive_utils.dart';

/// 字体管理页面
class FontManagerPage extends StatefulWidget {
  const FontManagerPage({super.key});

  @override
  State<FontManagerPage> createState() => _FontManagerPageState();
}

class _FontManagerPageState extends State<FontManagerPage>
    with SingleTickerProviderStateMixin {
  late final TabController _tabController;
  String _searchQuery = '';
  final TextEditingController _searchController = TextEditingController();

  @override
  void initState() {
    super.initState();
    _tabController = TabController(length: 3, vsync: this);
  }

  @override
  void dispose() {
    _tabController.dispose();
    _searchController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final double searchBarHeight = _resolveAppBarBottomHeight(context);

    return Scaffold(
      appBar: AppBar(
        title: const Text('字体管理', maxLines: 1, overflow: TextOverflow.ellipsis),
        bottom: PreferredSize(
          preferredSize: Size.fromHeight(searchBarHeight),
          child: Column(
            children: <Widget>[
              // 搜索框
              Padding(
                padding: const EdgeInsets.symmetric(
                  horizontal: 16,
                  vertical: 8,
                ),
                child: TextField(
                  controller: _searchController,
                  decoration: InputDecoration(
                    hintText: '搜索字体...',
                    prefixIcon: const Icon(Icons.search),
                    suffixIcon: _searchQuery.isNotEmpty
                        ? IconButton(
                            tooltip: '清除搜索',
                            icon: const Icon(Icons.clear),
                            onPressed: () {
                              _searchController.clear();
                              setState(() {
                                _searchQuery = '';
                              });
                            },
                          )
                        : null,
                    border: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(8),
                    ),
                    contentPadding: const EdgeInsets.symmetric(horizontal: 16),
                  ),
                  onChanged: (String value) {
                    setState(() {
                      _searchQuery = value;
                    });
                  },
                ),
              ),

              // Tab栏
              TabBar(
                controller: _tabController,
                isScrollable: true,
                tabs: const <Widget>[
                  Tab(text: '系统字体'),
                  Tab(text: '内置字体'),
                  Tab(text: '自定义字体'),
                ],
              ),
            ],
          ),
        ),
        actions: <Widget>[
          // 刷新按钮
          IconButton(
            icon: const Icon(Icons.refresh),
            tooltip: '刷新',
            onPressed: () {
              context.read<FontManagerProvider>().refreshFonts();
            },
          ),
        ],
      ),
      body: Consumer<FontManagerProvider>(
        builder:
            (
              BuildContext context,
              FontManagerProvider provider,
              Widget? child,
            ) {
              if (provider.isLoading) {
                return const Center(child: CircularProgressIndicator());
              }

              return TabBarView(
                controller: _tabController,
                children: <Widget>[
                  // 系统字体列表
                  _buildFontList(provider, provider.systemFonts),

                  // 内置字体列表
                  _buildFontList(provider, provider.builtinFonts),

                  // 自定义字体列表
                  _buildFontList(provider, provider.customFonts),
                ],
              );
            },
      ),
      floatingActionButton: FloatingActionButton.extended(
        heroTag: 'font_manager_fab',
        onPressed: _importFont,
        icon: const Icon(Icons.add),
        label: const Text('导入字体'),
      ),
    );
  }

  /// 根据字体缩放调整顶部搜索区高度，避免固定高度压缩内容
  double _resolveAppBarBottomHeight(BuildContext context) {
    final double textScale = MediaQuery.textScalerOf(context).scale(1.0);
    final bool isSmallScreen = ResponsiveUtils.isSmallScreen(context);
    final double extraHeight = ((textScale - 1) * 24).clamp(
      0.0,
      isSmallScreen ? 28.0 : 20.0,
    );
    return 96 + extraHeight;
  }

  /// 构建字体列表
  Widget _buildFontList(FontManagerProvider provider, List<FontInfo> fonts) {
    // 搜索过滤
    List<FontInfo> filteredFonts = fonts;
    if (_searchQuery.isNotEmpty) {
      final String lowerQuery = _searchQuery.toLowerCase();
      filteredFonts = fonts.where((FontInfo font) {
        return font.name.toLowerCase().contains(lowerQuery) ||
            font.family.toLowerCase().contains(lowerQuery);
      }).toList();
    }

    if (filteredFonts.isEmpty) {
      return Center(
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: <Widget>[
            Icon(
              _searchQuery.isNotEmpty
                  ? Icons.search_off
                  : Icons.font_download_off,
              size: 64,
              color: Theme.of(context).colorScheme.onSurfaceVariant,
            ),
            const SizedBox(height: 16),
            Text(
              _searchQuery.isNotEmpty ? '未找到匹配的字体' : '暂无字体',
              style: TextStyle(
                fontSize: 16,
                color: Theme.of(context).colorScheme.onSurfaceVariant,
              ),
            ),
          ],
        ),
      );
    }

    return RefreshIndicator(
      onRefresh: () => provider.refreshFonts(),
      child: ListView.builder(
        padding: const EdgeInsets.only(bottom: 80),
        itemCount: filteredFonts.length,
        itemBuilder: (BuildContext context, int index) {
          final FontInfo font = filteredFonts[index];
          final bool isSelected = font.id == provider.selectedFontId;

          return FontListItem(
            font: font,
            isSelected: isSelected,
            onTap: () => _selectFont(provider, font),
            onPreview: () => _previewFont(font),
            onDelete: font.type == FontType.custom
                ? () => _deleteFont(provider, font)
                : null,
          );
        },
      ),
    );
  }

  /// 选择字体
  Future<void> _selectFont(FontManagerProvider provider, FontInfo font) async {
    await provider.selectFontInfo(font);
    if (mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('已选择字体: ${font.name}'),
          duration: const Duration(seconds: 2),
        ),
      );
    }
  }

  /// 预览字体
  void _previewFont(FontInfo font) {
    showDialog<void>(
      context: context,
      builder: (BuildContext context) {
        return FontPreviewDialog(font: font);
      },
    );
  }

  /// 删除字体
  Future<void> _deleteFont(FontManagerProvider provider, FontInfo font) async {
    final bool? confirmed = await showDialog<bool>(
      context: context,
      builder: (BuildContext context) {
        return AlertDialog(
          title: const Text('确认删除'),
          content: Text('确定要删除字体 "${font.name}" 吗？'),
          actions: <Widget>[
            TextButton(
              onPressed: () => Navigator.of(context).pop(false),
              child: const Text('取消'),
            ),
            TextButton(
              onPressed: () => Navigator.of(context).pop(true),
              style: TextButton.styleFrom(foregroundColor: Colors.red),
              child: const Text('删除'),
            ),
          ],
        );
      },
    );

    if (confirmed == true) {
      final bool success = await provider.deleteFont(font.id);
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(success ? '字体已删除' : '删除失败'),
            backgroundColor: success ? null : Colors.red,
          ),
        );
      }
    }
  }

  /// 导入字体
  Future<void> _importFont() async {
    try {
      final FilePickerResult? result = await FilePicker.platform.pickFiles(
        type: FileType.custom,
        allowedExtensions: <String>['ttf', 'otf', 'ttc'],
        dialogTitle: '选择字体文件',
      );

      if (result != null && result.files.single.path != null) {
        final String filePath = result.files.single.path!;

        if (!mounted) {
          return;
        }

        // 显示导入进度
        showDialog<void>(
          context: context,
          barrierDismissible: false,
          builder: (BuildContext context) {
            return const Center(
              child: Card(
                child: Padding(
                  padding: EdgeInsets.all(20),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: <Widget>[
                      CircularProgressIndicator(),
                      SizedBox(height: 16),
                      Text('正在导入字体...'),
                    ],
                  ),
                ),
              ),
            );
          },
        );

        final FontManagerProvider provider = context
            .read<FontManagerProvider>();
        final bool success = await provider.importFont(filePath);

        if (!mounted) {
          return;
        }

        Navigator.of(context).pop(); // 关闭进度对话框

        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(success ? '字体导入成功' : '字体导入失败'),
            backgroundColor: success ? null : Colors.red,
          ),
        );

        if (success) {
          // 切换到自定义字体标签
          _tabController.animateTo(2);
        }
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('导入失败：选择文件时出错'),
            backgroundColor: Colors.red,
          ),
        );
      }
    }
  }
}
