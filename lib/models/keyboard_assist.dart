import 'package:json_annotation/json_annotation.dart';

part 'keyboard_assist.g.dart';

@JsonSerializable()
class KeyboardAssist {
  // ID（主键）
  final int id;

  // 键类型
  final String type;

  // 键值
  final String key;

  // 键值名称
  final String value;

  // 序号
  @JsonKey(name: 'serial_number')
  final int serialNumber;

  const KeyboardAssist({
    required this.id,
    this.type = '',
    this.key = '',
    this.value = '',
    this.serialNumber = 0,
  });

  // 创建新KeyboardAssist的便利构造函数
  factory KeyboardAssist.create({
    required String type,
    required String key,
    required String value,
    int serialNumber = 0,
  }) {
    return KeyboardAssist(
      id: DateTime.now().millisecondsSinceEpoch,
      type: type,
      key: key,
      value: value,
      serialNumber: serialNumber,
    );
  }

  factory KeyboardAssist.fromJson(Map<String, dynamic> json) =>
      _$KeyboardAssistFromJson(json);

  Map<String, dynamic> toJson() => _$KeyboardAssistToJson(this);

  KeyboardAssist copyWith({
    int? id,
    String? type,
    String? key,
    String? value,
    int? serialNumber,
  }) {
    return KeyboardAssist(
      id: id ?? this.id,
      type: type ?? this.type,
      key: key ?? this.key,
      value: value ?? this.value,
      serialNumber: serialNumber ?? this.serialNumber,
    );
  }

  // 检查是否有效
  bool get isValid => type.isNotEmpty && key.isNotEmpty && value.isNotEmpty;

  // 获取显示名称
  String get displayName => '$value ($key)';

  @override
  String toString() {
    return 'KeyboardAssist(id: $id, type: $type, key: $key, value: $value)';
  }

  @override
  bool operator ==(Object other) {
    if (identical(this, other)) return true;
    return other is KeyboardAssist && other.id == id;
  }

  @override
  int get hashCode => id.hashCode;
}
