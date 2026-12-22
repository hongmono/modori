import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:modori/core/state/app_state.dart';
import 'package:modori/features/today/domain/today.dart';

/// The last answer stays while it is read again, also when the hub is away.
final todayProvider = NotifierProvider<TodayController, Today>(TodayController.new);

class TodayController extends Notifier<Today> {
  bool _busy = false;

  @override
  Today build() {
    _busy = false;
    return const Today();
  }

  Future<void> load() async {
    final app = ref.read(appProvider);
    final api = app.repository;
    if (api is! TodayApi || app.serverUrl.isEmpty || !app.active || _busy) return;
    _busy = true;
    try {
      final today = await (api as TodayApi).today();
      if (ref.mounted && api == app.repository) state = today;
    } catch (_) {
      // Read again in a minute.
    } finally {
      if (ref.mounted && api == app.repository) _busy = false;
    }
  }
}
