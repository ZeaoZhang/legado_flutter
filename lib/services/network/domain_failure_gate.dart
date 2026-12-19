class DomainFailureCooldownException implements Exception {
  const DomainFailureCooldownException(this.host);

  final String host;

  @override
  String toString() => 'DomainFailureCooldownException: $host is cooling down';
}

class DomainFailureGate {
  static final DomainFailureGate shared = DomainFailureGate();

  DomainFailureGate({
    Duration cooldown = const Duration(minutes: 5),
    int threshold = 3,
    DateTime Function()? now,
  }) : _cooldown = cooldown,
       _threshold = threshold,
       _now = now ?? DateTime.now;

  final Duration _cooldown;
  final int _threshold;
  final DateTime Function() _now;

  final Map<String, _FailureRecord> _records = <String, _FailureRecord>{};

  bool shouldSkip(String host) {
    if (host.isEmpty) {
      return false;
    }
    _prune();
    final _FailureRecord? record = _records[host];
    if (record == null) {
      return false;
    }
    return record.count >= _threshold &&
        _now().difference(record.lastFailureAt) < _cooldown;
  }

  void recordFailure(String host) {
    if (host.isEmpty) {
      return;
    }
    _prune();
    final DateTime now = _now();
    final _FailureRecord current =
        _records[host] ?? _FailureRecord(count: 0, lastFailureAt: now);
    _records[host] = _FailureRecord(
      count: current.count + 1,
      lastFailureAt: now,
    );
  }

  void recordSuccess(String host) {
    if (host.isEmpty) {
      return;
    }
    _records.remove(host);
  }

  void _prune() {
    final DateTime now = _now();
    _records.removeWhere(
      (_, _FailureRecord record) =>
          now.difference(record.lastFailureAt) >= _cooldown,
    );
  }
}

class _FailureRecord {
  const _FailureRecord({required this.count, required this.lastFailureAt});

  final int count;
  final DateTime lastFailureAt;
}
