/// Performance optimization configuration for book source execution
class PerformanceConfig {
  /// JavaScript engine configuration
  final JsEngineConfig jsEngine;

  /// Rule cache configuration
  final RuleCacheConfig ruleCache;

  /// Concurrency control configuration
  final ConcurrencyConfig concurrency;

  /// Timeout control configuration
  final TimeoutConfig timeout;

  /// Performance monitoring configuration
  final MonitoringConfig monitoring;

  const PerformanceConfig({
    this.jsEngine = const JsEngineConfig(),
    this.ruleCache = const RuleCacheConfig(),
    this.concurrency = const ConcurrencyConfig(),
    this.timeout = const TimeoutConfig(),
    this.monitoring = const MonitoringConfig(),
  });

  PerformanceConfig copyWith({
    JsEngineConfig? jsEngine,
    RuleCacheConfig? ruleCache,
    ConcurrencyConfig? concurrency,
    TimeoutConfig? timeout,
    MonitoringConfig? monitoring,
  }) {
    return PerformanceConfig(
      jsEngine: jsEngine ?? this.jsEngine,
      ruleCache: ruleCache ?? this.ruleCache,
      concurrency: concurrency ?? this.concurrency,
      timeout: timeout ?? this.timeout,
      monitoring: monitoring ?? this.monitoring,
    );
  }

  Map<String, dynamic> toJson() => {
    'jsEngine': jsEngine.toJson(),
    'ruleCache': ruleCache.toJson(),
    'concurrency': concurrency.toJson(),
    'timeout': timeout.toJson(),
    'monitoring': monitoring.toJson(),
  };

  factory PerformanceConfig.fromJson(Map<String, dynamic> json) {
    return PerformanceConfig(
      jsEngine: json['jsEngine'] != null
          ? JsEngineConfig.fromJson(json['jsEngine'])
          : const JsEngineConfig(),
      ruleCache: json['ruleCache'] != null
          ? RuleCacheConfig.fromJson(json['ruleCache'])
          : const RuleCacheConfig(),
      concurrency: json['concurrency'] != null
          ? ConcurrencyConfig.fromJson(json['concurrency'])
          : const ConcurrencyConfig(),
      timeout: json['timeout'] != null
          ? TimeoutConfig.fromJson(json['timeout'])
          : const TimeoutConfig(),
      monitoring: json['monitoring'] != null
          ? MonitoringConfig.fromJson(json['monitoring'])
          : const MonitoringConfig(),
    );
  }

  /// Default high performance configuration
  factory PerformanceConfig.highPerformance() {
    return PerformanceConfig(
      jsEngine: JsEngineConfig.highPerformance(),
      ruleCache: RuleCacheConfig.highPerformance(),
      concurrency: ConcurrencyConfig.highPerformance(),
      timeout: TimeoutConfig.aggressive(),
      monitoring: const MonitoringConfig(enabled: true),
    );
  }

  /// Default balanced configuration
  factory PerformanceConfig.balanced() {
    return const PerformanceConfig();
  }

  /// Default power saving configuration
  factory PerformanceConfig.powerSaving() {
    return PerformanceConfig(
      jsEngine: JsEngineConfig.powerSaving(),
      ruleCache: RuleCacheConfig.powerSaving(),
      concurrency: ConcurrencyConfig.powerSaving(),
      timeout: TimeoutConfig.relaxed(),
      monitoring: const MonitoringConfig(enabled: false),
    );
  }
}

/// JavaScript engine configuration
class JsEngineConfig {
  /// Enable JS context pooling
  final bool enablePooling;

  /// Maximum number of JS contexts in pool
  final int poolSize;

  /// Enable compiled script caching
  final bool enableScriptCache;

  /// Maximum number of cached compiled scripts
  final int scriptCacheSize;

  /// Script cache TTL in seconds
  final int scriptCacheTtl;

  /// Enable automatic garbage collection
  final bool enableAutoGc;

  /// GC interval in seconds
  final int gcInterval;

  /// Memory limit per context in MB
  final int memoryLimitMb;

  const JsEngineConfig({
    this.enablePooling = true,
    this.poolSize = 3,
    this.enableScriptCache = true,
    this.scriptCacheSize = 100,
    this.scriptCacheTtl = 3600,
    this.enableAutoGc = true,
    this.gcInterval = 300,
    this.memoryLimitMb = 128,
  });

  factory JsEngineConfig.highPerformance() {
    return const JsEngineConfig(
      enablePooling: true,
      poolSize: 5,
      enableScriptCache: true,
      scriptCacheSize: 200,
      scriptCacheTtl: 7200,
      enableAutoGc: true,
      gcInterval: 600,
      memoryLimitMb: 256,
    );
  }

