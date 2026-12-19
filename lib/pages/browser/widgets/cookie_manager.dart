import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';
import 'package:legado_ios/providers/browser_provider.dart';
import 'package:legado_ios/repositories/cookie_repository.dart';
import 'package:legado_ios/models/cookie.dart';

/// Cookie管理器
class CookieManager extends StatefulWidget {
  /// 构造函数
  const CookieManager({super.key, required this.scrollController});

  /// 滚动控制器
  final ScrollController scrollController;

  @override
  State<CookieManager> createState() => _CookieManagerState();
}

class _CookieManagerState extends State<CookieManager> {
  final CookieRepository _cookieRepository = CookieRepository();
  List<Cookie> _cookies = <Cookie>[];
  bool _isLoading = false;
  String? _currentPageCookie;

  @override
  void initState() {
    super.initState();
    _loadCookies();
  }

  Future<void> _loadCookies() async {
    setState(() {
      _isLoading = true;
    });

    try {
      final List<Cookie> cookies = await _cookieRepository.getAllCookies();
      if (mounted) {
        setState(() {
          _cookies = cookies;
          _isLoading = false;
        });
      }
    } catch (e) {
      if (mounted) {
        setState(() {
          _isLoading = false;
        });
      }
    }
  }

  Future<void> _loadCurrentPageCookie(BrowserProvider provider) async {
    if (provider.controller == null || provider.currentUrl.isEmpty) {
      return;
    }

    try {
      final String? cookie = await provider.executeJavaScript(
        'document.cookie',
      );

      if (mounted && cookie != null) {
        setState(() {
          _currentPageCookie = cookie.replaceAll('"', '');
        });
      }
    } catch (e) {
      // 忽略错误
    }
  }

  @override
  Widget build(BuildContext context) {
    return Consumer<BrowserProvider>(
      builder: (BuildContext context, BrowserProvider provider, Widget? child) {
        if (_currentPageCookie == null) {
          _loadCurrentPageCookie(provider);
        }

        return Column(
          children: <Widget>[
            // 工具栏
            _buildToolbar(provider),

            const Divider(height: 1.0),

            // 当前页面Cookie
            if (_currentPageCookie != null && _currentPageCookie!.isNotEmpty)
              _buildCurrentPageCookie(provider),

            const Divider(height: 1.0),

            // Cookie列表
            Expanded(
              child: _isLoading
                  ? const Center(child: CircularProgressIndicator())
                  : _cookies.isEmpty
                  ? const Center(child: Text('暂无Cookie'))
                  : ListView.builder(
                      controller: widget.scrollController,
                      itemCount: _cookies.length,
                      itemBuilder: (BuildContext context, int index) {
                        return _buildCookieItem(_cookies[index], index);
                      },
                    ),
            ),
          ],
        );
      },
    );
  }

