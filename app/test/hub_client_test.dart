import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:modori/core/network/repository.dart';

import 'support/mock_adapter.dart';

void main() {
  test('a transient GET retries once with the app header, writes and 401 never retry', () async {
    final calls = <String>[];
    final api = HttpHubRepository(
      await mockHub((r) async {
        expect(r.headers['X-Modori-App'], '1');
        calls.add(r.method);
        return switch (calls.length) {
          2 => http.Response('{"ok":true}', 200),
          4 => http.Response('denied', 401),
          _ => http.Response('unavailable', 503),
        };
      }),
    );
    addTearDown(api.close);
    expect(await api.health(), isTrue);
    await expectLater(api.sendRequest('한 번'), throwsA(isA<HubUnreachable>()));
    await expectLater(api.health(), throwsA(predicate((e) => e.toString().contains('401'))));
    expect(calls, ['GET', 'GET', 'POST', 'GET']);
  });

  test('query parameters survive encoding and JSON is decoded as UTF-8', () async {
    final api = HttpHubRepository(
      await mockHub((r) async {
        expect(r.url.queryParameters['q'], 'a & b#한글');
        return http.Response.bytes(utf8.encode('{"items":[{"name":"기억"}]}'), 200);
      }),
    );
    addTearDown(api.close);
    expect((await api.memories('a & b#한글')).single['name'], '기억');
  });
}
