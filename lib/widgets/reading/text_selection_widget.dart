import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:legado_ios/utils/responsive/responsive_utils.dart';

/// Text selection highlight model
class TextHighlight {
  final String id;
  final String text;
  final int startOffset;
  final int endOffset;
  final Color color;
  final String? note;
  final DateTime createdAt;

  const TextHighlight({
    required this.id,
    required this.text,
    required this.startOffset,
    required this.endOffset,
    required this.color,
    this.note,
    required this.createdAt,
  });

  TextHighlight copyWith({
    String? id,
    String? text,
    int? startOffset,
    int? endOffset,
    Color? color,
    String? note,
    DateTime? createdAt,
  }) {
    return TextHighlight(
      id: id ?? this.id,
      text: text ?? this.text,
      startOffset: startOffset ?? this.startOffset,
      endOffset: endOffset ?? this.endOffset,
      color: color ?? this.color,
      note: note ?? this.note,
      createdAt: createdAt ?? this.createdAt,
    );
  }
}

/// Text selection action
enum TextSelectionAction {
  highlight, // 高亮
  copy, // 复制
  search, // 搜索
  translate, // 翻译
  share, // 分享
  note, // 笔记
  dict, // 词典
}

/// Text selection menu widget
class TextSelectionMenu extends StatelessWidget {
  const TextSelectionMenu({
    super.key,
    required this.selectedText,
    required this.onAction,
    this.position,
    this.availableActions = const [
      TextSelectionAction.highlight,
      TextSelectionAction.copy,
      TextSelectionAction.search,
      TextSelectionAction.translate,
      TextSelectionAction.share,
      TextSelectionAction.note,
      TextSelectionAction.dict,
    ],
  });

  final String selectedText;
  final Function(TextSelectionAction action) onAction;
  final Offset? position;
  final List<TextSelectionAction> availableActions;

  @override
  Widget build(BuildContext context) {
    return Material(
      elevation: 8,
      borderRadius: BorderRadius.circular(12),
      child: Container(
        padding: const EdgeInsets.all(8),
        decoration: BoxDecoration(
          color: Theme.of(context).colorScheme.surface,
          borderRadius: BorderRadius.circular(12),
          border: Border.all(color: Theme.of(context).dividerColor, width: 1),
        ),
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 320),
          child: Wrap(
            spacing: 4,
            runSpacing: 4,
            children: availableActions.map((action) {
              return _buildActionButton(context, action);
            }).toList(),
          ),
        ),
      ),
    );
  }

  Widget _buildActionButton(BuildContext context, TextSelectionAction action) {
    IconData icon;
    String label;
    Color? color;

    switch (action) {
      case TextSelectionAction.highlight:
        icon = Icons.format_color_text;
        label = '高亮';
        color = Colors.yellow.shade700;
        break;
      case TextSelectionAction.copy:
        icon = Icons.copy;
        label = '复制';
        break;
      case TextSelectionAction.search:
        icon = Icons.search;
        label = '搜索';
        break;
      case TextSelectionAction.translate:
        icon = Icons.translate;
        label = '翻译';
        break;
      case TextSelectionAction.share:
        icon = Icons.share;
        label = '分享';
        break;
      case TextSelectionAction.note:
        icon = Icons.note_add;
        label = '笔记';
        break;
      case TextSelectionAction.dict:
        icon = Icons.book;
        label = '词典';
        break;
    }

    return Padding(
      padding: const EdgeInsets.all(2),
      child: Tooltip(
        message: label,
        child: InkWell(
          onTap: () => onAction(action),
          borderRadius: BorderRadius.circular(8),
          child: Padding(
            padding: const EdgeInsets.all(8),
            child: Icon(
              icon,
              size: 20,
              color: color ?? Theme.of(context).colorScheme.onSurface,
              semanticLabel: label,
            ),
          ),
        ),
      ),
    );
  }
}

/// Highlight color picker
class HighlightColorPicker extends StatelessWidget {
  const HighlightColorPicker({
    super.key,
    required this.onColorSelected,
    this.selectedColor,
  });

