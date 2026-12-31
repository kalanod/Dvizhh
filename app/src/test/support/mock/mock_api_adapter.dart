import 'dart:convert';
import 'dart:typed_data';

import 'package:dio/dio.dart';

import 'package:dvizzh_app/core/network/api_client.dart';

import 'mock_server.dart';

class MockApiAdapter implements HttpClientAdapter {
  MockApiAdapter({bool clusterEvents = false, MockServer? server})
    : _server = server ?? MockServer(clusterEvents: clusterEvents);

  final MockServer _server;

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    final bytes = BytesBuilder(copy: false);
    if (requestStream != null) {
      await for (final chunk in requestStream) {
        bytes.add(chunk);
      }
    }
    final content = bytes.takeBytes();
    final body =
        options.contentType?.startsWith('application/json') == true &&
            content.isNotEmpty
        ? jsonDecode(utf8.decode(content))
        : content;
    final result = _server.handle(
      options.method,
      options.uri,
      body,
      options.headers,
    );
    return ResponseBody.fromBytes(
      switch (result.body) {
        final Uint8List bytes => bytes,
        null => const <int>[],
        final value => utf8.encode(jsonEncode(value)),
      },
      result.status,
      headers: {
        Headers.contentTypeHeader: [
          result.body is Uint8List ? 'image/png' : Headers.jsonContentType,
        ],
        ...result.headers,
      },
    );
  }

  @override
  void close({bool force = false}) {}
}

typedef MockResponse = ({
  int status,
  Object? body,
  Map<String, List<String>> headers,
});

MockResponse reply([Object? body, int status = 200]) =>
    (status: status, body: body, headers: const {});

MockResponse missing() =>
    reply(<String, dynamic>{'detail': 'Данные не найдены.'}, 404);

Json jsonBody(Object? value) => value is Json ? value : {};
