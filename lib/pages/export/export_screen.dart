import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'package:file_picker/file_picker.dart';
import 'package:legado_ios/models/book.dart';
import 'package:legado_ios/repositories/book_repository.dart';
import 'package:legado_ios/services/export/book_export_service.dart';
import 'package:legado_ios/services/export/config_export_service.dart';
import 'package:legado_ios/utils/export_utils.dart';
import 'package:legado_ios/widgets/common/app_color_tokens.dart';

class ExportScreen extends StatefulWidget {
  final String? bookId;
  final String? bookTitle;
  final List<Map<String, dynamic>>? chapters;

  const ExportScreen({super.key, this.bookId, this.bookTitle, this.chapters});

  @override
  State<ExportScreen> createState() => _ExportScreenState();
}

class _ExportScreenState extends State<ExportScreen>
    with TickerProviderStateMixin {
  late TabController _tabController;
  final _bookExportService = BookExportService();
  final _configExportService = ConfigExportService.instance;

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
    return MultiProvider(
      providers: [
        ChangeNotifierProvider.value(value: _bookExportService),
        ChangeNotifierProvider.value(value: _configExportService),
      ],
      child: Scaffold(
        appBar: AppBar(
          title: const Text('导入导出'),
          bottom: TabBar(
            controller: _tabController,
            isScrollable: true,
            tabs: const [
              Tab(text: '书籍导出', icon: Icon(Icons.book)),
              Tab(text: '配置导出', icon: Icon(Icons.settings)),
            ],
          ),
        ),
        body: TabBarView(
          controller: _tabController,
          children: [
            BookExportTab(
              bookId: widget.bookId,
              bookTitle: widget.bookTitle,
              chapters: widget.chapters,
            ),
            const ConfigExportTab(),
          ],
        ),
      ),
    );
  }
}

class BookExportTab extends StatefulWidget {
  final String? bookId;
  final String? bookTitle;
  final List<Map<String, dynamic>>? chapters;

  const BookExportTab({super.key, this.bookId, this.bookTitle, this.chapters});

  @override
  State<BookExportTab> createState() => _BookExportTabState();
}

class _BookExportTabState extends State<BookExportTab> {
  ExportType _selectedFormat = ExportType.epub;
  String _outputPath = '';
  String? _selectedBookTitle;
  String _scopeText = '';
  int _epubSize = 50;
  bool _includeImages = true;
  bool _useReplace = true;
  bool _includeChapterName = true;
  bool _enableCustomScope = false;
  bool _enableSplitEpub = false;

  @override
  void initState() {
    super.initState();
    _initializeOutputPath();
  }

  Future<void> _initializeOutputPath() async {
    final defaultPath = await ExportValidationUtils.getDefaultExportDirectory();
    setState(() {
      _outputPath = defaultPath;
    });
  }

