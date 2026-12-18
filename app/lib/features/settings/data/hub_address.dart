/// The port a hub listens on unless its owner picked another.
const defaultHubPort = 17862;

/// The hub origin for what someone typed, or null if it cannot be a hub.
///
/// A bare name such as `my-mac.tail1234.ts.net` means HTTPS on [defaultHubPort].
/// A scheme or port written out is kept as written.
String? hubOrigin(String? text) {
  final typed = text?.trim() ?? '';
  final bare = !typed.contains('://');
  final url = Uri.tryParse(bare ? 'https://$typed' : typed);
  if (url == null ||
      url.scheme != 'https' ||
      !url.host.endsWith('.ts.net') ||
      url.userInfo.isNotEmpty ||
      url.hasQuery ||
      url.hasFragment ||
      (url.path.isNotEmpty && url.path != '/')) {
    return null;
  }
  return bare && !url.hasPort ? url.replace(port: defaultHubPort).origin : url.origin;
}
