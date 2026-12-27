/// What the pages behind the menus last showed, by hub connection and page. A
/// page read before in this session opens on it while the hub is asked again.
final _shown = Expando<Map<String, Object>>('pages shown');

T? lastShown<T extends Object>(Object api, String page) => _shown[api]?[page] as T?;

void keepShown(Object api, String page, Object value) => (_shown[api] ??= {})[page] = value;
