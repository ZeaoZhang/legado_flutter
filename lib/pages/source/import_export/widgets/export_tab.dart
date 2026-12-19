import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:legado_ios/apis/source/book_source_import_export_service.dart';
import 'package:legado_ios/models/book_source.dart';
import 'package:legado_ios/providers/book_source_import_export_provider.dart';
import 'package:legado_ios/providers/book_source_provider.dart';
import 'package:legado_ios/services/qrcode/qrcode_service.dart';
import 'package:legado_ios/utils/app_router.dart';
import 'package:legado_ios/widgets/common/app_color_tokens.dart';
import 'package:provider/provider.dart';
import 'package:legado_ios/utils/share_helper.dart';

/// 导出标签页，作为导入/导出页面滚动视图中的 sliver。
class ExportTab extends StatefulWidget {
  const ExportTab({super.key});

  @override
  State<ExportTab> createState() => _ExportTabState();
}

class _ExportTabState extends State<ExportTab> {
  ExportFormat _selectedFormat = ExportFormat.json;
  final Set<String> _selectedSourceUrls = {};
  String? _selectedGroup;
  bool _isSharing = false;

  @override
  Widget build(BuildContext context) {
    return Consumer2<BookSourceImportExportProvider, BookSourceProvider>(
      builder: (context, importExportProvider, sourceProvider, child) {
        if (importExportProvider.isLoading) {
          return SliverFillRemaining(
            hasScrollBody: false,
            child: _buildLoadingState(importExportProvider),
          );
        }

        final sources = _getFilteredSources(sourceProvider);
        var selectedCount = 0;
        for (final source in sources) {
          if (_selectedSourceUrls.contains(source.bookSourceUrl)) {
            selectedCount++;
          }
        }
        final allSelected =
            sources.isNotEmpty && selectedCount == sources.length;

        return SliverMainAxisGroup(
          slivers: [
            SliverPadding(
              padding: const EdgeInsets.fromLTRB(20, 0, 20, 16),
              sliver: SliverToBoxAdapter(
                child: _buildExportForm(
                  importExportProvider,
                  sourceProvider,
                  sources,
                  selectedCount,
                  allSelected,
                ),
              ),
            ),
            if (sources.isEmpty)
              SliverToBoxAdapter(child: _buildEmptyState())
            else
              SliverPadding(
                padding: const EdgeInsets.symmetric(horizontal: 20),
                sliver: SliverList.separated(
                  itemCount: sources.length,
                  separatorBuilder: (_, _) => const Divider(height: 1),
                  itemBuilder: (context, index) {
                    final source = sources[index];
                    return _buildSourceTile(
                      source,
                      isSelected: _selectedSourceUrls.contains(
                        source.bookSourceUrl,
                      ),
                      totalVisibleCount: sources.length,
                    );
                  },
                ),
              ),
            const SliverToBoxAdapter(
              child: SafeArea(top: false, child: SizedBox(height: 16)),
            ),
          ],
        );
      },
    );
  }

  Widget _buildLoadingState(BookSourceImportExportProvider provider) {
    final theme = Theme.of(context);

    return Center(
      child: Container(
        width: 280,
        padding: const EdgeInsets.all(20),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const CircularProgressIndicator(),
            const SizedBox(height: 16),
            Text(
              provider.progressMessage ?? '导出中...',
              style: theme.textTheme.bodyMedium?.copyWith(
                fontWeight: FontWeight.w600,
              ),
              textAlign: TextAlign.center,
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildExportForm(
    BookSourceImportExportProvider provider,
    BookSourceProvider sourceProvider,
    List<BookSource> sources,
    int selectedCount,
    bool allSelected,
  ) {
    final tokens = AppColorTokens.of(context);
    final theme = Theme.of(context);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text('导出格式', style: theme.textTheme.titleSmall),
        const SizedBox(height: 12),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            _buildFormatChip('JSON', ExportFormat.json),
            _buildFormatChip('Legado JSON', ExportFormat.legadoJson),
            _buildFormatChip('TXT', ExportFormat.txt),
          ],
        ),
        const SizedBox(height: 16),
        Text(
          '书源筛选',
          style: theme.textTheme.bodySmall?.copyWith(
            color: tokens.subtitleText,
            fontWeight: FontWeight.w600,
          ),
        ),
        const SizedBox(height: 8),
        _buildGroupFilter(sourceProvider),
        const SizedBox(height: 16),
        const Divider(height: 1),
        const SizedBox(height: 12),
        Text(
          '已选 $selectedCount / ${sources.length} 个书源',
          style: theme.textTheme.titleSmall,
        ),
        Wrap(
          spacing: 8,
          children: [
            TextButton.icon(
              onPressed: sources.isEmpty
                  ? null
                  : () => _toggleVisibleSelection(sources, !allSelected),
              icon: Icon(allSelected ? Icons.deselect : Icons.done_all),
              label: Text(allSelected ? '取消全选' : '全选当前'),
            ),
            if (selectedCount > 0)
              TextButton.icon(
                onPressed: () {
                  setState(() {
                    _selectedSourceUrls.clear();
                  });
                },
                icon: const Icon(Icons.clear, size: 18),
                label: const Text('清空'),
              ),
          ],
        ),
        const SizedBox(height: 8),
        _buildActionBar(provider, sources, selectedCount > 0 && !_isSharing),
      ],
    );
  }

