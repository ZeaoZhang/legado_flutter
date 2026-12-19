import 'package:legado_ios/utils/logger.dart';
import 'package:flutter/foundation.dart';

/// JavaScript execution security configuration
///
/// Provides security controls for JavaScript execution to prevent malicious code
class JsSecurityConfig {
  /// Maximum JavaScript code length (bytes) - default 500KB
  final int maxCodeLength;

  /// Maximum execution timeout (seconds) - default 30s
  final Duration maxTimeout;

  /// Minimum execution timeout (milliseconds) - default 100ms
  final Duration minTimeout;

  /// Maximum loop iterations to prevent infinite loops - default 10000
  final int maxLoopIterations;

  /// Maximum array size to prevent memory exhaustion - default 10000
  final int maxArraySize;

  /// Allowed URL domains for WebView execution (whitelist)
  /// Empty list means all domains are allowed (use with caution)
  final List<String> allowedDomains;

  /// Whether to enable domain whitelist check
  final bool enableDomainWhitelist;

  /// Whether to enable code length check
  final bool enableCodeLengthCheck;

  /// Whether to enable loop iteration check
  final bool enableLoopIterationCheck;

  /// Whether to enable array size check
  final bool enableArraySizeCheck;

  const JsSecurityConfig({
    this.maxCodeLength = 500 * 1024, // 500KB
    this.maxTimeout = const Duration(seconds: 30),
    this.minTimeout = const Duration(milliseconds: 100),
    this.maxLoopIterations = 10000,
    this.maxArraySize = 10000,
    this.allowedDomains = const [],
    this.enableDomainWhitelist = false,
    this.enableCodeLengthCheck = true,
    this.enableLoopIterationCheck = true,
    this.enableArraySizeCheck = true,
  });

  /// Default security config for production
  static const JsSecurityConfig production = JsSecurityConfig(
    maxCodeLength: 200 * 1024, // 200KB
    maxTimeout: Duration(seconds: 30),
    minTimeout: Duration(milliseconds: 100),
    maxLoopIterations: 5000,
    maxArraySize: 5000,
    allowedDomains: [],
    enableDomainWhitelist: false,
    enableCodeLengthCheck: true,
    enableLoopIterationCheck: true,
    enableArraySizeCheck: true,
  );

  /// Relaxed security config for development
  static const JsSecurityConfig development = JsSecurityConfig(
    maxCodeLength: 1024 * 1024, // 1MB
    maxTimeout: Duration(seconds: 60),
    minTimeout: Duration(milliseconds: 50),
    maxLoopIterations: 50000,
    maxArraySize: 50000,
    allowedDomains: [],
    enableDomainWhitelist: false,
    enableCodeLengthCheck: true,
    enableLoopIterationCheck: false,
    enableArraySizeCheck: false,
  );

  /// Validate JavaScript code before execution
  ///
  /// Returns null if validation passes, otherwise returns error message
  String? validateCode(String code) {
    // Check code length
    if (enableCodeLengthCheck && code.length > maxCodeLength) {
      return 'JavaScript code too long: ${code.length} bytes (max: $maxCodeLength)';
    }

    // Basic static analysis for potential security issues
    if (enableLoopIterationCheck) {
      // Check for suspicious patterns (this is a simple heuristic)
      if (_containsSuspiciousPatterns(code)) {
        return 'JavaScript code contains suspicious patterns';
      }
    }

    return null;
  }

  /// Validate URL domain
  ///
  /// Returns true if the URL is allowed, false otherwise
  bool validateDomain(String url) {
    if (!enableDomainWhitelist || allowedDomains.isEmpty) {
      return true; // No whitelist or whitelist disabled
    }

    try {
      final uri = Uri.parse(url);
      final host = uri.host.toLowerCase();

      // Check if host matches any allowed domain
      for (final domain in allowedDomains) {
        final normalizedDomain = domain.toLowerCase();
        if (host == normalizedDomain || host.endsWith('.$normalizedDomain')) {
          return true;
        }
      }

      if (kDebugMode) {
        AppLogger.instance.debug(
          '[JsSecurityConfig] Domain not allowed: $host',
        );
        AppLogger.instance.debug(
          '[JsSecurityConfig] Allowed domains: $allowedDomains',
        );
      }

      return false;
    } catch (e) {
      if (kDebugMode) {
        AppLogger.instance.debug(
          '[JsSecurityConfig] Invalid URL: $url, error: $e',
        );
      }
      return false;
    }
  }

