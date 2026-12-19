import 'package:flutter/material.dart';

/// A selection action bar for batch operations
/// Ported from Android's SelectActionBar component
///
/// Usage:
/// ```dart
/// SelectionBar(
///   selectedCount: 5,
///   totalCount: 20,
///   onSelectAll: () => selectAll(),
///   onClearSelection: () => clearSelection(),
///   mainAction: MainAction(
///     label: 'Delete',
///     icon: Icons.delete,
///     onPressed: () => deleteSelected(),
///   ),
///   actions: [
///     SelectionAction(icon: Icons.share, onPressed: shareSelected),
///     SelectionAction(icon: Icons.export, onPressed: exportSelected),
///   ],
/// )
/// ```
class SelectionBar extends StatelessWidget {
  /// Number of currently selected items
  final int selectedCount;

  /// Total number of items
  final int totalCount;

  /// Callback when select all button is pressed
  final VoidCallback? onSelectAll;

  /// Callback when clear selection button is pressed
  final VoidCallback? onClearSelection;

  /// Callback when reverse selection button is pressed
  final VoidCallback? onReverseSelection;

  /// The main action (typically delete or primary batch operation)
  final MainAction? mainAction;

  /// Additional action buttons
  final List<SelectionAction> actions;

  /// Background color of the selection bar
  final Color? backgroundColor;

  /// 选择栏的最小高度
  final double height;

  const SelectionBar({
    super.key,
    required this.selectedCount,
    required this.totalCount,
    this.onSelectAll,
    this.onClearSelection,
    this.onReverseSelection,
    this.mainAction,
    this.actions = const [],
    this.backgroundColor,
    this.height = 56,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;
    final double textScale = MediaQuery.textScalerOf(context).scale(1.0);

    return Material(
      color: backgroundColor ?? colorScheme.surfaceContainerHighest,
      elevation: 4,
      child: SafeArea(
        child: LayoutBuilder(
          builder: (BuildContext context, BoxConstraints constraints) {
            final bool useCompactLayout =
                constraints.maxWidth < 560 || textScale > 1.1;

            final List<Widget> actionButtons = <Widget>[
              if (onSelectAll != null)
                _buildActionButton(
                  icon: Icons.select_all,
                  tooltip: '全选',
                  onPressed: onSelectAll,
                ),
              if (onReverseSelection != null)
                _buildActionButton(
                  icon: Icons.swap_horiz,
                  tooltip: '反选',
                  onPressed: onReverseSelection,
                ),
              ...actions.map(
                (SelectionAction action) => _buildActionButton(
                  icon: action.icon,
                  tooltip: action.tooltip,
                  onPressed: action.onPressed,
                ),
              ),
            ];

            if (useCompactLayout) {
              return ConstrainedBox(
                constraints: BoxConstraints(minHeight: height),
                child: Padding(
                  padding: const EdgeInsets.symmetric(vertical: 4),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: <Widget>[
                      Row(
                        children: <Widget>[
                          _buildActionButton(
                            icon: Icons.close,
                            tooltip: '取消选择',
                            onPressed: onClearSelection,
                          ),
                          Expanded(
                            child: Text(
                              '已选择 $selectedCount / $totalCount',
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: theme.textTheme.titleMedium?.copyWith(
                                fontWeight: FontWeight.w500,
                              ),
                            ),
                          ),
                        ],
                      ),
                      if (actionButtons.isNotEmpty || mainAction != null)
                        Padding(
                          padding: const EdgeInsets.fromLTRB(12, 0, 12, 4),
                          child: Align(
                            alignment: Alignment.centerRight,
                            child: Wrap(
                              spacing: 4,
                              runSpacing: 4,
                              crossAxisAlignment: WrapCrossAlignment.center,
                              alignment: WrapAlignment.end,
                              children: <Widget>[
                                ...actionButtons,
                                if (mainAction != null)
                                  _buildMainActionButton(colorScheme),
                              ],
                            ),
                          ),
                        ),
                    ],
                  ),
                ),
              );
            }

            return SizedBox(
              height: height,
              child: Row(
                children: <Widget>[
                  _buildActionButton(
                    icon: Icons.close,
                    tooltip: '取消选择',
                    onPressed: onClearSelection,
                  ),
                  Expanded(
                    child: Text(
                      '已选择 $selectedCount / $totalCount',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: theme.textTheme.titleMedium?.copyWith(
                        fontWeight: FontWeight.w500,
                      ),
                    ),
                  ),
                  ...actionButtons,
                  if (mainAction != null) ...<Widget>[
                    const SizedBox(width: 8),
                    Padding(
                      padding: const EdgeInsets.only(right: 16),
                      child: _buildMainActionButton(colorScheme),
                    ),
                  ],
                ],
              ),
            );
          },
        ),
      ),
    );
  }

  /// 构建统一尺寸的操作按钮，减少窄屏下的挤压
  Widget _buildActionButton({
    required IconData icon,
    required VoidCallback? onPressed,
    String? tooltip,
  }) {
    return IconButton(
      icon: Icon(icon),
      tooltip: tooltip,
      visualDensity: VisualDensity.compact,
      constraints: const BoxConstraints.tightFor(width: 40, height: 40),
      splashRadius: 20,
      onPressed: onPressed,
    );
  }