  factory JsEngineConfig.powerSaving() {
    return const JsEngineConfig(
      enablePooling: true,
      poolSize: 2,
      enableScriptCache: true,
      scriptCacheSize: 50,
      scriptCacheTtl: 1800,
      enableAutoGc: true,
      gcInterval: 180,
      memoryLimitMb: 64,
    );
  }

  JsEngineConfig copyWith({
    bool? enablePooling,
    int? poolSize,
    bool? enableScriptCache,
    int? scriptCacheSize,
    int? scriptCacheTtl,
    bool? enableAutoGc,
    int? gcInterval,
    int? memoryLimitMb,
  }) {
    return JsEngineConfig(
      enablePooling: enablePooling ?? this.enablePooling,
      poolSize: poolSize ?? this.poolSize,
      enableScriptCache: enableScriptCache ?? this.enableScriptCache,
      scriptCacheSize: scriptCacheSize ?? this.scriptCacheSize,
      scriptCacheTtl: scriptCacheTtl ?? this.scriptCacheTtl,
      enableAutoGc: enableAutoGc ?? this.enableAutoGc,
      gcInterval: gcInterval ?? this.gcInterval,
      memoryLimitMb: memoryLimitMb ?? this.memoryLimitMb,
    );
  }

  Map<String, dynamic> toJson() => {
    'enablePooling': enablePooling,
    'poolSize': poolSize,
    'enableScriptCache': enableScriptCache,
    'scriptCacheSize': scriptCacheSize,
    'scriptCacheTtl': scriptCacheTtl,
    'enableAutoGc': enableAutoGc,
    'gcInterval': gcInterval,
    'memoryLimitMb': memoryLimitMb,
  };

  factory JsEngineConfig.fromJson(Map<String, dynamic> json) {
    return JsEngineConfig(
      enablePooling: json['enablePooling'] ?? true,
      poolSize: json['poolSize'] ?? 3,
      enableScriptCache: json['enableScriptCache'] ?? true,
      scriptCacheSize: json['scriptCacheSize'] ?? 100,
      scriptCacheTtl: json['scriptCacheTtl'] ?? 3600,
      enableAutoGc: json['enableAutoGc'] ?? true,
      gcInterval: json['gcInterval'] ?? 300,
      memoryLimitMb: json['memoryLimitMb'] ?? 128,
    );
  }
}

/// Rule cache configuration
class RuleCacheConfig {
  /// Enable rule caching
  final bool enabled;

  /// Maximum cache size (number of rules)
  final int maxSize;

  /// Cache TTL in seconds
  final int ttl;

  /// Enable LRU eviction
  final bool enableLru;

  /// Enable rule precompilation
  final bool enablePrecompile;

  /// Maximum precompiled rules
  final int maxPrecompiled;

  const RuleCacheConfig({
    this.enabled = true,
    this.maxSize = 500,
    this.ttl = 3600,
    this.enableLru = true,
    this.enablePrecompile = true,
    this.maxPrecompiled = 100,
  });

  factory RuleCacheConfig.highPerformance() {
    return const RuleCacheConfig(
      enabled: true,
      maxSize: 1000,
      ttl: 7200,
      enableLru: true,
      enablePrecompile: true,
      maxPrecompiled: 200,
    );
  }

  factory RuleCacheConfig.powerSaving() {
    return const RuleCacheConfig(
      enabled: true,
      maxSize: 200,
      ttl: 1800,
      enableLru: true,
      enablePrecompile: false,
      maxPrecompiled: 50,
    );
  }

  RuleCacheConfig copyWith({
    bool? enabled,
    int? maxSize,
    int? ttl,
    bool? enableLru,
    bool? enablePrecompile,
    int? maxPrecompiled,
  }) {
    return RuleCacheConfig(
      enabled: enabled ?? this.enabled,
      maxSize: maxSize ?? this.maxSize,
      ttl: ttl ?? this.ttl,
      enableLru: enableLru ?? this.enableLru,
      enablePrecompile: enablePrecompile ?? this.enablePrecompile,
      maxPrecompiled: maxPrecompiled ?? this.maxPrecompiled,
    );
  }

  Map<String, dynamic> toJson() => {
    'enabled': enabled,
    'maxSize': maxSize,
    'ttl': ttl,
    'enableLru': enableLru,
    'enablePrecompile': enablePrecompile,
    'maxPrecompiled': maxPrecompiled,
  };

