@Tags(['js'])
library;

import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:legado_ios/apis/network/network_str_response.dart';
import 'package:legado_ios/apis/source/book_source_antibot_handler.dart';

/// AntiBot 检测单元测试
///
/// 测试 BookSourceAntiBotHandler 的防爬检测功能
///
/// [P0-3] 扩展 AntiBot 检测覆盖
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('AntiBotDetection', () {
    late BookSourceAntiBotHandler handler;

    setUp(() {
      handler = BookSourceAntiBotHandler.instance;
    });

    NetworkStrResponse createMockResponse(
      String body, {
      int statusCode = 200,
      String url = 'https://example.com',
    }) {
      final mockRequest = RequestOptions(path: url);
      final mockResponse = Response(
        requestOptions: mockRequest,
        statusCode: statusCode,
        statusMessage: 'OK',
        data: body,
      );
      return NetworkStrResponse.fromResponse(mockResponse);
    }

    group('正常页面检测', () {
      test('正常 HTML 页面应返回 normalPage', () {
        final response = createMockResponse('''
          <!DOCTYPE html>
          <html>
          <head><title>正常页面</title></head>
          <body>
            <h1>欢迎访问</h1>
            <p>这是一个正常的页面内容</p>
          </body>
          </html>
        ''');

        final result = handler.detectOnly(response);
        expect(result, equals(AntiBotDetectionResult.normalPage));
      });

      test('长内容页面应返回 normalPage（即使包含部分关键词）', () {
        // 生成足够长的内容
        final longContent = 'A' * 10000;
        final response = createMockResponse('''
          <!DOCTYPE html>
          <html>
          <head><title>正常页面</title></head>
          <body>
            <p>$longContent</p>
            <p>这里有一个登录链接: <a href="/login">请登录</a></p>
          </body>
          </html>
        ''');

        final result = handler.detectOnly(response);
        expect(result, equals(AntiBotDetectionResult.normalPage));
      });
    });

    group('Cloudflare 检测', () {
      test('Cloudflare 挑战页应返回 cloudflareChallenge', () {
        final response = createMockResponse('''
          <!DOCTYPE html>
          <html>
          <head><title>Just a moment...</title></head>
          <body>
            <div id="cf-browser-verification">
              <p>Checking your browser before accessing...</p>
            </div>
            <script>window._cf_chl_opt={}</script>
          </body>
          </html>
        ''', statusCode: 503);

        final result = handler.detectOnly(response);
        expect(result, equals(AntiBotDetectionResult.cloudflareChallenge));
      });

      test('Cloudflare Turnstile 验证页应返回 cloudflareChallenge', () {
        final response = createMockResponse('''
          <!DOCTYPE html>
          <html>
          <head><title>验证</title></head>
          <body>
            <div class="cf-turnstile" data-challenge="true">
              Please wait while we verify your browser...
            </div>
          </body>
          </html>
        ''');

        final result = handler.detectOnly(response);
        expect(result, equals(AntiBotDetectionResult.cloudflareChallenge));
      });

      test('短 403 错误页不是验证页', () {
        final response = createMockResponse('''
          <html>
          <head><title>403 Forbidden</title></head>
          <body><h1>Access Denied</h1></body>
          </html>
        ''', statusCode: 403);

        expect(handler.detectOnly(response), AntiBotDetectionResult.normalPage);
      });

      test('短 503 错误不是验证页', () {
        final response = createMockResponse('Service Unavailable', statusCode: 503);

        expect(handler.detectOnly(response), AntiBotDetectionResult.normalPage);
      });
    });

    group('验证码检测', () {
      test('hCaptcha 验证页应返回 cloudflareChallenge', () {
        final response = createMockResponse('''
          <!DOCTYPE html>
          <html>
          <head><title>验证</title></head>
          <body>
            <form action="/verify" method="post">
              <div class="h-captcha">请完成验证</div>
              <button>继续</button>
            </form>
          </body>
          </html>
        ''');

        final result = handler.detectOnly(response);
        expect(result, equals(AntiBotDetectionResult.cloudflareChallenge));
      });

      test('reCAPTCHA 验证页应返回 cloudflareChallenge', () {
        final response = createMockResponse('''
          <!DOCTYPE html>
          <html>
          <head><title>验证</title></head>
          <body>
            <div class="g-recaptcha" data-challenge="true">
              请完成验证
            </div>
          </body>
          </html>
        ''');

        final result = handler.detectOnly(response);
        expect(result, equals(AntiBotDetectionResult.cloudflareChallenge));
      });
    });

    group('登录检测', () {
      test('登录页面（带表单）应返回 loginRequired', () {
        final response = createMockResponse('''
          <!DOCTYPE html>
          <html>
          <head><title>用户登录</title></head>
          <body>
            <form action="/login" method="post">
              <input type="text" name="username" placeholder="用户名">
              <input type="password" name="password" placeholder="密码">
              <button type="submit">登录</button>
            </form>
            <p>请登录后访问</p>
          </body>
          </html>
        ''');

        final result = handler.detectOnly(response);
        expect(result, equals(AntiBotDetectionResult.loginRequired));
      });

      test('仅包含登录链接（无表单）应返回 normalPage', () {
        final response = createMockResponse('''
          <!DOCTYPE html>
          <html>
          <head><title>正常页面</title></head>
          <body>
            <header>
              <a href="/login">请登录</a>
            </header>
            <main>
              <h1>书籍列表</h1>
              <ul>
                <li>书籍1</li>
                <li>书籍2</li>
              </ul>
            </main>
          </body>
          </html>
        ''');

        final result = handler.detectOnly(response);
        expect(result, equals(AntiBotDetectionResult.normalPage));
      });
    });

    group('探针页检测', () {
      test('空响应体应返回 probePage', () {
        final response = createMockResponse('', statusCode: 200);
        final result = handler.detectOnly(response);
        expect(result, equals(AntiBotDetectionResult.probePage));
      });

      test('空白 HTML 页面应返回 probePage', () {
        final response = createMockResponse('<html></html>');
        final result = handler.detectOnly(response);
        expect(result, equals(AntiBotDetectionResult.probePage));
      });

      test('包含探针脚本应返回 probePage', () {
        final response = createMockResponse('''
          <!DOCTYPE html>
          <html>
          <head>
            <script src="/probe.js"></script>
          </head>
          <body></body>
          </html>
        ''');

        final result = handler.detectOnly(response);
        expect(result, equals(AntiBotDetectionResult.probePage));
      });

      test('包含加速乐验证脚本应返回 probePage', () {
        final response = createMockResponse('''
          <!DOCTYPE html>
          <html>
          <head>
            <script>var _jsl_clearance='abc123'</script>
          </head>
          <body></body>
          </html>
        ''');

        final result = handler.detectOnly(response);
        expect(result, equals(AntiBotDetectionResult.probePage));
      });

      test('长页面仅包含探针脚本关键字不应误判', () {
        final buffer = StringBuffer()
          ..writeln('<!DOCTYPE html><html><head>')
          ..writeln('<script src="/assets/probe.js"></script>')
          ..writeln('</head><body>');

        for (int i = 0; i < 800; i++) {
          buffer.writeln('<a href="/book/$i">书籍$i</a>');
        }
        buffer.writeln('</body></html>');

        final response = createMockResponse(buffer.toString(), statusCode: 200);
        final result = handler.detectOnly(response);
        expect(result, equals(AntiBotDetectionResult.normalPage));
      });
    });

    group('WAF 检测', () {
      test('360 网站卫士应返回 cloudflareChallenge', () {
        final response = createMockResponse('''
          <!DOCTYPE html>
          <html>
          <head><title>安全检测</title></head>
          <body>
            <div class="360wzws">
              请稍候，正在验证...
            </div>
          </body>
          </html>
        ''');

        final result = handler.detectOnly(response);
        expect(result, equals(AntiBotDetectionResult.cloudflareChallenge));
      });

      test('百度云加速应返回 cloudflareChallenge', () {
        final response = createMockResponse('''
          <!DOCTYPE html>
          <html>
          <head><title>安全检测</title></head>
          <body>
            <div class="baiduyunjiasu">
              Checking your browser...
            </div>
          </body>
          </html>
        ''');

        final result = handler.detectOnly(response);
        expect(result, equals(AntiBotDetectionResult.cloudflareChallenge));
      });
    });

    group('JS 验证检测', () {
      test('短页面包含 webdriver 检测应返回 probePage', () {
        final response = createMockResponse('''
          <html>
          <script>
            if (navigator.webdriver) {
              document.body.innerHTML = '';
            }
          </script>
          <body></body>
          </html>
        ''');

        final result = handler.detectOnly(response);
        expect(result, equals(AntiBotDetectionResult.probePage));
      });
    });

    group('JS 渲染占位检测', () {
      test('大量空 href/src 应返回 jsRequired', () {
        final buffer = StringBuffer()..writeln('<!DOCTYPE html><html><body>');
        // 空 href 触发阈值：>= 6
        for (int i = 0; i < 6; i++) {
          buffer.writeln('<a href=""></a>');
        }
        // 空 src 触发阈值：>= 2
        for (int i = 0; i < 2; i++) {
          buffer.writeln('<img src="">');
        }
        buffer.writeln('</body></html>');

        final response = createMockResponse(buffer.toString());
        final result = handler.detectOnly(response);
        expect(result, equals(AntiBotDetectionResult.jsRequired));
      });

      test('少量空 href 不应误判为 jsRequired', () {
        final response = createMockResponse('''
          <!DOCTYPE html>
          <html>
          <body>
            <a href=""></a>
            <a href="/ok">ok</a>
            <img src="/img.png">
          </body>
          </html>
        ''');

        final result = handler.detectOnly(response);
        expect(result, equals(AntiBotDetectionResult.normalPage));
      });

      test('命中动态加载器 + 空 href 达阈值应返回 jsRequired', () {
        final buffer = StringBuffer()
          ..writeln('<!DOCTYPE html><html><head>')
          ..writeln(
            '<script src="/WordPress/Plugins/App.js?id=556&sign=123" async="async"></script>',
          )
          ..writeln('</head><body>');
        // 空 href 触发弱阈值：>= 3（配合动态加载器）
        for (int i = 0; i < 3; i++) {
          buffer.writeln('<a href=""></a>');
        }
        buffer.writeln('</body></html>');

        final response = createMockResponse(buffer.toString());
        final result = handler.detectOnly(response);
        expect(result, equals(AntiBotDetectionResult.jsRequired));
      });
    });

    group('URL 重定向检测', () {
      test('重定向到 captcha URL 应返回 cloudflareChallenge', () {
        final mockRequest = RequestOptions(
          path: 'https://example.com/captcha/verify',
        );
        final mockResponse = Response(
          requestOptions: mockRequest,
          statusCode: 200,
          statusMessage: 'OK',
          data: '<html><body>验证</body></html>',
        );
        final response = NetworkStrResponse.fromResponse(mockResponse);

        final result = handler.detectOnly(response);
        expect(result, equals(AntiBotDetectionResult.cloudflareChallenge));
      });
    });
  });
}
