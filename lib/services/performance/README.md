# Performance Optimization Service

## Overview

The Performance Optimization Service provides comprehensive performance enhancements for book source execution in the Legado iOS app. It includes JavaScript engine optimization, rule caching, concurrency control, timeout management, and performance monitoring.

## Architecture

```
PerformanceOptimizationService (Main Service)
├── OptimizedJsEngine (JavaScript Optimization)
│   ├── Context Pooling
│   └── Script Caching (LRU)
├── RuleCacheService (Rule Caching)
│   ├── Parsed Rule Cache
│   └── Rule Precompilation
├── ConcurrencyManager (Concurrency Control)
│   ├── Global Limiting
│   ├── Per-Source Limiting
│   └── Rate Limiting
├── TimeoutController (Timeout Management)
│   ├── Network Timeouts
│   ├── JS Execution Timeouts
│   └── Retry with Backoff
└── PerformanceMonitor (Metrics Collection)
    ├── Execution Time Tracking
    ├── Memory Usage Tracking
    └── Network Metrics Tracking
```

## Components

### 1. PerformanceConfig Model

Configuration model with 5 sub-configurations:

- **JsEngineConfig**: JS context pooling and script caching
- **RuleCacheConfig**: Rule caching and precompilation
- **ConcurrencyConfig**: Concurrency and rate limiting
- **TimeoutConfig**: Timeouts and retry logic
- **MonitoringConfig**: Performance monitoring settings

Predefined profiles:
- `PerformanceConfig.highPerformance()` - Maximum performance
- `PerformanceConfig.balanced()` - Default balanced settings
- `PerformanceConfig.powerSaving()` - Battery-efficient settings

### 2. OptimizedJsEngine

**Features:**
- Context pooling (reusable JS contexts)
- Compiled script caching with LRU eviction
- Automatic garbage collection
- Context recycling based on usage count
- Performance metrics (cache hit rate, avg execution time)

**Key Methods:**
```dart
Future<dynamic> execute(String script, List<dynamic> args, {Duration? timeout})
void clearCache()
Future<void> warmUpCache(List<String> scripts)
Map<String, dynamic> getStatistics()
```

### 3. RuleCacheService

**Features:**
- LRU cache for parsed rules
- Rule precompilation and optimization
- Type-specific optimizations (search, bookInfo, toc, content)
- Cache validation and expiry
- Performance metrics

**Key Methods:**
```dart
CachedRule getRule(String rule, RuleType type)
Future<void> precompileRules(Map<String, RuleType> rules)
Future<void> warmUpCache(Map<String, dynamic> bookSourceRules)
void clearCache()
```

### 4. ConcurrencyManager

**Features:**
- Global concurrent request limiting
- Per-source concurrent request limiting
- Rate limiting (requests per second)
- Task queue management
- Queue timeout handling
- Performance metrics

**Key Methods:**
```dart
Future<T> execute<T>({
  required String sourceId,
  required Future<T> Function() task,
  String? taskId,
  Duration? timeout,
})
void clearQueue()
Map<String, dynamic> getStatistics()
```

### 5. TimeoutController

**Features:**
- Network request timeouts
- JavaScript execution timeouts
- Rule parsing timeouts
- Automatic retry with exponential backoff
- Retry statistics

**Key Methods:**
```dart
Future<T> executeNetwork<T>({required Future<T> Function() operation})
Future<T> executeJs<T>({required Future<T> Function() operation})
Future<T> executeRuleParsing<T>({required Future<T> Function() operation})
```

### 6. PerformanceMonitor

**Features:**
- Execution time tracking per operation
- Memory usage tracking
- Network metrics tracking
- Success rate monitoring
- Detailed and aggregated statistics
- Metric history with automatic cleanup

**Key Methods:**
```dart
void recordMetric({...})
Stopwatch startMeasurement(String operation)
void endMeasurement(String operation, Stopwatch stopwatch, {...})
Future<T> measureAsync<T>(String operation, Future<T> Function() action)
Map<String, dynamic> getOverallStats()
```

### 7. PerformanceOptimizationService

**Main service that integrates all components.**

**Key Methods:**
```dart
Future<void> initialize({PerformanceConfig? config})
Future<T> executeJs<T>({required String script, required List<dynamic> args, ...})
Future<T> executeNetwork<T>({required Future<T> Function() operation, ...})
CachedRule getRule(String rule, RuleType type)
Future<void> warmUpCaches({...})
Future<void> updateConfig(PerformanceConfig config)
Map<String, dynamic> getStatistics()
Map<String, dynamic> getPerformanceReport()
void clearAllCaches()
```

