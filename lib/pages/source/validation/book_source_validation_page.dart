import 'package:flutter/material.dart';
import 'package:legado_ios/services/export/validation_report_writer.dart';
import 'package:legado_ios/utils/share_helper.dart';
import 'package:provider/provider.dart';
import 'package:go_router/go_router.dart';
import 'package:legado_ios/models/book_source.dart';
import 'package:legado_ios/providers/book_source_validation_provider.dart';
import 'package:legado_ios/providers/book_source_provider.dart';
import 'package:legado_ios/apis/source/book_source_validation_service.dart';
import 'package:legado_ios/pages/source/validation/widgets/validation_config_dialog.dart';
import 'package:legado_ios/pages/source/validation/widgets/validation_result_card.dart';
import 'package:legado_ios/pages/source/validation/widgets/validation_statistics_panel.dart';
import 'package:legado_ios/services/export/validation_report_exporter.dart';
import 'package:legado_ios/widgets/common/app_color_tokens.dart';

class BookSourceValidationPage extends StatefulWidget {
  final List<BookSource>? sources;
  final ValidationReportExporter? reportExporter;
  final Future<void> Function(String path, {String? text, String? subject})?
  shareFileOverride;

  const BookSourceValidationPage({
    super.key,
    this.sources,
    this.reportExporter,
    this.shareFileOverride,
  });

  @override
  State<BookSourceValidationPage> createState() =>
      _BookSourceValidationPageState();
}

class _BookSourceValidationPageState extends State<BookSourceValidationPage> {
  late List<BookSource> _sourcesToValidate;

  @override
  void initState() {
    super.initState();
    _initializeValidation();
  }

