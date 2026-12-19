import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:legado_ios/apis/network/network_str_response.dart';
import 'package:legado_ios/apis/source/book_source_antibot_handler.dart';
import 'package:legado_ios/exceptions/needs_login_exception.dart';
import 'package:legado_ios/models/book_source.dart';

void main() {
  Future<NetworkStrResponse> execute(String script) {
    const url = 'https://login.check.test/search';
    return BookSourceAntiBotHandler.instance.executeLoginCheckJs(
      source: BookSource(
        bookSourceUrl: 'https://login.check.test/',
        bookSourceName: '校验源',
        loginCheckJs: script,
      ),
      response: NetworkStrResponse(
        raw: Response(
          requestOptions: RequestOptions(path: url),
          statusCode: 200,
        ),
        body: 'original',
      ),
      requestUrl: url,
    );
  }

  test('loginCheckJs 使用返回的响应对象而非布尔值', () async {
    expect(
      (await execute('({body:function(){return "processed";}})')).body,
      'processed',
    );
    expect((await execute('res')).body, 'original');
  });

  test('loginCheckJs 脚本错误不会被静默忽略', () async {
    await expectLater(
      execute('throw new Error("bad login check")'),
      throwsA(isA<Exception>()),
    );
  });

  test('后台校验请求登录时携带正确书源身份，且不打开浏览器', () async {
    await expectLater(
      execute(
        'java.startBrowserAwait("https://passport.check.test/login"); res',
      ),
      throwsA(
        isA<NeedsLoginException>()
            .having(
              (error) => error.bookSourceUrl,
              'source url',
              'https://login.check.test/',
            )
            .having((error) => error.bookSourceName, 'source name', '校验源'),
      ),
    );
  });
}
