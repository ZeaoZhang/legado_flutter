# JavaScript Engine Service

A comprehensive JavaScript engine wrapper for executing book source rules in the Legado iOS app.

## Features

- Safe JavaScript execution with timeout support
- Context variable injection
- Book source rule evaluation
- HTTP capture mode for two-phase execution
- jsLib preprocessing for Android Rhino compatibility
- Error handling and timeout management

## Usage

### Initialization

```dart
import 'package:legado_ios/services/javascript/js_engine.dart';

// Use singleton instance (recommended)
final jsEngine = JsEngine.instance;

// Or create isolated instance for testing
final isolatedEngine = JsEngine.create();
```

### Evaluate Simple Expression

```dart
final result = await jsEngine.evaluateWithContext('2 + 2');
print(result); // 4
```

### Execute Script with Context

```dart
final result = await jsEngine.evaluateWithContext(
  'html.length + baseUrl.length',
  context: {
    'html': '<html>...</html>',
    'baseUrl': 'https://example.com',
  },
);
```

### Using JSContext

```dart
final jsContext = JSContext(
  baseUrl: 'https://example.com',
  result: htmlContent,
  source: bookSource,
);

final result = await jsEngine.evaluate(
  'process(result)',
  jsContext: jsContext,
);
```

### HTTP Capture Mode (Two-Phase Execution)

For book sources that use `java.ajax()` calls:

```dart
// Phase 1: Capture HTTP requests
jsEngine.startHttpCaptureMode();
await jsEngine.evaluateWithContext(jsCode, context: context);
final pendingRequests = jsEngine.stopHttpCaptureMode();

// Execute HTTP requests
for (final request in pendingRequests) {
  final response = await httpClient.get(request['url']);
  jsEngine.cacheHttpResponse(request['url'], response.body);
}

// Phase 2: Re-execute with cached responses
final result = await jsEngine.evaluateWithContext(jsCode, context: context);

// Cleanup
jsEngine.clearHttpCache();
```

### Global Scope Execution

For injecting jsLib or setup code:

```dart
await jsEngine.evaluateWithContext(jsLibCode, globalScope: true);
```

## Error Handling

```dart
import 'package:legado_ios/services/javascript/javascript_exceptions.dart';

try {
  await jsEngine.evaluateWithContext('some.invalid.code()');
} on JavaScriptTimeoutException catch (e) {
  print('Script timed out: $e');
} on JavaScriptExecutionException catch (e) {
  print('Execution error: ${e.message}');
} on JavaScriptEngineInitException catch (e) {
  print('Initialization error: $e');
}
```

## jsLib Preprocessing

The engine automatically preprocesses Android-specific code patterns:

- `JavaImporter` → empty object
- `Packages.java.lang.System.currentTimeMillis()` → `Date.now()`
- `Packages.android.util.Base64.*` → polyfill functions
- `com.jayway.jsonpath.JsonPath.read()` → polyfill function

## Environment

The engine provides a `java.*` namespace compatible with Legado Android:

- `java.ajax(url, options)` - HTTP request
- `java.base64Encode(str)` / `java.base64Decode(str)`
- `java.md5(str)`
- `java.urlEncode(str)` / `java.urlDecode(str)`
- `java.getCookie(tag, key)` / `java.setCookie(tag, cookie)`
- And more...

## Notes

- Use `JsEngine.instance` for the shared singleton
- Use `JsEngine.create()` for isolated instances in tests
- Default timeout: 30 seconds
- The engine is based on flutter_js (QuickJS on Android/Linux, JavaScriptCore on iOS/macOS)
