import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:legado_ios/models/import_preview_item.dart';
import 'package:legado_ios/providers/book_source_import_export_provider.dart';
import 'package:legado_ios/utils/responsive/responsive_utils.dart';

bool canImportWithoutReview(ImportPreviewResult preview) {
  if (preview.items.length != 1 || preview.hasErrors || preview.hasWarnings) {
    return false;
  }
  final item = preview.items.single;
  return item.suggestedAction == ImportAction.add &&
      !item.hasConflict &&
      !item.hasValidationWarnings &&
      !_hasLoginSettings(item) &&
      !_hasScriptMarkers(item);
}

bool _hasLoginSettings(ImportPreviewItem item) {
  final source = item.source;
  return [
    source.loginUrl,
    source.loginUi,
    source.loginCheckJs,
  ].any((value) => value?.trim().isNotEmpty == true);
}

final _scriptMarker = RegExp(r'@js:|<\/?js>', caseSensitive: false);

bool _hasScriptMarkers(ImportPreviewItem item) {
  final source = item.source;
  if (source.jsLib?.trim().isNotEmpty == true ||
      source.loginCheckJs?.trim().isNotEmpty == true ||
      source.coverDecodeJs?.trim().isNotEmpty == true) {
    return true;
  }
  return _scriptMarker.hasMatch(jsonEncode([
    source.loginUrl,
    source.loginUi,
    source.header,
    source.searchUrl,
    source.exploreUrl,
    source.exploreScreen,
    source.ruleSearch,
    source.ruleExplore,
    source.ruleBookInfo,
    source.ruleToc,
    source.ruleContent,
  ]));
}

class ImportPreview extends StatefulWidget {
  const ImportPreview({
    super.key,
    required this.provider,
    required this.preview,
  });

  final BookSourceImportExportProvider provider;
  final ImportPreviewResult preview;

  @override
  State<ImportPreview> createState() => _ImportPreviewState();
}

class _ImportPreviewState extends State<ImportPreview> {
  String _query = '';
  ImportAction? _filter;

  late final Set<String> _duplicateUrls = _findDuplicateUrls();

  Set<String> _findDuplicateUrls() {
    final seen = <String>{};
    return {
      for (final item in widget.preview.items)
        if (!seen.add(item.displayUrl)) item.displayUrl,
    };
  }

  bool get _canEdit =>
      ModalRoute.of(context)?.isCurrent == true &&
      !widget.provider.isLoading &&
      identical(widget.provider.previewResult, widget.preview);

  void _select(int index, bool selected) {
    if (!_canEdit) return;
    final items = widget.preview.items;
    final url = items[index].displayUrl;
    if (selected && _duplicateUrls.contains(url)) {
      for (var i = 0; i < items.length; i++) {
        if (i != index && items[i].isSelected && items[i].displayUrl == url) {
          widget.provider.updatePreviewItemSelection(i, false);
        }
      }
    }
    widget.provider.updatePreviewItemSelection(index, selected);
  }

  void _changeAction(int index, ImportAction action) {
    if (!_canEdit) return;
    widget.provider.updatePreviewItemAction(index, action);
    _select(index, action != ImportAction.keep);
  }