  final Function(Color color) onColorSelected;
  final Color? selectedColor;

  static const List<Color> highlightColors = [
    Color(0xFFFFEB3B), // 黄色
    Color(0xFFFF9800), // 橙色
    Color(0xFF4CAF50), // 绿色
    Color(0xFF2196F3), // 蓝色
    Color(0xFF9C27B0), // 紫色
    Color(0xFFE91E63), // 粉色
  ];

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: Theme.of(context).colorScheme.surface,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: Theme.of(context).dividerColor),
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            '选择高亮颜色',
            style: Theme.of(
              context,
            ).textTheme.titleSmall?.copyWith(fontWeight: FontWeight.bold),
          ),
          const SizedBox(height: 12),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: highlightColors.map((color) {
              final isSelected = selectedColor == color;
              return GestureDetector(
                onTap: () => onColorSelected(color),
                child: Container(
                  width: 40,
                  height: 40,
                  decoration: BoxDecoration(
                    color: color,
                    shape: BoxShape.circle,
                    border: Border.all(
                      color: isSelected
                          ? Theme.of(context).colorScheme.primary
                          : Colors.grey.shade300,
                      width: isSelected ? 3 : 1,
                    ),
                  ),
                  child: isSelected
                      ? const Icon(
                          Icons.check,
                          color: Colors.white,
                          size: 20,
                          semanticLabel: '已选择',
                        )
                      : null,
                ),
              );
            }).toList(),
          ),
        ],
      ),
    );
  }
}

/// Highlight note dialog
class HighlightNoteDialog extends StatefulWidget {
  const HighlightNoteDialog({
    super.key,
    required this.highlightedText,
    this.initialNote,
    required this.onSave,
  });

  final String highlightedText;
  final String? initialNote;
  final Function(String note) onSave;

  @override
  State<HighlightNoteDialog> createState() => _HighlightNoteDialogState();
}

class _HighlightNoteDialogState extends State<HighlightNoteDialog> {
  late final TextEditingController _noteController;

  @override
  void initState() {
    super.initState();
    _noteController = TextEditingController(text: widget.initialNote);
  }