## Usage

### 1. Initialize the Service

```dart
import 'package:legado_ios/services/performance/performance_optimization_service.dart';
import 'package:legado_ios/models/performance_config.dart';

// In your app initialization
final perfService = PerformanceOptimizationService.instance;
await perfService.initialize(
  config: PerformanceConfig.balanced(), // or highPerformance() / powerSaving()
);
```

### 2. Execute JavaScript with Optimizations

```dart
// Execute JS with context pooling and caching
final result = await perfService.executeJs<List<dynamic>>(
  script: searchRuleScript,
  args: [htmlContent, baseUrl, ruleConfig],
  sourceId: 'source_123', // For concurrency control
  operation: 'book_search',
);
```

### 3. Execute Network Requests with Optimizations

```dart
// Execute network request with concurrency control and timeout
final response = await perfService.executeNetwork<String>(
  operation: () async {
    return await httpClient.get(url);
  },
  sourceId: 'source_123',
  operationName: 'fetch_book_list',
);
```

### 4. Use Rule Cache

```dart
// Get cached and optimized rule
final cachedRule = perfService.getRule(
  searchRule.bookList!,
  RuleType.search,
);

// Use compiled rule if available
final ruleToUse = cachedRule.compiledRule ?? cachedRule.originalRule;
```

### 5. Warm Up Caches

```dart
// Warm up caches with book source rules
await perfService.warmUpCaches(
  bookSourceRules: {
    'ruleSearch': bookSource.ruleSearch?.toJson(),
    'ruleBookInfo': bookSource.ruleBookInfo?.toJson(),
    'ruleToc': bookSource.ruleToc?.toJson(),
    'ruleContent': bookSource.ruleContent?.toJson(),
  },
  commonScripts: [
    'common utility script 1',
    'common utility script 2',
  ],
);
```

### 6. Monitor Performance

```dart
// Get current statistics
final stats = perfService.getStatistics();
print('JS Cache Hit Rate: ${stats['jsEngine']['cacheHitRate']}%');
print('Rule Cache Hit Rate: ${stats['ruleCache']['hitRate']}%');
print('Active Tasks: ${stats['concurrency']['globalActiveTasks']}');

// Get comprehensive performance report
final report = perfService.getPerformanceReport();
print('Summary: ${report['summary']}');
print('Recommendations: ${report['recommendations']}');
```

### 7. Update Configuration

```dart
// Update to high performance mode
await perfService.updateConfig(PerformanceConfig.highPerformance());

// Or create custom configuration
await perfService.updateConfig(
  PerformanceConfig(
    jsEngine: JsEngineConfig(
      poolSize: 5,
      scriptCacheSize: 200,
    ),
    concurrency: ConcurrencyConfig(
      globalMaxConcurrent: 20,
      requestsPerSecond: 10,
    ),
  ),
);
```

## Performance Metrics

### JavaScript Engine Metrics
- **cacheSize**: Number of cached compiled scripts
- **cacheHits**: Number of cache hits
- **cacheMisses**: Number of cache misses
- **cacheHitRate**: Cache hit percentage
- **poolSize**: Number of contexts in pool
- **contextCreations**: Total contexts created
- **contextRecycles**: Total contexts recycled
- **avgExecutionTimeMs**: Average execution time
- **totalExecutions**: Total script executions

### Rule Cache Metrics
- **cacheSize**: Number of cached rules
- **maxSize**: Maximum cache size
- **cacheHits**: Number of cache hits
- **cacheMisses**: Number of cache misses
- **hitRate**: Cache hit percentage
- **evictions**: Number of LRU evictions
- **precompilations**: Number of precompiled rules
- **precompiledCount**: Current precompiled count

### Concurrency Metrics
- **globalActiveTasks**: Currently active tasks
- **globalMaxConcurrent**: Maximum allowed concurrent tasks
- **queueSize**: Current queue size
- **maxQueueSize**: Maximum queue size
- **totalExecuted**: Total tasks executed
- **totalQueued**: Total tasks queued
- **totalTimeout**: Total tasks timed out
- **totalFailed**: Total tasks failed
- **avgExecutionTimeMs**: Average task execution time
- **sourceStats**: Per-source statistics

### Timeout Metrics
- **totalTimeouts**: Total timeout occurrences
- **totalRetries**: Total retry attempts
- **successfulRetries**: Successful retries
- **failedRetries**: Failed retries
- **retrySuccessRate**: Retry success percentage

