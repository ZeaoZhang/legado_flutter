import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:legado_ios/services/app_lifecycle_service.dart';
import 'package:legado_ios/services/backup/backup_service.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  for (final fails in [false, true]) {
    test(
      'coalesces resumes and rechecks after ${fails ? 'failure' : 'success'}',
      () async {
        final backup = _ControlledBackup();
        final lifecycle = AppLifecycleService(backupService: backup);
        addTearDown(lifecycle.dispose);

        final run = lifecycle.triggerAutoBackup();
        await backup.started.future;
        for (var i = 0; i < 3; i++) {
          lifecycle.didChangeAppLifecycleState(AppLifecycleState.paused);
          lifecycle.didChangeAppLifecycleState(AppLifecycleState.resumed);
        }
        expect(backup.checks, 1);
        expect(backup.attempts, 1);

        if (fails) {
          backup.firstAttempt.completeError(StateError('backup failed'));
        } else {
          backup.firstAttempt.complete('backup.db');
        }
        await run;

        expect(backup.checks, 2);
        expect(backup.attempts, fails ? 2 : 1);
      },
    );
  }
}

class _ControlledBackup extends Fake implements BackupService {
  final started = Completer<void>();
  final firstAttempt = Completer<String>();
  bool _due = true;
  int checks = 0;
  int attempts = 0;

  @override
  Future<bool> shouldAutoBackup({int? intervalHours}) async {
    checks++;
    return _due;
  }

  @override
  Future<String?> performAutoBackup() async {
    attempts++;
    if (attempts == 1) {
      started.complete();
      final path = await firstAttempt.future;
      _due = false;
      return path;
    }
    _due = false;
    return 'retry.db';
  }
}
