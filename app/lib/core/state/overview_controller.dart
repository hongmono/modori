import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:modori/core/domain/models.dart';
import 'package:modori/core/network/repository.dart';

import 'app_state.dart';

typedef Overview = ({Dashboard? dashboard, List<AssistantRequest>? requests, String? error});
final overviewProvider = NotifierProvider<OverviewController, Overview>(OverviewController.new);

class OverviewController extends Notifier<Overview> {
  late final app = ref.read(appProvider);
  int _generation = 0;
  int _answers = 0;

  @override
  Overview build() => (dashboard: null, requests: null, error: null);
  void reset() {
    _generation++;
    _answers++;
    state = (dashboard: null, requests: null, error: null);
  }

  void addRequest(AssistantRequest row) {
    _answers++;
    state = (dashboard: state.dashboard, requests: [row, ...?state.requests?.where((r) => r.id != row.id)], error: state.error);
  }

  Future<void> readAnswers(HubRepository api) async {
    final id = ++_answers;
    try {
      final rows = await api.requests();
      if (ref.mounted && id == _answers && app.active && api == app.repository) {
        state = (dashboard: state.dashboard, requests: rows, error: state.error);
      }
    } catch (_) {
      // Keep cached answers until the next delivery or explicit refresh.
    }
  }

  Future<void> refresh() async {
    final id = ++_generation;
    final answers = ++_answers;
    if (app.serverUrl.isEmpty) {
      state = (dashboard: null, requests: null, error: '설정에서 설치할 때 받은 허브 주소를 입력해 주세요.');
      return;
    }
    final api = app.repository;
    try {
      final (dashboard, rows) = await (api.dashboard(), api.requests()).wait;
      if (!ref.mounted || id != _generation || api != app.repository) return;
      state = (dashboard: dashboard, requests: answers == _answers ? rows : state.requests, error: null);
    } catch (e) {
      if (ref.mounted && id == _generation) state = (dashboard: state.dashboard, requests: state.requests, error: e.toString());
    }
  }
}
