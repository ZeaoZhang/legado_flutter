import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'package:legado_ios/providers/theme_provider.dart';
import 'package:legado_ios/models/custom_theme.dart';
import 'package:legado_ios/pages/settings/theme/theme_preview_dialog.dart';
import 'package:legado_ios/pages/settings/widgets/setting_save_feedback.dart';
import 'package:legado_ios/utils/app_router.dart';
import 'package:legado_ios/utils/share_helper.dart';

/// Theme gallery page for browsing and selecting themes
class ThemeGalleryPage extends StatefulWidget {
  final bool showPresetsOnly;
  final bool showCustomOnly;

  const ThemeGalleryPage({
    super.key,
    this.showPresetsOnly = false,
    this.showCustomOnly = false,
  });

  @override
  State<ThemeGalleryPage> createState() => _ThemeGalleryPageState();
}

class _ThemeGalleryPageState extends State<ThemeGalleryPage>
    with SingleTickerProviderStateMixin {
  late TabController _tabController;
  String _searchQuery = '';
  ThemeCategory? _selectedCategory;

  @override
  void initState() {
    super.initState();
    _tabController = TabController(length: 2, vsync: this);
  }

  @override
  void dispose() {
    _tabController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('主题库'),
        bottom: widget.showPresetsOnly || widget.showCustomOnly
            ? null
            : TabBar(
                controller: _tabController,
                tabs: const [
                  Tab(text: '预设主题'),
                  Tab(text: '自定义主题'),
                ],
              ),
        actions: [
          IconButton(
            tooltip: '搜索主题',
            icon: const Icon(Icons.search),
            onPressed: _showSearchDialog,
          ),
          PopupMenuButton<ThemeCategory?>(
            icon: const Icon(Icons.filter_list),
            tooltip: '筛选分类',
            onSelected: (category) {
              setState(() {
                _selectedCategory = category;
              });
            },
            itemBuilder: (context) => [
              const PopupMenuItem(value: null, child: Text('全部')),
              ...ThemeCategory.values.map((category) {
                return PopupMenuItem(
                  value: category,
                  child: Row(
                    children: [
                      Icon(category.icon, size: 20),
                      const SizedBox(width: 8),
                      Text(category.displayName),
                    ],
                  ),
                );
              }),
            ],
          ),
        ],
      ),
      body: widget.showPresetsOnly || widget.showCustomOnly
          ? _buildThemeGrid(widget.showPresetsOnly)
          : TabBarView(
              controller: _tabController,
              children: [
                _buildThemeGrid(true), // Presets
                _buildThemeGrid(false), // Custom
              ],
            ),
      floatingActionButton:
          widget.showCustomOnly ||
              (!widget.showPresetsOnly && _tabController.index == 1)
          ? FloatingActionButton.extended(
              heroTag: 'theme_gallery_fab',
              onPressed: () => context.goToThemeEditor(),
              icon: const Icon(Icons.add),
              label: const Text('创建主题'),
            )
          : null,
    );
  }

  Widget _buildThemeGrid(bool showPresets) {
    return Consumer<ThemeProvider>(
      builder: (context, themeProvider, _) {
        final themes = _getFilteredThemes(themeProvider, showPresets);

        if (themes.isEmpty) {
          return _buildEmptyState(showPresets);
        }

        final textScale = MediaQuery.textScalerOf(context).scale(14) / 14;
        return GridView.builder(
          padding: const EdgeInsets.all(16),
          gridDelegate: SliverGridDelegateWithMaxCrossAxisExtent(
            maxCrossAxisExtent: textScale > 1.2 ? 320 : 200,
            crossAxisSpacing: 16,
            mainAxisSpacing: 16,
            mainAxisExtent: 200 + 72 * textScale,
          ),
          itemCount: themes.length,
          itemBuilder: (context, index) {
            return _ThemePreviewCard(
              theme: themes[index],
              isSelected: themes[index].id == themeProvider.currentTheme?.id,
              onTap: () => _onThemeTap(context, themes[index]),
              onLongPress: () => _showThemeOptions(context, themes[index]),
            );
          },
        );
      },
    );
  }

  List<CustomTheme> _getFilteredThemes(
    ThemeProvider themeProvider,
    bool showPresets,
  ) {
    List<CustomTheme> themes = showPresets
        ? themeProvider.allThemes.where((t) => t.isPreset).toList()
        : themeProvider.customThemes;

    // Apply category filter
    if (_selectedCategory != null) {
      themes = themes.where((t) => t.category == _selectedCategory).toList();
    }

    // Apply search filter
    if (_searchQuery.isNotEmpty) {
      final query = _searchQuery.toLowerCase();
      themes = themes.where((t) {
        return t.name.toLowerCase().contains(query) ||
            (t.description?.toLowerCase().contains(query) ?? false);
      }).toList();
    }

    return themes;
  }

  Widget _buildEmptyState(bool showPresets) {
    return Center(
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          Icon(
            showPresets
                ? Icons.palette_outlined
                : Icons.add_photo_alternate_outlined,
            size: 64,
            color: Colors.grey,
          ),
          const SizedBox(height: 16),
          Text(
            showPresets ? '没有找到预设主题' : '还没有自定义主题',
            style: Theme.of(
              context,
            ).textTheme.titleMedium?.copyWith(color: Colors.grey),
          ),
          if (!showPresets) ...[
            const SizedBox(height: 8),
            ElevatedButton.icon(
              onPressed: () => context.goToThemeEditor(),
              icon: const Icon(Icons.add),
              label: const Text('创建第一个主题'),
            ),
          ],
        ],
      ),
    );
  }

  void _onThemeTap(BuildContext context, CustomTheme theme) {
    showDialog<void>(
      context: context,
      builder: (dialogContext) => ThemePreviewDialog(
        theme: theme,
        onApply: () {
          Navigator.pop(dialogContext);
          _applyTheme(theme);
        },
      ),
    );
  }

  Future<void> _applyTheme(CustomTheme theme) async {
    final result = context.read<ThemeProvider>().applyTheme(
      theme,
      stopSchedule: true,
    );
    final saved = await result;
    if (!mounted) return;
    if (!saved) {
      await saveSetting(context, result, label: '主题');
      return;
    }
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text('已应用主题: ${theme.name}')));
  }

  void _showThemeOptions(BuildContext context, CustomTheme theme) {
    final themeProvider = context.read<ThemeProvider>();

    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      builder: (sheetContext) => SafeArea(
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              ListTile(
                leading: const Icon(Icons.check),
                title: const Text('应用主题'),
                onTap: () {
                  Navigator.pop(sheetContext);
                  _applyTheme(theme);
                },
              ),
              ListTile(
                leading: const Icon(Icons.visibility),
                title: const Text('预览主题'),
                onTap: () {
                  Navigator.pop(sheetContext);
                  _onThemeTap(context, theme);
                },
              ),
              if (!theme.isPreset) ...[
                ListTile(
                  leading: const Icon(Icons.edit),
                  title: const Text('编辑主题'),
                  onTap: () {
                    Navigator.pop(sheetContext);
                    context.goToThemeEditor(theme);
                  },
                ),
                ListTile(
                  leading: const Icon(Icons.copy),
                  title: const Text('复制主题'),
                  onTap: () {
                    Navigator.pop(sheetContext);
                    final newTheme = theme.copyWith(
                      id: 'custom_${DateTime.now().millisecondsSinceEpoch}',
                      name: '${theme.name} (副本)',
                      isPreset: false,
                    );
                    context.goToThemeEditor(newTheme);
                  },
                ),
                ListTile(
                  leading: const Icon(Icons.delete, color: Colors.red),
                  title: const Text(
                    '删除主题',
                    style: TextStyle(color: Colors.red),
                  ),
                  onTap: () {
                    Navigator.pop(sheetContext);
                    _showDeleteConfirmation(context, theme);
                  },
                ),
              ] else ...[
                ListTile(
                  leading: const Icon(Icons.copy),
                  title: const Text('基于此主题创建'),
                  onTap: () {
                    Navigator.pop(sheetContext);
                    final newTheme = theme.copyWith(
                      id: 'custom_${DateTime.now().millisecondsSinceEpoch}',
                      name: '${theme.name} (自定义)',
                      isPreset: false,
                    );
                    context.goToThemeEditor(newTheme);
                  },
                ),
              ],
              ListTile(
                leading: const Icon(Icons.share),
                title: const Text('分享主题'),
                onTap: () {
                  Navigator.pop(sheetContext);
                  ShareHelper.shareText(
                    themeProvider.exportThemeToJson(theme),
                    subject: theme.name,
                    context: context,
                  );
                },
              ),
            ],
          ),
        ),
      ),
    );
  }

  void _showDeleteConfirmation(BuildContext context, CustomTheme theme) {
    showDialog(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('删除主题'),
        content: Text('确定要删除主题"${theme.name}"吗？此操作无法撤销。'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('取消'),
          ),
          TextButton(
            onPressed: () async {
              try {
                await context.read<ThemeProvider>().removeCustomTheme(theme.id);
                if (context.mounted) {
                  Navigator.pop(context);
                  ScaffoldMessenger.of(
                    context,
                  ).showSnackBar(const SnackBar(content: Text('主题已删除')));
                }
              } catch (e) {
                if (context.mounted) {
                  Navigator.pop(context);
                  ScaffoldMessenger.of(
                    context,
                  ).showSnackBar(SnackBar(content: Text('删除失败: $e')));
                }
              }
            },
            style: TextButton.styleFrom(foregroundColor: Colors.red),
            child: const Text('删除'),
          ),
        ],
      ),
    );
  }

  void _showSearchDialog() {
    showDialog(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('搜索主题'),
        content: TextField(
          autofocus: true,
          decoration: const InputDecoration(
            hintText: '输入主题名称或描述',
            prefixIcon: Icon(Icons.search),
          ),
          onChanged: (value) {
            setState(() {
              _searchQuery = value;
            });
          },
        ),
        actions: [
          TextButton(
            onPressed: () {
              setState(() {
                _searchQuery = '';
              });
              Navigator.pop(context);
            },
            child: const Text('清除'),
          ),
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('确定'),
          ),
        ],
      ),
    );
  }
}

