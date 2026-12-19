/// Local credential presence says nothing about a website's authentication.
enum SourceCredentialState { none, saved, readFailed }

class SourceCredentialClearResult {
  final int clearedDomains;
  final List<String> errors;

  const SourceCredentialClearResult({
    this.clearedDomains = 0,
    this.errors = const [],
  });

  bool get success => errors.isEmpty;
}