  factory RuleCacheConfig.fromJson(Map<String, dynamic> json) {
    return RuleCacheConfig(
      enabled: json['enabled'] ?? true,
      maxSize: json['maxSize'] ?? 500,
      ttl: json['ttl'] ?? 3600,
      enableLru: json['enableLru'] ?? true,
      enablePrecompile: json['enablePrecompile'] ?? true,
      maxPrecompiled: json['maxPrecompiled'] ?? 100,
    );
  }
}

/// Concurrency control configuration
class ConcurrencyConfig {
  /// Global maximum concurrent requests
  final int globalMaxConcurrent;

  /// Per-source maximum concurrent requests
  final int perSourceMaxConcurrent;

  /// Enable rate limiting
  final bool enableRateLimit;

  /// Rate limit: requests per second
  final int requestsPerSecond;

  /// Enable queue management
  final bool enableQueue;

  /// Maximum queue size
  final int maxQueueSize;

  /// Queue timeout in seconds
  final int queueTimeout;

  const ConcurrencyConfig({
    this.globalMaxConcurrent = 10,
    this.perSourceMaxConcurrent = 3,
    this.enableRateLimit = true,
    this.requestsPerSecond = 5,
    this.enableQueue = true,
    this.maxQueueSize = 100,
    this.queueTimeout = 30,
  });

  factory ConcurrencyConfig.highPerformance() {
    return const ConcurrencyConfig(
      globalMaxConcurrent: 20,
      perSourceMaxConcurrent: 5,
      enableRateLimit: true,
      requestsPerSecond: 10,
      enableQueue: true,
      maxQueueSize: 200,
      queueTimeout: 60,
    );
  }

  factory ConcurrencyConfig.powerSaving() {
    return const ConcurrencyConfig(
      globalMaxConcurrent: 5,
      perSourceMaxConcurrent: 2,
      enableRateLimit: true,
      requestsPerSecond: 3,
      enableQueue: true,
      maxQueueSize: 50,
      queueTimeout: 20,
    );
  }

  ConcurrencyConfig copyWith({
    int? globalMaxConcurrent,
    int? perSourceMaxConcurrent,
    bool? enableRateLimit,
    int? requestsPerSecond,
    bool? enableQueue,
    int? maxQueueSize,
    int? queueTimeout,
  }) {
    return ConcurrencyConfig(
      globalMaxConcurrent: globalMaxConcurrent ?? this.globalMaxConcurrent,
      perSourceMaxConcurrent:
          perSourceMaxConcurrent ?? this.perSourceMaxConcurrent,
      enableRateLimit: enableRateLimit ?? this.enableRateLimit,
      requestsPerSecond: requestsPerSecond ?? this.requestsPerSecond,
      enableQueue: enableQueue ?? this.enableQueue,
      maxQueueSize: maxQueueSize ?? this.maxQueueSize,
      queueTimeout: queueTimeout ?? this.queueTimeout,
    );
  }

  Map<String, dynamic> toJson() => {
    'globalMaxConcurrent': globalMaxConcurrent,
    'perSourceMaxConcurrent': perSourceMaxConcurrent,
    'enableRateLimit': enableRateLimit,
    'requestsPerSecond': requestsPerSecond,
    'enableQueue': enableQueue,
    'maxQueueSize': maxQueueSize,
    'queueTimeout': queueTimeout,
  };

  factory ConcurrencyConfig.fromJson(Map<String, dynamic> json) {
    return ConcurrencyConfig(
      globalMaxConcurrent: json['globalMaxConcurrent'] ?? 10,
      perSourceMaxConcurrent: json['perSourceMaxConcurrent'] ?? 3,
      enableRateLimit: json['enableRateLimit'] ?? true,
      requestsPerSecond: json['requestsPerSecond'] ?? 5,
      enableQueue: json['enableQueue'] ?? true,
      maxQueueSize: json['maxQueueSize'] ?? 100,
      queueTimeout: json['queueTimeout'] ?? 30,
    );
  }
}

/// Timeout control configuration
class TimeoutConfig {
  /// Network request timeout in seconds
  final int networkTimeout;

  /// JavaScript execution timeout in seconds
  final int jsTimeout;

  /// Rule parsing timeout in seconds
  final int ruleParsingTimeout;

  /// Enable automatic retry
  final bool enableRetry;

  /// Maximum retry attempts
  final int maxRetries;

  /// Retry backoff in milliseconds
  final int retryBackoffMs;

  /// Exponential backoff multiplier
  final double backoffMultiplier;

  const TimeoutConfig({
    this.networkTimeout = 30,
    this.jsTimeout = 10,
    this.ruleParsingTimeout = 5,
    this.enableRetry = true,
    this.maxRetries = 3,
    this.retryBackoffMs = 1000,
    this.backoffMultiplier = 2.0,
  });