  void _initializeValidation() {
    final bookSourceProvider = context.read<BookSourceProvider>();

    // Use provided sources or all enabled sources
    _sourcesToValidate =
        widget.sources ?? bookSourceProvider.getEnabledSources();

    if (_sourcesToValidate.isEmpty) {
      _sourcesToValidate = bookSourceProvider.sources;
    }

    // Initialize validation provider
    WidgetsBinding.instance.addPostFrameCallback((_) {
      context.read<BookSourceValidationProvider>().initialize(
        sources: _sourcesToValidate,
      );
    });
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('书源验证'),
        leading: IconButton(
          tooltip: '返回',
          icon: const Icon(Icons.arrow_back),
          onPressed: () {
            if (context.canPop()) {
              context.pop();
            }
          },
        ),
        actions: [
          IconButton(
            tooltip: '验证设置',
            key: const ValueKey('book-source-validation-settings-button'),
            icon: const Icon(Icons.settings),
            onPressed: _showConfigDialog,
          ),
          PopupMenuButton<String>(
            tooltip: '验证操作',
            key: const ValueKey('book-source-validation-more-button'),
            onSelected: _handleMenuAction,
            itemBuilder: (context) => [
              const PopupMenuItem(
                key: ValueKey('book-source-validation-menu-retry-failed'),
                value: 'retry_failed',
                child: Row(
                  children: [
                    Icon(Icons.refresh),
                    SizedBox(width: 8),
                    Text('重试失败项'),
                  ],
                ),
              ),
              const PopupMenuItem(
                key: ValueKey('book-source-validation-menu-clear-results'),
                value: 'clear_results',
                child: Row(
                  children: [
                    Icon(Icons.clear_all),
                    SizedBox(width: 8),
                    Text('清除结果'),
                  ],
                ),
              ),
              const PopupMenuItem(
                key: ValueKey('book-source-validation-menu-export-report'),
                value: 'export_report',
                child: Row(
                  children: [
                    Icon(Icons.file_download),
                    SizedBox(width: 8),
                    Text('导出报告'),
                  ],
                ),
              ),
            ],
          ),
        ],
      ),
      body: Consumer<BookSourceValidationProvider>(
        builder: (context, provider, child) {
          return Column(
            children: [
              // Mock data warning banner
              Builder(
                builder: (context) {
                  final colorTokens = AppColorTokens.of(context);
                  return Container(
                    width: double.infinity,
                    color: colorTokens.warning.withValues(alpha: 0.15),
                    padding: const EdgeInsets.symmetric(
                      horizontal: 16,
                      vertical: 8,
                    ),
                    child: Row(
                      children: [
                        Icon(
                          Icons.info_outline,
                          color: colorTokens.warning,
                          size: 20,
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: Text(
                            '验证工具：搜索结果为模拟数据，仅验证网络连接性，不代表书源实际解析能力',
                            style: TextStyle(
                              fontSize: 12,
                              color: colorTokens.warning,
                            ),
                          ),
                        ),
                      ],
                    ),
                  );
                },
              ),

              // Statistics panel
              ValidationStatisticsPanel(
                totalCount: provider.totalCount,
                completedCount: provider.completedCount,
                successCount: provider.successCount,
                failedCount: provider.failedCount,
                disabledCount: provider.disabledCount,
                progress: provider.progress,
                isValidating: provider.isValidating,
              ),

              // Filter tabs
              _buildFilterTabs(provider),

              // Results list
              Expanded(child: _buildResultsList(provider)),
            ],
          );
        },
      ),
      bottomNavigationBar: _buildBottomBar(),
    );
  }

  Widget _buildFilterTabs(BookSourceValidationProvider provider) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
      decoration: BoxDecoration(
        color: Theme.of(context).cardColor,
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.05),
            blurRadius: 4,
            offset: const Offset(0, 2),
          ),
        ],
      ),
      child: SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        physics: const BouncingScrollPhysics(),
        child: Row(
          children: [
            _buildFilterChip(
              label: '全部 (${provider.allResults.length})',
              isSelected: provider.filter == ValidationFilter.all,
              onTap: () => provider.setFilter(ValidationFilter.all),
            ),
            const SizedBox(width: 8),
            _buildFilterChip(
              label: '成功 (${provider.successCount})',
              isSelected: provider.filter == ValidationFilter.success,
              onTap: () => provider.setFilter(ValidationFilter.success),
              color: AppColorTokens.of(context).success,
            ),
            const SizedBox(width: 8),
            _buildFilterChip(
              label: '失败 (${provider.failedCount})',
              isSelected: provider.filter == ValidationFilter.failed,
              onTap: () => provider.setFilter(ValidationFilter.failed),
              color: AppColorTokens.of(context).error,
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildFilterChip({
    required String label,
    required bool isSelected,
    required VoidCallback onTap,
    Color? color,
  }) {
    final effectiveColor = color ?? Theme.of(context).primaryColor;

    return Semantics(
      selected: isSelected,
      button: true,
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(16),
        child: Container(
          constraints: const BoxConstraints(minHeight: 44),
          alignment: Alignment.center,
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
          decoration: BoxDecoration(
            color: isSelected
                ? effectiveColor.withValues(alpha: 0.15)
                : Colors.transparent,
            borderRadius: BorderRadius.circular(16),
            border: Border.all(
              color: isSelected
                  ? effectiveColor
                  : effectiveColor.withValues(alpha: 0.3),
              width: isSelected ? 2 : 1,
            ),
          ),
          child: Text(
            label,
            style: TextStyle(
              color: effectiveColor,
              fontWeight: isSelected ? FontWeight.bold : FontWeight.normal,
              fontSize: 12,
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildResultsList(BookSourceValidationProvider provider) {
    final results = provider.results;

    if (provider.totalCount == 0) {
      return Center(
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Icon(
              Icons.verified_user,
              size: 64,
              color: Theme.of(context).colorScheme.outline,
            ),
            const SizedBox(height: 16),
            Text(
              '没有要验证的书源',
              style: TextStyle(
                fontSize: 16,
                color: Theme.of(context).colorScheme.onSurfaceVariant,
              ),
            ),
            const SizedBox(height: 8),
            Text(
              '请从书源列表中选择要验证的书源',
              style: Theme.of(context).textTheme.bodySmall,
            ),
          ],
        ),
      );
    }

    if (results.isEmpty && !provider.isValidating) {
      return Center(
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Icon(
              Icons.play_circle_outline,
              size: 64,
              color: Theme.of(context).colorScheme.outline,
            ),
            const SizedBox(height: 16),
            Text(
              '准备验证 ${provider.totalCount} 个书源',
              style: TextStyle(
                fontSize: 16,
                color: Theme.of(context).colorScheme.onSurfaceVariant,
              ),
            ),
            const SizedBox(height: 8),
            Text(
              '点击下方"开始验证"按钮开始',
              style: Theme.of(context).textTheme.bodySmall,
            ),
          ],
        ),
      );
    }

    if (results.isEmpty && provider.isValidating) {
      return const Center(
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            CircularProgressIndicator(),
            SizedBox(height: 16),
            Text('正在初始化验证...'),
          ],
        ),
      );
    }

    return ListView.builder(
      padding: const EdgeInsets.all(16),
      itemCount: results.length,
      itemBuilder: (context, index) {
        final result = results[index];
        return ValidationResultCard(
          result: result,
          onTap: () => _showResultDetails(result),
          onRetry: () => _retrySource(result.sourceUrl),
        );
      },
    );
  }

  Widget _buildBottomBar() {
    return Consumer<BookSourceValidationProvider>(
      builder: (context, provider, child) {
        if (provider.isValidating) {
          return Container(
            padding: const EdgeInsets.all(16),
            decoration: BoxDecoration(
              color: Theme.of(context).cardColor,
              boxShadow: [
                BoxShadow(
                  color: Colors.black.withValues(alpha: 0.1),
                  blurRadius: 4,
                  offset: const Offset(0, -2),
                ),
              ],
            ),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                LinearProgressIndicator(
                  value: provider.progress,
                  backgroundColor: Theme.of(
                    context,
                  ).colorScheme.surfaceContainerHighest,
                ),
                const SizedBox(height: 12),
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Text(
                      '${provider.completedCount}/${provider.totalCount}',
                      style: const TextStyle(
                        fontSize: 14,
                        fontWeight: FontWeight.w500,
                      ),
                    ),
                    ElevatedButton.icon(
                      key: const ValueKey('book-source-validation-stop-button'),
                      onPressed: () => provider.cancelValidation(),
                      icon: const Icon(Icons.stop),
                      label: const Text('停止'),
                      style: ElevatedButton.styleFrom(
                        backgroundColor: Theme.of(context).colorScheme.error,
                        foregroundColor: Theme.of(context).colorScheme.onError,
                      ),
                    ),
                  ],
                ),
              ],
            ),
          );
        }

        return Container(
          padding: const EdgeInsets.all(16),
          decoration: BoxDecoration(
            color: Theme.of(context).cardColor,
            boxShadow: [
              BoxShadow(
                color: Colors.black.withValues(alpha: 0.1),
                blurRadius: 4,
                offset: const Offset(0, -2),
              ),
            ],
          ),
          child: SafeArea(
            child: ElevatedButton.icon(
              key: const ValueKey('book-source-validation-start-button'),
              onPressed: provider.canStart ? _startValidation : null,
              icon: const Icon(Icons.play_arrow),
              label: const Text('开始验证'),
              style: ElevatedButton.styleFrom(
                minimumSize: const Size(double.infinity, 48),
                backgroundColor: Theme.of(context).colorScheme.primary,
                foregroundColor: Theme.of(context).colorScheme.onPrimary,
              ),
            ),
          ),
        );
      },
    );
  }

  void _startValidation() {
    final provider = context.read<BookSourceValidationProvider>();
    provider.startValidation(_sourcesToValidate);
  }

  void _showConfigDialog() {
    final provider = context.read<BookSourceValidationProvider>();

    showDialog(
      context: context,
      builder: (context) => ValidationConfigDialog(
        initialConcurrency: provider.concurrency,
        initialAutoDisable: provider.autoDisableOnFailure,
        initialThreshold: provider.autoDisableThreshold,
        onSave: (concurrency, autoDisable, threshold) {
          provider.setConcurrency(concurrency);
          provider.setAutoDisable(enabled: autoDisable, threshold: threshold);
        },
      ),
    );
  }

  void _handleMenuAction(String action) {
    switch (action) {
      case 'retry_failed':
        _retryFailed();
        break;
      case 'clear_results':
        _clearResults();
        break;
      case 'export_report':
        _exportReport().catchError((_) {}); // ensure Future is handled
        break;
    }
  }

  void _retryFailed() async {
    final provider = context.read<BookSourceValidationProvider>();
    final bookSourceProvider = context.read<BookSourceProvider>();

    await provider.retryFailed(bookSourceProvider.sources);

    if (mounted) {
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(const SnackBar(content: Text('正在重试失败的书源...')));
    }
  }

  void _clearResults() {
    showDialog(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('清除结果'),
        content: const Text('确定要清除所有验证结果吗？'),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(),
            child: const Text('取消'),
          ),
          ElevatedButton(
            onPressed: () {
              Navigator.of(context).pop();
              context.read<BookSourceValidationProvider>().clearResults();
              ScaffoldMessenger.of(
                context,
              ).showSnackBar(const SnackBar(content: Text('已清除所有结果')));
            },
            child: const Text('确定'),
          ),
        ],
      ),
    );
  }

  Future<void> _exportReport() async {
    final provider = context.read<BookSourceValidationProvider>();
    final report = provider.exportReport();

    if (!mounted) return;

    await showDialog<void>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('验证报告'),
        content: SingleChildScrollView(child: SelectableText(report)),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(),
            child: const Text('关闭'),
          ),
          ElevatedButton(
            onPressed: () async {
              Navigator.of(dialogContext).pop();
              await _exportReportToFile(report);
            },
            child: const Text('导出文件'),
          ),
        ],
      ),
    );
  }

  Future<void> _exportReportToFile(String report) async {
    try {
      final exporter = widget.reportExporter;
      if (exporter != null) {
        if (!await exporter.export(report)) return;
      } else {
        final file = await writeValidationReportFile(report);
        if (!mounted) return;
        final shareFn = widget.shareFileOverride;
        if (shareFn != null) {
          await shareFn(file.path, text: '书源验证报告', subject: 'Legado 书源验证报告');
        } else if (!await ShareHelper.shareFile(
          file.path,
          context: context,
          text: '书源验证报告',
          subject: 'Legado 书源验证报告',
        )) {
          return;
        }
      }
      if (mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(const SnackBar(content: Text('验证报告已导出')));
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('导出失败: $e'),
            backgroundColor: Theme.of(context).colorScheme.error,
          ),
        );
      }
    }
  }

  /// Exposed for testing — writes and shares the current report directly.
  @visibleForTesting
  Future<void> exportReportForTest() {
    final report = context.read<BookSourceValidationProvider>().exportReport();
    return _exportReportToFile(report);
  }

  void _retrySource(String sourceUrl) async {
    final bookSourceProvider = context.read<BookSourceProvider>();
    final validationProvider = context.read<BookSourceValidationProvider>();

    try {
      final source = bookSourceProvider.sources.firstWhere(
        (s) => s.bookSourceUrl == sourceUrl,
      );

      // Clear existing result
      validationProvider.clearResult(sourceUrl);

      // Validate again
      await validationProvider.validateSource(source);

      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('已重新验证: ${source.bookSourceName}')),
        );
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text('重试失败: $e')));
      }
    }
  }

  void _showResultDetails(ValidationResult result) {
    showDialog(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(result.status),
        content: SingleChildScrollView(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              _buildDetailRow('书源地址', result.sourceUrl),
              const Divider(),
              _buildDetailRow('响应时间', '${result.responseTime}ms'),
              if (result.errorMessage != null) ...[
                const Divider(),
                _buildDetailRow('错误信息', result.errorMessage!),
              ],
              if (result.testResults != null) ...[
                const Divider(),
                const Text(
                  '测试结果:',
                  style: TextStyle(fontWeight: FontWeight.bold),
                ),
                const SizedBox(height: 8),
                Text(result.testResults.toString()),
              ],
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(),
            child: const Text('关闭'),
          ),
          if (!result.isValid)
            ElevatedButton(
              onPressed: () {
                Navigator.of(context).pop();
                _retrySource(result.sourceUrl);
              },
              child: const Text('重试'),
            ),
        ],
      ),
    );
  }

  Widget _buildDetailRow(String label, String value) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(
            width: 80,
            child: Text(
              '$label:',
              style: const TextStyle(fontWeight: FontWeight.w500),
            ),
          ),
          Expanded(child: SelectableText(value)),
        ],
      ),
    );
  }
}
