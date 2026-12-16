import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;

/// A real loopback server exercises the packaged Rust client, including
/// serialization, request headers, streaming and response status handling.
Future<String> mockHub(Future<http.Response> Function(http.Request) respond) async {
  final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
  addTearDown(() => server.close(force: true));
  server.listen((incoming) async {
    try {
      final request = http.Request(incoming.method, incoming.requestedUri);
      incoming.headers.forEach((k, v) => request.headers[k] = v.join(','));
      request.bodyBytes = await incoming.expand((bytes) => bytes).toList();
      final response = await respond(request);
      incoming.response.statusCode = response.statusCode;
      response.headers.forEach(incoming.response.headers.set);
      incoming.response.add(response.bodyBytes);
    } finally {
      await incoming.response.close();
    }
  });
  return 'http://127.0.0.1:${server.port}';
}
