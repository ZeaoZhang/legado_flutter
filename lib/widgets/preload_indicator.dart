import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'package:legado_ios/models/preload_task.dart';
import 'package:legado_ios/providers/preload_provider.dart';
import 'package:legado_ios/widgets/common/app_color_tokens.dart';

/// 预加载指示器
/// 在阅读器中显示预加载状态
class PreloadIndicator extends StatelessWidget {
  const PreloadIndicator({super.key, this.bookUrl, this.compact = false});

  final String? bookUrl;
  final bool compact;

  @override
  Widget build(BuildContext context) {
    return Consumer<PreloadProvider>(
      builder: (BuildContext context, PreloadProvider provider, Widget? child) {
        if (!provider.isEnabled) {
          return const SizedBox.shrink();
        }

        final List<PreloadTask> tasks = bookUrl != null
            ? provider.getBookTasks(bookUrl!)
            : provider.tasks;

        final List<PreloadTask> runningTasks = tasks
            .where((PreloadTask t) => t.status == PreloadTaskStatus.inProgress)
            .toList();

        if (runningTasks.isEmpty) {
          return const SizedBox.shrink();
        }

        if (compact) {
          return _buildCompactIndicator(runningTasks);
        } else {
          return _buildFullIndicator(runningTasks);
        }
      },
    );
  }

  Widget _buildCompactIndicator(List<PreloadTask> tasks) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
      decoration: BoxDecoration(
        color: Colors.black54,
        borderRadius: BorderRadius.circular(12),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: <Widget>[
          const SizedBox(
            width: 12,
            height: 12,
            child: CircularProgressIndicator(
              strokeWidth: 2,
              valueColor: AlwaysStoppedAnimation<Color>(Colors.white),
            ),
          ),
          const SizedBox(width: 6),
          Text(
            '${tasks.length}',
            style: const TextStyle(color: Colors.white, fontSize: 12),
          ),
        ],
      ),
    );
  }

  Widget _buildFullIndicator(List<PreloadTask> tasks) {
    return Container(
      margin: const EdgeInsets.all(8),
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: Colors.black87,
        borderRadius: BorderRadius.circular(8),
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          LayoutBuilder(
            builder: (context, constraints) {
              final progressIcon = const SizedBox(
                width: 16,
                height: 16,
                child: CircularProgressIndicator(
                  strokeWidth: 2,
                  valueColor: AlwaysStoppedAnimation<Color>(Colors.white),
                ),
              );
              final title = Text(
                '正在预加载 ${tasks.length} 个章节',
                style: const TextStyle(
                  color: Colors.white,
                  fontSize: 14,
                  fontWeight: FontWeight.bold,
                ),
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
              );

              if (constraints.maxWidth < 220) {
                return Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    progressIcon,
                    const SizedBox(height: 8),
                    title,
                  ],
                );
              }

              return Row(
                children: <Widget>[
                  progressIcon,
                  const SizedBox(width: 8),
                  Expanded(child: title),
                ],
              );
            },
          ),
          const SizedBox(height: 8),
          ...tasks.take(3).map((PreloadTask task) => _buildTaskItem(task)),
          if (tasks.length > 3)
            Padding(
              padding: const EdgeInsets.only(top: 4),
              child: Text(
                '还有 ${tasks.length - 3} 个任务...',
                style: const TextStyle(color: Colors.white70, fontSize: 12),
              ),
            ),
        ],
      ),
    );
  }

  Widget _buildTaskItem(PreloadTask task) {
    return Builder(
      builder: (context) {
        final primaryColor = Theme.of(context).colorScheme.primary;
        return Padding(
          padding: const EdgeInsets.only(top: 4),
          child: LayoutBuilder(
            builder: (context, constraints) {
              final title = Text(
                task.chapterTitle,
                style: const TextStyle(color: Colors.white70, fontSize: 12),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              );
              final progress = SizedBox(
                width: constraints.maxWidth < 220 ? double.infinity : 40,
                child: LinearProgressIndicator(
                  value: task.progress,
                  backgroundColor: Colors.white24,
                  valueColor: AlwaysStoppedAnimation<Color>(primaryColor),
                ),
              );

              if (constraints.maxWidth < 220) {
                return Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    title,
                    const SizedBox(height: 6),
                    progress,
                  ],
                );
              }

              return Row(
                children: <Widget>[
                  Expanded(child: title),
                  const SizedBox(width: 8),
                  progress,
                ],
              );
            },
          ),
        );
      },
    );
  }
}