  Widget _buildFormatChip(String label, ExportFormat format) {
    final isSelected = _selectedFormat == format;

    return ChoiceChip(
      selected: isSelected,
      onSelected: (_) {
        setState(() {
          _selectedFormat = format;
        });
      },
      label: Text(label),
    );
  }

  Widget _buildGroupFilter(BookSourceProvider provider) {
    final groups = provider.getAllGroups();
    final labelStyle = Theme.of(context).textTheme.labelLarge!;
    // A shared line box keeps the viewport independent of the group count.
    final labelStrut = StrutStyle.fromTextStyle(
      labelStyle.copyWith(height: 1.5),
      forceStrutHeight: true,
    );
    const chipPadding = EdgeInsets.symmetric(horizontal: 8, vertical: 6);
    final labelPainter = TextPainter(
      text: TextSpan(text: '全部', style: labelStyle),
      textDirection: Directionality.of(context),
      textScaler: MediaQuery.textScalerOf(context),
      strutStyle: labelStrut,
    )..layout();
    final height = (labelPainter.height + chipPadding.vertical + 8)
        .clamp(48.0, double.infinity)
        .ceilToDouble();
    labelPainter.dispose();

    return SizedBox(
      height: height,
      child: ListView.separated(
        primary: false,
        padding: EdgeInsets.zero,
        scrollDirection: Axis.horizontal,
        itemCount: groups.length + 1,
        separatorBuilder: (_, _) => const SizedBox(width: 8),
        itemBuilder: (context, index) {
          final group = index == 0 ? null : groups[index - 1];
          return Center(
            child: FilterChip(
              padding: chipPadding,
              labelPadding: const EdgeInsets.symmetric(horizontal: 4),
              labelStyle: labelStyle,
              label: Text(group ?? '全部', maxLines: 1, strutStyle: labelStrut),
              selected: _selectedGroup == group,
              onSelected: (_) => setState(() {
                _selectedGroup = group;
                _selectedSourceUrls.clear();
              }),
            ),
          );
        },
      ),
    );
  }