  @override
  Widget build(BuildContext context) {
    return Consumer<BookExportService>(
      builder: (context, exportService, child) {
        return SingleChildScrollView(
          padding: const EdgeInsets.all(16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              // Book selection section
              _buildBookSelectionSection(),
              const SizedBox(height: 24),

              // Export format section
              _buildFormatSelectionSection(),
              const SizedBox(height: 24),

              // Export options section
              _buildExportOptionsSection(),
              const SizedBox(height: 24),

              // Advanced options
              _buildAdvancedOptionsSection(),
              const SizedBox(height: 24),

              // Export info and progress
              _buildExportInfoSection(exportService),
              const SizedBox(height: 24),

              // Export button
              _buildExportButton(exportService),
            ],
          ),
        );
      },
    );
  }

  Widget _buildBookSelectionSection() {
    final displayTitle = widget.bookTitle ?? _selectedBookTitle;

    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('书籍信息', style: Theme.of(context).textTheme.titleMedium),
            const SizedBox(height: 12),
            if (displayTitle != null) ...[
              Row(
                children: [
                  Icon(
                    Icons.book,
                    color: Theme.of(context).colorScheme.primary,
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      displayTitle,
                      style: Theme.of(context).textTheme.bodyMedium,
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 8),
              if (widget.chapters != null)
                Builder(
                  builder: (context) => Row(
                    children: [
                      Icon(
                        Icons.list,
                        color: AppColorTokens.of(context).success,
                      ),
                      const SizedBox(width: 8),
                      Text('共 ${widget.chapters!.length} 章节'),
                    ],
                  ),
                ),
              if (widget.bookTitle == null)
                Align(
                  alignment: Alignment.centerRight,
                  child: TextButton.icon(
                    onPressed: _selectBook,
                    icon: const Icon(Icons.folder_open),
                    label: const Text('重新选择'),
                  ),
                ),
            ] else
              LayoutBuilder(
                builder: (context, constraints) {
                  final actionButton = ElevatedButton.icon(
                    onPressed: _selectBook,
                    icon: const Icon(Icons.folder_open),
                    label: const Text('选择书籍'),
                  );

                  final infoRow = Row(
                    children: [
                      Icon(
                        Icons.info,
                        color: AppColorTokens.of(context).warning,
                      ),
                      const SizedBox(width: 8),
                      const Expanded(child: Text('请先选择要导出的书籍')),
                    ],
                  );

                  if (constraints.maxWidth < 380) {
                    return Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        infoRow,
                        const SizedBox(height: 12),
                        Align(
                          alignment: Alignment.centerRight,
                          child: actionButton,
                        ),
                      ],
                    );
                  }

                  return Row(
                    children: [
                      Icon(
                        Icons.info,
                        color: AppColorTokens.of(context).warning,
                      ),
                      const SizedBox(width: 8),
                      const Expanded(child: Text('请先选择要导出的书籍')),
                      const SizedBox(width: 12),
                      actionButton,
                    ],
                  );
                },
              ),
          ],
        ),
      ),
    );
  }

  Widget _buildFormatSelectionSection() {
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('导出格式', style: Theme.of(context).textTheme.titleMedium),
            const SizedBox(height: 12),
            Wrap(
              spacing: 12,
              runSpacing: 8,
              children: ExportType.values.map((type) {
                return ChoiceChip(
                  label: Text(_getFormatDisplayName(type)),
                  selected: _selectedFormat == type,
                  onSelected: (selected) {
                    if (selected) {
                      setState(() {
                        _selectedFormat = type;
                      });
                    }
                  },
                );
              }).toList(),
            ),
            const SizedBox(height: 12),
            Text(
              _getFormatDescription(_selectedFormat),
              style: Theme.of(context).textTheme.bodySmall,
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildExportOptionsSection() {
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('导出选项', style: Theme.of(context).textTheme.titleMedium),
            const SizedBox(height: 12),

            // Output path
            LayoutBuilder(
              builder: (context, constraints) {
                final pathField = TextField(
                  decoration: const InputDecoration(
                    labelText: '输出路径',
                    border: OutlineInputBorder(),
                    prefixIcon: Icon(Icons.folder),
                  ),
                  controller: TextEditingController(text: _outputPath),
                  readOnly: true,
                );
                final pickerButton = IconButton(
                  tooltip: '选择导出目录',
                  onPressed: _selectOutputPath,
                  icon: const Icon(Icons.folder_open),
                );

                if (constraints.maxWidth < 360) {
                  return Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      pathField,
                      const SizedBox(height: 8),
                      Align(
                        alignment: Alignment.centerRight,
                        child: pickerButton,
                      ),
                    ],
                  );
                }

                return Row(
                  children: [
                    Expanded(child: pathField),
                    const SizedBox(width: 8),
                    pickerButton,
                  ],
                );
              },
            ),
            const SizedBox(height: 16),

            // Basic options
            SwitchListTile(
              title: const Text('包含图片'),
              subtitle: const Text('导出时包含章节中的图片'),
              value: _includeImages,
              onChanged: (value) {
                setState(() {
                  _includeImages = value;
                });
              },
            ),
            SwitchListTile(
              title: const Text('使用替换规则'),
              subtitle: const Text('应用文本替换规则进行内容优化'),
              value: _useReplace,
              onChanged: (value) {
                setState(() {
                  _useReplace = value;
                });
              },
            ),
            SwitchListTile(
              title: const Text('包含章节标题'),
              subtitle: const Text('在导出内容中包含章节标题'),
              value: _includeChapterName,
              onChanged: (value) {
                setState(() {
                  _includeChapterName = value;
                });
              },
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildAdvancedOptionsSection() {
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('高级选项', style: Theme.of(context).textTheme.titleMedium),
            const SizedBox(height: 12),

            // Custom scope
            SwitchListTile(
              title: const Text('自定义章节范围'),
              subtitle: const Text('指定要导出的章节范围'),
              value: _enableCustomScope,
              onChanged: (value) {
                setState(() {
                  _enableCustomScope = value;
                });
              },
            ),
            if (_enableCustomScope) ...[
              const SizedBox(height: 8),
              TextField(
                decoration: const InputDecoration(
                  labelText: '章节范围',
                  hintText: '例如: 1-10,15,20-25',
                  border: OutlineInputBorder(),
                  helperText: '格式: 单章节(1) 或 范围(1-10) 或 组合(1-5,8,10-15)',
                ),
                onChanged: (value) {
                  setState(() {
                    _scopeText = value;
                  });
                },
              ),
            ],

            const SizedBox(height: 16),

            // EPUB specific options
            if (_selectedFormat == ExportType.epub) ...[
              SwitchListTile(
                title: const Text('启用分卷导出'),
                subtitle: const Text('将大型书籍分割为多个EPUB文件'),
                value: _enableSplitEpub,
                onChanged: (value) {
                  setState(() {
                    _enableSplitEpub = value;
                  });
                },
              ),
              if (_enableSplitEpub) ...[
                const SizedBox(height: 8),
                LayoutBuilder(
                  builder: (context, constraints) {
                    final slider = Slider(
                      value: _epubSize.toDouble(),
                      min: 10,
                      max: 200,
                      divisions: 19,
                      label: '$_epubSize 章',
                      onChanged: (value) {
                        setState(() {
                          _epubSize = value.round();
                        });
                      },
                    );
                    final valueText = Text('$_epubSize');

                    if (constraints.maxWidth < 360) {
                      return Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [Text('每卷章节数: $_epubSize'), slider],
                      );
                    }

                    return Row(
                      children: [
                        const Text('每卷章节数: '),
                        Expanded(child: slider),
                        valueText,
                      ],
                    );
                  },
                ),
              ],
            ],
          ],
        ),
      ),
    );
  }

  Widget _buildExportInfoSection(BookExportService exportService) {
    if (widget.chapters == null) return const SizedBox.shrink();

    final chapters = _getChaptersToExport();
    final estimatedSize = ExportValidationUtils.estimateExportSize(
      chapters: chapters,
      format: _selectedFormat.name,
      includeImages: _includeImages,
    );

    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('导出信息', style: Theme.of(context).textTheme.titleMedium),
            const SizedBox(height: 12),
            Wrap(
              spacing: 16,
              runSpacing: 8,
              children: [
                Text('导出章节数: ${chapters.length}'),
                Text(
                  '预计大小: ${ExportValidationUtils.formatFileSize(estimatedSize)}',
                ),
              ],
            ),
            if (_enableSplitEpub && _selectedFormat == ExportType.epub) ...[
              const SizedBox(height: 8),
              Text('分卷数量: ${(chapters.length / _epubSize).ceil()}'),
            ],

            // Show current export progress
            if (exportService.exportProgress.isNotEmpty) ...[
              const SizedBox(height: 16),
              const Divider(),
              const Text('导出进度:'),
              const SizedBox(height: 8),
              ...exportService.exportProgress.entries.map(
                (entry) => _buildProgressItem(entry.key, entry.value),
              ),
            ],
          ],
        ),
      ),
    );
  }

  Widget _buildProgressItem(String bookId, ExportProgress progress) {
    return Card(
      margin: const EdgeInsets.symmetric(vertical: 4),
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            LayoutBuilder(
              builder: (context, constraints) {
                final title = Text(
                  progress.bookTitle,
                  style: const TextStyle(fontWeight: FontWeight.bold),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                );
                final percentage = Text('${progress.percentage}%');

                if (constraints.maxWidth < 260) {
                  return Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [title, const SizedBox(height: 4), percentage],
                  );
                }

                return Row(
                  children: [
                    Expanded(child: title),
                    const SizedBox(width: 8),
                    percentage,
                  ],
                );
              },
            ),
            const SizedBox(height: 8),
            Builder(
              builder: (context) {
                final primaryColor = Theme.of(context).colorScheme.primary;
                final colorTokens = AppColorTokens.of(context);
                return LinearProgressIndicator(
                  value: progress.percentage / 100,
                  backgroundColor: Theme.of(
                    context,
                  ).colorScheme.surfaceContainerHighest,
                  valueColor: AlwaysStoppedAnimation<Color>(
                    progress.status == 'completed'
                        ? colorTokens.success
                        : progress.status == 'failed'
                        ? colorTokens.error
                        : primaryColor,
                  ),
                );
              },
            ),
            const SizedBox(height: 4),
            Text(
              '${progress.currentChapter}/${progress.totalChapters} 章节 - ${progress.status}',
              style: Theme.of(context).textTheme.bodySmall,
            ),
            if (progress.error != null) ...[
              const SizedBox(height: 4),
              Text(
                '错误: ${progress.error}',
                style: TextStyle(
                  color: AppColorTokens.of(context).error,
                  fontSize: 12,
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }

  Widget _buildExportButton(BookExportService exportService) {
    final canExport =
        widget.chapters != null &&
        _outputPath.isNotEmpty &&
        !exportService.isExporting(widget.bookId ?? '');

    return SizedBox(
      width: double.infinity,
      child: ElevatedButton.icon(
        onPressed: canExport ? _startExport : null,
        icon: exportService.isExporting(widget.bookId ?? '')
            ? const SizedBox(
                width: 16,
                height: 16,
                child: CircularProgressIndicator(strokeWidth: 2),
              )
            : const Icon(Icons.file_download),
        label: Text(
          exportService.isExporting(widget.bookId ?? '') ? '导出中...' : '开始导出',
        ),
        style: ElevatedButton.styleFrom(
          padding: const EdgeInsets.all(16),
          textStyle: const TextStyle(fontSize: 16),
        ),
      ),
    );
  }

  List<Map<String, dynamic>> _getChaptersToExport() {
    if (widget.chapters == null) return [];

    if (!_enableCustomScope || _scopeText.isEmpty) {
      return widget.chapters!;
    }

    try {
      final indices = ExportValidationUtils.parseScope(
        _scopeText,
        widget.chapters!.length,
      );
      return indices.map((index) => widget.chapters![index]).toList();
    } catch (e) {
      // If scope is invalid, return all chapters
      return widget.chapters!;
    }
  }

  Future<void> _selectBook() async {
    try {
      final bookRepo = BookRepository();
      final books = await bookRepo.getAllBooks();

      if (books.isEmpty) {
        if (mounted) {
          ScaffoldMessenger.of(
            context,
          ).showSnackBar(const SnackBar(content: Text('书架中没有书籍')));
        }
        return;
      }

      if (!mounted) return;
      final selectedBook = await showDialog<Book>(
        context: context,
        builder: (context) {
          final mediaQuery = MediaQuery.of(context);
          final availableHeight =
              mediaQuery.size.height - mediaQuery.padding.vertical - 120;
          final listHeight = availableHeight > 520
              ? 520.0
              : (availableHeight < 280 ? availableHeight : availableHeight);

          return AlertDialog(
            title: const Text('选择书籍'),
            content: ConstrainedBox(
              constraints: BoxConstraints(maxWidth: 560, maxHeight: listHeight),
              child: SizedBox(
                width: double.maxFinite,
                child: ListView.builder(
                  shrinkWrap: true,
                  itemCount: books.length,
                  itemBuilder: (context, index) {
                    final book = books[index];
                    return ListTile(
                      leading:
                          book.coverUrl != null && book.coverUrl!.isNotEmpty
                          ? ClipRRect(
                              borderRadius: BorderRadius.circular(4),
                              child: Image.network(
                                book.coverUrl!,
                                width: 40,
                                height: 56,
                                fit: BoxFit.cover,
                                errorBuilder: (_, _, _) => Container(
                                  width: 40,
                                  height: 56,
                                  color: Theme.of(
                                    context,
                                  ).colorScheme.surfaceContainer,
                                  child: const Icon(Icons.book, size: 24),
                                ),
                              ),
                            )
                          : Container(
                              width: 40,
                              height: 56,
                              color: Theme.of(
                                context,
                              ).colorScheme.surfaceContainer,
                              child: const Icon(Icons.book, size: 24),
                            ),
                      title: Text(
                        book.name,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                      subtitle: Text(
                        book.author.isNotEmpty ? book.author : '未知作者',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                      onTap: () => Navigator.of(context).pop(book),
                    );
                  },
                ),
              ),
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.of(context).pop(),
                child: const Text('取消'),
              ),
            ],
          );
        },
      );

      if (selectedBook != null && mounted) {
        setState(() {
          _selectedBookTitle = selectedBook.name;
        });
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text('已选择: ${selectedBook.name}')));
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text('获取书籍列表失败: $e')));
      }
    }
  }

  Future<void> _selectOutputPath() async {
    final path = await FilePicker.platform.getDirectoryPath();
    if (path != null) {
      setState(() {
        _outputPath = path;
      });
    }
  }

  Future<void> _startExport() async {
    if (widget.bookId == null || widget.chapters == null) return;

    try {
      // Validate configuration
      final errors = ExportValidationUtils.validateExportConfig(
        outputPath: _outputPath,
        format: _selectedFormat.name,
        chapters: widget.chapters!,
        scope: _enableCustomScope ? _scopeText : null,
        epubSize: _enableSplitEpub ? _epubSize : null,
      );

      if (errors.isNotEmpty) {
        _showErrorDialog('配置验证失败', errors.join('\n'));
        return;
      }

      // Check export feasibility
      final feasibility = await ExportValidationUtils.checkExportFeasibility(
        outputPath: _outputPath,
        chapters: _getChaptersToExport(),
        format: _selectedFormat.name,
        includeImages: _includeImages,
      );
      if (!mounted) return;

      if (!feasibility['feasible']) {
        _showErrorDialog('导出条件检查失败', feasibility['errors'].join('\n'));
        return;
      }

      if (feasibility['warnings'].isNotEmpty) {
        final proceed = await _showWarningDialog(
          '导出警告',
          feasibility['warnings'].join('\n'),
        );
        if (!mounted) return;
        if (!proceed) return;
      }

      if (!mounted) return;
      final exportService = context.read<BookExportService>();
      final config = ExportConfig(
        outputPath: _outputPath,
        type: _selectedFormat,
        epubSize: _epubSize,
        epubScope: _enableCustomScope ? _scopeText : null,
        includeImages: _includeImages,
        useReplace: _useReplace,
        includeChapterName: _includeChapterName,
      );

      final chapters = _getChaptersToExport();

      if (_enableSplitEpub &&
          _selectedFormat == ExportType.epub &&
          _scopeText.isNotEmpty) {
        // Use custom exporter for split EPUB
        final customExporter = CustomBookExporter(
          scope: _scopeText,
          size: _epubSize,
        );

        final outputPaths = await customExporter.export(
          bookId: widget.bookId!,
          bookTitle: widget.bookTitle ?? '未知书籍',
          chapters: chapters,
          config: config,
          onProgress: (progress) {
            // Progress updates handled by service
          },
        );

        _showSuccessDialog('导出完成', '成功导出 ${outputPaths.length} 个文件');
      } else {
        // Use standard export
        final outputPath = await exportService.exportBook(
          bookId: widget.bookId!,
          bookTitle: widget.bookTitle ?? '未知书籍',
          chapters: chapters,
          config: config,
          onProgress: (progress) {
            // Progress updates handled by service
          },
        );

        _showSuccessDialog('导出完成', '文件保存至: $outputPath');
      }
    } catch (e) {
      _showErrorDialog('导出失败', e.toString());
    }
  }

  void _showErrorDialog(String title, String message) {
    showDialog(
      context: context,
      builder: (context) => AlertDialog(
        scrollable: true,
        title: Text(title),
        content: Text(message),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(),
            child: const Text('确定'),
          ),
        ],
      ),
    );
  }

  Future<bool> _showWarningDialog(String title, String message) async {
    final result = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        scrollable: true,
        title: Text(title),
        content: Text(message),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(false),
            child: const Text('取消'),
          ),
          TextButton(
            onPressed: () => Navigator.of(context).pop(true),
            child: const Text('继续'),
          ),
        ],
      ),
    );
    return result ?? false;
  }

  void _showSuccessDialog(String title, String message) {
    showDialog(
      context: context,
      builder: (context) => AlertDialog(
        scrollable: true,
        title: Text(title),
        content: Text(message),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(),
            child: const Text('确定'),
          ),
        ],
      ),
    );
  }

  String _getFormatDisplayName(ExportType type) {
    switch (type) {
      case ExportType.txt:
        return 'TXT';
      case ExportType.epub:
        return 'EPUB';
      case ExportType.html:
        return 'HTML';
      case ExportType.json:
        return 'JSON';
      case ExportType.pdf:
        return 'PDF';
    }
  }

  String _getFormatDescription(ExportType type) {
    switch (type) {
      case ExportType.txt:
        return '纯文本格式，适合简单阅读，文件小巧';
      case ExportType.epub:
        return 'EPUB电子书格式，支持大多数阅读器，保留格式';
      case ExportType.html:
        return 'HTML网页格式，可在浏览器中查看，支持样式';
      case ExportType.json:
        return 'JSON数据格式，便于程序处理和分析';
      case ExportType.pdf:
        return 'PDF文档格式，适合打印和分享，格式固定';
    }
  }
}

