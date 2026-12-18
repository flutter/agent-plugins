// Copyright (c) 2026, the Dart project authors.  Please see the AUTHORS file
// for details. All rights reserved. Use of this source code is governed by a
// BSD-style license that can be found in the LICENSE file.

import 'dart:async';
import 'dart:convert';

import 'package:http/http.dart' as http;
import 'package:http/retry.dart';

/// Why a call to the readings API failed.
sealed class ApiException implements Exception {
  const ApiException(this.message);
  final String message;

  @override
  String toString() => '$runtimeType: $message';
}

/// The request never got a response: offline, DNS failure, dropped connection.
final class NetworkException extends ApiException {
  const NetworkException(super.message);
}

/// No complete response arrived within the time limit.
final class RequestTimeoutException extends ApiException {
  const RequestTimeoutException(super.message);
}

/// The server answered with a non-2xx status.
final class StatusException extends ApiException {
  const StatusException(this.statusCode) : super('HTTP $statusCode');
  final int statusCode;
}

/// The server answered 2xx but the body was not the JSON we expect.
final class BadResponseException extends ApiException {
  const BadResponseException(super.message);
}

enum ReadingStatus { pending, accepted, rejected }

/// A sensor reading as the server reports it.
class Reading {
  const Reading({required this.id, required this.status});

  /// Throws a [FormatException] if [json] does not have the expected shape.
  factory Reading.fromJson(Object? json) {
    if (json case {'id': final String id, 'status': final String status}) {
      final parsed = ReadingStatus.values.asNameMap()[status];
      if (parsed != null) return Reading(id: id, status: parsed);
    }
    throw const FormatException('Unexpected reading JSON');
  }

  final String id;
  final ReadingStatus status;
}

/// Wraps the readings REST API. Holds no state besides its HTTP client.
class ReadingApi {
  /// [client] is injected so the app can choose the implementation and tests
  /// can pass a `MockClient`. This class closes it in [close].
  ReadingApi(
    http.Client client, {
    required String host,
    required String token,
    Duration timeout = const Duration(seconds: 10),
    List<Duration> retryDelays = const [
      Duration(milliseconds: 500),
      Duration(seconds: 1),
      Duration(seconds: 2),
    ],
  }) : _client = client,
       _host = host,
       _token = token,
       _timeout = timeout,
       // Retries are only used for requests that are safe to repeat.
       _retryingClient = RetryClient.withDelays(
         client,
         retryDelays,
         when: (response) =>
             const {502, 503, 504}.contains(response.statusCode),
         whenError: (error, _) => error is http.ClientException,
       );

  final http.Client _client;
  final http.Client _retryingClient;
  final String _host;
  final String _token;
  final Duration _timeout;

  /// Submits a reading. Not retried: repeating a POST could store it twice.
  Future<Reading> submitReading({
    required String deviceId,
    required double celsius,
  }) => _send(
    'POST',
    'readings',
    body: {'deviceId': deviceId, 'celsius': celsius},
    parse: Reading.fromJson,
  );

  /// Fetches the current state of a reading. Retried on transient failures.
  Future<Reading> fetchReading(String id, {Future<void>? cancel}) => _send(
    'GET',
    'readings/$id',
    retry: true,
    cancel: cancel,
    parse: Reading.fromJson,
  );

  /// Corrects the value of a reading.
  Future<Reading> correctReading(String id, {required double celsius}) => _send(
    'PATCH',
    'readings/$id',
    body: {'celsius': celsius},
    parse: Reading.fromJson,
  );

  /// Deletes a reading. The server answers with an empty body.
  Future<void> deleteReading(String id) =>
      _send('DELETE', 'readings/$id', retry: true, parse: (_) {});

  /// Polls until the server has accepted or rejected the reading.
  ///
  /// Pass [cancel] to stop polling when the caller no longer needs the result.
  Future<Reading> waitUntilProcessed(
    String id, {
    Duration interval = const Duration(seconds: 2),
    int maxAttempts = 15,
    Future<void>? cancel,
  }) async {
    var cancelled = false;
    if (cancel != null) {
      unawaited(cancel.then((_) => cancelled = true));
    }
    for (var attempt = 0; attempt < maxAttempts; attempt++) {
      if (cancelled) {
        throw RequestTimeoutException('Polling cancelled for reading $id');
      }
      if (attempt > 0) {
        if (cancel != null) {
          await Future.any<void>([Future<void>.delayed(interval), cancel]);
        } else {
          await Future<void>.delayed(interval);
        }
        if (cancelled) {
          throw RequestTimeoutException('Polling cancelled for reading $id');
        }
      }
      final reading = await fetchReading(id, cancel: cancel);
      if (reading.status != ReadingStatus.pending) return reading;
    }
    throw RequestTimeoutException('Reading $id is still pending');
  }

  /// Closes the HTTP client. Do not use this object afterwards.
  void close() => _retryingClient.close();

  Future<T> _send<T>(
    String method,
    String path, {
    Object? body,
    bool retry = false,
    Future<void>? cancel,
    required T Function(Object? json) parse,
  }) async {
    // Completing this future aborts the request, which stops the transfer on
    // timeout or caller cancellation.
    final aborted = Completer<void>();
    final timer = Timer(_timeout, () {
      if (!aborted.isCompleted) aborted.complete();
    });
    if (cancel != null) {
      unawaited(
        cancel.then((_) {
          if (!aborted.isCompleted) aborted.complete();
        }),
      );
    }

    final request =
        http.AbortableRequest(
            method,
            Uri.https(_host, '/v1/$path'),
            abortTrigger: aborted.future,
          )
          ..headers['Accept'] = 'application/json'
          ..headers['Authorization'] = 'Bearer $_token';
    if (body != null) {
      request
        ..headers['Content-Type'] = 'application/json'
        ..bodyBytes = utf8.encode(jsonEncode(body));
    }

    try {
      final client = retry ? _retryingClient : _client;
      final response = await http.Response.fromStream(
        await client.send(request),
      );
      if (response.statusCode < 200 || response.statusCode >= 300) {
        throw StatusException(response.statusCode);
      }
      if (response.bodyBytes.isEmpty) return parse(null);
      return parse(jsonDecode(utf8.decode(response.bodyBytes)));
    } on http.RequestAbortedException {
      throw RequestTimeoutException('$method $path took longer than $_timeout');
    } on http.ClientException catch (e) {
      throw NetworkException(e.message);
    } on FormatException catch (e) {
      throw BadResponseException(e.message);
    } finally {
      timer.cancel();
    }
  }
}