  Widget _buildSourceTile(
    BookSource source, {
    required bool isSelected,
    required int totalVisibleCount,
  }) {
    final tokens = AppColorTokens.of(context);
    final theme = Theme.of(context);
    return Material(
      color: Colors.transparent,
      child: InkWell(
        onTap: () =>
            _toggleSourceSelection(source, !isSelected, totalVisibleCount),
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 12),
          child: Row(
            children: [
              const SizedBox(width: 4),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      source.bookSourceName,
                      style: theme.textTheme.titleSmall,
                    ),
                    const SizedBox(height: 4),
                    Text(
                      source.bookSourceUrl,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: tokens.subtitleText,
                      ),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      [
                        if (source.bookSourceGroup?.isNotEmpty == true)
                          source.bookSourceGroup!,
                        source.enabled ? '已启用' : '已停用',
                        '权重 ${source.weight}',
                      ].join(' · '),
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: tokens.subtitleText,
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 8),
              Checkbox.adaptive(
                semanticLabel: '选择 ${source.bookSourceName}',
                value: isSelected,
                onChanged: (value) => _toggleSourceSelection(
                  source,
                  value ?? false,
                  totalVisibleCount,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildEmptyState() {
    final tokens = AppColorTokens.of(context);
    final theme = Theme.of(context);

    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 12, 20, 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text('没有可导出的书源', style: theme.textTheme.titleSmall),
          const SizedBox(height: 4),
          Text(
            '可以先返回书源列表补充或切换筛选分组。',
            style: theme.textTheme.bodySmall?.copyWith(
              color: tokens.subtitleText,
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildActionBar(
    BookSourceImportExportProvider provider,
    List<BookSource> allSources,
    bool hasSelection,
  ) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        FilledButton(
          onPressed: hasSelection
              ? () => _exportToFile(provider, allSources)
              : null,
          style: FilledButton.styleFrom(minimumSize: const Size(0, 48)),
          child: const Text('保存到文件'),
        ),
        Wrap(
          alignment: WrapAlignment.center,
          spacing: 8,
          children: [
            Builder(
              builder: (buttonContext) => TextButton(
                onPressed: hasSelection
                    ? () => _shareExport(buttonContext, provider, allSources)
                    : null,
                child: const Text('分享'),
              ),
            ),
            TextButton(
              onPressed: hasSelection
                  ? () => _copyToClipboard(provider, allSources)
                  : null,
              child: const Text('复制'),
            ),
            TextButton(
              onPressed: hasSelection
                  ? () => _generateQRCode(provider, allSources)
                  : null,
              child: const Text('二维码'),
            ),
          ],
        ),
      ],
    );
  }

  void _toggleVisibleSelection(List<BookSource> sources, bool shouldSelect) {
    setState(() {
      if (shouldSelect) {
        _selectedSourceUrls.addAll(sources.map((s) => s.bookSourceUrl));
      } else {
        _selectedSourceUrls.removeAll(sources.map((s) => s.bookSourceUrl));
      }
    });
  }

  void _toggleSourceSelection(
    BookSource source,
    bool shouldSelect,
    int totalVisibleCount,
  ) {
    setState(() {
      if (shouldSelect) {
        _selectedSourceUrls.add(source.bookSourceUrl);
      } else {
        _selectedSourceUrls.remove(source.bookSourceUrl);
      }

      if (totalVisibleCount == 0) {
        _selectedSourceUrls.clear();
      }
    });
  }

  List<BookSource> _getFilteredSources(BookSourceProvider provider) {
    var sources = provider.sources;

    if (_selectedGroup != null) {
      sources = sources
          .where((source) => source.bookSourceGroup == _selectedGroup)
          .toList();
    }

    return sources;
  }

  List<BookSource> _getSelectedSources(List<BookSource> visibleSources) {
    return visibleSources
        .where((source) => _selectedSourceUrls.contains(source.bookSourceUrl))
        .toList();
  }

  Future<void> _exportToFile(
    BookSourceImportExportProvider provider,
    List<BookSource> allSources,
  ) async {
    final sources = _getSelectedSources(allSources);
    if (sources.isEmpty) {
      return;
    }

    try {
      final result = await provider.exportToFile(sources, _selectedFormat);
      if (mounted) {
        final colorTokens = AppColorTokens.of(context);
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(result.message),
            backgroundColor: result.success
                ? colorTokens.success
                : colorTokens.error,
          ),
        );
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text('导出失败: $e')));
      }
    }
  }

  Future<void> _shareExport(
    BuildContext buttonContext,
    BookSourceImportExportProvider provider,
    List<BookSource> allSources,
  ) async {
    final sources = _getSelectedSources(allSources);
    if (sources.isEmpty || _isSharing) {
      return;
    }

    setState(() => _isSharing = true);
    try {
      final content = await provider.generateExportContent(
        sources,
        _selectedFormat,
      );
      if (!mounted ||
          !buttonContext.mounted ||
          ModalRoute.of(context)?.isCurrent == false) {
        return;
      }
      final shared = await ShareHelper.shareText(
        content,
        context: buttonContext,
      );
      if (!mounted || !shared) return;
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(const SnackBar(content: Text('分享成功')));
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text('分享失败: $e')));
      }
    } finally {
      if (mounted) setState(() => _isSharing = false);
    }
  }

  Future<void> _copyToClipboard(
    BookSourceImportExportProvider provider,
    List<BookSource> allSources,
  ) async {
    final sources = _getSelectedSources(allSources);
    if (sources.isEmpty) {
      return;
    }

    try {
      final content = await provider.generateExportContent(
        sources,
        _selectedFormat,
      );
      await Clipboard.setData(ClipboardData(text: content));

      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: const Text('已复制到剪贴板'),
            backgroundColor: AppColorTokens.of(context).success,
          ),
        );
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text('复制失败: $e')));
      }
    }
  }

  Future<void> _generateQRCode(
    BookSourceImportExportProvider provider,
    List<BookSource> allSources,
  ) async {
    final sources = _getSelectedSources(allSources);
    if (sources.isEmpty) {
      return;
    }

    try {
      final sourceMaps = sources.map((s) => s.toJson()).toList();
      final content = jsonEncode(sourceMaps);

      if (content.length > 4000) {
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
              content: Text(
                '选中的书源(${sources.length}个)内容过多，无法生成二维码。建议选择更少的书源或使用文件导出。',
              ),
              backgroundColor: AppColorTokens.of(context).warning,
              duration: const Duration(seconds: 4),
            ),
          );
        }
        return;
      }

      if (mounted) {
        context.goToQrcodeGenerator(
          content: content,
          title: '书源二维码 (${sources.length}个)',
          type: QRCodeType.bookSource,
        );
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('生成二维码失败: $e'),
            backgroundColor: AppColorTokens.of(context).error,
          ),
        );
      }
    }
  }
}
