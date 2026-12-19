/// Comprehensive test cases for book source rule parsing and execution
/// Covers all rule types: CSS, XPath, JSONPath, Regex, JavaScript

/// CSS Selector Rule Test Cases
class CssSelectorTestCases {
  /// Basic CSS selector tests
  static final List<RuleTestCase> basicSelectors = [
    RuleTestCase(
      name: 'Class selector with text extraction',
      rule: '.book-title@text',
      html: '<div class="book-title">Test Book</div>',
      expected: ['Test Book'],
      description: 'Select element by class and extract text',
    ),
    RuleTestCase(
      name: 'ID selector with text extraction',
      rule: '#book-name@text',
      html: '<div id="book-name">My Book</div>',
      expected: ['My Book'],
      description: 'Select element by ID and extract text',
    ),
    RuleTestCase(
      name: 'Tag selector with text extraction',
      rule: 'h1@text',
      html: '<h1>Chapter One</h1>',
      expected: ['Chapter One'],
      description: 'Select element by tag name and extract text',
    ),
    RuleTestCase(
      name: 'Multiple class selector',
      rule: '.book-list .book@text',
      html:
          '<div class="book-list"><div class="book">Book1</div><div class="book">Book2</div></div>',
      expected: ['Book1', 'Book2'],
      description: 'Select nested elements with multiple classes',
    ),
  ];

  /// Attribute extraction tests
  static final List<RuleTestCase> attributeExtraction = [
    RuleTestCase(
      name: 'Extract href attribute',
      rule: 'a@href',
      html: '<a href="http://example.com/book/123">Link</a>',
      expected: ['http://example.com/book/123'],
      description: 'Extract href attribute from anchor tag',
    ),
    RuleTestCase(
      name: 'Extract src attribute',
      rule: 'img@src',
      html: '<img src="/covers/book1.jpg" alt="cover"/>',
      expected: ['/covers/book1.jpg'],
      description: 'Extract src attribute from image tag',
    ),
    RuleTestCase(
      name: 'Extract HTML content',
      rule: '.content@html',
      html: '<div class="content"><p>Paragraph 1</p><p>Paragraph 2</p></div>',
      expected: [
        '<div class="content"><p>Paragraph 1</p><p>Paragraph 2</p></div>',
      ],
      description: 'Extract outer HTML of element',
    ),
    RuleTestCase(
      name: 'Extract inner HTML content',
      rule: '.content@innerHtml',
      html: '<div class="content"><p>Paragraph 1</p><p>Paragraph 2</p></div>',
      expected: ['<p>Paragraph 1</p><p>Paragraph 2</p>'],
      description: 'Extract inner HTML of element',
    ),
    RuleTestCase(
      name: 'Extract own text (excluding children)',
      rule: '.book@ownText',
      html: '<div class="book">Book Title<span> (Author)</span></div>',
      expected: ['Book Title'],
      description: 'Extract only direct text content, excluding child elements',
    ),
  ];

  /// Index-based selection tests
  static final List<RuleTestCase> indexSelection = [
    RuleTestCase(
      name: 'Select first element with .0',
      rule: 'li.0@text',
      html: '<ul><li>First</li><li>Second</li><li>Third</li></ul>',
      expected: ['First'],
      description: 'Select first li element using .0 syntax',
    ),
    RuleTestCase(
      name: 'Select second element with .1',
      rule: 'li.1@text',
      html: '<ul><li>First</li><li>Second</li><li>Third</li></ul>',
      expected: ['Second'],
      description: 'Select second li element using .1 syntax',
    ),
    RuleTestCase(
      name: 'Exclude first element with !0',
      rule: 'li!0@text',
      html: '<ul><li>Header</li><li>Item1</li><li>Item2</li></ul>',
      expected: ['Item1', 'Item2'],
      description: 'Exclude first li element using !0 syntax',
    ),
    RuleTestCase(
      name: 'Complex selector with tag.td.0',
      rule: 'tag.td.0@tag.a@text',
      html: '<tr><td><a>Link1</a></td><td><a>Link2</a></td></tr>',
      expected: ['Link1'],
      description: 'Select first td tag, then extract a tag text',
    ),
  ];

