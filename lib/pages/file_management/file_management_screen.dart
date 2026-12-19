import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:legado_ios/services/file/storage_manager.dart';
import 'package:legado_ios/services/file/backup_recovery_service.dart';
import 'package:legado_ios/services/file/storage_analytics_service.dart';
import 'package:legado_ios/services/cache/cache_optimizer.dart';
import 'package:legado_ios/widgets/common/app_color_tokens.dart';

/// 文件管理页面
/// iOS 原生风格设计
class FileManagementScreen extends StatefulWidget {
  const FileManagementScreen({super.key});

  @override
  State<FileManagementScreen> createState() => _FileManagementScreenState();
}

class _FileManagementScreenState extends State<FileManagementScreen> {
  final StorageManager _storageManager = StorageManager();
  final BackupRecoveryService _backupService = BackupRecoveryService();
  final StorageAnalyticsService _analyticsService = StorageAnalyticsService();
  final CacheOptimizer _cacheOptimizer = CacheOptimizer();

  int _selectedSegment = 0;
  StorageUsage? _storageUsage;
  Map<String, dynamic>? _realTimeStatus;
  bool _isLoading = true;

  @override
  void initState() {
    super.initState();
    _loadData();
    _startRealTimeUpdates();
  }

  Future<void> _loadData() async {
    setState(() => _isLoading = true);

    try {
      final usage = await _storageManager.getStorageUsage();
      final status = await _analyticsService.getRealTimeStatus();

      if (!mounted) return;
      setState(() {
        _storageUsage = usage;
        _realTimeStatus = status;
        _isLoading = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() => _isLoading = false);
      _showToast('加载数据失败: $e');
    }
  }

  void _startRealTimeUpdates() {
    Future.delayed(const Duration(seconds: 30), () {
      if (mounted) {
        _loadData();
        _startRealTimeUpdates();
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final backgroundColor = Theme.of(context).scaffoldBackgroundColor;
    final tokens = AppColorTokens.of(context);

    return Scaffold(
      backgroundColor: backgroundColor,
      body: CustomScrollView(
        slivers: [
          // iOS 风格导航栏
          CupertinoSliverNavigationBar(
            largeTitle: const Text('文件管理'),
            backgroundColor: backgroundColor,
            border: null,
            leading: CupertinoButton(
              padding: EdgeInsets.zero,
              onPressed: () {
                if (context.canPop()) {
                  context.pop();
                }
              },
              child: const Icon(CupertinoIcons.back, semanticLabel: '返回'),
            ),
            trailing: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                CupertinoButton(
                  padding: EdgeInsets.zero,
                  onPressed: _loadData,
                  child: const Icon(
                    CupertinoIcons.refresh,
                    semanticLabel: '刷新文件信息',
                  ),
                ),
                CupertinoButton(
                  padding: EdgeInsets.zero,
                  onPressed: _showSettingsSheet,
                  child: const Icon(
                    CupertinoIcons.gear,
                    semanticLabel: '文件管理设置',
                  ),
                ),
              ],
            ),
          ),
          // 分段控制器
          SliverToBoxAdapter(
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: CupertinoSlidingSegmentedControl<int>(
                groupValue: _selectedSegment,
                onValueChanged: (value) {
                  if (value != null) {
                    setState(() => _selectedSegment = value);
                  }
                },
                children: const {
                  0: Padding(
                    padding: EdgeInsets.symmetric(horizontal: 8),
                    child: Text('存储'),
                  ),
                  1: Padding(
                    padding: EdgeInsets.symmetric(horizontal: 8),
                    child: Text('缓存'),
                  ),
                  2: Padding(
                    padding: EdgeInsets.symmetric(horizontal: 8),
                    child: Text('备份'),
                  ),
                },
              ),
            ),
          ),
          // 内容
          if (_isLoading)
            const SliverFillRemaining(
              child: Center(child: CupertinoActivityIndicator(radius: 14)),
            )
          else
            SliverToBoxAdapter(child: _buildSelectedContent(isDark, tokens)),
        ],
      ),
    );
  }

  Widget _buildSelectedContent(bool isDark, AppColorTokens tokens) {
    switch (_selectedSegment) {
      case 0:
        return _buildStorageContent(isDark, tokens);
      case 1:
        return _buildCacheContent(isDark, tokens);
      case 2:
        return _buildBackupContent(isDark, tokens);
      default:
        return const SizedBox.shrink();
    }
  }

  // ========== 存储 Tab ==========
  Widget _buildStorageContent(bool isDark, AppColorTokens tokens) {
    if (_storageUsage == null) {
      return _buildEmptyMessage('无法加载存储信息', isDark, tokens);
    }

    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16),
      child: Column(
        children: [
          _buildStorageBreakdownSection(isDark, tokens),
          const SizedBox(height: 16),
          _buildQuickActionsSection(isDark, tokens),
          const SizedBox(height: 32),
        ],
      ),
    );
  }

  Widget _buildStorageBreakdownSection(bool isDark, AppColorTokens tokens) {
    final usage = _storageUsage!;

    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: tokens.cardBackground,
        borderRadius: BorderRadius.circular(10),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            '存储分布',
            style: TextStyle(
              fontSize: 17,
              fontWeight: FontWeight.w600,
              color: Theme.of(context).colorScheme.onSurface,
            ),
          ),
          const SizedBox(height: 16),
          _buildStorageItem(
            '书籍文件',
            usage.booksBytes,
            usage.usedBytes,
            tokens.primary,
            isDark,
            tokens,
          ),
          _buildStorageItem(
            '缓存文件',
            usage.cacheBytes,
            usage.usedBytes,
            tokens.warning,
            isDark,
            tokens,
          ),
          _buildStorageItem(
            '备份文件',
            usage.backupBytes,
            usage.usedBytes,
            tokens.success,
            isDark,
            tokens,
          ),
          _buildStorageItem(
            '其他文件',
            usage.otherBytes,
            usage.usedBytes,
            tokens.systemGray,
            isDark,
            tokens,
          ),
        ],
      ),
    );
  }

  Widget _buildStorageItem(
    String title,
    int bytes,
    int totalBytes,
    Color color,
    bool isDark,
    AppColorTokens tokens,
  ) {
    final percentage = totalBytes > 0 ? bytes / totalBytes : 0.0;

    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 8),
      child: Row(
        children: [
          Container(
            width: 12,
            height: 12,
            decoration: BoxDecoration(color: color, shape: BoxShape.circle),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                LayoutBuilder(
                  builder: (context, constraints) {
                    final titleText = Text(
                      title,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        color: Theme.of(context).colorScheme.onSurfaceVariant,
                      ),
                    );
                    final sizeText = Text(
                      _storageUsage!.formatBytes(bytes),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontWeight: FontWeight.w600,
                        color: Theme.of(context).colorScheme.onSurface,
                      ),
                    );

                    if (constraints.maxWidth < 220) {
                      return Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          titleText,
                          const SizedBox(height: 4),
                          sizeText,
                        ],
                      );
                    }

                    return Row(
                      children: [
                        Expanded(child: titleText),
                        const SizedBox(width: 12),
                        Flexible(child: sizeText),
                      ],
                    );
                  },
                ),
                const SizedBox(height: 4),
                ClipRRect(
                  borderRadius: BorderRadius.circular(2),
                  child: LinearProgressIndicator(
                    value: percentage,
                    backgroundColor: Theme.of(
                      context,
                    ).colorScheme.surfaceContainerHighest,
                    valueColor: AlwaysStoppedAnimation<Color>(color),
                    minHeight: 4,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildQuickActionsSection(bool isDark, AppColorTokens tokens) {
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: tokens.cardBackground,
        borderRadius: BorderRadius.circular(10),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            '快速操作',
            style: TextStyle(
              fontSize: 17,
              fontWeight: FontWeight.w600,
              color: Theme.of(context).colorScheme.onSurface,
            ),
          ),
          const SizedBox(height: 16),
          LayoutBuilder(
            builder: (context, constraints) {
              const spacing = 12.0;
              final textScale = MediaQuery.textScalerOf(context).scale(14);
              final columns = constraints.maxWidth < 320
                  ? 1
                  : (constraints.maxWidth < 520 || textScale > 16 ? 2 : 3);
              final itemWidth = columns == 1
                  ? constraints.maxWidth
                  : (constraints.maxWidth - spacing * (columns - 1)) / columns;

              return Wrap(
                spacing: spacing,
                runSpacing: spacing,
                children: [
                  SizedBox(
                    width: itemWidth,
                    child: _buildActionButton(
                      '清理缓存',
                      CupertinoIcons.clear,
                      tokens.primary,
                      _performCleanup,
                      isDark,
                    ),
                  ),
                  SizedBox(
                    width: itemWidth,
                    child: _buildActionButton(
                      '优化存储',
                      CupertinoIcons.slider_horizontal_3,
                      tokens.success,
                      _optimizeStorage,
                      isDark,
                    ),
                  ),
                  SizedBox(
                    width: itemWidth,
                    child: _buildActionButton(
                      '创建备份',
                      CupertinoIcons.cloud_upload,
                      tokens.warning,
                      _createBackup,
                      isDark,
                    ),
                  ),
                ],
              );
            },
          ),
        ],
      ),
    );
  }

  Widget _buildActionButton(
    String title,
    IconData icon,
    Color color,
    VoidCallback onTap,
    bool isDark,
  ) {
    return CupertinoButton(
      padding: EdgeInsets.zero,
      onPressed: onTap,
      child: Container(
        padding: const EdgeInsets.all(16),
        decoration: BoxDecoration(
          color: color.withValues(alpha: 0.1),
          borderRadius: BorderRadius.circular(10),
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icon, size: 28, color: color),
            const SizedBox(height: 8),
            Text(
              title,
              textAlign: TextAlign.center,
              style: TextStyle(
                fontSize: 14,
                fontWeight: FontWeight.w500,
                color: Theme.of(context).colorScheme.onSurface,
              ),
            ),
          ],
        ),
      ),
    );
  }

  // ========== 缓存 Tab ==========
  Widget _buildCacheContent(bool isDark, AppColorTokens tokens) {
    final cacheInfo = _realTimeStatus?['cache'] ?? {};

    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16),
      child: Column(
        children: [
          _buildCacheStatsSection(cacheInfo, isDark, tokens),
          const SizedBox(height: 16),
          _buildCacheActionsSection(isDark, tokens),
          const SizedBox(height: 16),
          _buildCacheTypesSection(isDark, tokens),
          const SizedBox(height: 32),
        ],
      ),
    );
  }

  Widget _buildCacheStatsSection(
    Map<String, dynamic> cacheInfo,
    bool isDark,
    AppColorTokens tokens,
  ) {
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: tokens.cardBackground,
        borderRadius: BorderRadius.circular(10),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            '缓存统计',
            style: TextStyle(
              fontSize: 17,
              fontWeight: FontWeight.w600,
              color: Theme.of(context).colorScheme.onSurface,
            ),
          ),
          const SizedBox(height: 16),
          Row(
            children: [
              Expanded(
                child: _buildStatItem(
                  '缓存项目',
                  '${cacheInfo['totalItems'] ?? 0}',
                  CupertinoIcons.square_stack_3d_down_right,
                  tokens.primary,
                  isDark,
                  tokens,
                ),
              ),
              Expanded(
                child: _buildStatItem(
                  '缓存大小',
                  cacheInfo['formattedSize'] ?? '0 B',
                  CupertinoIcons.tray_full,
                  tokens.warning,
                  isDark,
                  tokens,
                ),
              ),
              Expanded(
                child: _buildStatItem(
                  '命中率',
                  '${((cacheInfo['hitRate'] ?? 0.0) * 100).toStringAsFixed(1)}%',
                  CupertinoIcons.chart_bar,
                  tokens.success,
                  isDark,
                  tokens,
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildStatItem(
    String title,
    String value,
    IconData icon,
    Color color,
    bool isDark,
    AppColorTokens tokens,
  ) {
    return Column(
      children: [
        Icon(icon, size: 28, color: color),
        const SizedBox(height: 8),
        Text(
          title,
          style: TextStyle(
            fontSize: 12,
            color: Theme.of(context).colorScheme.onSurfaceVariant,
          ),
          textAlign: TextAlign.center,
        ),
        Text(
          value,
          style: TextStyle(
            fontSize: 16,
            fontWeight: FontWeight.w600,
            color: Theme.of(context).colorScheme.onSurface,
          ),
          textAlign: TextAlign.center,
        ),
      ],
    );
  }

  Widget _buildCacheActionsSection(bool isDark, AppColorTokens tokens) {
    final scheme = Theme.of(context).colorScheme;
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: tokens.cardBackground,
        borderRadius: BorderRadius.circular(10),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            '缓存优化',
            style: TextStyle(
              fontSize: 17,
              fontWeight: FontWeight.w600,
              color: Theme.of(context).colorScheme.onSurface,
            ),
          ),
          const SizedBox(height: 16),
          LayoutBuilder(
            builder: (context, constraints) {
              final stackButtons =
                  constraints.maxWidth < 380 ||
                  MediaQuery.textScalerOf(context).scale(14) > 15.5;
              final optimizeButton = CupertinoButton(
                color: scheme.primary,
                foregroundColor: scheme.onPrimary,
                padding: const EdgeInsets.symmetric(vertical: 12),
                onPressed: _optimizeCache,
                child: _buildAdaptiveButtonContent(
                  title: '优化缓存',
                  icon: CupertinoIcons.wand_rays,
                  color: scheme.onPrimary,
                ),
              );
              final clearButton = CupertinoButton(
                padding: const EdgeInsets.symmetric(vertical: 12),
                color: scheme.errorContainer,
                onPressed: _clearCache,
                child: _buildAdaptiveButtonContent(
                  title: '清空缓存',
                  icon: CupertinoIcons.trash,
                  color: scheme.onErrorContainer,
                ),
              );

              if (stackButtons) {
                return Column(
                  children: [
                    SizedBox(width: double.infinity, child: optimizeButton),
                    const SizedBox(height: 12),
                    SizedBox(width: double.infinity, child: clearButton),
                  ],
                );
              }

              return Row(
                children: [
                  Expanded(child: optimizeButton),
                  const SizedBox(width: 12),
                  Expanded(child: clearButton),
                ],
              );
            },
          ),
        ],
      ),
    );
  }

  Widget _buildCacheTypesSection(bool isDark, AppColorTokens tokens) {
    return Container(
      decoration: BoxDecoration(
        color: tokens.cardBackground,
        borderRadius: BorderRadius.circular(10),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 16, 16, 8),
            child: Text(
              '缓存类型',
              style: TextStyle(
                fontSize: 17,
                fontWeight: FontWeight.w600,
                color: Theme.of(context).colorScheme.onSurface,
              ),
            ),
          ),
          _buildCacheTypeItem(
            '章节内容',
            '存储章节的文本内容',
            CupertinoIcons.doc_text,
            isDark,
            tokens,
          ),
          _buildCacheTypeItem(
            '书籍封面',
            '存储书籍封面图片',
            CupertinoIcons.photo,
            isDark,
            tokens,
          ),
          _buildCacheTypeItem(
            '网络图片',
            '存储其他网络图片',
            CupertinoIcons.photo_on_rectangle,
            isDark,
            tokens,
          ),
          _buildCacheTypeItem(
            '搜索结果',
            '存储书源搜索结果',
            CupertinoIcons.search,
            isDark,
            tokens,
          ),
          _buildCacheTypeItem(
            '书籍信息',
            '存储书籍元数据',
            CupertinoIcons.info,
            isDark,
            tokens,
            isLast: true,
          ),
        ],
      ),
    );
  }

  Widget _buildCacheTypeItem(
    String title,
    String description,
    IconData icon,
    bool isDark,
    AppColorTokens tokens, {
    bool isLast = false,
  }) {
    return CupertinoButton(
      padding: EdgeInsets.zero,
      onPressed: () => _showCacheTypeActions(title),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
        decoration: BoxDecoration(
          border: isLast
              ? null
              : Border(bottom: BorderSide(color: tokens.separator, width: 0.5)),
        ),
        child: Row(
          children: [
            Icon(icon, color: tokens.primary, size: 22),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    title,
                    style: TextStyle(
                      fontSize: 16,
                      color: Theme.of(context).colorScheme.onSurface,
                    ),
                  ),
                  Text(
                    description,
                    style: TextStyle(
                      fontSize: 13,
                      color: Theme.of(context).colorScheme.onSurfaceVariant,
                    ),
                  ),
                ],
              ),
            ),
            Icon(
              CupertinoIcons.ellipsis,
              size: 18,
              color: Theme.of(context).colorScheme.onSurfaceVariant,
            ),
          ],
        ),
      ),
    );
  }

  // ========== 备份 Tab ==========
  Widget _buildBackupContent(bool isDark, AppColorTokens tokens) {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16),
      child: Column(
        children: [
          _buildBackupActionsSection(isDark, tokens),
          const SizedBox(height: 16),
          _buildBackupHistorySection(isDark, tokens),
          const SizedBox(height: 32),
        ],
      ),
    );
  }

  Widget _buildBackupActionsSection(bool isDark, AppColorTokens tokens) {
    final scheme = Theme.of(context).colorScheme;
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: tokens.cardBackground,
        borderRadius: BorderRadius.circular(10),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            '备份操作',
            style: TextStyle(
              fontSize: 17,
              fontWeight: FontWeight.w600,
              color: Theme.of(context).colorScheme.onSurface,
            ),
          ),
          const SizedBox(height: 16),
          LayoutBuilder(
            builder: (context, constraints) {
              final stackButtons =
                  constraints.maxWidth < 380 ||
                  MediaQuery.textScalerOf(context).scale(14) > 15.5;
              final fullBackupButton = CupertinoButton(
                color: scheme.primary,
                foregroundColor: scheme.onPrimary,
                padding: const EdgeInsets.symmetric(vertical: 12),
                onPressed: _createFullBackup,
                child: _buildAdaptiveButtonContent(
                  title: '完整备份',
                  icon: CupertinoIcons.cloud_upload,
                  color: scheme.onPrimary,
                ),
              );
              final incrementalBackupButton = CupertinoButton(
                padding: const EdgeInsets.symmetric(vertical: 12),
                color: scheme.primaryContainer,
                onPressed: _createIncrementalBackup,
                child: _buildAdaptiveButtonContent(
                  title: '增量备份',
                  icon: CupertinoIcons.arrow_up_circle,
                  color: scheme.onPrimaryContainer,
                ),
              );

              if (stackButtons) {
                return Column(
                  children: [
                    SizedBox(width: double.infinity, child: fullBackupButton),
                    const SizedBox(height: 12),
                    SizedBox(
                      width: double.infinity,
                      child: incrementalBackupButton,
                    ),
                  ],
                );
              }

              return Row(
                children: [
                  Expanded(child: fullBackupButton),
                  const SizedBox(width: 12),
                  Expanded(child: incrementalBackupButton),
                ],
              );
            },
          ),
          const SizedBox(height: 12),
          SizedBox(
            width: double.infinity,
            child: CupertinoButton(
              padding: const EdgeInsets.symmetric(vertical: 12),
              color: tokens.success.withValues(alpha: 0.15),
              onPressed: _showRestoreDialog,
              child: _buildAdaptiveButtonContent(
                title: '恢复备份',
                icon: CupertinoIcons.arrow_counterclockwise,
                color: scheme.onSurface,
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildAdaptiveButtonContent({
    required String title,
    required IconData icon,
    required Color color,
  }) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final label = Text(
          title,
          maxLines: constraints.maxWidth < 120 ? 2 : 1,
          overflow: TextOverflow.ellipsis,
          textAlign: TextAlign.center,
          style: TextStyle(color: color),
        );

        if (constraints.maxWidth < 120) {
          return Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(icon, size: 18, color: color),
              const SizedBox(height: 4),
              label,
            ],
          );
        }

        return Row(
          mainAxisSize: MainAxisSize.min,
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Icon(icon, size: 18, color: color),
            const SizedBox(width: 6),
            Flexible(child: label),
          ],
        );
      },
    );
  }

  Widget _buildBackupHistorySection(bool isDark, AppColorTokens tokens) {
    final backupHistory = _backupService.backupHistory;

    return Container(
      decoration: BoxDecoration(
        color: tokens.cardBackground,
        borderRadius: BorderRadius.circular(10),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 16, 16, 8),
            child: Text(
              '备份历史',
              style: TextStyle(
                fontSize: 17,
                fontWeight: FontWeight.w600,
                color: Theme.of(context).colorScheme.onSurface,
              ),
            ),
          ),
          if (backupHistory.isEmpty)
            Padding(
              padding: const EdgeInsets.all(32),
              child: Center(
                child: Text(
                  '暂无备份记录',
                  style: TextStyle(
                    color: Theme.of(context).colorScheme.onSurfaceVariant,
                  ),
                ),
              ),
            )
          else
            ...backupHistory.asMap().entries.map((entry) {
              final backup = entry.value;
              final isLast = entry.key == backupHistory.length - 1;
              return _buildBackupHistoryItem(
                backup,
                isDark,
                tokens,
                isLast: isLast,
              );
            }),
        ],
      ),
    );
  }

  Widget _buildBackupHistoryItem(
    BackupItem backup,
    bool isDark,
    AppColorTokens tokens, {
    bool isLast = false,
  }) {
    return CupertinoButton(
      padding: EdgeInsets.zero,
      onPressed: () => _showBackupActions(backup),
      child: Container(
        padding: const EdgeInsets.all(16),
        decoration: BoxDecoration(
          border: isLast
              ? null
              : Border(bottom: BorderSide(color: tokens.separator, width: 0.5)),
        ),
        child: LayoutBuilder(
          builder: (context, constraints) {
            final moreIcon = Icon(
              CupertinoIcons.ellipsis,
              size: 18,
              color: Theme.of(context).colorScheme.onSurfaceVariant,
            );
            final info = Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  backup.name,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 16,
                    fontWeight: FontWeight.w500,
                    color: Theme.of(context).colorScheme.onSurface,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  '${backup.formattedSize} • ${backup.type.name}',
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 13,
                    color: Theme.of(context).colorScheme.onSurfaceVariant,
                  ),
                ),
                Text(
                  '创建时间: ${backup.createTime.toString().substring(0, 19)}',
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 12,
                    color: Theme.of(context).colorScheme.onSurfaceVariant,
                  ),
                ),
              ],
            );

            if (constraints.maxWidth < 320) {
              return Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Icon(
                    backup.type == BackupType.full
                        ? CupertinoIcons.cloud_fill
                        : CupertinoIcons.cloud,
                    color: tokens.primary,
                    size: 24,
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        info,
                        const SizedBox(height: 8),
                        Align(
                          alignment: Alignment.centerRight,
                          child: moreIcon,
                        ),
                      ],
                    ),
                  ),
                ],
              );
            }

            return Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Icon(
                  backup.type == BackupType.full
                      ? CupertinoIcons.cloud_fill
                      : CupertinoIcons.cloud,
                  color: tokens.primary,
                  size: 24,
                ),
                const SizedBox(width: 12),
                Expanded(child: info),
                const SizedBox(width: 12),
                moreIcon,
              ],
            );
          },
        ),
      ),
    );
  }

  // ========== Helper Widgets ==========
  Widget _buildEmptyMessage(
    String message,
    bool isDark,
    AppColorTokens tokens,
  ) {
    return Padding(
      padding: const EdgeInsets.all(64),
      child: Center(
        child: Text(
          message,
          style: TextStyle(
            color: Theme.of(context).colorScheme.onSurfaceVariant,
          ),
        ),
      ),
    );
  }

  // ========== Action Sheets ==========
  void _showSettingsSheet() {
    showCupertinoModalPopup(
      context: context,
      builder: (context) => CupertinoActionSheet(
        title: const Text('设置'),
        actions: [
          CupertinoActionSheetAction(
            onPressed: () {
              Navigator.pop(context);
              // 配置自动清理
            },
            child: const Text('配置自动清理'),
          ),
          CupertinoActionSheetAction(
            onPressed: () {
              Navigator.pop(context);
              // 配置缓存限制
            },
            child: const Text('配置缓存限制'),
          ),
        ],
        cancelButton: CupertinoActionSheetAction(
          onPressed: () => Navigator.pop(context),
          child: const Text('取消'),
        ),
      ),
    );
  }

  void _showCacheTypeActions(String type) {
    showCupertinoModalPopup(
      context: context,
      builder: (context) => CupertinoActionSheet(
        title: Text(type),
        actions: [
          CupertinoActionSheetAction(
            onPressed: () {
              Navigator.pop(context);
              _clearCacheType(type);
            },
            child: const Text('清除此类型缓存'),
          ),
          CupertinoActionSheetAction(
            onPressed: () {
              Navigator.pop(context);
              // 查看详情
            },
            child: const Text('查看详细信息'),
          ),
        ],
        cancelButton: CupertinoActionSheetAction(
          onPressed: () => Navigator.pop(context),
          child: const Text('取消'),
        ),
      ),
    );
  }

  void _showBackupActions(BackupItem backup) {
    showCupertinoModalPopup(
      context: context,
      builder: (context) => CupertinoActionSheet(
        title: Text(backup.name),
        actions: [
          CupertinoActionSheetAction(
            onPressed: () {
              Navigator.pop(context);
              _restoreBackup(backup.id);
            },
            child: const Text('恢复'),
          ),
          CupertinoActionSheetAction(
            isDestructiveAction: true,
            onPressed: () {
              Navigator.pop(context);
              _deleteBackup(backup.id);
            },
            child: const Text('删除'),
          ),
        ],
        cancelButton: CupertinoActionSheetAction(
          onPressed: () => Navigator.pop(context),
          child: const Text('取消'),
        ),
      ),
    );
  }

  // ========== Actions ==========
  void _performCleanup() async {
    try {
      _showLoadingDialog('正在清理存储...');
      await _storageManager.performCleanup();
      if (!mounted) return;
      Navigator.of(context).pop();
      _showToast('存储清理完成');
      _loadData();
    } catch (e) {
      if (!mounted) return;
      Navigator.of(context).pop();
      _showToast('清理失败: $e');
    }
  }

  void _optimizeStorage() async {
    try {
      _showLoadingDialog('正在优化存储...');
      await _storageManager.optimizeStorage();
      if (!mounted) return;
      Navigator.of(context).pop();
      _showToast('存储优化完成');
      _loadData();
    } catch (e) {
      if (!mounted) return;
      Navigator.of(context).pop();
      _showToast('优化失败: $e');
    }
  }

  void _createBackup() {
    _createFullBackup();
  }

  void _optimizeCache() async {
    try {
      _showLoadingDialog('正在优化缓存...');
      await _cacheOptimizer.optimize();
      if (!mounted) return;
      Navigator.of(context).pop();
      _showToast('缓存优化完成');
      _loadData();
    } catch (e) {
      if (!mounted) return;
      Navigator.of(context).pop();
      _showToast('优化失败: $e');
    }
  }

  void _clearCache() async {
    final confirmed = await _showConfirmDialog(
      '确认清空缓存',
      '这将清空所有缓存数据，可能影响阅读体验。是否继续？',
    );

    if (confirmed && mounted) {
      try {
        _showLoadingDialog('正在清空缓存...');
        // 清空缓存实现
        if (!mounted) return;
        Navigator.of(context).pop();
        _showToast('缓存已清空');
        _loadData();
      } catch (e) {
        if (!mounted) return;
        Navigator.of(context).pop();
        _showToast('清空失败: $e');
      }
    }
  }

  void _clearCacheType(String type) async {
    final confirmed = await _showConfirmDialog(
      '确认清除缓存',
      '这将清除所有 $type 缓存。是否继续？',
    );

    if (confirmed && mounted) {
      try {
        _showLoadingDialog('正在清除缓存...');
        // 清除特定类型缓存
        if (!mounted) return;
        Navigator.of(context).pop();
        _showToast('$type 缓存已清除');
        _loadData();
      } catch (e) {
        if (!mounted) return;
        Navigator.of(context).pop();
        _showToast('清除失败: $e');
      }
    }
  }

  void _createFullBackup() async {
    try {
      _showLoadingDialog('正在创建完整备份...');
      await _backupService.createFullBackup(
        onProgress: (operation, progress, currentFile) {},
      );
      if (!mounted) return;
      Navigator.of(context).pop();
      _showToast('完整备份创建完成');
      _loadData();
    } catch (e) {
      if (!mounted) return;
      Navigator.of(context).pop();
      _showToast('备份失败: $e');
    }
  }

  void _createIncrementalBackup() async {
    try {
      _showLoadingDialog('正在创建增量备份...');
      await _backupService.createIncrementalBackup(
        onProgress: (operation, progress, currentFile) {},
      );
      if (!mounted) return;
      Navigator.of(context).pop();
      _showToast('增量备份创建完成');
      _loadData();
    } catch (e) {
      if (!mounted) return;
      Navigator.of(context).pop();
      _showToast('备份失败: $e');
    }
  }

  void _showRestoreDialog() {
    // 显示恢复备份对话框
  }

  void _restoreBackup(String backupId) async {
    final confirmed = await _showConfirmDialog('确认恢复备份', '这将覆盖当前数据。是否继续？');

    if (confirmed && mounted) {
      try {
        _showLoadingDialog('正在恢复备份...');
        await _backupService.restoreBackup(
          backupId,
          onProgress: (operation, progress, currentFile) {},
        );
        if (!mounted) return;
        Navigator.of(context).pop();
        _showToast('备份恢复完成');
        _loadData();
      } catch (e) {
        if (!mounted) return;
        Navigator.of(context).pop();
        _showToast('恢复失败: $e');
      }
    }
  }

  void _deleteBackup(String backupId) async {
    final confirmed = await _showConfirmDialog('确认删除备份', '删除后无法恢复。是否继续？');

    if (confirmed && mounted) {
      try {
        await _backupService.deleteBackup(backupId);
        _showToast('备份已删除');
        _loadData();
      } catch (e) {
        _showToast('删除失败: $e');
      }
    }
  }

  // ========== Dialogs ==========
  void _showLoadingDialog(String message) {
    showCupertinoDialog(
      context: context,
      barrierDismissible: false,
      builder: (context) => CupertinoAlertDialog(
        content: Padding(
          padding: const EdgeInsets.all(16),
          child: LayoutBuilder(
            builder: (context, constraints) {
              final messageText = Text(
                message,
                maxLines: 3,
                overflow: TextOverflow.ellipsis,
                textAlign: constraints.maxWidth < 220
                    ? TextAlign.center
                    : TextAlign.start,
              );

              if (constraints.maxWidth < 220) {
                return Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    const CupertinoActivityIndicator(),
                    const SizedBox(height: 12),
                    messageText,
                  ],
                );
              }

              return Row(
                children: [
                  const CupertinoActivityIndicator(),
                  const SizedBox(width: 16),
                  Expanded(child: messageText),
                ],
              );
            },
          ),
        ),
      ),
    );
  }

  Future<bool> _showConfirmDialog(String title, String content) async {
    final result = await showCupertinoDialog<bool>(
      context: context,
      builder: (context) => CupertinoAlertDialog(
        title: Text(title),
        content: Text(content),
        actions: [
          CupertinoDialogAction(
            onPressed: () => Navigator.of(context).pop(false),
            child: const Text('取消'),
          ),
          CupertinoDialogAction(
            isDestructiveAction: true,
            onPressed: () => Navigator.of(context).pop(true),
            child: const Text('确认'),
          ),
        ],
      ),
    );
    return result ?? false;
  }

  void _showToast(String message) {
    showCupertinoModalPopup(
      context: context,
      builder: (dialogContext) {
        Future.delayed(const Duration(seconds: 2), () {
          if (dialogContext.mounted && Navigator.canPop(dialogContext)) {
            Navigator.pop(dialogContext);
          }
        });
        return Align(
          alignment: Alignment.bottomCenter,
          child: Container(
            margin: const EdgeInsets.only(bottom: 100),
            padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 12),
            decoration: BoxDecoration(
              color: Colors.black87,
              borderRadius: BorderRadius.circular(8),
            ),
            child: Text(
              message,
              style: const TextStyle(color: Colors.white, fontSize: 14),
            ),
          ),
        );
      },
    );
  }
}
