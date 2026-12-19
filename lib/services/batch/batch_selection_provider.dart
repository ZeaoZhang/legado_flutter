import 'package:flutter/material.dart';

/// Generic batch selection provider that can be used across different screens
class BatchSelectionProvider<T> extends ChangeNotifier {
  final Set<T> _selectedItems = <T>{};
  bool _isSelectionMode = false;

  /// Get selected items as unmodifiable set
  Set<T> get selectedItems => Set.unmodifiable(_selectedItems);

  /// Check if selection mode is active
  bool get isSelectionMode => _isSelectionMode;

  /// Get count of selected items
  int get selectedCount => _selectedItems.length;

  /// Check if item is selected
  bool isSelected(T item) => _selectedItems.contains(item);

  /// Toggle selection mode
  void toggleSelectionMode() {
    _isSelectionMode = !_isSelectionMode;
    if (!_isSelectionMode) {
      _selectedItems.clear();
    }
    notifyListeners();
  }

  /// Enter selection mode
  void enterSelectionMode() {
    if (!_isSelectionMode) {
      _isSelectionMode = true;
      notifyListeners();
    }
  }

  /// Exit selection mode
  void exitSelectionMode() {
    if (_isSelectionMode) {
      _isSelectionMode = false;
      _selectedItems.clear();
      notifyListeners();
    }
  }

  /// Toggle item selection
  void toggleItemSelection(T item) {
    if (_selectedItems.contains(item)) {
      _selectedItems.remove(item);
    } else {
      _selectedItems.add(item);
    }

    // Exit selection mode if no items selected
    if (_selectedItems.isEmpty && _isSelectionMode) {
      _isSelectionMode = false;
    }

    notifyListeners();
  }

  /// Select single item (and enter selection mode if needed)
  void selectItem(T item) {
    if (!_isSelectionMode) {
      _isSelectionMode = true;
    }
    _selectedItems.add(item);
    notifyListeners();
  }

  /// Deselect single item
  void deselectItem(T item) {
    _selectedItems.remove(item);

    // Exit selection mode if no items selected
    if (_selectedItems.isEmpty && _isSelectionMode) {
      _isSelectionMode = false;
    }

    notifyListeners();
  }

  /// Select all items from list
  void selectAll(List<T> items) {
    if (!_isSelectionMode) {
      _isSelectionMode = true;
    }
    _selectedItems.addAll(items);
    notifyListeners();
  }

  /// Deselect all items
  void deselectAll() {
    _selectedItems.clear();
    if (_isSelectionMode) {
      _isSelectionMode = false;
    }
    notifyListeners();
  }

  /// Invert selection
  void invertSelection(List<T> allItems) {
    final newSelection = <T>{};
    for (final item in allItems) {
      if (!_selectedItems.contains(item)) {
        newSelection.add(item);
      }
    }

    _selectedItems.clear();
    _selectedItems.addAll(newSelection);

    if (_selectedItems.isEmpty && _isSelectionMode) {
      _isSelectionMode = false;
    } else if (_selectedItems.isNotEmpty && !_isSelectionMode) {
      _isSelectionMode = true;
    }

    notifyListeners();
  }

  /// Select range between two items
  void selectRange(List<T> allItems, T startItem, T endItem) {
    final startIndex = allItems.indexOf(startItem);
    final endIndex = allItems.indexOf(endItem);

    if (startIndex == -1 || endIndex == -1) return;

    final minIndex = startIndex < endIndex ? startIndex : endIndex;
    final maxIndex = startIndex > endIndex ? startIndex : endIndex;

    for (int i = minIndex; i <= maxIndex; i++) {
      _selectedItems.add(allItems[i]);
    }

    if (!_isSelectionMode) {
      _isSelectionMode = true;
    }

    notifyListeners();
  }

  /// Get selection statistics
  BatchSelectionStats getStats(List<T> allItems) {
    return BatchSelectionStats(
      totalItems: allItems.length,
      selectedItems: _selectedItems.length,
      isAllSelected: _selectedItems.length == allItems.length,
      isNoneSelected: _selectedItems.isEmpty,
    );
  }

  /// Clear all selections and reset state
  void reset() {
    _selectedItems.clear();
    _isSelectionMode = false;
    notifyListeners();
  }
}

/// Statistics about current selection state
class BatchSelectionStats {
  final int totalItems;
  final int selectedItems;
  final bool isAllSelected;
  final bool isNoneSelected;

  const BatchSelectionStats({
    required this.totalItems,
    required this.selectedItems,
    required this.isAllSelected,
    required this.isNoneSelected,
  });

  /// Get selection percentage (0.0 to 1.0)
  double get selectionRatio =>
      totalItems > 0 ? selectedItems / totalItems : 0.0;

  /// Get display text for selection count
  String get displayText => '$selectedItems/$totalItems';
}

/// Batch operation definition
class BatchOperation<T> {
  final String id;
  final String title;
  final IconData icon;
  final Color? color;
  final Future<void> Function(List<T> items) action;
  final bool Function(List<T> items)? isEnabled;

  const BatchOperation({
    required this.id,
    required this.title,
    required this.icon,
    required this.action,
    this.color,
    this.isEnabled,
  });

  bool canExecute(List<T> items) {
    if (items.isEmpty) return false;
    return isEnabled?.call(items) ?? true;
  }
}

/// Mixin for widgets that need batch selection functionality
mixin BatchSelectionMixin<T, W extends StatefulWidget> on State<W> {
  late BatchSelectionProvider<T> batchProvider;

  @override
  void initState() {
    super.initState();
    batchProvider = BatchSelectionProvider<T>();
  }

  @override
  void dispose() {
    batchProvider.dispose();
    super.dispose();
  }

  /// Handle item long press to enter selection mode
  void onItemLongPress(T item) {
    batchProvider.selectItem(item);
  }

  /// Handle item tap in selection mode
  void onItemTap(T item) {
    if (batchProvider.isSelectionMode) {
      batchProvider.toggleItemSelection(item);
    } else {
      onItemNormalTap(item);
    }
  }

  /// Override this method to handle normal item tap
  void onItemNormalTap(T item) {
    // Default implementation - override in subclass
  }

  /// Get list of available batch operations
  List<BatchOperation<T>> getBatchOperations();

  /// Get all items for batch operations
  List<T> getAllItems();
}
