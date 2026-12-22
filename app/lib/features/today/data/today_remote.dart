import 'package:modori/core/network/hub_client.dart';
import 'package:modori/features/today/domain/today.dart';

mixin TodayRemote implements TodayApi {
  HubClient get client;

  @override
  Future<Today> today() async {
    final data = await client.fetch(Resource.today);
    return data == null ? const Today() : Today.fromJson(data);
  }
}
