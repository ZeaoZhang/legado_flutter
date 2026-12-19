import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:logging/logging.dart';
import 'package:legado_ios/utils/diagnostic_logger.dart' as diag;
import 'package:legado_ios/utils/logger.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

/// 全局测试配置
///
/// 该文件会在所有测试运行前自动加载，用于配置测试环境
/// 主要解决 CI 环境中缺少原生插件的问题:
/// 1. SharedPreferences - 切换到内存 Mock 实现
/// 2. SQLite - 切换到 FFI 实现
Future<void> testExecutable(FutureOr<void> Function() testMain) async {
  // 1. 初始化 Flutter 测试绑定
  TestWidgetsFlutterBinding.ensureInitialized();

  // 0. 静默测试输出（避免噪声日志影响测试可读性/稳定性）
  //
  // 说明：
  // - 项目内大量诊断日志使用 print；
  // - 部分三方库（如 sqflite）会在重复设置 factory 时输出 warning；
  // - 这里统一在测试环境中关闭日志输出，保证 `flutter test` 输出干净。
  // - 不覆盖 debugPrint：Flutter 测试框架会校验 foundation 全局变量未泄漏。

  // 2. SharedPreferences: 切到内存实现，避免 MethodChannel
  // 在 CI 环境中，SharedPreferences 的原生插件不可用
  // 必须在任何 SharedPreferences.getInstance() 调用之前执行
  SharedPreferences.setMockInitialValues(<String, Object>{});

  // 3. SQLite: 切到 FFI 内存数据库，避免原生插件和文件系统冲突
  // 在 CI 环境中，sqflite 的原生插件不可用
  // 使用 inMemoryDatabasePath 避免多个测试共享同一数据库文件
  sqfliteFfiInit();
  databaseFactory = databaseFactoryFfi;

  // 4. 禁用项目内日志输出（AppLogger / DiagnosticLogger）
  AppLogger.instance.initialize(level: Level.OFF, enableConsoleOutput: false);
  diag.DiagnosticLogger.minLevel = diag.LogLevel.error;
  for (final module in <String>[
    diag.DiagnosticLogger.ruleAnalyzer,
    diag.DiagnosticLogger.bookSourceEngine,
    diag.DiagnosticLogger.analyzeUrl,
    diag.DiagnosticLogger.execCss,
    diag.DiagnosticLogger.execRegex,
    diag.DiagnosticLogger.execJs,
    diag.DiagnosticLogger.execXPath,
    diag.DiagnosticLogger.execJsonPath,
    diag.DiagnosticLogger.networkRequest,
  ]) {
    diag.DiagnosticLogger.setModuleEnabled(module, false);
  }

  // 5. 运行测试（屏蔽 print 输出，避免测试中大量 print 造成噪声）
  await runZoned(
    () async {
      await testMain();
    },
    zoneSpecification: ZoneSpecification(
      print: (self, parent, zone, line) {
        // no-op
      },
    ),
  );
}
