String normalizeLlmBaseUrl(String baseUrl) {
  final trimmed = baseUrl.trim();
  if (trimmed.isEmpty) {
    return trimmed;
  }

  final withoutTrailingSlash = trimmed.replaceFirst(RegExp(r'/+$'), '');
  final uri = Uri.tryParse(withoutTrailingSlash);
  if (uri == null) {
    return withoutTrailingSlash;
  }

  if (uri.host.toLowerCase() == 'integrate.api.nvidia.com' &&
      (uri.path.isEmpty || uri.path == '/')) {
    return uri.replace(path: '/v1').toString();
  }

  return withoutTrailingSlash;
}
