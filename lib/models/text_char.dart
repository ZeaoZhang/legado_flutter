/// 单个字符的渲染信息
class TextChar {
  final String char;
  final double x;
  final double y;
  final double width;
  final double height;
  final bool isSelected;
  final int index;

  const TextChar({
    required this.char,
    required this.x,
    required this.y,
    required this.width,
    required this.height,
    this.isSelected = false,
    required this.index,
  });

  TextChar copyWith({
    String? char,
    double? x,
    double? y,
    double? width,
    double? height,
    bool? isSelected,
    int? index,
  }) {
    return TextChar(
      char: char ?? this.char,
      x: x ?? this.x,
      y: y ?? this.y,
      width: width ?? this.width,
      height: height ?? this.height,
      isSelected: isSelected ?? this.isSelected,
      index: index ?? this.index,
    );
  }

  bool get isEmptyLine => char == '\n';
  bool get isSpace => char == ' ' || char == '\t';

  @override
  String toString() {
    return 'TextChar(char: $char, x: $x, y: $y, w: $width, h: $height, index: $index)';
  }
}
