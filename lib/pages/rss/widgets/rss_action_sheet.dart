import 'package:flutter/material.dart';

/// A small command surface used by the RSS home, article list and subscriptions.
Future<T?> showRssActionSheet<T>(
  BuildContext context, {
  required String title,
  required List<Widget> children,
}) {
  return showModalBottomSheet<T>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    showDragHandle: true,
    constraints: const BoxConstraints(maxWidth: 500),
    builder: (context) => SafeArea(
      top: false,
      child: ConstrainedBox(
        constraints: BoxConstraints(
          maxHeight: MediaQuery.sizeOf(context).height * 0.78,
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Padding(
              padding: const EdgeInsetsDirectional.fromSTEB(20, 0, 8, 6),
              child: Row(
                children: [
                  Expanded(
                    child: Semantics(
                      header: true,
                      child: Text(
                        title,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: Theme.of(context).textTheme.titleMedium,
                      ),
                    ),
                  ),
                  IconButton(
                    tooltip: '关闭菜单',
                    onPressed: () => Navigator.of(context).pop(),
                    icon: const Icon(Icons.close_rounded),
                  ),
                ],
              ),
            ),
            const Divider(height: 1),
            Flexible(
              child: SingleChildScrollView(
                padding: const EdgeInsets.fromLTRB(8, 6, 8, 12),
                child: Column(children: children),
              ),
            ),
          ],
        ),
      ),
    ),
  );
}

class RssSheetAction<T> extends StatelessWidget {
  const RssSheetAction({
    super.key,
    required this.value,
    required this.label,
    required this.icon,
    this.enabled = true,
    this.selected,
  });

  final T value;
  final String label;
  final IconData icon;
  final bool enabled;
  final bool? selected;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Semantics(
      selected: selected,
      child: ListTile(
        minTileHeight: 48,
        contentPadding: const EdgeInsets.symmetric(horizontal: 12),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
        enabled: enabled,
        selected: selected ?? false,
        selectedTileColor: scheme.primaryContainer.withValues(alpha: 0.45),
        leading: Icon(icon, size: 21),
        title: Text(label),
        trailing: selected == true ? const Icon(Icons.check_rounded) : null,
        onTap: enabled ? () => Navigator.of(context).pop<T>(value) : null,
      ),
    );
  }
}

class RssSheetSection extends StatelessWidget {
  const RssSheetSection(this.title, {super.key});
  final String title;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Align(
      alignment: AlignmentDirectional.centerStart,
      child: Padding(
        padding: const EdgeInsetsDirectional.fromSTEB(12, 12, 12, 4),
        child: Semantics(
          header: true,
          child: Text(
            title,
            style: theme.textTheme.labelMedium?.copyWith(
              color: theme.colorScheme.onSurfaceVariant,
            ),
          ),
        ),
      ),
    );
  }
}

/// An icon and a wrapping label for desktop and mobile anchored overflow menus.
class RssMenuLabel extends StatelessWidget {
  const RssMenuLabel(this.icon, this.label, {super.key});
  final IconData icon;
  final String label;

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        Icon(icon, size: 20, color: DefaultTextStyle.of(context).style.color),
        const SizedBox(width: 12),
        Flexible(child: Text(label)),
      ],
    );
  }
}
