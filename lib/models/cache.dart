import 'package:json_annotation/json_annotation.dart';

part 'cache.g.dart';

@JsonSerializable()
class Cache {
  // 缓存键（主键）
  final String key;

  // 缓存值
  final String? value;

  // 创建时间
  @JsonKey(name: 'create_time')
  final int createTime;

  // 过期时间（毫秒）
  @JsonKey(name: 'deadline')
  final int deadline;

  const Cache({
    required this.key,
    this.value,
    required this.createTime,
    this.deadline = 0,
  });

  // 创建新缓存的便利构造函数
  factory Cache.create({required String key, String? value, Duration? ttl}) {
    final now = DateTime.now().millisecondsSinceEpoch;
    final deadline = ttl != null ? now + ttl.inMilliseconds : 0;

    return Cache(key: key, value: value, createTime: now, deadline: deadline);
  }

  factory Cache.fromJson(Map<String, dynamic> json) => _$CacheFromJson(json);

  Map<String, dynamic> toJson() => _$CacheToJson(this);

  Cache copyWith({String? key, String? value, int? createTime, int? deadline}) {
    return Cache(
      key: key ?? this.key,
      value: value ?? this.value,
      createTime: createTime ?? this.createTime,
      deadline: deadline ?? this.deadline,
    );
  }

  // 检查缓存是否已过期
  bool get isExpired {
    if (deadline == 0) {
      return false; // 永不过期
    }
    return DateTime.now().millisecondsSinceEpoch > deadline;
  }

  // 检查缓存是否有效（不为空且未过期）
  bool get isValid => value != null && value!.isNotEmpty && !isExpired;

  // 获取创建时间的DateTime对象
  DateTime get createDateTime =>
      DateTime.fromMillisecondsSinceEpoch(createTime);

  // 获取过期时间的DateTime对象
  DateTime? get deadlineDateTime {
    if (deadline == 0) return null;
    return DateTime.fromMillisecondsSinceEpoch(deadline);
  }

  // 获取剩余有效时间
  Duration? get remainingTime {
    if (deadline == 0) return null;
    final now = DateTime.now().millisecondsSinceEpoch;
    final remaining = deadline - now;
    return remaining > 0 ? Duration(milliseconds: remaining) : Duration.zero;
  }

  // 更新缓存值
  Cache updateValue(String newValue, {Duration? ttl}) {
    final now = DateTime.now().millisecondsSinceEpoch;
    final newDeadline = ttl != null ? now + ttl.inMilliseconds : deadline;

    return copyWith(value: newValue, deadline: newDeadline);
  }

  // 延长过期时间
  Cache extendTtl(Duration extension) {
    if (deadline == 0) return this;
    return copyWith(deadline: deadline + extension.inMilliseconds);
  }

  @override
  String toString() {
    return 'Cache(key: $key, isExpired: $isExpired)';
  }

  @override
  bool operator ==(Object other) {
    if (identical(this, other)) return true;
    return other is Cache && other.key == key;
  }

  @override
  int get hashCode => key.hashCode;
}
