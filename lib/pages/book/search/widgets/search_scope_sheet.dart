import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:legado_ios/models/book_source.dart';
import 'package:legado_ios/models/search_options.dart';
import 'package:legado_ios/utils/book_source_groups.dart';

class SearchScopeSheet extends StatefulWidget {
  const SearchScopeSheet({
    super.key,
    required this.sources,
    required this.initial,
    required this.hasKeyword,
  });

  final List<BookSourcePart> sources;
  final BookSearchOptions initial;
  final bool hasKeyword;

  @override
  State<SearchScopeSheet> createState() => _SearchScopeSheetState();
}

class _SearchScopeSheetState extends State<SearchScopeSheet> {
  final _filter = TextEditingController();
  final _byType = <BookSourceType?, BookSourceGroups>{};
  final _counts = <BookSourceType?, int>{};
  final _explicitCounts = <BookSourceType?, int>{};
  final _singleSources = <BookSourcePart>[];
  final _names = <String, String>{};
  late final Set<String> _selected;
  late BookSourceType? _type = widget.initial.sourceType;
  late bool _keepExplicitScope;
  bool _review = false;
  String _query = '';

  bool get _all => !_keepExplicitScope && _selected.isEmpty;
  bool get _custom =>
      widget.initial.scope == SearchScope.customList &&
      widget.initial.groupNames == null;

  @override
  void initState() {
    super.initState();
    _byType[null] = BookSourceGroups();
    final initial = widget.initial;
    final explicitUrls = _custom ? initial.sourceUrls?.toSet() : null;
    final seen = <String>{};
    for (final source in widget.sources) {
      final url = source.bookSourceUrl;
      if (!seen.add(url)) continue;
      if (url.isNotEmpty) _singleSources.add(source);
      final explicit =
          (url.isNotEmpty && url == initial.sourceUrl) ||
          (source.enabled && explicitUrls?.contains(url) == true);
      if (!source.enabled && !explicit) continue;
      final type = BookSourceType.values
          .where((t) => t.value == source.bookSourceType)
          .firstOrNull;
      for (final key in [null, ?type]) {
        if (explicit) {
          _explicitCounts[key] = (_explicitCounts[key] ?? 0) + 1;
        }
        if (!source.enabled) continue;
        _counts[key] = (_counts[key] ?? 0) + 1;
        (_byType[key] ??= BookSourceGroups()).add(
          source.bookSourceGroup,
          source.bookSourceUrl,
        );
      }
    }
    _keepExplicitScope = _custom || initial.scope == SearchScope.singleSource;
    _selected = (initial.groupNames ?? [?initial.groupName])
        .map(sourceGroupKey)
        .where((name) => name.isNotEmpty)
        .toSet();
    // Keep missing groups visible on restore. A removed group must never
    // silently widen a saved search to every source.
    final names = _byType[null]!.names..sort();
    final displayNames = {for (final name in names) sourceGroupKey(name): name};
    // Put the applied selection first on open. Do not reorder under the finger.
    for (final key in _selected) {
      _names[key] = displayNames[key] ?? key;
    }
    _names.addAll(displayNames);
  }

  @override
  void dispose() {
    _filter.dispose();
    super.dispose();
  }

  void _resetFilter() {
    _filter.clear();
    _query = '';
    _review = false;
  }

  void _selectAll() => setState(() {
    _keepExplicitScope = false;
    _selected.clear();
    _resetFilter();
  });

  void _toggle(String key) => setState(() {
    _keepExplicitScope = false;
    if (!_selected.add(key)) _selected.remove(key);
    if (_selected.isEmpty) _review = false;
  });

  void _confirm(Set<String> urls) {
    final options = _keepExplicitScope
        ? widget.initial.copyWithType(_type)
        : _all
        ? BookSearchOptions.all(type: _type)
        : BookSearchOptions.customList(
            urls.toList(),
            type: _type,
            groupNames: _selected.toList(),
          );
    Navigator.pop(context, options);
  }

  Future<void> _chooseSingleSource() async {
    FocusScope.of(context).unfocus();
    final result = await showModalBottomSheet<BookSearchOptions>(
      context: context,
      useSafeArea: true,
      isScrollControlled: true,
      constraints: const BoxConstraints(maxWidth: 680),
      builder: (_) => _SingleSourceSheet(
        sources: _singleSources,
        type: _type,
        selected: widget.initial.sourceUrl,
      ),
    );
    if (mounted && result != null) Navigator.pop(context, result);
  }

