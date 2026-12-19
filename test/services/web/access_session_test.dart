import 'package:flutter_test/flutter_test.dart';
import 'package:legado_ios/apis/web/access_session.dart';

void main() {
  test('remote devices must pair again after the session is revoked', () {
    final session = WebAccessSession();
    expect(session.acceptsCookie(null), isFalse);
    expect(session.acceptsCookie('reader=wrong'), isFalse);
    final cookie = session.pair(session.invitation)!;
    expect(session.acceptsCookie('other=1; $cookie'), isTrue);
    expect(WebAccessSession().acceptsCookie(cookie), isFalse);
    expect(session.pair('wrong'), isNull);
  });
}
