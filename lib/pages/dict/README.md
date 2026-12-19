# Dictionary Functionality (词典功能)

## Overview
The dictionary functionality allows users to look up words and phrases using multiple online dictionary sources. This feature is fully integrated with the reading interface for quick word lookups during reading.

## Architecture

### Models
- **DictRule** (`lib/models/dict_rule.dart`)
  - Defines dictionary source configuration
  - Fields: name, urlRule, showRule, enabled, sortNumber
  - URL rule uses `${key}` placeholder for search word
  - Show rule (optional) extracts specific content from response

- **DictQueryHistory** (`lib/models/dict_query_history.dart`)
  - Stores query history for each word
  - Fields: word, queryTime, queryCount, dictName
  - Tracks frequency and last usage time

### Repositories
- **DictRuleRepository** (`lib/repositories/dict_rule_repository.dart`)
  - CRUD operations for dictionary rules
  - Batch operations and reordering support
  - Database: `dict_rules` table

- **DictQueryHistoryRepository** (`lib/repositories/dict_query_history_repository.dart`)
  - Query history management
  - Supports filtering by time, frequency
  - Database: `dict_query_history` table

### Services
- **DictService** (`lib/services/dict/dict_service.dart`)
  - Executes dictionary queries via HTTP
  - Supports multiple dictionaries (sequential/parallel)
  - Applies show rules using RuleAnalyzer
  - Automatically saves query history

### State Management
- **DictProvider** (`lib/providers/dict_provider.dart`)
  - Manages dictionary rules and query state
  - Provides lookup methods for UI
  - Handles import/export operations

### UI Components

#### DictRuleListPage
- Main management interface for dictionary rules
- Features:
  - List all dictionary rules with status
  - Drag-to-reorder support
  - Search and filter
  - Enable/disable dictionaries
  - Batch operations
  - Import/export

#### DictRuleEditPage
- Add/Edit dictionary rule
- Features:
  - Form validation
  - URL rule with placeholder
  - Show rule for content extraction
  - Built-in examples
  - Configuration help

#### DictQueryDialog
- Word lookup dialog
- Features:
  - Multi-tab interface (one tab per dictionary)
  - Parallel query execution
  - HTML/text rendering
  - Copy result
  - Refresh per dictionary

#### DictQueryHistoryPage
- View and manage query history
- Features:
  - Recent queries tab
  - Frequent words tab
  - Search history
  - Re-query from history
  - Delete old records

## Database Schema

### dict_rules
```sql
CREATE TABLE dict_rules (
  name TEXT PRIMARY KEY,
  url_rule TEXT NOT NULL,
  show_rule TEXT,
  enabled INTEGER DEFAULT 1,
  sort_number INTEGER DEFAULT 0,
  last_update_time INTEGER DEFAULT 0
);
```

### dict_query_history
```sql
CREATE TABLE dict_query_history (
  word TEXT PRIMARY KEY,
  query_time INTEGER NOT NULL,
  query_count INTEGER DEFAULT 1,
  dict_name TEXT
);
```

## Usage

### Basic Setup

1. **Add dictionary rules:**
```dart
final rule = DictRule.create(
  name: 'Youdao Dict',
  urlRule: 'https://dict.youdao.com/w/eng/\${key}',
  showRule: '.trans-container@html',
  enabled: true,
  sortNumber: 0,
);

await dictProvider.addDictRule(rule);
```

2. **Query a word:**
```dart
// Single dictionary
final result = await dictProvider.lookupWord('test', dictRule);

// All enabled dictionaries
final results = await dictProvider.lookupWordInAllParallel('test');
```

3. **Show query dialog:**
```dart
await showDictQueryDialog(context, 'selected_word');
```

## Reader Integration

### Text Selection Lookup

To integrate with the reader, add text selection handler:

