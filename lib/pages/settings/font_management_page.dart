import 'package:flutter/material.dart';
import 'package:file_picker/file_picker.dart';
import 'dart:io';
import 'package:path_provider/path_provider.dart';
import 'package:path/path.dart' as p;

class FontManagementPage extends StatefulWidget {
  const FontManagementPage({super.key});

  @override
  State<FontManagementPage> createState() => _FontManagementPageState();
}

class _FontManagementPageState extends State<FontManagementPage> {
  List<File> _customFonts = [];
  bool _isLoading = true;

  @override
  void initState() {
    super.initState();
    _loadCustomFonts();
  }

  Future<Directory> _getFontsDirectory() async {
    final appDir = await getApplicationDocumentsDirectory();
    final fontsDir = Directory(p.join(appDir.path, 'fonts'));
    if (!await fontsDir.exists()) {
      await fontsDir.create(recursive: true);
    }
    return fontsDir;
  }

  Future<void> _loadCustomFonts() async {
    setState(() {
      _isLoading = true;
    });
    final fontsDir = await _getFontsDirectory();
    final fontFiles = await fontsDir
        .list()
        .where((item) => item is File)
        .cast<File>()
        .toList();
    setState(() {
      _customFonts = fontFiles;
      _isLoading = false;
    });
  }

  Future<void> _importFont() async {
    final result = await FilePicker.platform.pickFiles(
      type: FileType.custom,
      allowedExtensions: ['ttf', 'otf'],
      allowMultiple: true,
    );

    if (result != null) {
      final fontsDir = await _getFontsDirectory();
      for (final file in result.files) {
        if (file.path != null) {
          final sourceFile = File(file.path!);
          final newPath = p.join(fontsDir.path, p.basename(file.path!));
          await sourceFile.copy(newPath);
        }
      }
      await _loadCustomFonts(); // Refresh the list
    }
  }

  Future<void> _deleteFont(File fontFile) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('删除字体'),
        content: Text('确定删除 ${p.basename(fontFile.path)}？'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('取消'),
          ),
          TextButton(
            onPressed: () => Navigator.pop(context, true),
            style: TextButton.styleFrom(
              foregroundColor: Theme.of(context).colorScheme.error,
            ),
            child: const Text('删除'),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;
    await fontFile.delete();
    await _loadCustomFonts();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('字体管理')),
      body: _isLoading
          ? const Center(child: CircularProgressIndicator())
          : _customFonts.isEmpty
          ? _buildEmptyState()
          : _buildFontList(),
      floatingActionButton: FloatingActionButton.extended(
        heroTag: 'font_management_fab',
        onPressed: _importFont,
        icon: const Icon(Icons.add),
        label: const Text('导入字体'),
      ),
    );
  }

  Widget _buildEmptyState() {
    final theme = Theme.of(context);
    return Center(
      child: SingleChildScrollView(
        padding: const EdgeInsets.all(24),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Icon(
              Icons.font_download_off_outlined,
              size: 80,
              color: theme.colorScheme.onSurfaceVariant,
            ),
            const SizedBox(height: 16),
            Text('没有自定义字体', style: theme.textTheme.titleMedium),
            const SizedBox(height: 8),
            Text(
              '点击右下角按钮导入字体文件',
              textAlign: TextAlign.center,
              style: theme.textTheme.bodyMedium,
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildFontList() {
    return ListView.builder(
      itemCount: _customFonts.length,
      itemBuilder: (context, index) {
        final fontFile = _customFonts[index];
        final fontName = p.basename(fontFile.path);

        return ListTile(
          leading: const Icon(Icons.font_download),
          title: Text(fontName),
          subtitle: Text(fontFile.path),
          trailing: IconButton(
            tooltip: '删除 $fontName',
            icon: Icon(
              Icons.delete_outline,
              color: Theme.of(context).colorScheme.error,
            ),
            onPressed: () => _deleteFont(fontFile),
          ),
        );
      },
    );
  }
}
