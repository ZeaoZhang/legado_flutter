import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import 'package:legado_ios/models/font_info.dart';
import 'package:legado_ios/providers/font_manager_provider.dart';
import 'package:legado_ios/pages/font/font_manager_page.dart';
import 'package:legado_ios/pages/font/widgets/font_list_item.dart';
import 'package:legado_ios/pages/font/dialogs/font_preview_dialog.dart';
import 'package:legado_ios/utils/responsive/responsive_utils.dart';

/// 字体选择对话框
class FontPickerDialog extends StatefulWidget {
  const FontPickerDialog({super.key});

  @override
  State<FontPickerDialog> createState() => _FontPickerDialogState();
}

class _FontPickerDialogState extends State<FontPickerDialog>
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
    final ThemeData theme = Theme.of(context);
    final double dialogHeight = ResponsiveUtils.resolvePanelHeight(
      context,
      factor: 0.82,
      minHeight: 360,
      maxHeight: 760,
      verticalMargin: 24,
    );

    return Dialog(
      insetPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 24),
      child: SizedBox(
        width: MediaQuery.of(context).size.width * 0.9,
        child: ConstrainedBox(
          constraints: BoxConstraints(maxWidth: 560, maxHeight: dialogHeight),
          child: Column(
            children: <Widget>[
              // 标题栏
              Container(
                padding: const EdgeInsets.all(16),
                decoration: BoxDecoration(
                  color: theme.primaryColor,
                  borderRadius: const BorderRadius.only(
                    topLeft: Radius.circular(4),
                    topRight: Radius.circular(4),
                  ),
                ),
                child: LayoutBuilder(
                  builder: (BuildContext context, BoxConstraints constraints) {
                    final List<Widget> actionButtons = <Widget>[
                      IconButton(
                        icon: const Icon(Icons.settings, color: Colors.white),
                        tooltip: '字体管理',
                        onPressed: () {
                          Navigator.of(context).pop();
                          Navigator.of(context).push<void>(
                            MaterialPageRoute<void>(
                              builder: (BuildContext context) =>
                                  const FontManagerPage(),
                            ),
                          );
                        },
                      ),
                      IconButton(
                        tooltip: '关闭字体选择',
                        icon: const Icon(Icons.close, color: Colors.white),
                        onPressed: () => Navigator.of(context).pop(),
                      ),
                    ];
                    final titleText = const Text(
                      '选择字体',
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 18,
                        fontWeight: FontWeight.bold,
                        color: Colors.white,
                      ),
                    );

                    if (constraints.maxWidth < 360) {
                      return Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: <Widget>[
                          titleText,
                          const SizedBox(height: 12),
                          Align(
                            alignment: Alignment.centerRight,
                            child: Wrap(
                              spacing: 4,
                              runSpacing: 4,
                              children: actionButtons,
                            ),
                          ),
                        ],
                      );
                    }

                    return Row(
                      children: <Widget>[
                        Expanded(child: titleText),
                        ...actionButtons,
                      ],
                    );
                  },
                ),
              ),

              // 搜索框
              Padding(
                padding: const EdgeInsets.all(16),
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
                labelColor: theme.primaryColor,
                unselectedLabelColor: Theme.of(
                  context,
                ).colorScheme.onSurfaceVariant,
                indicatorColor: theme.primaryColor,
                tabs: const <Widget>[
                  Tab(text: '系统'),
                  Tab(text: '内置'),
                  Tab(text: '自定义'),
                ],
              ),

              // 字体列表
              Expanded(
                child: Consumer<FontManagerProvider>(
                  builder:
                      (
                        BuildContext context,
                        FontManagerProvider provider,
                        Widget? child,
                      ) {
                        return TabBarView(
                          controller: _tabController,
                          children: <Widget>[
                            _buildFontList(provider, provider.systemFonts),
                            _buildFontList(provider, provider.builtinFonts),
                            _buildFontList(provider, provider.customFonts),
                          ],
                        );
                      },
                ),
              ),
            ],
          ),
        ),
      ),
    );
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
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 24),
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: <Widget>[
              Icon(
                _searchQuery.isNotEmpty
                    ? Icons.search_off
                    : Icons.font_download_off,
                size: 48,
                color: Theme.of(context).colorScheme.onSurfaceVariant,
              ),
              const SizedBox(height: 16),
              Text(
                _searchQuery.isNotEmpty ? '未找到匹配的字体' : '暂无字体',
                textAlign: TextAlign.center,
                style: TextStyle(
                  fontSize: 14,
                  color: Theme.of(context).colorScheme.onSurfaceVariant,
                ),
              ),
            ],
          ),
        ),
      );
    }

    return ListView.builder(
      padding: const EdgeInsets.only(bottom: 16),
      itemCount: filteredFonts.length,
      itemBuilder: (BuildContext context, int index) {
        final FontInfo font = filteredFonts[index];
        final bool isSelected = font.id == provider.selectedFontId;

        return FontListItem(
          font: font,
          isSelected: isSelected,
          onTap: () => _selectFont(font),
          onPreview: () => _previewFont(font),
        );
      },
    );
  }

  /// 选择字体
  void _selectFont(FontInfo font) {
    Navigator.of(context).pop(font);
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
}