  /// Rule chaining tests (&&, ||)
  static final List<RuleTestCase> ruleChaining = [
    RuleTestCase(
      name: 'Combine two selectors with &&',
      rule: '.category@text&&\n.status@text',
      html:
          '<div><span class="category">Fantasy</span><span class="status">Complete</span></div>',
      expected: ['Fantasy\nComplete'],
      description: 'Combine results from two selectors with newline',
    ),
    RuleTestCase(
      name: 'Logical OR with || (first match wins)',
      rule: '.title@text||.book-name@text',
      html: '<div><span class="book-name">Alternative Title</span></div>',
      expected: ['Alternative Title'],
      description: 'Use first successful match with || operator',
    ),
    RuleTestCase(
      name: 'Multiple chained selectors',
      rule: 'tag.td.4@text&&tag.td.5@text',
      html:
          '<tr><td></td><td></td><td></td><td></td><td>分类</td><td>状态</td></tr>',
      expected: ['分类\n状态'],
      description: 'Chain multiple tag selections',
    ),
  ];

  /// Text replacement tests (##)
  static final List<RuleTestCase> textReplacement = [
    RuleTestCase(
      name: 'Remove simple text prefix',
      rule: '.author@text##作者：',
      html: '<div class="author">作者：张三</div>',
      expected: ['张三'],
      description: 'Remove "作者：" prefix from text',
    ),
    RuleTestCase(
      name: 'Remove multiple possible prefixes',
      rule: '.chapter@text##免费章节 |正文卷 |正文 |VIP章节 ',
      html: '<div class="chapter">正文 第一章</div>',
      expected: ['第一章'],
      description: 'Remove any of multiple prefixes using | separator',
    ),
    RuleTestCase(
      name: 'Remove regex pattern',
      rule: '.content@html##笔趣阁.*最新章节！|最快更新.*最新章节！',
      html:
          '<div class="content"><p>正文内容</p><p>笔趣阁 www.test.com 最新章节！</p></div>',
      expected: ['<div class="content"><p>正文内容</p></div>'],
      description: 'Remove advertisement text using regex pattern',
    ),
  ];

  /// Real-world book source rule tests (from 新笔趣塔)
  static final List<RuleTestCase> realWorldRules = [
    RuleTestCase(
      name: 'Book list selection (class.grid@tag.tr!0)',
      rule: 'class.grid@tag.tr!0',
      html: '''
        <table class="grid">
          <tr><th>Header</th></tr>
          <tr><td>Row 1</td></tr>
          <tr><td>Row 2</td></tr>
        </table>
      ''',
      expected: ['<td>Row 1</td>', '<td>Row 2</td>'],
      description:
          'Select all tr elements except first (header) from table.grid',
    ),
    RuleTestCase(
      name: 'Extract book name (tag.td.0@tag.a@text)',
      rule: 'tag.td.0@tag.a@text',
      html: '<tr><td><a href="/book/123">诡秘之主</a></td><td>Other</td></tr>',
      expected: ['诡秘之主'],
      description: 'Select first td, then find a tag and extract text',
    ),
    RuleTestCase(
      name: 'Extract book info (id.info@tag.h1@text)',
      rule: 'id.info@tag.h1@text',
      html: '<div id="info"><h1>诡秘之主</h1><p>作者信息</p></div>',
      expected: ['诡秘之主'],
      description: 'Select element by ID, find h1 tag and extract text',
    ),
    RuleTestCase(
      name: 'Extract chapter list (id.list@tag.dd)',
      rule: 'id.list@tag.dd@tag.a@text',
      html: '''
        <div id="list">
          <dl>
            <dt>目录</dt>
            <dd><a href="/1.html">第一章</a></dd>
            <dd><a href="/2.html">第二章</a></dd>
          </dl>
        </div>
      ''',
      expected: ['第一章', '第二章'],
      description: 'Extract chapter names from table of contents',
    ),
  ];
}

