// Copyright (c) 2026, the Dart project authors.  Please see the AUTHORS file
// for details. All rights reserved. Use of this source code is governed by a
// BSD-style license that can be found in the LICENSE file.

import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:test/test.dart';

import 'reading_api.dart';

void main() {
  test('a valid 2xx response parses into a Reading', () async {
    final api = ReadingApi(
      MockClient((request) async {
        expect(request.method, 'GET');
        return http.Response('{"id": "r1", "status": "accepted"}', 200);
      }),
      host: 'api.example.com',
      token: 'test-token',
    );

    final reading = await api.fetchReading('r1');
    expect(reading.id, 'r1');
    expect(reading.status, ReadingStatus.accepted);
  });

  test('a server error on submit is reported and not retried', () async {
    var calls = 0;
    final api = ReadingApi(
      MockClient((request) async {
        calls++;
        return http.Response('unavailable', 503);
      }),
      host: 'api.example.com',
      token: 'test-token',
    );

    await expectLater(
      api.submitReading(deviceId: 'd7', celsius: 21.5),
      throwsA(isA<StatusException>().having((e) => e.statusCode, 'code', 503)),
    );
    expect(calls, 1);
  });

  test('a request that takes too long is reported as a timeout', () async {
    final api = ReadingApi(
      // MockClient does not abort by itself, so the handler does it.
      MockClient.streaming((request, body) async {
        await (request as http.Abortable).abortTrigger;
        throw http.RequestAbortedException(request.url);
      }),
      host: 'api.example.com',
      token: 'test-token',
      timeout: const Duration(milliseconds: 20),
    );

    await expectLater(
      api.submitReading(deviceId: 'd7', celsius: 21.5),
      throwsA(isA<RequestTimeoutException>()),
    );
  });

  test('a client exception is reported as a NetworkException', () async {
    final api = ReadingApi(
      MockClient((request) async => throw http.ClientException('offline')),
      host: 'api.example.com',
      token: 'test-token',
    );

    await expectLater(
      api.submitReading(deviceId: 'd7', celsius: 21.5),
      throwsA(isA<NetworkException>()),
    );
  });

  test('malformed JSON is reported as a BadResponseException', () async {
    final api = ReadingApi(
      MockClient((request) async => http.Response('not json', 200)),
      host: 'api.example.com',
      token: 'test-token',
    );

    await expectLater(
      api.submitReading(deviceId: 'd7', celsius: 21.5),
      throwsA(isA<BadResponseException>()),
    );
  });
}