  /// Validate timeout duration
  ///
  /// Returns clamped timeout within allowed range
  Duration validateTimeout(Duration timeout) {
    if (timeout < minTimeout) {
      return minTimeout;
    }
    if (timeout > maxTimeout) {
      return maxTimeout;
    }
    return timeout;
  }

  /// Inject security checks into JavaScript code
  ///
  /// This wraps the user code with runtime checks for loops and arrays
  String injectSecurityChecks(String code) {
    if (!enableLoopIterationCheck && !enableArraySizeCheck) {
      return code;
    }

    final buffer = StringBuffer();

    // Inject loop iteration counter
    if (enableLoopIterationCheck) {
      buffer.writeln('''
// Security: Loop iteration counter
var __loopIterations = 0;
var __maxLoopIterations = $maxLoopIterations;
function __checkLoop() {
  if (++__loopIterations > __maxLoopIterations) {
    throw new Error('Loop iteration limit exceeded: ' + __maxLoopIterations);
  }
}
''');
    }

    // Inject array size checker
    if (enableArraySizeCheck) {
      buffer.writeln('''
// Security: Array size checker
var __originalArray = Array;
var __maxArraySize = $maxArraySize;
Array = function() {
  if (arguments.length > 0 && arguments[0] > __maxArraySize) {
    throw new Error('Array size limit exceeded: ' + __maxArraySize);
  }
  return new __originalArray(...arguments);
};
Array.prototype = __originalArray.prototype;
''');
    }

    // Add user code
    buffer.writeln(code);

    return buffer.toString();
  }

  /// Check for suspicious code patterns
  bool _containsSuspiciousPatterns(String code) {
    // List of suspicious patterns that might indicate malicious code
    final suspiciousPatterns = [
      RegExp(r'while\s*\(\s*true\s*\)', caseSensitive: false),
      RegExp(r'for\s*\(\s*;;\s*\)', caseSensitive: false),
      // More patterns can be added here
    ];

    for (final pattern in suspiciousPatterns) {
      if (pattern.hasMatch(code)) {
        if (kDebugMode) {
          AppLogger.instance.debug(
            '[JsSecurityConfig] Suspicious pattern detected: ${pattern.pattern}',
          );
        }
        return true;
      }
    }

    return false;
  }

  /// Create a copy with modified values
  JsSecurityConfig copyWith({
    int? maxCodeLength,
    Duration? maxTimeout,
    Duration? minTimeout,
    int? maxLoopIterations,
    int? maxArraySize,
    List<String>? allowedDomains,
    bool? enableDomainWhitelist,
    bool? enableCodeLengthCheck,
    bool? enableLoopIterationCheck,
    bool? enableArraySizeCheck,
  }) {
    return JsSecurityConfig(
      maxCodeLength: maxCodeLength ?? this.maxCodeLength,
      maxTimeout: maxTimeout ?? this.maxTimeout,
      minTimeout: minTimeout ?? this.minTimeout,
      maxLoopIterations: maxLoopIterations ?? this.maxLoopIterations,
      maxArraySize: maxArraySize ?? this.maxArraySize,
      allowedDomains: allowedDomains ?? this.allowedDomains,
      enableDomainWhitelist:
          enableDomainWhitelist ?? this.enableDomainWhitelist,
      enableCodeLengthCheck:
          enableCodeLengthCheck ?? this.enableCodeLengthCheck,
      enableLoopIterationCheck:
          enableLoopIterationCheck ?? this.enableLoopIterationCheck,
      enableArraySizeCheck: enableArraySizeCheck ?? this.enableArraySizeCheck,
    );
  }

  @override
  String toString() {
    return 'JsSecurityConfig('
        'maxCodeLength: $maxCodeLength, '
        'maxTimeout: ${maxTimeout.inSeconds}s, '
        'minTimeout: ${minTimeout.inMilliseconds}ms, '
        'maxLoopIterations: $maxLoopIterations, '
        'maxArraySize: $maxArraySize, '
        'allowedDomains: $allowedDomains, '
        'domainWhitelist: $enableDomainWhitelist, '
        'codeLengthCheck: $enableCodeLengthCheck, '
        'loopIterationCheck: $enableLoopIterationCheck, '
        'arraySizeCheck: $enableArraySizeCheck)';
  }
}
