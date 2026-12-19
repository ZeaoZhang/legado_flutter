/// Canonical typography presets shared by reader configuration and UI.
enum ReaderTypographyPreset {
  compact(
    '紧凑',
    ReaderTypographyPresetValues(
      textSize: 18,
      lineSpacing: 1.45,
      letterSpacing: 0.0,
      paragraphSpacing: 4.0,
      paddingHorizontal: 16,
      paddingTop: 10,
      paddingBottom: 24,
    ),
  ),
  standard(
    '标准',
    ReaderTypographyPresetValues(
      textSize: 20,
      lineSpacing: 1.60,
      letterSpacing: 0.2,
      paragraphSpacing: 6.0,
      paddingHorizontal: 20,
      paddingTop: 12,
      paddingBottom: 34,
    ),
  ),
  relaxed(
    '舒展',
    ReaderTypographyPresetValues(
      textSize: 22,
      lineSpacing: 1.75,
      letterSpacing: 0.3,
      paragraphSpacing: 10.0,
      paddingHorizontal: 24,
      paddingTop: 16,
      paddingBottom: 44,
    ),
  );

  const ReaderTypographyPreset(this.label, this.presetValues);

  final String label;
  final ReaderTypographyPresetValues presetValues;
}

/// Dependency-free values applied by a [ReaderTypographyPreset].
class ReaderTypographyPresetValues {
  const ReaderTypographyPresetValues({
    required this.textSize,
    required this.lineSpacing,
    required this.letterSpacing,
    required this.paragraphSpacing,
    required this.paddingHorizontal,
    required this.paddingTop,
    required this.paddingBottom,
  });

  final int textSize;
  final double lineSpacing;
  final double letterSpacing;
  final double paragraphSpacing;
  final double paddingHorizontal;
  final double paddingTop;
  final double paddingBottom;
}
