import 'package:flutter/material.dart';

/// 浏览器AppBar
class BrowserAppBar extends StatelessWidget implements PreferredSizeWidget {
  /// 构造函数
  const BrowserAppBar({
    super.key,
    this.title,
    required this.urlController,
    required this.urlFocusNode,
    required this.onSubmit,
  });

  /// 标题
  final String? title;

  /// URL控制器
  final TextEditingController urlController;

  /// URL焦点节点
  final FocusNode urlFocusNode;

  /// 提交回调
  final void Function(String) onSubmit;

  @override
  Size get preferredSize =>
      Size.fromHeight(title != null ? kToolbarHeight : 64.0);

  @override
  Widget build(BuildContext context) {
    return AppBar(
      toolbarHeight: preferredSize.height,
      title: title != null
          ? Text(title!, maxLines: 1, overflow: TextOverflow.ellipsis)
          : _buildUrlBar(context),
      leading: IconButton(
        tooltip: MaterialLocalizations.of(context).closeButtonTooltip,
        icon: const Icon(Icons.close),
        onPressed: () => Navigator.of(context).maybePop(),
      ),
    );
  }

  Widget _buildUrlBar(BuildContext context) {
    return ConstrainedBox(
      constraints: const BoxConstraints(minHeight: 40.0),
      child: Container(
        decoration: BoxDecoration(
          color: Theme.of(context).colorScheme.surfaceContainerHighest,
          borderRadius: BorderRadius.circular(20.0),
        ),
        child: TextField(
          controller: urlController,
          focusNode: urlFocusNode,
          decoration: InputDecoration(
            filled: false,
            hintText: '输入网址或搜索',
            border: InputBorder.none,
            isDense: true,
            contentPadding: const EdgeInsets.symmetric(
              horizontal: 16.0,
              vertical: 10.0,
            ),
            prefixIconConstraints: const BoxConstraints(
              minWidth: 40.0,
              minHeight: 40.0,
            ),
            prefixIcon: const Icon(Icons.search, size: 20.0),
            suffixIconConstraints: const BoxConstraints(
              minWidth: 40.0,
              minHeight: 40.0,
            ),
            suffixIcon: urlController.text.isNotEmpty
                ? IconButton(
                    tooltip: '清除网址',
                    icon: const Icon(Icons.clear, size: 20.0),
                    onPressed: () {
                      urlController.clear();
                    },
                  )
                : null,
          ),
          textInputAction: TextInputAction.go,
          keyboardType: TextInputType.url,
          autocorrect: false,
          onSubmitted: onSubmit,
          style: const TextStyle(fontSize: 14.0),
        ),
      ),
    );
  }
}