  @override
  Widget build(BuildContext context) {
    final items = widget.preview.items;
    final selected = items.where((item) => item.isSelected && item.shouldImport);
    final visible = [
      for (var i = 0; i < items.length; i++)
        if (_matches(items[i])) i,
    ];
    final canEdit = _canEdit;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text('导入预览', style: Theme.of(context).textTheme.titleLarge),
        Text(widget.preview.summary),
        Text('已选择 ${selected.length} / ${items.length} 个书源'),
        Wrap(
          spacing: 12,
          children: [
            OutlinedButton(
              key: const ValueKey('book-source-preview-cancel'),
              onPressed: canEdit ? () {
                if (_canEdit) widget.provider.cancelPreview();
              } : null,
              child: const Text('取消'),
            ),
            FilledButton(
              key: const ValueKey('book-source-preview-import-selected'),
              onPressed: canEdit && selected.isNotEmpty ? () {
                if (_canEdit) widget.provider.confirmImport();
              } : null,
              child: const Text('导入所选书源'),
            ),
          ],
        ),
        for (final issue in [...widget.preview.errors, ...widget.preview.warnings])
          Text(issue),
        const SizedBox(height: 8),
        TextField(
          key: const ValueKey('book-source-preview-search-input'),
          decoration: const InputDecoration(
            prefixIcon: Icon(Icons.search),
            labelText: '搜索书源名称、分组或网址',
          ),
          onChanged: (value) => setState(() => _query = value.trim().toLowerCase()),
        ),
        Wrap(
          spacing: 8,
          children: [
            for (final (label, action) in const [
              ('全部', null),
              ('新增', ImportAction.add),
              ('有变更', ImportAction.update),
              ('相同', ImportAction.keep),
            ])
              ChoiceChip(
                label: Text(label),
                selected: _filter == action,
                onSelected: (_) => setState(() => _filter = action),
              ),
          ],
        ),
        Wrap(
          spacing: 8,
          children: [
            TextButton(
              onPressed: canEdit ? () {
                if (!_canEdit) return;
                for (final item in items) {
                  if (item.shouldImport && !_duplicateUrls.contains(item.displayUrl)) {
                    item.isSelected = true;
                  }
                }
                setState(() {});
              } : null,
              child: const Text('全选可导入项'),
            ),
            TextButton(
              onPressed: canEdit ? () {
                if (_canEdit) widget.provider.selectAllPreviewItems(false);
              } : null,
              child: const Text('清除选择'),
            ),
          ],
        ),
        if (visible.isEmpty)
          const Padding(
            padding: EdgeInsets.symmetric(vertical: 12),
            child: Text('没有找到匹配的书源'),
          )
        else
          SizedBox(
            height: ResponsiveUtils.resolvePanelHeight(
              context, factor: 0.45, minHeight: 160, maxHeight: 520,
            ),
            child: ListView.separated(
              primary: false,
              keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
              itemCount: visible.length,
              separatorBuilder: (_, _) => const Divider(height: 1),
              itemBuilder: (context, index) => _buildItem(visible[index], canEdit),
            ),
          ),
      ],
    );
  }

  bool _matches(ImportPreviewItem item) =>
      (_filter == null || item.suggestedAction == _filter) &&
      (_query.isEmpty ||
          item.displayName.toLowerCase().contains(_query) ||
          item.displayUrl.toLowerCase().contains(_query) ||
          item.displayGroup.toLowerCase().contains(_query));

  Widget _buildItem(int index, bool canEdit) {
    final item = widget.preview.items[index];
    final host = Uri.tryParse(item.displayUrl)?.host ?? '';
    return ExpansionTile(
      key: ObjectKey(item),
      leading: Checkbox(
        value: item.isSelected && item.shouldImport,
        semanticLabel: '选择 ${item.displayName}',
        onChanged: canEdit && item.shouldImport
            ? (selected) => _select(index, selected == true)
            : null,
      ),
      title: Text(item.displayName),
      subtitle: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text('域名: ${host.isEmpty ? '未识别' : host}'),
          Text('分组: ${item.displayGroup}'),
          if (_duplicateUrls.contains(item.displayUrl))
            const Text('导入内容中有同网址的规则，只能选择一个'),
          if (_hasScriptMarkers(item)) const Text('脚本迹象'),
          if (_hasLoginSettings(item)) const Text('有登录配置'),
          if (item.hasValidationWarnings) Text('${item.validationWarnings.length} 个警告'),
          if (item.hasConflict)
            Wrap(
              spacing: 8,
              children: [
                ChoiceChip(
                  label: const Text('保留现有'),
                  selected: item.selectedAction == ImportAction.keep,
                  onSelected: canEdit ? (_) => _changeAction(index, ImportAction.keep) : null,
                ),
                ChoiceChip(
                  label: const Text('更新书源'),
                  selected: item.selectedAction == ImportAction.update,
                  onSelected: canEdit ? (_) => _changeAction(index, ImportAction.update) : null,
                ),
              ],
            )
          else if (!item.shouldImport)
            const Text('与本地书源相同，跳过'),
        ],
      ),
      childrenPadding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
      expandedCrossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(item.displayUrl),
        if (item.existingSource case final existing?)
          Text('现有书源: ${existing.bookSourceName}'),
        for (final conflict in item.conflicts) Text(conflict),
        for (final warning in item.validationWarnings) Text(warning),
      ],
    );
  }
}
