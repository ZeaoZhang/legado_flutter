import 'package:flutter/material.dart';

import 'package:legado_ios/models/font_info.dart';
import 'package:legado_ios/utils/responsive/responsive_utils.dart';
import 'package:legado_ios/pages/font/widgets/font_preview_text.dart';

/// 字体预览对话框
class FontPreviewDialog extends StatefulWidget {
  const FontPreviewDialog({super.key, required this.font});

  /// 要预览的字体
  final FontInfo font;

  @override
  State<FontPreviewDialog> createState() => _FontPreviewDialogState();
}

class _FontPreviewDialogState extends State<FontPreviewDialog>
    with SingleTickerProviderStateMixin {
  late final TabController _tabController;
  double _fontSize = 16.0;
  String _customText = '';
  final TextEditingController _textController = TextEditingController();

  @override
  void initState() {
    super.initState();
    _tabController = TabController(length: 4, vsync: this);
  }

  @override
  void dispose() {
    _tabController.dispose();
    _textController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    final double dialogHeight = ResponsiveUtils.resolvePanelHeight(
      context,
      factor: 0.82,
      minHeight: 400,
      maxHeight: 780,
      verticalMargin: 24,
    );

    return Dialog(
      insetPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 24),
      child: SizedBox(
        width: MediaQuery.of(context).size.width * 0.9,
        child: ConstrainedBox(
          constraints: BoxConstraints(maxWidth: 640, maxHeight: dialogHeight),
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
                  builder: (context, constraints) {
                    final bool useCompactHeader = constraints.maxWidth < 360;
                    final headerInfo = Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: <Widget>[
                        Text(
                          widget.font.name,
                          maxLines: useCompactHeader ? 2 : 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            fontSize: 18,
                            fontWeight: FontWeight.bold,
                            color: Colors.white,
                          ),
                        ),
                        const SizedBox(height: 4),
                        Text(
                          _getFontTypeLabel(),
                          maxLines: useCompactHeader ? 2 : 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            fontSize: 12,
                            color: Colors.white70,
                          ),
                        ),
                      ],
                    );
                    final closeButton = IconButton(
                      tooltip: '关闭字体预览',
                      icon: const Icon(Icons.close, color: Colors.white),
                      onPressed: () => Navigator.of(context).pop(),
                    );

                    if (useCompactHeader) {
                      return Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: <Widget>[
                          headerInfo,
                          const SizedBox(height: 12),
                          Align(
                            alignment: Alignment.centerRight,
                            child: closeButton,
                          ),
                        ],
                      );
                    }

                    return Row(
                      children: <Widget>[
                        Expanded(child: headerInfo),
                        closeButton,
                      ],
                    );
                  },
                ),
              ),

              // 字体大小控制
              _buildFontSizeSection(theme),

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
                  Tab(text: '中文'),
                  Tab(text: 'English'),
                  Tab(text: '混合'),
                  Tab(text: '自定义'),
                ],
              ),

              // 预览内容
              Expanded(
                child: TabBarView(
                  controller: _tabController,
                  children: <Widget>[
                    // 中文预览
                    _buildPreviewTab(
                      FontPreviewText.defaultPreviewTexts['zh']!,
                    ),

                    // 英文预览
                    _buildPreviewTab(
                      FontPreviewText.defaultPreviewTexts['en']!,
                    ),

                    // 混合预览
                    _buildPreviewTab(
                      FontPreviewText.defaultPreviewTexts['mixed']!,
                    ),

                    // 自定义预览
                    _buildCustomPreviewTab(),
                  ],
                ),
              ),

              // 字体信息
              _buildFontInfo(theme),
            ],
          ),
        ),
      ),
    );
  }

  /// 获取字体类型标签
  String _getFontTypeLabel() {
    switch (widget.font.type) {
      case FontType.system:
        return '系统字体';
      case FontType.builtin:
        return '内置字体';
      case FontType.custom:
        return '自定义字体 · ${widget.font.getFormattedFileSize()}';
    }
  }

  /// 构建预览标签页
  Widget _buildPreviewTab(String text) {
    return SingleChildScrollView(
      padding: const EdgeInsets.all(16),
      child: Container(
        width: double.infinity,
        padding: const EdgeInsets.all(16),
        decoration: BoxDecoration(
          color: Theme.of(context).cardColor,
          borderRadius: BorderRadius.circular(8),
          border: Border.all(color: Theme.of(context).dividerColor),
        ),
        child: FontPreviewText(
          fontFamily: widget.font.family,
          previewText: text,
          fontSize: _fontSize,
        ),
      ),
    );
  }

  /// 构建自定义预览标签页
  Widget _buildCustomPreviewTab() {
    return SingleChildScrollView(
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          // 输入框
          TextField(
            controller: _textController,
            maxLines: 3,
            decoration: InputDecoration(
              hintText: '输入要预览的文本...',
              border: OutlineInputBorder(
                borderRadius: BorderRadius.circular(8),
              ),
            ),
            onChanged: (String value) {
              setState(() {
                _customText = value;
              });
            },
          ),
          const SizedBox(height: 16),

          // 预览区域
          if (_customText.isNotEmpty)
            Container(
              width: double.infinity,
              padding: const EdgeInsets.all(16),
              decoration: BoxDecoration(
                color: Theme.of(context).cardColor,
                borderRadius: BorderRadius.circular(8),
                border: Border.all(color: Theme.of(context).dividerColor),
              ),
              child: FontPreviewText(
                fontFamily: widget.font.family,
                previewText: _customText,
                fontSize: _fontSize,
              ),
            )
          else
            Container(
              width: double.infinity,
              padding: const EdgeInsets.all(32),
              decoration: BoxDecoration(
                color: Theme.of(context).cardColor.withValues(alpha: 0.3),
                borderRadius: BorderRadius.circular(8),
                border: Border.all(
                  color: Theme.of(context).dividerColor,
                  style: BorderStyle.solid,
                ),
              ),
              child: Center(
                child: Text(
                  '在上方输入文本后显示预览',
                  style: TextStyle(
                    color: Theme.of(context).colorScheme.onSurfaceVariant,
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }

  /// 构建字体大小控制区
  Widget _buildFontSizeSection(ThemeData theme) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
      color: theme.cardColor,
      child: LayoutBuilder(
        builder: (BuildContext context, BoxConstraints constraints) {
          final Widget slider = Slider(
            value: _fontSize,
            min: 12,
            max: 48,
            divisions: 36,
            label: _fontSize.toInt().toString(),
            onChanged: (double value) {
              setState(() {
                _fontSize = value;
              });
            },
          );

          final Widget valueLabel = SizedBox(
            width: 40,
            child: Text(
              '${_fontSize.toInt()}',
              textAlign: TextAlign.center,
              style: const TextStyle(fontWeight: FontWeight.bold),
            ),
          );

          if (constraints.maxWidth < 360) {
            return Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Row(
                  children: <Widget>[
                    const Icon(Icons.format_size, size: 20),
                    const SizedBox(width: 8),
                    const Expanded(child: Text('字体大小')),
                    valueLabel,
                  ],
                ),
                slider,
              ],
            );
          }

          return Row(
            children: <Widget>[
              const Icon(Icons.format_size, size: 20),
              const SizedBox(width: 8),
              const Text('字体大小:'),
              const SizedBox(width: 8),
              Expanded(child: slider),
              valueLabel,
            ],
          );
        },
      ),
    );
  }

  /// 构建字体信息
  Widget _buildFontInfo(ThemeData theme) {
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: theme.cardColor,
        border: Border(top: BorderSide(color: theme.dividerColor)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          _buildInfoRow('字体名称', widget.font.name),
          const SizedBox(height: 4),
          _buildInfoRow('字体族', widget.font.family),
          if (widget.font.type == FontType.custom) ...<Widget>[
            const SizedBox(height: 4),
            _buildInfoRow('导入时间', widget.font.getFormattedImportTime()),
          ],
        ],
      ),
    );
  }

  /// 构建信息行
  Widget _buildInfoRow(String label, String value) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final labelText = Text(
          '$label: ',
          style: TextStyle(
            fontSize: 12,
            color: Theme.of(context).colorScheme.onSurfaceVariant,
          ),
        );
        final valueText = Text(
          value,
          style: const TextStyle(fontSize: 12, fontWeight: FontWeight.bold),
          overflow: TextOverflow.ellipsis,
        );

        if (constraints.maxWidth < 320) {
          return Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[labelText, const SizedBox(height: 2), valueText],
          );
        }

        return Row(
          children: <Widget>[
            labelText,
            Flexible(child: valueText),
          ],
        );
      },
    );
  }
}