class ConfigExportTab extends StatefulWidget {
  const ConfigExportTab({super.key});

  @override
  State<ConfigExportTab> createState() => _ConfigExportTabState();
}

class _ConfigExportTabState extends State<ConfigExportTab> {
  Set<ConfigExportType> _selectedTypes = {ConfigExportType.full};
  String _outputPath = '';
  bool _includeDisabled = false;
  bool _compressOutput = true;
  String _password = '';

  @override
  void initState() {
    super.initState();
    _initializeOutputPath();
  }

  Future<void> _initializeOutputPath() async {
    final path = await ConfigExportService.instance.getDefaultExportPath();
    setState(() {
      _outputPath = path;
    });
  }

  @override
  Widget build(BuildContext context) {
    return Consumer<ConfigExportService>(
      builder: (context, exportService, child) {
        return SingleChildScrollView(
          padding: const EdgeInsets.all(16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              _buildConfigTypeSelection(),
              const SizedBox(height: 24),
              _buildExportOptions(),
              const SizedBox(height: 24),
              _buildImportSection(exportService),
              const SizedBox(height: 24),
              _buildExportButton(exportService),
            ],
          ),
        );
      },
    );
  }

  Widget _buildConfigTypeSelection() {
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('选择导出内容', style: Theme.of(context).textTheme.titleMedium),
            const SizedBox(height: 12),
            ...ConfigExportType.values.map((type) {
              return CheckboxListTile(
                title: Text(ConfigExportUtils.getConfigTypeName(type)),
                value: _selectedTypes.contains(type),
                onChanged: (value) {
                  setState(() {
                    if (value == true) {
                      if (type == ConfigExportType.full) {
                        _selectedTypes = {ConfigExportType.full};
                      } else {
                        _selectedTypes.remove(ConfigExportType.full);
                        _selectedTypes.add(type);
                      }
                    } else {
                      _selectedTypes.remove(type);
                    }
                  });
                },
              );
            }),
          ],
        ),
      ),
    );
  }

  Widget _buildExportOptions() {
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('导出选项', style: Theme.of(context).textTheme.titleMedium),
            const SizedBox(height: 12),

            // Output path
            LayoutBuilder(
              builder: (context, constraints) {
                final pathField = TextField(
                  decoration: const InputDecoration(
                    labelText: '输出路径',
                    border: OutlineInputBorder(),
                    prefixIcon: Icon(Icons.folder),
                  ),
                  controller: TextEditingController(text: _outputPath),
                  readOnly: true,
                );
                final pickerButton = IconButton(
                  tooltip: '选择导出目录',
                  onPressed: _selectOutputPath,
                  icon: const Icon(Icons.folder_open),
                );

                if (constraints.maxWidth < 360) {
                  return Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      pathField,
                      const SizedBox(height: 8),
                      Align(
                        alignment: Alignment.centerRight,
                        child: pickerButton,
                      ),
                    ],
                  );
                }

                return Row(
                  children: [
                    Expanded(child: pathField),
                    const SizedBox(width: 8),
                    pickerButton,
                  ],
                );
              },
            ),
            const SizedBox(height: 16),

            SwitchListTile(
              title: const Text('包含已禁用项'),
              subtitle: const Text('导出时包含已禁用的配置项'),
              value: _includeDisabled,
              onChanged: (value) {
                setState(() {
                  _includeDisabled = value;
                });
              },
            ),
            SwitchListTile(
              title: const Text('压缩输出'),
              subtitle: const Text('使用ZIP格式压缩配置文件'),
              value: _compressOutput,
              onChanged: (value) {
                setState(() {
                  _compressOutput = value;
                });
              },
            ),
            if (_compressOutput) ...[
              const SizedBox(height: 8),
              TextField(
                decoration: const InputDecoration(
                  labelText: '压缩密码（可选）',
                  border: OutlineInputBorder(),
                  prefixIcon: Icon(Icons.lock),
                ),
                obscureText: true,
                onChanged: (value) {
                  setState(() {
                    _password = value;
                  });
                },
              ),
            ],
          ],
        ),
      ),
    );
  }

  Widget _buildImportSection(ConfigExportService exportService) {
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('导入配置', style: Theme.of(context).textTheme.titleMedium),
            const SizedBox(height: 12),
            LayoutBuilder(
              builder: (context, constraints) {
                final importButton = ElevatedButton.icon(
                  onPressed: exportService.isImporting
                      ? null
                      : () => _importConfiguration(false),
                  icon: const Icon(Icons.file_upload),
                  label: const Text('从文件导入'),
                );
                final overwriteButton = ElevatedButton.icon(
                  onPressed: exportService.isImporting
                      ? null
                      : () => _importConfiguration(true),
                  icon: const Icon(Icons.refresh),
                  label: const Text('覆盖导入'),
                );

                if (constraints.maxWidth < 420) {
                  return Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      importButton,
                      const SizedBox(height: 12),
                      overwriteButton,
                    ],
                  );
                }

                return Row(
                  children: [
                    Expanded(child: importButton),
                    const SizedBox(width: 12),
                    Expanded(child: overwriteButton),
                  ],
                );
              },
            ),
            if (exportService.isImporting) ...[
              const SizedBox(height: 16),
              const LinearProgressIndicator(),
              const SizedBox(height: 8),
              const Text('正在导入配置...'),
            ],
          ],
        ),
      ),
    );
  }

  Widget _buildExportButton(ConfigExportService exportService) {
    final canExport =
        _selectedTypes.isNotEmpty &&
        _outputPath.isNotEmpty &&
        !exportService.isExporting;

    return SizedBox(
      width: double.infinity,
      child: ElevatedButton.icon(
        onPressed: canExport ? _startExport : null,
        icon: exportService.isExporting
            ? const SizedBox(
                width: 16,
                height: 16,
                child: CircularProgressIndicator(strokeWidth: 2),
              )
            : const Icon(Icons.file_download),
        label: Text(exportService.isExporting ? '导出中...' : '导出配置'),
        style: ElevatedButton.styleFrom(
          padding: const EdgeInsets.all(16),
          textStyle: const TextStyle(fontSize: 16),
        ),
      ),
    );
  }

  Future<void> _selectOutputPath() async {
    final path = await FilePicker.platform.getDirectoryPath();
    if (path != null) {
      setState(() {
        _outputPath = path;
      });
    }
  }

  Future<void> _startExport() async {
    try {
      final exportService = context.read<ConfigExportService>();
      final config = ConfigExportConfig(
        types: _selectedTypes,
        outputPath: _outputPath,
        includeDisabled: _includeDisabled,
        compressOutput: _compressOutput,
        password: _password.isNotEmpty ? _password : null,
      );

      final outputPath = await exportService.exportConfigurations(
        config: config,
        onProgress: (progress, status) {
          setState(() {
            // Progress updated
          });
        },
      );

      _showSuccessDialog('导出完成', '配置文件保存至: $outputPath');
    } catch (e) {
      _showErrorDialog('导出失败', e.toString());
    }
  }

  Future<void> _importConfiguration(bool overwrite) async {
    try {
      final result = await FilePicker.platform.pickFiles(
        type: FileType.custom,
        allowedExtensions: ['json', 'zip'],
        allowMultiple: false,
      );

      if (!mounted) return;

      if (result == null || result.files.isEmpty) return;

      final filePath = result.files.first.path;
      if (filePath == null) return;

      if (!mounted) return;
      final exportService = context.read<ConfigExportService>();

      final importResult = await exportService.importConfigurations(
        filePath,
        overwriteExisting: overwrite,
        password: _password.isNotEmpty ? _password : null,
        onProgress: (progress, status) {
          setState(() {
            // Progress updated
          });
        },
      );

      if (importResult.success) {
        _showSuccessDialog('导入完成', importResult.message);
      } else {
        _showErrorDialog('导入失败', importResult.message);
      }
    } catch (e) {
      _showErrorDialog('导入失败', e.toString());
    }
  }

  void _showErrorDialog(String title, String message) {
    showDialog(
      context: context,
      builder: (context) => AlertDialog(
        scrollable: true,
        title: Text(title),
        content: Text(message),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(),
            child: const Text('确定'),
          ),
        ],
      ),
    );
  }

  void _showSuccessDialog(String title, String message) {
    showDialog(
      context: context,
      builder: (context) => AlertDialog(
        scrollable: true,
        title: Text(title),
        content: Text(message),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(),
            child: const Text('确定'),
          ),
        ],
      ),
    );
  }
}