  factory TimeoutConfig.aggressive() {
    return const TimeoutConfig(
      networkTimeout: 15,
      jsTimeout: 5,
      ruleParsingTimeout: 3,
      enableRetry: true,
      maxRetries: 2,
      retryBackoffMs: 500,
      backoffMultiplier: 1.5,
    );
  }

  factory TimeoutConfig.relaxed() {
    return const TimeoutConfig(
      networkTimeout: 60,
      jsTimeout: 20,
      ruleParsingTimeout: 10,
      enableRetry: true,
      maxRetries: 5,
      retryBackoffMs: 2000,
      backoffMultiplier: 2.5,
    );
  }

  TimeoutConfig copyWith({
    int? networkTimeout,
    int? jsTimeout,
    int? ruleParsingTimeout,
    bool? enableRetry,
    int? maxRetries,
    int? retryBackoffMs,
    double? backoffMultiplier,
  }) {
    return TimeoutConfig(
      networkTimeout: networkTimeout ?? this.networkTimeout,
      jsTimeout: jsTimeout ?? this.jsTimeout,
      ruleParsingTimeout: ruleParsingTimeout ?? this.ruleParsingTimeout,
      enableRetry: enableRetry ?? this.enableRetry,
      maxRetries: maxRetries ?? this.maxRetries,
      retryBackoffMs: retryBackoffMs ?? this.retryBackoffMs,
      backoffMultiplier: backoffMultiplier ?? this.backoffMultiplier,
    );
  }

  Map<String, dynamic> toJson() => {
    'networkTimeout': networkTimeout,
    'jsTimeout': jsTimeout,
    'ruleParsingTimeout': ruleParsingTimeout,
    'enableRetry': enableRetry,
    'maxRetries': maxRetries,
    'retryBackoffMs': retryBackoffMs,
    'backoffMultiplier': backoffMultiplier,
  };

  factory TimeoutConfig.fromJson(Map<String, dynamic> json) {
    return TimeoutConfig(
      networkTimeout: json['networkTimeout'] ?? 30,
      jsTimeout: json['jsTimeout'] ?? 10,
      ruleParsingTimeout: json['ruleParsingTimeout'] ?? 5,
      enableRetry: json['enableRetry'] ?? true,
      maxRetries: json['maxRetries'] ?? 3,
      retryBackoffMs: json['retryBackoffMs'] ?? 1000,
      backoffMultiplier: json['backoffMultiplier'] ?? 2.0,
    );
  }
}

/// Performance monitoring configuration
class MonitoringConfig {
  /// Enable monitoring
  final bool enabled;

  /// Enable execution time tracking
  final bool trackExecutionTime;

  /// Enable memory usage tracking
  final bool trackMemory;

  /// Enable network metrics tracking
  final bool trackNetwork;

  /// Enable detailed logging
  final bool enableDetailedLogs;

  /// History retention in hours
  final int historyRetentionHours;

  const MonitoringConfig({
    this.enabled = true,
    this.trackExecutionTime = true,
    this.trackMemory = true,
    this.trackNetwork = true,
    this.enableDetailedLogs = false,
    this.historyRetentionHours = 24,
  });

  MonitoringConfig copyWith({
    bool? enabled,
    bool? trackExecutionTime,
    bool? trackMemory,
    bool? trackNetwork,
    bool? enableDetailedLogs,
    int? historyRetentionHours,
  }) {
    return MonitoringConfig(
      enabled: enabled ?? this.enabled,
      trackExecutionTime: trackExecutionTime ?? this.trackExecutionTime,
      trackMemory: trackMemory ?? this.trackMemory,
      trackNetwork: trackNetwork ?? this.trackNetwork,
      enableDetailedLogs: enableDetailedLogs ?? this.enableDetailedLogs,
      historyRetentionHours:
          historyRetentionHours ?? this.historyRetentionHours,
    );
  }

  Map<String, dynamic> toJson() => {
    'enabled': enabled,
    'trackExecutionTime': trackExecutionTime,
    'trackMemory': trackMemory,
    'trackNetwork': trackNetwork,
    'enableDetailedLogs': enableDetailedLogs,
    'historyRetentionHours': historyRetentionHours,
  };

  factory MonitoringConfig.fromJson(Map<String, dynamic> json) {
    return MonitoringConfig(
      enabled: json['enabled'] ?? true,
      trackExecutionTime: json['trackExecutionTime'] ?? true,
      trackMemory: json['trackMemory'] ?? true,
      trackNetwork: json['trackNetwork'] ?? true,
      enableDetailedLogs: json['enableDetailedLogs'] ?? false,
      historyRetentionHours: json['historyRetentionHours'] ?? 24,
    );
  }
}
