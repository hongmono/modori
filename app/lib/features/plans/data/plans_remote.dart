import 'dart:convert';

import 'package:modori/core/network/hub_client.dart';
import 'package:modori/features/chat/domain/conversations.dart' show Json;
import 'package:modori/features/plans/domain/plans.dart';

mixin PlansRemote implements PlansApi {
  HubClient get client;

  @override
  Future<Plans> plans() async => Plans(await client.decode(client.core.commitments()));

  @override
  Future<void> changePlan(Json change) => client.call(client.core.commitments(change: jsonEncode(change)));
}
