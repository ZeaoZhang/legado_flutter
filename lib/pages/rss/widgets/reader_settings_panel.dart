import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import 'package:legado_ios/models/rss_reader_settings.dart';
import 'package:legado_ios/providers/rss_reader_settings_provider.dart';

const _presets = [
  (title: '紧凑', font: 15.0, line: 1.45),
  (title: '标准', font: 16.0, line: 1.60),
  (title: '沉浸', font: 18.0, line: 1.85),
];

/// Adjustments apply to the article immediately and are saved automatically.
class ReaderSettingsPanel extends StatelessWidget {
  const ReaderSettingsPanel({super.key});

  @override
  Widget build(BuildContext context) {
    final provider = context.watch<RssReaderSettingsProvider>();
    final settings = provider.settings;
    final base = Theme.of(context);
    final dark = settings.darkMode || base.brightness == Brightness.dark;
    final theme = dark && base.brightness != Brightness.dark
        ? ThemeData.dark(useMaterial3: base.useMaterial3).copyWith(
            platform: base.platform,
            textTheme: ThemeData.dark().textTheme.apply(
              fontFamily: base.textTheme.bodyMedium?.fontFamily,
            ),
          )
        : base;
    final scheme = theme.colorScheme;
    return Theme(
      data: theme,
      child: Material(
        color: scheme.surface,
        borderRadius: const BorderRadius.vertical(top: Radius.circular(24)),
        clipBehavior: Clip.antiAlias,
        child: SafeArea(
          top: false,
          child: ConstrainedBox(
            constraints: BoxConstraints(
              maxHeight: MediaQuery.sizeOf(context).height * .82,
            ),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Center(
                  child: Container(
                    margin: const EdgeInsets.only(top: 8),
                    width: 28,
                    height: 3,
                    decoration: BoxDecoration(
                      color: scheme.outlineVariant,
                      borderRadius: BorderRadius.circular(8),
                    ),
                  ),
                ),
                Padding(
                  padding: const EdgeInsetsDirectional.fromSTEB(20, 4, 8, 2),
                  child: Row(
                    children: [
                      Expanded(
                        child: Semantics(
                          header: true,
                          child: Text(
                            '阅读偏好',
                            style: theme.textTheme.titleMedium?.copyWith(
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                        ),
                      ),
                      IconButton(
                        tooltip: '关闭阅读设置',
                        onPressed: () => Navigator.of(context).pop(),
                        icon: const Icon(Icons.close_rounded),
                      ),
                    ],
                  ),
                ),
                const Divider(height: 1),
                Flexible(
                  child: SingleChildScrollView(
                    padding: const EdgeInsets.fromLTRB(18, 10, 18, 16),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        _Adjustment(
                          label: '字号',
                          value: settings.fontSize,
                          precision: 0,
                          min: 12,
                          max: 32,
                          step: 1,
                          onChange: (number) => provider.updateSettings(
                            provider.settings.copyWith(fontSize: number),
                          ),
                        ),
                        const Divider(height: 1),
                        _Adjustment(
                          label: '行距',
                          value: settings.lineHeight,
                          precision: 2,
                          min: 1,
                          max: 3,
                          step: .1,
                          onChange: (number) => provider.updateSettings(
                            provider.settings.copyWith(lineHeight: number),
                          ),
                        ),
                        const Divider(height: 1),
                        const SizedBox(height: 12),
                        Text('阅读主题', style: theme.textTheme.labelLarge),
                        const SizedBox(height: 4),
                        Wrap(
                          spacing: 8,
                          runSpacing: 6,
                          children: [
                            ChoiceChip(
                              label: const Text('跟随系统'),
                              selected: !settings.darkMode,
                              onSelected: (_) => provider.updateSettings(
                                provider.settings.copyWith(darkMode: false),
                              ),
                            ),
                            ChoiceChip(
                              label: const Text('深色', semanticsLabel: '强制深色'),
                              selected: settings.darkMode,
                              onSelected: (_) => provider.updateSettings(
                                provider.settings.copyWith(darkMode: true),
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 10),
                        Text('排版预设', style: theme.textTheme.labelLarge),
                        const SizedBox(height: 4),
                        Wrap(
                          spacing: 8,
                          runSpacing: 6,
                          children: [
                            for (final preset in _presets)
                              ChoiceChip(
                                label: Text(preset.title),
                                labelPadding: const EdgeInsets.symmetric(
                                  horizontal: 3,
                                ),
                                selected:
                                    (settings.fontSize - preset.font).abs() <
                                        .01 &&
                                    (settings.lineHeight - preset.line).abs() <
                                        .01,
                                onSelected: (_) => provider.updateSettings(
                                  provider.settings.copyWith(
                                    fontSize: preset.font,
                                    lineHeight: preset.line,
                                  ),
                                ),
                              ),
                          ],
                        ),
                        const SizedBox(height: 12),
                        _ReadingPreview(settings: settings),
                        Align(
                          alignment: AlignmentDirectional.centerEnd,
                          child: TextButton(
                            onPressed: () => provider.reset(),
                            child: const Text('恢复默认'),
                          ),
                        ),
                      ],
                    ),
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

class _Adjustment extends StatelessWidget {
  const _Adjustment({
    required this.label,
    required this.value,
    required this.precision,
    required this.min,
    required this.max,
    required this.step,
    required this.onChange,
  });

  final String label;
  final double value, min, max, step;
  final int precision;
  final ValueChanged<double> onChange;

  void _change(double delta) {
    onChange(((value + delta).clamp(min, max) * 100).round() / 100);
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final increases = value < max - .0001;
    final decreases = value > min + .0001;
    return Row(
      children: [
        Expanded(child: Text(label, style: theme.textTheme.titleSmall)),
        IconButton(
          tooltip: '减小$label',
          onPressed: decreases ? () => _change(-step) : null,
          icon: const Icon(Icons.remove_rounded),
        ),
        Semantics(
          label: '$label ${value.toStringAsFixed(precision)}',
          excludeSemantics: true,
          child: ConstrainedBox(
            constraints: const BoxConstraints(minWidth: 72),
            child: Text(
              value.toStringAsFixed(precision),
              textAlign: TextAlign.center,
              style: theme.textTheme.bodyMedium?.copyWith(
                fontFeatures: const [FontFeature.tabularFigures()],
              ),
            ),
          ),
        ),
        IconButton(
          tooltip: '增大$label',
          onPressed: increases ? () => _change(step) : null,
          icon: const Icon(Icons.add_rounded),
        ),
      ],
    );
  }
}

class _ReadingPreview extends StatelessWidget {
  const _ReadingPreview({required this.settings});
  final RssReaderSettings settings;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    return DecoratedBox(
      decoration: BoxDecoration(
        color: scheme.surfaceContainerHighest.withValues(alpha: .55),
        borderRadius: BorderRadius.circular(14),
      ),
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              '预览',
              style: theme.textTheme.labelMedium?.copyWith(
                color: scheme.onSurfaceVariant,
              ),
            ),
            const SizedBox(height: 6),
            Text(
              '把目光留给文字。\n从这一行，读到下一行。',
              style: theme.textTheme.bodyMedium?.copyWith(
                fontSize: settings.fontSize,
                height: settings.lineHeight,
                fontFamily: settings.fontFamily == 'system'
                    ? null
                    : settings.fontFamily,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

void showReaderSettingsPanel(BuildContext context) {
  final provider = context.read<RssReaderSettingsProvider>();
  showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    backgroundColor: Colors.transparent,
    constraints: const BoxConstraints(maxWidth: 500),
    builder: (_) => ChangeNotifierProvider.value(
      value: provider,
      child: const ReaderSettingsPanel(),
    ),
  );
}