  @override
  Widget build(BuildContext context) {
    final groups = _byType[_type];
    final urls = <String>{for (final key in _selected) ...?groups?.urls(key)};
    final count = _keepExplicitScope
        ? _explicitCounts[_type] ?? 0
        : _all
        ? _counts[_type] ?? 0
        : urls.length;
    final keys = (_review ? _selected : _names.keys)
        .where((key) => key.contains(_query))
        .toList();
    final keyboard = MediaQuery.viewInsetsOf(context).bottom;
    final theme = Theme.of(context);
    final scale = MediaQuery.textScalerOf(context).scale(15) / 15;
    final summary = _keepExplicitScope
        ? '${_custom ? '自定义范围' : '单个书源'} · $count 个书源'
        : _all
        ? '全部书源 · $count 个'
        : '已选 ${_selected.length} 组 · $count 个书源';
    final hint = _keepExplicitScope
        ? '请更换类型或范围'
        : _counts[null] != null
        ? '请更换类型或分组'
        : null;
    return Padding(
      padding: EdgeInsets.only(bottom: keyboard),
      child: FractionallySizedBox(
        heightFactor: keyboard > 0 ? 1 : .92,
        child: SafeArea(
          top: false,
          child: LayoutBuilder(
            builder: (context, constraints) {
              final compact = constraints.maxHeight < 310 + 110 * (scale - 1);
              final typeInHeader = constraints.maxWidth > 110 + 200 * scale;

              final columns =
                  ((constraints.maxWidth - 24) / (114 * scale.clamp(1, 2)))
                      .floor()
                      .clamp(1, 5);
              final controls = _scopeControls(
                context,
                typeInHeader: typeInHeader,
              );
              final hasFilter = _names.length > 6;
              return Column(
                children: [
                  if (!compact || keyboard == 0)
                    _header(context, typeInHeader: typeInHeader),
                  if (hasFilter)
                    Padding(
                      key: const ValueKey('scope-filter-area'),
                      padding: const EdgeInsets.fromLTRB(16, 4, 16, 4),
                      child: Row(
                        children: [
                          Expanded(
                            child: ConstrainedBox(
                              constraints: const BoxConstraints(minHeight: 48),
                              child: CupertinoSearchTextField(
                                key: const ValueKey('scope-filter'),
                                controller: _filter,
                                placeholder: '查找分组',
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 8,
                                  vertical: 10,
                                ),
                                onChanged: (value) => setState(() {
                                  _query = sourceGroupKey(value);
                                  _review = false;
                                }),
                              ),
                            ),
                          ),
                          if (keyboard > 0)
                            IconButton(
                              tooltip: '收起键盘',
                              onPressed: () => FocusScope.of(context).unfocus(),
                              icon: const Icon(
                                CupertinoIcons.keyboard_chevron_compact_down,
                              ),
                            ),
                        ],
                      ),
                    ),
                  if (!compact) controls,
                  Expanded(
                    child: CustomScrollView(
                      key: ValueKey((_query, _review)),
                      keyboardDismissBehavior:
                          ScrollViewKeyboardDismissBehavior.onDrag,
                      slivers: [
                        if (compact && (keyboard == 0 || _query.isEmpty))
                          SliverToBoxAdapter(child: controls),
                        if (keys.isEmpty)
                          SliverToBoxAdapter(child: _empty(context))
                        else
                          SliverPadding(
                            padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
                            sliver: SliverList.builder(
                              itemCount: (keys.length / columns).ceil(),
                              itemBuilder: (_, row) => Padding(
                                padding: const EdgeInsets.only(bottom: 8),
                                child: Row(
                                  children: [
                                    for (var i = 0; i < columns; i++) ...[
                                      if (i > 0) const SizedBox(width: 8),
                                      Expanded(
                                        child: row * columns + i < keys.length
                                            ? _groupButton(
                                                context,
                                                keys[row * columns + i],
                                              )
                                            : const SizedBox.shrink(),
                                      ),
                                    ],
                                  ],
                                ),
                              ),
                            ),
                          ),
                      ],
                    ),
                  ),
                  const Divider(height: 1),
                  Padding(
                    padding: const EdgeInsets.fromLTRB(16, 8, 16, 8),
                    child: Row(
                      children: [
                        Expanded(
                          child: Semantics(
                            liveRegion: true,
                            child: Text(
                              count == 0 && hint != null
                                  ? '$summary\n$hint'
                                  : summary,
                              maxLines: 3,
                              overflow: TextOverflow.ellipsis,
                              style: theme.textTheme.titleSmall,
                            ),
                          ),
                        ),
                        const SizedBox(width: 8),
                        FilledButton(
                          key: const ValueKey('scope-confirm'),
                          style: FilledButton.styleFrom(
                            minimumSize: const Size(92, 48),
                          ),
                          onPressed: count > 0 ? () => _confirm(urls) : null,
                          child: Text(widget.hasKeyword ? '搜索' : '确定'),
                        ),
                      ],
                    ),
                  ),
                ],
              );
            },
          ),
        ),
      ),
    );
  }

  Widget _header(BuildContext context, {required bool typeInHeader}) => Padding(
    padding: const EdgeInsetsDirectional.fromSTEB(16, 6, 4, 0),
    child: Row(
      children: [
        Expanded(
          child: Semantics(
            header: true,
            child: Text(
              '搜索范围',
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: Theme.of(context).textTheme.titleLarge,
            ),
          ),
        ),
        if (typeInHeader) Flexible(child: _typeMenu()),
        PopupMenuButton<bool>(
          tooltip: '其他搜索范围',
          icon: const Icon(CupertinoIcons.ellipsis_circle),
          onSelected: (single) {
            if (single) {
              _chooseSingleSource();
            } else {
              setState(() {
                _selected.clear();
                _resetFilter();
                _keepExplicitScope = true;
              });
            }
          },
          itemBuilder: (_) => [
            const PopupMenuItem(value: true, child: Text('单个书源')),
            if (_custom)
              const PopupMenuItem(value: false, child: Text('保留当前自定义范围')),
          ],
        ),
        IconButton(
          tooltip: '关闭搜索范围',
          icon: const Icon(Icons.close),
          onPressed: () => Navigator.pop(context),
        ),
      ],
    ),
  );

  Widget _typeMenu() => PopupMenuButton<int>(
    tooltip: '书源类型',
    onSelected: (value) => setState(
      () => _type = value < 0 ? null : BookSourceType.fromValue(value),
    ),
    itemBuilder: (_) => [
      for (final type in [null, ...BookSourceType.values])
        if (type == null ||
            _counts.containsKey(type) ||
            _explicitCounts.containsKey(type) ||
            type == _type)
          CheckedPopupMenuItem(
            value: type?.value ?? -1,
            checked: _type == type,
            child: Text(
              type?.label ?? '不限类型',
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
          ),
    ],
    child: ConstrainedBox(
      constraints: const BoxConstraints(minHeight: 48, minWidth: 48),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Flexible(
            child: Text(
              _type?.label ?? '不限类型',
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
          ),
          const Icon(Icons.keyboard_arrow_down, size: 18),
        ],
      ),
    ),
  );

  Widget _scopeControls(BuildContext context, {required bool typeInHeader}) {
    final theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
      child: SizedBox(
        width: double.infinity,
        child: Wrap(
          alignment: WrapAlignment.spaceBetween,
          crossAxisAlignment: WrapCrossAlignment.center,
          spacing: 8,
          children: [
            ChoiceChip(
              key: const ValueKey('scope-all'),
              materialTapTargetSize: MaterialTapTargetSize.padded,
              visualDensity: VisualDensity.standard,
              selected: _all,
              showCheckmark: true,
              label: const Text('全部书源'),
              onSelected: (_) => _selectAll(),
            ),
            if (!typeInHeader) _typeMenu(),
            if (_selected.isNotEmpty)
              TextButton(
                key: const ValueKey('scope-review'),
                style: TextButton.styleFrom(minimumSize: const Size(48, 48)),
                onPressed: () => setState(() {
                  final review = !_review;
                  _resetFilter();
                  _review = review;
                }),
                child: Text(_review ? '查看全部分组' : '只看已选'),
              )
            else if (_names.isNotEmpty)
              Text(
                '分组可多选',
                style: theme.textTheme.bodyMedium?.copyWith(
                  color: theme.colorScheme.onSurfaceVariant,
                ),
              ),
          ],
        ),
      ),
    );
  }

  Widget _groupButton(BuildContext context, String key) {
    final name = _names[key]!;
    final selected = _selected.contains(key);
    final count = _byType[_type]?.urls(key).length ?? 0;
    final scheme = Theme.of(context).colorScheme;
    final foreground = selected ? scheme.onPrimary : scheme.onSurface;
    final enabled = selected || count > 0;
    return Semantics(
      key: ValueKey('scope-group-$key'),
      container: true,
      checked: selected,
      enabled: enabled,
      label: '$name，$count 个可用书源',
      excludeSemantics: true,
      onTap: enabled ? () => _toggle(key) : null,
      child: Tooltip(
        message: '$name · $count 个书源',
        child: Material(
          color: selected ? scheme.primary : scheme.surfaceContainerHigh,
          borderRadius: BorderRadius.circular(12),
          child: InkWell(
            borderRadius: BorderRadius.circular(12),
            onTap: enabled ? () => _toggle(key) : null,
            child: Container(
              constraints: const BoxConstraints(minHeight: 48),
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
              child: Row(
                children: [
                  if (selected) ...[
                    Icon(Icons.check, size: 16, color: foreground),
                    const SizedBox(width: 3),
                  ],
                  Expanded(
                    child: Text(
                      name,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 15,
                        color: enabled ? foreground : scheme.onSurfaceVariant,
                        fontWeight: selected
                            ? FontWeight.w600
                            : FontWeight.w400,
                      ),
                    ),
                  ),
                  const SizedBox(width: 4),
                  Flexible(
                    child: Text(
                      '$count',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 13,
                        color: selected ? foreground : scheme.onSurfaceVariant,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _empty(BuildContext context) => Padding(
    padding: const EdgeInsets.all(20),
    child: Column(
      children: [
        Semantics(
          liveRegion: true,
          child: Text(
            _query.isNotEmpty
                ? '没有匹配的分组'
                : _counts[null] == null
                ? '暂无已启用的可搜索书源'
                : '暂无分组，可直接使用全部书源',
            textAlign: TextAlign.center,
          ),
        ),
        if (_query.isNotEmpty)
          TextButton(
            onPressed: () => setState(_resetFilter),
            child: const Text('清除查找'),
          ),
      ],
    ),
  );
}

class _SingleSourceSheet extends StatefulWidget {
  const _SingleSourceSheet({
    required this.sources,
    required this.type,
    required this.selected,
  });
  final List<BookSourcePart> sources;
  final BookSourceType? type;
  final String? selected;

  @override
  State<_SingleSourceSheet> createState() => _SingleSourceSheetState();
}

class _SingleSourceSheetState extends State<_SingleSourceSheet> {
  String _query = '';

  @override
  Widget build(BuildContext context) {
    final sources = widget.sources
        .where(
          (source) =>
              (widget.type == null ||
                  source.bookSourceType == widget.type!.value) &&
              (_query.isEmpty ||
                  source.bookSourceName.toLowerCase().contains(_query) ||
                  source.bookSourceUrl.toLowerCase().contains(_query)),
        )
        .toList();
    return Padding(
      padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(context).bottom),
      child: FractionallySizedBox(
        heightFactor: .9,
        child: SafeArea(
          top: false,
          child: Column(
            children: [
              Padding(
                padding: const EdgeInsets.all(12),
                child: CupertinoSearchTextField(
                  placeholder: '搜索书源或域名',
                  onChanged: (value) =>
                      setState(() => _query = value.trim().toLowerCase()),
                ),
              ),
              Expanded(
                child: ListView.builder(
                  itemCount: sources.isEmpty ? 1 : sources.length,
                  itemBuilder: (_, index) {
                    if (sources.isEmpty) {
                      return const Center(child: Text('没有匹配的书源'));
                    }
                    final source = sources[index];
                    final host = Uri.tryParse(source.bookSourceUrl)?.host;
                    final domain = host == null || host.isEmpty
                        ? source.bookSourceUrl
                        : host;
                    return ListTile(
                      title: Text(
                        source.bookSourceName,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                      subtitle: Text(
                        '$domain${source.enabled ? '' : ' · 已停用（仅单源调试）'}',
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                      ),
                      trailing: widget.selected == source.bookSourceUrl
                          ? const Icon(Icons.check)
                          : null,
                      onTap: () => Navigator.pop(
                        context,
                        BookSearchOptions.singleSource(
                          source.bookSourceUrl,
                          type: widget.type,
                        ),
                      ),
                    );
                  },
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
