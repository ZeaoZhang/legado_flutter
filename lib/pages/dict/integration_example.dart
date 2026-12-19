/// Dictionary Integration Example
/// This file shows how to integrate dictionary lookup into the reading interface
library;

import 'package:flutter/material.dart';
import 'package:legado_ios/pages/dict/dict_query_dialog.dart';
import 'package:legado_ios/utils/app_router.dart';

/// Example 1: Basic text selection with dictionary lookup
class ReadingPageWithDictExample extends StatelessWidget {
  final String content = "This is some sample text for reading.";

  const ReadingPageWithDictExample({super.key});

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Reading with Dictionary')),
      body: Padding(
        padding: const EdgeInsets.all(16),
        child: SelectableText(
          content,
          // Method 1: Using selection changed callback
          onSelectionChanged: (selection, cause) {
            if (cause == SelectionChangedCause.longPress) {
              final selectedText = selection.textInside(content);
              if (selectedText.trim().isNotEmpty) {
                showDictQueryDialog(context, selectedText.trim());
              }
            }
          },
        ),
      ),
    );
  }
}

/// Example 2: Text with custom context menu
class ReadingPageWithContextMenuExample extends StatefulWidget {
  const ReadingPageWithContextMenuExample({super.key});

  @override
  State<ReadingPageWithContextMenuExample> createState() =>
      _ReadingPageWithContextMenuExampleState();
}

class _ReadingPageWithContextMenuExampleState
    extends State<ReadingPageWithContextMenuExample> {
  final TextEditingController _controller = TextEditingController(
    text: "Select any word to look it up in the dictionary.",
  );

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Reading with Context Menu')),
      body: Padding(
        padding: const EdgeInsets.all(16),
        child: TextField(
          controller: _controller,
          maxLines: null,
          contextMenuBuilder: (context, editableTextState) {
            final TextEditingValue value = editableTextState.textEditingValue;
            final selectedText = value.selection.textInside(value.text);

            return AdaptiveTextSelectionToolbar.buttonItems(
              anchors: editableTextState.contextMenuAnchors,
              buttonItems: [
                // Default buttons (copy, paste, etc.)
                ...editableTextState.contextMenuButtonItems,

                // Custom dictionary lookup button
                if (selectedText.trim().isNotEmpty)
                  ContextMenuButtonItem(
                    onPressed: () {
                      ContextMenuController.removeAny();
                      showDictQueryDialog(context, selectedText.trim());
                    },
                    label: '词典查询',
                  ),
              ],
            );
          },
        ),
      ),
    );
  }
}

/// Example 3: Floating action button for dictionary
class ReadingPageWithFABExample extends StatelessWidget {
  final String selectedWord = "example";

  const ReadingPageWithFABExample({super.key});

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Reading with FAB')),
      body: const Center(child: Text('Reading content here...')),
      floatingActionButton: FloatingActionButton(
        onPressed: () {
          // Show dialog with last selected word or empty
          showDictQueryDialog(context, selectedWord);
        },
        tooltip: '词典查询',
        child: const Icon(Icons.book),
      ),
    );
  }
}

/// Example 4: Integration with custom reading widget
class CustomReadingWidget extends StatefulWidget {
  final String text;

  const CustomReadingWidget({super.key, required this.text});

  @override
  State<CustomReadingWidget> createState() => _CustomReadingWidgetState();
}

class _CustomReadingWidgetState extends State<CustomReadingWidget> {
  String? _selectedWord;

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onLongPress: () {
        if (_selectedWord != null && _selectedWord!.isNotEmpty) {
          showDictQueryDialog(context, _selectedWord!);
        }
      },
      child: SelectableText.rich(
        TextSpan(children: _buildTextSpans()),
        onSelectionChanged: (selection, cause) {
          setState(() {
            _selectedWord = selection.textInside(widget.text);
          });
        },
      ),
    );
  }

  List<TextSpan> _buildTextSpans() {
    // Build styled text spans
    return [
      TextSpan(
        text: widget.text,
        style: const TextStyle(fontSize: 16, height: 1.8),
      ),
    ];
  }
}

/// Example 5: Quick lookup popup
void showQuickDictPopup(BuildContext context, String word, Offset position) {
  showMenu(
    context: context,
    position: RelativeRect.fromLTRB(
      position.dx,
      position.dy,
      position.dx + 1,
      position.dy + 1,
    ),
    items: [
      PopupMenuItem(
        child: ListTile(
          leading: const Icon(Icons.book),
          title: Text('查询: $word'),
          onTap: () {
            Navigator.pop(context);
            showDictQueryDialog(context, word);
          },
        ),
      ),
    ],
  );
}

/// Example 6: Batch word lookup
class BatchWordLookupExample extends StatelessWidget {
  final List<String> words = const ['hello', 'world', 'dictionary'];

  const BatchWordLookupExample({super.key});

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Vocabulary List')),
      body: ListView.builder(
        itemCount: words.length,
        itemBuilder: (context, index) {
          final word = words[index];
          return ListTile(
            title: Text(word),
            trailing: IconButton(
              icon: const Icon(Icons.search),
              onPressed: () => showDictQueryDialog(context, word),
            ),
            onTap: () => showDictQueryDialog(context, word),
          );
        },
      ),
    );
  }
}