  @override
  void dispose() {
    _noteController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final dialogHeight = ResponsiveUtils.resolvePanelHeight(
      context,
      factor: 0.55,
      minHeight: 280,
      maxHeight: 420,
    );

    return Dialog(
      child: ConstrainedBox(
        constraints: BoxConstraints(maxWidth: 420, maxHeight: dialogHeight),
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(16),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                '添加笔记',
                style: Theme.of(
                  context,
                ).textTheme.titleLarge?.copyWith(fontWeight: FontWeight.bold),
              ),
              const SizedBox(height: 16),
              Container(
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: Theme.of(context).colorScheme.surfaceContainerHighest,
                  borderRadius: BorderRadius.circular(8),
                ),
                child: Text(
                  widget.highlightedText,
                  style: Theme.of(context).textTheme.bodyMedium,
                  maxLines: 3,
                  overflow: TextOverflow.ellipsis,
                ),
              ),
              const SizedBox(height: 16),
              TextField(
                controller: _noteController,
                decoration: const InputDecoration(
                  labelText: '笔记内容',
                  hintText: '在这里记录你的想法...',
                  border: OutlineInputBorder(),
                ),
                minLines: 4,
                maxLines: 8,
                textInputAction: TextInputAction.done,
                autofocus: true,
              ),
              const SizedBox(height: 16),
              Wrap(
                alignment: WrapAlignment.end,
                spacing: 8,
                runSpacing: 8,
                children: [
                  TextButton(
                    onPressed: () => Navigator.of(context).pop(),
                    child: const Text('取消'),
                  ),
                  ElevatedButton(
                    onPressed: () {
                      widget.onSave(_noteController.text);
                      Navigator.of(context).pop();
                    },
                    child: const Text('保存'),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Text with highlights widget
///
/// 显示带有高亮的文本内容
class TextWithHighlights extends StatelessWidget {
  const TextWithHighlights({
    super.key,
    required this.text,
    required this.highlights,
    required this.textStyle,
    this.onHighlightTap,
  });

  final String text;
  final List<TextHighlight> highlights;
  final TextStyle textStyle;
  final Function(TextHighlight highlight)? onHighlightTap;

  @override
  Widget build(BuildContext context) {
    if (highlights.isEmpty) {
      return Text(text, style: textStyle);
    }

    // 按照位置排序高亮
    final sortedHighlights = List<TextHighlight>.from(highlights)
      ..sort((a, b) => a.startOffset.compareTo(b.startOffset));

    final spans = <InlineSpan>[];
    int currentIndex = 0;

    for (final highlight in sortedHighlights) {
      // 添加高亮之前的普通文本
      if (currentIndex < highlight.startOffset) {
        spans.add(
          TextSpan(
            text: text.substring(currentIndex, highlight.startOffset),
            style: textStyle,
          ),
        );
      }

      // 添加高亮文本
      spans.add(
        WidgetSpan(
          child: GestureDetector(
            onTap: onHighlightTap != null
                ? () => onHighlightTap!(highlight)
                : null,
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 2, vertical: 1),
              decoration: BoxDecoration(
                color: highlight.color.withValues(alpha: 0.3),
                borderRadius: BorderRadius.circular(2),
              ),
              child: Text(
                text.substring(highlight.startOffset, highlight.endOffset),
                style: textStyle.copyWith(backgroundColor: Colors.transparent),
              ),
            ),
          ),
        ),
      );

      currentIndex = highlight.endOffset;
    }

    // 添加剩余的普通文本
    if (currentIndex < text.length) {
      spans.add(TextSpan(text: text.substring(currentIndex), style: textStyle));
    }

    return RichText(text: TextSpan(children: spans));
  }
}

/// Selectable text with custom actions
class SelectableTextWithActions extends StatefulWidget {
  const SelectableTextWithActions({
    super.key,
    required this.text,
    required this.textStyle,
    required this.onTextSelected,
    this.highlights = const [],
    this.onHighlightTap,
  });

  final String text;
  final TextStyle textStyle;
  final Function(String selectedText, int start, int end) onTextSelected;
  final List<TextHighlight> highlights;
  final Function(TextHighlight highlight)? onHighlightTap;

  @override
  State<SelectableTextWithActions> createState() =>
      _SelectableTextWithActionsState();
}

class _SelectableTextWithActionsState extends State<SelectableTextWithActions> {
  @override
  Widget build(BuildContext context) {
    return SelectableText.rich(
      TextSpan(text: widget.text, style: widget.textStyle),
      onSelectionChanged: (selection, cause) {
        if (selection.isCollapsed) return;

        final selectedText = widget.text.substring(
          selection.start,
          selection.end,
        );

        if (selectedText.trim().isNotEmpty) {
          widget.onTextSelected(selectedText, selection.start, selection.end);
        }
      },
      contextMenuBuilder: (context, editableTextState) {
        final selectedText = editableTextState.textEditingValue.selection
            .textInside(editableTextState.textEditingValue.text);

        return AdaptiveTextSelectionToolbar.buttonItems(
          anchors: editableTextState.contextMenuAnchors,
          buttonItems: <ContextMenuButtonItem>[
            ContextMenuButtonItem(
              onPressed: () {
                Clipboard.setData(ClipboardData(text: selectedText));
                editableTextState.hideToolbar();
              },
              type: ContextMenuButtonType.copy,
            ),
            ContextMenuButtonItem(
              label: '高亮',
              onPressed: () {
                // 触发高亮操作
                editableTextState.hideToolbar();
              },
            ),
            ContextMenuButtonItem(
              label: '搜索',
              onPressed: () {
                // 触发搜索操作
                editableTextState.hideToolbar();
              },
            ),
          ],
        );
      },
    );
  }
}
