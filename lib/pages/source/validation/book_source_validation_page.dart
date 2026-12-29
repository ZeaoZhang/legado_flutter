import 'package:flutter/material.dart';
import 'package:legado_ios/services/export/validation_report_writer.dart';
import 'package:legado_ios/utils/share_helper.dart';
import 'package:provider/provider.dart';
import 'package:legado_ios/ui/components/app_status_panel.dart';
import 'package:legado_ios/models/book_source.dart';
import 'package:legado_ios/providers/book_source_validation_provider.dart';
import 'package:legado_ios/providers/book_source_provider.dart';
import 'package:legado_ios/apis/source/book_source_validation_service.dart';
import 'package:legado_ios/pages/source/validation/widgets/validation_config_dialog.dart';
import 'package:legado_ios/pages/source/validation/widgets/validation_result_card.dart';
import 'package:legado_ios/pages/source/validation/widgets/validation_statistics_panel.dart';
import 'package:legado_ios/services/export/validation_report_exporter.dart';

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
      if (!mounted) return;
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
      body: SafeArea(
        bottom: false,
        child: Consumer<BookSourceValidationProvider>(
          builder: (context, provider, child) {
            if (provider.totalCount == 0) {
              return const AppStatusPanel(
                icon: Icons.source_outlined,
                title: '没有要验证的书源',
                message: '请先在书源管理中选择要验证的书源。',
              );
            }
            if (provider.completedCount == 0) {
              return AppStatusPanel(
                icon: Icons.fact_check_outlined,
                title: provider.isValidating
                    ? '正在验证书源…'
                    : '准备验证 ${provider.totalCount} 个书源',
                message: '将按验证设置访问所选书源，结果可能受网络和登录状态影响。',
              );
            }
            final results = provider.results;
            return Center(
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 760),
                child: CustomScrollView(
                  slivers: [
                    SliverToBoxAdapter(
                      child: ValidationStatisticsPanel(
                        totalCount: provider.totalCount,
                        completedCount: provider.completedCount,
                        successCount: provider.successCount,
                        failedCount: provider.failedCount,
                        disabledCount: provider.disabledCount,
                        progress: provider.progress,
                        isValidating: provider.isValidating,
                      ),
                    ),
                    SliverToBoxAdapter(child: _buildFilterTabs(provider)),
                    if (results.isEmpty)
                      const SliverToBoxAdapter(
                        child: AppStatusPanel(
                          icon: Icons.filter_alt_outlined,
                          title: '没有符合筛选条件的结果',
                        ),
                      )
                    else
                      SliverPadding(
                        padding: const EdgeInsets.fromLTRB(16, 8, 16, 16),
                        sliver: SliverList.builder(
                          itemCount: results.length,
                          itemBuilder: (context, index) {
                            final result = results[index];
                            return ValidationResultCard(
                              result: result,
                              onTap: () => _showResultDetails(result),
                              onRetry: () => _retrySource(result.sourceUrl),
                            );
                          },
                        ),
                      ),
                  ],
                ),
              ),
            );
          },
        ),
      ),
      bottomNavigationBar: _buildBottomBar(),
    );
  }

  Widget _buildFilterTabs(BookSourceValidationProvider provider) {
    final labels = {
      ValidationFilter.all: '全部 (${provider.allResults.length})',
      ValidationFilter.success: '成功 (${provider.successCount})',
      ValidationFilter.failed: '失败 (${provider.failedCount})',
    };
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16),
      child: Wrap(
        spacing: 8,
        children: [
          for (final entry in labels.entries)
            ChoiceChip(
              label: Text(entry.value),
              selected: provider.filter == entry.key,
              onSelected: (_) => provider.setFilter(entry.key),
            ),
        ],
      ),
    );
  }

  Widget _buildBottomBar() {
    return Consumer<BookSourceValidationProvider>(
      builder: (context, provider, child) {
        if (provider.totalCount == 0) return const SizedBox.shrink();
        final scheme = Theme.of(context).colorScheme;
        return SafeArea(
          top: false,
          minimum: const EdgeInsets.all(16),
          child: Align(
            heightFactor: 1,
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 728),
              child: provider.isValidating
                  ? Row(
                      children: [
                        Expanded(
                          child: Column(
                            mainAxisSize: MainAxisSize.min,
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text('${provider.completedCount} / ${provider.totalCount}'),
                              const SizedBox(height: 8),
                              LinearProgressIndicator(
                                semanticsLabel: '验证进度',
                                value: provider.progress,
                              ),
                            ],
                          ),
                        ),
                        const SizedBox(width: 16),
                        FilledButton.icon(
                          key: const ValueKey('book-source-validation-stop-button'),
                          onPressed: provider.cancelValidation,
                          icon: const Icon(Icons.stop),
                          label: const Text('停止'),
                          style: FilledButton.styleFrom(
                            backgroundColor: scheme.error,
                            foregroundColor: scheme.onError,
                          ),
                        ),
                      ],
                    )
                  : FilledButton.icon(
                      key: const ValueKey('book-source-validation-start-button'),
                      onPressed: provider.canStart ? _startValidation : null,
                      icon: const Icon(Icons.play_arrow),
                      label: const Text('开始验证'),
                      style: FilledButton.styleFrom(
                        minimumSize: const Size(double.infinity, 48),
                      ),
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
