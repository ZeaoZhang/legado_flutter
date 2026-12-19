import 'package:flutter/material.dart';
import 'package:legado_ios/widgets/common/confirm_discard.dart';
import 'package:provider/provider.dart';
import 'package:legado_ios/models/book.dart';
import 'package:legado_ios/providers/change_cover_provider.dart';
import 'package:legado_ios/pages/book/changecover/widgets/cover_preview.dart';
import 'package:legado_ios/pages/book/changecover/widgets/cover_source_selector.dart';
import 'package:legado_ios/pages/book/changecover/widgets/cover_url_input.dart';

/// 更换封面页面
/// 支持从相册选择、网络搜索、自定义URL三种方式更换书籍封面
class ChangeCoverPage extends StatefulWidget {
  final Book book;

  const ChangeCoverPage({super.key, required this.book});

  @override
  State<ChangeCoverPage> createState() => _ChangeCoverPageState();
}

class _ChangeCoverPageState extends State<ChangeCoverPage> {
  late ChangeCoverProvider _provider;

  @override
  void initState() {
    super.initState();
    _provider = ChangeCoverProvider(widget.book);
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);

    return ChangeNotifierProvider.value(
      value: _provider,
      child: ListenableBuilder(
        listenable: _provider,
        builder: (context, child) => PopScope(
          canPop:
              !_provider.canSave && (_provider.newCoverUrl?.isEmpty ?? true),
          onPopInvokedWithResult: (didPop, result) async {
            if (didPop) return;
            await confirmDiscardAndPop(context, '尚未保存的新封面将不会生效。');
          },
          child: child!,
        ),
        child: Scaffold(
          appBar: AppBar(
            title: const Text('更换封面'),
            actions: [
              Consumer<ChangeCoverProvider>(
                builder: (context, provider, child) {
                  return TextButton(
                    onPressed: provider.canSave
                        ? () => _saveCover(provider)
                        : null,
                    child: Text(
                      '保存',
                      style: TextStyle(
                        color: theme.colorScheme.primary.withValues(
                          alpha: provider.canSave ? 1 : 0.45,
                        ),
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  );
                },
              ),
            ],
          ),
          body: SingleChildScrollView(
            padding: const EdgeInsets.all(16.0),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                // 当前封面显示区
                _buildCurrentCoverSection(),
                const SizedBox(height: 24),

                // 封面来源选择区
                _buildSourceSelectorSection(),
                const SizedBox(height: 24),

                // 新封面预览区
                _buildNewCoverSection(),
              ],
            ),
          ),
        ),
      ),
    );
  }

  /// 构建当前封面显示区域
  Widget _buildCurrentCoverSection() {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const Text(
          '当前封面',
          style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold),
        ),
        const SizedBox(height: 12),
        LayoutBuilder(
          builder: (context, constraints) {
            final originalCover = _buildCoverCard(
              title: '原始封面',
              coverUrl: widget.book.coverUrl,
            );
            final customCover = _buildCoverCard(
              title: '自定义封面',
              coverUrl: widget.book.customCoverUrl,
              showDefault: true,
            );

            if (constraints.maxWidth < 360) {
              return Column(
                children: [
                  originalCover,
                  const SizedBox(height: 12),
                  customCover,
                ],
              );
            }

            return Row(
              children: [
                Expanded(child: originalCover),
                const SizedBox(width: 12),
                Expanded(child: customCover),
              ],
            );
          },
        ),
      ],
    );
  }

  /// 构建封面卡片
  Widget _buildCoverCard({
    required String title,
    String? coverUrl,
    bool showDefault = false,
  }) {
    return Column(
      children: [
        Text(
          title,
          style: TextStyle(
            fontSize: 12,
            color: Theme.of(context).colorScheme.onSurfaceVariant,
          ),
        ),
        const SizedBox(height: 8),
        LayoutBuilder(
          builder: (context, constraints) {
            final previewHeight = (constraints.maxWidth * 1.35).clamp(
              140.0,
              220.0,
            );

            return SizedBox(
              height: previewHeight,
              child: Container(
                decoration: BoxDecoration(
                  color: Theme.of(context).colorScheme.surfaceContainerHighest,
                  borderRadius: BorderRadius.circular(8),
                  border: Border.all(
                    color: Theme.of(context).colorScheme.outlineVariant,
                  ),
                ),
                child: coverUrl != null && coverUrl.isNotEmpty
                    ? ClipRRect(
                        borderRadius: BorderRadius.circular(8),
                        child: Image.network(
                          coverUrl,
                          fit: BoxFit.cover,
                          errorBuilder: (context, error, stackTrace) {
                            return _buildPlaceholder(
                              showDefault ? '无自定义封面' : '加载失败',
                            );
                          },
                        ),
                      )
                    : _buildPlaceholder(showDefault ? '无自定义封面' : '无封面'),
              ),
            );
          },
        ),
      ],
    );
  }

  /// 构建占位符
  Widget _buildPlaceholder(String text) {
    return Center(
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          Icon(
            Icons.image_outlined,
            size: 48,
            color: Theme.of(context).colorScheme.onSurfaceVariant,
          ),
          const SizedBox(height: 8),
          Text(
            text,
            textAlign: TextAlign.center,
            style: TextStyle(
              fontSize: 12,
              color: Theme.of(context).colorScheme.onSurfaceVariant,
            ),
          ),
        ],
      ),
    );
  }

  /// 构建封面来源选择区域
  Widget _buildSourceSelectorSection() {
    return const Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          '选择新封面',
          style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold),
        ),
        SizedBox(height: 12),
        CoverSourceSelector(),
      ],
    );
  }

  /// 构建新封面预览区域
  Widget _buildNewCoverSection() {
    return Consumer<ChangeCoverProvider>(
      builder: (context, provider, child) {
        if (provider.currentSource == CoverSource.customUrl) {
          return const CoverUrlInput();
        }

        if (provider.newCoverUrl != null) {
          return const Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                '新封面预览',
                style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold),
              ),
              SizedBox(height: 12),
              CoverPreview(),
            ],
          );
        }

        return const SizedBox.shrink();
      },
    );
  }

  /// 保存封面
  Future<void> _saveCover(ChangeCoverProvider provider) async {
    final success = await provider.saveCover();

    if (!mounted) return;

    if (success) {
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(const SnackBar(content: Text('封面更新成功')));
      Navigator.of(context).pop(true); // 返回 true 表示已保存
    } else {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(provider.errorMessage ?? '保存失败'),
          backgroundColor: Colors.red,
        ),
      );
    }
  }

  @override
  void dispose() {
    _provider.dispose();
    super.dispose();
  }
}