/// Example 7: Reader text action menu
class ReaderTextActionMenu extends StatelessWidget {
  final String selectedText;
  final VoidCallback onDismiss;

  const ReaderTextActionMenu({
    super.key,
    required this.selectedText,
    required this.onDismiss,
  });

  @override
  Widget build(BuildContext context) {
    return Material(
      elevation: 4,
      borderRadius: BorderRadius.circular(8),
      child: Container(
        padding: const EdgeInsets.symmetric(vertical: 8),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            ListTile(
              leading: const Icon(Icons.book),
              title: const Text('词典查询'),
              onTap: () {
                onDismiss();
                showDictQueryDialog(context, selectedText);
              },
            ),
            ListTile(
              leading: const Icon(Icons.content_copy),
              title: const Text('复制'),
              onTap: () {
                onDismiss();
                // Copy to clipboard
              },
            ),
            ListTile(
              leading: const Icon(Icons.search),
              title: const Text('搜索'),
              onTap: () {
                onDismiss();
                // Search in book
              },
            ),
          ],
        ),
      ),
    );
  }
}

/// Example 8: Helper function for word extraction
class DictHelper {
  /// Extract word at tap position from text
  static String? extractWordAtPosition(String text, int position) {
    if (position < 0 || position >= text.length) return null;

    // Find word boundaries
    int start = position;
    int end = position;

    // Move start backwards to beginning of word
    while (start > 0 && _isWordChar(text[start - 1])) {
      start--;
    }

    // Move end forwards to end of word
    while (end < text.length && _isWordChar(text[end])) {
      end++;
    }

    if (start == end) return null;

    return text.substring(start, end);
  }

  static bool _isWordChar(String char) {
    final code = char.codeUnitAt(0);
    return (code >= 65 && code <= 90) || // A-Z
        (code >= 97 && code <= 122) || // a-z
        (code >= 0x4e00 && code <= 0x9fff) || // Chinese
        char == "'"; // Apostrophe for contractions
  }

  /// Show dictionary dialog with word extraction
  static void lookupWordAtPosition(
    BuildContext context,
    String text,
    Offset tapPosition,
  ) {
    // Convert tap position to text position (simplified)
    // In real implementation, would need TextPainter to get accurate position
    final approximatePosition = (tapPosition.dy * 50).toInt();
    final word = extractWordAtPosition(text, approximatePosition);

    if (word != null && word.isNotEmpty) {
      showDictQueryDialog(context, word);
    }
  }
}

/// Example 9: Complete reader page integration
class CompleteReaderPageExample extends StatefulWidget {
  const CompleteReaderPageExample({super.key});

  @override
  State<CompleteReaderPageExample> createState() =>
      _CompleteReaderPageExampleState();
}

class _CompleteReaderPageExampleState extends State<CompleteReaderPageExample> {
  final String _content = """
This is a sample reading page with dictionary integration.
You can select any word and look it up.
Long press or use the context menu to access dictionary features.
""";

  String? _selectedText;
  bool _showDictButton = false;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('Reader'),
        actions: [
          IconButton(
            icon: const Icon(Icons.book),
            onPressed: () {
              context.goToDictRuleList();
            },
            tooltip: '词典管理',
          ),
        ],
      ),
      body: Stack(
        children: [
          // Main reading content
          SingleChildScrollView(
            padding: const EdgeInsets.all(16),
            child: SelectableText(
              _content,
              style: const TextStyle(fontSize: 18, height: 1.8),
              onSelectionChanged: (selection, cause) {
                final text = selection.textInside(_content);
                setState(() {
                  _selectedText = text.trim();
                  _showDictButton = text.trim().isNotEmpty;
                });
              },
            ),
          ),

          // Floating dictionary button (shows when text selected)
          if (_showDictButton && _selectedText != null)
            Positioned(
              bottom: 16,
              right: 16,
              child: FloatingActionButton.extended(
                onPressed: () {
                  showDictQueryDialog(context, _selectedText!);
                },
                icon: const Icon(Icons.book),
                label: Text('查询: $_selectedText'),
              ),
            ),
        ],
      ),
    );
  }
}

/// Example 10: Usage in existing reader
/*
To integrate into your existing reader page:

1. Import the dictionary dialog:
   import 'package:legado_ios/pages/dict/dict_query_dialog.dart';

2. Add text selection handling:
   SelectableText(
     chapterContent,
     onSelectionChanged: (selection, cause) {
       if (cause == SelectionChangedCause.longPress) {
         final word = selection.textInside(chapterContent).trim();
         if (word.isNotEmpty) {
           showDictQueryDialog(context, word);
         }
       }
     },
   )

3. Or add a button/menu item:
   IconButton(
     icon: Icon(Icons.book),
     onPressed: () => showDictQueryDialog(context, selectedWord),
   )

4. Make sure DictProvider is registered in main.dart:
   ChangeNotifierProvider(create: (_) => DictProvider()),
*/