/// JSONPath Rule Test Cases
class JsonPathTestCases {
  static final List<RuleTestCase> basicJsonPath = [
    RuleTestCase(
      name: 'Simple property access',
      rule: r'$.name',
      json: {'name': 'Test Book', 'author': 'Test Author'},
      expected: ['Test Book'],
      description: 'Access top-level property',
    ),
    RuleTestCase(
      name: 'Nested property access',
      rule: r'$.data.books[0].title',
      json: {
        'data': {
          'books': [
            {'title': 'Book 1', 'author': 'Author 1'},
            {'title': 'Book 2', 'author': 'Author 2'},
          ],
        },
      },
      expected: ['Book 1'],
      description: 'Access nested array element property',
    ),
    RuleTestCase(
      name: 'Array element selection',
      rule: r'$.books[*].title',
      json: {
        'books': [
          {'title': 'Book 1'},
          {'title': 'Book 2'},
          {'title': 'Book 3'},
        ],
      },
      expected: ['Book 1', 'Book 2', 'Book 3'],
      description: 'Select all array elements',
    ),
  ];
}

/// XPath Rule Test Cases
class XPathTestCases {
  static final List<RuleTestCase> basicXPath = [
    RuleTestCase(
      name: 'Simple XPath selection',
      rule: '//div[@class="title"]/text()',
      html: '<div class="title">Test Title</div>',
      expected: ['Test Title'],
      description: 'Select text using XPath',
    ),
    RuleTestCase(
      name: 'XPath attribute selection',
      rule: '//a/@href',
      html: '<a href="http://example.com">Link</a>',
      expected: ['http://example.com'],
      description: 'Extract attribute using XPath',
    ),
    RuleTestCase(
      name: 'XPath with predicate',
      rule: '//li[position()>1]/text()',
      html: '<ul><li>Header</li><li>Item 1</li><li>Item 2</li></ul>',
      expected: ['Item 1', 'Item 2'],
      description: 'Select elements matching predicate',
    ),
  ];
}

/// Regex Rule Test Cases
class RegexTestCases {
  static final List<RuleTestCase> basicRegex = [
    RuleTestCase(
      name: 'Simple pattern match',
      rule: r'<regex>(\d+)</regex>',
      input: 'Book ID: 12345',
      expected: ['12345'],
      description: 'Extract digits using regex',
    ),
    RuleTestCase(
      name: 'Multiple group extraction',
      rule: r'<regex>(\w+):\s*(\w+)</regex>',
      input: 'Name: John',
      expected: ['Name', 'John'],
      description: 'Extract multiple groups',
    ),
    RuleTestCase(
      name: 'Find all matches',
      rule: r'<regex>第(\d+)章</regex>',
      input: '第1章 开始 第2章 继续 第3章 结束',
      expected: ['1', '2', '3'],
      description: 'Find all chapter numbers',
    ),
  ];
}

/// JavaScript-embedded Rule Test Cases
class JavaScriptRuleTestCases {
  static final List<RuleTestCase> basicJsRules = [
    RuleTestCase(
      name: 'Cover URL extraction from book URL',
      rule: r'''tag.td.0@tag.a@href<js>
var id = result.match(/(\d+)\/?$/)[1];
var iid = parseInt(id/1000);
'http://www.xbiquta.com/files/article/image/'+iid+'/'+id+'/'+id+'s.jpg';
</js>''',
      input: 'http://www.xbiquta.com/12345/',
      expected: [
        'http://www.xbiquta.com/files/article/image/12/12345/12345s.jpg',
      ],
      description: 'Transform book URL to cover image URL using JavaScript',
    ),
    RuleTestCase(
      name: 'String manipulation in JS',
      rule: r'''<js>
var text = result.trim().toUpperCase();
text;
</js>''',
      input: '  hello world  ',
      expected: ['HELLO WORLD'],
      description: 'Process text with JavaScript string methods',
    ),
  ];
}

/// Test case data structure
class RuleTestCase {
  final String name;
  final String rule;
  final String? html;
  final Map<String, dynamic>? json;
  final String? input;
  final List<String> expected;
  final String description;

  RuleTestCase({
    required this.name,
    required this.rule,
    this.html,
    this.json,
    this.input,
    required this.expected,
    required this.description,
  });
}
