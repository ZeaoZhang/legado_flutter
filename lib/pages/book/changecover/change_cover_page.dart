import 'package:flutter/material.dart';
import 'package:legado_ios/widgets/common/confirm_discard.dart';
import 'package:legado_ios/widgets/cover_image_view.dart';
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
          body: SafeArea(
            top: false,
            child: Center(
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 680),
                child: ListView(
                  padding: const EdgeInsets.all(20),
                  children: [
                    _buildCurrentCoverSection(),
                    const SizedBox(height: 24),
                    _buildSourceSelectorSection(),
                    const SizedBox(height: 16),
                    _buildNewCoverSection(),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildCurrentCoverSection() {
    final book = widget.book;
    final custom = book.customCoverUrl?.trim();
    final original = book.coverUrl?.trim();
    final hasCustom = custom != null && custom.isNotEmpty;
    final showOriginal =
        hasCustom &&
        original != null &&
        original.isNotEmpty &&
        custom != original;
    Widget preview(String title, String? url) {
      return SizedBox(
        width: 116,
        child: Column(
          children: [
            CoverImageView(
              coverUrl: url,
              bookName: book.name,
              width: 108,
              height: 144,
            ),
            const SizedBox(height: 8),
            Text(
              title,
              textAlign: TextAlign.center,
              style: Theme.of(context).textTheme.titleSmall,
            ),
          ],
        ),
      );
    }

    return Wrap(
      alignment: WrapAlignment.center,
      spacing: 20,
      runSpacing: 16,
      children: [
        preview('当前封面', hasCustom ? custom : original),
        if (showOriginal) preview('原始封面', original),
      ],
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
