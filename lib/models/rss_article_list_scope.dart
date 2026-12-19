import 'package:legado_ios/models/rss_source.dart';

enum RssArticleListScopeKind { source, all, unread, starred }

class RssArticleListScope {
  const RssArticleListScope._({required this.kind, this.source});

  const RssArticleListScope.source(RssSource source)
      : this._(kind: RssArticleListScopeKind.source, source: source);
  const RssArticleListScope.all() : this._(kind: RssArticleListScopeKind.all);
  const RssArticleListScope.unread() : this._(kind: RssArticleListScopeKind.unread);
  const RssArticleListScope.starred() : this._(kind: RssArticleListScopeKind.starred);

  final RssArticleListScopeKind kind;
  final RssSource? source;

  String get code => kind.name;

  String get title {
    switch (kind) {
      case RssArticleListScopeKind.source:
        final name = source?.sourceName.trim() ?? '';
        return name.isNotEmpty ? name : '订阅源';
      case RssArticleListScopeKind.all:
        return '全部文章';
      case RssArticleListScopeKind.unread:
        return '未读';
      case RssArticleListScopeKind.starred:
        return '收藏';
    }
  }

  bool get isSource => kind == RssArticleListScopeKind.source;
  bool get isAggregate => !isSource;
  bool get showsSourceName => isAggregate;
  bool get supportsSourceActions => isSource;
  bool get supportsNetworkRefresh => isSource;
  bool get supportsSortEntries => isSource;
  bool get supportsNetworkPagination => isSource;

  static RssArticleListScope fromCode(String? code) {
    switch (code) {
      case 'unread':
        return const RssArticleListScope.unread();
      case 'starred':
        return const RssArticleListScope.starred();
      case 'all':
      default:
        return const RssArticleListScope.all();
    }
  }

  @override
  bool operator ==(Object other) {
    return identical(this, other) ||
        other is RssArticleListScope && other.kind == kind && other.source?.sourceUrl == source?.sourceUrl;
  }

  @override
  int get hashCode => Object.hash(kind, source?.sourceUrl);
}
