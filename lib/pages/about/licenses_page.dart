import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';

/// Page displaying all open source licenses used in the app
class LicensesPage extends StatefulWidget {
  const LicensesPage({super.key});

  @override
  State<LicensesPage> createState() => _LicensesPageState();
}

class _LicensesPageState extends State<LicensesPage> {
  final List<LicenseInfo> _licenses = [];
  String _searchQuery = '';

  @override
  void initState() {
    super.initState();
    _loadLicenses();
  }

  void _loadLicenses() {
    // Load licenses from dependencies
    // This list should match the dependencies in pubspec.yaml
    _licenses.addAll([
      LicenseInfo(
        name: 'Flutter',
        version: '3.9.2',
        description:
            'Google\'s UI toolkit for building beautiful, natively compiled applications',
        license: 'BSD-3-Clause',
        homepage: 'https://flutter.dev',
      ),
      LicenseInfo(
        name: 'provider',
        version: '6.1.0',
        description:
            'A wrapper around InheritedWidget to make them easier to use',
        license: 'MIT',
        homepage: 'https://pub.dev/packages/provider',
      ),
      LicenseInfo(
        name: 'go_router',
        version: '14.5.0',
        description: 'A declarative routing package for Flutter',
        license: 'BSD-3-Clause',
        homepage: 'https://pub.dev/packages/go_router',
      ),
      LicenseInfo(
        name: 'dio',
        version: '5.7.0',
        description: 'A powerful HTTP client for Dart',
        license: 'MIT',
        homepage: 'https://pub.dev/packages/dio',
      ),
      LicenseInfo(
        name: 'sqflite',
        version: '2.4.1',
        description: 'SQLite plugin for Flutter',
        license: 'MIT',
        homepage: 'https://pub.dev/packages/sqflite',
      ),
      LicenseInfo(
        name: 'path_provider',
        version: '2.1.5',
        description: 'Flutter plugin for finding commonly used locations',
        license: 'BSD-3-Clause',
        homepage: 'https://pub.dev/packages/path_provider',
      ),
      LicenseInfo(
        name: 'html',
        version: '0.15.5',
        description: 'APIs for parsing and manipulating HTML content',
        license: 'MIT',
        homepage: 'https://pub.dev/packages/html',
      ),
      LicenseInfo(
        name: 'epub_view',
        version: '3.2.0',
        description: 'Flutter widget for viewing EPUB documents',
        license: 'MIT',
        homepage: 'https://pub.dev/packages/epub_view',
      ),
      LicenseInfo(
        name: 'webdav_client',
        version: '1.2.2',
        description: 'WebDAV client for Dart',
        license: 'MIT',
        homepage: 'https://pub.dev/packages/webdav_client',
      ),
      LicenseInfo(
        name: 'flutter_js',
        version: '0.8.2',
        description: 'JavaScript engine for Flutter',
        license: 'MIT',
        homepage: 'https://pub.dev/packages/flutter_js',
      ),
      LicenseInfo(
        name: 'cached_network_image',
        version: '3.3.1',
        description: 'Flutter library to load and cache network images',
        license: 'MIT',
        homepage: 'https://pub.dev/packages/cached_network_image',
      ),
      LicenseInfo(
        name: 'shared_preferences',
        version: '2.3.4',
        description:
            'Flutter plugin for reading and writing simple key-value pairs',
        license: 'BSD-3-Clause',
        homepage: 'https://pub.dev/packages/shared_preferences',
      ),
      LicenseInfo(
        name: 'package_info_plus',
        version: '8.0.3',
        description:
            'Flutter plugin for querying information about the application package',
        license: 'BSD-3-Clause',
        homepage: 'https://pub.dev/packages/package_info_plus',
      ),
      LicenseInfo(
        name: 'url_launcher',
        version: '6.3.1',
        description: 'Flutter plugin for launching a URL',
        license: 'BSD-3-Clause',
        homepage: 'https://pub.dev/packages/url_launcher',
      ),
      LicenseInfo(
        name: 'just_audio',
        version: '0.9.42',
        description: 'A feature-rich audio player for Flutter',
        license: 'MIT',
        homepage: 'https://pub.dev/packages/just_audio',
      ),
      LicenseInfo(
        name: 'mobile_scanner',
        version: '5.2.3',
        description: 'A universal barcode and QR code scanner for Flutter',
        license: 'BSD-3-Clause',
        homepage: 'https://pub.dev/packages/mobile_scanner',
      ),
      LicenseInfo(
        name: 'qr_flutter',
        version: '4.1.0',
        description:
            'QR.Flutter is a Flutter library for simple and fast QR code rendering',
        license: 'BSD-3-Clause',
        homepage: 'https://pub.dev/packages/qr_flutter',
      ),
    ]);

    setState(() {});
  }