/// 预加载统计卡片
/// 显示详细的预加载统计信息
class PreloadStatisticsCard extends StatelessWidget {
  const PreloadStatisticsCard({super.key});

  @override
  Widget build(BuildContext context) {
    return Consumer<PreloadProvider>(
      builder: (BuildContext context, PreloadProvider provider, Widget? child) {
        final PreloadStatistics stats = provider.statistics;

        return Card(
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                const Text(
                  '预加载统计',
                  style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold),
                ),
                const SizedBox(height: 16),
                _buildProgressBar(
                  '总体进度',
                  stats.overallProgress,
                  '${(stats.overallProgress * 100).toStringAsFixed(1)}%',
                ),
                const SizedBox(height: 12),
                _buildStatGrid(stats, provider),
                const SizedBox(height: 12),
                Text(
                  provider.getStatusSummary(),
                  style: const TextStyle(color: Colors.grey, fontSize: 12),
                ),
              ],
            ),
          ),
        );
      },
    );
  }

  Widget _buildProgressBar(String label, double progress, String value) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: <Widget>[
        LayoutBuilder(
          builder: (context, constraints) {
            final labelText = Text(
              label,
              style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w500),
            );
            final valueText = Text(
              value,
              style: const TextStyle(fontSize: 14, color: Colors.grey),
            );

            if (constraints.maxWidth < 220) {
              return Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: <Widget>[
                  labelText,
                  const SizedBox(height: 4),
                  valueText,
                ],
              );
            }

            return Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: <Widget>[labelText, valueText],
            );
          },
        ),
        const SizedBox(height: 4),
        LinearProgressIndicator(
          value: progress,
          backgroundColor: Colors.grey[300],
        ),
      ],
    );
  }

  Widget _buildStatGrid(PreloadStatistics stats, PreloadProvider provider) {
    return Builder(
      builder: (context) {
        final primaryColor = Theme.of(context).colorScheme.primary;
        final colorTokens = AppColorTokens.of(context);
        final items = [
          _buildStatItem(
            '已完成',
            stats.completedTasks.toString(),
            colorTokens.success,
          ),
          _buildStatItem('失败', stats.failedTasks.toString(), colorTokens.error),
          _buildStatItem(
            '总大小',
            provider.getFormattedMemoryUsage(),
            primaryColor,
          ),
        ];

        return LayoutBuilder(
          builder: (context, constraints) {
            if (constraints.maxWidth < 360) {
              final itemWidth = (constraints.maxWidth - 12) / 2;
              return Wrap(
                spacing: 12,
                runSpacing: 12,
                children: items
                    .map((item) => SizedBox(width: itemWidth, child: item))
                    .toList(),
              );
            }

            return Row(
              children: <Widget>[
                for (final item in items) Expanded(child: item),
              ],
            );
          },
        );
      },
    );
  }

  Widget _buildStatItem(String label, String value, Color color) {
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: <Widget>[
        Text(
          value,
          style: TextStyle(
            fontSize: 20,
            fontWeight: FontWeight.bold,
            color: color,
          ),
        ),
        const SizedBox(height: 4),
        Text(
          label,
          style: const TextStyle(fontSize: 12, color: Colors.grey),
          textAlign: TextAlign.center,
        ),
      ],
    );
  }
}

/// 预加载任务列表
/// 显示所有预加载任务的详细列表
class PreloadTaskList extends StatelessWidget {
  const PreloadTaskList({super.key, this.bookUrl});

  final String? bookUrl;

