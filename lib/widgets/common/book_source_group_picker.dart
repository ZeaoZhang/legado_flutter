import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:legado_ios/utils/book_source_groups.dart';

/// A cancelled sheet keeps the current filter. Only choosing 全部 clears it.
Future<void> showBookSourceGroupPicker(
  BuildContext context, {
  required BookSourceGroups groups,
  required int total,
  required String? selected,
  required ValueChanged<String?> onSelected,
}) async {
  final names = groups.names..sort();
  var query = '';
  FocusScope.of(context).unfocus();
  final result = await showModalBottomSheet<String>(
    context: context,
    useSafeArea: true,
    isScrollControlled: true,
    constraints: const BoxConstraints(maxWidth: 600),
    builder: (context) => StatefulBuilder(
      builder: (context, setSheetState) {
        final keyboard = MediaQuery.viewInsetsOf(context).bottom;
        final matches = query.isEmpty
            ? names
            : names
                  .where((name) => sourceGroupKey(name).contains(query))
                  .toList();
        return Padding(
          padding: EdgeInsets.only(bottom: keyboard),
          child: FractionallySizedBox(
            heightFactor: keyboard > 0 ? 1 : .86,
            child: SafeArea(
              top: false,
              child: Column(
                children: [
                  if (keyboard == 0)
                    Padding(
                      padding: const EdgeInsetsDirectional.fromSTEB(
                        20,
                        6,
                        8,
                        4,
                      ),
                      child: Row(
                        children: [
                          Expanded(
                            child: Semantics(
                              header: true,
                              child: Text(
                                '按分组筛选',
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: Theme.of(context).textTheme.titleMedium,
                              ),
                            ),
                          ),
                          IconButton(
                            tooltip: '关闭分组筛选',
                            onPressed: () => Navigator.pop(context),
                            icon: const Icon(Icons.close),
                          ),
                        ],
                      ),
                    ),
                  if (names.isNotEmpty)
                    Padding(
                      key: const ValueKey('group-picker-search'),
                      padding: const EdgeInsets.symmetric(horizontal: 16),
                      child: CupertinoSearchTextField(
                        placeholder: '搜索分组',
                        onChanged: (value) =>
                            setSheetState(() => query = sourceGroupKey(value)),
                      ),
                    ),
                  Expanded(
                    child: ListView.builder(
                      key: ValueKey(query),
                      keyboardDismissBehavior:
                          ScrollViewKeyboardDismissBehavior.onDrag,
                      itemCount: matches.length + 1 + (matches.isEmpty ? 1 : 0),
                      itemBuilder: (context, index) {
                        if (index > 0 && matches.isEmpty) {
                          return Center(
                            child: Semantics(
                              liveRegion: true,
                              child: Text(names.isEmpty ? '暂无分组' : '没有匹配的分组'),
                            ),
                          );
                        }
                        final name = index == 0 ? null : matches[index - 1];
                        final active = sameSourceGroup(selected, name);
                        return ListTile(
                          selected: active,
                          title: Text(
                            name ?? '全部书源',
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                          ),
                          subtitle: Text(
                            '${name == null ? total : groups.urls(name).length} 个书源',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                          ),
                          trailing: active ? const Icon(Icons.check) : null,
                          onTap: () => Navigator.pop(context, name ?? ''),
                        );
                      },
                    ),
                  ),
                ],
              ),
            ),
          ),
        );
      },
    ),
  );
  if (result != null && context.mounted) {
    onSelected(result.isEmpty ? null : result);
  }
}
