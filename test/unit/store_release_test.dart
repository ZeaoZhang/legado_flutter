import 'package:flutter_test/flutter_test.dart';
import 'package:legado_ios/config/store_release.dart';
import 'package:legado_ios/services/sync/icloud_sync_manager.dart';

void main() {
  test('发布校验列出所有缺失材料', () {
    expect(
      const StoreReleaseMaterials().validate(),
      unorderedEquals([
        'LEGADO_STORE_PUBLISHER',
        'LEGADO_STORE_URL',
        'LEGADO_SUPPORT_URL',
        'LEGADO_PRIVACY_POLICY_URL',
      ]),
    );
  });

  test('拒绝安装包、上游支持地址及明文政策地址', () {
    const materials = StoreReleaseMaterials(
      publisher: 'Independent Publisher',
      storeUrl: 'https://downloads.example.org/app.ipa',
      supportUrl: 'https://github.com/gedoor/legado/issues',
      privacyPolicyUrl: 'http://publisher.example.org/privacy',
    );
    expect(materials.storeUri, isNull);
    expect(materials.supportUri, isNull);
    expect(materials.privacyPolicyUri, isNull);
    expect(materials.validate(), hasLength(3));
  });

  test('接受当前发行方提供的 HTTPS 材料', () {
    const materials = StoreReleaseMaterials(
      publisher: 'Independent Publisher',
      storeUrl: 'https://apps.apple.com/app/id123456789',
      supportUrl: 'https://publisher.example.org/support',
      privacyPolicyUrl: 'https://publisher.example.org/privacy',
    );
    expect(materials.validate(), isEmpty);
  });

  test('商店包须匹配发行渠道和非示例应用及商品标识', () {
    const app = 'org.reading.books';
    const product = 'org.reading.books.pro';
    expect(validateStoreIdentifiers(app, product), isEmpty);
    expect(validateStoreIdentifiers('com.example.legadoIos', ''), hasLength(2));
    expect(validateStoreIdentifiers(app, r'$(LEGADO_PRO_PRODUCT_ID)'), [
      'LEGADO_PRO_PRODUCT_ID',
    ]);
    expect(validateStoreIdentifiers('', product), ['LEGADO_BUNDLE_ID']);
  });

  // 显式发布检查；普通测试不要求提供真实上架材料。
  if (const bool.fromEnvironment('LEGADO_VALIDATE_STORE_RELEASE')) {
    test('商店构建材料完整', () {
      final invalid = [
        ...storeReleaseMaterials.validate(),
        ...validateStoreIdentifiers(
          const String.fromEnvironment('LEGADO_BUNDLE_ID'),
          const String.fromEnvironment('LEGADO_PRO_PRODUCT_ID'),
        ),
      ];
      expect(invalid, isEmpty, reason: '缺失或无效的上架材料：${invalid.join(', ')}');
      expect(isStoreRelease, isTrue, reason: '缺少 LEGADO_STORE_RELEASE=true');
      expect(
        ICloudSyncManager.containerId,
        matches(r'^iCloud\.[A-Za-z0-9-]+(?:\.[A-Za-z0-9-]+)*$'),
        reason: '缺少有效的 LEGADO_ICLOUD_CONTAINER_ID',
      );
    });
  }
}
