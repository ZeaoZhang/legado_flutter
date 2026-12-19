# Dictionary Functionality - Quick Start Guide

## 5-Minute Setup

### Step 1: Add Dependencies
Add to `pubspec.yaml`:
```yaml
dependencies:
  flutter_html: ^3.0.0-beta.2
```

Run:
```bash
flutter pub get
```

### Step 2: Register Provider
In `lib/main.dart`, add to MultiProvider:
```dart
import 'package:legado_ios/providers/dict_provider.dart';

MultiProvider(
  providers: [
    // ... existing providers
    ChangeNotifierProvider(create: (_) => DictProvider()),
  ],
  child: MyApp(),
)
```

### Step 3: Create Database Tables
In `lib/services/database/database_service.dart`, add to database initialization:
```dart
await db.execute('''
  CREATE TABLE IF NOT EXISTS dict_rules (
    name TEXT PRIMARY KEY,
    url_rule TEXT NOT NULL,
    show_rule TEXT,
    enabled INTEGER DEFAULT 1,
    sort_number INTEGER DEFAULT 0,
    last_update_time INTEGER DEFAULT 0
  )
''');

await db.execute('''
  CREATE TABLE IF NOT EXISTS dict_query_history (
    word TEXT PRIMARY KEY,
    query_time INTEGER NOT NULL,
    query_count INTEGER DEFAULT 1,
    dict_name TEXT
  )
''');
```

### Step 4: Add Navigation Routes
Add to your router configuration:
```dart
import 'package:legado_ios/pages/dict/dict_rule_list_page.dart';

// In your route configuration
GoRoute(
  path: '/dict',
  builder: (context, state) => const DictRuleListPage(),
),
```

### Step 5: Integrate with Reader
In your reading page:
```dart
import 'package:legado_ios/pages/dict/dict_query_dialog.dart';

// Add to SelectableText widget
SelectableText(
  content,
  onSelectionChanged: (selection, cause) {
    if (cause == SelectionChangedCause.longPress) {
      final word = selection.textInside(content).trim();
      if (word.isNotEmpty) {
        showDictQueryDialog(context, word);
      }
    }
  },
)
```

## Basic Usage

### Add a Dictionary Rule
```dart
final provider = context.read<DictProvider>();
await provider.loadDictRules();

final rule = DictRule.create(
  name: 'Youdao Dictionary',
  urlRule: 'https://dict.youdao.com/w/eng/\${key}',
  showRule: '.trans-container@html',
);

await provider.addDictRule(rule);
```

### Query a Word
```dart
// Show dialog from anywhere
await showDictQueryDialog(context, 'example');

// Or programmatically query
final provider = context.read<DictProvider>();
final results = await provider.lookupWordInAllParallel('example');
```

### View History
```dart
Navigator.push(
  context,
  MaterialPageRoute(
    builder: (context) => const DictQueryHistoryPage(),
  ),
);
```

## Pre-configured Dictionary Examples

### English Dictionaries
```dart
// Youdao (有道)
DictRule.create(
  name: '有道词典',
  urlRule: 'https://dict.youdao.com/w/eng/\${key}',
  showRule: '.trans-container@html',
)

// Bing
DictRule.create(
  name: 'Bing词典',
  urlRule: 'https://cn.bing.com/dict/search?q=\${key}',
  showRule: '.qdef@html',
)

// Cambridge
DictRule.create(
  name: 'Cambridge Dictionary',
  urlRule: 'https://dictionary.cambridge.org/dictionary/english/\${key}',
  showRule: '.entry-body__el@html',
)
```

### Chinese Dictionaries
```dart
// Baidu Hanyu (百度汉语)
DictRule.create(
  name: '百度汉语',
  urlRule: 'https://hanyu.baidu.com/s?wd=\${key}',
  showRule: '.term-content@html',
)

// Zdic (汉典)
DictRule.create(
  name: '汉典',
  urlRule: 'https://www.zdic.net/hans/\${key}',
  showRule: '.content@html',
)
```

## Testing

