import 'package:dio/dio.dart';

/// Debug step for tracking execution flow
class DebugStep {
  final String id;
  final String stepType;
  final String description;
  final DateTime startTime;
  final DateTime? endTime;
  final String status; // pending, running, success, failed, skipped
  final String? error;
  final Map<String, dynamic>? data;
  final List<String> logs;
  final NetworkTrace? networkTrace;
  final Map<String, dynamic> variables;

  DebugStep({
    required this.id,
    required this.stepType,
    required this.description,
    required this.startTime,
    this.endTime,
    this.status = 'pending',
    this.error,
    this.data,
    List<String>? logs,
    this.networkTrace,
    Map<String, dynamic>? variables,
  }) : logs = logs ?? [],
       variables = variables ?? {};

  Duration? get duration => endTime?.difference(startTime);

  DebugStep copyWith({
    String? id,
    String? stepType,
    String? description,
    DateTime? startTime,
    DateTime? endTime,
    String? status,
    String? error,
    Map<String, dynamic>? data,
    List<String>? logs,
    NetworkTrace? networkTrace,
    Map<String, dynamic>? variables,
  }) {
    return DebugStep(
      id: id ?? this.id,
      stepType: stepType ?? this.stepType,
      description: description ?? this.description,
      startTime: startTime ?? this.startTime,
      endTime: endTime ?? this.endTime,
      status: status ?? this.status,
      error: error ?? this.error,
      data: data,
      logs: logs ?? this.logs,
      networkTrace: networkTrace ?? this.networkTrace,
      variables: variables ?? this.variables,
    );
  }

  Map<String, dynamic> toJson() => {
    'id': id,
    'stepType': stepType,
    'description': description,
    'startTime': startTime.millisecondsSinceEpoch,
    'endTime': endTime?.millisecondsSinceEpoch,
    'status': status,
    'error': error,
    'data': data,
    'logs': logs,
    'networkTrace': networkTrace?.toJson(),
    'variables': variables,
  };

  factory DebugStep.fromJson(Map<String, dynamic> json) => DebugStep(
    id: json['id'],
    stepType: json['stepType'],
    description: json['description'],
    startTime: DateTime.fromMillisecondsSinceEpoch(json['startTime']),
    endTime: json['endTime'] != null
        ? DateTime.fromMillisecondsSinceEpoch(json['endTime'])
        : null,
    status: json['status'] ?? 'pending',
    error: json['error'],
    data: json['data']?.cast<String, dynamic>(),
    logs: (json['logs'] as List?)?.cast<String>() ?? [],
    networkTrace: json['networkTrace'] != null
        ? NetworkTrace.fromJson(json['networkTrace'])
        : null,
    variables: json['variables']?.cast<String, dynamic>() ?? {},
  );
}

/// Network trace for HTTP requests
class NetworkTrace {
  final String id;
  final String method;
  final String url;
  final Map<String, dynamic> requestHeaders;
  final dynamic requestBody;
  final DateTime requestTime;
  final int? statusCode;
  final Map<String, dynamic>? responseHeaders;
  final dynamic responseBody;
  final DateTime? responseTime;
  final String? error;
  final List<NetworkRedirect> redirects;

  NetworkTrace({
    required this.id,
    required this.method,
    required this.url,
    required this.requestHeaders,
    this.requestBody,
    required this.requestTime,
    this.statusCode,
    this.responseHeaders,
    this.responseBody,
    this.responseTime,
    this.error,
    List<NetworkRedirect>? redirects,
  }) : redirects = redirects ?? [];

  Duration? get duration => responseTime?.difference(requestTime);

  bool get isSuccess =>
      statusCode != null && statusCode! >= 200 && statusCode! < 300;

  String get responseBodyPreview {
    if (responseBody == null) return '';
    final str = responseBody.toString();
    if (str.length > 500) {
      return '${str.substring(0, 500)}...';
    }
    return str;
  }

  Map<String, dynamic> toJson() => {
    'id': id,
    'method': method,
    'url': url,
    'requestHeaders': requestHeaders,
    'requestBody': requestBody,
    'requestTime': requestTime.millisecondsSinceEpoch,
    'statusCode': statusCode,
    'responseHeaders': responseHeaders,
    'responseBody': responseBody,
    'responseTime': responseTime?.millisecondsSinceEpoch,
    'error': error,
    'redirects': redirects.map((r) => r.toJson()).toList(),
  };

  factory NetworkTrace.fromJson(Map<String, dynamic> json) => NetworkTrace(
    id: json['id'],
    method: json['method'],
    url: json['url'],
    requestHeaders: json['requestHeaders']?.cast<String, dynamic>() ?? {},
    requestBody: json['requestBody'],
    requestTime: DateTime.fromMillisecondsSinceEpoch(json['requestTime']),
    statusCode: json['statusCode'],
    responseHeaders: json['responseHeaders']?.cast<String, dynamic>(),
    responseBody: json['responseBody'],
    responseTime: json['responseTime'] != null
        ? DateTime.fromMillisecondsSinceEpoch(json['responseTime'])
        : null,
    error: json['error'],
    redirects:
        (json['redirects'] as List?)
            ?.map((r) => NetworkRedirect.fromJson(r))
            .toList() ??
        [],
  );