### Monitor Metrics
- **totalMetrics**: Total metrics recorded
- **totalOperations**: Total operations executed
- **totalErrors**: Total errors
- **successRate**: Overall success percentage
- **totalMemoryMB**: Total memory used (MB)
- **totalNetworkMB**: Total network data transferred (MB)
- **operationStats**: Per-operation detailed statistics

## Configuration Presets

### High Performance
```dart
PerformanceConfig.highPerformance()
// - JS pool size: 5
// - Script cache size: 200
// - Global concurrent: 20
// - Per-source concurrent: 5
// - Requests/sec: 10
// - Network timeout: 15s
// - JS timeout: 5s
```

### Balanced (Default)
```dart
PerformanceConfig.balanced()
// - JS pool size: 3
// - Script cache size: 100
// - Global concurrent: 10
// - Per-source concurrent: 3
// - Requests/sec: 5
// - Network timeout: 30s
// - JS timeout: 10s
```

### Power Saving
```dart
PerformanceConfig.powerSaving()
// - JS pool size: 2
// - Script cache size: 50
// - Global concurrent: 5
// - Per-source concurrent: 2
// - Requests/sec: 3
// - Network timeout: 60s
// - JS timeout: 20s
```

## Best Practices

1. **Initialize Early**: Initialize the service during app startup
2. **Warm Up Caches**: Warm up caches when loading frequently used book sources
3. **Use Source IDs**: Always provide source IDs for proper concurrency control
4. **Monitor Metrics**: Regularly check performance metrics to identify bottlenecks
5. **Adjust Configuration**: Tune configuration based on device capabilities and user needs
6. **Clear Caches**: Clear caches periodically to free memory
7. **Handle Timeouts**: Implement proper error handling for timeout scenarios

## Integration with Existing Code

### Book Source Engine Integration

Replace direct JS execution:

```dart
// Before
final result = await jsEngine.evaluate(script, args);

// After
final result = await PerformanceOptimizationService.instance.executeJs(
  script: script,
  args: args,
  sourceId: bookSource.bookSourceUrl,
  operation: 'search_books',
);
```

### Network Request Integration

Replace direct network calls:

```dart
// Before
final response = await httpClient.get(url);

// After
final response = await PerformanceOptimizationService.instance.executeNetwork(
  operation: () => httpClient.get(url),
  sourceId: bookSource.bookSourceUrl,
  operationName: 'fetch_chapters',
);
```

## Testing

The service can be tested with different configurations:

```dart
// Test with high performance config
await perfService.initialize(config: PerformanceConfig.highPerformance());
// Run performance tests
final report1 = perfService.getPerformanceReport();

// Test with power saving config
await perfService.updateConfig(PerformanceConfig.powerSaving());
// Run same tests
final report2 = perfService.getPerformanceReport();

// Compare results
print('High Performance: ${report1['summary']}');
print('Power Saving: ${report2['summary']}');
```

## Troubleshooting

### High Memory Usage
- Reduce `scriptCacheSize` in JsEngineConfig
- Reduce `maxSize` in RuleCacheConfig
- Enable more aggressive garbage collection

### Slow Execution
- Increase `poolSize` in JsEngineConfig
- Enable `enablePrecompile` in RuleCacheConfig
- Increase `globalMaxConcurrent` in ConcurrencyConfig

### Network Congestion
- Reduce `globalMaxConcurrent` in ConcurrencyConfig
- Reduce `requestsPerSecond` in ConcurrencyConfig
- Enable `enableQueue` to buffer requests

### Frequent Timeouts
- Increase timeout values in TimeoutConfig
- Increase `maxRetries` in TimeoutConfig
- Check network connectivity

## Future Enhancements

- [ ] Adaptive configuration based on device performance
- [ ] Machine learning-based optimization
- [ ] Persistent statistics across app restarts
- [ ] Advanced profiling and bottleneck detection
- [ ] Integration with platform-specific performance APIs
- [ ] Real-time performance dashboard
- [ ] Performance comparison between book sources

## Files

### Core Services
- `/lib/services/performance/performance_optimization_service.dart` - Main service
- `/lib/services/performance/optimized_js_engine.dart` - JS engine optimization
- `/lib/services/performance/rule_cache_service.dart` - Rule caching
- `/lib/services/performance/concurrency_manager.dart` - Concurrency control
- `/lib/services/performance/timeout_controller.dart` - Timeout management
- `/lib/services/performance/performance_monitor.dart` - Performance monitoring

### Models
- `/lib/models/performance_config.dart` - Configuration models

### UI (To be implemented)
- `/lib/pages/performance/performance_settings_page.dart` - Settings page
- `/lib/pages/performance/performance_dashboard_page.dart` - Dashboard page
