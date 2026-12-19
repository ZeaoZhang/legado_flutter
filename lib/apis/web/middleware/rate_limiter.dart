import 'dart:collection';
import 'package:legado_ios/models/api/api_request.dart';

import 'package:legado_ios/models/api/api_error.dart';
import 'package:legado_ios/apis/web/middleware/api_middleware.dart';

/// Rate limiter implementation using token bucket algorithm
class RateLimiter {
  final int maxRequests;
  final Duration window;
  final Map<String, _RateLimitBucket> _buckets = {};
  final Duration cleanupInterval;
  DateTime _lastCleanup = DateTime.now();

  RateLimiter({
    required this.maxRequests,
    required this.window,
    this.cleanupInterval = const Duration(minutes: 5),
  });

  /// Check if a request is allowed
  bool allowRequest(String key) {
    _cleanupExpiredBuckets();

    final bucket = _buckets.putIfAbsent(
      key,
      () => _RateLimitBucket(maxRequests, window),
    );

    return bucket.consume();
  }

  /// Get remaining requests for a key
  int getRemainingRequests(String key) {
    final bucket = _buckets[key];
    if (bucket == null) return maxRequests;
    return bucket.remaining;
  }

  /// Get time until reset for a key
  Duration getTimeUntilReset(String key) {
    final bucket = _buckets[key];
    if (bucket == null) return Duration.zero;
    return bucket.timeUntilReset;
  }

  /// Clear rate limit for a key
  void clear(String key) {
    _buckets.remove(key);
  }

  /// Clear all rate limits
  void clearAll() {
    _buckets.clear();
  }

  /// Cleanup expired buckets
  void _cleanupExpiredBuckets() {
    final now = DateTime.now();
    if (now.difference(_lastCleanup) < cleanupInterval) {
      return;
    }

    _buckets.removeWhere((key, bucket) => bucket.isExpired);
    _lastCleanup = now;
  }

  /// Get statistics
  Map<String, dynamic> getStats() {
    return {
      'totalKeys': _buckets.length,
      'maxRequests': maxRequests,
      'window': window.inSeconds,
      'lastCleanup': _lastCleanup.toIso8601String(),
    };
  }
}

/// Token bucket for rate limiting
class _RateLimitBucket {
  final int maxTokens;
  final Duration refillDuration;
  DateTime _lastRefill;
  final Queue<DateTime> _requestTimes = Queue();

  _RateLimitBucket(this.maxTokens, this.refillDuration)
    : _lastRefill = DateTime.now();

  /// Try to consume a token
  bool consume() {
    _refill();

    // Remove old request times outside the window
    final now = DateTime.now();
    while (_requestTimes.isNotEmpty &&
        now.difference(_requestTimes.first) > refillDuration) {
      _requestTimes.removeFirst();
    }

    // Check if we can make a request
    if (_requestTimes.length < maxTokens) {
      _requestTimes.add(now);
      return true;
    }

    return false;
  }

  /// Refill tokens based on time elapsed
  void _refill() {
    final now = DateTime.now();
    final elapsed = now.difference(_lastRefill);

    if (elapsed >= refillDuration) {
      _lastRefill = now;
      _requestTimes.clear();
    }
  }

  /// Get remaining tokens
  int get remaining {
    _refill();
    return maxTokens - _requestTimes.length;
  }

  /// Get time until reset
  Duration get timeUntilReset {
    if (_requestTimes.isEmpty) return Duration.zero;

    final oldestRequest = _requestTimes.first;
    final resetTime = oldestRequest.add(refillDuration);
    final now = DateTime.now();

    if (resetTime.isBefore(now)) {
      return Duration.zero;
    }

    return resetTime.difference(now);
  }

  /// Check if bucket is expired (no recent activity)
  bool get isExpired {
    if (_requestTimes.isEmpty) {
      return DateTime.now().difference(_lastRefill) > refillDuration * 2;
    }
    return false;
  }
}