  List<LicenseInfo> get _filteredLicenses {
    if (_searchQuery.isEmpty) {
      return _licenses;
    }
    return _licenses.where((license) {
      return license.name.toLowerCase().contains(_searchQuery.toLowerCase()) ||
          license.description.toLowerCase().contains(
            _searchQuery.toLowerCase(),
          );
    }).toList();
  }

  Future<void> _launchUrl(String urlString) async {
    final url = Uri.parse(urlString);
    if (await canLaunchUrl(url)) {
      await launchUrl(url, mode: LaunchMode.externalApplication);
    }
  }

  Color _getLicenseColor(String license, ColorScheme colorScheme) {
    switch (license) {
      case 'MIT':
        return Colors.green;
      case 'Apache-2.0':
        return colorScheme.primary;
      case 'BSD-3-Clause':
        return Colors.orange;
      case 'GPL-3.0':
        return Colors.purple;
      default:
        return colorScheme.primary;
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;
    final filteredLicenses = _filteredLicenses;

    return Scaffold(
      appBar: AppBar(
        title: const Text('开源协议'),
        bottom: PreferredSize(
          preferredSize: const Size.fromHeight(64),
          child: Padding(
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
            child: SearchBar(
              hintText: '搜索依赖库...',
              leading: const Icon(Icons.search),
              onChanged: (value) {
                setState(() {
                  _searchQuery = value;
                });
              },
            ),
          ),
        ),
      ),
      body: filteredLicenses.isEmpty
          ? Center(
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Icon(
                    Icons.search_off,
                    size: 64,
                    color: colorScheme.onSurfaceVariant,
                  ),
                  const SizedBox(height: 16),
                  Text(
                    '未找到匹配的依赖库',
                    style: theme.textTheme.bodyLarge?.copyWith(
                      color: colorScheme.onSurfaceVariant,
                    ),
                  ),
                ],
              ),
            )
          : ListView.builder(
              padding: const EdgeInsets.all(16),
              itemCount: filteredLicenses.length,
              itemBuilder: (context, index) {
                final license = filteredLicenses[index];
                return Card(
                  margin: const EdgeInsets.only(bottom: 12),
                  child: InkWell(
                    onTap: () => _showLicenseDetail(license),
                    borderRadius: BorderRadius.circular(12),
                    child: Padding(
                      padding: const EdgeInsets.all(16),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            children: [
                              Expanded(
                                child: Text(
                                  license.name,
                                  style: theme.textTheme.titleMedium?.copyWith(
                                    fontWeight: FontWeight.bold,
                                  ),
                                ),
                              ),
                              Container(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 8,
                                  vertical: 4,
                                ),
                                decoration: BoxDecoration(
                                  color: _getLicenseColor(
                                    license.license,
                                    colorScheme,
                                  ).withValues(alpha: 0.1),
                                  borderRadius: BorderRadius.circular(4),
                                ),
                                child: Text(
                                  license.license,
                                  style: theme.textTheme.labelSmall?.copyWith(
                                    color: _getLicenseColor(
                                      license.license,
                                      colorScheme,
                                    ),
                                    fontWeight: FontWeight.bold,
                                  ),
                                ),
                              ),
                            ],
                          ),
                          const SizedBox(height: 4),
                          Text(
                            'v${license.version}',
                            style: theme.textTheme.bodySmall?.copyWith(
                              color: colorScheme.onSurfaceVariant,
                            ),
                          ),
                          const SizedBox(height: 8),
                          Text(
                            license.description,
                            style: theme.textTheme.bodyMedium?.copyWith(
                              color: colorScheme.onSurfaceVariant,
                            ),
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                          ),
                          const SizedBox(height: 8),
                          Row(
                            children: [
                              Icon(
                                Icons.link,
                                size: 16,
                                color: colorScheme.primary,
                              ),
                              const SizedBox(width: 4),
                              Expanded(
                                child: Text(
                                  license.homepage,
                                  style: theme.textTheme.bodySmall?.copyWith(
                                    color: colorScheme.primary,
                                  ),
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                ),
                              ),
                              Icon(
                                Icons.chevron_right,
                                color: colorScheme.onSurfaceVariant,
                              ),
                            ],
                          ),
                        ],
                      ),
                    ),
                  ),
                );
              },
            ),
      bottomNavigationBar: Container(
        padding: const EdgeInsets.all(16),
        decoration: BoxDecoration(
          color: colorScheme.surface,
          border: Border(
            top: BorderSide(color: colorScheme.outlineVariant, width: 1),
          ),
        ),
        child: Text(
          '共 ${filteredLicenses.length} 个依赖库',
          style: theme.textTheme.bodySmall?.copyWith(
            color: colorScheme.onSurfaceVariant,
          ),
          textAlign: TextAlign.center,
        ),
      ),
    );
  }

  void _showLicenseDetail(LicenseInfo license) {
    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      builder: (context) => DraggableScrollableSheet(
        initialChildSize: 0.6,
        minChildSize: 0.4,
        maxChildSize: 0.9,
        expand: false,
        builder: (context, scrollController) {
          final theme = Theme.of(context);
          final colorScheme = theme.colorScheme;

          return Container(
            padding: const EdgeInsets.all(24),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Center(
                  child: Container(
                    width: 40,
                    height: 4,
                    decoration: BoxDecoration(
                      color: colorScheme.onSurfaceVariant.withValues(
                        alpha: 0.4,
                      ),
                      borderRadius: BorderRadius.circular(2),
                    ),
                  ),
                ),
                const SizedBox(height: 24),
                Text(
                  license.name,
                  style: theme.textTheme.headlineSmall?.copyWith(
                    fontWeight: FontWeight.bold,
                  ),
                ),
                const SizedBox(height: 8),
                Text(
                  'Version ${license.version}',
                  style: theme.textTheme.bodyMedium?.copyWith(
                    color: colorScheme.onSurfaceVariant,
                  ),
                ),
                const SizedBox(height: 16),
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 12,
                    vertical: 6,
                  ),
                  decoration: BoxDecoration(
                    color: _getLicenseColor(
                      license.license,
                      colorScheme,
                    ).withValues(alpha: 0.1),
                    borderRadius: BorderRadius.circular(6),
                  ),
                  child: Text(
                    license.license,
                    style: theme.textTheme.bodyMedium?.copyWith(
                      color: _getLicenseColor(license.license, colorScheme),
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                ),
                const SizedBox(height: 16),
                Text(license.description, style: theme.textTheme.bodyMedium),
                const SizedBox(height: 24),
                FilledButton.icon(
                  onPressed: () => _launchUrl(license.homepage),
                  icon: const Icon(Icons.open_in_new),
                  label: const Text('访问主页'),
                  style: FilledButton.styleFrom(
                    minimumSize: const Size(double.infinity, 48),
                  ),
                ),
                const SizedBox(height: 12),
                OutlinedButton.icon(
                  onPressed: () => _launchUrl(license.licenseUrl),
                  icon: const Icon(Icons.article_outlined),
                  label: const Text('查看完整协议'),
                  style: OutlinedButton.styleFrom(
                    minimumSize: const Size(double.infinity, 48),
                  ),
                ),
              ],
            ),
          );
        },
      ),
    );
  }
}

/// License information model
class LicenseInfo {
  final String name;
  final String version;
  final String description;
  final String license;
  final String homepage;

  LicenseInfo({
    required this.name,
    required this.version,
    required this.description,
    required this.license,
    required this.homepage,
  });

  String get licenseUrl {
    // Generate license URL based on package name
    return 'https://pub.dev/packages/$name/license';
  }
}
