import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:legado_ios/config/store_release.dart';
import 'package:legado_ios/pages/settings/privacy_settings_page.dart';

void main() {
  testWidgets('隐私说明披露同步、AI 和本渠道的更新行为', (tester) async {
    await tester.pumpWidget(const MaterialApp(home: PrivacySettingsPage()));

    expect(find.text('WebDAV 同步'), findsOneWidget);
    expect(find.textContaining('您指定的服务器'), findsOneWidget);
    expect(find.text('AI 书源生成'), findsOneWidget);
    expect(find.textContaining('每次生成前会显示接收方和数据'), findsOneWidget);
    expect(
      find.textContaining(isStoreRelease ? '更新由 App Store 管理' : '手动检查更新'),
      findsOneWidget,
    );
    if (isStoreRelease && storeReleaseMaterials.privacyPolicyUri == null) {
      expect(find.text('尚未配置政策地址'), findsOneWidget);
    }
  });
}