/// Theme preview card widget
class _ThemePreviewCard extends StatelessWidget {
  final CustomTheme theme;
  final bool isSelected;
  final VoidCallback onTap;
  final VoidCallback onLongPress;

  const _ThemePreviewCard({
    required this.theme,
    required this.isSelected,
    required this.onTap,
    required this.onLongPress,
  });

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    return GestureDetector(
      onTap: onTap,
      onLongPress: onLongPress,
      child: Card(
        elevation: isSelected ? 8 : 2,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(12),
          side: isSelected
              ? BorderSide(color: colorScheme.primary, width: 2)
              : BorderSide.none,
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            // Color preview
            Expanded(
              flex: 3,
              child: Container(
                decoration: BoxDecoration(
                  color: theme.colors.background,
                  borderRadius: const BorderRadius.vertical(
                    top: Radius.circular(12),
                  ),
                ),
                child: Stack(
                  children: [
                    // Color blocks
                    Row(
                      children: [
                        Expanded(child: Container(color: theme.colors.primary)),
                        Expanded(
                          child: Container(color: theme.colors.secondary),
                        ),
                      ],
                    ),
                    // Surface overlay
                    Positioned(
                      bottom: 0,
                      left: 0,
                      right: 0,
                      height: 60,
                      child: Container(
                        color: theme.colors.surface,
                        padding: const EdgeInsets.all(8),
                        child: Row(
                          children: [
                            Icon(
                              Icons.book,
                              color: theme.colors.onSurface,
                              size: 16,
                            ),
                            const SizedBox(width: 4),
                            Expanded(
                              child: Container(
                                height: 4,
                                decoration: BoxDecoration(
                                  color: theme.colors.onSurface.withValues(
                                    alpha: 0.3,
                                  ),
                                  borderRadius: BorderRadius.circular(2),
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                    // Selected indicator
                    if (isSelected)
                      Positioned(
                        top: 8,
                        right: 8,
                        child: Container(
                          padding: const EdgeInsets.all(4),
                          decoration: BoxDecoration(
                            color: colorScheme.primary,
                            shape: BoxShape.circle,
                          ),
                          child: Icon(
                            Icons.check,
                            semanticLabel: '当前主题',
                            color: colorScheme.onPrimary,
                            size: 16,
                          ),
                        ),
                      ),
                  ],
                ),
              ),
            ),
            // Theme info
            Expanded(
              flex: 2,
              child: Padding(
                padding: const EdgeInsets.all(12),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Icon(
                          theme.category.icon,
                          size: 16,
                          color: Theme.of(context).textTheme.bodySmall?.color,
                        ),
                        const SizedBox(width: 4),
                        Expanded(
                          child: Text(
                            theme.name,
                            style: Theme.of(context).textTheme.titleSmall,
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 4),
                    Row(
                      children: [
                        Icon(
                          theme.isDark ? Icons.dark_mode : Icons.light_mode,
                          size: 12,
                          color: Theme.of(context).textTheme.bodySmall?.color,
                        ),
                        const SizedBox(width: 4),
                        Expanded(
                          child: Text(
                            theme.isDark ? '深色' : '浅色',
                            style: Theme.of(context).textTheme.bodySmall,
                          ),
                        ),
                        if (theme.isPreset) ...[
                          Icon(
                            Icons.verified,
                            size: 12,
                            color: Theme.of(context).colorScheme.primary,
                          ),
                        ],
                      ],
                    ),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