  Widget _buildToolbar(BrowserProvider provider) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8.0, vertical: 4.0),
      child: LayoutBuilder(
        builder: (context, constraints) {
          final count = Text(
            '${_cookies.length} 个Cookie',
            style: TextStyle(
              fontSize: 12.0,
              color: Theme.of(context).colorScheme.onSurfaceVariant,
            ),
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
          );
          final extractButton = TextButton.icon(
            icon: const Icon(Icons.download, size: 16.0),
            label: const Text('提取', style: TextStyle(fontSize: 12.0)),
            onPressed: () => _extractCurrentPageCookie(provider),
          );
          final refreshButton = IconButton(
            icon: const Icon(Icons.refresh),
            iconSize: 20.0,
            onPressed: _loadCookies,
            tooltip: '刷新',
          );
          final clearButton = IconButton(
            icon: const Icon(Icons.delete_outline),
            iconSize: 20.0,
            onPressed: _clearAllCookies,
            tooltip: '清除所有',
          );

          if (constraints.maxWidth < 360) {
            return Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                count,
                const SizedBox(height: 4.0),
                Wrap(
                  spacing: 4.0,
                  runSpacing: 0.0,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: <Widget>[extractButton, refreshButton, clearButton],
                ),
              ],
            );
          }

          return Row(
            children: <Widget>[
              Expanded(child: count),
              extractButton,
              refreshButton,
              clearButton,
            ],
          );
        },
      ),
    );
  }

  Widget _buildCurrentPageCookie(BrowserProvider provider) {
    final primaryColor = Theme.of(context).colorScheme.primary;
    return Container(
      padding: const EdgeInsets.all(12.0),
      color: primaryColor.withValues(alpha: 0.1),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          LayoutBuilder(
            builder: (context, constraints) {
              final title = Wrap(
                spacing: 8.0,
                runSpacing: 4.0,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: <Widget>[
                  Icon(Icons.web, size: 16.0, color: primaryColor),
                  const Text(
                    '当前页面Cookie',
                    style: TextStyle(
                      fontWeight: FontWeight.bold,
                      fontSize: 13.0,
                    ),
                  ),
                ],
              );
              final copyButton = IconButton(
                icon: const Icon(Icons.copy, size: 16.0),
                onPressed: () {
                  Clipboard.setData(ClipboardData(text: _currentPageCookie!));
                  ScaffoldMessenger.of(
                    context,
                  ).showSnackBar(const SnackBar(content: Text('已复制到剪贴板')));
                },
                tooltip: '复制',
              );

              if (constraints.maxWidth < 320) {
                return Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    title,
                    const SizedBox(height: 4.0),
                    Align(alignment: Alignment.centerRight, child: copyButton),
                  ],
                );
              }

              return Row(
                children: <Widget>[
                  Expanded(child: title),
                  copyButton,
                ],
              );
            },
          ),
          const SizedBox(height: 4.0),
          Text(
            provider.currentUrl,
            style: TextStyle(
              fontSize: 12.0,
              color: Theme.of(context).colorScheme.onSurfaceVariant,
            ),
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
          ),
          const SizedBox(height: 8.0),
          Container(
            padding: const EdgeInsets.all(8.0),
            decoration: BoxDecoration(
              color: Theme.of(context).colorScheme.surface,
              borderRadius: BorderRadius.circular(4.0),
            ),
            child: SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              child: SelectableText(
                _currentPageCookie!.isEmpty ? '(空)' : _currentPageCookie!,
                style: const TextStyle(fontSize: 11.0, fontFamily: 'monospace'),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildCookieItem(Cookie cookie, int index) {
    return InkWell(
      onTap: () => _showCookieDetail(cookie),
      onLongPress: () => _deleteCookie(cookie),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 12.0, vertical: 8.0),
        decoration: BoxDecoration(
          color: index.isEven
              ? Colors.transparent
              : Colors.grey.withValues(alpha: 0.05),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            // URL
            LayoutBuilder(
              builder: (context, constraints) {
                final deleteButton = IconButton(
                  icon: const Icon(Icons.delete, size: 16.0),
                  onPressed: () => _deleteCookie(cookie),
                  tooltip: '删除',
                );

                if (constraints.maxWidth < 320) {
                  return Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: <Widget>[
                      Row(
                        children: <Widget>[
                          const Icon(
                            Icons.link,
                            size: 14.0,
                            color: Colors.grey,
                          ),
                          const SizedBox(width: 4.0),
                          Expanded(
                            child: Text(
                              cookie.url,
                              style: const TextStyle(
                                fontSize: 12.0,
                                fontWeight: FontWeight.bold,
                              ),
                              maxLines: 2,
                              overflow: TextOverflow.ellipsis,
                            ),
                          ),
                        ],
                      ),
                      Align(
                        alignment: Alignment.centerRight,
                        child: deleteButton,
                      ),
                    ],
                  );
                }

                return Row(
                  children: <Widget>[
                    const Icon(Icons.link, size: 14.0, color: Colors.grey),
                    const SizedBox(width: 4.0),
                    Expanded(
                      child: Text(
                        cookie.url,
                        style: const TextStyle(
                          fontSize: 12.0,
                          fontWeight: FontWeight.bold,
                        ),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                    deleteButton,
                  ],
                );
              },
            ),
            const SizedBox(height: 4.0),

            // Cookie内容预览
            Text(
              cookie.hasCookie
                  ? cookie.cookie.substring(
                          0,
                          cookie.cookie.length > 100
                              ? 100
                              : cookie.cookie.length,
                        ) +
                        (cookie.cookie.length > 100 ? '...' : '')
                  : '(空)',
              style: TextStyle(
                fontSize: 11.0,
                fontFamily: 'monospace',
                color: Theme.of(context).colorScheme.onSurface,
              ),
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _extractCurrentPageCookie(BrowserProvider provider) async {
    if (provider.currentUrl.isEmpty) {
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(const SnackBar(content: Text('当前页面为空')));
      return;
    }

    try {
      await provider.extractAndSaveCookies();
      await _loadCookies();
      await _loadCurrentPageCookie(provider);

      if (mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(const SnackBar(content: Text('Cookie已提取并保存')));
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text('提取Cookie失败: $e')));
      }
    }
  }

  void _showCookieDetail(Cookie cookie) {
    showDialog<void>(
      context: context,
      builder: (BuildContext context) {
        return AlertDialog(
          scrollable: true,
          title: const Text('Cookie详情'),
          content: SingleChildScrollView(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 520),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: <Widget>[
                  const Text(
                    'URL:',
                    style: TextStyle(fontWeight: FontWeight.bold),
                  ),
                  SelectableText(
                    cookie.url,
                    style: const TextStyle(fontSize: 12.0),
                  ),
                  const Divider(),
                  const Text(
                    'Cookie:',
                    style: TextStyle(fontWeight: FontWeight.bold),
                  ),
                  const SizedBox(height: 4.0),
                  Container(
                    padding: const EdgeInsets.all(8.0),
                    decoration: BoxDecoration(
                      color: Theme.of(
                        context,
                      ).colorScheme.surfaceContainerHighest,
                      borderRadius: BorderRadius.circular(4.0),
                    ),
                    child: SelectableText(
                      cookie.hasCookie ? cookie.cookie : '(空)',
                      style: const TextStyle(
                        fontSize: 11.0,
                        fontFamily: 'monospace',
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
          actions: <Widget>[
            TextButton(
              onPressed: () {
                Clipboard.setData(ClipboardData(text: cookie.cookie));
                Navigator.of(context).pop();
                ScaffoldMessenger.of(
                  context,
                ).showSnackBar(const SnackBar(content: Text('已复制到剪贴板')));
              },
              child: const Text('复制'),
            ),
            TextButton(
              onPressed: () {
                Navigator.of(context).pop();
                _deleteCookie(cookie);
              },
              child: const Text('删除'),
            ),
            TextButton(
              onPressed: () => Navigator.of(context).pop(),
              child: const Text('关闭'),
            ),
          ],
        );
      },
    );
  }

  Future<void> _deleteCookie(Cookie cookie) async {
    final bool? confirmed = await showDialog<bool>(
      context: context,
      builder: (BuildContext context) {
        return AlertDialog(
          title: const Text('确认删除'),
          content: Text('确定要删除 ${cookie.url} 的Cookie吗？'),
          actions: <Widget>[
            TextButton(
              onPressed: () => Navigator.of(context).pop(false),
              child: const Text('取消'),
            ),
            TextButton(
              onPressed: () => Navigator.of(context).pop(true),
              child: const Text('删除'),
            ),
          ],
        );
      },
    );

    if (confirmed == true) {
      try {
        await _cookieRepository.deleteCookie(cookie.url);
        await _loadCookies();

        if (mounted) {
          ScaffoldMessenger.of(
            context,
          ).showSnackBar(const SnackBar(content: Text('Cookie已删除')));
        }
      } catch (e) {
        if (mounted) {
          ScaffoldMessenger.of(
            context,
          ).showSnackBar(SnackBar(content: Text('删除失败: $e')));
        }
      }
    }
  }

  Future<void> _clearAllCookies() async {
    final bool? confirmed = await showDialog<bool>(
      context: context,
      builder: (BuildContext context) {
        return AlertDialog(
          title: const Text('确认清除'),
          content: const Text('确定要清除所有Cookie吗？此操作不可恢复。'),
          actions: <Widget>[
            TextButton(
              onPressed: () => Navigator.of(context).pop(false),
              child: const Text('取消'),
            ),
            TextButton(
              onPressed: () => Navigator.of(context).pop(true),
              child: const Text('清除'),
            ),
          ],
        );
      },
    );

    if (confirmed == true) {
      try {
        await _cookieRepository.clearAllCookies();
        await _loadCookies();

        if (mounted) {
          ScaffoldMessenger.of(
            context,
          ).showSnackBar(const SnackBar(content: Text('所有Cookie已清除')));
        }
      } catch (e) {
        if (mounted) {
          ScaffoldMessenger.of(
            context,
          ).showSnackBar(SnackBar(content: Text('清除失败: $e')));
        }
      }
    }
  }
}
