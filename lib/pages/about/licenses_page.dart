import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:legado_ios/ui/components/app_status_panel.dart';
import 'package:url_launcher/url_launcher.dart';

/// 使用当前构建打包的许可声明。一个包可能对应多份许可，一份许可也可覆盖多个包。
class LicensesPage extends StatefulWidget {
  const LicensesPage({super.key});

  @override
  State<LicensesPage> createState() => _LicensesPageState();
}

class _LicensesPageState extends State<LicensesPage> {
  late Future<Map<String, List<LicenseEntry>>> _licenses = _loadLicenses();
  final _search = TextEditingController();

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  Future<Map<String, List<LicenseEntry>>> _loadLicenses() async {
    final byPackage = <String, List<LicenseEntry>>{};
    await for (final entry in LicenseRegistry.licenses) {
      for (final package in entry.packages.toSet()) {
        byPackage.putIfAbsent(package, () => []).add(entry);
      }
    }
    final names = byPackage.keys.toList()
      ..sort((a, b) => a.toLowerCase().compareTo(b.toLowerCase()));
    return {for (final name in names) name: byPackage[name]!};
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('开源协议')),
      body: SafeArea(
        top: false,
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 760),
            child: Column(
              children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 8, 16, 12),
                  child: SearchBar(
                    controller: _search,
                    elevation: const WidgetStatePropertyAll(0),
                    shape: const WidgetStatePropertyAll(
                      RoundedRectangleBorder(
                        borderRadius: BorderRadius.all(Radius.circular(12)),
                      ),
                    ),
                    hintText: '搜索依赖库',
                    leading: const Icon(Icons.search),
                    trailing: [
                      if (_search.text.isNotEmpty)
                        IconButton(
                          tooltip: '清除搜索',
                          onPressed: () => setState(_search.clear),
                          icon: const Icon(Icons.close),
                        ),
                    ],
                    onChanged: (_) => setState(() {}),
                  ),
                ),
                Expanded(
                  child: FutureBuilder<Map<String, List<LicenseEntry>>>(
                    future: _licenses,
                    builder: (context, snapshot) {
                      if (snapshot.hasError) {
                        return AppStatusPanel(
                          icon: Icons.description_outlined,
                          title: '无法读取开源协议',
                          children: [
                            const SizedBox(height: 16),
                            FilledButton(
                              onPressed: () =>
                                  setState(() => _licenses = _loadLicenses()),
                              child: const Text('重试'),
                            ),
                          ],
                        );
                      }
                      final licenses = snapshot.data;
                      if (licenses == null) {
                        return const Center(child: CircularProgressIndicator());
                      }
                      final query = _search.text.trim().toLowerCase();
                      final names = licenses.keys
                          .where((name) => name.toLowerCase().contains(query))
                          .toList();
                      if (names.isEmpty) {
                        return AppStatusPanel(
                          icon: Icons.search_off,
                          title: query.isEmpty ? '暂无开源协议' : '未找到匹配的依赖库',
                        );
                      }
                      return ListView.builder(
                        keyboardDismissBehavior:
                            ScrollViewKeyboardDismissBehavior.onDrag,
                        itemCount: names.length,
                        itemBuilder: (context, index) {
                          final name = names[index];
                          final entries = licenses[name]!;
                          return ListTile(
                            title: Text(name),
                            subtitle: entries.length > 1
                                ? Text('${entries.length} 份许可声明')
                                : null,
                            trailing: const Icon(Icons.chevron_right),
                            onTap: () => Navigator.of(context).push<void>(
                              MaterialPageRoute(
                                builder: (_) => _LicenseDetails(
                                  name: name,
                                  entries: entries,
                                ),
                              ),
                            ),
                          );
                        },
                      );
                    },
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _LicenseDetails extends StatelessWidget {
  const _LicenseDetails({required this.name, required this.entries});

  final String name;
  final List<LicenseEntry> entries;

  // 仅保留原有项目的已知主页，不能假设所有声明都来自 pub.dev。
  Uri? get _homepage {
    if (name.toLowerCase() == 'flutter') return Uri.https('flutter.dev');
    const hosted = {
      'provider',
      'go_router',
      'dio',
      'sqflite',
      'path_provider',
      'html',
      'epub_view',
      'webdav_client',
      'flutter_js',
      'cached_network_image',
      'shared_preferences',
      'package_info_plus',
      'url_launcher',
      'just_audio',
      'mobile_scanner',
      'qr_flutter',
    };
    return hosted.contains(name)
        ? Uri.https('pub.dev', '/packages/$name')
        : null;
  }

  Future<void> _openHomepage(BuildContext context, Uri url) async {
    try {
      if (await launchUrl(url, mode: LaunchMode.externalApplication)) return;
    } catch (_) {
      // 下方统一提示用户。
    }
    if (context.mounted) {
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(const SnackBar(content: Text('无法打开项目主页')));
    }
  }

  @override
  Widget build(BuildContext context) {
    final homepage = _homepage;
    return Scaffold(
      appBar: AppBar(
        title: Text(name),
        actions: [
          if (homepage != null)
            IconButton(
              tooltip: '项目主页',
              onPressed: () => _openHomepage(context, homepage),
              icon: const Icon(Icons.open_in_new),
            ),
        ],
      ),
      body: SafeArea(
        top: false,
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 760),
            child: SelectionArea(
              child: ListView.separated(
                padding: const EdgeInsets.all(20),
                itemCount: entries.length,
                separatorBuilder: (_, _) => const Divider(height: 40),
                itemBuilder: (context, index) => Text(
                  entries[index].paragraphs.map((p) => p.text).join('\n\n'),
                  style: Theme.of(
                    context,
                  ).textTheme.bodyMedium?.copyWith(height: 1.6),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
