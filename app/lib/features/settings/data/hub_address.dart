String? hubOrigin(String? text) {
  final url = Uri.tryParse(text?.trim() ?? '');
  if (url == null ||
      url.scheme != 'https' ||
      !url.host.endsWith('.ts.net') ||
      url.userInfo.isNotEmpty ||
      url.hasQuery ||
      url.hasFragment ||
      (url.path.isNotEmpty && url.path != '/')) {
    return null;
  }
  return url.origin;
}
