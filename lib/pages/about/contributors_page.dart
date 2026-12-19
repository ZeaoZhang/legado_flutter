import 'package:flutter/material.dart';
import 'package:dio/dio.dart';
import 'package:cached_network_image/cached_network_image.dart';
import 'package:url_launcher/url_launcher.dart';

/// Page displaying project contributors from GitHub
class ContributorsPage extends StatefulWidget {
  const ContributorsPage({super.key, Dio? dio}) : _dio = dio;

  final Dio? _dio;

  @override
  State<ContributorsPage> createState() => _ContributorsPageState();
}

class _ContributorsPageState extends State<ContributorsPage> {
  late final Dio _dio = widget._dio ?? Dio();
  List<Contributor> _contributors = [];
  bool _isLoading = true;
  String? _errorMessage;

  @override
  void initState() {
    super.initState();
    _loadContributors();
  }

  Future<void> _loadContributors() async {
    setState(() {
      _isLoading = true;
      _errorMessage = null;
    });

    try {
      // Fetch contributors from GitHub API
      final response = await _dio.get(
        'https://api.github.com/repos/gedoor/legado/contributors',
        queryParameters: {'per_page': 100},
      );

      if (response.statusCode == 200) {
        final List<dynamic> data = response.data;
        final contributors = data
            .map((json) => Contributor.fromJson(json))
            .toList();

        if (mounted) {
          setState(() {
            _contributors = contributors;
            _isLoading = false;
          });
        }
      }
    } catch (e) {
      if (mounted) {
        setState(() {
          _errorMessage = '加载贡献者列表失败: $e';
          _isLoading = false;
        });
      }
    }
  }

  Future<void> _launchUrl(String urlString) async {
    final url = Uri.parse(urlString);
    if (await canLaunchUrl(url)) {
      await launchUrl(url, mode: LaunchMode.externalApplication);
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;

    return Scaffold(
      appBar: AppBar(
        title: const Text('上游贡献者'),
        actions: [
          IconButton(
            icon: const Icon(Icons.refresh),
            onPressed: _loadContributors,
            tooltip: '刷新',
          ),
        ],
      ),
      body: _buildBody(theme, colorScheme),
    );
  }

  Widget _buildBody(ThemeData theme, ColorScheme colorScheme) {
    if (_isLoading) {
      return const Center(
        child: SingleChildScrollView(
          padding: EdgeInsets.symmetric(vertical: 16),
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              CircularProgressIndicator(),
              SizedBox(height: 16),
              Text('加载贡献者列表中...'),
            ],
          ),
        ),
      );
    }

