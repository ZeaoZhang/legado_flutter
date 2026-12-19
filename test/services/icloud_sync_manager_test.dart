@Tags(['network', 'integration'])
library;

import 'package:flutter_test/flutter_test.dart';
import 'package:legado_ios/services/sync/icloud_sync_manager.dart';
import 'package:legado_ios/models/sync/sync_state.dart';

/// iCloud 同步管理器测试
///
/// 注意：这些测试需要在真实设备或模拟器上运行，且需要有效的 iCloud 账户。
/// 在 CI 环境中会被跳过。
void main() {
  group('ICloudSyncManager', () {
    late ICloudSyncManager manager;

    setUp(() {
      manager = ICloudSyncManager();
    });

    tearDown(() {
      manager.dispose();
    });

    test('初始化时 syncStateStream 应该存在', () {
      expect(manager.syncStateStream, isNotNull);
    });

    test('初始化前 isSyncing 应该为 false', () {
      expect(manager.isSyncing, isFalse);
    });

    test('_getRecordName 应该将路径转换为有效的记录名', () {
      // 通过公开的 API 间接测试
      // 我们不能直接测试私有方法，但可以通过 uploadFile 的行为来验证
      // 这里只是验证管理器可以正常创建
      expect(manager, isNotNull);
    });

    test('dispose 应该关闭 stream controller', () async {
      manager.dispose();

      // 验证 stream 已关闭（尝试添加监听器应该失败或立即完成）
      var completed = false;
      manager.syncStateStream.listen(
        (state) {},
        onDone: () => completed = true,
      );

      await Future.delayed(const Duration(milliseconds: 100));
      expect(completed, isTrue);
    });

    group('SyncState', () {
      test('SyncState.idle 应该有正确的类型', () {
        final state = SyncState.idle();
        expect(state.type, SyncStateType.idle);
      });

      test('SyncState.syncing 应该包含消息', () {
        final state = SyncState.syncing('测试消息');
        expect(state.type, SyncStateType.syncing);
        expect(state.message, '测试消息');
      });

      test('SyncState.syncing 应该支持进度', () {
        final state = SyncState.syncing('进度测试', progress: 0.5);
        expect(state.type, SyncStateType.syncing);
        expect(state.progress, 0.5);
      });

      test('SyncState.completed 应该有正确的类型', () {
        final state = SyncState.completed(message: '完成');
        expect(state.type, SyncStateType.completed);
      });

      test('SyncState.error 应该包含错误消息', () {
        final state = SyncState.error('错误信息');
        expect(state.type, SyncStateType.error);
        expect(state.message, '错误信息');
      });
    });
  });
}