  @override
  Widget build(BuildContext context) {
    return Consumer<PreloadProvider>(
      builder: (BuildContext context, PreloadProvider provider, Widget? child) {
        final List<PreloadTask> tasks = bookUrl != null
            ? provider.getBookTasks(bookUrl!)
            : provider.tasks;

        if (tasks.isEmpty) {
          return const Center(
            child: Padding(
              padding: EdgeInsets.all(32),
              child: Text('暂无预加载任务', style: TextStyle(color: Colors.grey)),
            ),
          );
        }

        return ListView.builder(
          itemCount: tasks.length,
          itemBuilder: (BuildContext context, int index) {
            final PreloadTask task = tasks[index];
            return _buildTaskListItem(context, task);
          },
        );
      },
    );
  }

  Widget _buildTaskListItem(BuildContext context, PreloadTask task) {
    final colorTokens = AppColorTokens.of(context);
    return ListTile(
      leading: _buildStatusIcon(context, task.status),
      title: LayoutBuilder(
        builder: (context, constraints) {
          final taskInfo = _buildTaskInfo(task);
          final title = Text(
            task.chapterTitle,
            maxLines: constraints.maxWidth < 220 ? 2 : 1,
            overflow: TextOverflow.ellipsis,
          );

          if (taskInfo == null) {
            return title;
          }

          if (constraints.maxWidth < 260) {
            return Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[title, const SizedBox(height: 4), taskInfo],
            );
          }

          return Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              Expanded(child: title),
              const SizedBox(width: 8),
              Flexible(child: taskInfo),
            ],
          );
        },
      ),
      subtitle: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Text(
            '章节 ${task.chapterIndex}',
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
          ),
          if (task.status == PreloadTaskStatus.inProgress)
            Padding(
              padding: const EdgeInsets.only(top: 4),
              child: LinearProgressIndicator(value: task.progress),
            ),
          if (task.status == PreloadTaskStatus.failed &&
              task.errorMessage != null)
            Padding(
              padding: const EdgeInsets.only(top: 4),
              child: Text(
                task.errorMessage!,
                style: TextStyle(color: colorTokens.error, fontSize: 12),
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
              ),
            ),
        ],
      ),
      isThreeLine:
          task.status == PreloadTaskStatus.inProgress ||
          (task.status == PreloadTaskStatus.failed &&
              task.errorMessage != null),
    );
  }

  Widget _buildStatusIcon(BuildContext context, PreloadTaskStatus status) {
    final colorTokens = AppColorTokens.of(context);
    switch (status) {
      case PreloadTaskStatus.pending:
        return const Icon(Icons.schedule, color: Colors.grey);
      case PreloadTaskStatus.inProgress:
        return const SizedBox(
          width: 24,
          height: 24,
          child: CircularProgressIndicator(strokeWidth: 2),
        );
      case PreloadTaskStatus.completed:
        return Icon(Icons.check_circle, color: colorTokens.success);
      case PreloadTaskStatus.failed:
        return Icon(Icons.error, color: colorTokens.error);
      case PreloadTaskStatus.canceled:
        return Icon(Icons.cancel, color: colorTokens.warning);
    }
  }

  Widget? _buildTaskInfo(PreloadTask task) {
    if (task.status == PreloadTaskStatus.completed) {
      final String size = _formatBytes(task.contentSize);
      return Text(
        size,
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: const TextStyle(fontSize: 12, color: Colors.grey),
      );
    }

    if (task.status == PreloadTaskStatus.failed) {
      return Text(
        '重试 ${task.retryCount}',
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: const TextStyle(fontSize: 12, color: Colors.grey),
      );
    }

    return null;
  }

  String _formatBytes(int bytes) {
    if (bytes < 1024) {
      return '$bytes B';
    } else if (bytes < 1024 * 1024) {
      return '${(bytes / 1024).toStringAsFixed(1)} KB';
    } else {
      return '${(bytes / (1024 * 1024)).toStringAsFixed(1)} MB';
    }
  }
}