  /// 构建主操作按钮
  Widget _buildMainActionButton(ColorScheme colorScheme) {
    return ElevatedButton.icon(
      icon: Icon(mainAction!.icon),
      label: Text(
        mainAction!.label,
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
      ),
      onPressed: selectedCount > 0 ? mainAction!.onPressed : null,
      style: ElevatedButton.styleFrom(
        backgroundColor:
            mainAction!.backgroundColor ?? colorScheme.primaryContainer,
        foregroundColor:
            mainAction!.foregroundColor ?? colorScheme.onPrimaryContainer,
      ),
    );
  }
}

/// Configuration for the main action button in SelectionBar
class MainAction {
  final String label;
  final IconData icon;
  final VoidCallback onPressed;
  final Color? backgroundColor;
  final Color? foregroundColor;

  const MainAction({
    required this.label,
    required this.icon,
    required this.onPressed,
    this.backgroundColor,
    this.foregroundColor,
  });
}

/// Configuration for additional action buttons in SelectionBar
class SelectionAction {
  final IconData icon;
  final String? tooltip;
  final VoidCallback onPressed;

  const SelectionAction({
    required this.icon,
    required this.onPressed,
    this.tooltip,
  });
}

/// A mixin to add selection functionality to list screens
mixin SelectionMixin<T extends StatefulWidget> on State<T> {
  /// Set of selected item IDs
  final Set<String> selectedIds = {};

  /// Whether selection mode is active
  bool get isSelectionMode => selectedIds.isNotEmpty;

  /// Number of selected items
  int get selectedCount => selectedIds.length;

  /// Toggle selection for an item
  void toggleSelection(String id) {
    setState(() {
      if (selectedIds.contains(id)) {
        selectedIds.remove(id);
      } else {
        selectedIds.add(id);
      }
    });
  }

  /// Select all items
  void selectAll(List<String> allIds) {
    setState(() {
      selectedIds.addAll(allIds);
    });
  }

  /// Clear all selections
  void clearSelection() {
    setState(() {
      selectedIds.clear();
    });
  }

  /// Reverse current selection
  void reverseSelection(List<String> allIds) {
    setState(() {
      final newSelection = Set<String>.from(allIds);
      newSelection.removeAll(selectedIds);
      selectedIds.clear();
      selectedIds.addAll(newSelection);
    });
  }

  /// Check if an item is selected
  bool isSelected(String id) {
    return selectedIds.contains(id);
  }
}

/// A list item that supports selection mode
class SelectableListItem extends StatelessWidget {
  /// The item ID
  final String id;

  /// Whether the item is selected
  final bool isSelected;

  /// Whether selection mode is active
  final bool isSelectionMode;

  /// Callback when the item is tapped
  final VoidCallback onTap;

  /// Callback when the item is long-pressed (enters selection mode)
  final VoidCallback? onLongPress;

  /// Callback when the item is selected/deselected
  final ValueChanged<bool>? onSelectionChanged;

  /// The main content of the list item
  final Widget child;

  /// Leading widget (before checkbox in selection mode)
  final Widget? leading;

  /// Whether to show checkbox on the left side
  final bool checkboxOnLeft;

  const SelectableListItem({
    super.key,
    required this.id,
    required this.isSelected,
    required this.isSelectionMode,
    required this.onTap,
    required this.child,
    this.onLongPress,
    this.onSelectionChanged,
    this.leading,
    this.checkboxOnLeft = true,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;

    return InkWell(
      onTap: isSelectionMode
          ? () => onSelectionChanged?.call(!isSelected)
          : onTap,
      onLongPress: onLongPress,
      child: Container(
        color: isSelected
            ? colorScheme.primaryContainer.withValues(alpha: 0.3)
            : Colors.transparent,
        child: Row(
          children: [
            // Checkbox in selection mode
            if (isSelectionMode && checkboxOnLeft)
              Checkbox(
                value: isSelected,
                onChanged: (value) => onSelectionChanged?.call(value ?? false),
              ),

            // Leading widget
            ?leading,

            // Main content
            Expanded(child: child),

            // Checkbox on right if not on left
            if (isSelectionMode && !checkboxOnLeft)
              Checkbox(
                value: isSelected,
                onChanged: (value) => onSelectionChanged?.call(value ?? false),
              ),
          ],
        ),
      ),
    );
  }
}

/// A floating selection bar that appears at the bottom of the screen
class FloatingSelectionBar extends StatelessWidget {
  /// Number of currently selected items
  final int selectedCount;

  /// Total number of items
  final int totalCount;

  /// Callback when select all button is pressed
  final VoidCallback? onSelectAll;

  /// Callback when clear selection button is pressed
  final VoidCallback? onClearSelection;

  /// Callback when reverse selection button is pressed
  final VoidCallback? onReverseSelection;

  /// The main action (typically delete or primary batch operation)
  final MainAction? mainAction;

  /// Additional action buttons
  final List<SelectionAction> actions;

  /// Whether the selection bar is visible
  final bool visible;

  const FloatingSelectionBar({
    super.key,
    required this.selectedCount,
    required this.totalCount,
    this.onSelectAll,
    this.onClearSelection,
    this.onReverseSelection,
    this.mainAction,
    this.actions = const [],
    this.visible = true,
  });

  @override
  Widget build(BuildContext context) {
    if (!visible) {
      return const SizedBox.shrink();
    }

    return Positioned(
      left: 0,
      right: 0,
      bottom: 0,
      child: SelectionBar(
        selectedCount: selectedCount,
        totalCount: totalCount,
        onSelectAll: onSelectAll,
        onClearSelection: onClearSelection,
        onReverseSelection: onReverseSelection,
        mainAction: mainAction,
        actions: actions,
      ),
    );
  }
}
