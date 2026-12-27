import 'package:modori/core/network/hub_client.dart';
import 'package:modori/features/call/domain/call.dart';

mixin CallRemote implements CallApi {
  HubClient get client;

  @override
  Future<CallTicket> startCall() => client.call(client.core.call());
}