  factory NetworkTrace.fromRequest({
    required String id,
    required RequestOptions options,
    DateTime? timestamp,
  }) {
    return NetworkTrace(
      id: id,
      method: options.method,
      url: options.uri.toString(),
      requestHeaders: options.headers.cast<String, dynamic>(),
      requestBody: options.data,
      requestTime: timestamp ?? DateTime.now(),
    );
  }

  NetworkTrace copyWithResponse({
    int? statusCode,
    Map<String, dynamic>? responseHeaders,
    dynamic responseBody,
    DateTime? responseTime,
    String? error,
  }) {
    return NetworkTrace(
      id: id,
      method: method,
      url: url,
      requestHeaders: requestHeaders,
      requestBody: requestBody,
      requestTime: requestTime,
      statusCode: statusCode ?? this.statusCode,
      responseHeaders: responseHeaders ?? this.responseHeaders,
      responseBody: responseBody ?? this.responseBody,
      responseTime: responseTime ?? this.responseTime,
      error: error ?? this.error,
      redirects: redirects,
    );
  }
}

/// Network redirect information
class NetworkRedirect {
  final String from;
  final String to;
  final int statusCode;
  final DateTime timestamp;

  NetworkRedirect({
    required this.from,
    required this.to,
    required this.statusCode,
    required this.timestamp,
  });

  Map<String, dynamic> toJson() => {
    'from': from,
    'to': to,
    'statusCode': statusCode,
    'timestamp': timestamp.millisecondsSinceEpoch,
  };

  factory NetworkRedirect.fromJson(Map<String, dynamic> json) =>
      NetworkRedirect(
        from: json['from'],
        to: json['to'],
        statusCode: json['statusCode'],
        timestamp: DateTime.fromMillisecondsSinceEpoch(json['timestamp']),
      );
}

/// Debug variable for tracking runtime state
class DebugVariable {
  final String name;
  final dynamic value;
  final String type;
  final bool isExpandable;
  final List<DebugVariable>? children;

  DebugVariable({
    required this.name,
    required this.value,
    required this.type,
    this.isExpandable = false,
    this.children,
  });

  String get displayValue {
    if (value == null) return 'null';
    if (value is String) return '"$value"';
    if (value is List) return 'List(${value.length})';
    if (value is Map) return 'Map(${value.length})';
    return value.toString();
  }

  Map<String, dynamic> toJson() => {
    'name': name,
    'value': value,
    'type': type,
    'isExpandable': isExpandable,
    'children': children?.map((c) => c.toJson()).toList(),
  };

  factory DebugVariable.fromJson(Map<String, dynamic> json) => DebugVariable(
    name: json['name'],
    value: json['value'],
    type: json['type'],
    isExpandable: json['isExpandable'] ?? false,
    children: (json['children'] as List?)
        ?.map((c) => DebugVariable.fromJson(c))
        .toList(),
  );

  static DebugVariable fromValue(String name, dynamic value) {
    if (value == null) {
      return DebugVariable(name: name, value: null, type: 'null');
    } else if (value is String) {
      return DebugVariable(name: name, value: value, type: 'String');
    } else if (value is num) {
      return DebugVariable(
        name: name,
        value: value,
        type: value is int ? 'int' : 'double',
      );
    } else if (value is bool) {
      return DebugVariable(name: name, value: value, type: 'bool');
    } else if (value is List) {
      final children = <DebugVariable>[];
      for (var i = 0; i < value.length; i++) {
        children.add(fromValue('[$i]', value[i]));
      }
      return DebugVariable(
        name: name,
        value: value,
        type: 'List',
        isExpandable: true,
        children: children,
      );
    } else if (value is Map) {
      final children = <DebugVariable>[];
      value.forEach((key, val) {
        children.add(fromValue(key.toString(), val));
      });
      return DebugVariable(
        name: name,
        value: value,
        type: 'Map',
        isExpandable: true,
        children: children,
      );
    } else {
      return DebugVariable(
        name: name,
        value: value.toString(),
        type: value.runtimeType.toString(),
      );
    }
  }
}

/// Breakpoint for step debugging
class DebugBreakpoint {
  final String id;
  final String stepType;
  final bool enabled;
  final String? condition;

  DebugBreakpoint({
    required this.id,
    required this.stepType,
    this.enabled = true,
    this.condition,
  });

  DebugBreakpoint copyWith({
    String? id,
    String? stepType,
    bool? enabled,
    String? condition,
  }) {
    return DebugBreakpoint(
      id: id ?? this.id,
      stepType: stepType ?? this.stepType,
      enabled: enabled ?? this.enabled,
      condition: condition ?? this.condition,
    );
  }

  Map<String, dynamic> toJson() => {
    'id': id,
    'stepType': stepType,
    'enabled': enabled,
    'condition': condition,
  };

  factory DebugBreakpoint.fromJson(Map<String, dynamic> json) =>
      DebugBreakpoint(
        id: json['id'],
        stepType: json['stepType'],
        enabled: json['enabled'] ?? true,
        condition: json['condition'],
      );
}