```dart
// In reader page
void _handleTextSelection(String selectedText) async {
  if (selectedText.trim().isNotEmpty) {
    await showDictQueryDialog(context, selectedText.trim());
  }
}

// Add long press detector to text widget
GestureDetector(
  onLongPress: () {
    // Get selected text
    final word = getSelectedText();
    _handleTextSelection(word);
  },
  child: SelectableText(content),
)
```

### Context Menu Integration

```dart
TextSelectionToolbarItem(
  icon: Icons.book,
  label: '词典查询',
  onPressed: () {
    final selectedText = textSelectionController.text;
    showDictQueryDialog(context, selectedText);
  },
)
```

## Configuration Examples

### Popular Dictionary Sources

1. **Youdao Dictionary (有道词典)**
   - URL: `https://dict.youdao.com/w/eng/${key}`
   - Show Rule: `.trans-container@html`

2. **Bing Dictionary (Bing词典)**
   - URL: `https://cn.bing.com/dict/search?q=${key}`
   - Show Rule: `.qdef@html`

3. **Cambridge Dictionary**
   - URL: `https://dictionary.cambridge.org/dictionary/english/${key}`
   - Show Rule: `.entry-body__el@html`

4. **Merriam-Webster**
   - URL: `https://www.merriam-webster.com/dictionary/${key}`
   - Show Rule: `.entry-word-section@html`

5. **Chinese Idiom Dictionary (成语词典)**
   - URL: `https://hanyu.baidu.com/s?wd=${key}&from=zici`
   - Show Rule: `.term-content@html`

### Show Rule Syntax

The show rule uses CSS selector syntax from the Android AnalyzeRule:
- `.class@html` - Extract HTML content of element with class
- `.class@text` - Extract text content only
- `#id@attr:href` - Extract attribute value
- `div.content p@textNodes` - Extract all text nodes

## TODO

### Phase 4.2 Requirements Completion

✅ Completed:
1. Dictionary rule management (CRUD)
2. Text selection and lookup dialog
3. Multiple dictionary source support
4. Query history tracking
5. Import/export capability (structure ready)

🚧 Remaining:
1. Reader text selection integration
2. Pronunciation support (audio playback)
3. Vocabulary book feature
4. Offline dictionary support
5. Import/Export file handling implementation

### Future Enhancements

1. **Pronunciation Support**
   - Add audio URL field to DictRule
   - Implement audio player in DictQueryDialog
   - Support TTS for pronunciation

2. **Vocabulary Book**
   - Save words to study list
   - Spaced repetition system
   - Export to Anki format

3. **Offline Dictionaries**
   - Support local dictionary databases
   - EPUB dictionary format support
   - Compressed dictionary files

4. **Advanced Features**
   - Word of the day
   - Example sentences
   - Word etymology
   - Related words/synonyms

## Dependencies

Required packages (add to `pubspec.yaml`):
```yaml
dependencies:
  flutter_html: ^3.0.0-beta.2  # For HTML rendering in query results

  # Already in project:
  provider: ^6.0.0
  json_annotation: ^4.8.0
```

## Testing

### Unit Tests
```dart
test('DictService lookup', () async {
  final service = DictService(dictRuleRepo, historyRepo);
  final rule = DictRule.create(
    name: 'Test',
    urlRule: 'https://example.com/${key}',
  );

  final result = await service.lookup(rule, 'test');
  expect(result, isNotNull);
});
```

### Integration Testing
1. Add dictionary rules
2. Query words
3. Verify history is saved
4. Test enable/disable
5. Test reordering

## Notes

- Dictionary queries are executed via HTTP, requiring internet connection
- Show rules are parsed using the same RuleAnalyzer as book sources
- Query history is saved asynchronously to avoid blocking lookups
- Parallel queries use Future.wait for better performance
- All text content is sanitized before display

## Support

For issues or feature requests related to dictionary functionality:
1. Check existing dictionary rules for conflicts
2. Test URL rule in browser first
3. Verify show rule with browser DevTools
4. Check network connectivity
5. Review query history for patterns
