import 'dart:convert';

import 'package:flutter_rust_bridge/flutter_rust_bridge_for_generated.dart' show AnyhowException;

import 'package:modori/core/generated/api.dart';
import 'package:modori/core/runtime.dart';

export 'package:modori/core/generated/api.dart' show Resource, Upload;

class HubUnreachable implements Exception {
  const HubUnreachable(this.message);
  final String message;
  @override
  String toString() => message;
}

class HubClient {
  HubClient(String base, {required bool mac}) : core = coreStore.connect(base: base, mac: mac);
  final Hub core;
  void close() => core.close();
  Future<T> call<T>(Future<T> result) async {
    try {
      return await result;
    } on AnyhowException catch (e) {
      throw HubUnreachable(e.message);
    }
  }

  Future<dynamic> decode(Future<String> result) async => jsonDecode(await call(result));
  Future<dynamic> fetch(Resource resource) => decode(core.fetch(resource: resource));
}
