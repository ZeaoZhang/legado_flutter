import 'dart:io';

import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:legado_ios/services/error_logger_service.dart';
import 'package:legado_ios/widgets/common/adaptive_dropdown_form_field.dart';

/// 应用日志查看页面
class LogsViewerPage extends StatefulWidget {
  const LogsViewerPage({super.key});

  @override
  State<LogsViewerPage> createState() => _LogsViewerPageState();
}

class _LogsViewerPageState extends State<LogsViewerPage> {
  final ErrorLoggerService _errorLogger = ErrorLoggerService();
  final DateFormat _fileTimeFormat = DateFormat('yyyy-MM-dd HH:mm:ss');

  bool _isLoading = true;
  List<File> _logFiles = const [];
  File? _selectedLogFile;
  String _selectedLogContent = '';

  @override
  void initState() {
    super.initState();
    _refreshLogs();
  }

  Future<void> _refreshLogs({bool keepSelection = true}) async {
    if (mounted) {
      setState(() {
        _isLoading = true;
      });
    }

    final files = await _errorLogger.getLogFiles();
    File? selectedFile;

    if (files.isNotEmpty) {
      if (keepSelection && _selectedLogFile != null) {
        for (final file in files) {
          if (file.path == _selectedLogFile!.path) {
            selectedFile = file;
            break;
          }
        }
      }
      selectedFile ??= files.first;
    }

    final content = selectedFile == null
        ? ''
        : await _readLogFile(selectedFile);

    if (!mounted) return;
    setState(() {
      _logFiles = files;
      _selectedLogFile = selectedFile;
      _selectedLogContent = content;
      _isLoading = false;
    });
  }

  Future<void> _onSelectLogFile(File? file) async {
    if (file == null || file.path == _selectedLogFile?.path) {
      return;
    }

    setState(() {
      _selectedLogFile = file;
      _selectedLogContent = '日志加载中...';
    });

    final content = await _readLogFile(file);
    if (!mounted) return;
    if (_selectedLogFile?.path != file.path) return;

    setState(() {
      _selectedLogContent = content;
    });
  }

  Future<String> _readLogFile(File file) async {
    try {
      return await file.readAsString();
    } catch (e) {
      return '读取日志失败: $e';
    }
  }

  Future<void> _clearAllLogs() async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('清空日志'),
        content: const Text('确定删除所有日志？此操作无法撤销。'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('取消'),
          ),
          TextButton(
            style: TextButton.styleFrom(
              foregroundColor: Theme.of(context).colorScheme.error,
            ),
            onPressed: () => Navigator.pop(context, true),
            child: const Text('清空'),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;
    await _errorLogger.clearAllLogs();
    await _refreshLogs(keepSelection: false);
    if (!mounted) return;
    ScaffoldMessenger.of(
      context,
    ).showSnackBar(const SnackBar(content: Text('日志已清空')));
  }

  String _buildFileName(File file) {
    final segments = file.uri.pathSegments;
    if (segments.isNotEmpty) {
      return segments.last;
    }
    return file.path;
  }

  String _buildFileMeta(File file) {
    try {
      final modified = file.lastModifiedSync();
      return '更新时间: ${_fileTimeFormat.format(modified)}';
    } catch (_) {
      return '更新时间: 未知';
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('应用日志'),
        actions: [
          IconButton(
            onPressed: _refreshLogs,
            tooltip: '刷新',
            icon: const Icon(Icons.refresh),
          ),
          IconButton(
            onPressed: _logFiles.isEmpty ? null : _clearAllLogs,
            tooltip: '清空日志',
            icon: const Icon(Icons.delete_sweep),
          ),
        ],
      ),
      body: _isLoading
          ? const Center(child: CircularProgressIndicator())
          : _logFiles.isEmpty
          ? _buildEmptyState(context)
          : _buildLogViewer(context),
    );
  }

  Widget _buildEmptyState(BuildContext context) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 24),
        child: Text(
          _errorLogger.isLoggingEnabled
              ? '暂无日志文件'
              : '日志记录未开启。\n请先在“隐私与安全”中开启“记录日志”。',
          textAlign: TextAlign.center,
          style: TextStyle(
            color: Theme.of(context).colorScheme.onSurfaceVariant,
            height: 1.5,
          ),
        ),
      ),
    );
  }

  Widget _buildLogViewer(BuildContext context) {
    final selectedFile = _selectedLogFile;

    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(12, 12, 12, 0),
          child: AdaptiveDropdownFormField<File>(
            initialValue: selectedFile,
            decoration: const InputDecoration(
              border: OutlineInputBorder(),
              labelText: '日志文件',
              isDense: true,
            ),
            items: _logFiles
                .map(
                  (file) => DropdownMenuItem<File>(
                    value: file,
                    child: Text(
                      _buildFileName(file),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                )
                .toList(),
            displayTextBuilder: (file) =>
                file == null ? null : _buildFileName(file),
            onChanged: _onSelectLogFile,
          ),
        ),
        if (selectedFile != null)
          Padding(
            padding: const EdgeInsets.fromLTRB(12, 8, 12, 0),
            child: Align(
              alignment: Alignment.centerLeft,
              child: Text(
                _buildFileMeta(selectedFile),
                style: TextStyle(
                  fontSize: 12,
                  color: Theme.of(context).colorScheme.onSurfaceVariant,
                ),
              ),
            ),
          ),
        Expanded(
          child: Container(
            width: double.infinity,
            margin: const EdgeInsets.all(12),
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              color: Theme.of(context).colorScheme.surfaceContainerHighest,
              borderRadius: BorderRadius.circular(8),
            ),
            child: SingleChildScrollView(
              child: SelectableText(
                _selectedLogContent.isEmpty ? '日志内容为空' : _selectedLogContent,
                style: const TextStyle(fontFamily: 'monospace', fontSize: 12),
              ),
            ),
          ),
        ),
      ],
    );
  }
}