/// Rate limiting middleware
MiddlewareHandler rateLimitMiddleware({
  int maxRequests = 100,
  Duration window = const Duration(minutes: 1),
  String Function(ApiRequest)? keyExtractor,
  bool includeHeaders = true,
}) {
  final limiter = RateLimiter(maxRequests: maxRequests, window: window);

  return (ApiRequest request, NextFunction next) async {
    // Extract rate limit key (default: IP address)
    final key = keyExtractor?.call(request) ?? request.clientIp;

    // Check rate limit
    if (!limiter.allowRequest(key)) {
      final timeUntilReset = limiter.getTimeUntilReset(key);
      final retryAfter = timeUntilReset.inSeconds;

      if (includeHeaders) {
        final response = request.httpRequest.response;
        response.headers.add('X-RateLimit-Limit', maxRequests.toString());
        response.headers.add('X-RateLimit-Remaining', '0');
        response.headers.add(
          'X-RateLimit-Reset',
          DateTime.now().add(timeUntilReset).millisecondsSinceEpoch.toString(),
        );
        response.headers.add('Retry-After', retryAfter.toString());
      }

      throw ApiError.rateLimitExceeded(retryAfter: retryAfter);
    }

    // Add rate limit headers
    if (includeHeaders) {
      final response = request.httpRequest.response;
      final remaining = limiter.getRemainingRequests(key);
      final timeUntilReset = limiter.getTimeUntilReset(key);

      response.headers.add('X-RateLimit-Limit', maxRequests.toString());
      response.headers.add('X-RateLimit-Remaining', remaining.toString());
      response.headers.add(
        'X-RateLimit-Reset',
        DateTime.now().add(timeUntilReset).millisecondsSinceEpoch.toString(),
      );
    }

    return await next();
  };
}

/// Different rate limit tiers
class RateLimitTier {
  static const free = RateLimitConfig(
    maxRequests: 60,
    window: Duration(minutes: 1),
  );

  static const authenticated = RateLimitConfig(
    maxRequests: 300,
    window: Duration(minutes: 1),
  );

  static const premium = RateLimitConfig(
    maxRequests: 1000,
    window: Duration(minutes: 1),
  );
}

/// Rate limit configuration
class RateLimitConfig {
  final int maxRequests;
  final Duration window;

  const RateLimitConfig({required this.maxRequests, required this.window});
}

/// Advanced rate limiting middleware with tiers
MiddlewareHandler tieredRateLimitMiddleware({
  Map<String, RateLimitConfig>? tierConfigs,
  String Function(ApiRequest)? tierSelector,
  bool includeHeaders = true,
}) {
  final tiers =
      tierConfigs ??
      {
        'free': RateLimitTier.free,
        'authenticated': RateLimitTier.authenticated,
        'premium': RateLimitTier.premium,
      };

  final limiters = <String, RateLimiter>{};
  for (final entry in tiers.entries) {
    limiters[entry.key] = RateLimiter(
      maxRequests: entry.value.maxRequests,
      window: entry.value.window,
    );
  }

  return (ApiRequest request, NextFunction next) async {
    // Determine tier
    final tier =
        tierSelector?.call(request) ??
        (request.isAuthenticated ? 'authenticated' : 'free');

    final limiter = limiters[tier] ?? limiters['free']!;
    final config = tiers[tier] ?? RateLimitTier.free;

    // Extract rate limit key
    final key = '${tier}_${request.clientIp}';

    // Check rate limit
    if (!limiter.allowRequest(key)) {
      final timeUntilReset = limiter.getTimeUntilReset(key);
      final retryAfter = timeUntilReset.inSeconds;

      if (includeHeaders) {
        final response = request.httpRequest.response;
        response.headers.add(
          'X-RateLimit-Limit',
          config.maxRequests.toString(),
        );
        response.headers.add('X-RateLimit-Remaining', '0');
        response.headers.add(
          'X-RateLimit-Reset',
          DateTime.now().add(timeUntilReset).millisecondsSinceEpoch.toString(),
        );
        response.headers.add('Retry-After', retryAfter.toString());
        response.headers.add('X-RateLimit-Tier', tier);
      }

      throw ApiError.rateLimitExceeded(retryAfter: retryAfter);
    }

    // Add rate limit headers
    if (includeHeaders) {
      final response = request.httpRequest.response;
      final remaining = limiter.getRemainingRequests(key);
      final timeUntilReset = limiter.getTimeUntilReset(key);

      response.headers.add('X-RateLimit-Limit', config.maxRequests.toString());
      response.headers.add('X-RateLimit-Remaining', remaining.toString());
      response.headers.add(
        'X-RateLimit-Reset',
        DateTime.now().add(timeUntilReset).millisecondsSinceEpoch.toString(),
      );
      response.headers.add('X-RateLimit-Tier', tier);
    }

    return await next();
  };
}
