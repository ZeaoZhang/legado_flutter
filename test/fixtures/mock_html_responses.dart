// test/fixtures/mock_html_responses.dart

/// 搜索结果页面 - 对应新笔趣塔搜索规则
/// ruleSearch.bookList: "class.grid@tag.tr!0"
const String mockSearchResultHtml = '''
<!DOCTYPE html>
<html>
<body>
  <table class="grid">
    <tr><th>书名</th><th>最新章节</th><th>作者</th><th>字数</th><th>分类</th><th>状态</th></tr>
    <tr>
      <td><a href="http://www.xbiquta.com/12345/">诡秘之主</a></td>
      <td><a href="http://www.xbiquta.com/12345/123.html">第一千章 尾声</a></td>
      <td>爱潜水的乌贼</td>
      <td>389万</td>
      <td>奇幻</td>
      <td>完结</td>
    </tr>
    <tr>
      <td><a href="http://www.xbiquta.com/67890/">一世之尊</a></td>
      <td><a href="http://www.xbiquta.com/67890/456.html">第五百章 终章</a></td>
      <td>爱潜水的乌贼</td>
      <td>298万</td>
      <td>玄幻</td>
      <td>完结</td>
    </tr>
  </table>
</body>
</html>
''';

/// 书籍详情页面 - 对应新笔趣塔书籍信息规则
/// ruleBookInfo: name: "id.info@tag.h1@text"
const String mockBookInfoHtml = '''
<!DOCTYPE html>
<html>
<head>
  <meta property="og:novel:category" content="奇幻玄幻">
</head>
<body>
  <div id="fmimg">
    <img src="http://www.xbiquta.com/files/article/image/12/12345/12345s.jpg" />
  </div>
  <div id="info">
    <h1>诡秘之主</h1>
    <p>作 者：爱潜水的乌贼</p>
    <p>更新时间：2023-05-01 12:00:00</p>
    <p>最后更新：<a href="#">第一千章 尾声</a></p>
  </div>
  <div id="intro">
    <p>蒸汽与机械的浪潮中，谁能触及非凡？历史和黑暗的迷雾里，又是谁在耳语？</p>
    <p>我从诡秘中醒来，睁眼看见这个世界：枪械，大炮，巨舰，飞空艇，差分机...</p>
  </div>
</body>
</html>
''';

/// 章节列表页面 - 对应新笔趣塔目录规则
/// ruleToc.chapterList: "id.list@tag.dd"
const String mockTocHtml = '''
<!DOCTYPE html>
<html>
<body>
  <div id="list">
    <dl>
      <dt>正文</dt>
      <dd><a href="/12345/1.html">第一章 克莱恩</a></dd>
      <dd><a href="/12345/2.html">第二章 射击俱乐部</a></dd>
      <dd><a href="/12345/3.html">第三章 通识课</a></dd>
      <dd><a href="/12345/4.html">第四章 值夜者</a></dd>
      <dd><a href="/12345/5.html">第五章 门后</a></dd>
    </dl>
  </div>
</body>
</html>
''';

/// 章节内容页面 - 对应新笔趣塔内容规则
/// ruleContent.content: "id.content@html##笔趣阁.*最新章节！"
const String mockChapterContentHtml = '''
<!DOCTYPE html>
<html>
<body>
  <div id="content">
    <p>    克莱恩从椅子上站了起来，伸手拿起桌上的笔记本电脑。</p>
    <p>    他缓步走到窗边，目光望向外面灰蒙蒙的天空。</p>
    <p>    "这个世界..."他轻声自语。</p>
    <p>    笔趣阁 www.xbiquta.com，最快更新最新章节！</p>
  </div>
</body>
</html>
''';

/// 发现页面 - 对应新笔趣塔探索规则
/// ruleExplore.bookList: "class.l@li"
const String mockExplorHtml = '''
<!DOCTYPE html>
<html>
<body>
  <div class="l">
    <ul>
      <li>
        <span class="s2"><a href="http://www.xbiquta.com/12345/">诡秘之主</a></span>
        <span class="s3"><a href="#">第一千章 尾声</a></span>
        <span class="s5">爱潜水的乌贼</span>
      </li>
      <li>
        <span class="s2"><a href="http://www.xbiquta.com/67890/">一世之尊</a></span>
        <span class="s3"><a href="#">第五百章 终章</a></span>
        <span class="s5">爱潜水的乌贼</span>
      </li>
    </ul>
  </div>
</body>
</html>
''';
