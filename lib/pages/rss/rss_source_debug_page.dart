import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:go_router/go_router.dart';
import 'package:legado_ios/apis/web/web_server_service.dart';
import 'package:legado_ios/ui/components/app_status_panel.dart';
import 'package:legado_ios/utils/app_router.dart';
import 'package:legado_ios/models/rss_article.dart';
import 'package:legado_ios/models/rss_source.dart';
import 'package:legado_ios/utils/logger.dart';
import 'package:legado_ios/widgets/common/app_color_tokens.dart';

typedef RssDebugSocketConnector = Future<WebSocket> Function(String url);

/// RSS 源规则调试页面
///
/// 连接到本地 WebSocket 服务器，实时显示调试日志和解析结果。
/// 仅使用当前应用的本机调试服务，避免将订阅源发往其他地址。
class RssSourceDebugPage extends StatefulWidget {
  const RssSourceDebugPage({
    super.key,
    required this.source,
    this.webSocketConnector,
  });

  final RssSource source;
  final RssDebugSocketConnector? webSocketConnector;

  @override
  State<RssSourceDebugPage> createState() => _RssSourceDebugPageState();
}

class _RssSourceDebugPageState extends State<RssSourceDebugPage>
    with SingleTickerProviderStateMixin {
  late TabController _tabController;
  final ScrollController _logScrollController = ScrollController();
  final ScrollController _htmlScrollController = ScrollController();

  WebSocket? _webSocket;
  final List<_DebugLog> _logs = [];
  String? _htmlSource;
  List<Map<String, dynamic>>? _parsedResults;
  bool _isConnected = false;
  bool _isDebugging = false;
  bool _autoScrollLog = true;
  String? _error;
  Timer? _scrollDebounce;

  @override
  void initState() {
    super.initState();
    _tabController = TabController(length: 3, vsync: this);
    _connectWebSocket();
  }

  @override
  void dispose() {
    _scrollDebounce?.cancel();
    _webSocket?.close();
    _logScrollController.dispose();
    _htmlScrollController.dispose();
    _tabController.dispose();
    super.dispose();
  }

  /// 连接 WebSocket 并开始调试
  Future<void> _connectWebSocket() async {
    try {
      await _webSocket?.close();
      _webSocket = null;

      if (!mounted) return;
      setState(() {
        _isDebugging = true;
        _isConnected = false;
        _error = null;
        _logs.clear();
        _htmlSource = null;
        _parsedResults = null;
      });

      final server = WebServerService();
      if (widget.webSocketConnector == null && !server.isRunning) {
        setState(() {
          _error = 'Web 服务未启动';
          _isDebugging = false;
        });
        return;
      }
      // WebSocket 与 HTTP 分别监听相邻的两个本机端口。
      final webSocket =
          await _connectDebugSocket(
            'ws://127.0.0.1:${server.port + 1}/rssSourceDebug',
          ).timeout(
            const Duration(seconds: 3),
            onTimeout: () => throw TimeoutException('连接调试服务器超时，请确认 Web 服务已启动'),
          );
      if (!mounted) {
        await webSocket.close();
        return;
      }
      _webSocket = webSocket;
      setState(() => _isConnected = true);
      _addLog('info', '已连接到调试服务器');

      // 监听消息
      webSocket.listen(
        (data) {
          if (mounted && _webSocket == webSocket) _handleMessage(data);
        },
        onDone: () {
          if (!mounted || _webSocket != webSocket) return;
          _addLog('warning', 'WebSocket 连接已关闭');
          if (!mounted) return;
          setState(() {
            _isConnected = false;
            _isDebugging = false;
          });
        },
        onError: (error) {
          if (!mounted || _webSocket != webSocket) return;
          _addLog('error', '连接错误: $error');
          if (!mounted) return;
          setState(() {
            _isConnected = false;
            _isDebugging = false;
            _error = error.toString();
          });
        },
        cancelOnError: false,
      );

      // 发送调试请求
      _startDebug();
    } catch (e, stackTrace) {
      AppLogger.instance.error('[RssDebug] 连接失败', e, stackTrace);
      if (!mounted) return;
      setState(() {
        _error = e.toString();
        _isConnected = false;
        _isDebugging = false;
      });
    }
  }

  Future<WebSocket> _connectDebugSocket(String url) {
    final connector = widget.webSocketConnector;
    if (connector != null) {
      return connector(url);
    }
    return WebSocket.connect(url);
  }

  /// 发送调试请求
  void _startDebug() {
    if (_webSocket == null || !_isConnected) return;

    final request = jsonEncode({
      'tag': widget.source.sourceUrl,
      'key': '', // RSS 调试不需要 key
    });

    setState(() => _isDebugging = true);
    _webSocket!.add(request);
    _addLog('info', '开始调试源: ${widget.source.sourceName}');
  }

  /// 处理 WebSocket 消息
  void _handleMessage(dynamic data) {
    if (data is! String) return;
    if (data == 'ping') return;

    // 兼容两类后端：
    // 1) 纯文本日志流（每条消息就是一行日志）
    // 2) JSON 消息（state/msg/html/results）
    try {
      final decoded = jsonDecode(data);

      // JSON Map：结构化消息
      if (decoded is Map<String, dynamic>) {
        final state = decoded['state'];
        final msg = decoded['msg'];

        if (state is int && msg is String) {
          _handleStateMessage(state, msg);
          return;
        }

        if (decoded['html'] is String) {
          setState(() => _htmlSource = decoded['html'] as String);
          _addLog('success', '已获取 HTML 源码');
          return;
        }

        final results = decoded['results'];
        if (results is List) {
          setState(() {
            _parsedResults = results
                .whereType<Map>()
                .map((e) => e.cast<String, dynamic>())
                .toList();
          });
          _addLog('success', '解析完成，找到 ${results.length} 条结果');
          return;
        }

        _addLog(_inferLevelFromText(data), data);
        return;
      }

      // JSON List：直接作为解析结果展示
      if (decoded is List) {
        setState(() {
          _parsedResults = decoded
              .whereType<Map>()
              .map((e) => e.cast<String, dynamic>())
              .toList();
        });
        _addLog('success', '解析完成，找到 ${decoded.length} 条结果');
        return;
      }

      _addLog(_inferLevelFromText(data), data);
    } catch (_) {
      // 非 JSON：按文本日志处理
      _addLog(_inferLevelFromText(data), data);
    }
  }

  /// 处理状态消息
  void _handleStateMessage(int state, String msg) {
    if (state == -1) {
      _addLog('error', msg);
      setState(() => _isDebugging = false);
      return;
    }

    // 10~40 为不打印的状态
    if (state >= 10 && state <= 40) {
      return;
    }

    _addLog('info', msg);

    if (state == 1000) {
      setState(() => _isDebugging = false);
    }
  }

  /// 添加日志
  void _addLog(String level, String message) {
    if (!mounted) return;
    setState(() {
      _logs.add(
        _DebugLog(time: DateTime.now(), level: level, message: message),
      );
    });

    if (_autoScrollLog) {
      _scheduleScrollToBottom(_logScrollController);
    }
  }

  void _scheduleScrollToBottom(ScrollController controller) {
    _scrollDebounce?.cancel();
    _scrollDebounce = Timer(const Duration(milliseconds: 80), () {
      if (!mounted) return;
      if (!controller.hasClients) return;
      controller.animateTo(
        controller.position.maxScrollExtent,
        duration: const Duration(milliseconds: 200),
        curve: Curves.easeOut,
      );
    });
  }

  String _inferLevelFromText(String text) {
    if (text.contains('失败') || text.contains('错误') || text.contains('异常')) {
      return 'error';
    }
    if (text.contains('警告') || text.contains('关闭')) {
      return 'warning';
    }
    if (text.contains('完成') || text.contains('成功') || text.contains('找到')) {
      return 'success';
    }
    return 'info';
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final backgroundColor = theme.scaffoldBackgroundColor;

    return Scaffold(
      appBar: AppBar(
        backgroundColor: backgroundColor,
        surfaceTintColor: Colors.transparent,
        elevation: 0,
        scrolledUnderElevation: 0,
        title: Text('调试: ${widget.source.sourceName}'),
        bottom: TabBar(
          controller: _tabController,
          isScrollable: true,
          tabAlignment: TabAlignment.start,
          labelColor: theme.colorScheme.primary,
          unselectedLabelColor: theme.colorScheme.onSurface.withValues(
            alpha: 0.68,
          ),
          indicatorColor: theme.colorScheme.primary,
          tabs: const [
            Tab(text: '调试日志'),
            Tab(text: '解析结果'),
            Tab(text: 'HTML源码'),
          ],
        ),
        actions: [
          if (_isConnected)
            IconButton(
              icon: _isDebugging
                  ? SizedBox(
                      width: 20,
                      height: 20,
                      child: CircularProgressIndicator(
                        strokeWidth: 2,
                        color: theme.colorScheme.primary,
                      ),
                    )
                  : const Icon(Icons.refresh),
              onPressed: _isDebugging ? null : _startDebug,
              tooltip: _isDebugging ? '调试中...' : '重新调试',
            ),
        ],
      ),
      body: TabBarView(
        controller: _tabController,
        children: [_buildLogTab(), _buildResultTab(), _buildHtmlTab()],
      ),
    );
  }

  /// 日志 Tab
  Widget _buildLogTab() {
    final error = _error;
    if (error != null) {
      final stopped = error == 'Web 服务未启动';
      final router = GoRouter.maybeOf(context);
      return AppStatusPanel(
        icon: Icons.link_off,
        iconColor: AppColorTokens.of(context).error,
        title: stopped ? error : '调试连接失败',
        message: stopped ? '请先在 Web 服务设置中启动本机服务。' : '请检查本机 Web 服务后重试。',
        children: [
          const SizedBox(height: 16),
          if (stopped && router != null)
            FilledButton(
              onPressed: () async {
                await router.push<void>(AppRouter.settingsWebService);
                if (mounted) await _connectWebSocket();
              },
              child: const Text('Web 服务设置'),
            )
          else
            FilledButton(
              onPressed: _connectWebSocket,
              child: const Text('重新连接'),
            ),
          if (!stopped)
            ExpansionTile(
              title: const Text('错误详情'),
              children: [SelectableText(error)],
            ),
        ],
      );
    }

    if (_logs.isEmpty) {
      return const Center(child: Text('等待调试日志...'));
    }

    return Column(
      children: [
        // 工具栏
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
          decoration: BoxDecoration(
            color: Theme.of(context).colorScheme.surfaceContainerLow,
            border: Border(
              bottom: BorderSide(
                color: Theme.of(context).colorScheme.outlineVariant,
              ),
            ),
          ),
          child: Row(
            children: [
              IconButton(
                icon: const Icon(Icons.delete_outline, size: 20),
                tooltip: '清空日志',
                onPressed: () => setState(() => _logs.clear()),
              ),
              const SizedBox(width: 4),
              IconButton(
                icon: Icon(
                  _autoScrollLog
                      ? Icons.vertical_align_bottom
                      : Icons.unfold_more,
                  size: 20,
                ),
                tooltip: _autoScrollLog ? '已开启自动滚动' : '已关闭自动滚动',
                onPressed: () =>
                    setState(() => _autoScrollLog = !_autoScrollLog),
              ),
              Expanded(
                child: Text(
                  '共 ${_logs.length} 条日志',
                  textAlign: TextAlign.end,
                  style: Theme.of(context).textTheme.bodySmall,
                ),
              ),
            ],
          ),
        ),
        // 日志列表
        Expanded(
          child: Scrollbar(
            controller: _logScrollController,
            child: ListView.builder(
              controller: _logScrollController,
              padding: const EdgeInsets.all(8),
              itemCount: _logs.length,
              itemBuilder: (context, index) {
                final log = _logs[index];
                return Padding(
                  padding: const EdgeInsets.symmetric(vertical: 2),
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        log.timeString,
                        style: TextStyle(
                          fontSize: 11,
                          color: Theme.of(context).colorScheme.onSurfaceVariant,
                          fontFamily: 'Courier',
                        ),
                      ),
                      const SizedBox(width: 8),
                      _buildLevelIcon(log.level),
                      const SizedBox(width: 8),
                      Expanded(
                        child: SelectableText(
                          log.message,
                          style: TextStyle(
                            fontSize: 12,
                            fontFamily: 'Courier',
                            color: _getLogColor(log.level),
                          ),
                        ),
                      ),
                    ],
                  ),
                );
              },
            ),
          ),
        ),
      ],
    );
  }

  /// 解析结果 Tab
  Widget _buildResultTab() {
    final results = _parsedResults;
    if (results == null || results.isEmpty) {
      return const Center(child: Text('暂无解析结果'));
    }

    return Column(
      children: [
        // 工具栏
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
          decoration: BoxDecoration(
            color: Theme.of(context).colorScheme.surfaceContainerLow,
            border: Border(
              bottom: BorderSide(
                color: Theme.of(context).colorScheme.outlineVariant,
              ),
            ),
          ),
          child: Row(
            children: [
              IconButton(
                icon: const Icon(Icons.copy_all, size: 20),
                tooltip: '复制全部 JSON',
                onPressed: () {
                  final text = const JsonEncoder.withIndent(
                    '  ',
                  ).convert(results);
                  Clipboard.setData(ClipboardData(text: text));
                  ScaffoldMessenger.of(
                    context,
                  ).showSnackBar(const SnackBar(content: Text('已复制解析结果')));
                },
              ),
              IconButton(
                icon: const Icon(Icons.delete_outline, size: 20),
                tooltip: '清空结果',
                onPressed: () => setState(() => _parsedResults = null),
              ),
              Expanded(
                child: Text(
                  '共 ${results.length} 条结果',
                  textAlign: TextAlign.end,
                  style: Theme.of(context).textTheme.bodySmall,
                ),
              ),
            ],
          ),
        ),
        Expanded(
          child: ListView.separated(
            itemCount: results.length,
            separatorBuilder: (_, _) => const Divider(height: 1),
            itemBuilder: (context, index) {
              final raw = results[index];
              final article = _tryParseArticle(raw);

              final title = (article?.title.isNotEmpty ?? false)
                  ? article!.title
                  : (raw['title']?.toString() ?? '未命名');
              final link = (article?.link.isNotEmpty ?? false)
                  ? article!.link
                  : (raw['link']?.toString() ?? '');
              final pubDate = article?.pubDate ?? raw['pub_date']?.toString();
              final description =
                  article?.description ?? raw['description']?.toString();

              return ListTile(
                dense: true,
                title: Text(
                  title,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                ),
                subtitle: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    if (pubDate != null && pubDate.isNotEmpty)
                      Text(
                        pubDate,
                        style: Theme.of(context).textTheme.bodySmall,
                      ),
                    if (description != null && description.isNotEmpty)
                      Text(
                        description,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                      ),
                    if (link.isNotEmpty)
                      Text(
                        link,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontFamily: 'Courier',
                          fontSize: 11,
                          color: Theme.of(context).colorScheme.onSurfaceVariant,
                        ),
                      ),
                  ],
                ),
                trailing: IconButton(
                  icon: const Icon(Icons.more_horiz),
                  tooltip: '查看详情',
                  onPressed: () => _showResultDetail(raw),
                ),
                onTap: () => _showResultDetail(raw),
              );
            },
          ),
        ),
      ],
    );
  }

  /// HTML 源码 Tab
  Widget _buildHtmlTab() {
    final html = _htmlSource;
    if (html == null || html.isEmpty) {
      return const Center(child: Text('暂无 HTML 源码'));
    }

    return Column(
      children: [
        // 工具栏
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
          decoration: BoxDecoration(
            color: Theme.of(context).colorScheme.surfaceContainerLow,
            border: Border(
              bottom: BorderSide(
                color: Theme.of(context).colorScheme.outlineVariant,
              ),
            ),
          ),
          child: Row(
            children: [
              IconButton(
                icon: const Icon(Icons.copy_all, size: 20),
                tooltip: '复制 HTML',
                onPressed: () {
                  Clipboard.setData(ClipboardData(text: html));
                  ScaffoldMessenger.of(
                    context,
                  ).showSnackBar(const SnackBar(content: Text('已复制 HTML 源码')));
                },
              ),
              IconButton(
                icon: const Icon(Icons.delete_outline, size: 20),
                tooltip: '清空 HTML',
                onPressed: () => setState(() => _htmlSource = null),
              ),
              const Spacer(),
              Text(
                '${html.length} 字符',
                style: Theme.of(context).textTheme.bodySmall,
              ),
            ],
          ),
        ),
        Expanded(
          child: Scrollbar(
            controller: _htmlScrollController,
            child: SingleChildScrollView(
              controller: _htmlScrollController,
              padding: const EdgeInsets.all(12),
              child: SelectableText(
                html,
                style: const TextStyle(
                  fontFamily: 'Courier',
                  fontSize: 12,
                  height: 1.35,
                ),
              ),
            ),
          ),
        ),
      ],
    );
  }

  void _showResultDetail(Map<String, dynamic> raw) {
    showDialog(
      context: context,
      builder: (context) {
        final text = const JsonEncoder.withIndent('  ').convert(raw);
        return AlertDialog(
          title: const Text('结果详情'),
          content: SizedBox(
            width: double.maxFinite,
            child: SingleChildScrollView(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      const Spacer(),
                      IconButton(
                        icon: const Icon(Icons.copy_all),
                        tooltip: '复制 JSON',
                        onPressed: () {
                          Clipboard.setData(ClipboardData(text: text));
                          Navigator.pop(context);
                          ScaffoldMessenger.of(context).showSnackBar(
                            const SnackBar(content: Text('已复制结果 JSON')),
                          );
                        },
                      ),
                    ],
                  ),
                  SelectableText(
                    text,
                    style: const TextStyle(
                      fontFamily: 'Courier',
                      fontSize: 12,
                      height: 1.35,
                    ),
                  ),
                ],
              ),
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context),
              child: const Text('关闭'),
            ),
          ],
        );
      },
    );
  }

  RssArticle? _tryParseArticle(Map<String, dynamic> raw) {
    try {
      return RssArticle.fromJson(raw);
    } catch (_) {
      return null;
    }
  }

  Widget _buildLevelIcon(String level) {
    IconData icon;
    Color color;
    final primaryColor = Theme.of(context).colorScheme.primary;
    final colorTokens = AppColorTokens.of(context);

    switch (level) {
      case 'error':
        icon = Icons.error;
        color = colorTokens.error;
        break;
      case 'warning':
        icon = Icons.warning;
        color = colorTokens.warning;
        break;
      case 'success':
        icon = Icons.check_circle;
        color = colorTokens.success;
        break;
      default:
        icon = Icons.info;
        color = primaryColor;
    }

    return Icon(icon, size: 14, color: color);
  }

  Color _getLogColor(String level) {
    final colorTokens = AppColorTokens.of(context);
    switch (level) {
      case 'error':
        return colorTokens.error;
      case 'warning':
        return colorTokens.warning;
      case 'success':
        return colorTokens.success;
      default:
        return Theme.of(context).colorScheme.onSurface;
    }
  }
}

/// 调试日志模型
class _DebugLog {
  final DateTime time;
  final String level;
  final String message;

  _DebugLog({required this.time, required this.level, required this.message});

  String get timeString {
    return '${time.hour.toString().padLeft(2, '0')}:'
        '${time.minute.toString().padLeft(2, '0')}:'
        '${time.second.toString().padLeft(2, '0')}';
  }
}
