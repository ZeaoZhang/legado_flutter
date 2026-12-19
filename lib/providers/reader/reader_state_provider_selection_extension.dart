import 'package:legado_ios/utils/logger.dart';
import 'package:flutter/services.dart';
import 'package:legado_ios/providers/reader/reader_state_provider.dart';
import 'package:legado_ios/models/reading/text_selection_info.dart';
import 'package:legado_ios/services/reading/text_selection_service.dart';

/// ReaderStateProvider 的文本选择扩展
///
/// 将文本选择相关的方法提取为扩展，保持代码清晰
extension ReaderStateProviderSelection on ReaderStateProvider {
  /// 文本选择服务（单例）
  static final TextSelectionService _selectionService = TextSelectionService();

  /// 获取当前选择信息
  TextSelectionInfo? get currentSelectionInfo {
    // 这里需要在 ReaderStateProvider 中添加一个 _currentSelectionInfo 字段
    // 临时返回 null，实际实现需要在主类中
    return null;
  }

  /// 开始文本选择（长按触发）
  void startTextSelection(Offset position) {
    if (currentPage == null) return;

    // 使用选择服务转换坐标
    final int? charIndex = _selectionService.getCharIndexAtPosition(
      position,
      currentPage!,
      readConfig,
    );

    if (charIndex == null) return;

    // 创建初始选择（起始和结束位置相同）
    final TextSelectionInfo? selection = _selectionService.getSelection(
      position,
      position,
      currentPage!,
      readConfig,
    );

    if (selection != null) {
      // 需要在主类中实现设置选择的方法
      // _currentSelectionInfo = selection;
      // _isTextSelected = true;
      // notifyListeners();
    }
  }

  /// 更新文本选择范围（拖动时）
  void updateTextSelection(Offset position) {
    if (!isTextSelected || currentPage == null) return;

    // 需要获取起始位置（从主类的状态中）
    // 这里暂时省略实现
  }

  /// 结束文本选择（松手时）
  void endTextSelection() {
    if (!isTextSelected) return;

    // 显示上下文菜单
    // 需要通过回调通知 UI 层
  }

  /// 更新起始光标位置
  void updateStartCursor(Offset newPosition) {
    if (currentPage == null || currentSelectionInfo == null) return;

    final TextSelectionInfo? newSelection = _selectionService.getSelection(
      newPosition,
      currentSelectionInfo!.endCursorPosition,
      currentPage!,
      readConfig,
    );

    if (newSelection != null) {
      // 更新选择
      // _currentSelectionInfo = newSelection;
      // notifyListeners();
    }
  }

  /// 更新结束光标位置
  void updateEndCursor(Offset newPosition) {
    if (currentPage == null || currentSelectionInfo == null) return;

    final TextSelectionInfo? newSelection = _selectionService.getSelection(
      currentSelectionInfo!.startCursorPosition,
      newPosition,
      currentPage!,
      readConfig,
    );

    if (newSelection != null) {
      // 更新选择
      // _currentSelectionInfo = newSelection;
      // notifyListeners();
    }
  }

  /// 复制选中的文本
  Future<void> copySelectedText() async {
    if (currentSelectionInfo == null) return;

    await Clipboard.setData(
      ClipboardData(text: currentSelectionInfo!.selectedText),
    );

    // 显示提示（需要通过回调）
    AppLogger.instance.debug(
      '已复制: ${currentSelectionInfo!.selectedText.length} 字符',
    );

    // 清除选择
    clearTextSelection();
  }

  /// 搜索选中的文本
  void searchSelectedText() {
    if (currentSelectionInfo == null) return;

    final String query = currentSelectionInfo!.selectedText;

    AppLogger.instance.debug('搜索: $query');

    clearTextSelection();
  }

  /// 分享选中的文本
  Future<void> shareSelectedText() async {
    if (currentSelectionInfo == null || currentBook == null) return;

    final String text = currentSelectionInfo!.selectedText;
    final String bookName = currentBook!.name;
    final String chapterName = currentChapter?.title ?? '未知章节';

    final String shareText =
        '''
「$text」

—— 摘自《$bookName》$chapterName
''';

    AppLogger.instance.debug('分享文本: $shareText');

    clearTextSelection();
  }

  /// 朗读选中的文本
  void speakSelectedText() {
    if (currentSelectionInfo == null) return;

    final String text = currentSelectionInfo!.selectedText;

    AppLogger.instance.debug('朗读: $text');

    clearTextSelection();
  }

  /// 添加书签（包含选中文本）
  Future<void> addBookmarkWithSelection() async {
    if (currentSelectionInfo == null || currentBook == null) return;

    AppLogger.instance.debug('添加书签: ${currentSelectionInfo!.selectedText}');

    clearTextSelection();
  }
}