### Test Dictionary Rule
```dart
final provider = context.read<DictProvider>();
final (success, responseTime, error) = await provider.testDictRule(
  dictRule,
  testWord: 'test',
);

if (success) {
  print('Dictionary works! Response time: ${responseTime}ms');
} else {
  print('Dictionary failed: $error');
}
```

### Test in Browser First
Before adding a dictionary rule:
1. Replace `${key}` with a test word in the URL
2. Open in browser
3. Use DevTools to find the content selector
4. Create show rule with that selector

Example:
```
URL: https://dict.youdao.com/w/eng/test
Show Rule: .trans-container@html (found via DevTools)
```

## Common Issues & Solutions

### Issue: Query returns empty
**Solution:**
- Check network connectivity
- Test URL in browser
- Verify show rule selector
- Try without show rule (will show raw HTML)

### Issue: Show rule not extracting content
**Solution:**
- Use browser DevTools to inspect page structure
- Verify CSS selector syntax
- Use @text to get plain text instead of @html
- Check if content is loaded dynamically (may need different approach)

### Issue: Dictionary not appearing in query dialog
**Solution:**
- Make sure dictionary is enabled
- Reload dictionaries: `await provider.loadDictRules()`
- Check database table creation

### Issue: History not saving
**Solution:**
- Verify dict_query_history table exists
- Check DictService is initialized with repository
- Look for errors in debug console

## Show Rule Syntax Cheat Sheet

```dart
// Get HTML content
'.class@html'         // Element with class
'#id@html'           // Element with id
'div.content@html'   // Specific element

// Get text only
'.class@text'        // Text content
'p@textNodes'        // All text nodes

// Get attributes
'img@attr:src'       // Image src attribute
'a@attr:href'        // Link href attribute

// Multiple elements (returns first)
'h1,h2,h3@text'      // Any heading

// Leave empty for raw response
''                   // Returns complete HTML
```

## Performance Tips

1. **Use Parallel Queries**: `lookupWordInAllParallel` instead of sequential
2. **Limit Enabled Dictionaries**: 3-5 dictionaries max for best UX
3. **Cache Results**: Results are cached in provider during session
4. **Index Database**: Indexes are created automatically for performance
5. **Lazy Load History**: History is loaded on-demand, not on startup

## Next Steps

1. ✅ Basic setup complete
2. ➡️ Add default dictionaries
3. ➡️ Integrate with reader text selection
4. ➡️ Test with real content
5. ➡️ Customize UI/UX
6. ➡️ Add import/export functionality
7. ➡️ Implement audio pronunciation
8. ➡️ Add vocabulary book feature

## Resources

- Full documentation: `lib/pages/dict/README.md`
- Integration examples: `lib/pages/dict/integration_example.dart`
- Implementation details: `DICTIONARY_IMPLEMENTATION.md`

## Support

For issues or questions:
1. Check documentation in `lib/pages/dict/README.md`
2. Review integration examples
3. Test dictionary rules in browser first
4. Check debug console for errors
5. Verify database tables exist

## Quick Commands

```bash
# Generate model code
flutter pub run build_runner build --delete-conflicting-outputs

# Run app
flutter run

# Test navigation to dictionary
# In app: Navigate to settings > 词典管理
# Or use: context.push('/dict')

# Test query
# In app: Long press any text in reader
# Or call: showDictQueryDialog(context, 'word')
```

## Minimum Viable Integration

Absolute minimum code to get dictionary working:

```dart
// 1. In main.dart
ChangeNotifierProvider(create: (_) => DictProvider())

// 2. In database_service.dart
await db.execute('CREATE TABLE IF NOT EXISTS dict_rules (...)');
await db.execute('CREATE TABLE IF NOT EXISTS dict_query_history (...)');

// 3. In any widget
import 'package:legado_ios/pages/dict/dict_query_dialog.dart';

ElevatedButton(
  onPressed: () => showDictQueryDialog(context, 'test'),
  child: Text('Test Dictionary'),
)
```

That's it! Dictionary functionality is now available.
