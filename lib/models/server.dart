import 'package:json_annotation/json_annotation.dart';

part 'server.g.dart';

@JsonSerializable()
class Server {
  // ID（主键）
  final int id;

  // 服务器名称
  final String name;

  // 服务器地址
  final String host;

  // 端口
  final int port;

  // 是否启用HTTPS
  @JsonKey(name: 'enable_https')
  final bool enableHttps;

  // 用户名
  final String? username;

  // 密码
  final String? password;

  // 是否启用
  final bool enabled;

  // 最后连接时间
  @JsonKey(name: 'last_connect_time')
  final int lastConnectTime;

  const Server({
    required this.id,
    this.name = '',
    this.host = '',
    this.port = 8080,
    this.enableHttps = false,
    this.username,
    this.password,
    this.enabled = true,
    this.lastConnectTime = 0,
  });

  // 创建新Server的便利构造函数
  factory Server.create({
    required String name,
    required String host,
    int port = 8080,
    bool enableHttps = false,
    String? username,
    String? password,
    bool enabled = true,
  }) {
    return Server(
      id: DateTime.now().millisecondsSinceEpoch,
      name: name,
      host: host,
      port: port,
      enableHttps: enableHttps,
      username: username,
      password: password,
      enabled: enabled,
      lastConnectTime: 0,
    );
  }

  factory Server.fromJson(Map<String, dynamic> json) => _$ServerFromJson(json);

  Map<String, dynamic> toJson() => _$ServerToJson(this);

  Server copyWith({
    int? id,
    String? name,
    String? host,
    int? port,
    bool? enableHttps,
    String? username,
    String? password,
    bool? enabled,
    int? lastConnectTime,
  }) {
    return Server(
      id: id ?? this.id,
      name: name ?? this.name,
      host: host ?? this.host,
      port: port ?? this.port,
      enableHttps: enableHttps ?? this.enableHttps,
      username: username ?? this.username,
      password: password ?? this.password,
      enabled: enabled ?? this.enabled,
      lastConnectTime: lastConnectTime ?? this.lastConnectTime,
    );
  }

  // 获取完整的服务器URL
  String get fullUrl {
    final protocol = enableHttps ? 'https' : 'http';
    return '$protocol://$host:$port';
  }

  // 更新最后连接时间
  Server updateLastConnectTime() {
    return copyWith(lastConnectTime: DateTime.now().millisecondsSinceEpoch);
  }

  // 获取最后连接时间的DateTime对象
  DateTime get lastConnectDateTime =>
      DateTime.fromMillisecondsSinceEpoch(lastConnectTime);

  // 获取格式化的最后连接时间
  String get formattedLastConnectTime {
    if (lastConnectTime == 0) {
      return '从未连接';
    }

    final dateTime = lastConnectDateTime;
    final now = DateTime.now();
    final difference = now.difference(dateTime);

    if (difference.inDays > 0) {
      return '${difference.inDays}天前';
    } else if (difference.inHours > 0) {
      return '${difference.inHours}小时前';
    } else if (difference.inMinutes > 0) {
      return '${difference.inMinutes}分钟前';
    } else {
      return '刚刚';
    }
  }

  // 检查是否需要认证
  bool get requiresAuth => username != null && username!.isNotEmpty;

  // 检查配置是否有效
  bool get isValid =>
      name.isNotEmpty && host.isNotEmpty && port > 0 && port < 65536;

  // 获取显示名称
  String get displayName => enabled ? name : '$name (已禁用)';

  @override
  String toString() {
    return 'Server(id: $id, name: $name, fullUrl: $fullUrl)';
  }

  @override
  bool operator ==(Object other) {
    if (identical(this, other)) return true;
    return other is Server && other.id == id;
  }

  @override
  int get hashCode => id.hashCode;
}
