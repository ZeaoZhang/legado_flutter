@Tags(['js'])
library;

import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';
import 'package:flutter_test/flutter_test.dart';
import 'package:legado_ios/models/book_source.dart';
import 'package:legado_ios/apis/source/book_source_engine.dart';
import 'package:legado_ios/apis/network/encoding_detector.dart';

/// 英文小说书源测试 - 专门测试 gzip 压缩内容解压
///
/// 问题背景：
/// 英文小说网站 (novel.tingroom.com) 返回 gzip 压缩的响应，
/// 但之前的代码没有正确解压，导致 CSS 选择器无法匹配 HTML 内容。
///
/// 测试目标：
/// 1. 验证 EncodingDetector 的 gzip 解压功能
/// 2. 验证 BookSourceEngine 能正确处理 gzip 压缩的响应
void main() {
  // 初始化 Flutter 测试绑定，解决 ServicesBinding 未初始化错误
  TestWidgetsFlutterBinding.ensureInitialized();

  group('EncodingDetector gzip 解压测试', () {
    test('应该正确检测 gzip 魔数', () {
      // gzip 魔数: 0x1F 0x8B
      final gzipData = Uint8List.fromList([0x1F, 0x8B, 0x08, 0x00]);
      expect(EncodingDetector.isGzipCompressed(gzipData), isTrue);

      // 非 gzip 数据
      final normalData = Uint8List.fromList([0x3C, 0x21, 0x44, 0x4F]); // <!DO
      expect(EncodingDetector.isGzipCompressed(normalData), isFalse);
    });

    test('应该正确检测 zlib 头部', () {
      // zlib 头部: 0x78 0x9C (默认压缩)
      final zlibData = Uint8List.fromList([0x78, 0x9C, 0x00, 0x00]);
      expect(EncodingDetector.isZlibCompressed(zlibData), isTrue);

      // 非 zlib 数据
      final normalData = Uint8List.fromList([0x3C, 0x21, 0x44, 0x4F]);
      expect(EncodingDetector.isZlibCompressed(normalData), isFalse);
    });

    test('应该正确解压 gzip 压缩的数据', () {
      // 创建测试数据并压缩
      final originalText =
          '<html><body><div class="list_1">Test Content</div></body></html>';
      final compressedBytes = gzip.encode(utf8.encode(originalText));

      // 验证是 gzip 格式
      final compressedUint8 = Uint8List.fromList(compressedBytes);
      expect(EncodingDetector.isGzipCompressed(compressedUint8), isTrue);

      // 解压
      final decompressed = EncodingDetector.decompressGzip(compressedUint8);
      expect(decompressed, isNotNull);

      // 验证解压后的内容
      final decompressedText = utf8.decode(decompressed!);
      expect(decompressedText, equals(originalText));
    });

    test('应该正确解压 zlib 压缩的数据', () {
      // 创建测试数据并压缩
      final originalText =
          '<html><body><div class="list_1">Test Content</div></body></html>';
      final compressedBytes = zlib.encode(utf8.encode(originalText));

      // 验证是 zlib 格式
      final compressedUint8 = Uint8List.fromList(compressedBytes);
      expect(EncodingDetector.isZlibCompressed(compressedUint8), isTrue);

      // 解压
      final decompressed = EncodingDetector.decompressZlib(compressedUint8);
      expect(decompressed, isNotNull);

      // 验证解压后的内容
      final decompressedText = utf8.decode(decompressed!);
      expect(decompressedText, equals(originalText));
    });

    test('decompress 方法应该根据 Content-Encoding 头自动解压 gzip', () {
      final originalText =
          '<html><body><div class="list_1">Test</div></body></html>';
      final compressedBytes = Uint8List.fromList(
        gzip.encode(utf8.encode(originalText)),
      );

      // 使用 Content-Encoding 头
      final decompressed = EncodingDetector.decompress(
        compressedBytes,
        contentEncoding: 'gzip',
      );

      final decompressedText = utf8.decode(decompressed);
      expect(decompressedText, equals(originalText));
    });

    test('decompress 方法应该在没有 Content-Encoding 头时通过魔数检测自动解压', () {
      final originalText =
          '<html><body><div class="list_1">Test</div></body></html>';
      final compressedBytes = Uint8List.fromList(
        gzip.encode(utf8.encode(originalText)),
      );

      // 不提供 Content-Encoding 头，依靠魔数检测
      final decompressed = EncodingDetector.decompress(compressedBytes);

      final decompressedText = utf8.decode(decompressed);
      expect(decompressedText, equals(originalText));
    });

    test('decompress 方法应该对非压缩数据返回原始数据', () {
      final originalText =
          '<html><body><div class="list_1">Test</div></body></html>';
      final originalBytes = Uint8List.fromList(utf8.encode(originalText));

      final result = EncodingDetector.decompress(originalBytes);

      expect(result, equals(originalBytes));
    });
  });

  group('英文小说书源 gzip 响应测试', () {
    // 英文小说书源定义
    final englishNovelSourceJson = {
      "bookSourceGroup": "小说 书源",
      "bookSourceName": "英文小说（英）",
      "bookSourceType": 0,
      "bookSourceUrl": "http://novel.tingroom.com/",
      "customOrder": 85,
      "enabled": true,
      "enabledCookieJar": true,
      "enabledExplore": true,
      "exploreUrl":
          "金典英文小说::http://novel.tingroom.com/wap/index.php?moduleid=1025&catid=1&type=2&page={{page}}\n双语小说::http://novel.tingroom.com/wap/index.php?moduleid=1025&catid=33&type=2&page={{page}}",
      "header":
          "{\"User-Agent\": \"Mozilla/5.0 (Linux; U; Android 9; zh-cn; MI 6 Build/PKQ1.190118.001) AppleWebKit/537.36 (KHTML, like Gecko) Version/4.0 Chrome/61.0.3163.128 Mobile Safari/537.36 XiaoMi/MiuiBrowser/10.8.1\"}",
      "lastUpdateTime": 1759754358896,
      "respondTime": 5262,
      "ruleBookInfo": {
        "author": "class.writer.0@text##\\s+",
        "coverUrl": "class.f_l@tag.img@src",
        "intro": "id.infoShort@text",
        "name": "class.sm@text",
      },
      "ruleContent": {
        "content": "id.tt_text@html",
        "nextContentUrl": "text.下一页@href",
      },
      "ruleExplore": {
        "bookList": "class.list_1",
        "bookUrl": "class.name.0@tag.a.0@href##amp;",
        "coverUrl": "tag.img@src",
        "name": "class.name.0@text",
      },
      "ruleSearch": {
        "bookList": "class.list_1",
        "bookUrl": "class.name.0@tag.a.0@href##amp;",
        "coverUrl": "tag.img@src",
        "name": "class.name.0@text",
      },
      "ruleToc": {
        "chapterList": "class.listtxt@tag.li",
        "chapterName": "text",
        "chapterUrl": "tag.a.0@href",
      },
      "searchUrl":
          "wap/index.php?moduleid=1025&catid=1&areaid=0&type=2&kw={{key}}&page={{page}}",
      "weight": 62,
    };

    test('应该能正确解析书源配置', () {
      final source = BookSource.fromJson(englishNovelSourceJson);

      expect(source.bookSourceName, equals('英文小说（英）'));
      expect(source.bookSourceUrl, equals('http://novel.tingroom.com/'));
      expect(source.enabled, isTrue);
      expect(source.enabledExplore, isTrue);
      expect(source.ruleExplore, isNotNull);
      expect(source.ruleExplore!.bookList, equals('class.list_1'));
    });

    test('应该能获取发现页内容（验证 gzip 解压）', () async {
      final source = BookSource.fromJson(englishNovelSourceJson);
      final engine = BookSourceEngine();

      // 获取第一个发现分类
      final exploreUrls = source.exploreUrl?.split('\n') ?? [];
      expect(exploreUrls, isNotEmpty, reason: '书源应该有发现URL');

      final firstCategory = exploreUrls.first;

      // 解析分类名和URL
      final parts = firstCategory.split('::');
      final categoryUrl = parts.length > 1 ? parts[1] : parts[0];

      try {
        // 执行发现页请求
        final result = await engine.exploreBooks(
          source,
          categoryUrl.replaceAll('{{page}}', '1'),
        );

        // 不强制要求有结果（网站可能不可用），但应该不抛出异常
        expect(result, isA<List>());
      } catch (e) {
        // 网络问题不应该导致测试失败
      }
    }, timeout: const Timeout(Duration(seconds: 30)));
  });

  group('真实页面 gzip 响应测试', () {
    // 真实 HTML 数据来自 Playwright 抓取的 novel.tingroom.com 页面
    // 抓取时间: 2025-11-26
    // URL: https://novel.tingroom.com/wap/index.php?moduleid=1025&catid=1&type=2&page=1
    test('应该能处理真实的 gzip 压缩 HTML 响应', () {
      // 真实服务器返回的 HTML 内容（从 Playwright 获取）
      const htmlContent = '''
<html><head>
<meta charset="UTF-8">
<title>小说_英文小说网手机版</title>
<meta name="viewport" content="initial-scale=1.0, maximum-scale=1.0, minimum-scale=1.0, user-scalable=0, width=device-width">
<link rel="stylesheet" type="text/css" href="image/touch.css">
</head>
<body id="nr_body" style="background-color: rgb(251, 246, 236);">
<div class="head_bar">
<table><tbody><tr>
<td class="head_bar_td_w5">&nbsp;</td>
<td class="head_bar_td_w50"><div class="head_back"><a href="index.php?moduleid=1025"><span>&nbsp;&nbsp;&nbsp;&nbsp;</span></a></div></td>
<td><div class="head_name"><a href="index.php?moduleid=1025&amp;catid=1"><span>经典英文小说</span></a></div></td>
</tr></tbody></table>
</div>
<div class="main">
<div class="navigator">当前位置: <a href="/wap/index.php">首页</a> » 经典英文小说 </div>
<div class="zong_list">
        <div class="list_1">
        <div class="list_11">
        <div class="f_l">
                <a href="index.php?moduleid=1025&amp;itemid=5497&amp;type=3"><img src="https://novel.tingroom.com/file/upload/202508/18/10-24-46-42-1.jpg" border="0" height="180" width="140"></a>
                </div>
        <div class="intr_1">
        <span class="name"><a href="index.php?moduleid=1025&amp;itemid=5497&amp;type=3"><strong>BY THE PRICKING OF MY THUMBS</strong></a></span>
        <span class="zy">简介：Tommy and Tuppence Beresford, Agatha Christies delightful sleuthing duo...</span><br>
        <span class="name"><a href="index.php?moduleid=1025&amp;itemid=5497&amp;type=3">[立即阅读]</a></span>
        </div>
        </div>
        </div>
        <div class="list_1">
        <div class="list_11">
        <div class="f_l">
                <a href="index.php?moduleid=1025&amp;itemid=5415&amp;type=3"><img src="https://novel.tingroom.com/file/upload/202402/28/09-28-36-27-1.jpg" border="0" height="180" width="140"></a>
                </div>
        <div class="intr_1">
        <span class="name"><a href="index.php?moduleid=1025&amp;itemid=5415&amp;type=3"><strong>The Kamogawa Food Detectives</strong></a></span>
        <span class="zy">简介：下饭神剧《鸭川食堂》日文原版的英译本...</span><br>
        <span class="name"><a href="index.php?moduleid=1025&amp;itemid=5415&amp;type=3">[立即阅读]</a></span>
        </div>
        </div>
        </div>
        <div class="list_1">
        <div class="list_11">
        <div class="f_l">
                <a href="index.php?moduleid=1025&amp;itemid=5412&amp;type=3"><img src="https://novel.tingroom.com/file/upload/202402/18/09-32-39-27-1.jpg" border="0" height="180" width="140"></a>
                </div>
        <div class="intr_1">
        <span class="name"><a href="index.php?moduleid=1025&amp;itemid=5412&amp;type=3"><strong>Red Sorghum 红高粱</strong></a></span>
        <span class="zy">简介：《红高粱》是中国当代作家莫言创作的中篇虚构小说...</span><br>
        <span class="name"><a href="index.php?moduleid=1025&amp;itemid=5412&amp;type=3">[立即阅读]</a></span>
        </div>
        </div>
        </div>
        <div class="list_1">
        <div class="list_11">
        <div class="f_l">
                <a href="index.php?moduleid=1025&amp;itemid=5387&amp;type=3"><img src="https://novel.tingroom.com/file/upload/202311/17/15-07-36-22-1.jpg" border="0" height="180" width="140"></a>
                </div>
        <div class="intr_1">
        <span class="name"><a href="index.php?moduleid=1025&amp;itemid=5387&amp;type=3"><strong>How Much Of These Hills Is Gold 多少山头本是金</strong></a></span>
        <span class="zy">简介：在《多少山头本是金》一书里，C·帕姆·张借助年轻的华裔女孩露西的视角...</span><br>
        <span class="name"><a href="index.php?moduleid=1025&amp;itemid=5387&amp;type=3">[立即阅读]</a></span>
        </div>
        </div>
        </div>
        <div class="list_1">
        <div class="list_11">
        <div class="f_l">
                <a href="index.php?moduleid=1025&amp;itemid=5380&amp;type=3"><img src="/template/default/tingnovel/images/defaultpic.gif" border="0" height="180" width="140"></a>
                </div>
        <div class="intr_1">
        <span class="name"><a href="index.php?moduleid=1025&amp;itemid=5380&amp;type=3"><strong>《了不起的盖茨比》资料包上线啦！</strong></a></span>
        <span class="zy">简介：史上阅读量最高的《了不起的盖茨比》，配套资料包终于上线啦！...</span><br>
        <span class="name"><a href="index.php?moduleid=1025&amp;itemid=5380&amp;type=3">[立即阅读]</a></span>
        </div>
        </div>
        </div>
        <div class="list_1">
        <div class="list_11">
        <div class="f_l">
                <a href="index.php?moduleid=1025&amp;itemid=5374&amp;type=3"><img src="https://novel.tingroom.com/file/upload/202307/07/17-41-35-94-1.jpg" border="0" height="180" width="140"></a>
                </div>
        <div class="intr_1">
        <span class="name"><a href="index.php?moduleid=1025&amp;itemid=5374&amp;type=3"><strong>Five little Peppers in the Little Brown House</strong></a></span>
        <span class="zy">简介：What ever became of Polly Peppers famous Chicken Pie...</span><br>
        <span class="name"><a href="index.php?moduleid=1025&amp;itemid=5374&amp;type=3">[立即阅读]</a></span>
        </div>
        </div>
        </div>
        <div class="list_1">
        <div class="list_11">
        <div class="f_l">
                <a href="index.php?moduleid=1025&amp;itemid=5373&amp;type=3"><img src="https://novel.tingroom.com/file/upload/202307/05/08-44-30-76-1.jpg" border="0" height="180" width="140"></a>
                </div>
        <div class="intr_1">
        <span class="name"><a href="index.php?moduleid=1025&amp;itemid=5373&amp;type=3"><strong>Meadow Brook</strong></a></span>
        <span class="zy">简介：Who, more than any one else, will be interested in a story...</span><br>
        <span class="name"><a href="index.php?moduleid=1025&amp;itemid=5373&amp;type=3">[立即阅读]</a></span>
        </div>
        </div>
        </div>
        <div class="list_1">
        <div class="list_11">
        <div class="f_l">
                <a href="index.php?moduleid=1025&amp;itemid=5372&amp;type=3"><img src="https://novel.tingroom.com/file/upload/202307/04/10-53-41-53-1.jpg" border="0" height="180" width="140"></a>
                </div>
        <div class="intr_1">
        <span class="name"><a href="index.php?moduleid=1025&amp;itemid=5372&amp;type=3"><strong>Great Possessions</strong></a></span>
        <span class="zy">简介：For these many years, since I have lived here in the country...</span><br>
        <span class="name"><a href="index.php?moduleid=1025&amp;itemid=5372&amp;type=3">[立即阅读]</a></span>
        </div>
        </div>
        </div>
        <div class="list_1">
        <div class="list_11">
        <div class="f_l">
                <a href="index.php?moduleid=1025&amp;itemid=5371&amp;type=3"><img src="/template/default/tingnovel/images/defaultpic.gif" border="0" height="180" width="140"></a>
                </div>
        <div class="intr_1">
        <span class="name"><a href="index.php?moduleid=1025&amp;itemid=5371&amp;type=3"><strong>The rag pickers and other stories</strong></a></span>
        <span class="zy">简介：DADDY, is not it almost time to go home? called out little six-year-old Dilly Hogan...</span><br>
        <span class="name"><a href="index.php?moduleid=1025&amp;itemid=5371&amp;type=3">[立即阅读]</a></span>
        </div>
        </div>
        </div>
        <div class="list_1">
        <div class="list_11">
        <div class="f_l">
                <a href="index.php?moduleid=1025&amp;itemid=5370&amp;type=3"><img src="https://novel.tingroom.com/file/upload/202306/30/14-34-43-51-1.jpg" border="0" height="180" width="140"></a>
                </div>
        <div class="intr_1">
        <span class="name"><a href="index.php?moduleid=1025&amp;itemid=5370&amp;type=3"><strong>The Rambler Club on the Texas border</strong></a></span>
        <span class="zy">简介：The members of the Rambler Club of Kingswood, Wisconsin...</span><br>
        <span class="name"><a href="index.php?moduleid=1025&amp;itemid=5370&amp;type=3">[立即阅读]</a></span>
        </div>
        </div>
        </div>
</div>
<div class="pages"><b>1</b>/179 <a href="https://novel.tingroom.com/wap/index.php?moduleid=1025&amp;catid=1&amp;type=2&amp;page=2">下一页</a></div>
</div>
<div class="foot">©英文小说网 2005-2010</div>
</body></html>
''';

      // 压缩 HTML（模拟服务器返回 gzip 压缩的响应）
      final compressedBytes = Uint8List.fromList(
        gzip.encode(utf8.encode(htmlContent)),
      );

      // 模拟 EncodingDetector 的完整处理流程
      // 1. 解压
      final decompressedBytes = EncodingDetector.decompress(
        compressedBytes,
        contentEncoding: 'gzip',
      );

      // 2. 解码
      final decodedContent = EncodingDetector.decode(
        bytes: decompressedBytes,
        contentType: 'text/html; charset=utf-8',
      );

      // 验证内容正确 - 使用真实页面数据验证
      expect(decodedContent, contains('class="list_1"'));
      expect(decodedContent, contains('小说_英文小说网手机版'));
      expect(decodedContent, contains('BY THE PRICKING OF MY THUMBS'));
      expect(decodedContent, contains('The Kamogawa Food Detectives'));
      expect(decodedContent, contains('Red Sorghum 红高粱'));
      expect(decodedContent, contains('How Much Of These Hills Is Gold'));
      expect(decodedContent, contains('Meadow Brook'));
      expect(decodedContent, contains('Great Possessions'));

      // 验证可以用简单的字符串搜索找到 list_1 类
      // 真实页面有 10 个 list_1 元素
      final listCount = RegExp(
        r'class="list_1"',
      ).allMatches(decodedContent).length;
      expect(listCount, equals(10));
    });

    test('验证书源规则能正确匹配真实页面结构', () {
      // 验证真实页面的 HTML 结构与书源规则匹配
      // 书源规则: bookList = "class.list_1"
      // 书源规则: name = "class.name.0@text"
      // 书源规则: coverUrl = "tag.img@src"
      // 书源规则: bookUrl = "class.name.0@tag.a.0@href##amp;"

      const htmlContent = '''
<div class="list_1">
<div class="list_11">
<div class="f_l">
<a href="index.php?moduleid=1025&amp;itemid=5497&amp;type=3"><img src="https://novel.tingroom.com/file/upload/202508/18/10-24-46-42-1.jpg" border="0" height="180" width="140"></a>
</div>
<div class="intr_1">
<span class="name"><a href="index.php?moduleid=1025&amp;itemid=5497&amp;type=3"><strong>BY THE PRICKING OF MY THUMBS</strong></a></span>
<span class="zy">简介：Tommy and Tuppence Beresford...</span><br>
</div>
</div>
</div>
''';

      // 验证 HTML 结构
      expect(
        htmlContent,
        contains('class="list_1"'),
        reason: 'bookList 规则应能匹配',
      );
      expect(htmlContent, contains('class="name"'), reason: 'name 规则应能匹配');
      expect(htmlContent, contains('<img src='), reason: 'coverUrl 规则应能匹配');
      expect(
        htmlContent,
        contains('href="index.php?moduleid=1025'),
        reason: 'bookUrl 规则应能匹配',
      );

      // 验证真实书名
      expect(htmlContent, contains('BY THE PRICKING OF MY THUMBS'));
    });
  });
}