    if (_errorMessage != null) {
      return Center(
        child: SingleChildScrollView(
          padding: const EdgeInsets.symmetric(vertical: 16),
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Icon(Icons.error_outline, size: 64, color: colorScheme.error),
              const SizedBox(height: 16),
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 32),
                child: Text(
                  _errorMessage!,
                  style: theme.textTheme.bodyMedium?.copyWith(
                    color: colorScheme.onSurfaceVariant,
                  ),
                  textAlign: TextAlign.center,
                ),
              ),
              const SizedBox(height: 24),
              FilledButton.icon(
                onPressed: _loadContributors,
                icon: const Icon(Icons.refresh),
                label: const Text('重试'),
              ),
            ],
          ),
        ),
      );
    }

    if (_contributors.isEmpty) {
      return Center(
        child: SingleChildScrollView(
          padding: const EdgeInsets.symmetric(vertical: 16),
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Icon(
                Icons.people_outline,
                size: 64,
                color: colorScheme.onSurfaceVariant,
              ),
              const SizedBox(height: 16),
              Text(
                '暂无贡献者数据',
                style: theme.textTheme.bodyLarge?.copyWith(
                  color: colorScheme.onSurfaceVariant,
                ),
              ),
            ],
          ),
        ),
      );
    }

    return CustomScrollView(
      slivers: [
        // Header with stats
        SliverToBoxAdapter(
          child: Container(
            padding: const EdgeInsets.all(24),
            child: Column(
              children: [
                Icon(Icons.people, size: 64, color: colorScheme.primary),
                const SizedBox(height: 16),
                Text(
                  '感谢所有贡献者',
                  style: theme.textTheme.headlineSmall?.copyWith(
                    fontWeight: FontWeight.bold,
                  ),
                ),
                const SizedBox(height: 8),
                Text(
                  '共 ${_contributors.length} 位贡献者为项目做出了贡献',
                  style: theme.textTheme.bodyMedium?.copyWith(
                    color: colorScheme.onSurfaceVariant,
                  ),
                ),
                const SizedBox(height: 16),
                Wrap(
                  spacing: 16,
                  runSpacing: 8,
                  alignment: WrapAlignment.center,
                  children: [
                    _buildStatChip(
                      theme,
                      colorScheme,
                      Icons.code,
                      '${_getTotalContributions()} 次提交',
                    ),
                    _buildStatChip(
                      theme,
                      colorScheme,
                      Icons.star,
                      '顶级贡献者 ${_contributors.take(3).length}',
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),

        SliverPadding(
          padding: const EdgeInsets.all(16),
          sliver: SliverLayoutBuilder(
            builder: (context, constraints) {
              final columns =
                  (constraints.crossAxisExtent /
                          (MediaQuery.textScalerOf(context).scale(14) * 13))
                      .floor()
                      .clamp(1, 5)
                      .toInt();
              return SliverList.builder(
                itemCount: (_contributors.length / columns).ceil(),
                itemBuilder: (context, row) => Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    for (
                      var index = row * columns;
                      index < (row + 1) * columns;
                      index++
                    )
                      Expanded(
                        child: index < _contributors.length
                            ? _buildContributorCard(
                                theme,
                                colorScheme,
                                _contributors[index],
                                index,
                              )
                            : const SizedBox.shrink(),
                      ),
                  ],
                ),
              );
            },
          ),
        ),

        // Footer
        SliverToBoxAdapter(
          child: Padding(
            padding: const EdgeInsets.all(32),
            child: Column(
              children: [
                Text(
                  '想要加入我们吗?',
                  style: theme.textTheme.titleMedium?.copyWith(
                    fontWeight: FontWeight.bold,
                  ),
                ),
                const SizedBox(height: 8),
                Text(
                  '欢迎为上游阅读 Legado 项目贡献代码和建议',
                  style: theme.textTheme.bodyMedium?.copyWith(
                    color: colorScheme.onSurfaceVariant,
                  ),
                ),
                const SizedBox(height: 16),
                FilledButton.icon(
                  onPressed: () =>
                      _launchUrl('https://github.com/gedoor/legado'),
                  icon: const Icon(Icons.code),
                  label: const Text('访问 GitHub'),
                ),
              ],
            ),
          ),
        ),
      ],
    );
  }

  Widget _buildStatChip(
    ThemeData theme,
    ColorScheme colorScheme,
    IconData icon,
    String label,
  ) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
      decoration: BoxDecoration(
        color: colorScheme.secondaryContainer,
        borderRadius: BorderRadius.circular(16),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 16, color: colorScheme.onSecondaryContainer),
          const SizedBox(width: 6),
          Text(
            label,
            style: theme.textTheme.bodySmall?.copyWith(
              color: colorScheme.onSecondaryContainer,
              fontWeight: FontWeight.bold,
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildContributorCard(
    ThemeData theme,
    ColorScheme colorScheme,
    Contributor contributor,
    int index,
  ) {
    // Determine if this is a top contributor (top 3)
    final isTopContributor = index < 3;

    return Card(
      elevation: isTopContributor ? 4 : 1,
      child: InkWell(
        onTap: () => _launchUrl(contributor.profileUrl),
        borderRadius: BorderRadius.circular(12),
        child: Container(
          padding: const EdgeInsets.all(16),
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              // Badge for top contributors
              if (isTopContributor)
                Container(
                  margin: const EdgeInsets.only(bottom: 8),
                  child: Icon(
                    index == 0
                        ? Icons.emoji_events
                        : index == 1
                        ? Icons.military_tech
                        : Icons.workspace_premium,
                    color: index == 0
                        ? Colors.amber
                        : index == 1
                        ? Colors.grey[400]
                        : Colors.brown[300],
                    size: 20,
                  ),
                ),
              // Avatar
              Hero(
                tag: 'contributor_${contributor.login}',
                child: Container(
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    border: Border.all(
                      color: isTopContributor
                          ? colorScheme.primary
                          : Colors.transparent,
                      width: 2,
                    ),
                  ),
                  child: ClipOval(
                    child: CachedNetworkImage(
                      imageUrl: contributor.avatarUrl,
                      width: 72,
                      height: 72,
                      fit: BoxFit.cover,
                      placeholder: (context, url) => Container(
                        width: 72,
                        height: 72,
                        color: colorScheme.surfaceContainerHighest,
                        child: const Center(
                          child: CircularProgressIndicator(strokeWidth: 2),
                        ),
                      ),
                      errorWidget: (context, url, error) => Container(
                        width: 72,
                        height: 72,
                        color: colorScheme.surfaceContainerHighest,
                        child: Icon(
                          Icons.person,
                          size: 36,
                          color: colorScheme.onSurfaceVariant,
                        ),
                      ),
                    ),
                  ),
                ),
              ),
              const SizedBox(height: 12),
              // Username
              Text(
                contributor.login,
                style: theme.textTheme.titleSmall?.copyWith(
                  fontWeight: FontWeight.bold,
                ),
                textAlign: TextAlign.center,
              ),
              const SizedBox(height: 4),
              // Contributions count
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                decoration: BoxDecoration(
                  color: colorScheme.primaryContainer,
                  borderRadius: BorderRadius.circular(12),
                ),
                child: Text(
                  '${contributor.contributions} 次提交',
                  style: theme.textTheme.labelSmall?.copyWith(
                    color: colorScheme.onPrimaryContainer,
                    fontWeight: FontWeight.bold,
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  int _getTotalContributions() {
    return _contributors.fold(
      0,
      (sum, contributor) => sum + contributor.contributions,
    );
  }
}

/// Contributor model
class Contributor {
  final String login;
  final String avatarUrl;
  final String profileUrl;
  final int contributions;

  Contributor({
    required this.login,
    required this.avatarUrl,
    required this.profileUrl,
    required this.contributions,
  });

  factory Contributor.fromJson(Map<String, dynamic> json) {
    return Contributor(
      login: json['login'] as String,
      avatarUrl: json['avatar_url'] as String,
      profileUrl: json['html_url'] as String,
      contributions: json['contributions'] as int,
    );
  }
}
