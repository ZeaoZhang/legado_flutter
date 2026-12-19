/// A process-local lease shared by data sync and snapshot transfers.
abstract final class SyncRunGate {
  static bool _held = false;

  static bool tryAcquire() {
    if (_held) return false;
    _held = true;
    return true;
  }

  static void release() => _held = false;
}
