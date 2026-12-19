import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';
import 'package:legado_ios/providers/browser_provider.dart';

/// HTML源码查看器
class HtmlViewer extends StatefulWidget {
  /// 构造函数
  const HtmlViewer({super.key, required this.scrollController});

  /// 滚动控制器
  final ScrollController scrollController;

  @override
  State<HtmlViewer> createState() => _HtmlViewerState();
}

class _HtmlViewerState extends State<HtmlViewer> {
  String? _htmlSource;
  bool _isLoading = false;
  bool _isFormatted = false;
  final TextEditingController _searchController = TextEditingController();

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
  }

  Future<void> _loadHtmlSource(BrowserProvider provider) async {
    if (_isLoading) return;

    setState(() {
      _isLoading = true;
    });

    try {
      final String? source = await provider.getPageSource();
      if (mounted) {
        setState(() {
          _htmlSource = source;
          _isLoading = false;
        });
      }
    } catch (e) {
      if (mounted) {
        setState(() {
          _isLoading = false;
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    return Consumer<BrowserProvider>(
      builder: (BuildContext context, BrowserProvider provider, Widget? child) {
        if (_htmlSource == null && !_isLoading) {
          _loadHtmlSource(provider);
        }

        return Column(
          children: <Widget>[
            // 工具栏
            _buildToolbar(provider),

            const Divider(height: 1.0),

            // 搜索栏
            if (_searchController.text.isNotEmpty) _buildSearchBar(),

            // HTML内容
            Expanded(child: _buildHtmlContent()),
          ],
        );
      },
    );
  }

  Widget _buildToolbar(BrowserProvider provider) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8.0, vertical: 4.0),
      child: LayoutBuilder(
        builder: (context, constraints) {
          final useCompactLayout =
              constraints.maxWidth < 320 ||
              MediaQuery.textScalerOf(context).scale(14) > 15.5;
          final actions = <Widget>[
            IconButton(
              icon: const Icon(Icons.search),
              iconSize: 20.0,
              onPressed: _showSearchDialog,
              tooltip: '搜索',
            ),
            IconButton(
              icon: Icon(_isFormatted ? Icons.code_off : Icons.code),
              iconSize: 20.0,
              onPressed: () {
                setState(() {
                  _isFormatted = !_isFormatted;
                });
              },
              tooltip: _isFormatted ? '取消格式化' : '格式化',
            ),
            IconButton(
              icon: const Icon(Icons.refresh),
              iconSize: 20.0,
              onPressed: () => _loadHtmlSource(provider),
              tooltip: '刷新',
            ),
            IconButton(
              icon: const Icon(Icons.copy),
              iconSize: 20.0,
              onPressed: _htmlSource != null ? _copyHtmlSource : null,
              tooltip: '复制',
            ),
            IconButton(
              icon: const Icon(Icons.save),
              iconSize: 20.0,
              onPressed: _htmlSource != null
                  ? () => _saveHtmlSource(provider)
                  : null,
              tooltip: '保存',
            ),
          ];

          final sizeLabel = _htmlSource != null
              ? Text(
                  '${(_htmlSource!.length / 1024).toStringAsFixed(2)} KB',
                  style: TextStyle(
                    fontSize: 12.0,
                    color: Theme.of(context).colorScheme.onSurfaceVariant,
                  ),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                )
              : null;

          if (useCompactLayout) {
            return Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                if (sizeLabel != null) ...[
                  sizeLabel,
                  const SizedBox(height: 4),
                ],
                Wrap(
                  alignment: WrapAlignment.end,
                  spacing: 4,
                  runSpacing: 0,
                  children: actions,
                ),
              ],
            );
          }

          return Row(
            children: <Widget>[?sizeLabel, const Spacer(), ...actions],
          );
        },
      ),
    );
  }

  Widget _buildSearchBar() {
    final colorScheme = Theme.of(context).colorScheme;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12.0, vertical: 8.0),
      color: colorScheme.surfaceContainerHighest.withValues(alpha: 0.45),
      child: LayoutBuilder(
        builder: (context, constraints) {
          final useCompactLayout =
              constraints.maxWidth < 280 ||
              MediaQuery.textScalerOf(context).scale(14) > 15.5;
          final field = TextField(
            controller: _searchController,
            decoration: const InputDecoration(
              hintText: '搜索HTML源码...',
              border: InputBorder.none,
              isDense: true,
            ),
            style: const TextStyle(fontSize: 13.0),
            onChanged: (String value) {
              setState(() {});
            },
          );
          final closeButton = IconButton(
            tooltip: '清除搜索',
            icon: const Icon(Icons.close, size: 18.0),
            onPressed: () {
              _searchController.clear();
              setState(() {});
            },
          );

          if (useCompactLayout) {
            return Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                field,
                const SizedBox(height: 4),
                Align(alignment: Alignment.centerRight, child: closeButton),
              ],
            );
          }

          return Row(
            children: <Widget>[
              Expanded(child: field),
              closeButton,
            ],
          );
        },
      ),
    );
  }

  Widget _buildHtmlContent() {
    if (_isLoading) {
      return const Center(child: CircularProgressIndicator());
    }

    if (_htmlSource == null) {
      return const Center(child: Text('无法获取HTML源码'));
    }

    String displayHtml = _htmlSource!;

    // 格式化HTML (简单的缩进处理)
    if (_isFormatted) {
      displayHtml = _formatHtml(displayHtml);
    }

    return Container(
      color: Theme.of(context).colorScheme.surface,
      child: SingleChildScrollView(
        controller: widget.scrollController,
        child: SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          child: Padding(
            padding: const EdgeInsets.all(12.0),
            child: SelectableText(
              displayHtml,
              style: const TextStyle(
                fontSize: 11.0,
                fontFamily: 'monospace',
                height: 1.5,
              ),
            ),
          ),
        ),
      ),
    );
  }

  String _formatHtml(String html) {
    // 简单的HTML格式化
    // 注意：这是一个基础实现，复杂的HTML可能需要更高级的格式化
    String formatted = html;
    int indent = 0;
    final StringBuffer buffer = StringBuffer();
    final List<String> lines = formatted.split(RegExp(r'(<[^>]+>)'));

    for (String line in lines) {
      final String trimmed = line.trim();
      if (trimmed.isEmpty) continue;

      if (trimmed.startsWith('</')) {
        indent = indent > 0 ? indent - 1 : 0;
        buffer.write('  ' * indent);
        buffer.writeln(trimmed);
      } else if (trimmed.startsWith('<') && !trimmed.endsWith('/>')) {
        buffer.write('  ' * indent);
        buffer.writeln(trimmed);
        if (!trimmed.startsWith('<!') && !trimmed.startsWith('<?')) {
          indent++;
        }
      } else {
        buffer.write('  ' * indent);
        buffer.writeln(trimmed);
      }
    }

    return buffer.toString();
  }

  void _showSearchDialog() {
    showDialog<void>(
      context: context,
      builder: (BuildContext context) {
        return AlertDialog(
          scrollable: true,
          title: const Text('搜索HTML', textAlign: TextAlign.center),
          content: TextField(
            controller: _searchController,
            decoration: const InputDecoration(
              hintText: '输入搜索关键字...',
              border: OutlineInputBorder(),
            ),
            autofocus: true,
            onSubmitted: (String value) {
              setState(() {});
              Navigator.of(context).pop();
            },
          ),
          actions: <Widget>[
            TextButton(
              onPressed: () {
                _searchController.clear();
                setState(() {});
                Navigator.of(context).pop();
              },
              child: const Text('清除'),
            ),
            TextButton(
              onPressed: () {
                setState(() {});
                Navigator.of(context).pop();
              },
              child: const Text('搜索'),
            ),
          ],
        );
      },
    );
  }

  void _copyHtmlSource() {
    if (_htmlSource != null) {
      Clipboard.setData(ClipboardData(text: _htmlSource!));
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(const SnackBar(content: Text('HTML源码已复制到剪贴板')));
    }
  }

  Future<void> _saveHtmlSource(BrowserProvider provider) async {
    if (_htmlSource == null) return;

    // 这里可以实现保存到文件的功能
    // 由于需要文件选择器，暂时只显示提示
    showDialog<void>(
      context: context,
      builder: (BuildContext context) {
        return AlertDialog(
          scrollable: true,
          title: const Text('保存HTML', textAlign: TextAlign.center),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              const Text('文件名:'),
              const SizedBox(height: 8.0),
              SingleChildScrollView(
                scrollDirection: Axis.horizontal,
                child: Text(
                  '${_extractFilename(provider.currentUrl)}.html',
                  style: const TextStyle(
                    fontFamily: 'monospace',
                    fontSize: 12.0,
                  ),
                ),
              ),
              const SizedBox(height: 16.0),
              const Text('大小:'),
              const SizedBox(height: 8.0),
              Text(
                '${(_htmlSource!.length / 1024).toStringAsFixed(2)} KB',
                style: const TextStyle(fontSize: 12.0),
              ),
            ],
          ),
          actions: <Widget>[
            TextButton(
              onPressed: () => Navigator.of(context).pop(),
              child: const Text('取消'),
            ),
            TextButton(
              onPressed: () {
                // 实现保存逻辑
                Navigator.of(context).pop();
                ScaffoldMessenger.of(
                  context,
                ).showSnackBar(const SnackBar(content: Text('保存功能即将上线')));
              },
              child: const Text('保存'),
            ),
          ],
        );
      },
    );
  }

  String _extractFilename(String url) {
    try {
      final Uri uri = Uri.parse(url);
      String filename = uri.host.replaceAll('.', '_');
      if (uri.pathSegments.isNotEmpty) {
        filename += '_${uri.pathSegments.last}';
      }
      return filename;
    } catch (e) {
      return 'page';
    }
  }
}
