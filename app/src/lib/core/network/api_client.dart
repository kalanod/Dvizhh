import 'dart:io';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart' show debugPrint, kDebugMode;

import 'mobile_session.dart';

typedef Json = Map<String, dynamic>;

class ApiFailure implements Exception {
  const ApiFailure(this.message, {this.status, this.requestId});
  final String message;
  final int? status;
  final String? requestId;

  @override
  String toString() => 'ApiFailure(status: $status, requestId: $requestId)';
}

class ApiClient {
  ApiClient(this._dio, [this._session]);
  final Dio _dio;
  final MobileSession? _session;
  static const _clientHeaders = {'X-Dvizh-Client': 'flutter'};

  Uri resolveMedia(String value) {
    final origin = Uri.parse(_dio.options.baseUrl);
    final uri = origin.resolve(value);
    if (uri.scheme != origin.scheme ||
        uri.host != origin.host ||
        uri.port != origin.port ||
        uri.userInfo.isNotEmpty) {
      throw const FormatException('Неизвестный адрес изображения.');
    }
    return uri;
  }

  Future<Uint8List> media(String url, {CancelToken? cancelToken}) async {
    return _withAccess((headers) async {
      final result = await _dio.get<List<int>>(
        resolveMedia(url).toString(),
        cancelToken: cancelToken,
        options: Options(
          responseType: ResponseType.bytes,
          headers: {..._clientHeaders, ...headers},
        ),
      );
      return Uint8List.fromList(result.data!);
    });
  }

  Future<dynamic> request(
    String path, {
    String method = 'GET',
    Map<String, dynamic>? query,
    Object? body,
    Map<String, dynamic>? headers,
    String? contentType,
    bool authenticated = true,
  }) => _withAccess((authHeaders) async {
    final response = await _dio.request<dynamic>(
      '/api$path',
      data: body,
      queryParameters: query == null
          ? null
          : (Map.of(query)..removeWhere((_, value) => value == null)),
      options: Options(
        method: method,
        headers: {...?headers, ..._clientHeaders, ...authHeaders},
        contentType: contentType,
      ),
    );
    return response.data;
  }, authenticated: authenticated);

  Future<T> _withAccess<T>(
    Future<T> Function(Map<String, String> headers) send, {
    bool authenticated = true,
  }) async {
    final session = _session;
    if (!authenticated || session == null) return _send(() => send(const {}));

    final generation = session.generation;
    final grant = await session.access();
    void requireSameSession() {
      if (session.generation != generation) {
        throw const ApiFailure(
          'Сессия изменилась. Повторите запрос.',
          status: 401,
        );
      }
    }

    Future<T> attempt(AccessGrant? access) async {
      requireSameSession();
      final result = await _send(
        () => send({
          if (access != null) 'Authorization': 'Bearer ${access.token}',
        }),
      );
      requireSameSession();
      return result;
    }

    try {
      return await attempt(grant);
    } on ApiFailure catch (error) {
      if (error.status != 401 || grant == null) rethrow;
      final renewed = await session.refreshAfter(grant, generation);
      if (renewed == null) rethrow;
      return attempt(renewed);
    }
  }

  Future<T> _send<T>(Future<T> Function() send) async {
    try {
      return await send();
    } on DioException catch (error) {
      final status = error.response?.statusCode;
      final cause = error.error;
      if (kDebugMode && status == null && !CancelToken.isCancel(error)) {
        final osError = switch (cause) {
          final SocketException exception => exception.osError,
          final TlsException exception => exception.osError,
          _ => null,
        };
        debugPrint(
          'Dvizh API ${error.requestOptions.uri.origin}: ${error.type.name}'
          ' (${cause.runtimeType}${osError == null ? '' : ', $osError'}).',
        );
      }
      final data = error.response?.data;
      final detail = data is Map ? data['detail'] : null;
      final message = switch (status) {
        null
            when cause is TlsException ||
                error.type == DioExceptionType.badCertificate =>
          'Не удалось проверить сертификат сервера.',
        null => 'Сервер недоступен. Проверьте подключение и адрес API.',
        401 => 'Не удалось подтвердить вход.',
        403 => 'У вас нет доступа к этому действию.',
        404 => 'Запрашиваемые данные не найдены.',
        409 => 'Данные уже изменились или такое значение занято.',
        413 => 'Файл слишком большой.',
        415 => 'Формат файла не поддерживается.',
        422 => 'Проверьте заполненные поля.',
        _ => 'Сервис временно недоступен.',
      };
      throw ApiFailure(
        detail is String && RegExp('[А-Яа-яЁё]').hasMatch(detail)
            ? detail
            : message,
        status: status,
        requestId: error.response?.headers.value('x-request-id'),
      );
    }
  }
}

List<T> decodeList<T>(dynamic data, T Function(Json) decode) =>
    (data as List).map((item) => decode(item as Json)).toList(growable: false);
